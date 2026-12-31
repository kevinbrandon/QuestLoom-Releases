local _, addon = ...
local Ground = {}
addon.GroundPaths = Ground

-- The ADT origin is tile (32,32). Each 533 1/3-yard tile contains 128 walkability cells per axis.
local STRIDE, CELL = 8192, 25 / 6
local ROAD_CONNECTOR_COST, ROAD_HEURISTIC = 3, 1.4
local SEARCH_LIMIT, ROAD_SEARCH_LIMIT = 8000, 16000
local REJOIN_RADIUS = 8
local deltas = {{1,0}, {-1,0}, {0,1}, {0,-1}, {1,1}, {1,-1}, {-1,1}, {-1,-1}}
for _, dir in ipairs(deltas) do
    dir.offset = dir[2] * STRIDE + dir[1]
    dir.diagonal = dir[1] ~= 0 and dir[2] ~= 0
    dir.step = dir.diagonal and 1.41421356237 or 1
end
local cache, order, jobs, bounds = {}, {}, {}, {}
local push, pop, project, changed, workerQueued
local latestByGoal = {}
local PENDING = {}
-- Decode only tiles touched by a search. Each decoded tile is 2 KiB.
local decoded, tileOrder = {}, {}
local function FromHex(pair)
    return string.char(tonumber(pair, 16))
end

