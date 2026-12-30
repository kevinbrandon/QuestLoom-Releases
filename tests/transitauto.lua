local addon = {}
for _, name in ipairs({"TransitSources","TransitRide","Transit"}) do
    assert(loadfile(name .. ".lua"))("QuestLoom",addon)
end
local now, x,y,space, speed = 100000,2074,298,0,0
local event, rows, callbacks, prefixes = nil,nil,{},{}
GetServerTime = function() return now end
GetTime = GetServerTime
GetUnitSpeed = function() return speed end
UnitPosition = function() return x,y,0,space end
_G.GetRealmID = function() return 7 end
_G.GetNormalizedRealmName = function() return "Realm" end
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix=function(p) prefixes[p]=true return true end,
    SendAddonMessage=function() error("Passive readers must never send") end,
}
CreateFrame = function()
    return {RegisterEvent=function() end, SetScript=function(_,_,f) event=f end}
end
C_Timer = {NewTicker=function() end}
local settings, account = {transitSharing=false},{}
local transit = addon.Transit
transit.Init(account,settings,function(docks) rows=docks end)
local function tick(dt)
    now = now+(dt or 1)
    transit.Tick()
end
local function hear(prefix,body,sender)
    event(nil,"CHAT_MSG_ADDON",prefix,body,"YELL",sender or "Rider-Realm")
end
local function report(at, arrival)
    hear("FTrans2",("A|1|2|%.3f|%.3f|5"):format(arrival or at-10,at))
end
tick(0)
report(now)
tick()
assert(not rows[1].source and not prefixes.FTrans2)
settings.transitPeers=true
transit.SettingsChanged()
assert(prefixes.DockWatch2 and prefixes.FTrans2)
hear("FTrans2","A|1|2|99999|100000|5","Rider-Other")
report(now-7200)
report(now+5)
hear("DockWatch2","D;0;2063;296;1;1314;-4659;99990;104;220")
tick()
assert(not rows[1].source)
report(now)
tick()
assert(rows[1].source=="ForeverTransport peer" and rows[1].docked and not rows[2].source)
hear("DockWatch2","D;0;2063;296;1;1314;-4659;100003;104;356.3;;;")
tick()
assert(rows[1].conflict and not rows[1].source and not account.transit[7][1])
settings.transitPeers=false
transit.SettingsChanged()
assert(not rows[1].source and not rows[1].conflict)
local lookups, age, arrival, departure = 0,15,45,105
_G.DockWatchAPI = {
    GetAPIVersion=function() return 1 end, IsReady=function() return true end, Now=GetTime,
    RegisterCallback=function(_,name,fn) callbacks[name]=fn end,
    GetRoutes=function()
        lookups=lookups+1
        return {{stable=true,endpoints={{id="A",place="tirisfal-glades"},{id="B",place="durotar"}},
            directions={{id="AB",from="A",to="B",period=356.29,lanes=1,departs=true}}}}
    end,
    GetNextDeparture=function(dir)
        assert(dir=="AB")
        return {state="scheduled",directionId="AB",endpointId="A",departsIn=departure,confirmedAt=now-age}
    end,
    GetNextArrival=function(ep)
        assert(ep=="A")
        return {state="scheduled",endpointId="A",arrivesIn=arrival,confirmedAt=now-age,approximate=true}
    end,
}
tick()
assert(rows[1].source=="DockWatch" and rows[1].approximate and rows[1].status=="Arrives in ~45s")
tick()
assert(lookups==1 and rows[1].status=="Arrives in ~44s" and not rows[2].source)
arrival,departure=312,16
callbacks.ROUTE_UPDATED("ROUTE_UPDATED",{})
tick()
assert(rows[1].status=="Leaves in ~16s" and rows[1].docked)
transit.Mark(rows[1])
tick()
assert(rows[1].source=="Manual")
callbacks.RESTART_UPDATED("RESTART_UPDATED",{at=now})
tick()
assert(not rows[1].source)
_G.DockWatchAPI=nil
settings.transitPeers=true
transit.SettingsChanged()
local uid="4"
_G.GetRealZoneText=function() return "Tower" end
UnitGUID=function(unit) return "Creature-0-1-0-"..uid.."-"..unit end
tick()
report(now)
tick()
assert(rows[1].source)
uid="7"
tick()
assert(not rows[1].source)
-- Moving on foot and an unrelated teleport are not rides.
speed=7
for _=1,4 do x=x+7 tick() end
x,speed=2074,0
tick()
for _=1,3 do tick() end
x=x+85
tick()
assert(not rows[1].source)
x=2074
for _=1,4 do tick() end
for _=1,3 do x=x+7 tick() end
assert(rows[1].source=="Ride" and not rows[2].source)
-- Ratchet to Booty Bay, moving on deck from the outset. No stationary
-- departure time, so learn from the settling time at the far dock.
x,y,space=-1008,-3840,1
event(nil,"PLAYER_LEAVING_WORLD")
event(nil,"PLAYER_ENTERING_WORLD")
tick()
for _=1,4 do x,y=x+6,y-6 tick() end
assert(not rows[1].source)
x,y=-500,-4200
tick(40)
event(nil,"PLAYER_LEAVING_WORLD")
event(nil,"PLAYER_ENTERING_WORLD")
x,y,space=-14318,570,0
tick(59)
for _=1,4 do x=x+9 tick() end
for _=1,3 do tick() end
assert(rows[1].source=="Ride" and rows[1].status=="Leaves in ~58s")
print("Verified passive peer reports, provider events, resets, layer changes and cross-map rides")

settings.transitTimers = false
transit.SettingsChanged()
x,y,space,speed = -1008,-3840,1,0
assert(transit.OnTransport())
tick()
assert(transit.OnTransport(), "A stationary boat at Ratchet must stay quiet")
x,y,space = 1310,-4649,1
tick()
assert(transit.OnTransport(), "A stationary zeppelin at Orgrimmar must stay quiet")
for _=1,6 do
    x=x+18
    tick()
    assert(transit.OnTransport(), "World movement without walking suggests a moving deck")
end
for _=1,4 do tick() transit.OnTransport() end
assert(not transit.OnTransport(), "Resume on stable ground away from the dock")
