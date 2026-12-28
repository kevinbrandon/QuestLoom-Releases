local t, reads = 0, 0
GetTimePreciseSec = function()
    reads = reads + 1
    return t / 1000
end
local addon = {}
assert(loadfile("Profiler.lua"))("QuestLoom", addon)
local P = addon.Profiler

local child = P.Wrap("Child", function(value)
    t = t + value
    return "a", nil, "b", nil
end)
local parent = P.Wrap("Parent", function(value)
    t = t + 4
    local function finish(...)
        t = t + 6
        return ...
    end
    return finish(child(value))
end)

assert(select("#", parent(5)) == 4 and reads == 0)
assert(not P.Stop() and P.Report():find("profiler is off", 1, true) and reads == 0)
assert(P.Start() and P.Report():find("No measured work", 1, true))
local a, b, c, d = parent(7)
assert(a == "a" and b == nil and c == "b" and d == nil)
parent(4)
assert(P.Stop())
local report = P.Report()
local parentRow = assert(report:find("Parent  x2  self 20.00  total 31.00  avg 15.50  max 17.00  slow 1", 1, true))
local childRow = assert(report:find("Child  x2  self 11.00  total 11.00  avg 5.50  max 7.00", 1, true))
assert(parentRow < childRow and report:find("stopped", 1, true))
parent(1000)
assert(report == P.Report(), "Stopped duration and counts must not move")

local errorValue = {}
local bad = P.Wrap("Broken child", function() error(errorValue, 0) end)
local fail = P.Wrap("Broken parent", function() bad() end)
assert(P.Start())
local ok, err = pcall(fail)
assert(not ok and err == errorValue)
child(20)
assert(P.Report():find("Child  x1  self 20.00", 1, true))
assert(P.Report():find("Interrupted calls: 1", 1, true))
assert(not P.Report():find("Broken", 1, true))
P.Reset()
assert(P.Report():find("recording", 1, true) and P.Report():find("No measured work", 1, true))
assert(P.Stop() and not P.Stop())
P.Reset()
assert(P.Report():find("profiler is off", 1, true))

assert(P.Start())
for i = 1, 100 do child(i) end
local sample = P.Snapshot().rows[1]
assert(sample.calls == 100 and sample.p90 >= 89.99 and sample.p90 <= 96)
assert(sample.p95 >= 94.99 and sample.p95 <= 96 and math.abs(sample.peak - 100) < .0001)
t = t + 61000
child(5)
local snapshot = P.Snapshot()
local bins = P.Series("Child", snapshot.elapsed)
assert(#bins == 60 and bins[1].peak == 0 and bins[59].peak == 0)
assert(math.abs(bins[60].mean - 5) < .0001 and math.abs(bins[60].peak - 5) < .0001)
assert(P.Report():find("p90", 1, true) and P.Report():find("p95", 1, true))
P.Reset()
assert(#P.Series("Child", 0) == 0 and P.Snapshot().running)

local kib, addonKiB, heapReads, addonScans = 1000, 100, 0, 0
collectgarbage = function(mode)
    assert(mode == "count", "Never trigger garbage collection to sample memory")
    heapReads = heapReads + 1
    return kib
end
UpdateAddOnMemoryUsage = function() addonScans = addonScans + 1 end
GetAddOnMemoryUsage = function(name) assert(name == "QuestLoom") return addonKiB end
assert(P.Start())
child(1)
assert(P.Stop() and heapReads == 3 and addonScans == 2)
assert(P.Report():find("Child  x1  self",1,true) and P.Report():find("Child  x1  up",1,true))
child(1)
assert(heapReads == 3 and addonScans == 2, "Stop suspends both measurements")
local legacy = assert(P.StartRequested(false))
child(1)
assert(not P.EndRequested(legacy,true):find("Memory ·",1,true) and heapReads == 3 and addonScans == 2)
addonScans = 0

local inner = P.Wrap("Memory child", function(change) kib = kib + change end)
local outer = P.Wrap("Memory parent", function(change) kib = kib + 5 inner(change) end)
P.Command("start")
assert(P.Snapshot().running)
outer(25)
outer(-100)
addonKiB = 124
assert(P.Stop() and addonScans == 2)
local memory = P.Snapshot()
assert(memory.memory and memory.addonBefore == 100 and memory.addonAfter == 124)
table.sort(memory.rows, P.MemoryOrder)
local nested, root = memory.rows[1], memory.rows[2]
assert(nested.label == "Memory child" and nested.heapUp == 25 and nested.heapDown == 100
    and nested.heapPeak == 25 and nested.heapDropCalls == 1)
assert(root.label == "Memory parent" and root.heapUp == 10 and root.heapDown == 0)
local memoryBin = P.Series(nested.label, memory.elapsed, true)[1]
assert(memoryBin.mean == 12.5 and memoryBin.peak == 25)
assert(P.Report():find("up 25.00  down 100.00  net -75.00", 1, true))
P.Command("memory")
P.Reset()
assert(P.Snapshot().memory and P.Snapshot().running and #P.Snapshot().rows == 0)
assert(P.Stop())
collectgarbage = function() error("heap reader unavailable") end
assert(P.Start() and not P.Snapshot().memoryAvailable)
child(5)
assert(P.Stop() and P.Report():find("Child  x1  self 5.00",1,true) and P.Report():find("heap sampling was unavailable"))
local fallback = assert(P.StartRequested(true))
child(10)
assert(P.EndRequested(fallback,true):find("Child  x1  self 10.00",1,true))

GetTimePreciseSec = nil
assert(loadfile("Profiler.lua"))("QuestLoom", addon)
assert(not addon.Profiler.Start() and addon.Profiler.Wrap("Unavailable", function() return true end)())
print("Verified combined timing and heap captures, percentiles, bounded history, legacy timing requests and heap fallback")
