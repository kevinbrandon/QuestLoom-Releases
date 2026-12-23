local addon = {}
for _, file in ipairs({"Router", "LootAvailability", "QuestieLocations", "GearPlanner", "GearRoute"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
local gear = addon.GearRoute
local function point(map, x, y)
    return {mapID=map, x=x, y=y, continentID=map == 4 and 2 or 1, worldX=x*1000, worldY=y*1000}
end
local player, changes = point(1,.1,.1), 0
gear.Init(point, function() return player end, function() changes=changes+1 end)
Enum = {UIMapType={Zone=3, Dungeon=4, Micro=5}}
C_Map = {GetMapInfo=function(id)
    if id==2 then return {name="Cellar",parentMapID=1,mapType=5} end
    if id==3 then return {name="The Deadmines",mapType=4} end
    return {name="Fields",mapType=3}
end}
local function pick(id, source)
    return {source=source, item={id=id, name="Item " .. id}}
end
local source = {kind="drop", mob="River beast", npcID=88}
local beast = pick(10, source)
assert(gear.Add({beast}):find("without a mapped source") and changes==0)
LibQuestieDB = {
    RequireContract=function() return true end, flavor={name="Forever"},
    Support={Get=function() return {private={areaIdToUiMapId="return {[11]=1,[12]=2,[13]=3,[14]=4}"}} end},
    Npc={spawns=function(id)
        assert(id==88)
        return {[11]={{50,10},{20,10},{10,10,1},{0,0},{-1,10}}, [13]={{11,10}}, [14]={{10,10}}}
    end},
    Object={spawns=function(id) assert(id==60) return {[12]={{70,10}}} end},
}
local eventPicks = {
    pick(289303,source), pick(288927,source), pick(7809,source),
    pick(91,{kind="drop",npcID=278256}),
    pick(92,{kind="drop",unit={kind=2,id=113768}}),
}
assert(gear.Add(eventPicks,1):find("0 added") and #gear.List()==0 and changes==0)
local chest = pick(12,{kind="drop",unit={kind=2,id=60,name="Chest"},drop={chanceLabel="10%"}})
local owned = pick(13,source)
owned.item.owned=true
local reward = pick(14,{kind="choice",quest={id=41,title="The crossing",order=3}})
local unmapped = pick(15,{kind="possible",quest={id=42}})
local function quest(id,x)
    local q=point(1,x,.1)
    q.kind, q.questIDs = "objective",{id}
    return q
end
assert(gear.Add({beast,beast,pick(11,source),chest,owned,unmapped},1):find("3 added"))
assert(changes==1 and #gear.List()==3 and not gear.Selected(13) and not gear.Selected(15))
local route = {quest(31,.4),quest(41,.9)}
gear.Insert(route,player)
assert(#route==4 and route[1].x==.2 and route[1].mapID==1 and route[1].label=="River beast")
assert(#route[1].gearItems==2 and #route[1].questIDs==0)
assert(route[3].mapID==2 and route[3].label=="Chest" and route[3].gearItems[1].rate=="10%")
route={quest(31,.4)}
route[1].manualNext=true
gear.Insert(route,player)
assert(route[1].questIDs[1]==31 and #route==3)
local party={}
addon.PartyPlan={Current=function() return party end, ControlsLocked=function() return false end}
gear.Insert(party,player)
assert(#party==0 and gear.Add({reward}):find("personal route") and not gear.Selected(14))
addon.PartyPlan=nil
local bag={}
C_Item={GetItemCount=function(id, bank) assert(bank) return bag[id] end}
issecretvalue=function(value) return value==77 end
bag[10],bag[11]=1,77
gear.Update()
assert(not gear.Selected(10) and gear.Selected(11))
gear.Remove(gear.List())
assert(gear.Add({reward}):find("1 added"))
route={quest(30,.3),quest(31,.4),quest(41,.9)}
route[1].taxiContinuation=true
gear.Insert(route,player)
assert(#route==3 and route[1].questIDs[1]==30 and route[2].questIDs[1]==41 and route[2].gearItems[1].id==14)
route={quest(31,.4),quest(42,.9)}
route[2].pickups={{questID=41}}
gear.Insert(route,player)
assert(#route==2 and route[1].gearItems[1].id==14)
gear.Update(41)
assert(#gear.List()==0)
do
    local worn, info, requested = {}, {}, {}
    GetInventoryItemID = function(_, slot) return worn[slot] end
    UnitLevel = function() return 20 end
    C_PlayerInfo = {CanUseItem=function(id) return id ~= 109 end}
    C_Item.GetItemInfo = function(id)
        local data = info[id]
        if data then return "Item", id, 2, data[2], data[4] or 1, "", "", 1, "INVTYPE_" .. data[1] end
    end
    C_Item.GetItemStats = function(id) return {ITEM_MOD_AGILITY_SHORT=info[id][3]} end
    C_Item.RequestLoadItemDataByID = function(id) requested[id] = (requested[id] or 0) + 1 end
    local function target(id, loc, score)
        local entry = pick(id, source)
        entry.item.loc, entry.item.score = loc, score
        return entry
    end
    local boots, helm = target(101,"FEET",10), target(102,"HEAD",15)
    gear.Add({boots,helm},1)
    worn[8], worn[1] = 103, 104
    info[103], info[104] = {"FEET",11}, {"HEAD",14}
    gear.Update()
    local planned = {}
    gear.Insert(planned,player)
    assert(#planned==1 and #planned[1].gearItems==1 and planned[1].gearItems[1].id==102)
    worn[1] = 77
    gear.Update()
    assert(gear.Selected(102), "A hidden item is not evidence of an upgrade")
    worn[1] = 105
    gear.Update()
    gear.Update()
    assert(gear.Selected(102) and requested[105]==1)
    info[105] = {"HEAD",15}
    gear.ItemLoaded(104,true)
    assert(gear.Selected(102))
    gear.ItemLoaded(105,true)
    assert(#gear.List()==0, "An equipped tie makes the target redundant")

    gear.Add({target(106,"FINGER",4)},1,nil,"Agility")
    worn[11], worn[12] = 107, 108
    info[107], info[108] = {"FINGER",12,6}, {"FINGER",25,2}
    gear.Update()
    assert(gear.Selected(106), "The second ring slot is still an Agility upgrade")
    info[108][3] = 5
    gear.Update()
    assert(not gear.Selected(106))

    gear.Add({target(120,"2HWEAPON",9)},1,nil,"Agility")
    worn[16], worn[17] = 121, 122
    info[121], info[122] = {"WEAPON",20,5}, {"HOLDABLE",20,3}
    gear.Update()
    assert(gear.Selected(120))
    info[122][3] = 5
    gear.Update()
    assert(not gear.Selected(120), "Compare both hands for a two-handed stat target")

    worn = {}
    gear.Add({boots},1)
    info[109], info[110], info[111] = {"FEET",25}, {"FEET",25,nil,21}, {"FEET",9}
    info[113] = {"FEET",10}
    local before = {{items={{id=103}}}}
    local after = {{items={{id=109},{id=110},{id=111},{id=103},{id=113}}}}
    gear.BagsChanged(before,after)
    assert(gear.Selected(101), "Ignore rearranged, unusable, level-locked, tied and weaker items")
    local fresh = {{items={{id=112}}}}
    gear.BagsChanged(after,fresh)
    assert(gear.Selected(101) and requested[112]==1)
    info[112] = {"FEET",12}
    gear.ItemLoaded(112,true)
    assert(not gear.Selected(101), "New wearable loot can replace a target before equipping")
    gear.Add({boots},1)
    gear.Update()
    assert(gear.Selected(101), "A new selection starts with a fresh bag baseline")
    gear.BagsChanged(fresh, nil)
    assert(gear.Selected(101))
    gear.BagsChanged(nil, before)
    assert(not gear.Selected(101), "An incomplete bag scan cannot hide loot from the next full scan")

    gear.Add({target(114,"FEET",4)},1,nil,"Agility")
    info[115], info["item:115:variant"] = {"FEET",20,2}, {"FEET",20,6}
    gear.BagsChanged({}, {{items={{id=115,link="item:115:variant"}}}})
    assert(not gear.Selected(114), "Read the actual stat roll on the new item")
end
local dungeon = "instance:The Deadmines"
player=point(3,.1,.1)
assert(gear.Add({beast},nil,dungeon):find("1 added"))
route={}
gear.Insert(route,player)
assert(#route==0)
gear.Insert(route,player,dungeon,dungeon)
assert(#route==1 and route[1].mapID==3 and route[1].x==.11)
print("Verified mapped gear sources, route insertion, reward promotion, party isolation, ownership and dungeon scope")
