local addon, tasks = {}, {}
for _, file in ipairs({"Orgrimmar", "Undercity", "CityPaths", "GroundPaths", "Terrain", "Router", "TravelPlanner"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
C_Timer = {After=function(_, f) tasks[#tasks+1] = f end}
Enum = {UIMapType={Zone=3}}
C_Map = {GetMapInfo=function() return {mapType=3} end}
local function city(map, x, y)
    return {mapID=map, x=x, y=y, continentID=1,
        worldX=2273.877-y*935.417, worldY=-3680.601-x*1402.604}
end
local function drain()
    local count = 0
    while #tasks > 0 do
        table.remove(tasks, 1)()
        count = count + 1
        assert(count < 200)
    end
    return count
end

local terrain = addon.Terrain
-- Exploring the Horde and Battle of Warsong Gulch turn-ins.
local thrall, warsong = city(1454, .318, .378), city(1454, .804, .308)
thrall.elevation, thrall.elevationMap, thrall.indoors = 43, 1, true
warsong.elevation, warsong.elevationMap = 57, 1
local ready = 0
terrain.Init({}, {terrainLearn=false}, city, function() ready = ready + 1 end)
assert(not terrain.Plan(thrall, warsong) and #tasks == 0)
assert(not terrain.Plan(thrall, warsong, true) and not terrain.Plan(thrall, warsong, true) and #tasks == 1)
assert(drain() > 1 and ready == 1)
local plan = assert(terrain.Plan(thrall, warsong))
assert(plan.city and plan.source == "Orgrimmar walking path" and #plan.path >= 3)
local south, previous, yards = false, thrall, 0
local function walk(p)
    yards = yards + math.sqrt((previous.worldX-p.worldX)^2 + (previous.worldY-p.worldY)^2)
    previous = p
end
for _, bend in ipairs(plan.path) do
    local projected = city(bend.mapID, bend.x, bend.y)
    assert(bend.mapID == 1454 and bend.continentID == 1)
    assert(math.abs(projected.worldX-bend.worldX) < .001 and math.abs(projected.worldY-bend.worldY) < .001)
    if bend.x > .61 and bend.x < .7 and bend.y > .39 then south = true end
    walk(bend)
end
walk(warsong)
assert(south and yards > 700 and yards < 800 and math.abs(yards-plan.yards) < .001)
print("Verified the Orgrimmar turn-in detour, projected bends, sliced search and trail distance")

for _, roads in ipairs({false, true}) do
    terrain.Init({}, {stickToRoads=roads}, city)
    local spirits = city(1454, .388, .780)
    terrain.Plan(city(1454, .433, .386), spirits, true)
    assert(drain() > 1)
    local remaining = math.huge
    for i=0,5 do
        local here = city(1454, .433-.004*i, .386+.012*i)
        local trail = assert(terrain.Plan(here, spirits, true))
        assert(trail.city and #trail.path > 1 and trail.yards < remaining and #tasks == 0)
        remaining = trail.yards
    end
end
print("Verified city corridor reuse as the player moves with both road preferences")

local settings = {terrainRouting=true}
terrain.Init({}, settings, city)
assert(not terrain.Plan(warsong, thrall, true) and #tasks == 1)
settings.terrainRouting = false
terrain.RoutingChanged()
assert(drain() == 1 and not terrain.Plan(warsong, thrall, true) and #tasks == 0)
settings.terrainRouting = true
assert(not terrain.Plan(city(1411, .318, .378), warsong, true) and #tasks == 0)
assert(not terrain.Plan(city(1454, .1, .1), warsong, true) and #tasks == 0)
thrall.elevation = 500
assert(not terrain.Plan(thrall, warsong, true) and #tasks == 0)
thrall.elevation = 43
assert(not terrain.Plan(thrall, warsong, true) and drain() > 1 and terrain.Plan(thrall, warsong).city)
print("Verified cancellation, city boundaries and height mismatch fallback")

-- City-local fractions remain valid without C_Map world data or zone metadata.
local a = {mapID=1454, x=.804, y=.308}
local b = {mapID=1454, x=.318, y=.378}
terrain.Init({}, {}, nil)
assert(not terrain.Plan(a, b, true) and drain() > 1)
local localPlan = assert(terrain.Plan(a, b, true))
assert(localPlan.city and math.abs(localPlan.yards-yards) < 1)
local function alternate(map, x, y)
    return {mapID=map, x=x, y=y, continentID=77, worldX=x*1234, worldY=y*567}
end
terrain.Init({}, {}, alternate)
local start, goal = alternate(1454, a.x, a.y), alternate(1454, b.x, b.y)
assert(not terrain.Plan(start, goal, true) and drain() > 1)
local projected = assert(terrain.Plan(start, goal, true))
assert(projected.city and projected.yards == localPlan.yards and #projected.path == #localPlan.path)
for _, p in ipairs(projected.path) do
    assert(p.continentID == 77 and p.worldX == p.x*1234 and p.worldY == p.y*567)
end
print("Verified Orgrimmar with unavailable and alternate world projections")

-- The Forever client reported z=0 at Auctioneer Wabang and routed only
-- the last three legs. Exercise the same coordinates with and without the grid.
local stops = {city(1454,.555,.651), city(1454,.574,.532), city(1454,.318,.378),
    city(1454,.344,.392), city(1454,.490,.690)}
local player = stops[1]
player.elevationMap, player.elevation = 1, 0
assert(addon.CityPaths.Locate(player))
player.elevation = 500
local cell, reason = addon.CityPaths.Locate(player)
assert(not cell and reason == "height mismatch")
player.elevation = 20
assert(addon.CityPaths.Locate(player) and addon.CityPaths.Height(player) == 20)
local grid = addon.Orgrimmar.buckets
for _, live in ipairs({true, false}) do
    addon.Orgrimmar.buckets = live and grid or {}
    terrain.Init({}, {}, city)
    local origin
    for index, p in ipairs(stops) do
        local here = city(1454,p.x,p.y)
        here.indoors = index == 1
        if index <= 4 then
            here.elevationMap, here.elevation = 1, 0
            here.elevationEstimated = index > 1
        end
        if origin then
            terrain.Plan(origin, here, true)
            drain()
            local route = assert(terrain.Plan(origin, here, true))
            assert(route.city and (route.source == "Orgrimmar landmark trail") == (not live))
            if index == 2 then
                local around
                for _, bend in ipairs(route.path) do
                    if bend.x < .514 and bend.y > .60 then around = true end
                end
                assert(around and route.yards > 200, "Leave the auction room through its west passage")
            end
            local reverse = addon.CityPaths.LandmarkRoute(here, origin, city)
            assert(reverse and reverse.yards > 0)
        end
        origin = here
    end
end
local xento = city(1454,.577,.531)
local moving = assert(terrain.Plan(city(1454,.517,.637), xento, true))
assert(moving.city and moving.yards < 200 and #moving.path > 2)
assert(not terrain.Plan(city(1454,.1,.1), xento, true))
addon.Orgrimmar.buckets = grid
local hidden = {}
issecretvalue = function(value) return value == hidden end
local banker = city(1454,.493,.697)
banker.worldX, banker.elevation, banker.elevationMap = hidden, hidden, 1
terrain.Init({}, {}, city)
terrain.Plan(banker, xento, true)
drain()
assert(terrain.Plan(banker, xento, true).city)
banker.x = hidden
assert(not terrain.Plan(banker, xento, true))
print("Verified four city legs, landmark recovery, moving rejoin and map-only navigation")

-- Leave the bridge and follow the western passage around to Varimathras.
local function underground(map, x, y, z)
    return {mapID=map, x=x, y=y, continentID=0, indoors=true,
        worldX=1877.95-y*640.11, worldY=873.19-x*959.37, elevationMap=0, elevation=z}
end
local bridge = underground(1458,.524,.647,-60)
local chamber = underground(1458,.563,.919)
terrain.Init({}, {terrainLearn=false,stickToRoads=true}, underground)
local result, status = terrain.Plan(bridge, chamber, true)
assert(not result and status == "pending" and drain() > 1)
local passage = assert(terrain.Plan(bridge, chamber, true))
assert(passage.city and passage.source == "Undercity walking path")
assert(passage.yards > 290 and passage.yards < 325)
local west, southEnd = false, false
for _, bend in ipairs(passage.path) do
    local coords = underground(1458,bend.x,bend.y)
    assert(bend.mapID == 1458 and bend.continentID == 0)
    assert(math.abs(coords.worldX-bend.worldX) < .001 and math.abs(coords.worldY-bend.worldY) < .001)
    if bend.x < .47 and bend.y > .72 then west = true end
    if west and bend.y > .88 and bend.x > .51 then southEnd = true end
end
assert(west and southEnd)
local surface = underground(1458,.524,.647,50)
assert(not addon.CityPaths.Locate(surface) and not terrain.Plan(surface,chamber,true))
local upper = underground(1458,.631,.481,-43)
local lower = underground(1458,.631,.481,-60)
assert(assert(addon.CityPaths.Locate(upper)) ~= assert(addon.CityPaths.Locate(lower)))
terrain.Init({}, {}, nil)
local from = {mapID=1458,x=bridge.x,y=bridge.y,elevation=0,elevationMap=0}
local to = {mapID=1458,x=chamber.x,y=chamber.y}
assert(not terrain.Plan(from,to,true) and drain() > 1)
assert(terrain.Plan(from,to,true).yards == passage.yards)
print("Verified Undercity passages, overlapping levels, surface exclusion and map-only routing")

-- A mapped walk to the taxi used to qualify both givers until the walks
-- through their chamber finished loading. Rebuild at each stage without moving.
local router, planner = addon.Router, addon.TravelPlanner
router.SetTerrain(terrain)
local origin = underground(1458,.515,.661,-60)
local master = underground(1458,.63091,.48774)
local landing = {mapID=1421,worldX=475,worldY=1534,continentID=0,known=true,name="The Sepulcher"}
local delivery = {mapID=1421,worldX=500,worldY=1580,continentID=0,turnInCount=1,questID=446}
master.known = true
local network = {nodes={[10]=landing,[11]=master},edges={[11]={[10]={seconds=86,fare=50}}}}
local warbringer = underground(1458,.584,.975)
local offers = {chamber, warbringer}
for i, giver in ipairs(offers) do
    giver.turnInCount, giver.pickupCount = 0, i == 1 and 1 or 4
    giver.possiblePickupCount, giver.questID = giver.pickupCount, i
    giver.questIDs, giver.questNames = {}, {}
    for j=1,giver.pickupCount do
        giver.questIDs[j], giver.questNames[j] = i*10+j, "Offer"
    end
end
local function visit(slots, candidates, floors)
    terrain.BeginPass()
    local context = planner.BuildContext(network, 100)
    router.SetTravelContext(context)
    local itinerary = {delivery}
    router.AddRoutePickups(itinerary, candidates or offers, origin, slots or 28, floors or function() return false end, true)
    return itinerary, planner.Plan(origin, itinerary, context)
end
for _, roads in ipairs({true, false}) do
    terrain.Init({}, {terrainLearn=false,stickToRoads=roads}, underground)
    origin.indoors, warbringer.indoors, chamber.indoors, master.indoors = false, nil, nil, nil
    for _, leg in ipairs({{origin,master},{origin,warbringer},{warbringer,chamber},{chamber,master}}) do
        local route, flight = visit()
        assert(#route == 3 and route[1].questID == 2 and route[2].questID == 1 and route[3] == delivery)
        assert(flight.index == 3 and flight.to == landing)
        terrain.Plan(leg[1],leg[2],true)
        drain()
        assert(terrain.Plan(leg[1],leg[2]).city)
    end
    local route, flight = visit()
    assert(route[1].pickupCount == 4 and route[2].questID == 1 and flight.index == 3)
    assert(router.StopReason(route[1]) == "Possible pickup before leaving the area")
    assert(#visit(0) == 1 and #visit(1) == 2 and #visit(28, {}) == 1)
    assert(#visit(28, offers, function() return true end) == 1)
    delivery.manualNext = true
    assert(visit()[1] == delivery)
    delivery.manualNext = nil
end
print("Verified nearby pickups survive city path refreshes before a flight with either road preference")

-- Replay the longer ticket and the actual approaches. Once the paths are
-- warm, a straight line from the Royal Quarter would erase the qualifying flight savings.
assert(loadfile("GroundTiles.lua"))("QuestLoom", addon)
assert(loadfile("RoadTiles.lua"))("QuestLoom", addon)
local function project(id, x, y)
    if id == 1458 then return underground(id, x, y) end
    local north, westEdge, height, width = 1666.67, 3450, 2800, 4200
    if id == 1420 then north, westEdge, height, width = 3837.5, 3033.33, 3012.5, 4518.75 end
    return {mapID=id, x=x, y=y, continentID=0, worldX=north-y*height, worldY=westEdge-x*width}
end
local inn = project(1421,.431565,.4133)
inn.name = "The Sepulcher"
local outside = project(1420,(3033.33-719)/4518.75,(3837.5-1598)/3012.5)
landing = project(1421,.4558346,.42529)
landing.known, landing.name = true, "The Sepulcher"
network.nodes[10], network.edges[11][10] = landing, {seconds=105.584, fare=99}
delivery = project(1421,.429,.409)
delivery.turnInCount, delivery.questID = 1, 446
for _, roads in ipairs({true, false}) do
    terrain.Init({}, {terrainLearn=false,stickToRoads=roads}, project)
    local route, flight = visit()
    assert(#route == 3 and flight.index == 3 and flight.from == master and flight.to == landing)
    assert(#tasks == 0, "Scoring a city exit must not queue a terrain search")
    for _, leg in ipairs({{origin,warbringer},{warbringer,chamber},{chamber,master},{landing,delivery}}) do
        terrain.Plan(leg[1],leg[2],true)
        drain()
        assert(terrain.Plan(leg[1],leg[2],true))
        route, flight = visit()
        assert(#route == 3 and route[2].questID == 1 and flight and flight.index == 3)
    end
    assert(flight.to == landing and flight.via > 245 and flight.savings >= 20)
    -- Cross the upper walkway over the lower passage. Both paths to the
    -- quest givers are warm, so a wrong floor would exceed the visit budget.
    local initial = origin
    for _, xy in ipairs({{.515,.661},{.5,.68},{.49,.691},{.48,.706},{.46769,.72558},{.463,.734}}) do
        origin = underground(1458,xy[1],xy[2],0)
        addon.CityPaths.TrackPlayer(origin)
        for _, giver in ipairs(offers) do
            terrain.Plan(origin,giver,true)
            drain()
        end
        local walkingRoute, onward = visit()
        assert(#walkingRoute == 3 and onward and onward.index == 3, "Lost local visit at " .. xy[1])
        assert(terrain.Plan(origin,warbringer).yards < 320, "Route jumped to the passage below")
    end
    delivery.itemSource = "bags"
    assert(#visit() == 3, "Learning about a carried delivery must not cancel nearby stops before departure")
    delivery.manualNext = true
    assert(#visit() == 1)
    delivery.manualNext = nil
    delivery.itemSource = nil
    -- A real height reading must override the preceding floor in either direction.
    local function sample(z)
        local position = underground(1458,.48,.706,z)
        addon.CityPaths.TrackPlayer(position)
        assert(position.elevation == z)
        return addon.CityPaths.Locate(position)
    end
    local top = sample(-56)
    local below = sample(-85)
    assert(top and below and top ~= below and sample(0) == below)
    assert(sample(-56) == top and sample(nil) == top)
    addon.CityPaths.TrackPlayer(nil)
    origin = initial
    local poor = planner.BuildContext(network, 98)
    assert(not planner.Plan(origin, route, poor))
    local hearth = planner.Plan(origin, route, poor, inn)
    assert(hearth.kind == "hearth" and hearth.index == 3)
    local trek, pending = terrain.Plan(chamber,delivery,true)
    assert(not trek and pending == "pending" and drain() > 1)
    trek = assert(terrain.Plan(chamber,delivery,true))
    assert(trek.usesRoad and trek.yards > 2400 and not trek.path.breaks)
    local sewer, road
    for _, p in ipairs(trek.path) do
        if p.worldX > 1590 and p.worldY > 700 then sewer = true end
        if sewer and p.worldX < 1200 and p.worldY > 1100 then road = true end
    end
    assert(road, "Leave through the western sewer before taking the road south")
    for _, leg in ipairs({{outside, delivery}, {delivery, chamber}}) do
        terrain.Plan(leg[1],leg[2],true)
        drain()
        local continuation = assert(terrain.Plan(leg[1],leg[2],true))
        assert(continuation.usesRoad and #continuation.path > 20 and not continuation.path.breaks)
    end
    local ramp = underground(1458,(873.19-621)/959.37,(1877.95-1693)/640.11,6)
    for _, endpoint in ipairs({delivery,chamber}) do
        terrain.Plan(ramp,endpoint,true)
        drain()
        local climb = assert(terrain.Plan(ramp,endpoint,true)).path.rise
        assert(endpoint == delivery and climb > 3 or endpoint == chamber and climb < -3,
            "The arrow should follow the change of floor just ahead in either direction")
    end
    local distant = project(1421,.5,.83)
    terrain.Plan(chamber,distant,true)
    drain()
    local partial = assert(terrain.Plan(chamber,distant,true)).path
    assert(partial.breaks[#partial] and partial[#partial] == distant and #partial > 10)
end
print("Verified post-pickup flight, Hearthstone, western sewer exit and surface roads in both directions")
