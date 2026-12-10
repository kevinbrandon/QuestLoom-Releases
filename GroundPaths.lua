local _, addon = ...
local Ground = {}
addon.GroundPaths = Ground

-- The ADT origin is tile (32,32). Each 533 1/3-yard tile contains 128 walkability cells per axis.
local STRIDE, CELL = 8192, 25 / 6
local deltas = {{1,0}, {-1,0}, {0,1}, {0,-1}, {1,1}, {1,-1}, {-1,1}, {-1,-1}}
local cache, order, jobs, bounds = {}, {}, {}, {}
local push, pop, project, changed
local latestByGoal = {}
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
local function ClearLine(tiles, ax, ay, bx, by)
    local x, y, tx, ty = math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by)
    local dx, dy = bx - ax, by - ay
    local sx, sy = dx >= 0 and 1 or -1, dy >= 0 and 1 or -1
    local mx = dx == 0 and math.huge or ((dx > 0 and x + 1 or x) - ax) / dx
    local my = dy == 0 and math.huge or ((dy > 0 and y + 1 or y) - ay) / dy
    local stepX, stepY = 1 / math.abs(dx), 1 / math.abs(dy)
    while x ~= tx or y ~= ty do
        local moveX = x ~= tx and (y == ty or mx <= my + 1e-10)
        local moveY = y ~= ty and (x == tx or my <= mx + 1e-10)
        if moveX and moveY and (not Open(tiles, x + sx, y) or not Open(tiles, x, y + sy)) then return false end
        if moveX then x, mx = x + sx, mx + stepX end
        if moveY then y, my = y + sy, my + stepY end
        if not Open(tiles, x, y) then return false end
    end
    return true
end

local function Center(cell)
    return cell % STRIDE + .5, math.floor(cell / STRIDE) + .5
end

