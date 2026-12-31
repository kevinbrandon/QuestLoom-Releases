-- Search each city's connected walking surfaces in the same slices as
-- the outdoor grid. Map bounds are ForeverDB.umaa entries 46764 and 46768.
local _, addon = ...
local City = {}
addon.CityPaths = City
local maps = {
    [1454] = {name="Orgrimmar", mesh=addon.Orgrimmar, continent=1, baseX=1200, baseY=-5200,
        north=2273.877, west=-3680.601, height=935.417, width=1402.604},
    [1458] = {name="Undercity", mesh=addon.Undercity, continent=0, baseX=150, baseY=-180,
        -- Western sewer mouth. Use only for estimates or beyond the mapped roads.
        exit={worldX=1598, worldY=719}, outdoors={[1420]=true, [1421]=true},
        north=1877.95, west=873.19, height=640.11, width=959.37},
}
City.maps = maps

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local digit = {}
for i=1,64 do digit[alphabet:byte(i)] = i-1 end

local function Pair(s, i)
    return digit[s:byte(i)] + 64 * digit[s:byte(i+1)]
end

local function Index(s, i)
    return Pair(s,i) + 4096 * digit[s:byte(i+2)]
end

-- World coordinates in half yards relative to the southwest corner.
local function XY(city, s, i)
    return city.baseX + Pair(s,i)/2, city.baseY + Pair(s,i+2)/2
end

-- Minimum horizontal distance to a convex cell. A unit behind a counter
-- may be a few yards from the nearest surface a player can stand on.
local function DistanceSq(city, row, x, y)
    local last = 5 + 4 * digit[row:byte(8)]
    local ax, ay = XY(city,row, last)
    local positive, negative, best = false, false, math.huge
    for i=9,last,4 do
        local bx, by = XY(city,row,i)
        local dx, dy, u, v = bx-ax, by-ay, x-ax, y-ay
        local side = dx*v - dy*u
        if side > 0 then positive = true elseif side < 0 then negative = true end
        local length = dx*dx + dy*dy
        local t = length > 0 and math.max(0, math.min(1,(dx*u+dy*v)/length)) or 0
        u, v = u-t*dx, v-t*dy
        best = math.min(best, u*u+v*v)
        ax, ay = bx, by
    end
    return positive and negative and best or 0
end

-- Use city fractions even when the client cannot project this floor.
local function World(point)
    local city = maps[point.mapID]
    return city.north - point.y * city.height, city.west - point.x * city.width
end

local function MapPoint(city, mapID, x, y, project)
    local u, v = (city.west-y)/city.width, (city.north-x)/city.height
    return project and project(mapID,u,v) or {mapID=mapID,continentID=city.continent,worldX=x,worldY=y,x=u,y=v}
end

function City.Height(point)
    if issecretvalue and (issecretvalue(point.elevationMap) or issecretvalue(point.elevation)) then return end
    local city = maps[point.mapID]
    local z = city and point.elevationMap == city.continent and point.elevation or nil
    -- Forever can report zero even inside the elevated auction house.
    -- Use the city map alone for that value, including at the player's feet.
    if type(z) == "number" and z ~= 0 then return z end
end

