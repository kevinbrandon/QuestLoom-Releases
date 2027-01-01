local QL = {}
assert(loadfile("Router.lua"))("QuestLoom", QL)
local QuestLoomRouter = QL.Router
do
    local R = QuestLoomRouter
    local prefs = {partyQuestSort="areas", sortThen={"teammates", "areas", false, "bogus", "teammates", "xp"}}
    R.SetStrategies(prefs, R.Strategies(prefs))
    assert(prefs.partyQuestSort == "areas" and table.concat(prefs.sortThen,",") == "teammates,xp")
    assert(R.UsesSort(prefs, "xp") and not R.UsesSort(prefs, "name"))
    assert(table.concat(R.Strategies({partyQuestSort="invalid", sortThen="name"})) == "route")
    local function Make(id, x, name, count)
        return {questID=id, kind="objective", logIndex=id, label=name, title=name, sharedCount=count,
            continentID=1, worldX=x, worldY=0, turnInCount=0}
    end
    local start, near, shared, far = Make(0,0), Make(1,100,"Zebra",0), Make(2,200,"Boar",1), Make(3,1500,"Ant",1)
    local function First(...)
        return R.OrderByPriority({far, near, shared}, start, {...})[1]
    end
    far.itemSource, shared.itemSource = "bags", "bank"
    local order = R.OrderByPriority({near, shared, far}, start, R.PriorityOrder({partyQuestSort="items"}))
    assert(order[1] == far and order[2] == shared and order[3] == near)
    assert(First("items","distance") == far and First("distance","items") == near)
    shared.itemSource = "bags"
    assert(First("items","distance") == shared)
    far.itemSource, shared.itemSource = nil, nil
    assert(First("distance","teammates") == near)
    assert(First("teammates","distance") == shared)
    assert(First("teammates","name") == far)
    assert(First("teammates","log") == shared)
    assert(First("areas","teammates","name") == shared)
    assert(First("route","name") == near, "Alphabetical preference cannot make a route more expensive")
    local equal = R.OrderByPriority({near, shared, far}, start, {"route","name"}, function() return 5 end)
    assert(equal[1] == far and equal[3] == near, "Equal travel scores allow alphabetical order")
    local priorXP, priorGold = R.EstimateXP, R.EstimateGold
    R.EstimateXP = function(id) return {rate=({5,10,50})[id]} end
    R.EstimateGold = function(id) return {rate=({10,10,1})[id]} end
    assert(First("areas","xp") == shared and First("xp","areas") == far)
    assert(First("gold","xp","name") == shared and shared.estimate.rate == 10)
    R.EstimateXP = function() return {} end
    assert(First("xp","name") == far, "Missing reward data defers to the next priority")
    R.EstimateXP, R.EstimateGold = priorXP, priorGold
    near.completionStarted = true
    assert(R.OrderByPriority({far, near, shared}, start, {"teammates","name"}, nil, true)[1] == near)
end

do
    local R = QuestLoomRouter
    local function Stop(x, name, ready)
        return {mapID=1413, continentID=1, worldX=x, worldY=0, label=name, turnInCount=ready and 1 or 0}
    end
    local start, west, ready, east = Stop(0), Stop(-35, "West"), Stop(10, "Delivery", true), Stop(100, "East")
    local stops = {ready, east, west}
    local path = R.OrderByTravel(stops, start)
    assert(path[1] == west and path[2] == ready and path[3] == east and not ready.nearbyTurnIn,
        "170 yards via the farther stop beats 190 via the nearby hand-in")
    assert(stops[1] == ready and R.StopReason(west, "travel"):find("Least travel"))
    assert(R.OrderByPriority(stops, start, {"travel","name"})[1] == west)
    assert(R.OrderByPriority(stops, start, {"travel","name"}, function() return 10 end)[1] == ready)
    assert(R.OrderForCompletion(stops, start, "travel")[1] == ready, "Completionist still controls its tiers")
    assert(R.Optimize(stops, start)[1] == ready, "Route order keeps its immediate hand-in")
    local exit = Stop(999)
    east.spawnPlan = {exit=exit, seconds=600}
    local quotes = {}
    R.SetTravelContext({TravelSeconds=function(_, from, to)
        assert(from ~= east, "Start the next leg from the sweep exit")
        quotes[from] = quotes[from] or {}
        assert(not quotes[from][to], "Quote each directed leg at most once")
        quotes[from][to] = true
        if from == start and to == east or from == exit and to == west then return 1 end
        return 100
    end})
    path = R.OrderByTravel({west,east}, start)
    R.SetTravelContext(nil)
    assert(path[1] == east and path[2] == west, "Use directed journey estimates and ignore combat duration")
end

