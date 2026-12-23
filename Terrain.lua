local _, addon = ...
local Terrain = {}
addon.Terrain = Terrain

local GRID, SNAP, MAX_EDGES, MAX_ZONES = 16, 65, 900, 12
local HILLSBRAD = 1424
-- Traced on the user's Forever Hillsbrad world map. These are approximate
-- road approaches and a river centerline, not a surveyed terrain mesh.
local river = {
    { .738, .022 }, { .692, .098 }, { .675, .166 }, { .677, .248 },
    { .669, .325 }, { .644, .387 }, { .628, .407 }, { .597, .437 },
    { .566, .486 }, { .553, .548 }, { .548, .604 }, { .540, .633 },
}
local bridge = { { .588, .378 }, { .611, .399 }, { .628, .408 }, { .652, .423 }, { .675, .430 } }
local riverSegments = {}
local riverMinX, riverMaxX, riverMinY, riverMaxY = 1, 0, 1, 0
for i = 2, #river do
    local p, q = river[i - 1], river[i]
    local minX, maxX = math.min(p[1], q[1]), math.max(p[1], q[1])
    local minY, maxY = math.min(p[2], q[2]), math.max(p[2], q[2])
    riverMinX, riverMaxX = math.min(riverMinX, minX), math.max(riverMaxX, maxX)
    riverMinY, riverMaxY = math.min(riverMinY, minY), math.max(riverMaxY, maxY)
    riverSegments[#riverSegments + 1] = {p, q, minX, maxX, minY, maxY}
end

local saved, options, project
local graphs, cache, snaps = {}, {}, {}
local bridgePoints
local previous, anchor, walked, lastTime, lastMoving
local Push, Pop

local function Position(p)
    if issecretvalue and (issecretvalue(p) or (p and (issecretvalue(p.mapID) or issecretvalue(p.continentID)
        or issecretvalue(p.x) or issecretvalue(p.y) or issecretvalue(p.worldX) or issecretvalue(p.worldY)))) then
        return false
    end
    return p and type(p.mapID) == "number" and type(p.continentID) == "number"
        and type(p.worldX) == "number" and type(p.worldY) == "number"
        and type(p.x) == "number" and type(p.y) == "number"
        and p.x >= 0 and p.x <= 1 and p.y >= 0 and p.y <= 1
end

local function Yards(a, b)
    local dx, dy = a.worldX - b.worldX, a.worldY - b.worldY
    return math.sqrt(dx * dx + dy * dy)
end

local function Side(ax, ay, bx, by, x, y)
    return (bx - ax) * (y - ay) - (by - ay) * (x - ax)
end

local function CrossesRiver(a, b)
    if not Terrain.HasBarriers(a.mapID) or a.mapID ~= b.mapID then return false end
    local ax, ay, bx, by = a.x, a.y, b.x, b.y
    local minX, maxX, minY, maxY = math.min(ax, bx), math.max(ax, bx), math.min(ay, by), math.max(ay, by)
    if maxX < riverMinX or minX > riverMaxX or maxY < riverMinY or minY > riverMaxY then return false end
    for _, segment in ipairs(riverSegments) do
        if maxX >= segment[3] and minX <= segment[4] and maxY >= segment[5] and minY <= segment[6] then
            local p, q = segment[1], segment[2]
            local near = Side(ax, ay, bx, by, p[1], p[2])
            local far = Side(ax, ay, bx, by, q[1], q[2])
            if near * far <= 0 and (near ~= 0 or far ~= 0)
                and Side(p[1], p[2], q[1], q[2], ax, ay) * Side(p[1], p[2], q[1], q[2], bx, by) < 0 then
                return true
            end
        end
    end
    return false
end

function Terrain.Enabled()
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
    return routing and (routing.terrainRouting ~= false or routing.stickToRoads == true)
end

-- Only this zone has a mapped barrier for short, direct encounter legs.
-- Long-distance travel still uses Plan, including roads and learned paths.
function Terrain.HasBarriers(mapID)
    return mapID == HILLSBRAD
end

function Terrain.Blocks(a, b)
    return Terrain.Enabled() and Position(a) and Position(b) and CrossesRiver(a, b)
end

function Terrain.BeginPass()
    cache, snaps = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
end

function Terrain.ResetSample()
    previous, anchor, walked, lastTime, lastMoving = nil, nil, nil, nil, nil
end

function Terrain.RoutingChanged()
    Terrain.ResetSample()
    Terrain.BeginPass()
    if addon.GroundPaths then addon.GroundPaths.CancelPending() end
end

function Terrain.Init(data, settings, mapPosition, onMapped)
    saved, options, project = data, settings, mapPosition
    if type(saved.zones) ~= "table" then saved.zones = {} end
    saved.serial = tonumber(saved.serial) or 0
    graphs, bridgePoints = {}, nil
    Terrain.BeginPass()
    Terrain.ResetSample()
    if addon.GroundPaths then
        addon.GroundPaths.Init(project, function()
            Terrain.BeginPass()
            if onMapped then onMapped() end
        end, Push, Pop)
    end
end

local function Flag(func, ...)
    if not func then return false end
    local value = func(...)
    return not (issecretvalue and issecretvalue(value)) and value == true
end

function Terrain.CanRecord(player)
    if not Position(player) or Flag(IsFlying) or Flag(IsSwimming) or Flag(IsFalling) or Flag(IsIndoors)
        or Flag(UnitOnTaxi, "player") or Flag(UnitInVehicle, "player") or Flag(UnitIsDeadOrGhost, "player")
        or Flag(IsInInstance) then return false end
    local map = C_Map.GetMapInfo and C_Map.GetMapInfo(player.mapID)
    return not map or not Enum or not Enum.UIMapType or map.mapType == Enum.UIMapType.Zone
end

local function Cell(p)
    return math.floor(p.worldX / GRID) .. ":" .. math.floor(p.worldY / GRID)
end

local function SaveEdge(a, b, length)
    local zones = saved.zones
    local id = a.mapID
    local zone = zones[id]
    if not zone or zone.continent ~= a.continentID then
        local count, oldestMap, oldest = 0
        for mapID, entry in pairs(zones) do
            count = count + 1
            if not oldest or (entry.at or 0) < oldest then oldestMap, oldest = mapID, entry.at or 0 end
        end
        if not zone and count >= MAX_ZONES then zones[oldestMap], graphs[oldestMap] = nil, nil end
        zone = { continent = a.continentID, records = {}, order = {}, head = 1 }
        zones[id] = zone
    end
    local key = Cell(a) .. ">" .. Cell(b)
    if zone.records[key] then return end
    if #zone.order >= MAX_EDGES then
        zone.records[zone.order[zone.head]] = nil
        zone.order[zone.head] = key
        zone.head = zone.head % MAX_EDGES + 1
    else
        zone.order[#zone.order + 1] = key
    end
    saved.serial = saved.serial + 1
    zone.at = saved.serial
    zone.records[key] = { a.x, a.y, a.worldX, a.worldY, b.x, b.y, b.worldX, b.worldY, length }
    graphs[id] = nil
    Terrain.BeginPass()
    return true
end

function Terrain.Sample(pos, now, grounded)
    if not Terrain.Enabled() or options.terrainLearn == false
        or not grounded or not Position(pos) then
        Terrain.ResetSample()
        return
    end
    local dt = lastTime and now - lastTime
    if not previous or previous.mapID ~= pos.mapID or previous.continentID ~= pos.continentID
        or not dt or dt <= 0 or dt > 1.85 then
        previous, anchor, walked, lastTime, lastMoving = pos, pos, 0, now, now
        return
    end
    local distance = Yards(previous, pos)
    previous, lastTime = pos, now
    -- Reject rapid jumps after teleports, taxis, or interrupted samples.
    if distance > dt * 17 + 2 or now - lastMoving > 4 then
        anchor, walked, lastMoving = pos, 0, now
        return
    end
    if distance < 0.7 then return end
    lastMoving, walked = now, walked + distance
    if Cell(anchor) == Cell(pos) then return end
    local a, length = anchor, walked
    anchor, walked = pos, 0
    if length >= 4 and length <= 45 then return SaveEdge(a, pos, length) end
end

local function Graph(mapID)
    if graphs[mapID] then return graphs[mapID] end
    local zone = saved.zones[mapID]
    if not zone or not next(zone.records) then return end
    local graph = { nodes = {}, edges = {}, continent = zone.continent }
    local function Node(x, y, wx, wy)
        local p = { mapID = mapID, continentID = zone.continent, x = x, y = y, worldX = wx, worldY = wy }
        local key = Cell(p)
        graph.nodes[key] = graph.nodes[key] or p
        return key
    end
    -- Keep one representative per cell. Each directed edge still came from a
    -- real traversal, and adjacent cells cannot connect just by being close.
    for _, id in ipairs(zone.order) do
        local row = zone.records[id]
        if row then
            local from = Node(row[1], row[2], row[3], row[4])
            local to = Node(row[5], row[6], row[7], row[8])
            local edges = graph.edges[from] or {}
            edges[to] = math.max(Yards(graph.nodes[from], graph.nodes[to]), row[9])
            graph.edges[from] = edges
        end
    end
    graphs[mapID] = graph
    return graph
end

local function Attach(graph, pos)
    if snaps[pos] then return snaps[pos] end
    local nearest = {}
    for key, point in pairs(graph.nodes) do
        local distance = Yards(pos, point)
        if distance <= SNAP and not CrossesRiver(pos, point) then
            local index = #nearest + 1
            while index > 1 and distance < nearest[index - 1].distance do index = index - 1 end
            if index <= 3 then
                table.insert(nearest, index, { key = key, distance = distance })
                nearest[4] = nil
            end
        end
    end
    snaps[pos] = nearest
    return nearest
end

Push = function(heap, item)
    local i = #heap + 1
    while i > 1 do
        local parent = math.floor(i / 2)
        if heap[parent].score <= item.score then break end
        heap[i], i = heap[parent], parent
    end
    heap[i] = item
end

Pop = function(heap)
    local first, last = heap[1], table.remove(heap)
    if #heap == 0 then return first end
    local i = 1
    while i * 2 <= #heap do
        local child = i * 2
        if heap[child + 1] and heap[child + 1].score < heap[child].score then child = child + 1 end
        if heap[child].score >= last.score then break end
        heap[i], i = heap[child], child
    end
    heap[i] = last
    return first
end

local function Simplify(path)
    local output, tolerance = {}, 5
    local function Section(first, last)
        if last <= first + 1 then output[#output + 1] = path[first] return end
        local a, b = path[first], path[last]
        local dx, dy = b.worldX - a.worldX, b.worldY - a.worldY
        local norm = dx * dx + dy * dy
        local furthest, max = nil, tolerance * tolerance
        for index = first + 1, last - 1 do
            local x, y = path[index].worldX - a.worldX, path[index].worldY - a.worldY
            local t = norm > 0 and math.max(0, math.min(1, (x * dx + y * dy) / norm)) or 0
            local deviation = (x - dx * t) ^ 2 + (y - dy * t) ^ 2
            if deviation > max then furthest, max = index, deviation end
        end
        if furthest then Section(first, furthest) Section(furthest, last)
        else output[#output + 1] = a end
    end
    Section(1, #path)
    output[#output + 1] = path[#path]
    return output
end

local function Learned(a, b, direct, crossing, preferRoads)
    if direct < 42 then return end
    local graph = Graph(a.mapID)
    if not graph or graph.continent ~= a.continentID then return end
    local starts, goals = Attach(graph, a), Attach(graph, b)
    if #starts == 0 or #goals == 0 then return end
    local finish, heap, best, via, head = {}, {}, {}, {}, {}
    local connectorCost = preferRoads and 2.5 or 1.25
    for _, point in ipairs(goals) do finish[point.key] = point.distance end
    for _, point in ipairs(starts) do
        local cost = point.distance * connectorCost
        best[point.key], head[point.key] = cost, point.distance
        Push(heap, { key = point.key, cost = cost, score = cost + Yards(graph.nodes[point.key], b) })
    end
    local key, cost, connectors, observed
    local ceiling = direct * (preferRoads and 3 or 2.1) + 45
    for _ = 1, 440 do
        if #heap == 0 then break end
        local current = Pop(heap)
        if current.score > (cost or ceiling) then break end
        local at = current.key
        if current.cost == best[at] then
            local tail = finish[at]
            if tail then
                local ends = head[at] + tail
                local middle = current.cost - head[at] * connectorCost
                local total = current.cost + tail * connectorCost
                if middle >= math.max(24, direct * .40) and ends <= middle * .55 and (not cost or total < cost) then
                    key, cost, connectors, observed = at, total, ends, middle
                end
            end
            for to, distance in pairs(graph.edges[at] or {}) do
                local step = current.cost + distance
                if step < (best[to] or math.huge) then
                    local score = step + Yards(graph.nodes[to], b)
                    if score <= (cost or ceiling) then
                        best[to], via[to], head[to] = step, at, head[at]
                        Push(heap, { key = to, cost = step, score = score })
                    end
                end
            end
        end
    end
    if not key or (not crossing and cost > direct * (preferRoads and 2.5 or 1.55) + 24) then return end
    local path = {}
    while key do
        table.insert(path, 1, graph.nodes[key])
        key = via[key]
    end
    return { path = Simplify(path), yards = connectors + observed, seconds = (connectors * 1.25 + observed) / 7,
        source = "Recorded ground path" }
end

local function MappedBridge(a, b)
    if not bridgePoints then
        local points = {}
        for _, point in ipairs(bridge) do
            local p = project(HILLSBRAD, point[1], point[2])
            if not Position(p) or p.continentID ~= a.continentID then return end
            points[#points + 1] = p
        end
        bridgePoints = points
    end
    local best
    for _, direction in ipairs({ 1, -1 }) do
        local path = {}
        local first, last = direction > 0 and 1 or #bridgePoints, direction > 0 and #bridgePoints or 1
        for index = first, last, direction do path[#path + 1] = bridgePoints[index] end
        if not CrossesRiver(a, path[1]) and not CrossesRiver(path[#path], b) then
            local corridor = 0
            for i = 2, #path do corridor = corridor + Yards(path[i - 1], path[i]) end
            local ends = Yards(a, path[1]) + Yards(path[#path], b)
            local candidate = { path = path, yards = corridor + ends, seconds = (corridor + ends * 1.25) / 7,
                source = "Mapped Hillsbrad bridge" }
            if not best or candidate.seconds < best.seconds then best = candidate end
        end
    end
    return best
end

function Terrain.Plan(a, b, requestMap)
    if not Terrain.Enabled() or not Position(a) or not Position(b)
        or a.continentID ~= b.continentID then return end
    local row = cache[a]
    if not requestMap and row and row[b] ~= nil then return row[b] or nil end
    local crossing = CrossesRiver(a, b)
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
    local preferRoads = routing.stickToRoads == true and not (a.floorNumber or b.floorNumber or a.indoors or b.indoors)
    local plan = not crossing and addon.GroundPaths and addon.GroundPaths.Plan(a, b, requestMap, preferRoads)
    if a.mapID == b.mapID and (not plan or (preferRoads and not plan.usesRoad)) then
        plan = Learned(a, b, Yards(a, b), crossing, preferRoads) or plan
        local mapped = crossing and MappedBridge(a, b)
        if mapped and (not plan or mapped.seconds < plan.seconds) then plan = mapped end
    end
    if not row then row = {} cache[a] = row end
    row[b] = plan or false
    return plan
end
