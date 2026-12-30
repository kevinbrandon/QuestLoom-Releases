-- Orgrimmar's connected walk surfaces, compiled by scripts/build_orgrimmar.py.
-- Search only requested legs, in the same time slices as the outdoor grid.
local _, addon = ...
local mesh = addon.Orgrimmar
if not mesh then return end
local City, polygons = {}, mesh.polygons
addon.CityPaths = City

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
local function XY(s, i)
    return 1200 + Pair(s,i)/2, -5200 + Pair(s,i+2)/2
end

-- Minimum horizontal distance to a convex cell. A unit behind a counter
-- may be a few yards from the nearest surface a player can stand on.
local function DistanceSq(row, x, y)
    local last = 5 + 4 * digit[row:byte(8)]
    local ax, ay = XY(row, last)
    local positive, negative, best = false, false, math.huge
    for i=9,last,4 do
        local bx, by = XY(row,i)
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

-- ForeverDB.umaa[46764] gives the bounds of map 1454 on Kalimdor.
-- The tracker already has city fractions even when WoW cannot project the
-- map or returns a different coordinate space for the current floor.
local north, west, height, width = 2273.877, -3680.601, 935.417, 1402.604
local function World(point)
    return north - point.y * height, west - point.x * width
end

function City.Height(point)
    if issecretvalue and (issecretvalue(point.elevationMap) or issecretvalue(point.elevation)) then return end
    local z = point.elevationMap == 1 and point.elevation or nil
    -- Forever can report zero even inside the elevated auction house.
    -- Use the city map alone for that value, including at the player's feet.
    if type(z) == "number" and z ~= 0 then return z end
end

local located = setmetatable({}, {__mode="k"})
function City.Locate(point)
    local x, y = World(point)
    local z = City.Height(point)
    local old = located[point]
    if old and old.x == x and old.y == y and old.z == z and old.estimated == point.elevationEstimated then
        return old.id, old.reason
    end
    local candidates = mesh.buckets[math.floor(x/32)*1024 + math.floor(y/32)]
    if not candidates then return nil, "outside grid" end
    local best, score, nearest, flat
    for i=1,#candidates,3 do
        local id = Index(candidates,i)
        local row = polygons[id]
        local dz = z and math.abs(z - (Pair(row,5)/2 - 128)) or 0
        local d = DistanceSq(row,x,y)
        if d <= 144 then
            if not flat or d < flat then nearest, flat = id, d end
            local cost = d + .25*dz*dz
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
    located[point] = {id=best, x=x, y=y, z=z, estimated=point.elevationEstimated, reason=reason}
    return best, reason
end

-- Each edge stores its neighbour, travel cost and the endpoints of the
-- shared opening. Retain only the winning corridor, keyed by polygon so
-- that the player can advance along it without repeating the search.
local function Corridor(job)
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
                    local x, y = XY(candidate,1)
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

function City.Search(start, goal, roads)
    local tx, ty = XY(polygons[goal],1)
    return {city=true, start=start, goal=goal, roads=roads, tx=tx, ty=ty,
        heap={{key=start,cost=0,score=0}}, cost={[start]=0}, via={}, edge={}}
end

local function Cross(ax,ay,bx,by,cx,cy)
    return (bx-ax)*(cy-ay) - (by-ay)*(cx-ax)
end

-- String-pull through successive openings. A bend is necessary when
-- tightening one side of the funnel would cross the other side.
function City.Route(chain, start, a, b, project, world)
    local path, yards, id = {}, 0, start
    local ax, ay = World(a)
    local bx, by = World(b)
    local reproject = project and (not world or a.continentID ~= 1
        or math.abs(ax-a.worldX) > 1 or math.abs(ay-a.worldY) > 1)
    local lx, ly, rx, ry = ax, ay, ax, ay
    local left, right = start, start
    local function Bend(x,y,resume)
        if x ~= ax or y ~= ay then
            local u, v = (west-y)/width, (north-x)/height
            local point = reproject and project(1454, u, v)
            path[#path+1] = point or {mapID=1454,continentID=1,worldX=x,worldY=y,x=u,y=v}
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
            x1,y1 = XY(row,edge+5)
            x2,y2 = XY(row,edge+9)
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
    return {path=path, yards=yards, seconds=yards*1.25/7, source="Orgrimmar walking path",
        usesRoad=chain.usesRoad, city=true}
end

-- Lookup independent of the polygon index. Only attach near the destination
-- and a known trail. Follow either direction and discard already walked bends.
local function Anchor(point, x, y)
    local best, distance, z = nil, 14^2, City.Height(point)
    for i, p in ipairs(mesh.anchors) do
        local d = (x-p[1])^2 + (y-p[2])^2
        if d <= distance and (not p[3] or not z or point.elevationEstimated or math.abs(z - p[3]) <= 12) then
            best, distance = i, d
        end
    end
    return best
end

local function Trail(from, to)
    if from < to then return mesh.trails[from*100+to], 2 end
    return mesh.trails[to*100+from], -2
end

local function Rejoin(x, y, goal)
    local best, first, step, score
    for i=1,#mesh.anchors do
        if i ~= goal then
            local line, inc = Trail(i, goal)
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
    if not mesh.trails or a.mapID ~= 1454 or b.mapID ~= 1454 then return end
    local x, y = World(a)
    local bx, by = World(b)
    local goal = Anchor(b, bx, by)
    if not goal then return end
    local start = Anchor(a, x, y)
    if start == goal then return end
    local line, first, inc
    if start then
        line, inc = Trail(start, goal)
        first = inc == 2 and 3 or #line-3
    else
        local _, reason = City.Locate(a)
        if reason == "height mismatch" then return end
        line, first, inc = Rejoin(x, y, goal)
    end
    if not line then return end
    local path, yards = {}, 0
    for i=first,inc == 2 and #line-3 or 3,inc do
        local px, py = line[i], line[i+1]
        local u,v = (west-py)/width, (north-px)/height
        path[#path+1] = project and project(1454,u,v) or {mapID=1454,continentID=1,worldX=px,worldY=py,x=u,y=v}
        yards = yards + math.sqrt((px-x)^2+(py-y)^2)
        x,y = px,py
    end
    yards = yards + math.sqrt((bx-x)^2+(by-y)^2)
    return {city=true, source="Orgrimmar landmark trail", path=path, yards=yards, seconds=yards*1.25/7}
end
