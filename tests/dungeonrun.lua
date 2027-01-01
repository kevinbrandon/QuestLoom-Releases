local addon = {PartyPlan={SharingWaypoints=function() end}}
for _, file in ipairs({"DungeonGuides","DungeonTiles","DungeonSpawns","DungeonRun"}) do
    assert(loadfile(file..".lua"))("QuestLoom",addon)
end
local names = {[11518]="Jergosh", [11519]="Bazzalan", [11520]="Other"}
local provider = {
    Npc={name=function(id) return names[id] end},
    dungeonEncounters={[389]={{n={11518},e=2734},{n={11519,11520}}}},
    encounterNames={[2735]={"Bazzalan",389},[11]={"Jergosh",33}},
}
addon.QuestieLocations = {
    Provider=function() return provider end, HasProvider=function() return true end,
    DungeonLabel=function() return "Ragefire Chasm" end,
}
local now, secret = 100, {}
function GetTime() return now end
function issecretvalue(x) return x == secret end
function UnitIsConnected(u) return u=="party1" end
local key = "ragefirechasm"
local zone = addon.DungeonTiles[key]
local run, db = addon.DungeonRun, {}
run.Enter(db,key)
local function yards(x,y)
    return zone.north-zone.height*y,zone.west-zone.width*x
end
function UnitPosition(unit)
    if unit == "player" then
        local n,w = yards(.1,.2)
        return n,w,3.2,389
    end
    return secret,secret,secret,secret
end
local instance = 389
C_Map = {
    GetBestMapForUnit=function() return 123 end,
    GetPlayerMapPosition=function() return {GetXY=function() return .2,.2 end} end,
    GetWorldPosFromMapPos=function() return instance,{GetXY=function() return yards(.9,.8) end} end,
}
run.Tick()
local x,y,z = run.Position("player",zone)
assert(math.abs(x-.1)<.001 and math.abs(y-.2)<.001 and z==3)
assert(math.abs(run.Position("party1",zone)-.9)<.001)
local saved = run.Active(zone)
assert(saved.revision==2 and not saved.seen[20*60+31], "No trail between separate observations")
run.Receive("party1","389,M,100,200")
assert(saved.revision==2, "Live coordinates have priority")
instance, now = 33, now+2
UnitPosition=function() error("unavailable") end
run.Tick()
assert(select(4,run.Position("player",zone))=="Last known" and not run.Position("party1",zone))
run.Receive("party1","33,L,100,200")
run.Receive("party1","389,M,65536,200")
run.Receive("party1","bad")
assert(not run.Position("party1",zone) and saved.revision==2)
run.Receive("party1","389,L,100,200")
assert(run.Position("party1",zone))
now = now+6
assert(not run.Position("party1",zone))
run.Enter(db,nil)
run.Enter(db,key)
run.Arrive()
run.RosterChanged()
local entryX, entryY = run.Position("player",zone)
assert(entryX>.6 and entryY<.25 and select(4,run.Position("player",zone))=="Entrance estimate")
local revision = saved.revision
function GetUnitSpeed() return 7 end
function GetPlayerFacing() return math.pi/2 end
for _=1,16 do now=now+.25 run.Tick() end
local estimatedX, estimatedY = run.Position("player",zone)
assert(math.abs((entryX-estimatedX)*zone.width-20)<.001 and math.abs(estimatedY-entryY)<.001)
assert(saved.revision==revision, "An estimate must not clear fog")
now = now+61
assert(select(4,run.Position("player",zone))=="Last estimate")
run.Encounter("ENCOUNTER_END",2734,"Jergosh",0)
run.Encounter("BOSS_KILL",11,"Jergosh")
assert(select(2,run.Status(zone))==0)
run.Encounter("ENCOUNTER_END",2734,secret,1)
run.Encounter("BOSS_KILL",2734,"Jergosh")
assert(select(2,run.Status(zone))==1)
run.Encounter("BOSS_KILL",2735,"Localized name")
local killed, count, total = run.Status(zone)
assert(killed[11518] and killed[11519] and killed[11520] and count==2 and total==2)

run.Enter(db,nil)
assert(loadfile("DungeonRun.lua"))("QuestLoom",addon)
run = addon.DungeonRun
run.Enter(db,key)
run.Arrive(true)
assert(select(4,run.Position("player",zone))=="Last estimate" and run.Position("player",zone)<.5)
local entryCell = math.floor(entryY*40)*60+math.floor(entryX*60)+1
assert(run.Active(zone)==saved and select(2,run.Status(zone))==2 and saved.seen[entryCell])
run.Encounter("ENCOUNTER_START",2734,"Jergosh")
assert(run.Active(zone)~=saved and not next(db.dungeonRun.seen) and select(2,run.Status(zone))==0)
function GetNumLootItems() return 2 end
function GetLootSourceInfo(i)
    if i==1 then return secret end
    return "Creature-0-1-389-1-11519-0000000"
end
run.Loot()
assert(select(2,run.Status(zone))==1 and select(4,run.Position("player",zone))=="Last loot")
now = now+31
assert(select(4,run.Position("player",zone))=="Last estimate")
_G.INSTANCE_RESET_SUCCESS = "%s has been reset."
run.SystemMessage("Deadmines has been reset.")
assert(select(2,run.Status(zone))==1)
run.SystemMessage("Ragefire Chasm has been reset.")
assert(not next(db.dungeonRun.seen) and select(2,run.Status(zone))==0)
run.Arrive()
now = now+1
UnitPosition=function() return zone.north-zone.height*.3,zone.west-zone.width*.4,7,389 end
run.Tick()
assert(math.abs(run.Position("player",zone)-.4)<.001 and select(4,run.Position("player",zone))==nil)
run.Enter(db,nil)
now = now+1801
run.Enter(db,key)
assert(not next(db.dungeonRun.seen))
print("Verified dungeon exploration, coordinate restrictions, encounter deduplication, loot, reload and reset")
