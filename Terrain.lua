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

local function MapPoint(p)
    if issecretvalue and (issecretvalue(p) or (p and (issecretvalue(p.mapID)
        or issecretvalue(p.x) or issecretvalue(p.y)))) then return false end
    return p and type(p.mapID) == "number" and type(p.x) == "number" and type(p.y) == "number"
        and p.x >= 0 and p.x <= 1 and p.y >= 0 and p.y <= 1
end

local function WorldPoint(p)
    if issecretvalue and (issecretvalue(p.continentID) or issecretvalue(p.worldX)
        or issecretvalue(p.worldY)) then return false end
    return type(p.continentID) == "number" and type(p.worldX) == "number" and type(p.worldY) == "number"
end

local function Position(p)
    return MapPoint(p) and WorldPoint(p)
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

local function CellKey(wx, wy)
    return math.floor(wx / GRID) .. ":" .. math.floor(wy / GRID)
end

local function Cell(p)
    return CellKey(p.worldX, p.worldY)
end

local function IndexNode(graph, node, component, offset)
    local x = math.floor(node.point.worldX / SNAP)
    local column = graph.columns[x] or {}
    graph.columns[x] = column
    graph.count = graph.count + 1
    node.order, node.component, node.offset = graph.count, component, offset
    column[#column + 1] = node
end

local function NewNode(graph, key, mapID, x, y, wx, wy)
    local point = {mapID=mapID, continentID=graph.continent, x=x, y=y, worldX=wx, worldY=wy}
    local node = {key=key, point=point, degree=0}
    graph.nodes[key] = node
    return node
end

-- At capacity the oldest edge is often the start of a continuous walk.
-- Remove a leaf only if the next record retains the other endpoint with
-- identical coordinates. Otherwise rebuild from the remaining records.
local function TrimStart(graph, zone)
    local row = zone.records[zone.order[zone.head]]
    local following = zone.records[zone.order[zone.head+1]]
    if not row or not following then return end
    for i=1,4 do if row[i+4] ~= following[i] then return end end
    local from = CellKey(row[3], row[4])
    local to = CellKey(row[7], row[8])
    local node, neighbor = graph.nodes[from], graph.nodes[to]
    if node.degree ~= 1 then return end
    local x = math.floor(node.point.worldX / SNAP)
    local column = graph.columns[x]
    for i, other in ipairs(column) do
        if other == node then table.remove(column, i) break end
    end
    if #column == 0 then graph.columns[x] = nil end
    neighbor.degree = neighbor.degree - 1
    if neighbor.via == node then neighbor.via = nil end
    graph.nodes[from], graph.edges[from] = nil, nil
    return true
end

-- Appending a leaf preserves all previous landmark distances. Its only
-- path to that landmark passes through the existing endpoint. A join or
-- shortcut between existing nodes requires a new component index.
local function ExtendWalk(graph, zone, from, to, a, b, length)
    if graph.nodes[from] and graph.nodes[to] then return end
    if #zone.order >= MAX_EDGES then
        -- Replacing an earlier slot can also change the representative of
        -- a retained cell. Rebuild if the new sample would reposition it.
        local node = graph.nodes[from] or graph.nodes[to]
        local point = graph.nodes[from] and a or b
        if node and (node.point.worldX ~= point.worldX or node.point.worldY ~= point.worldY
            or node.point.x ~= point.x or node.point.y ~= point.y) then return end
        if not TrimStart(graph, zone) then return end
    end
    local first, last = graph.nodes[from], graph.nodes[to]
    local origin = first or last
    first = first or NewNode(graph, from, a.mapID, a.x, a.y, a.worldX, a.worldY)
    last = last or NewNode(graph, to, b.mapID, b.x, b.y, b.worldX, b.worldY)
    length = math.max(length, Yards(first.point, last.point))
    -- Unique component identity even if the old root cell was evicted.
    if not origin then
        origin = first
        IndexNode(graph, first, {}, 0)
    end
    IndexNode(graph, origin == first and last or first, origin.component, origin.offset + length)
    first.degree, last.degree = first.degree+1, last.degree+1
    local edges = graph.edges[from] or {}
    edges[to], graph.edges[from] = length, edges
    return true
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
        zones[id], graphs[id] = zone, nil
    end
    local from, to = Cell(a), Cell(b)
    local key = from .. ">" .. to
    if zone.records[key] then return end
    if graphs[id] and not ExtendWalk(graphs[id], zone, from, to, a, b, length) then graphs[id] = nil end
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

-- Distances from one landmark per connected component give a lower bound
-- for every pair, even on a long winding path. Allow both directions here
-- at the cheaper cost. The actual route still requires directed evidence.
local function IndexWalks(graph)
    local neighbors, heap = {}, {}
    for key in pairs(graph.nodes) do neighbors[key] = {} end
    for from, edges in pairs(graph.edges) do
        for to, length in pairs(edges) do
            local weight = math.min(length, neighbors[from][to] or math.huge)
            neighbors[from][to], neighbors[to][from] = weight, weight
        end
    end
    local components, distances = {}, {}
    for _, root in ipairs(graph.roots) do
        if not distances[root] then
            distances[root] = 0
            heap[1] = {key = root, score = 0}
            while #heap > 0 do
                local entry = Pop(heap)
                local at = entry.key
                if not components[at] then
                    components[at] = root
                    for to, weight in pairs(neighbors[at]) do
                        local cost = entry.score + weight
                        if cost < (distances[to] or math.huge) then
                            distances[to] = cost
                            Push(heap, {key = to, score = cost})
                        end
                    end
                end
            end
        end
    end
    graph.roots = nil
    -- Preserve traversal order for equidistant connectors.
    for key, node in pairs(graph.nodes) do
        IndexNode(graph, node, components[key], distances[key])
    end
end

local function Graph(mapID)
    if graphs[mapID] then return graphs[mapID] end
    local zone = saved.zones[mapID]
    if not zone or not next(zone.records) then return end
    local graph = { nodes = {}, edges = {}, continent = zone.continent, columns = {}, roots = {}, count = 0 }
    local function Node(x, y, wx, wy)
        local key = CellKey(wx, wy)
        local node = graph.nodes[key]
        if not node then
            node = NewNode(graph, key, mapID, x, y, wx, wy)
            graph.roots[#graph.roots + 1] = key
        end
        node.degree = node.degree + 1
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
            edges[to] = math.max(Yards(graph.nodes[from].point, graph.nodes[to].point), row[9])
            graph.edges[from] = edges
        end
    end
    IndexWalks(graph)
    graphs[mapID] = graph
    return graph
end

local function Attach(graph, pos)
    if snaps[pos] then return snaps[pos] end
    local nearest = {}
    local x = math.floor(pos.worldX / SNAP)
    for i = x - 1, x + 1 do
        local column = graph.columns[i]
        for j = 1, column and #column or 0 do
            local node = column[j]
            local point = node.point
            local distance = Yards(pos, point)
            if distance <= SNAP and not CrossesRiver(pos, point) then
                local index = #nearest + 1
                while index > 1 do
                    local other = nearest[index - 1]
                    if other.distance < distance or (other.distance == distance and other.node.order < node.order) then break end
                    index = index - 1
                end
                if index <= 3 then
                    table.insert(nearest, index, { key = node.key, distance = distance, node = node })
                    nearest[4] = nil
                end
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
    local size = #heap
    local first, last = heap[1], heap[size]
    heap[size] = nil
    if size == 1 then return first end
    local i = 1
    while i * 2 < size do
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

local function WithinReach(starts, goals, limit)
    for _, start in ipairs(starts) do
        for _, goal in ipairs(goals) do
            if start.node.component == goal.node.component
                and math.abs(start.node.offset - goal.node.offset) <= limit + .000001 then return true end
        end
    end
end

local function Learned(a, b, direct, crossing, preferRoads)
    if direct < 42 then return end
    local graph = Graph(a.mapID)
    if not graph or graph.continent ~= a.continentID then return end
    local starts, goals = Attach(graph, a), Attach(graph, b)
    -- Reject only if even the shortest possible walk exceeds the acceptance threshold.
    local ceiling = direct * (preferRoads and 3 or 2.1) + 45
    local limit = crossing and ceiling or direct * (preferRoads and 2.5 or 1.55) + 24
    if #starts == 0 or #goals == 0 or not WithinReach(starts, goals, limit) then return end
    -- Each synchronous leg search owns a generation on this zone's nodes.
    -- Keep scratch fields off the positions shared with route displays.
    local generation = (graph.generation or 0) + 1
    graph.generation = generation
    local finish, heap = {}, {}
    local connectorCost = preferRoads and 2.5 or 1.25
    for _, point in ipairs(goals) do finish[point.key] = point.distance end
    for _, point in ipairs(starts) do
        local cost = point.distance * connectorCost
        local node = point.node
        node.generation, node.best, node.head, node.via = generation, cost, point.distance, nil
        Push(heap, { node = node, cost = cost, score = cost + Yards(node.point, b) })
    end
    local endNode, cost, connectors, observed
    for _ = 1, 440 do
        if #heap == 0 then break end
        local current = Pop(heap)
        if current.score > (cost or ceiling) then break end
        local at, elapsed = current.node, current.cost
        if elapsed == at.best then
            local tail = finish[at.key]
            if tail then
                local ends = at.head + tail
                local middle = elapsed - at.head * connectorCost
                local total = elapsed + tail * connectorCost
                if middle >= math.max(24, direct * .40) and ends <= middle * .55 and (not cost or total < cost) then
                    endNode, cost, connectors, observed = at, total, ends, middle
                end
            end
            for to, distance in pairs(graph.edges[at.key] or {}) do
                local node = graph.nodes[to]
                local step = elapsed + distance
                if node.generation ~= generation or step < node.best then
                    local score = step + Yards(node.point, b)
                    if score <= (cost or ceiling) then
                        node.generation, node.best, node.via, node.head = generation, step, at, at.head
                        -- A recorded walk often has just one outgoing edge.
                        -- Reuse the popped record for its first successor.
                        local entry = current or {}
                        current = nil
                        entry.node, entry.cost, entry.score = node, step, score
                        Push(heap, entry)
                    end
                end
            end
        end
    end
    if not endNode or (not crossing and cost > limit) then return end
    local path = {}
    while endNode do
        path[#path+1] = endNode.point
        endNode = endNode.via
    end
    for i = 1, math.floor(#path / 2) do
        local j = #path + 1 - i
        path[i], path[j] = path[j], path[i]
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
    if not Terrain.Enabled() or not MapPoint(a) or not MapPoint(b) then return end
    local city = a.mapID == b.mapID and addon.CityPaths and addon.CityPaths.maps[a.mapID]
    local world = WorldPoint(a) and WorldPoint(b) and a.continentID == b.continentID
    if not city and not world then return end
    local row = cache[a]
    if not requestMap and row and row[b] ~= nil then return row[b] or nil end
    local crossing = CrossesRiver(a, b)
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
    local preferRoads = routing.stickToRoads == true and not (a.floorNumber or b.floorNumber or a.indoors or b.indoors)
    local plan, status
    if city and city.mesh and addon.GroundPaths then
        plan, status = addon.GroundPaths.CityPlan(a, b, requestMap, preferRoads, world)
        if status == "pending" then return nil, status end
        if not plan and requestMap then plan = addon.CityPaths.LandmarkRoute(a, b, project) end
    end
    if world and not city and addon.CityPaths and addon.GroundPaths then
        local start, goal, exit, partial = addon.CityPaths.Connection(a, b)
        if start then
            plan, status = addon.GroundPaths.CityPlan(start, goal, requestMap, preferRoads, world)
            if status == "pending" and requestMap then return nil, status end
            if not plan and exit and not requestMap then
                -- Price the exit even before the first search. A flight can win
                -- immediately, in which case the full walk is never requested.
                local yards = Yards(a, exit) + Yards(exit, b)
                plan = {yards=yards, seconds=yards*1.25/7, source="City exit estimate"}
            elseif plan and partial then
                -- End the trail at the last mapped point. Never join it to
                -- an unverified outdoor segment across a wall or cliff.
                local path = plan.path
                if start.surface then
                    table.insert(path, 1, start)
                    path.breaks = {[1]=true}
                else
                    path[#path+1] = goal
                    path[#path+1] = b
                    path.breaks = {[#path]=true}
                end
                plan.yards = plan.yards + Yards(exit, start.surface and a or b)
                plan.seconds = plan.yards*1.25/7
                plan.source = "Mapped city passage · outdoor walk estimated"
            end
        end
    end
    if not plan and world and not crossing and addon.GroundPaths then
        plan = addon.GroundPaths.Plan(a, b, requestMap, preferRoads)
    end
    if world and a.mapID == b.mapID and (not plan or (preferRoads and not plan.city and not plan.usesRoad)) then
        plan = Learned(a, b, Yards(a, b), crossing, preferRoads) or plan
        local mapped = crossing and MappedBridge(a, b)
        if mapped and (not plan or mapped.seconds < plan.seconds) then plan = mapped end
    end
    if not row then row = {} cache[a] = row end
    row[b] = plan or false
    return plan
end