local located = setmetatable({}, {__mode="k"})
function City.Locate(point, previous)
    local city = maps[point.mapID]
    if not city or not city.mesh then return nil, "city data missing" end
    local x, y = World(point)
    local z = City.Height(point)
    local old = located[point]
    if old and old.city == city and old.x == x and old.y == y and old.z == z and old.estimated == point.elevationEstimated then
        return old.id, old.reason
    end
    if previous and previous.city == city and previous.x == x and previous.y == y and previous.z == z then
        located[point] = previous
        return previous.id, previous.reason
    end
    local candidates = city.mesh.buckets[math.floor(x/32)*1024 + math.floor(y/32)]
    if not candidates then return nil, "outside grid" end
    -- Where two floors overlap, the polygon list has no meaningful order.
    -- A nearby player sample breaks ties only when altitude is unavailable.
    local priorHeight
    if not z and previous and previous.city == city and previous.id
        and (x-previous.x)^2 + (y-previous.y)^2 <= 24^2 then
        priorHeight = Pair(city.mesh.polygons[previous.id],5)/2 - 128
    end
    local best, score, nearest, flat
    for i=1,#candidates,3 do
        local id = Index(candidates,i)
        local row = city.mesh.polygons[id]
        local height = Pair(row,5)/2 - 128
        local dz = z and math.abs(z - height) or 0
        local d = DistanceSq(city,row,x,y)
        -- Surface roads can overlap the underground city in plan view.
        local exterior = city.mesh.interiorCount and id > city.mesh.interiorCount
        if d <= 144 and (not point.surface or exterior) then
            if not flat or d < flat then nearest, flat = id, d end
            local cost = d + .25*dz*dz
            -- Limit the preference to one yard of horizontal error. Stairs
            -- and unambiguous changes of level must remain traversable.
            if priorHeight then cost = cost + math.min(1, ((height-priorHeight)/12)^2) end
            if exterior and not point.surface and not z then cost = cost + 145 end
            if dz <= 12 and (not score or cost < score) then
                best, score = id, cost
                if score == 0 then break end
            end
        end
    end
    -- A height inferred while talking to an NPC may be on the other
    -- side of a ramp. Only measured altitude can rule out a nearby surface.
    if not best and point.elevationEstimated then best = nearest end
    local reason = not best and (nearest and "height mismatch" or "off walkway") or nil
    located[point] = {city=city, id=best, x=x, y=y, z=z, estimated=point.elevationEstimated, reason=reason}
    return best, reason
end

-- Only player samples update this history. Projections, NPCs and route
-- previews must never move the player or record inferred NPC elevations.
local lastPlayer
function City.TrackPlayer(point)
    if not point or (issecretvalue and (issecretvalue(point.mapID) or issecretvalue(point.x)
        or issecretvalue(point.y))) or not maps[point.mapID]
        or type(point.x) ~= "number" or type(point.y) ~= "number" then
        lastPlayer = nil
        return
    end
    City.Locate(point, lastPlayer)
    lastPlayer = located[point]
end

local function SurfacePoint(city, mapID, point)
    local proxy = MapPoint(city, mapID, point.worldX, point.worldY)
    proxy.surface = true
    proxy.elevation, proxy.elevationMap = point.elevation, point.elevationMap
    proxy.elevationEstimated = point.elevationEstimated
    return proxy
end

-- Use one continuous mesh across the map boundary. A projected surface
-- position must never snap to a walkway in the city directly beneath it.
function City.Connection(a, b)
    if a.mapID == b.mapID then return end
    -- Keep the same roads after crossing the city boundary on foot.
    if not maps[a.mapID] and not maps[b.mapID] then
        for id, city in pairs(maps) do
            if city.outdoors and city.outdoors[a.mapID] and city.outdoors[b.mapID]
                and city.continent == a.continentID and city.mesh then
                local start, goal = SurfacePoint(city, id, a), SurfacePoint(city, id, b)
                if City.Locate(start) and City.Locate(goal) then return start, goal end
            end
        end
        return
    end
    local inside, outside = a, b
    if not maps[a.mapID] then inside, outside = b, a end
    local city = maps[inside.mapID]
    if not city or not city.exit or not city.mesh or city.continent ~= inside.continentID
        or not city.outdoors[outside.mapID] then return end
    local x, y = World(inside)
    if math.abs(x-inside.worldX) > 3 or math.abs(y-inside.worldY) > 3 or not City.Locate(inside) then return end
    local target = SurfacePoint(city, inside.mapID, outside)
    local partial = not City.Locate(target)
    if partial then target = SurfacePoint(city, inside.mapID, city.exit) end
    if a == inside then return inside, target, city.exit, partial end
    return target, inside, city.exit, partial
