local clock, realm, x, y, space = 100000, 27, 2074, 298, 0
local secret = {}
issecretvalue = function(v) return v == secret end
GetServerTime = function() return clock end
GetTime = function() return clock - 99900 end
time = function() return clock + 600 end
_G.GetRealmID = function() return realm end
UnitPosition = function(unit) assert(unit == "player") return x, y, secret, space end
local tick, event, rows
C_Timer = {NewTicker = function(interval, fn) assert(interval == 1) tick = fn end}
CreateFrame = function()
    return {
        RegisterEvent = function(_, name) assert(name:match("^CHAT_MSG_MONSTER_")) end,
        SetScript = function(_, name, fn) assert(name == "OnEvent") event = fn end,
    }
end
local saved, options = {}, {}
local function login()
    local addon = {}
    assert(loadfile("Transit.lua"))("QuestLoom", addon)
    rows = {}
    addon.Transit.Init(saved, options, function(docks) rows = docks end)
    tick()
    return addon.Transit
end
local function advance(dt)
    clock = clock + dt
    tick()
end
local function say(message)
    event(nil, "CHAT_MSG_MONSTER_YELL", message)
end

local transit = login()
assert(options.transitTimers and #rows == 2)
assert(rows[1].destination == "Orgrimmar" and rows[2].destination == "Grom'gol")
assert(rows[1].label == "Zeppelin to Orgrimmar" and rows[1].interval == "5m 56s")
assert(rows[2].interval == "5m 35s" and rows[2].status == "ETA unknown")
say(secret)
say("The zeppelin to Orgrimmar is leaving!")
say("The zeppelin to Undercity has just arrived!")
assert(rows[1].status == "ETA unknown" and not rows[2].source)
say("The zeppelin to Orgrimmar has just arrived!")
assert(rows[1].status == "Leaves in ~1m 00s" and rows[1].docked and not rows[2].source)
advance(60)
assert(rows[1].status == "Arrives in ~4m 57s" and not rows[1].docked)
transit.Mark(rows[2])
assert(rows[2].source == "Manual" and rows[2].docked)
local first = rows[1]
x, y, space = 1310, -4649, 1
advance(1)
assert(rows[1].destination == "Undercity" and rows[1].status == "Arrives in ~1m 45s")
transit.Mark(first)
assert(saved.transit[27][1].source == "Dock announcement", "stale clicks at another dock must do nothing")
advance(105)
assert(rows[1].docked)
realm = 28
login()
assert(not rows[1].source, "a different realm needs its own schedule")
realm = 27
transit = login()
assert(rows[1].docked)
advance(21600)
assert(not rows[1].source)
options.transitTimers = false
tick()
say("The zeppelin to Undercity has just arrived!")
assert(#rows == 0)
options.transitTimers = true
tick()
assert(not rows[1].source)
x = secret
tick()
assert(#rows == 0)
x, y, space = -1103, -552, 0
tick()
assert(#rows == 1 and rows[1].destination == "Auberdine")
assert(rows[1].interval == "8m 06s" and rows[1].status == "ETA unknown")
transit.Mark(rows[1])
x, y, space = 6408, 826, 1
advance(1)
assert(rows[1].destination == "Menethil" and rows[1].status == "Arrives in ~2m 23s")
advance(143)
assert(rows[1].docked)
x, y, space = -3711, -572, 0
advance(1)
assert(rows[1].destination == "Southshore" and rows[1].status == "Arrives in ~2m 19s")

-- Departure learning uses actual movement, never a stationary visit or a taxi ride.
x, y, space = -1008, -3840, 1
local function outbound()
    x, y = -1008, -3840
    advance(1)
    for _, offset in ipairs({52,62,72}) do
        x, y = -1008+offset, -3840-offset
        advance(offset == 52 and 12 or 1)
    end
end
UnitOnTaxi = function() return true end
outbound()
assert(#rows == 0)
UnitOnTaxi = nil
IsSwimming = function() return secret end
outbound()
assert(not rows[1].source)
IsSwimming = nil
outbound()
assert(rows[1].source == "Ride" and rows[1].status == "Arrives in ~4m 37s")
advance(20)
local sync = time()
NauticusClassic = {
    rtts = {[4]=350.82333},
    GetLastSync = function() return sync end,
    GetKnownCycle = function() return 5 end,
}
tick()
assert(rows[1].source == "Nauticus" and rows[1].status == "Leaves in ~55s")
transit.Mark(rows[1])
assert(rows[1].source == "Manual")
sync = sync - 21601
tick()
assert(rows[1].source == "Manual")
advance(21600)
assert(not rows[1].source)
sync = time()
NauticusClassic.rtts[4] = 200
tick()
assert(not rows[1].source)
NauticusClassic.rtts[4] = 350.82333
NauticusClassic.GetKnownCycle = function() error("not available") end
tick()
assert(not rows[1].source)
local original, lines = print, {}
print = function(line) lines[#lines+1] = line end
transit.Report()
assert(#lines == 14 and lines[7]:find("8m 06s"))
lines = {}
transit.Report("Boat")
assert(#lines == 9 and lines[3]:find("Ratchet"))
lines = {}
transit.Report("Zeppelin")
assert(#lines == 7 and lines[3]:find("Orgrimmar"))
print = original
print("Verified local transit schedules, shared ports, ride learning, realm isolation and optional timings")