-- Directly exercise the solo sorter without QuestieDB or the party protocol.
do
    local R = QuestLoomRouter
    local function Point(x)
        return { mapID = 1413, continentID = 1, worldX = x, worldY = 0, label = tostring(x), turnInCount = 0 }
    end
    local start, town, farm, camp = Point(0), Point(850), Point(1800), Point(2000)
    local stops = {town, farm, camp}
    town.turnInCount = 1
    assert(#R.OrderByArea({}, start) == 0 and R.OrderByArea({farm}, start)[1] == farm)
    assert(R.OrderByArea(stops, start)[1] == town, "Use travel cost when no future hand-in is known")
    farm.xpTurnIn = Point(880)
    local result = R.OrderByArea(stops, start)
    assert(#result == 3 and result[3] == town and stops[1] == town, "Save the hub trip even if it costs more")
    assert(R.OrderForCompletion(stops, start, "areas")[1] == town, "Keep Completionist tiers")
    farm.otherTurnIns, farm.xpTurnIn = {farm.xpTurnIn}, nil
    assert(R.OrderByArea(stops, start)[3] == town, "Honor a second merged quest's hand-in")
    assert(R.OrderByArea(stops, Point(845))[1] == town, "Take an immediate hand-in")

    -- A sweep exits near another camp. Even if a shortcut makes it
    -- cheaper to leave and return, finish both objectives together.
    local a, b, c = Point(500), Point(750), Point(1900)
    local exit = Point(1850)
    a.spawnPlan = {exit=exit, seconds=1}
    local function Travel(from, to)
        assert(from ~= a, "Leave a sweep from its exit")
        if from == start then return to == a and 10 or 2000 end
        if from == exit then return to == c and 10 or 1000 end
        return from == c and 10 or 1100
    end
    local wave = {a,b,c}
    assert(R.Optimize(wave, start, Travel)[2] == c)
    result = R.OrderByArea(wave, start, Travel)
    assert(result[1] == a and result[2] == b and result[3] == c)
    a.xpTurnIn, c.xpTurnIn = c, a
    result = R.OrderByArea(wave, start, Travel)
    assert(#result == 3 and result[1] == a and result[2] == b and result[3] == c, "Break cycles by travel")
end
print("Verified area routing, projected hand-ins, conflicting deliveries and directed sweep exits")

-- Model Sen'jin with three northern stops, two island objectives and
-- a village hand-in. The same geometry must work in the other direction.
do
    local R = QuestLoomRouter
    local function Point(id, yards, ready, map)
        return {questID=id, mapID=map or 1411, continentID=1, worldX=0, worldY=yards,
            label="Stop "..id, kind=ready and "turnIn" or "objective", turnInCount=ready and 1 or 0}
    end
    local order = {"region","items","distance"}
    for _, sign in ipairs({1,-1}) do
        local start = Point(0,0)
        local town, road, gate = Point(1,1550*sign,true), Point(2,1420*sign), Point(3,2200*sign)
        local village, beach, island = Point(4,90*sign,true), Point(5,-480*sign), Point(6,-910*sign)
        local city = Point(7,2450*sign,true,1454)
        town.itemSource, city.itemSource = "bags", "bags"
        beach.xpTurnIn, island.xpTurnIn, gate.xpTurnIn = town, town, city
        local input = {town,road,gate,village,beach,island,city}
        local result = R.OrderByPriority(input,start,order,nil,true)
        assert(result[1]==village and result[2]==beach and result[3]==island, "Finish southern work before item deliveries")
        assert(result[4]==town and result[5]==road and result[6]==gate and result[7]==city)
        assert(table.concat(order,",")=="region,items,distance" and input[1]==town)
        assert(R.OrderByPriority({island,town},start,{"items","region"})[1]==town, "Respect a higher priority")
        result = R.OrderByPriority({city,gate,road,town},start,R.PriorityOrder({partyQuestSort="region"}))
        assert(result[1]==road and result[2]==town and result[3]==gate and result[4]==city, "Advance when local work clears")
        -- The nearer camp is on the way out. Finish the opposite side first
        -- when we know the onward trip, even if the destination isn't ready.
        local north, south = Point(8,360*sign), Point(9,-710*sign)
        assert(R.OrderByRegion({north,south}, start)[1]==north)
        south.xpTurnIn = town
        result = R.OrderByRegion({north,south}, start)
        assert(#result==2 and result[1]==south, "Head toward a distant same-zone hand-in after finishing nearby work")
        south.xpTurnIn = city
        result = R.OrderByRegion({north,south}, start)
        assert(#result==2 and result[1]==south and result[2]==north, "Price the future exit without a fake pin")
        south.xpTurnIn = nil
        result = R.OrderByRegion({north,city,south},start)
        assert(result[1]==south and result[2]==north and result[3]==city)
        local beside = Point(10,20,true)
        assert(R.OrderByRegion({north,city,south,beside},start)[1]==beside and beside.nearbyTurnIn)
        R.OrderByRegion({north,city,south,beside},south)
        assert(not beside.nearbyTurnIn, "Moving away clears the old nearby hand-in")
    end
    local start, island, remote = Point(0,0), Point(1,1000), Point(2,50,true,1454)
    local child = Point(3,540,false,9876)
    QL.QuestieLocations = {RegionMap=function(map) return map==9876 and 1411 or map end}
    local result = R.OrderByRegion({remote,island,child},start)
    assert(result[3]==remote, "Finish the zone including child maps before crossing a nearby boundary")
    QL.QuestieLocations = nil
    assert(#R.OrderByRegion({},start)==0 and R.OrderByRegion({remote},start)[1]==remote)
    assert(R.StopReason(island,"region",true)=="Finish this area before moving on")
end
print("Verified regional progression, local hand-ins, mirrored exits, zone boundaries and priority stacking")

assert(loadfile("Terrain.lua"))("QuestLoom", QL)
assert(loadfile("Gathering.lua"))("QuestLoom", QL)
C_QuestLog = {}
C_Map = { GetMapInfo = function() return { name = "Test zone" } end }

do
    local R = QuestLoomRouter
    local function at(x, y, map)
        return { mapID = map or 1, continentID = 1, worldX = x, worldY = y, turnInCount = 0 }
    end
    local start, a, b = at(0, 0), at(250, 0), at(550, 0, 2)
    local near, remote, wrongFloor, expensive = at(50, 5), at(500, 12, 2), at(60, 5), at(260, 210)
    local pickups = { near, remote, wrongFloor, expensive }
    for i, offer in ipairs(pickups) do
        offer.questID, offer.questIDs, offer.questNames = i, { i }, { "Offer " .. i }
        offer.pickupCount, offer.possiblePickupCount = 1, 1
    end
    local function floors(_, to) return to == wrongFloor end
    local route = { a, b }
    R.AddRoutePickups(route, pickups, start, 2, floors)
    assert(#route == 4 and route[1].questID == near.questID and route[2] == a
        and route[3].questID == remote.questID and route[4] == b, "Add cheap offers on either map without reordering objectives")
    route = { a, b }
    R.AddRoutePickups(route, pickups, start, 1, floors)
    assert(#route == 3 and route[1].questID == near.questID)
    route = { at(12, 0), b }
    route[1].turnInCount = 1
    R.AddRoutePickups(route, pickups, start, 1, floors)
    assert(route[1].turnInCount == 1 and route[2].questID == near.questID, "Hand in an in-range quest before a detour")
    local roadside, hub = at(-52, 23), at(980, 0)
    for i, offer in ipairs({ roadside, hub }) do
        offer.questID, offer.questIDs, offer.questNames = i + 20, { i + 20 }, { "Candidate " .. i }
        offer.pickupCount, offer.possiblePickupCount = 1, 1
    end
    route = { at(1100, 0) }
    route[1].turnInCount = 1
    R.AddRoutePickups(route, { hub, roadside }, start, 1, floors)
    assert(route[1].questID == roadside.questID, "Leave preview room for a cheap pickup at hand before a distant hub")
    R.SetTerrain({ Plan = function() end, Blocks = function(from, to) return from == near or to == near end })
    route = { a }
    R.AddRoutePickups(route, { near }, start, 1, floors)
    R.SetTerrain(nil)
    assert(#route == 1, "A mapped obstruction without a walkable leg is not a cheap available pickup")
    print("Verified low-cost pickup insertion across route maps, quest slots, elevation, barriers, and in-reach hand-ins")
end

-- Spawn encounter volume and XP estimates
do
    local R = QuestLoomRouter
    local function at(x,y,map)
        return {continentID=1, worldX=x, worldY=y, mapID=map or 1, x=.5+x/5000, y=.5+y/5000}
    end
    local function make(x,y,index,amount,rate,id,level)
        return {at=at(x,y), npcID=id or 11, index=index, amount=amount, credit=rate,
            level=level or 22, item=rate < 1, label="Mob"}
    end
    local start=at(0,0)
    local raw={make(10,0,1,5,1),make(12,0,1,5,1)} -- same encounter site
    local lonely=assert(R.PlanSpawnSweep(raw,start,nil,22,1,false))
    assert(not lonely.searchArea, 'duplicate sightings should keep precise guidance')
    assert(lonely.locations==1 and lonely.passes==7 and lonely.seconds>600)
    assert(math.abs(lonely.firstPassKills-.8)<.001 and lonely.firstPassKills<lonely.kills)
    for x=320,470,25 do raw[#raw+1]=make(x,0,1,5,1) end
    local dense=assert(R.PlanSpawnSweep(raw,start,nil,22,1,false))
    assert(dense.entry.worldX>300 and dense.locations==7 and dense.passes==1)
    assert(dense.firstPassKills == dense.kills)
    assert(#dense.searchArea == 7 and dense.searchArea[1].worldX >= 320)
    local lastDrop = { make(40,0,1,1,1), make(80,10,1,1,1), make(120,0,1,1,1) }
    local lastPlan = assert(R.PlanSpawnSweep(lastDrop,start,nil,22,1,false))
    assert(#lastPlan.searchArea == 3, "The area should remain for the last objective credit")
    lastDrop[3].index = 2
    assert(not R.PlanSpawnSweep(lastDrop,start,nil,22,1,false).searchArea, "Distinct tasks are not alternate sightings")
    assert(#dense.path==2 and dense.exit==dense.path[#dense.path] and math.abs(dense.kills-5)<.001)
    assert(R.Exit({spawnPlan=dense})==dense.exit)
    assert(dense.killXP==775 and dense.seconds<lonely.seconds)
    local party=assert(R.PlanSpawnSweep(raw,start,nil,22,2,false))
    assert(party.killXP==388)
    assert(R.PlanSpawnSweep(raw,start,nil,22,1,true).killXP==0)
    assert(R.PlanSpawnSweep(raw,start,nil,42,1,false).killXP==0)
    assert(not R.PlanSpawnSweep(raw,start,at(0,0,2),22,1,false))
    local mix={}
    for x=50,350,30 do
        mix[#mix+1]=make(x,20,1,7,1)
        mix[#mix+1]=make(x,20,2,3,.5)
    end
    local drops=assert(R.PlanSpawnSweep(mix,start,nil,22,1,false))
    assert(drops.covered[1] and drops.covered[2] and drops.passes==1)
    assert(drops.firstDrops==3 and math.abs(drops.kills-7)<.0001)
    assert(not drops.assumedDrops)
    for _, p in ipairs(mix) do if p.item then p.assumed=true end end
    assert(R.PlanSpawnSweep(mix,start,nil,22,1,false).assumedDrops)
    local checked = {}
    R.SetTerrain({ Plan = function() end, Blocks = function(a, b)
        checked[a] = checked[a] or {}
        assert(not checked[a][b], "Each directed sweep leg should be checked only once")
        checked[a][b] = true
        return false
    end })
    local memoized = assert(R.PlanSpawnSweep(mix,start,nil,22,1,false))
    R.SetTerrain(nil)
    assert(memoized.entry == drops.entry and memoized.exit == drops.exit and memoized.seconds == drops.seconds)
    local denseGrid, barrierChecks = {}, 0
    for x = 40, 800, 27 do
        for y = 10, 250, 29 do denseGrid[#denseGrid+1] = make(x,y,1,14,.18,10,29) end
    end
    R.SetTerrain({Plan=function() end, Blocks=function(a,b)
        barrierChecks = barrierChecks + 1
        return (a.worldX < 400 and b.worldX > 400) or (a.worldX > 400 and b.worldX < 400)
    end})
    local efficient = assert(R.PlanSpawnSweep(denseGrid, start, nil, 31, 1, false, at(1200,400), 2400))
    R.SetTerrain(nil)
    assert(barrierChecks < 4000 and efficient.entry.worldX == 40 and efficient.exit.worldX == 175
        and math.abs(efficient.seconds - 1822.71825) < .00001, "Prune losing legs without changing the selected sweep")
    -- Compare the open-map shortcut to the full directed-leg model with
    -- identical terrain. Include partial final credit and mixed objectives.
    local function verifyOpenMap(sites)
        local planner = { Plan = function() end, Blocks = function() return false end }
        R.SetTerrain(planner)
        local reference = assert(R.PlanSpawnSweep(sites, start, nil, 31, 1, false))
        planner.HasBarriers = QL.Terrain.HasBarriers
        planner.Blocks = function() error("unexpected barrier check in open terrain") end
        local direct = assert(R.PlanSpawnSweep(sites, start, nil, 31, 1, false))
        R.SetTerrain(nil)
        for _, field in ipairs({"entry","exit","seconds","killXP","kills","firstDrops","assumedDrops","passes","locations"}) do
            assert(direct[field] == reference[field], "Changed open-map sweep " .. field)
        end
        for _, field in ipairs({"searchArea","path"}) do
            assert(#direct[field] == #reference[field])
            for index, p in ipairs(reference[field]) do assert(direct[field][index] == p) end
        end
    end
    verifyOpenMap(denseGrid)
    verifyOpenMap(mix)
    -- Two species share one physical site. Refill that site on the
    -- second pass, but never visit both occupants in the same pass.
    local shared = {make(20,0,1,6,1), make(21,0,1,6,1,12), make(60,0,1,6,1), make(100,0,1,6,1)}
    verifyOpenMap(shared)
    local repeats = assert(R.PlanSpawnSweep(shared, start, nil, 31, 1, false))
    assert(repeats.locations == 3 and repeats.passes == 3 and #repeats.searchArea == 3)
    shared[3].assumed = true
    assert(R.PlanSpawnSweep(shared, start, nil, 31, 1, false).assumedDrops)
    shared[#shared+1] = make(1100,0,2,1,1)
    assert(not R.PlanSpawnSweep(shared, start, nil, 31, 1, false), "Never drop a distant required task")
    assert(QL.Terrain.HasBarriers(1424), "Keep Hillsbrad river checks during encounter sweeps")
    C_QuestLog.GetQuestObjectives=function()
        return {{type="monster",numFulfilled=0,numRequired=7,finished=false},
            {type="item",numFulfilled=0,numRequired=3,finished=false},{type="event",finished=false}}
    end
    GetQuestLogRewardXP=function() return 800 end
    local target=drops.entry
    target.spawnPlan=drops
    local est=R.EstimateXP(871,start,target,at(900,0),false)
    assert(est.questXP==800 and est.killXP==1085 and est.xp==1885 and est.rate>0)
    local expected=65+drops.seconds+R.Distance(start,drops.entry)*1.25/7+R.Distance(drops.exit,at(900,0))*1.25/7
    assert(math.abs(est.seconds-expected)<.0001, "estimate double counted quest objectives or ignored sweep exit")
    assert(R.EstimateLabel(est):match("^~1?885 XP"))
    print("Verified dense vs sparse pockets, duplicate sites, shared kill/drop credit, XP math, and final-turn-in timing")
end

do
    local router, calls = QuestLoomRouter, {}
    local function point(x)
        return { mapID=1, continentID=1, worldX=x, worldY=0, turnInCount=0, pickupCount=1, possiblePickupCount=0 }
    end
    local start, urgent, last = point(0), point(10), point(200)
    urgent.difficultyTier = 0
    local a, b, c = point(50), point(80), point(120)
    router.SetTravelContext({ TravelSeconds = function(_, from, to)
        calls[from] = calls[from] or {}
        assert(not calls[from][to], "Reuse each directed quote across pickup insertions")
        calls[from][to] = true
        return router.Distance(from, to) * 1.25 / 7
    end })
    for _ = 1, 2 do
        calls = {}
        local route = {urgent, last}
        router.AddPickups(route, {c, b, a}, start)
        assert(not calls[start] and calls[urgent][last], "Skip protected gaps and refresh prices for a new sort")
        assert(#route == 5 and route[1] == urgent and route[2] == a and route[3] == b and route[4] == c and route[5] == last)
    end
    router.SetTravelContext(nil)
end

-- Terrain bridges, learned paths and direct fallbacks
do
    local T, R = QL.Terrain, QuestLoomRouter
    local function pos(map,x,y) return {mapID=map,continentID=1,x=x,y=y,worldX=x*4200,worldY=y*2800} end
    local data, options = {}, {}
    T.Init(data,options,pos)
    R.SetTerrain(T)
    local tarren = pos(1424,.595,.217)
    local tamra = pos(1424,.7068,.7805)
    local across = pos(1424,.72,.22)
    local closeWest = pos(1424,.57,.22)
    assert(T.Blocks(tarren,tamra) and T.Blocks(tarren,across))
    assert(not T.Blocks(tarren,closeWest))
    local corridor = assert(T.Plan(tarren,tamra))
    assert(corridor.source=="Mapped Hillsbrad bridge" and #corridor.path==5)
    assert(math.abs(corridor.path[3].x-.628)<.000001 and corridor.yards>R.Distance(tarren,tamra))
    assert(T.Plan(tamra,tarren).path[1].x==corridor.path[5].x)
    assert(not T.Plan(tarren,closeWest))
    local farAround=assert(T.Plan(tarren,across))
    assert(farAround.yards>2*R.Distance(tarren,across))
    GetQuestLogRewardXP=function() return 1000 end
    assert(R.EstimateXP(1,tarren,across,nil,true).seconds==15+farAround.seconds)
    local function stop(p,name)
        p.turnInCount,p.questID,p.label=0,1,name
        return p
    end
    local fartherOnFoot=stop(pos(1424,.44,.15),"West")
    local nearerOverWater=stop(across,"Across")
    assert(R.Distance(tarren,nearerOverWater)<R.Distance(tarren,fartherOnFoot))
    assert(R.Optimize({nearerOverWater,fartherOnFoot},tarren)[1]==fartherOnFoot)
    options.terrainRouting=false
    assert(not T.Plan(tarren,across) and R.Optimize({nearerOverWater,fartherOnFoot},tarren)[1]==nearerOverWater)
    options.terrainRouting=true
    print("Verified screenshot-based Hillsbrad crossing in both directions, detour changes optimizer order and adds ETA, with direct fallback")

    local function p(x,y,map) return pos(map or 200,x/4200,y/2800) end
    local clock=1
    local function tick(x,y,grounded,map)
        clock=clock+1
        return T.Sample(p(x,y,map),clock,grounded)
    end
    for x=100,200,10 do tick(x,100,true) end
    for y=110,150,10 do tick(200,y,true) end
    for x=210,290,10 do tick(x,150,true) end
    local here, there=p(100,100),p(290,150)
    local path=assert(T.Plan(here,there), "did not reuse a ground path")
    assert(path.source=="Recorded ground path" and #path.path>=3 and path.yards>R.Distance(here,there))
    assert(not T.Plan(there,here), "unobserved reverse path")
    local shorter=assert(T.Plan(p(200,150),there))
    assert(shorter.yards < path.yards and shorter.path[1].worldX >= 200, "New roots discard earlier predecessors")
    T.BeginPass()
    local repeated=assert(T.Plan(here,there))
    assert(repeated.yards==path.yards and #repeated.path==#path.path)
    for i, point in ipairs(path.path) do
        assert(point==repeated.path[i] and not point.via and not point.generation, "Keep search state off route points")
    end
    assert(not T.Plan(p(100,260),there))
    assert(not T.Plan(here,p(290,150,201)))
    local zone=data.zones[200]
    local n=#zone.order
    tick(500,250,true) -- teleport-sized displacement
    tick(510,250,false) -- swimming/flight/etc
    assert(#zone.order==n)
    T.Init(data,options,pos)
    assert(T.Plan(here,there).source=="Recorded ground path")
    options.terrainRouting, options.stickToRoads = false, true
    T.RoutingChanged()
    assert(T.Plan(here,there).source=="Recorded ground path", "Road preference can use recorded walks without an atlas")
    options.terrainRouting, options.stickToRoads = true, false
    T.RoutingChanged()
    options.terrainLearn=false
    tick(100,200,true)
    tick(116,200,true)
    assert(#zone.order==n and T.Plan(here,there))
    options.terrainLearn=true
    -- Two disconnected walks on opposite sides of the zero column become
    -- connected as soon as the missing directed segment is recorded.
    local function signed(x)
        local point = p(x + 1000, 300)
        point.worldX = x
        return point
    end
    local function walk(first, last)
        T.ResetSample()
        for x=first,last,10 do
            clock = clock + 1
            T.Sample(signed(x), clock, true)
        end
    end
    walk(-200,-20)
    walk(20,200)
    local west, east = signed(-230), signed(230)
    assert(not T.Plan(west,east))
    walk(-20,20)
    assert(T.Plan(west,east) and not T.Plan(east,west), "New samples must update reachability without inventing reverse walks")
    do
        -- Exercise a live index through leaf additions and ring-buffer evictions.
        -- Keep every coordinate inside the test map on separate parallel walks.
        local records = {}
        T.Init(records, options, pos)
        for row=1,9 do
            T.ResetSample()
            for col=0,100 do tick(100+col*16,row*200,true) end
            assert(T.Plan(p(100,row*200),p(292,row*200)))
        end
        local a, b = p(100,200), p(292,200)
        assert(T.Plan(a,b))
        T.ResetSample()
        for col=0,12 do tick(100+col*16,2000,true) end
        local startPoint, endPoint = p(100,2000), p(292,2000)
        local live = assert(T.Plan(startPoint,endPoint))
        assert(not T.Plan(a,b) and not T.Plan(endPoint,startPoint))
        assert(#records.zones[200].order == 900 and records.zones[200].head == 13)
        T.Init(records,options,pos)
        assert(not T.Plan(a,b) and T.Plan(startPoint,endPoint).yards == live.yards)
        T.Init(data,options,pos)
    end
    print("Verified directional ground recording, restart persistence, teleport and non-ground rejection, and independent recording toggle")

    function IsFlying() return true end
    assert(not T.CanRecord(here))
    IsFlying=nil
    function IsSwimming() return true end
    assert(not T.CanRecord(here))
    IsSwimming=nil
    function IsIndoors() return true end
    assert(not T.CanRecord(here))
    IsIndoors=nil
    assert(T.CanRecord(here))
end

-- Passing a lower-ranked accepted objective is only a saving if we would
-- otherwise double back. Account for the sweep exit and the following leg.
do
    local router = QuestLoomRouter
    router.SetTerrain(nil)
    local function point(x)
        return {mapID=1, continentID=1, worldX=x, worldY=0, kind="objective", turnInCount=0, difficultyTier=3}
    end
    local start, first, nextStop, near = point(0), point(140), point(221), point(46)
    local function planned(tail, floors)
        local order = {first, nextStop, near, tail}
        router.PromoteNearbyObjective(order, start, floors or function() return false end)
        return order[1]
    end
    assert(planned() == near and math.abs(near.onWaySaving - 175 * 1.25 / 7) < .001)
    assert(planned(point(47)) == first, "A later visit already brings us back")
    assert(planned(nil, function() return true end) == first)
    router.SetTerrain({Plan=function() end, Blocks=function(a,b) return a == start and b == near end})
    assert(planned() == first, "A short line across a barrier cannot qualify")
    router.SetTerrain(nil)
    near.spawnPlan = {exit=point(-200)}
    assert(planned() == first, "Do not promote a sweep that finishes far off the route")
    near.spawnPlan, near.xpGroup = nil, true
    assert(planned() == first)
    near.xpGroup, near.difficultyTier = false, 5
    assert(planned() == first)
    near.difficultyTier, first.xpRoutePlan = 3, {}
    assert(planned() == first, "Retain an already priced hub batch")
    first.xpRoutePlan, first.kind, first.turnInCount, first.worldX = nil, "turnIn", 1, 20
    assert(planned() == first, "Hand in when already within reach")
end

do
    local function point(x)
        return {mapID=1, continentID=1, worldX=x, worldY=0, kind="objective", turnInCount=0, difficultyTier=3}
    end
    local player, rotHide, ivar = point(0), point(395), point(-86)
    local function lead(floor)
        local route = {rotHide, point(600), point(800), point(900), point(1100), point(500), ivar}
        QuestLoomRouter.LeadWithLocalObjective(route, player, function() return floor end)
        return route[1]
    end
    ivar.worldX = -109
    assert(lead() == ivar and math.abs(ivar.onWaySaving - 391 * 1.25 / 7) < .001,
        "At 109 yards Ivar saves a return trip")
    ivar.worldX = -92
    assert(lead() == ivar, "Crossing 100 yards does not change the winner")
    ivar.worldX = -86
    rotHide.xpRoutePlan = {}
    assert(lead() == ivar and ivar.localObjective and not rotHide.xpRoutePlan)
    assert(lead(true) == rotHide)
    for _, flag in ipairs({"customOrder", "manualNext", "taxiContinuation"}) do
        rotHide[flag] = true
        assert(lead() == rotHide)
        rotHide[flag] = nil
    end
    ivar.xpGroup = true
    assert(lead() == rotHide)
    ivar.xpGroup, ivar.difficultyTier = nil, 4
    assert(lead() == rotHide)
    ivar.difficultyTier = 3
    QuestLoomRouter.SetTerrain({Plan=function() end, Blocks=function() return true end})
    assert(lead() == rotHide)
    QuestLoomRouter.SetTerrain(nil)

    local function compare(...)
        local route = {...}
        QuestLoomRouter.LeadWithLocalObjective(route, player, function() return false end)
        return route[1]
    end
    local first, near, far, tail = point(400), point(-20), point(-160), point(-100)
    tail.kind = "turnIn"
    assert(compare(first, near, tail) == first, "A close objective already on the return leg would add travel")
    first.worldX = 50
    assert(compare(first, far) == first, "No shortcut when visiting the far end first would add time")
    first.worldX = 160
    assert(compare(first, far) == first, "Equal travel time keeps the selected order")
    first.worldX = 161
    assert(compare(first, far) == far, "Even a subsecond gain counts beyond 25 seconds of walking")
    first.worldX, near.worldX, far.worldX, tail.worldX = 400, 20, 200, 0
    local hub = point(20)
    hub.kind = "turnIn"
    assert(compare(first, near, hub, far, tail) == far, "The best saving wins over the closest objective")
    first.worldX = 50
    assert(compare(first, near) == near, "The original first stop has no distance exemption")
    near.spawnPlan = {exit=point(-200)}
    assert(compare(first, near) == first, "Include the walk from the end of a sweep")
end

-- Raptor Horns and Plainstrider Menace near the player, with a distant
-- pickup hub and another accepted objective between them in XP order.
do
    local function point(x, kind)
        return {mapID=1, continentID=1, worldX=x, worldY=0, kind=kind or "objective", turnInCount=0, difficultyTier=3}
    end
    local first, nearby = point(239), point(-182)
    local pickup, bounty, thieves = point(-750,"possiblePickup"), point(-1309,"pickup"), point(-322)
    local function second(floor)
        local order = {first, pickup, bounty, thieves, nearby}
        QuestLoomRouter.PairNearbyObjectives(order, point(0), function() return floor end)
        assert(order[1] == first)
        return order[2]
    end
    assert(second() == nearby and nearby.nearbyPair)
    assert(second(true) == pickup)
    nearby.difficultyTier = 4
    assert(second() == pickup)
    nearby.difficultyTier, nearby.xpGroup = 3, true
    assert(second() == pickup)
    nearby.xpGroup, bounty.turnInCount = nil, 1
    assert(second() == pickup)
    bounty.turnInCount = 0
    QuestLoomRouter.SetTerrain({Plan=function() end, Blocks=function(a,b) return a == first and b == nearby end})
    assert(second() == pickup)
    QuestLoomRouter.SetTerrain(nil)
end

-- Compare several quests together, with objective work and reward collection
-- modeled as separate visits. The opening resembles the Camp Narache loop.
do
    local router = QuestLoomRouter
    router.SetTerrain(nil)
    local function point(x, y, map)
        return { worldX = x, worldY = y, mapID = map or 1, continentID = 1, turnInCount = 0 }
    end
    local function ready(id, x, y, xp, map)
        local stop = point(x, y, map)
        stop.kind, stop.turnInCount, stop.questID, stop.estimate = "turnIn", 1, id, { xp = xp }
        return stop
    end
    local function work(id, x, y, xp, killXP, seconds, handIn, exit)
        local stop = point(x, y)
        stop.kind, stop.questID, stop.xpTurnIn = "objective", id, handIn
        stop.estimate = { xp = xp, killXP = killXP, workSeconds = seconds }
        if exit then stop.spawnPlan = { exit = exit } end
        return stop
    end
    local start = point(0, 0)
    local village = ready(1, -210, 454, 410)
    local delivery = ready(2, -183, 600, 450, 2)
    local collect = work(3, 18, 35, 1315, 875, 455, point(-293, 5), point(118, -75))
    local boss = work(4, 618, 85, 747, 87, 150, point(-306, 26))
    local stops = { village, delivery, collect, boss }
    local route, plan = router.PlanXPRoute(stops, start)
    assert(#route == 4 and route[1] == collect and route[2] == boss and route[3] == village and route[4] == delivery,
        "Finish the starter-area work before the next village even with a faster individual payout there")
    assert(plan.count == 4 and plan.xp == 2922 and plan.travelSaved > 210 and plan.firstPayout < plan.seconds,
        "Compare the same work and pay out each kill and quest reward once")
    assert(stops[1] == village, "Keep projections out of the live quest stops")
    assert(router.PlanXPRoute(stops, point(-202, 456)) == stops, "A ready hand-in in reach comes first")

    local offerStart, offerFinish = point(-214, 455), point(-230, 437)
    local quickRoute, projected, quick = router.PlanXPRoute(stops, start, function()
        return { { anchor = village, start = offerStart, finish = offerFinish, title = "Quick delivery", xp = 5000 } }
    end)
    assert(quickRoute[1] == village and #quickRoute == #stops and not projected and quick.title == "Quick delivery",
        "A known quick delivery with a high payout can justify heading to town")
    assert(quick.seconds < plan.firstPayout)

    local far, near = ready(5, 400, 0, 800), work(6, -50, 0, 300, 0, 45, point(-50, 0))
    assert(router.PlanXPRoute({ far, near }, start)[1] == near)
    assert(router.PlanXPRoute({ far, near, point(-60, 0) }, start)[1] == far,
        "Keep the direct order when the onward route already brings the player back")
    near.estimate.workSeconds = 6000
    assert(router.PlanXPRoute({ far, near }, start)[1] == far, "Don't delay a ready reward for very long work")
    near.estimate.workSeconds = 45
    router.SetTerrain({
        Plan = function(from, to)
            if from == start and to == near then return { seconds = 500, source = "Known walk" } end
        end,
        Blocks = function() return false end,
    })
    assert(router.PlanXPRoute({ far, near }, start)[1] == far, "Use the known route cost through the terrain")
    router.SetTerrain({ Plan = function() end, Blocks = function(from, to) return from == start and to == near end })
    assert(router.PlanXPRoute({ far, near }, start)[1] == far, "Don't save travel by crossing a known barrier")
    router.SetTerrain(nil)

    local later = work(7, 200, 0, 600, 0, 45, point(300, 0))
    local first = work(8, 20, 0, 550, 0, 35, point(310, 0))
    assert(router.PlanXPRoute({ later, first }, start)[1] == first,
        "Batch work even when there is no ready delivery in the quest log")
    first.xpGroup = true
    assert(router.PlanXPRoute({ later, first }, start)[1] == later, "Don't model uncertain group work")
    first.xpGroup, first.xpTurnIn = nil, nil
    assert(router.PlanXPRoute({ later, first }, start)[1] == later, "Don't invent a missing hand-in")

    local otherZone = work(9, 65, 0, 500, 0, 10, point(72, 0, 2))
    local remote = ready(10, 1000, 0, 2500)
    local window = { remote, ready(11, 1100, 0, 800), ready(12, 1200, 0, 800),
        ready(13, 1300, 0, 800), ready(14, 1400, 0, 800), otherZone }
    local planned, windowPlan = router.PlanXPRoute(window, start)
    assert(planned[1] == otherZone and #planned == #window and windowPlan.count == 5,
        "Include nearby work outside the initial five ranks and price a hand-in across a map boundary")
    local north, fartherNorth = work(14, 1400, 0, 600, 0, 180, point(1440, 0)),
        work(15, 1550, 0, 650, 0, 180, point(1590, 0))
    local roadside = work(16, 820, 0, 450, 0, 50, point(50, 0))
    north.difficultyTier, fartherNorth.difficultyTier, roadside.difficultyTier = 3, 3, 3
    north.turnInCount, fartherNorth.turnInCount, roadside.turnInCount = 0, 0, 0
    local continueNorth = {north, fartherNorth, roadside}
    router.PromoteNearbyObjective(continueNorth, start, function() return false end, true)
    assert(continueNorth[1] == roadside and continueNorth[2] == north,
        "Do the short roadside objective before walking past it and doubling back")
    roadside.estimate.workSeconds = 500
    continueNorth = {north, fartherNorth, roadside}
    router.PromoteNearbyObjective(continueNorth, start, function() return false end, true)
    assert(continueNorth[1] == north, "A long objective can stay later even if the player passes it")
    print("Verified multi-quest XP routing, sweep exits, hand-in projections, onward legs, quick deliveries and bounded lookahead")
end

-- Completionist compares identical work through the next common stop and
-- reuses directed terrain estimates across its bounded insertion passes.
do
    local router = QuestLoomRouter
    local function stop(x, map, id, ready)
        return { continentID = 1, worldX = x, worldY = 100, mapID = map, logIndex = id, questID = id,
            kind = ready and "turnIn" or "objective", turnInCount = ready and 1 or 0 }
    end
    local start = stop(0, 1, 0)
    local delivery, work, tail = stop(500, 2, 1, true), stop(-100, 1, 2), stop(-900, 3, 3)
    work.completionWork = 115
    local calls = {}
    router.SetTerrain({ Plan = function(a, b)
        calls[a] = calls[a] or {}
        assert(not calls[a][b], "Each directed leg should be priced at most once per comparison pass set")
        calls[a][b] = true
    end, Blocks = function() return false end })
    local itinerary = router.OrderForCompletion({ delivery, work, tail }, start, "log")
    assert(itinerary[1] == delivery and not work.completionTravel,
        "The apparent saving of doing the first two stops in reverse is lost on the onward leg")
    work.xpTurnIn = stop(480, 1, 4)
    calls = {}
    itinerary = router.OrderForCompletion({ delivery, work, tail }, start, "log")
    assert(#itinerary == 3 and itinerary[1] == work and itinerary[2] == delivery and itinerary[3] == tail
        and work.completionTravel.seconds > 150, "Price a known future hand-in without adding a waypoint")
    work.completionWork, calls = 90 * 60, {}
    itinerary = router.OrderForCompletion({ delivery, work, tail }, start, "log")
    assert(itinerary[1] == delivery and not work.completionTravel,
        "Travel savings do not justify a long delay in collecting a ready reward")
    router.SetTerrain(nil)
    print("Verified Completionist onward legs, future hand-in positioning and memoized directional travel")
end

-- Personal gathering areas and detours
do
    local gathering = QL.Gathering
    local function point(mapID, x, y, profession)
        return {mapID = mapID, x = x, y = y, worldX = x * 3000, worldY = y * 3000,
            continentID = 1, profession = profession, nodeKey = profession and profession .. x or nil,
            turnInCount = 0, questIDs = {}}
    end

    local mapID = 1421
    local savedSpawns = {
        [mapID] = {
            {kind = 'herb', name = 'Ceremony test herb', x = .44, y = .52},
            {kind = 'herb', name = 'Second herb', x = .44, y = .56},
            {kind = 'ore', name = 'Ore vein', x = .48, y = .54},
            {kind = 'fish', name = 'Fishing spot', x = .43, y = .53, manual = true},
        },
    }
    assert(#gathering.GetNodes(mapID, point) == 0, 'a new character must start empty')
    gathering.SetRecordedSpawns(savedSpawns)
    assert(#gathering.GetNodes(mapID, point) == 0, "waiting for character skills")
    assert(gathering.SetProfessions({professions = {[182] = {rank=1}, [186] = {rank=10}, [356] = {rank=20}}}))
    local previous = gathering.GetNodes(mapID, point)
    assert(#previous == 4 and previous[1].label == 'Ceremony test herb')
    assert(#gathering.GetNodes(1413, point) == 0, 'foreign zone locations leaked in')
    assert(gathering.SetProfessions({professions = {[182] = {rank=0}, [186] = {rank=10}, [185] = {rank=25}}}))
    local filtered = gathering.GetNodes(mapID, point)
    assert(not gathering.SetProfessions({professions = {[186] = {rank=11}}}))
    assert(filtered == gathering.GetNodes(mapID, point))
    assert(#filtered == 1 and filtered[1].profession == 'ore', 'only learned professions should offer detours')
    local start = point(1421, .1, .1)
    local questA, questB, questC = point(1421, .15, .1), point(1421, .2, .1), point(1421, .25, .1)
    local herb, ore, fish = point(1421, .125, .101, 'herb'), point(1421, .175, .101, 'ore'), point(1421, .225, .101, 'fish')
    local far = point(1421, .125, .3, 'herb')
    local base = {questA, questB, questC}
    local routes = gathering.AddDetours(base, {fish, ore, herb, far}, start, {}, 100)
    assert(#routes == 6 and routes[1] == herb and routes[2] == questA and routes[3] == ore
        and routes[4] == questB and routes[5] == fish and routes[6] == questC and #base == 3)
    assert(gathering.LegColor(nil, herb) == gathering.Styles.herb and gathering.LegColor(herb, questA) == gathering.Styles.herb)
    assert(gathering.LegColor(questA, ore) == gathering.Styles.ore)
    assert(gathering.LegColor(fish, questC) == gathering.Styles.fish and gathering.LegColor(questA, questB)[1] == .15)
    local visited = gathering.AddDetours(base, {herb}, start, {[herb.nodeKey] = 200}, 100)
    assert(#visited == 3)
    assert(#gathering.AddDetours({}, {herb}, start, {}, 100) == 0)
    local near = point(1421, .109, .1)
    near.turnInCount = 1
    local keep = gathering.AddDetours({near, questB}, {herb}, start, {}, 100)
    assert(keep[1] == near)
    print('Verified personal-only gathering spots, profession filters, detour limits and leg colors')
end