end

-- Each edge stores its neighbour, travel cost and the endpoints of the
-- shared opening. Retain only the winning corridor, keyed by polygon so
-- that the player can advance along it without repeating the search.
local function Corridor(job)
    local polygons = job.city.mesh.polygons
    local path, id = {goal=job.goal}, job.goal
    while id ~= job.start do
        local from = job.via[id]
        path[from] = job.edge[id]
        if digit[polygons[from]:byte(7)] == 3 then path.usesRoad = true end
        id = from
    end
    return path
end

function City.Advance(job, push, pop)
    local city = job.city
    local polygons = city.mesh.polygons
    local heap, costs = job.heap, job.cost
    for _=1,64 do
        if #heap == 0 then return false end
        local entry = pop(heap)
        local id, cost = entry.key, entry.cost
        if id == job.goal then return Corridor(job) end
        if cost == costs[id] then
            local row = polygons[id]
            for i=9+4*digit[row:byte(8)],#row,13 do
                local other = Index(row,i)
                local candidate = polygons[other]
                local area = digit[candidate:byte(7)]
                local factor = area == 2 and 4 or job.roads and area ~= 3 and 1.6 or 1
                local nextCost = cost + Pair(row,i+3)*.25*factor
                if not costs[other] or nextCost < costs[other] then
                    costs[other], job.via[other], job.edge[other] = nextCost, id, i
                    local x, y = XY(city,candidate,1)
                    local dx, dy = x-job.tx, y-job.ty
                    local item = entry or {}
                    entry = nil
                    item.key, item.cost = other, nextCost
                    item.score = nextCost + math.sqrt(dx*dx+dy*dy)
                    push(heap,item)
                end
            end
        end
    end
end

function City.Search(mapID, start, goal, roads)
    local city = maps[mapID]
    local tx, ty = XY(city,city.mesh.polygons[goal],1)
    return {city=city, start=start, goal=goal, roads=roads, tx=tx, ty=ty,
        heap={{key=start,cost=0,score=0}}, cost={[start]=0}, via={}, edge={}}
end

local function Cross(ax,ay,bx,by,cx,cy)
    return (bx-ax)*(cy-ay) - (by-ay)*(cx-ax)
end

-- Sample the connected floor ahead, including straight staircases that
-- the string-pulled trail crosses without producing a horizontal bend.
local function Rise(polygons, chain, start)
    local id, yards = start, 0
    while id ~= chain.goal and yards < 16 do
        local row, edge = polygons[id], chain[id]
        yards = yards + Pair(row,edge+3)*.25
        id = Index(row,edge)
    end
    return (Pair(polygons[id],5) - Pair(polygons[start],5))*.5
end

