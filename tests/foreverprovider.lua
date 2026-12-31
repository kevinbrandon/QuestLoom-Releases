-- Synthetic compact schema. No third-party database contents required.
local addon = {}
for _, file in ipairs({"Router","LootAvailability","DropRates","ForeverProvider","QuestieLocations"}) do
    assert(loadfile(file..".lua"))("QuestLoom",addon)
end
local db = addon.QuestieLocations
_G.C_Timer = {After=function(_,fn) fn() end}
_G.UnitFactionGroup = function() return "Alliance" end
_G.C_QuestLog = {}
_G.C_Map = {GetMapInfo=function() return {name="Local",mapType=3} end}
_G.Enum = {UIMapType={Zone=3}}
local function point(map,x,y) return {mapID=map,x=x,y=y,continentID=1,worldX=x*100,worldY=y*100} end
local start = point(101,.5,.5)
local raw = {
    npc={[31]={"Guard","Smith",10,12,0},[32]={"Boss"},[33]={"Grunt"}},
    obj={[41]={"Chest"}}, nfac={[31]="A",[33]="H"}, nsvc={[31]="rv"},
    spm={c31={[101]={415,530,0,0}},o41={[101]={225,355}},c33={[101]={500,500}}},
    item={[71]={"Crown",2,1,10,4,1},[72]={"Cloth"},[73]={"Plans"},[74]={"Stone"}},
    quest={[1]={"First",5,1},[2]={"Second",7,2},[3]={"Gone"},[4]={"Letter"}},
    qg={[1]={"c31"},[2]={"o41"}},qe={[1]={"c33","c31"}},qgone={[3]=1},start={[72]=4},
    qx={[1]={[7]=2,[10]={71},[11]=9},[2]={[3]={1},[8]={31},[11]=2437}},
    drop={[71]={31,7500}},odrop={[72]={41,1500}},rew={[71]={1}},vend={[73]={31}},
    recipe={[42]={i={73}}},inst={[800]={a={2437},b={{n={32},i={74}}},q={2}}},
}
_G.ForeverDB=raw
_G.ForeverDBAPI={VERSION=1,SCHEMA=2,GetDrops=function(item)
    if item==71 then return {{source="c31",chance=.75,looted=500,emptyCorpses=.25,recent={chance=.4,looted=20}}} end
    return {}
end}
raw.resp={c31=75,c32=5000}
assert(not db.Provider() and not addon.ForeverProvider.Respawn(31))
_G.ForeverDBAPI.SCHEMA=1
local p = assert(db.Provider())
assert(addon.ForeverProvider.Respawn(31)==75 and not addon.ForeverProvider.Respawn(32))
raw.qrw = {[1]={0,120,{71},{72}}}
assert(p.Quest.guaranteedItems(1)[1]==72 and not p.Quest.guaranteedItems(2))
assert(db.Source=="ForeverDB" and p.Item.class(71)==4 and p.Item.teachesSpell(73)==42)
assert(p.Item.questRewards(71)[1]==1 and p.Item.vendors(73)[1]==31 and p.Npc.npcFlags(31)==16388)
assert(not db.IsEventVendor(31) and db.IsEventVendor(15012) and db.IsEventVendor(15011))
raw.nevent={[31]={4,5},[32]={}}
assert(db.IsEventVendor(31) and not db.IsEventVendor(32) and not db.IsEventVendor(33))
raw.nevent=nil
assert(p.Quest.startedBy(4)[3][1]==72 and #p.Quest.GetAllIds()==3 and not p.Quest.GetAll(3,{"name"}))
assert(db.FindQuestStart(2,start,point).x==.225 and db.FindTurnIn(1,start,point).x==.415)
assert(db.KnownPrerequisites(2)[1]=="First" and db.MatchesDungeon("ragefirechasm",2))
assert(p.Quest.objectives(1)[3][1][1]==71 and p.Quest.objectives(2)[1][1][1]==31)
assert(#db.TrackedCreatureSpawns(101,31)==1 and db.GatheringSpawns(101,41)[1].y==.355)
_G.C_QuestLog.GetQuestObjectives = function() return {{type="item",text="0/2 Crown",finished=false,numFulfilled=0,numRequired=2}} end
raw.nfac[31]="AH"
raw.seenq={c31={[71]={12,40}}}
local spawn=assert(db.GetObjectives(1,101,true)[1]).spawn
assert(spawn and spawn.credit==.3 and not spawn.assumed)
do
    local function Rate(id, index, target)
        local stop = {kind="objective", difficulty="yellow", objectiveIndex=index, npcID=target}
        addon.Router.AssessDifficulty(stop, {level=10}, addon.Router.DifficultyProfile(id))
        return stop
    end
    local ordinary = Rate(1)
    assert(ordinary.difficultyReason == "Yellow · Enemy Lv 12 · 2 items left")
    raw.seenq.c31[71] = {32,40}
    assert(Rate(1).difficultyKey < ordinary.difficultyKey, "A higher known drop chance takes less work")
    raw.seenq.c31[71] = {12,40}
    raw.npc[31][5] = 1
    local elite = Rate(1)
    assert(ordinary.difficultyKey < elite.difficultyKey and elite.difficultyReason:find("Elite"))
    raw.drop[71]={31,7500,33,4000}
    assert(not Rate(1).difficultyReason:find("Elite"), "A possible elite dropper is insufficient")
    assert(Rate(1,nil,31).difficultyReason:find("Elite"))
    raw.npc[31][5], raw.drop[71] = 0, {31,7500}
end
-- A native farming marker can sit between several recorded creature types.
-- The first drop entry is in a different part of the zone.
raw.drop[71]={31,7500,33,4000}
do
    local original = C_QuestLog.GetQuestObjectives
    raw.quest[837]={"Mixed objectives",10,5}
    raw.qx[837]={[8]={31,33},[9]={41},[10]={71}}
    local rows = {{type="item",text="0/2 Crown",finished=false}, {type="monster",text="1/1 Guard slain",finished=true},
        {type="object",text="Open Chest",finished=false}, {type="monster",text="0/3 Grunt slain",finished=false}}
    C_QuestLog.GetQuestObjectives = function() return rows end
    local targets = assert(db.ObjectiveTargets(837,start,point,db.NewObjectivePass(101,point)))
    assert(#targets == 3 and targets[1].index == 1 and targets[1].label == "Crown", "One item pin across several sources")
    assert(targets[2].index == 3 and targets[2].locationKind == "interact" and targets[3].index == 4)
    assert(targets[3].npcID == 33 and targets[3].label == "Grunt", "Match live rows independently of database order")
    raw.npc[33][5] = 2
    local profile = addon.Router.DifficultyProfile(837)
    local function Rate(index)
        local stop = {kind="objective", difficulty="green", objectiveIndex=index}
        addon.Router.AssessDifficulty(stop, {level=10}, profile)
        return stop
    end
    assert(Rate(4).difficultyReason == "Green · Elite · 3 kills left")
    assert(Rate(3).difficultyKey < Rate(4).difficultyKey and not Rate(3).difficultyReason:find("Elite"))
    assert(Rate(nil).difficultyReason == "Green · Elite · 6 steps left", "Ignore completed kills")
    raw.npc[33][5] = nil
    assert(not db.ObjectiveTargets(838,start,point,db.NewObjectivePass(101,point)))
    raw.quest[837], raw.qx[837], C_QuestLog.GetQuestObjectives = nil, nil, original
end
local marker = point(101,.51,.49)
assert(not db.QuestNPC(1,"objective"), "No arbitrary species without a waypoint")
assert(db.QuestNPC(1,"objective",marker)==33, "Choose the local drop source for an item waypoint")
assert(not db.QuestNPC(1,"objective",point(102,.51,.49)), "Never borrow a different zone's creature")
assert(not db.QuestNPC(1,"objective",point(101,.9,.9)), "A remote source cannot identify this site")
raw.odrop[71]={41,1000}
assert(not db.QuestNPC(1,"objective",marker), "A possible object source leaves the marker ambiguous")
raw.odrop[71]=nil
raw.drop[71]={31,7500}
raw.seenq=nil
assert(db.GetObjectives(1,101,true)[1].spawn.assumed)
local projected = 0
_G.CreateVector2D = function(x,y) return {x=x,y=y} end
_G.C_Map.GetMapInfo = function(map) return {mapType=map==201 and 2 or 3,name="Local"} end
_G.C_Map.GetMapInfoAtPosition = function(map,x,y)
    assert(map==201 and x==.44 and y==.27)
    return {mapID=101}
end
_G.C_Map.GetMapPosFromWorldPos = function(world,pos,override)
    if not override then return 201,{GetXY=function() return .44,.27 end} end
    assert(override==101)
    projected = projected+1
    assert(world==0 and pos.x==-100 and pos.y==23)
    return 101,{GetXY=function() return .34,.56 end}
end
raw.spw={c32={{0,-100,23}},c34={{1,5555,5500}}}
raw.umaa={[1]={101,0,3,0,0,1,1,-120,20,0,-80,40,0}}
raw.npc[34]={"Far"}
-- Recreate the adapter after adding the optional world coordinate index.
assert(loadfile("QuestieLocations.lua"))("QuestLoom",addon)
db=addon.QuestieLocations
local units, loot
local function current() return true end
local function save(list) units=list end
local function drops(list) loot=list end
assert(db.ScanAreaLootUnits(101,current,save) and #units==4 and projected==1)
assert(math.abs(db.TrackedCreatureSpawns(101,32)[1].x-.34)<1e-8)
assert(db.ScanUnitDrops(units,current,drops))
local rate=loot["npc:31"][71]
assert(rate.sample==20 and math.abs(rate.chance-.3)<1e-8 and loot["object:41"][72])
assert(db.ScanDungeonLootUnits("ragefirechasm",nil,current,save) and #units==1 and units[1].id==32)
assert(db.ScanUnitDrops(units,current,drops) and loot["npc:32"][74]==true)
-- Treasure pin coverage is partial even when a chest already has map pins.
do
    assert(loadfile("Gathering.lua"))("QuestLoom",addon)
    raw.obj[106319], raw.obj[2844] = {"Battered Chest"}, {"Battered Chest"}
    raw.spm.o106319 = {[101]={340,560,700,210}}
    raw.spm.o2844 = {[102]={520,330}}
    raw.spw.o106319 = {{0,-100,23,-110,24,-300,23},{1,-100,23}}
    raw.spw.o2844 = {{0,-115,25}}
    local calls, sounds = 0, 0
    C_Map.GetMapPosFromWorldPos = function(world,pos)
        calls = calls+1
        assert(world==0 and pos.x>=-120)
        local x = ({[-100]=.3404,[-110]=.52,[-115]=.61})[pos.x]
        return 101,{GetXY=function() return x,.56 end}
    end
    assert(#db.GatheringSpawns(101,106319)==2 and calls==0, "Regular gathering stays unchanged")
    _G.PlaySoundFile = function() sounds=sounds+1 return true end
    addon.Gathering.Configure({})
    local near = addon.Gathering.GetTreasures(start,point,0)
    assert(#near==4 and calls==3 and sounds==1, "Combine map and server pins and merge rounded duplicates")
    local xs = {}
    for _,pin in ipairs(near) do xs[math.floor(pin.x*10000+.5)] = true end
    assert(xs[3404] and xs[5200] and xs[6100] and xs[7000])
    addon.Gathering.GetTreasures(point(101,.51,.5),point,10)
    assert(calls==3 and sounds==1, "Movement reuses the treasure cache")
    C_Map.GetMapPosFromWorldPos = nil
    assert(#db.GatheringSpawns(101,106319,true)==2, "Map pins work without projection")
end
local old = {Item={GetAllIds=function() return {71,75} end,npcDrops=function() return {31,34} end},
    Npc={name=function() return "Fallback" end},Quest={GetAll=function() return {"Old"} end}}
local both = addon.ForeverProvider.Build(old,{})
assert(#both.Item.GetAllIds()==5 and #both.Item.npcDrops(71)==2 and raw.drop[71][2]==7500)
assert(both.Npc.name(31)=="Guard" and both.Npc.name(35)=="Fallback" and both.Quest.GetAll(8,{"name"})[1]=="Old")
assert(not both.Quest.GetAll(3,{"name"}))
-- From the Orgrimmar bank the nearest recorded Dig Rat pin used to win
-- over the actual quest area in the southern Barrens.
do
    raw.npc[3444]={"Dig Rat",nil,1,1,0}
    raw.item[5051]={"Dig Rat"}
    raw.quest[862]={"Dig Rat Stew",23,15}
    raw.qx[862]={[10]={5051},[11]=-304}
    raw.drop[5051]={3444,10000}
    raw.spm.c3444={[1454]={490,690},[1413]={470,850,490,830}}
    raw.spm.c33={[1454]={490,690}}
    C_QuestLog.GetQuestObjectives=function()
        return {{type="item",text="0/8 Dig Rat",numFulfilled=0,numRequired=8,finished=false}}
    end
    local pass=db.NewObjectivePass(1454,point)
    assert(#db.GetObjectives(862,1454,true,pass)==0 and #db.GetObjectives(862,1413,true,pass)==2)
    local target=assert(db.FindObjectiveWaypoint(862,point(1454,.494,.689),point,pass))
    assert(target.mapID==1413 and target.y>.8)
    local npc=db.Provider().Npc
    assert(not npc.inAreas(3444,{[-1454]=true}) and npc.inAreas(3444,{[-1413]=true}))
    assert(npc.inAreas(33,{[-1454]=true}) and raw.spm.c3444[1454][1]==490)
end
print("ForeverDB standalone quests, services, drops, instances and mixed fallback verified")
