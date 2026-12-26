local now, elapsed = 1800000000, 0
GetTimePreciseSec = function() return elapsed end
local function Clock() return now end

local function Client(name)
    local addon, sent = {}, {}
    for _, file in ipairs({"Profiler", "GuildRoster", "GuildSync", "GuildWire", "GuildTransport", "ProfilerShare"}) do
        assert(loadfile(file .. ".lua"))("QuestLoom", addon)
    end
    local roster, members = {}, {}
    for _, who in ipairs({"Ada", "Ben", "Cleo"}) do
        local member = {name=who, identity=who, current=who==name}
        roster[who:lower()], members[who] = member, member
    end
    local queue = addon.GuildTransport.New(function(packet, target)
        assert(not target and #packet <= 255 and not packet:find("%c"))
        sent[#sent+1] = packet
        return true
    end, Clock, function() return 0 end)
    local engine = {origin=name, scope="Guild", members=members, now=Clock, queue=queue, settings={ignore={}}}
    addon.GuildExchange = {Init=function() end, Current=function() return engine end, Stop=queue.Reset, Tick=queue.Pump}
    addon.GuildSync.Init({}, function() return engine.scope, roster end)
    addon.engine, addon.sent = engine, sent
    addon.ShowCopyableReport = function(title, text, onClear, config, owner)
        assert(config and not onClear)
        addon.open = {title=title, text=text, owner=owner}
    end
    addon.CloseCopyableReport = function(owner)
        if owner and addon.open and owner == addon.open.owner then addon.open = nil end
    end
    function addon.Deliver(packet, sender, channel)
        assert(addon.GuildSync.Receive("QuestLoomGuild2", packet, channel or "GUILD", sender or "Ada"))
    end
    function addon.Reports()
        local reports = {}
        addon.ProfilerShare.Menu(nil, {
            CreateTitle=function() end,
            CreateButton=function(_, label, click) reports[label:match("^%w+")] = click end,
        })
        return reports
    end
    return addon
end

local a,b = Client("Ada"), Client("Ben")
local p, q = a.Profiler, a.engine.queue
local send, status = a.ProfilerShare.Send, b.ProfilerShare.Status
send()
assert(q.depth == 0)
p.Start(true)
for i=1,35 do
    p.Wrap("Measured scope " .. i, function() elapsed = elapsed + .012 end)()
end
send()
assert(q.depth == 0, "Never publish a live capture")
p.Stop()
local expected = p.Report()
assert(expected:find("Memory ·", 1, true) and #expected > 5000 and q.depth == 0)
a.engine.settings.paused = true
send()
assert(q.depth == 0)
a.engine.settings.paused = false
local start = now
send()
local total = q.depth
assert(total > 25)
send()
assert(q.depth == total, "No second share during transfer")
p.Reset()
while q.depth > 0 do
    q.Pump()
    now = now + 1
    assert(now < start + 60)
end
assert(#a.sent == total and a.ProfilerShare.Status() == 0)
b.Profiler.Start()
b.Profiler.Wrap("Local", function() elapsed = elapsed + .004 end)()
for _, packet in ipairs(a.sent) do
    b.Deliver(packet, "Ben")
    b.Deliver(packet, "Unknown")
    b.Deliver(packet, "Ada", "WHISPER")
    b.Deliver(packet, "Ada", "PARTY")
    b.engine.settings.ignore.Ada = true
    b.Deliver(packet)
    b.engine.settings.ignore.Ada = nil
end
assert(status() == 0)
for i=total,2,-1 do
    b.Deliver(a.sent[i])
    b.Deliver(a.sent[i])
end
assert(status() == 0 and not b.open)
b.Deliver(a.sent[1])
assert(status() == 1 and not b.open)
for _, packet in ipairs(a.sent) do b.Deliver(packet, "Cleo") end
assert(status() == 2)
local reports = b.Reports()
reports.Ada()
assert(b.open.text == expected and b.open.title:find("Ada",1,true))
reports.Cleo()
assert(b.open.text == expected and b.open.title:find("Cleo",1,true))
assert(b.Profiler.Snapshot().running and b.Profiler.Report():find("Local",1,true))
now = start + 600
b.GuildSync.Tick(now)
assert(not b.open and status() == 0)
for _, packet in ipairs(a.sent) do b.Deliver(packet) end
reports.Ada()
assert(not b.open and status() == 0, "Stale menu and replay cannot restore expired text")

local function Packet(text, expiry)
    return ("P|%d|%s|1|1|%s"):format(expiry, b.GuildWire.Hash(text), b.GuildWire.Encode(text))
end
local sample = "QuestLoom profiler · stopped · 3.0 s\nRedraw"
local packet = Packet(sample, now + 600)
b.Deliver(Packet(sample .. "|Tbad|t", now + 600))
b.Deliver(Packet(sample .. "\000", now + 600))
b.Deliver(Packet(sample, now + 601))
b.Deliver((packet:gsub("|1|1|","|97|1|")))
b.Deliver((packet:gsub("|1|1|","|1|2|")))
b.Deliver((packet:gsub("|1|1|","|1|1|A")))
b.Deliver((packet:gsub("|%x%x%x%x%x%x%x%x|","|00000000|")))
assert(status() == 0)
b.Deliver(packet)
b.Reports().Ada()
assert(b.open.text == sample)
b.GuildSync.ScopeChanged()
assert(status() == 0 and not b.open)
p.Start()
p.Wrap("Test", function() end)()
p.Stop()
send()
assert(q.depth > 0)
a.engine.settings.paused = true
q.Pump()
assert(#a.sent == total, "Late permission check drops queued packets")
print("Verified opt-in guild profiler transfers, exact copy, isolated recording, channel checks, expiry and cleanup")