local function Corridor(job, at)
    local reverse = {}
    while at do
        reverse[#reverse + 1] = at
        at = job.via[at]
    end
    local path, index = {reverse[#reverse]}, #reverse
    while index > 1 do
        local x, y = Center(reverse[index])
        local last, step = index - 1, 2
        -- Probe longer shortcuts exponentially to bound line checks on a long open stretch.
        while last > 1 do
            local probe = math.max(1, index - step)
            if not ClearLine(job.tiles, x, y, Center(reverse[probe])) then break end
            last, step = probe, step * 2
        end
        local blocked = math.max(1, index - step)
        while last - blocked > 1 do
            local probe = math.floor((last + blocked) / 2)
            if ClearLine(job.tiles, x, y, Center(reverse[probe])) then last = probe else blocked = probe end
        end
        path[#path + 1], index = reverse[last], last
    end
    return path
end

local function Distance(x, y, tx, ty)
    local dx, dy = math.abs(tx - x), math.abs(ty - y)
    return math.max(dx, dy) + .41421356237 * math.min(dx, dy)
end

local function Advance(job)
    for _ = 1, 96 do
        if #job.heap == 0 or job.visits >= 8000 then return false end
        local entry = pop(job.heap)
        if entry.key == job.goal then return Corridor(job, entry.key) end
        if entry.cost == job.cost[entry.key] then
            job.visits = job.visits + 1
            local x, y = entry.key % STRIDE, math.floor(entry.key / STRIDE)
            for _, dir in ipairs(deltas) do
                local nx, ny = x + dir[1], y + dir[2]
                local diagonal = dir[1] ~= 0 and dir[2] ~= 0
                local cost = entry.cost + (diagonal and 1.41421356237 or 1)
                local key = ny * STRIDE + nx
                if cost < (job.cost[key] or math.huge) and Open(job.tiles, nx, ny)
                    and (not diagonal or Open(job.tiles, nx, y) and Open(job.tiles, x, ny)) then
                    job.cost[key], job.via[key] = cost, entry.key
                    push(job.heap, { key=key, cost=cost, score=cost + Distance(nx, ny, job.tx, job.ty) })
                end
            end
        end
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
    if not job then return end
    local answer = Advance(job)
    if answer ~= nil then
        Remember(job.key, job.goalKey, answer)
        table.remove(jobs, 1)
        if changed and (answer or #jobs == 0) then changed() end
    end
    if #jobs > 0 then C_Timer.After(.01, Work) end
end

if addon.Profiler then Work = addon.Profiler.Wrap("Ground search slice", Work) end

function Ground.Init(mapPosition, onReady, heapPush, heapPop)
    project, changed, push, pop = mapPosition, onReady, heapPush, heapPop
    cache, order, jobs, bounds, latestByGoal = {}, {}, {}, {}, {}
end

local function Zone(mapID, continent)
    if bounds[mapID] == nil then
        local map = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        if map and Enum and Enum.UIMapType and (not issecretvalue or not issecretvalue(map.mapType))
            and map.mapType == Enum.UIMapType.Zone then
            local nw, se = project(mapID, .25, .25), project(mapID, .75, .75)
            if nw and se and nw.continentID == continent and se.continentID == continent
                and nw.worldX and se.worldX and nw.worldY and se.worldY
                and nw.worldX > se.worldX and nw.worldY > se.worldY then
                local height, width = 2 * (nw.worldX - se.worldX), 2 * (nw.worldY - se.worldY)
                bounds[mapID] = {north=nw.worldX + .25 * height, west=nw.worldY + .25 * width, height=height, width=width}
            end
        end
    end
    return bounds[mapID]
end

local function Grid(pos)
    return 4096 - pos.worldY / CELL, 4096 - pos.worldX / CELL
end

-- Rejoin the latest mapped leg as the player moves without enqueueing a fresh search every four yards.
local function Rejoin(tiles, start, goalKey)
    local old = cache[latestByGoal[goalKey]]
    if not old then return end
    local x, y = Center(start)
    local ox, oy = Center(old[1])
    if math.max(math.abs(x - ox), math.abs(y - oy)) > 8 then return end
    for i = math.min(4, #old), 1, -1 do
        if ClearLine(tiles, x, y, Center(old[i])) then
            local cells = {start}
            for j = i, #old do cells[#cells + 1] = old[j] end
            return cells
        end
    end
end

function Ground.Plan(a, b, request)
    local tiles = addon.GroundTiles and addon.GroundTiles[a.continentID]
    if not tiles or not project or a.continentID ~= b.continentID then return end
    if a.floorNumber or b.floorNumber or a.indoors or b.indoors then return end
    local zone = Zone(a.mapID, a.continentID)
    if not zone or not Zone(b.mapID, b.continentID) then return end
    local ax, ay = Grid(a)
    local bx, by = Grid(b)
    local x, y, tx, ty = math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by)
    if math.max(math.abs(x - tx), math.abs(y - ty)) > 1200 then return end
    local start, goal = y * STRIDE + x, ty * STRIDE + tx
    local goalKey = a.continentID .. "/" .. goal
    local key = goalKey .. "/" .. start
    local cells = cache[key]
    if cells == nil and request and Open(tiles, x, y) and Open(tiles, tx, ty) then
        if ClearLine(tiles, x + .5, y + .5, tx + .5, ty + .5) then cells = {start, goal}
        else cells = Rejoin(tiles, start, goalKey) end
        if cells then
            Remember(key, goalKey, cells)
        elseif #jobs < 12 then
            jobs[#jobs + 1] = {key=key, goalKey=goalKey, tiles=tiles, tx=tx, ty=ty, goal=goal, visits=0,
                heap={{key=start, cost=0, score=0}}, cost={[start]=0}, via={}}
            cache[key] = false
            if #jobs == 1 then C_Timer.After(0, Work) end
        end
    end
    if not cells then return end
    local path, yards, previous = {}, 0, a
    local first, last = 1, #cells
    if #cells == 2 and ClearLine(tiles, ax, ay, bx, by) then
        last = 0
    else
        if ClearLine(tiles, ax, ay, Center(cells[2])) then first = 2 end
        local px, py = Center(cells[#cells - 1])
        if (#cells > 2 or first == 1) and ClearLine(tiles, px, py, bx, by) then last = last - 1 end
    end
    for i = first, last do
        local cx, cy = Center(cells[i])
        local wx, wy = (4096 - cy) * CELL, (4096 - cx) * CELL
        local point = {mapID=a.mapID, continentID=a.continentID, worldX=wx, worldY=wy,
            x=(zone.west-wy)/zone.width, y=(zone.north-wx)/zone.height}
        path[#path + 1] = point
        yards = yards + math.sqrt((wx-previous.worldX)^2 + (wy-previous.worldY)^2)
        previous = point
    end
    yards = yards + math.sqrt((b.worldX-previous.worldX)^2 + (b.worldY-previous.worldY)^2)
    return {path=path, yards=yards, seconds=yards * 1.25 / 7, source="Estimated outdoor terrain path"}
end
