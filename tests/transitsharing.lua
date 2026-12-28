-- Simulate separate addon sessions using only the in-game wire format.
local clock, secret, callbacks, packets = 100000, {}, {}, {}
local guild, party, raid, locked = true, false, false, false
local x,y,space = 1310,-4649,1
local prefix = "QuestLoomTime1"
issecretvalue = function(v) return v == secret end
GetTime = function() return clock-99000 end
GetServerTime = function() return clock end
_G.GetRealmID = function() return 27 end
_G.IsInGuild = function() return guild end
IsInGroup = function() return party or raid end
IsInRaid = function() return raid end
UnitPosition = function() return x,y,0,space end
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function(name) assert(name == prefix) return 0 end,
    InChatMessagingLockdown = function() return locked end,
    SendAddonMessage = function(name, body, channel)
        packets[#packets+1] = {name,body,channel,"Other-Realm"}
        return 0
    end,
}
C_Timer = {
    NewTicker = function(_,fn) return fn end,
    After = function(delay,fn)
        assert(delay > 0 and delay < 18)
        callbacks[#callbacks+1] = fn
    end,
}
local listener
CreateFrame = function()
    return {
        RegisterEvent = function(self,name) self[name] = true end,
        SetScript = function(self,_,fn)
            assert(self.CHAT_MSG_ADDON)
            listener = function(...) fn(self,"CHAT_MSG_ADDON",...) end
        end,
    }
end
local function client(saved,options)
    local addon, unit = {}, {saved=saved or {},options=options or {}}
    assert(loadfile("TransitSources.lua"))("QuestLoom", addon)
    assert(loadfile("TransitRide.lua"))("QuestLoom", addon)
    assert(loadfile("Transit.lua"))("QuestLoom",addon)
    unit.api = addon.Transit
    unit.api.Init(unit.saved,unit.options,function(rows) unit.rows = rows end)
    unit.receive = listener
    return unit
end
local function flush()
    local work = callbacks
    callbacks = {}
    for _, fn in ipairs(work) do fn() end
end
local observer = client()
assert(observer.options.transitSharing)
observer.api.Tick()
assert(#packets == 2 and packets[1][2]=="Q|27|1|0" and packets[2][2]=="Q|27|2|0")
packets = {}
observer.api.Mark(observer.rows[1])
flush()
assert(#packets == 1 and packets[1][2]=="T|27|1|100000|0" and packets[1][3]=="GUILD")

-- The witness can leave port and reload. Repeated questions only queue one
-- reply and the recipient uses the original timestamp, including network delay.
local witness = client(observer.saved)
local waiting = client()
clock, packets = clock+30, {}
waiting.api.Tick()
waiting.api.Tick()
assert(#packets == 2)
local query = packets[1]
x,y = 0,0
witness.api.Tick()
witness.receive(unpack(query))
witness.receive(unpack(query))
witness.receive(unpack(packets[2]))
assert(#callbacks == 1)
flush()
assert(#packets == 3 and packets[3][2] == "T|27|1|100000|0")
x,y,clock = 1310,-4649,clock+3
waiting.receive(unpack(packets[3]))
waiting.api.Tick()
assert(waiting.rows[1].source == "QuestLoom guild" and waiting.rows[1].status == "Leaves in ~27s")
assert(not waiting.rows[2].source and not waiting.saved.transit[27][1])
assert(waiting.saved.transit[27].shared[1].at == 100000)
waiting = client(waiting.saved)
waiting.api.Tick()
assert(waiting.rows[1].source=="QuestLoom guild" and waiting.rows[1].status=="Leaves in ~27s")
assert(#packets==4 and packets[4][2]=="Q|27|2|0", "Only the second route is still unknown on reload")
waiting.receive(unpack(query))
assert(#callbacks == 0, "Never relay a peer clock")
local secondWitness = client(observer.saved)
secondWitness.receive(unpack(query))
secondWitness.receive(unpack(packets[3]))
flush()
assert(#packets == 4, "An equally fresh answer suppresses duplicate replies")
x,y,space = 2074,298,0
waiting.api.Tick()
assert(waiting.rows[1].destination=="Orgrimmar" and waiting.rows[1].status=="Arrives in ~2m 39s")

-- Reject cross-realm, unsolicited channel, malformed, future, stale or secret values.
local function receive(body,channel)
    waiting.receive(prefix,body,channel or "GUILD","Other")
end
for _,body in ipairs({secret,"T|72|3|100000|0","T|27|3|100040|0","T|27|3|78433|0",
    "T|27|3|100000|335299","T|27|3|100000|-1","T|27|3|100000|0|","T|27|3|100000|1e9",
    "T|27|3|100000|" .. string.rep("0",120),"T|27|10|100000|0","T|27|3|100000"}) do
    receive(body)
end
for _,channel in ipairs({"WHISPER","PARTY","RAID","SAY",secret}) do receive("T|27|3|100000|0",channel) end
waiting.receive("OtherPrefix","T|27|3|100000|0","GUILD","Other")
waiting.receive(prefix,"T|27|3|100000|0","GUILD",secret)
waiting.api.Tick()
assert(not waiting.rows[2].source)
party = true
receive("T|27|3|100025|5000","PARTY")
receive("T|27|3|100024|0","GUILD")
waiting.api.Tick()
assert(waiting.rows[2].source=="QuestLoom party" and waiting.rows[2].status=="Leaves in ~47s")
raid = true
receive("T|27|3|100030|0","RAID")
waiting.api.Tick()
assert(waiting.rows[2].source=="QuestLoom raid" and waiting.rows[2].status=="Leaves in ~57s")

-- Personal observations win. Local corrections reach both active channels.
packets = {}
waiting.api.Mark(waiting.rows[2])
flush()
assert(#packets == 2 and packets[1][3] ~= packets[2][3])
for _,p in ipairs(packets) do
    assert(p[2]=="T|27|3|100033|0" and (p[3]=="GUILD" or p[3]=="RAID"))
end
clock = clock+1
receive("T|27|3|100034|90000")
waiting.api.Tick()
assert(waiting.rows[2].source=="Manual" and waiting.rows[2].status=="Leaves in ~59s")
clock = clock+100
waiting.api.Tick()
assert(waiting.rows[2].source=="Manual", "Keep our own observation of the same docking")
waiting.options.transitSharing = false
waiting.api.SettingsChanged()
assert(not waiting.rows[1].source and waiting.rows[2].source=="Manual")
receive("T|27|1|100033|0")
receive("Q|27|3|0")
waiting.api.Tick()
assert(not waiting.rows[1].source and #callbacks==0 and #packets==2)
packets = {}
waiting.options.transitSharing = true
waiting.api.SettingsChanged()
assert(#packets==0 and waiting.rows[1].source=="QuestLoom guild", "Re-enable the saved estimate without a new request")
receive("Q|27|3|0")
assert(#callbacks==1)
waiting.options.transitTimers = false
waiting.api.SettingsChanged()
flush()
assert(#packets==0 and #waiting.rows==0, "Recheck settings at send time")

-- A three-stop boat can be timed by a party member at another berth.
guild, raid, packets, clock = false, false, {}, 100034
x,y,space = -1103,-552,0
local boat = client()
boat.receive(prefix,"T|27|5|100000|202270","PARTY","Sailor")
boat.api.Tick()
assert(boat.rows[1].source=="QuestLoom party" and boat.rows[1].status=="Leaves in ~26s")
x,y,space = 6408,826,1
boat.api.Tick()
assert(boat.rows[1].status=="Arrives in ~1m 50s")
clock,locked,packets = 121600,true,{}
boat = client(boat.saved)
boat.api.Tick()
assert(boat.rows[1].source=="QuestLoom party" and boat.rows[1].status=="Arrives in ~7m 04s · older estimate",
    "Project across a reload from the original shared observation, including the three-stop offset")
assert(#packets==0, "No sends during lockdown")
locked,clock = false,clock+11
boat.api.Tick()
assert(packets[1][3]=="PARTY")
assert(packets[1][2]=="Q|27|5|100000", "Ask for a newer timing while still showing the estimate")
boat.receive(prefix,"T|27|5|121611|345800","PARTY","Sailor")
boat.api.Tick()
assert(not boat.rows[1].stale and boat.rows[1].status=="Leaves in ~1m 00s")
local oldWitness = client(observer.saved)
oldWitness.receive(prefix,"Q|27|1|0","PARTY","Sailor")
assert(#callbacks==0, "Never advertise an expired first-hand observation")
print("Verified silent QuestLoom dock sharing, original timestamps, duplicate suppression and opt-out")
