local QL = {}
assert(loadfile("Router.lua"))("QuestLoom", QL)
local QuestLoomRouter = QL.Router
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
    assert(lonely.locations==1 and lonely.passes==7 and lonely.seconds>600)
    for x=320,470,25 do raw[#raw+1]=make(x,0,1,5,1) end
    local dense=assert(R.PlanSpawnSweep(raw,start,nil,22,1,false))
    assert(dense.entry.worldX>300 and dense.locations==7 and dense.passes==1)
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
    assert(not T.Plan(p(100,260),there))
    assert(not T.Plan(here,p(290,150,201)))
    local zone=data.zones[200]
    local n=#zone.order
    tick(500,250,true) -- teleport-sized displacement
    tick(510,250,false) -- swimming/flight/etc
    assert(#zone.order==n)
    T.Init(data,options,pos)
    assert(T.Plan(here,there).source=="Recorded ground path")
    options.terrainLearn=false
    tick(100,200,true)
    tick(116,200,true)
    assert(#zone.order==n and T.Plan(here,there))
    options.terrainLearn=true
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
    near.difficultyTier, first.xpBatch = 3, {}
    assert(planned() == first, "Retain an already priced hub batch")
    first.xpBatch, first.kind, first.turnInCount, first.worldX = nil, "turnIn", 1, 20
    assert(planned() == first, "Hand in when already within reach")
end

-- XP hub route order and quick delivery alternatives
do
    local router=QuestLoomRouter
    router.SetTerrain(nil)
    local function point(x,y,map)
        return {worldX=x,worldY=y,x=x/1000,y=y/1000,mapID=map or 1420,continentID=1}
    end
    local function ready(id,x,y)
        local s=point(x,y)
        s.kind,s.turnInCount,s.questID,s.estimate="turnIn",1,id,{xp=850,rate=850}
        return s
    end
    local function work(id,x,y,turnIn)
        local s=point(x,y)
        s.kind,s.turnInCount,s.questID,s.xpTurnIn,s.estimate="objective",0,id,turnIn,{xp=900,rate=180,workSeconds=250}
        return s
    end
    local start=point(0,0)
    local maggot=ready(398,0,260)
    local graverobbers=ready(358,40,262)
    local plague=work(367,-20,48,point(-48,257))
    local chill=work(375,35,94,point(65,273))
    local elsewhere=work(1234,0,50,point(900,500))
    local unranked=work(1235,0,33,point(10,266)); unranked.estimate.workSeconds=nil
    local route={maggot,graverobbers,plague,chill,elsewhere,unranked}
    local actual,batch=router.PlanXPHub(route,start)
    assert(actual[1]==plague and actual[2]==chill and batch.count==4 and batch.saving>45)
    assert(batch.members[398] and batch.members[358] and batch.members[367] and batch.members[375])
    assert(actual[5]==elsewhere and actual[6]==unranked and #actual==#route)
    assert(batch.xp==3500 and math.abs(batch.workFirst+batch.saving-batch.readyFirst)<0.001)
    assert(router.PlanXPHub(route,point(0,242))==route,"Ready turn-in in interaction range should still go first")
    assert(router.PlanXPHub({maggot,elsewhere,unranked},start)[1]==maggot)
    local beyond=work(437,0,249,point(0,275))
    assert(router.PlanXPHub({maggot,beyond},start)[1]==maggot,
        "The extra trip only a few yards back is not a meaningful improvement")
    local anotherMap=work(403,14,50,point(14,260,1421))
    assert(router.PlanXPHub({maggot,anotherMap},start)[1]==maggot)
    local group=work(446,0,40,point(0,260)); group.xpGroup=true
    assert(router.PlanXPHub({maggot,group},start)[1]==maggot)
    local trail={Plan=function(from,to)
        if from==start and (to==chill or to==plague) then return {seconds=500} end
    end}
    router.SetTerrain(trail)
    assert(router.PlanXPHub(route,start)==route,"Cannot promote a sweep if the known ground path costs more")
    router.SetTerrain(nil)
    print("Verified two objectives sharing separate hand-ins, no speculative pins, shorter-trip logic, solo/local gating and terrain")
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

-- Personal gathering pins and detours
do
    local gathering = QL.Gathering
    local function point(mapID, x, y, profession)
        return {mapID = mapID, x = x, y = y, worldX = x * 3000, worldY = y * 3000,
            continentID = 1, profession = profession, nodeKey = profession and profession .. x or nil,
            turnInCount = 0, questIDs = {}}
    end

    GatheringOptions = {gatheringTypes = {herb = true, ore = true, fish = true}}

    local mapID = 1421
    local savedSpawns = {
        [mapID] = {
            {kind = 'herb', name = 'Ceremony test herb', x = .44, y = .52},
            {kind = 'herb', name = 'Second herb', x = .44, y = .56},
            {kind = 'ore', name = 'Ore vein', x = .48, y = .54},
            {kind = 'fish', name = 'Fishing spot', x = .43, y = .53, manual = true},
        },
    }
    assert(#gathering.GetNodes(mapID, GatheringOptions, point) == 0, 'a new character must start empty')
    gathering.SetRecordedSpawns(savedSpawns)
    local previous = gathering.GetNodes(mapID, GatheringOptions, point)
    assert(#previous == 4 and previous[1].label == 'Ceremony test herb')
    assert(#gathering.GetNodes(1413, GatheringOptions, point) == 0, 'foreign zone locations leaked in')
    local filtered = gathering.GetNodes(mapID, {gatheringTypes = {ore = true}, gatheringEstimates = true}, point)
    assert(#filtered == 1 and filtered[1].profession == 'ore', 'filters or old estimate flag changed saved spots')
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
