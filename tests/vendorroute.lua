local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
assert(loadfile("TravelPlanner.lua"))("QuestLoom", addon)
assert(loadfile("VendorRoute.lua"))("QuestLoom", addon)
local vendor = addon.VendorRoute
Enum = {BagIndex={ReagentBag=5}, UIMapType={Zone=3}}
_G.NUM_TOTAL_BAG_FRAMES = 5
C_Map = {GetMapInfo=function(id) return {mapType=3,name="Zone " .. id} end}
local function point(id, x, y)
    return {mapID=id,x=x,y=y,continentID=id==90 and 2 or 1,worldX=x*1000,worldY=y*1000}
end
local player = point(10,.1,.2)
local function quest(id, x)
    local stop = point(10,x,.2)
    stop.questIDs, stop.kind = {id}, "objective"
    return stop
end
local first, second = quest(101,.25), quest(102,.60)
local candidates = {[101]=first,[102]=second}
local objectives = {
    [101]={{numFulfilled=0,numRequired=5,type="monster"}},
    [102]={{numFulfilled=0,numRequired=10,type="monster"},{numFulfilled=0,numRequired=3,type="item"}},
}
C_QuestLog = {GetQuestObjectives=function(id) return objectives[id] end}

local free, general, itemID = 2, 1, 27
local locked, noValue, protected, questItem = false, false, false, false
local questTitles = {}
addon.InventoryFavorites = {IsFavorite=function() return protected end}
addon.QuestItems = {Get=function() return {questTitlesByItem=questTitles} end}
C_Container = {
    GetContainerNumSlots = function(bag)
        assert(bag~=5, "Ignore the reagent bag entirely")
        return ({[0]=16,[1]=8,[2]=10})[bag] or 0
    end,
    GetContainerNumFreeSlots = function(bag)
        if bag==0 then return free end
        if bag==1 then return general, 0 end
        if bag==2 then return 9, 32 end
    end,
    GetContainerItemInfo = function(bag, slot)
        assert(bag==0 or bag==1, "Only items in general-purpose bags can make room")
        if bag==0 and slot==1 then return {itemID=itemID, hasNoValue=noValue, isLocked=locked} end
    end,
    GetContainerItemQuestInfo = function() return {isQuestItem=questItem} end,
}
local sightings = {
    {mapID=10,x=.12,y=.25,name="Nearby merchant",possible=true},
    {mapID=10,x=.44,y=.20,name="On-route merchant",possible=true},
    {mapID=90,x=.10,y=.2,name="Unreachable merchant",possible=true},
}
local lookups = 0
addon.QuestieLocations.GetTownService = function(kind, maps)
    assert(kind=="VENDOR" and maps[10])
    lookups = lookups + 1
    return sightings
end
local saved, options, updates = {}, {}, 0
vendor.Init(saved, options, point, function() updates = updates + 1 end)
assert(options.vendorRouting)
local function plan(protect, start)
    local route = {first,second}
    vendor.Insert(route, candidates, start or player, protect)
    return route
end

