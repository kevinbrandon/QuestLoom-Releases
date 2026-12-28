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
        RegisterEvent = function(_, name)
            assert(name:match("^CHAT_MSG_MONSTER_") or name == "CHAT_MSG_RAID_BOSS_EMOTE" or name == "RAID_BOSS_EMOTE"
                or name == "PLAYER_LEAVING_WORLD" or name == "PLAYER_ENTERING_WORLD")
        end,
        SetScript = function(_, name, fn) assert(name == "OnEvent") event = fn end,
    }
end
local saved, options = {}, {}
local function login()
    local addon = {}
    assert(loadfile("TransitSources.lua"))("QuestLoom", addon)
    assert(loadfile("TransitRide.lua"))("QuestLoom", addon)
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
assert(rows[2].interval == "5m 35s" and rows[2].status == "Watching for arrival")
say(secret)
say("The zeppelin to Orgrimmar is leaving!")
say("The zeppelin to Undercity has just arrived!")
assert(rows[1].status == "Watching for arrival" and not rows[2].source)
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
login()
assert(rows[1].docked)
advance(21600)
assert(rows[1].source == "Dock announcement" and rows[1].stale and rows[1].observed == "6h ago")
assert(rows[1].status == "Arrives in ~2m 13s · older estimate", "Project from the opposite dock across 61 cycles")
transit = login()
assert(rows[1].status == "Arrives in ~2m 13s · older estimate", "Reload must preserve the original phase")
options.transitTimers = false
tick()
say("The zeppelin to Undercity has just arrived!")
assert(#rows == 0)
options.transitTimers = true
tick()
assert(rows[1].stale and rows[1].source == "Dock announcement")
advance(133)
assert(rows[1].docked and rows[1].stale, "The old estimate keeps cycling through docking and departure")
say("The zeppelin to Undercity has just arrived!")
assert(not rows[1].stale and rows[1].status=="Leaves in ~1m 00s" and rows[1].observed=="just now")
x = secret
tick()
assert(#rows == 0)
x, y, space = -1103, -552, 0
tick()
assert(#rows == 1 and rows[1].destination == "Auberdine")
assert(rows[1].interval == "8m 06s" and rows[1].status == "Watching for arrival")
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
assert(rows[1].source == "Ride", "A conflicting Nauticus clock cannot override a recent ride")
advance(21600)
sync = time()
tick()
assert(rows[1].source == "Nauticus" and rows[1].status == "Leaves in ~55s")
transit.Mark(rows[1])
assert(rows[1].source == "Manual")
sync = sync - 21601
tick()
assert(rows[1].source == "Manual")
advance(21600)
assert(rows[1].source == "Manual" and rows[1].status=="Arrives in ~2m 32s · older estimate")
sync = time()
NauticusClassic.rtts[4] = 200
tick()
assert(rows[1].source=="Manual", "Mismatched provider must not override an older valid sample")
NauticusClassic.rtts[4] = 350.82333
NauticusClassic.GetKnownCycle = function() error("not available") end
tick()
assert(rows[1].source=="Manual")
local original, lines = print, {}
print = function(line) lines[#lines+1] = line end
transit.Report()
assert(#lines == 14 and lines[7]:find("Southshore") and lines[7]:find("12h ago"))
lines = {}
transit.Report("Boat")
assert(#lines == 9 and lines[3]:find("Ratchet"))
lines = {}
transit.Report("Zeppelin")
assert(#lines == 7 and lines[3]:find("Orgrimmar"))
print = original

-- Reaching the Durotar tower after an announcement should already have a
-- countdown. Accept emotes, preserve the other berth and ignore duplicates.
NauticusClassic = nil
realm, x, y, space = 29, 1800, -4649, 1
login()
assert(#rows == 0)
event(nil,"RAID_BOSS_EMOTE","The zeppelin to the Tirisfal Glades has arrived!",secret)
advance(2)
say("The zeppelin to Undercity has just arrived!")
x = 1310
advance(1)
assert(rows[1].status == "Leaves in ~57s" and not rows[2].source)
say("The zeppelin to Undercity or Grom'gol has arrived!")
assert(not rows[2].source, "ambiguous announcements must not set either timer")
say("The zeppelin to Grom’gol has departed!")
assert(rows[2].status == "Arrives in ~4m 04s" and rows[1].docked)

-- At Menethil the ship from Auberdine continues to Southshore.
x, y, space = -3711, -572, 0
advance(1)
say("The ship from Theramore will arrive soon.")
assert(not rows[1].source and not rows[2].source)
event(nil,"CHAT_MSG_RAID_BOSS_EMOTE","The ship from Auberdine has docked!")
assert(rows[1].destination == "Southshore" and rows[1].docked and not rows[2].source)
say("The boat to Theramore is now docked.")
assert(rows[2].docked)

-- Watch the final seconds of a ride to Ratchet, including the wrap through
-- cycle zero. The same speed along the pier must not resemble docking.
x,y,space = -1107,-3826,1
advance(1)
for _=1,7 do x = x+12 advance(1) end
assert(not rows[1].source)
for _,p in ipairs({{-1107,-3826},{-1095,-3819},{-1083,-3816},{-1071,-3817},{-1061,-3818},
    {-1051,-3821},{-1043,-3823},{-1035,-3826}}) do
    x,y = unpack(p)
    advance(1)
end
assert(rows[1].source == "Ride" and rows[1].status == "Arrives in ~8s")
advance(8)
assert(rows[1].docked)
login()
assert(rows[1].source == "Ride" and rows[1].docked)

-- A stationary player can learn from another rider's approach, but a
-- reused group slot or unreadable location must break the observation.
realm,x,y,space = 30,1310,-4649,1
local member, mx, my = "Rider"
GetNumGroupMembers = function() return 2 end
UnitGUID = function(unit) assert(unit == "party1") return member end
UnitPosition = function(unit)
    if unit == "party1" then return mx,my,secret,1 end
    return x,y,secret,space
end
transit = login()
local function incoming(interrupt)
    for i,p in ipairs({{1293,-4751},{1296,-4733},{1299,-4721},{1301,-4712},
        {1303,-4703},{1304,-4694},{1306,-4684},{1308,-4676}}) do
        mx,my = unpack(p)
        if i == 5 and interrupt then interrupt() end
        advance(1)
    end
end
incoming(function() member = "Other" end)
incoming(function() mx = secret end)
assert(not rows[1].source)
incoming()
assert(rows[1].source == "Group ride" and rows[1].status == "Arrives in ~8s" and not rows[2].source)
transit.Mark(rows[1])
advance(120)
incoming()
assert(rows[1].source == "Manual", "group sightings only fill missing clocks")
advance(21600)
incoming()
assert(rows[1].source=="Group ride" and not rows[1].stale, "A fresh group ride can correct an old estimate")
realm, clock = 31, 900000
saved.transit[31] = { [1]={at=clock-7*86400,phase=0,source="Manual"}, [2]={at=clock+1,phase=0} }
login()
assert(rows[1].status=="Arrives in ~2m 58s · older estimate" and rows[1].observed=="7d ago",
    "Use the full measured period across days, not the rounded display interval")
assert(not rows[2].source, "Future samples are invalid")
realm = nil
transit = login()
transit.Mark(rows[1])
realm = 32
advance(10)
login()
assert(rows[1].source=="Manual" and rows[1].status=="Leaves in ~50s", "Persist once the realm becomes available")
print("Verified transit calls, approach and departure learning, group rides, realm isolation and optional timings")