local function TileBits(encoded)
    local data = decoded[encoded]
    if data then return data end
    local packed = encoded:gsub("..", FromHex)
    local chunks, i = {}, 1
    while i <= #packed do
        local control = packed:byte(i)
        local count = control % 128 + 1
        if control >= 128 then
            chunks[#chunks + 1] = packed:sub(i + 1, i + 1):rep(count)
            i = i + 2
        else
            chunks[#chunks + 1] = packed:sub(i + 1, i + count)
            i = i + 1 + count
        end
    end
    data = table.concat(chunks)
    decoded[encoded] = data
    tileOrder[#tileOrder + 1] = encoded
    if #tileOrder > 96 then decoded[table.remove(tileOrder, 1)] = nil end
    return data
end

local bitMasks = {1, 2, 4, 8, 16, 32, 64, 128}
local function Open(tiles, x, y)
    if x < 0 or x >= STRIDE or y < 0 or y >= STRIDE then return false end
    local tile = tiles[math.floor(y / 128) * 64 + math.floor(x / 128)]
    if not tile then return false end
    local bits = decoded[tile] or TileBits(tile)
    local byte = bits:byte((y % 128) * 16 + math.floor(x % 128 / 8) + 1)
    return math.floor(byte / bitMasks[x % 8 + 1]) % 2 == 1
end

-- Traverse every grid cell intersected by the segment, including both sides of a corner.
local function ClearLine(tiles, ax, ay, bx, by, roads)
    local x, y, tx, ty = math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by)
    local dx, dy = bx - ax, by - ay
    local sx, sy = dx >= 0 and 1 or -1, dy >= 0 and 1 or -1
    local mx = dx == 0 and math.huge or ((dx > 0 and x + 1 or x) - ax) / dx
    local my = dy == 0 and math.huge or ((dy > 0 and y + 1 or y) - ay) / dy
    local stepX, stepY = 1 / math.abs(dx), 1 / math.abs(dy)
    if roads and not Open(roads, x, y) then return false end
    while x ~= tx or y ~= ty do
        local moveX = x ~= tx and (y == ty or mx <= my + 1e-10)
        local moveY = y ~= ty and (x == tx or my <= mx + 1e-10)
        if moveX and moveY and (not Open(tiles, x + sx, y) or not Open(tiles, x, y + sy)) then return false end
        if moveX then x, mx = x + sx, mx + stepX end
        if moveY then y, my = y + sy, my + stepY end
        if not Open(tiles, x, y) or (roads and not Open(roads, x, y)) then return false end
    end
    return true
end

local function Center(cell)
    return cell % STRIDE + .5, math.floor(cell / STRIDE) + .5
end

local function OnRoad(roads, cell)
    return Open(roads, cell % STRIDE, math.floor(cell / STRIDE))
end

local function Corridor(job, at)
    local reverse = {}
    local spans = job.roads and {}
    local onRoad, span, usesRoad = nil, 1, false
    while at do
        local index = #reverse + 1
        reverse[index] = at
        if spans then
            local road = OnRoad(job.roads, at)
            if onRoad ~= road then span = index
            elseif road then usesRoad = true end
            spans[index], onRoad = span, road
        end
        at = job.via[at]
    end
    local path, index = {reverse[#reverse], usesRoad = usesRoad}, #reverse
    while index > 1 do
        local x, y = Center(reverse[index])
        -- Shortcut inside a road or approach segment without skipping across its ends.
        local limit = spans and math.min(index - 1, spans[index]) or 1
        local roads = spans and OnRoad(job.roads, reverse[index]) and job.roads
        local last, step = index - 1, 2
        -- Probe longer shortcuts exponentially to bound line checks on a long open stretch.
        while last > limit do
            local probe = math.max(limit, index - step)
            local px, py = Center(reverse[probe])
            if not ClearLine(job.tiles, x, y, px, py, roads) then break end
            last, step = probe, step * 2
        end
        local blocked = math.max(limit, index - step)
        while last - blocked > 1 do
            local probe = math.floor((last + blocked) / 2)
            local px, py = Center(reverse[probe])
            if ClearLine(job.tiles, x, y, px, py, roads) then last = probe else blocked = probe end
        end
        path[#path + 1], index = reverse[last], last
    end
    return path
end

local function Distance(x, y, tx, ty)
    local dx, dy = math.abs(tx - x), math.abs(ty - y)
    return math.max(dx, dy) + .41421356237 * math.min(dx, dy)
end

-- A priced cell is known to be open. Use a negative sentinel for obstacles
-- so the other seven approaches can also skip the atlas lookup.
local function Walkable(job, key, x, y)
    if x < 0 or x >= STRIDE or y < 0 or y >= STRIDE then return false end
    local known = job.cost[key]
    if known then return known >= 0 end
    if Open(job.tiles, x, y) then return true end
    job.cost[key] = -1
    return false
end

local function Advance(job)
    local spare, heap, costs = job.spare, job.heap, job.cost
    for _ = 1, 96 do
        if #heap == 0 or job.visits >= job.limit then return false end
        local entry = pop(heap)
        local at, current = entry.key, entry.cost
        if at == job.goal then return Corridor(job, at) end
        -- Reuse the popped record for the first improved neighbor. Only
        -- touch the free list for additional neighbors or unused entries.
        if current == costs[at] then
            job.visits = job.visits + 1
            local x, y = at % STRIDE, math.floor(at / STRIDE)
            for i = 1, #deltas do
                local dir = deltas[i]
                local key, step = at + dir.offset, dir.step
                local best = costs[key]
                -- Most neighbors are already cheaper. Defer coordinate
                -- calculations and atlas lookups until we can improve one.
                if not best or current + step < best then
                    local nx, ny = x + dir[1], y + dir[2]
                    if Walkable(job, key, nx, ny)
                        and (not dir.diagonal or Walkable(job, at + dir[1], nx, y) and Walkable(job, key - dir[1], x, ny)) then
                        local offRoad = job.roads and not Open(job.roads, nx, ny)
                        local cost = current + step * (offRoad and ROAD_CONNECTOR_COST or 1)
                        if not best or cost < best then
                            costs[key], job.via[key] = cost, at
                            local nextEntry = entry or table.remove(spare) or {}
                            entry = nil
                            nextEntry.key, nextEntry.cost = key, cost
                            nextEntry.score = cost + job.heuristic * Distance(nx, ny, job.tx, job.ty)
                            push(heap, nextEntry)
                        end
                    end
                end
            end
        end
        if entry then spare[#spare + 1] = entry end
    end
end

local function Remember(key, goalKey, answer)
    cache[key] = answer
    if answer then latestByGoal[goalKey] = key end
    order[#order + 1] = {key, goalKey}
    if #order > 256 then
        local old = table.remove(order, 1)
        cache[old[1]] = nil
        if latestByGoal[old[2]] == old[1] then latestByGoal[old[2]] = nil end
    end
end

local function Work()
    local job = jobs[1]
    if not job then workerQueued = nil return end
    local answer
    if job.city then answer = addon.CityPaths.Advance(job, push, pop)
    else answer = Advance(job) end
    if answer ~= nil then
        Remember(job.key, job.goalKey, answer)
        table.remove(jobs, 1)
        if changed and (answer or #jobs == 0) then changed() end
    end
    if #jobs > 0 then C_Timer.After(.01, Work) else workerQueued = nil end
end

if addon.Profiler then Work = addon.Profiler.Wrap("Ground search slice", Work) end

local function Queue(job, key, goalKey)
    job.key, job.goalKey = key, goalKey
    jobs[#jobs+1] = job
    cache[key] = PENDING
    if not workerQueued then workerQueued = true C_Timer.After(0, Work) end
end

function Ground.Init(mapPosition, onReady, heapPush, heapPop)
    project, changed, push, pop = mapPosition, onReady, heapPush, heapPop
    cache, order, jobs, bounds, latestByGoal = {}, {}, {}, {}, {}
end

function Ground.CancelPending()
    for _, job in ipairs(jobs) do cache[job.key] = nil end
    jobs = {}
end

-- Both ground paths and the header map use the outdoor world's north/west axes.
function Ground.ZoneBounds(mapID)
    if not project then return end
    if bounds[mapID] == nil then
        local map = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        if map and Enum and Enum.UIMapType and (not issecretvalue or not issecretvalue(map.mapType))
            and map.mapType == Enum.UIMapType.Zone then
            local nw, se = project(mapID, .25, .25), project(mapID, .75, .75)
            if nw and se and nw.continentID and nw.continentID == se.continentID
                and nw.worldX and se.worldX and nw.worldY and se.worldY
                and nw.worldX > se.worldX and nw.worldY > se.worldY then
                local height, width = 2 * (nw.worldX - se.worldX), 2 * (nw.worldY - se.worldY)
                bounds[mapID] = {continentID=nw.continentID, north=nw.worldX + .25 * height,
                    west=nw.worldY + .25 * width, height=height, width=width}
            end
        end
    end
    return bounds[mapID]
end

local function Grid(pos)
    return 4096 - pos.worldY / CELL, 4096 - pos.worldX / CELL
end

-- A player beside a road can pass the cached entrance without ever
-- stepping on it. Project onto the first continuous stretch of road,
-- checking both the approach and the remaining road after grid rounding.
local function RoadEntry(tiles, roads, old, first, limit, x, y)
    local px, py = Center(old[first])
    for i = first + 1, limit do
        local nx, ny = Center(old[i])
        local dx, dy = nx - px, ny - py
        local along = (x - px) * dx + (y - py) * dy
        if along <= 0 then break end
        -- Passing the end of this road needs a fresh search. Joining
        -- across the gap could bypass a required turn or obstacle.
        if not OnRoad(roads, old[i]) then return end
        local t = along / (dx * dx + dy * dy)
        if t < 1 then
            local mx, my = math.floor(px + t * dx), math.floor(py + t * dy)
            if ClearLine(tiles, x, y, mx + .5, my + .5)
                and ClearLine(tiles, mx + .5, my + .5, nx, ny, roads) then
                local cell = my * STRIDE + mx
                if cell == old[i] then return i end
                return i, cell
            end
            break
        end
        first, px, py = i, nx, ny
    end
    return first
end

-- Rejoin the latest mapped leg as the player moves without enqueueing a fresh search every four yards.
local function Rejoin(tiles, start, goalKey, roads)
    local old = cache[latestByGoal[goalKey]]
    if not old then return end
    local x, y = Center(start)
    -- Keep the reuse radius anchored to the original solve. Each rejoin
    -- replaces old[1], so following it can drag a stale bend across the zone.
    local origin = old.origin or old[1]
    local ox, oy = Center(origin)
    local distance = math.max(math.abs(x - ox), math.abs(y - oy))
    -- Allow one more search radius for a temporary connection while a
    -- replacement runs. Never promote this extension to a solved route.
    if distance > 2 * REJOIN_RADIUS then return end
    local limit = math.min(4, #old)
    local roadOnly = roads and old.usesRoad and Open(roads, math.floor(x), math.floor(y)) and roads
    if roads and old.usesRoad and not roadOnly then
        for i = 1, limit do
            if OnRoad(roads, old[i]) then
                local entry
                limit, entry = RoadEntry(tiles, roads, old, i, limit, x, y)
                if not limit then return end
                if entry then
                    local cells = {start, entry, usesRoad = true, origin = origin}
                    for j = limit, #old do cells[#cells + 1] = old[j] end
                    return cells, distance > REJOIN_RADIUS
                end
                break
            end
        end
    end
    for i = limit, 1, -1 do
        local px, py = Center(old[i])
        if ClearLine(tiles, x, y, px, py, roadOnly) then
            local cells = {start, usesRoad = old.usesRoad, origin = origin}
            -- The next bend can be hidden even though part of its approach
            -- is visible. Try joining along it before walking back to a
            -- previous vertex. Rounding to cell centers requires both checks.
            local join = i
            local nx, ny
            if i < limit then nx, ny = Center(old[i + 1]) end
            if nx and (x - px) * (nx - px) + (y - py) * (ny - py) > 0 then
                for step = 3, 1, -1 do
                    local mx = math.floor(px + (nx - px) * step / 4)
                    local my = math.floor(py + (ny - py) * step / 4)
                    if ClearLine(tiles, x, y, mx + .5, my + .5, roadOnly)
                        and ClearLine(tiles, mx + .5, my + .5, nx, ny, roadOnly) then
                        cells[2] = my * STRIDE + mx
                        join = i + 1
                        break
                    end
                end
            end
            for j = join, #old do cells[#cells + 1] = old[j] end
            return cells, distance > REJOIN_RADIUS
        end
    end
end

-- Movement can change the start cell several times before the next solve
-- completes. Wait for that corridor and let Rejoin validate the connection
-- on the next display tick. Never mark an unsearched start as solved.
local function NearbyPending(goalKey, x, y)
    for _, job in ipairs(jobs) do
        if job.goalKey == goalKey and math.abs(job.x - x) <= REJOIN_RADIUS
            and math.abs(job.y - y) <= REJOIN_RADIUS then return true end
    end
end

local function RoadsNearLeg(continent, x, y, tx, ty)
    local roads = addon.RoadTiles and addon.RoadTiles[continent]
    if not roads then return end
    local padding = 48 -- Check for a road within 200 yards of the leg's bounds.
    local left = math.max(0, math.floor((math.min(x, tx) - padding) / 128))
    local right = math.min(63, math.floor((math.max(x, tx) + padding) / 128))
    local top = math.max(0, math.floor((math.min(y, ty) - padding) / 128))
    local bottom = math.min(63, math.floor((math.max(y, ty) + padding) / 128))
    for row = top, bottom do
        for col = left, right do if roads[row * 64 + col] then return roads end end
    end
end

function Ground.CityPlan(a, b, request, roads, world)
    local city = addon.CityPaths
    local start, goal = city.Locate(a), city.Locate(b)
    if not start or not goal then return end
    local goalKey = (roads and "city-road/" or "city/") .. a.mapID .. "/" .. goal
    local key = goalKey .. "/" .. start
    local chain = cache[key]
    if chain == nil then
        local last = cache[latestByGoal[goalKey]]
        if last and last[start] then chain = last
        elseif start == goal then chain = {goal=goal}
        elseif request then
            if #jobs >= 12 then return nil, "pending" end
            for _, job in ipairs(jobs) do
                if job.goalKey == goalKey then return nil, "pending" end
            end
            Queue(city.Search(a.mapID, start, goal, roads), key, goalKey)
            return nil, "pending"
        end
    end
    if chain == PENDING then return nil, "pending" end
    if chain then return city.Route(chain, start, a, b, project, world) end
end

-- A road entrance is often beside the player, then behind them a few
-- ticks later. Steer toward a short, visible stretch of the same road.
-- Keep this separate from the cached path and its travel cost.
local ROAD_LOOKAHEAD = 5 -- cells, about three seconds at a run
function Ground.RoadAim(player, path, index, yards)
    if yards > ROAD_LOOKAHEAD * CELL then return end
    local tiles = addon.GroundTiles[player.continentID]
    local roads = addon.RoadTiles[player.continentID]
    if not tiles or not roads then return end
    local ax, ay = Grid(player)
    local x, y = math.floor(ax), math.floor(ay)
    if not Open(tiles, x, y) then return end
    local stay = Open(roads, x, y) and roads
    local px, py = Grid(path[index])
    local remaining = ROAD_LOOKAHEAD
    local aimIndex
    for i = index + 1, #path do
        local point = path[i]
        if point.onRoad == nil or path.breaks and path.breaks[i] then break end
        local bx, by = Grid(point)
        local dx, dy = bx - px, by - py
        local length = math.sqrt(dx*dx + dy*dy)
        if length > 0 then
            -- The last road exit can also be behind us. If already on
            -- the final approach, follow it instead of re-entering the road.
            if i == #path and not point.onRoad and not stay and (ax-px)*dx + (ay-py)*dy > 0
                and (ax-bx)^2 + (ay-by)^2 <= ROAD_LOOKAHEAD^2 and ClearLine(tiles, ax, ay, bx, by) then
                return point, i
            end
            local t = math.min(1, remaining / length)
            local tx, ty = px + t*dx, py + t*dy
            if point.onRoad and (t == 1 or path[i-1].onRoad) and ClearLine(tiles, ax, ay, tx, ty, stay) then
                if t < 1 then
                    return {continentID=player.continentID, worldX=(4096-ty)*CELL, worldY=(4096-tx)*CELL}, i-1
                end
                aimIndex = i
            end
            remaining = remaining - length
            if remaining <= 0 then break end
        end
        px, py = bx, by
    end
    if aimIndex then return path[aimIndex], aimIndex end
end

function Ground.Plan(a, b, request, preferRoads)
    local tiles = addon.GroundTiles and addon.GroundTiles[a.continentID]
    if not tiles or not project or a.continentID ~= b.continentID
        or not (a.worldX and a.worldY and b.worldX and b.worldY) then return end
    if a.floorNumber or b.floorNumber or a.indoors or b.indoors then return end
    local zone, destination = Ground.ZoneBounds(a.mapID), Ground.ZoneBounds(b.mapID)
    if not zone or zone.continentID ~= a.continentID or not destination or destination.continentID ~= b.continentID then return end
    local ax, ay = Grid(a)
    local bx, by = Grid(b)
    local x, y, tx, ty = math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by)
    if math.max(math.abs(x - tx), math.abs(y - ty)) > 1200 then return end
    local start, goal = y * STRIDE + x, ty * STRIDE + tx
    local roads = preferRoads and start ~= goal and RoadsNearLeg(a.continentID, x, y, tx, ty)
    local goalKey = (roads and "road/" or "") .. a.continentID .. "/" .. goal
    local key = goalKey .. "/" .. start
    local cells = cache[key]
    if cells == PENDING and request then
        cells = Rejoin(tiles, start, goalKey, roads)
    elseif cells == nil and request and Open(tiles, x, y) and Open(tiles, tx, ty) then
        local temporary
        if ClearLine(tiles, x + .5, y + .5, tx + .5, ty + .5, roads) then cells = {start, goal, usesRoad = not not roads}
        else cells, temporary = Rejoin(tiles, start, goalKey, roads) end
        if cells and not temporary then
            Remember(key, goalKey, cells)
        elseif #jobs < 12 and not NearbyPending(goalKey, x, y) then
            Queue({tiles=tiles, roads=roads, x=x, y=y, tx=tx, ty=ty, goal=goal, visits=0, spare={},
                limit=roads and ROAD_SEARCH_LIMIT or SEARCH_LIMIT, heuristic=roads and ROAD_HEURISTIC or 1,
                heap={{key=start, cost=0, score=0}}, cost={[start]=0}, via={}}, key, goalKey)
        end
    end
    if not cells or cells == PENDING then
        if roads then return Ground.Plan(a, b, request and cells == false) end
        return
    end
    local path, yards, previous = {}, 0, a
    local first, last = 1, #cells
    local roadOnly = cells.usesRoad and roads
    if #cells == 2 and ClearLine(tiles, ax, ay, bx, by, roadOnly) then
        last = 0
    elseif not roadOnly then
        if ClearLine(tiles, ax, ay, Center(cells[2])) then first = 2 end
        local px, py = Center(cells[#cells - 1])
        if (#cells > 2 or first == 1) and ClearLine(tiles, px, py, bx, by) then last = last - 1 end
    end
    for i = first, last do
        local cx, cy = Center(cells[i])
        local wx, wy = (4096 - cy) * CELL, (4096 - cx) * CELL
        local point = {mapID=a.mapID, continentID=a.continentID, worldX=wx, worldY=wy,
            x=(zone.west-wy)/zone.width, y=(zone.north-wx)/zone.height}
        if roadOnly then point.onRoad = OnRoad(roads, cells[i]) end
        path[#path + 1] = point
        yards = yards + math.sqrt((wx-previous.worldX)^2 + (wy-previous.worldY)^2)
        previous = point
    end
    yards = yards + math.sqrt((b.worldX-previous.worldX)^2 + (b.worldY-previous.worldY)^2)
    local source = roadOnly and "Mapped roads and paths" or "Estimated outdoor terrain path"
    return {path=path, yards=yards, seconds=yards * 1.25 / 7, source=source, usesRoad=cells.usesRoad}
end