-- String-pull through successive openings. A bend is necessary when
-- tightening one side of the funnel would cross the other side.
function City.Route(chain, start, a, b, project, world)
    local city = maps[a.mapID]
    local polygons = city.mesh.polygons
    local path, yards, id = {rise=Rise(polygons,chain,start)}, 0, start
    local ax, ay = World(a)
    local bx, by = World(b)
    local reproject = project and (not world or a.continentID ~= city.continent
        or math.abs(ax-a.worldX) > 1 or math.abs(ay-a.worldY) > 1)
    local lx, ly, rx, ry = ax, ay, ax, ay
    local left, right = start, start
    local function Bend(x,y,resume)
        if x ~= ax or y ~= ay then
            path[#path+1] = MapPoint(city, a.mapID, x, y, reproject and project)
            yards = yards + math.sqrt((x-ax)^2+(y-ay)^2)
        end
        ax, ay, lx, ly, rx, ry = x,y,x,y,x,y
        id, left, right = resume,resume,resume
    end
    while id do
        local x1,y1,x2,y2,nextID
        if id == chain.goal then
            x1,y1,x2,y2 = bx,by,bx,by
        else
            local row, edge = polygons[id], chain[id]
            nextID = Index(row,edge)
            x1,y1 = XY(city,row,edge+5)
            x2,y2 = XY(city,row,edge+9)
        end
        id = nextID
        local reset = false
        if Cross(ax,ay,rx,ry,x2,y2) >= 0 then
            if rx == ax and ry == ay or Cross(ax,ay,lx,ly,x2,y2) <= 0 then
                rx,ry,right = x2,y2,nextID
            else
                Bend(lx,ly,left)
                reset = true
            end
        end
        if not reset and Cross(ax,ay,lx,ly,x1,y1) <= 0 then
            if lx == ax and ly == ay or Cross(ax,ay,rx,ry,x1,y1) >= 0 then
                lx,ly,left = x1,y1,nextID
            else
                Bend(rx,ry,right)
            end
        end
    end
    yards = yards + math.sqrt((bx-ax)^2+(by-ay)^2)
    return {path=path, yards=yards, seconds=yards*1.25/7, source=city.name .. " walking path",
        usesRoad=chain.usesRoad, city=true}
end

-- Lookup independent of the polygon index. Only attach near the destination
-- and a known trail. Follow either direction and discard already walked bends.
local function Anchor(mesh, point, x, y)
    local best, distance, z = nil, 14^2, City.Height(point)
    for i, p in ipairs(mesh.anchors) do
        local d = (x-p[1])^2 + (y-p[2])^2
        if d <= distance and (not p[3] or not z or point.elevationEstimated or math.abs(z - p[3]) <= 12) then
            best, distance = i, d
        end
    end
    return best
end

local function Trail(mesh, from, to)
    if from < to then return mesh.trails[from*100+to], 2 end
    return mesh.trails[to*100+from], -2
end

local function Rejoin(mesh, x, y, goal)
    local best, first, step, score
    for i=1,#mesh.anchors do
        if i ~= goal then
            local line, inc = Trail(mesh, i, goal)
            local remaining = 0
            local last = inc == 2 and #line-1 or 1
            for k = last, inc == 2 and 3 or #line-3, -inc do
                local j = k-inc
                local dx, dy = line[j]-line[k], line[j+1]-line[k+1]
                local u, v = x-line[k], y-line[k+1]
                local len = dx*dx + dy*dy
                if len > 0 then
                    local t = math.max(0, math.min(1, (u*dx+v*dy)/len))
                    local d = (u-t*dx)^2 + (v-t*dy)^2
                    local cost = remaining + t*math.sqrt(len) + 2*math.sqrt(d)
                    if d <= 6^2 and (not score or cost < score) then
                        best, first, step, score = line, k, inc, cost
                    end
                    remaining = remaining + math.sqrt(len)
                end
            end
        end
    end
    return best, first, step
end

function City.LandmarkRoute(a, b, project)
    local city = maps[a.mapID]
    local mesh = city and city.mesh
    if not mesh or not mesh.trails or a.mapID ~= b.mapID then return end
    local x, y = World(a)
    local bx, by = World(b)
    local goal = Anchor(mesh, b, bx, by)
    if not goal then return end
    local start = Anchor(mesh, a, x, y)
    if start == goal then return end
    local line, first, inc
    if start then
        line, inc = Trail(mesh, start, goal)
        first = inc == 2 and 3 or #line-3
    else
        local _, reason = City.Locate(a)
        if reason == "height mismatch" then return end
        line, first, inc = Rejoin(mesh, x, y, goal)
    end
    if not line then return end
    local path, yards = {}, 0
    for i=first,inc == 2 and #line-3 or 3,inc do
        local px, py = line[i], line[i+1]
        path[#path+1] = MapPoint(city, a.mapID, px, py, project)
        yards = yards + math.sqrt((px-x)^2+(py-y)^2)
        x,y = px,py
    end
    yards = yards + math.sqrt((bx-x)^2+(by-y)^2)
    return {city=true, source=city.name .. " landmark trail", path=path, yards=yards, seconds=yards*1.25/7}
end