do
    local oldSites, oldFree, oldGeneral = sightings, free, general
    -- Cutac lies 696 yards south while Skull Rock is the next destination.
    sightings = {{mapID=10,x=.1,y=.896,name="Cutac"}}
    for _, slots in ipairs({0, 1}) do
        free, general = slots, 0
        local stops = plan()
        assert(#stops == 2 and stops[1] == first, "Bag pressure cannot justify a detour away from Skull Rock")
    end
    sightings = {{mapID=10,x=.15,y=.2,name="Roadside merchant"}}
    local original = addon.Router.AccessibleJourney
    local direct = 20
    addon.Router.AccessibleJourney = function(from, to)
        if from == player and to == first then return direct end
        return 15
    end
    assert(plan()[1].vendorExtraSeconds == 10, "Accept exactly ten extra seconds")
    direct = 19.99
    assert(#plan() == 2, "Terrain can make a nearby merchant too costly")
    direct = nil
    assert(#plan() == 2, "No comparable direct leg")
    addon.Router.AccessibleJourney = original
    sightings, free, general = oldSites, oldFree, oldGeneral
end
local route = plan()
assert(#route==3 and route[1]==first and route[3]==second)
local stop = route[2]
assert(stop.kind=="vendor" and stop.label=="On-route merchant" and stop.possibleVendor and stop.vendorFree==3)
assert(stop.vendorExtraSeconds<.01 and addon.Router.StopReason(stop):find("3 free",1,true))
assert(#stop.questIDs==0 and stop.turnInCount==0 and stop.pickupCount==0)

free, general = 0, 0
vendor.InventoryChanged()
assert(updates==1)
route = plan()
assert(route[1].kind=="vendor" and route[1].label=="Nearby merchant" and route[2]==first and route[3]==second)
assert(addon.Router.StopReason(route[1])=="Bags full · sell items")
do
    local shop, other = route[1], stop
    assert(not vendor.UpdateVisits(shop, nil, {[shop]=80^2}), "Keep a distant destination on approach")
    assert(not vendor.UpdateVisits(shop, nil, {[shop]=40^2}))
    assert(not vendor.UpdateVisits(other, nil, {[other]=60^2}), "A replacement vendor inherits no visit")
    shop.vendorGiver = "1:2000"
    assert(not vendor.UpdateVisits(shop, nil, {[shop]=10^2}))
    local rebuilt = plan()[1]
    rebuilt.vendorGiver, rebuilt.recipeItems = shop.vendorGiver, {{id=6325}}
    local skipped
    addon.ProfessionRoutes = {Skip=function(site) skipped = site.vendorGiver end}
    assert(not vendor.UpdateVisits(rebuilt, nil, {}), "A missing distance is not a departure")
    assert(vendor.UpdateVisits(rebuilt, nil, {[rebuilt]=41^2}))
    assert(skipped=="1:2000" and #plan()==2, "Skip both parts of the combined visit")
    assert(not vendor.UpdateVisits(rebuilt, nil, {[rebuilt]=45^2}), "Only skip once")
    addon.ProfessionRoutes = nil
    vendor.ResetSkip()
end
route = plan(true)
assert(route[1]==first and route[2].kind=="vendor", "Preserve a chosen next quest while still routing the vendor")
vendor.Skip()
assert(#plan()==2, "Skip only suppresses the vendor")
vendor.ResetSkip()
assert(#plan()==3)
free = 8
vendor.InventoryChanged()
assert(updates==2, "Freeing bag space invalidates the active detour")
local queried = lookups
assert(#plan()==2 and lookups==queried)
free = 2
vendor.InventoryChanged()
assert(updates==3, "Dropping below the forecast triggers a new route")
assert(#plan()==3)
vendor.Skip()
free = 0
assert(#plan()==3, "A genuinely full bag can bring back a skipped forecast")

locked = true
assert(#plan()==2)
locked, protected = false, true
assert(#plan()==2)
protected, noValue = false, true
assert(#plan()==2)
noValue, questItem = false, true
assert(#plan()==2)
questItem, questTitles[itemID] = false, {"Active delivery"}
assert(#plan()==2)
questTitles[itemID] = nil
assert(#plan()==3)

-- Collection types with a stack started and completed objectives consume no new quest-item slots.
free = 1
objectives[102] = {
    {type="item", numFulfilled=1,numRequired=7},
    {type="item", numFulfilled=0,numRequired=4,finished=true},
}
objectives[101][1].numFulfilled = 3
assert(#plan()==2)
first.spawnPlan = {kills=5,exit=point(10,.27,.21)}
assert(plan()[1].kind=="vendor", "Count the encounter plan for a loot objective even without kill text")
first.spawnPlan = nil

-- A long drop hunt can fill ten slots across several passes. The first
-- enemies are 68 yards away, with a merchant just beyond them at 88.
do
    local oldSites, oldRows = sightings, objectives[101]
    free = 10
    sightings = {{mapID=10, x=.188, y=.2, name="Huntsman"}}
    objectives[101] = {{type="item", numFulfilled=6, numRequired=6, finished=true},
        {type="item", numFulfilled=0, numRequired=6}}
    local hunt = quest(101, .168)
    hunt.spawnPlan = {kills=55, firstPassKills=14.4, passes=4, exit=point(10,.09,.24)}
    local function Hunt()
        local stops = {hunt, second}
        vendor.Insert(stops, {[101]=hunt, [102]=second}, player)
        return stops
    end
    local stops = Hunt()
    assert(stops[1]==hunt and stops[2].label=="Huntsman" and stops[2].vendorFree==10)
    hunt.spawnPlan.exit = point(10,.50,.20)
    assert(Hunt()[1].kind == "vendor", "Do not move a sale to a leg that would require backtracking")
    free = 4
    assert(Hunt()[1].kind=="vendor", "Reserve one quest stack and three loot stacks before hunting")
    free = 0
    assert(Hunt()[1].kind=="vendor")
    free, sightings[1].x = 10, .13
    assert(Hunt()[1].kind=="vendor", "Sell first when the vendor is on the way to the quest")
    sightings, objectives[101] = oldSites, oldRows
end

sightings = {}
free = 0
assert(#plan()==2, "Leave the itinerary alone when no vendor is known")
do
    local timers, originalTimer = {}, _G.C_Timer
    _G.C_Timer = {After=function(delay, callback)
        assert(delay==1200)
        timers[#timers+1] = callback
    end}
    local oldVisit = {mapID=10,x=.101,y=.20,name="Javnir Nashak",giver="1:15012"}
    saved.vendorLocations["1:15012@10"] = oldVisit
    sightings = {
        {mapID=10,x=.102,y=.20,name="Javnir Nashak",npcID=15012,possible=true},
        {mapID=10,x=.103,y=.20,name="Wagner Hammerstrike",giver="1:15011",possible=true},
        {mapID=10,x=.19,y=.20,name="Permanent merchant",npcID=2719,possible=true},
    }
    assert(plan()[1].label=="Permanent merchant", "Ignore both festival pins and old visits before ranking")
    sightings[3] = nil
    assert(#plan()==2, "Do not detour to an unconfirmed event merchant")
    UnitGUID = function() return "Creature-0-0-0-0-15012-0001" end
    UnitName = function() return "Javnir Nashak" end
    vendor.ObserveMerchant(point(10,.15,.2))
    local live = plan()[1]
    assert(live.vendorGiver=="1:15012" and live.x==.15 and not live.possibleVendor)
    assert(saved.vendorLocations["1:15012@10"]==oldVisit, "Keep temporary sightings out of saved vendors")
    vendor.ObserveMerchant(point(10,.16,.2))
    timers[1]()
    assert(plan()[1].x==.16, "A newer visit supersedes the first timer")
    local before = updates
    timers[2]()
    assert(updates==before+1, "Refresh the full-bag route when a visit expires")
    assert(#plan()==2, "Expired visits must not reactivate historical festival locations")
    vendor.ObserveMerchant(point(10,.15,.2))
    vendor.Init(saved, options, point, function() end)
    assert(#plan()==2, "Temporary sightings end at reload")
    _G.C_Timer = originalTimer
    sightings = {}
    saved.vendorLocations["1:15012@10"] = nil
end
UnitGUID = function(unit) assert(unit=="npc"); return "Creature-0-0-0-0-2719-0001" end
UnitName = function(unit) assert(unit=="npc"); return "Visited merchant" end
vendor.ObserveMerchant(point(10,.2,.2))
assert(saved.vendorLocations["1:2719@10"].name=="Visited merchant")
vendor.Init(saved, options, point, function() end)
local noQuests = {}
vendor.Insert(noQuests, {}, player)
assert(#noQuests == 0, "Even full bags cannot create a standalone destination")
assert(plan()[1].label=="Visited merchant" and not plan()[1].possibleVendor)
options.vendorRouting = false
assert(#plan()==2)

-- Two free slots, a vendor to the west, field work to the north, and
-- three ready quests near a known bind point in the south.
options.vendorRouting, free = true, 2
player = point(10,.55,.50)
sightings = {
    {mapID=10,x=.31,y=.50,name="West merchant"},
    {mapID=10,x=.616,y=.90,name="Town merchant"},
}
local home, travel = point(10,.615,.91), addon.TravelPlanner.BuildContext()
home.name = "South town"
local north1, north2, north3, onward = quest(201,.57), quest(202,.59), quest(203,.62), quest(207,.71)
for _, field in ipairs({north1,north2,north3,onward}) do candidates[field.questIDs[1]] = field end
north1.worldY, north2.worldY, north3.worldY, onward.worldY = 390, 310, 280, 210
objectives[201] = {{numFulfilled=0,numRequired=15,type="monster"}}
local function turnIn(id, x, y)
    local handIn = point(10,x,y)
    handIn.kind, handIn.questIDs, handIn.turnInCount = "turnIn", {id}, 1
    return handIn
end
local town1, town2, town3 = turnIn(204,.614,.93), turnIn(205,.619,.92), turnIn(206,.64,.93)
local function planTown(bind, protect, canInclude)
    local stops = {north1,north2,north3,town1,town2,town3,onward}
    vendor.Insert(stops, candidates, player, protect, function() return bind end, travel, canInclude or function() return false end)
    return stops
end
assert(#planTown()==7 and #planTown(home)==7, "Neither a distant seller nor a new hearth trip is on the way")
sightings[1].x, sightings[1].y = .56, .445
assert(planTown(home)[1].label=="West merchant", "Selling must not replace the planned northern leg with a trip south")
-- Already headed to the bind area. Combine the sale with ready hand-ins.
player = point(10,.55,.10)
north1.worldX, north1.worldY = 615, 850
sightings[1].x, sightings[1].y = .56, .24
local regular = planTown()
assert(regular[1].label=="West merchant" and regular[2]==north1 and regular[5]==town1)
local grouped = planTown(home)
assert(#grouped==#regular and grouped[1].label=="Town merchant" and grouped[1].vendorHandIns==3)
assert(grouped[2]==town1 and grouped[3]==town2 and grouped[4]==town3 and grouped[5]==north1 and grouped[8]==onward)
local advice = assert(addon.TravelPlanner.Plan(player, grouped, travel, home))
assert(advice.kind=="hearth" and advice.index==1 and grouped[1].vendorHubSavings>=20)
addon.QuestieLocations.HubFollowUpVisits = function(anchors, project, canInclude)
    assert(anchors[1]==town1 and canInclude(208))
    return { [town1] = {{start=town1,target=project(10,.60,.55),finish=town1}} }
end
local chained = planTown(home, nil, function() return true end)
assert(chained[1].label=="Town merchant" and chained[1].vendorHubSavings > grouped[1].vendorHubSavings,
    "Price the outgoing follow-up and later town hand-in in the vendor comparison")
assert(#chained==#grouped and chained[5]==north1, "Future quest locations are estimates only")
addon.QuestieLocations.HubFollowUpVisits = function() return {} end
north3.xpTurnIn = town1
local withReturn = planTown(home)
assert(withReturn[1].label=="Town merchant" and withReturn[2]==north1 and withReturn[5]==town1,
    "Keep the later town visit when northern work already sends the player back there")
north3.xpTurnIn = nil
assert(planTown(home, true)[1]==north1, "A protected quest takes precedence")
free = 10
assert(#planTown(home)==7, "A full or filling bag is required for the vendor detour")
print("Verified bag forecasts, protected items and priorities, and a Hearthstone trip for selling and ready turn-ins")
