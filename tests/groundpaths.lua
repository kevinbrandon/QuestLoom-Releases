local addon, tasks = {}, {}
for _, file in ipairs({"GroundTiles", "RoadTiles", "GroundPaths", "Terrain"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
local function drain()
    local slices = 0
    while #tasks > 0 do
        table.remove(tasks, 1)()
        slices = slices + 1
        assert(slices < 500, "Terrain search failed to finish")
    end
    return slices
end
C_Timer = {After=function(_, f) tasks[#tasks + 1] = f end}
Enum = {UIMapType={Zone=3}}
C_Map = {GetMapInfo=function(map) return {mapType=map == 99 and 4 or 3} end}

-- Real atlas, synthetic trip from the reported Desolace coordinates to a nearby point southwest.
local function desolace(map, x, y)
    return {mapID=map, x=x, y=y, continentID=1, worldX=452.083-y*2997.917, worldY=4233.333-x*4495.833}
end
local settings = {terrainLearn=false, terrainRouting=true}
local terrain, ready = addon.Terrain, 0
terrain.Init({}, settings, desolace, function() ready = ready + 1 end)
local player, stop = desolace(1443, .783, .367), desolace(1443, .775, .375)
assert(not terrain.Plan(player, stop), "Ranking unseen pairs must not launch a search")
assert(not terrain.Plan(player, stop, true) and not terrain.Plan(player, stop, true) and #tasks == 1)
assert(drain() > 1 and ready == 1)
local plan = assert(terrain.Plan(player, stop))
assert(plan.source == "Estimated outdoor terrain path" and #plan.path > 0)
assert(plan.yards > 80 and plan.yards < 150, "The direct 43-yard line crosses a ridge")
local moving = desolace(1443, .7832, .367)
assert(terrain.Plan(moving, stop, true) and #tasks == 0, "Reuse a mapped route when moving near its start")
settings.terrainRouting = false
assert(not terrain.Plan(player, stop, true))
print("Verified first-visit Desolace ridge detour from atlas data, bounded search and cache reuse")

do
    -- Approximate Orgrimmar map bounds. Approach the Valley of Spirits
    -- through the reported 42.5,41.0 and 42.1,42.2 player positions.
    local function city(map, x, y)
        return {mapID=map, x=x, y=y, continentID=1,
            worldX=2273.877-y*935.417, worldY=-3680.601-x*1402.604}
    end
    for _, roads in ipairs({false, true}) do
        terrain.Init({}, {stickToRoads=roads}, city)
        local goal = city(1454, .388, .780)
        terrain.Plan(city(1454, .433, .386), goal, true)
        drain()
        assert(terrain.Plan(city(1454, .429, .398), goal, true))
        local before = terrain.Plan(city(1454, .425, .410), goal, true)
        assert(before and #before.path > 1 and #tasks == 0)
        local here = city(1454, .421, .422)
        local pending = terrain.Plan(here, goal, true)
        assert(#tasks == 1, "Moving past the reuse limit still needs a fresh search")
        assert(pending and #pending.path > 1, "The mapped city bends must survive a pending search")
        assert(pending.path[1].y > here.y and pending.yards < before.yards, "Keep advancing toward the next bend")
        table.remove(tasks, 1)()
        terrain.BeginPass()
        assert(not terrain.Plan(here, goal), "A temporary connection must not count as a solved search")
        local repeated = terrain.Plan(here, goal, true)
        assert(repeated and repeated.yards == pending.yards and #tasks == 1)
        assert(drain() > 0)
        local updated = terrain.Plan(here, goal)
        assert(updated and #updated.path > 1 and updated.yards < before.yards and #tasks == 0)
    end
end
print("Verified continuous Orgrimmar detours during moving-start searches with road preference on and off")

do
    -- Approach the Lost Deathstalkers turn-in from the west in Silverpine.
    local function silverpine(map, x, y)
        return {mapID=map, x=x, y=y, continentID=0, worldX=1666.6666-y*2800, worldY=3450-x*4200}
    end
    terrain.Init({}, {}, silverpine)
    local goal = silverpine(1421, .5346, .1343)
    local leg
    for i = 0, 40 do
        local here = silverpine(1421, .445 + .041*i/40, .205 - .02*i/40)
        terrain.Plan(here, goal, true)
        drain()
        leg = terrain.Plan(here, goal, true)
    end
    assert(leg and leg.yards < 260, "Repeated joins must not send the player back to the Dead Fields")

    -- Cross several short road segments on the way out of the Sepulcher.
    terrain.Init({}, {stickToRoads=true}, silverpine)
    local south = silverpine(1421, .43, .73)
    for step = 0, 3 do
        local here = silverpine(1421, .434 + step/420, .412 + step/2800)
        terrain.Plan(here, south, true)
        drain()
        local trail = assert(terrain.Plan(here, south, true))
        assert(trail.usesRoad and trail.path[2].worldY - here.worldY < 5,
            "Do not send an eastbound player back to a previous road entrance")
    end
end

do
    -- Two open endpoints on opposite bends of a road in Mulgore's shipped tile (32, 36).
    local function mulgore(map, x, y)
        return {mapID=map, x=x, y=y, continentID=1,
            worldX=-128 * (4 + y) * 25/6, worldY=-128 * x * 25/6}
    end
    local start = mulgore(1412, 77.5/128, 112.5/128)
    local goal = mulgore(1412, 110.5/128, .5/128)
    local options = {}
    terrain.Init({}, options, mulgore)
    local shortcut = assert(terrain.Plan(start, goal, true))
    options.stickToRoads = true
    terrain.RoutingChanged()
    terrain.Plan(start, goal, true)
    drain()
    local byRoad = assert(terrain.Plan(start, goal))
    assert(byRoad.usesRoad and byRoad.yards > shortcut.yards * 1.2 and byRoad.yards < 750)
end

-- A synthetic gap provides an independent check on each rendered segment and the packed bit order.
local function tile(open)
    local bytes = {}
    for y = 0, 127 do
        for col = 0, 15 do
            local byte = 0
            for bit = 0, 7 do
                if open(col * 8 + bit, y) then byte = byte + 2 ^ bit end
            end
            bytes[#bytes + 1] = string.format("%02x", byte)
        end
    end
    local packed = {}
    for i = 1, #bytes, 128 do packed[#packed + 1] = "7f" .. table.concat(bytes, "", i, i + 127) end
    return table.concat(packed)
end
local function open(x, y) return x ~= 80 or y == 39 end
addon.GroundTiles[1] = {[2080]=tile(open)}
local function project(map, x, y)
    return {mapID=map, x=x, y=y, continentID=1, worldX=-y*128*25/6, worldY=-x*128*25/6}
end
local function at(map, x, y) return project(map, (x+.5)/128, (y+.5)/128) end
local function solve(a, b)
    terrain.Plan(a, b, true)
    drain()
    return terrain.Plan(a, b)
end
settings.terrainRouting = true
player, stop = at(11, 65, 26), at(12, 85, 26)
local completed = 0
terrain.Init({}, settings, project, function() completed = completed + 1 end)
local nearby = at(11, 67, 26)
assert(not terrain.Plan(player, stop, true) and not terrain.Plan(nearby, stop, true))
drain()
assert(completed == 1, "Nearby starts should wait for the same pending ridge crossing")
assert(terrain.Plan(nearby, stop, true) and #tasks == 0, "Rejoin only after the first search finishes")
plan = assert(terrain.Plan(player, stop))
local previous, crossed = player, false
local vertices = {unpack(plan.path)}
vertices[#vertices + 1] = stop
for _, vertex in ipairs(vertices) do
    local samples = math.ceil(512 * math.max(math.abs(vertex.x-previous.x), math.abs(vertex.y-previous.y)))
    for i = 1, samples do
        local t = i/samples
        local x = math.floor(128 * (previous.x + t * (vertex.x-previous.x)))
        local y = math.floor(128 * (previous.y + t * (vertex.y-previous.y)))
        assert(open(x, y), "A displayed line traversed the blocked ridge")
        if x == 80 then crossed = true end
    end
    previous = vertex
end
assert(crossed and #plan.path > 0)
-- Walk during the replacement search. Temporary joins share the work
-- and cannot move the original solve's reuse boundary.
local walking = terrain.Plan(at(11, 55, 26), stop, true)
assert(walking and #walking.path > 0 and #tasks == 1)
local moved = terrain.Plan(at(11, 54, 26), stop, true)
assert(moved and #moved.path > 0 and #tasks == 1)
assert(not terrain.Plan(at(11, 47, 26), stop, true) and #tasks == 1)
drain()
-- A player across a second wall cannot join the first path. Once that
-- search finishes, the deferred start must still be eligible for its own.
addon.GroundTiles[1] = {[2080]=tile(function(x, y) return open(x, y) and (x ~= 66 or y == 10) end)}
terrain.Init({}, settings, project)
assert(not terrain.Plan(nearby, stop, true) and not terrain.Plan(player, stop, true))
drain()
assert(not terrain.Plan(player, stop, true) and #tasks == 1)
drain()
assert(terrain.Plan(player, stop), "A blocked join must not cache a false result")
local straight = assert(solve(at(11, 55, 12), at(11, 62, 12)))
assert(#straight.path == 0 and math.abs(straight.yards - 7 * 25/6) < .001)
assert(not solve(at(11, 80, 12), stop) and not solve(at(99, 55, 12), stop))
stop.floorNumber = 2
assert(not solve(player, stop))
addon.GroundTiles[1] = {[2080]=tile(function(x, y) return x == y and x < 4 end)}
terrain.Init({}, settings, project)
assert(not solve(at(11, 1, 1), at(11, 2, 2)) and #tasks == 0, "A single corner cannot connect two paths")
assert(not terrain.Plan(at(11, 1, 1), at(11, 2, 2), true) and #tasks == 0, "Cache failed searches")
print("Verified cross-zone trail through a mapped pass, straight paths, corner blocking and unsupported endpoints")

-- The two endpoints are joined by a U-shaped road on an otherwise flat field.
addon.GroundTiles[1] = {[2080] = tile(function() return true end)}
addon.RoadTiles[1] = {[2080] = tile(function(x, y)
    return ((x == 12 or x == 52) and y >= 12 and y <= 34) or (y == 34 and x >= 12 and x <= 52)
end)}
terrain.Init({}, settings, project)
player, stop = at(11, 12, 12), at(12, 52, 12)
local direct = assert(solve(player, stop))
assert(#direct.path == 0)
settings.stickToRoads = true
settings.terrainRouting = false
terrain.RoutingChanged()
local provisional = terrain.Plan(player, stop, true)
assert(provisional and not provisional.usesRoad and #tasks == 1, "Show the old route while searching for roads")
drain()
local road = assert(terrain.Plan(player, stop))
assert(road.source == "Mapped roads and paths" and road.yards > direct.yards * 1.5)
local farthest = 0
for _, vertex in ipairs(road.path) do farthest = math.max(farthest, vertex.y) end
assert(farthest >= .25, "Polyline simplification preserves the road bend")
local approach = assert(solve(at(11, 10, 12), stop))
assert(approach.usesRoad and approach.yards > direct.yards * 1.5, "Walk off-road to join a useful road")
-- Continue south just beside the western arm of the U. Reusing the
-- entrance at y=12 puts it behind us even though the road runs ahead.
local beside = at(11, 10, 18)
local along = assert(solve(beside, stop))
assert(along.usesRoad and math.abs(along.path[2].y - beside.y) < .001 and math.abs(along.path[2].x - player.x) < .001,
    "Join the nearby road without doubling back or cutting across the U")

-- The arrow may look along a clear stretch, never through a wall,
-- across a flight break or across the inside of a mapped road corner.
local function roadPoint(x, y)
    local p = at(11, x, y)
    p.onRoad = true
    return p
end
local aim = addon.GroundPaths.RoadAim
local turns = {roadPoint(12,34), roadPoint(15,34)}
assert(not aim(at(11,12,32), turns, 1, 8), "Stay on the U through a sharp turn")
assert(aim(at(11,10,32), turns, 1, 12) == turns[2], "Visible approach to the road")
turns.breaks = {[2]=true}
assert(not aim(at(11,10,32), turns, 1, 12), "Never steer past boarding")
turns.breaks = nil
addon.GroundTiles[1] = {[2080]=tile(function(x) return x ~= 11 end)}
assert(not aim(at(11,10,32), turns, 1, 12), "A wall blocks the approach")
addon.GroundTiles[1] = {[2080]=tile(function() return true end)}

settings.terrainRouting = true
settings.stickToRoads = false
terrain.RoutingChanged()
assert(#assert(solve(player, stop)).path == 0, "Switching off restores the direct route")
print("Verified preference for a longer mapped road, short off-road approaches and both cache modes")
