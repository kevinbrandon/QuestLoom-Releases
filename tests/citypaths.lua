local addon, tasks = {}, {}
for _, file in ipairs({"Orgrimmar", "CityPaths", "GroundPaths", "Terrain"}) do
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
