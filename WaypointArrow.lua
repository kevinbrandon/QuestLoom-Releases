-- A floating, player-relative guide to the first walkable part of the route.
local _, addon = ...
local Arrow = {}
addon.WaypointArrow = Arrow

local frame, grip
local function Number(v)
    return (not issecretvalue or not issecretvalue(v)) and type(v) == "number" and math.abs(v) < math.huge
end

local function Offset(player, point)
    if Number(point.continentID) and point.continentID == player.continentID
        and Number(point.worldX) and Number(point.worldY) then
        local east, north = player.worldY-point.worldY, point.worldX-player.worldX
        return east, north, math.sqrt(east*east+north*north)
    end
end

-- WoW facing is counterclockwise from north. Right, forward and pitch
-- describe the model orientation independently of camera and minimap rotation.
function Arrow.Direction(east, north, facing)
    local length = math.sqrt(east*east+north*north)
    local c, s = math.cos(facing), math.sin(facing)
    local right, forward = (east*c+north*s)/length, (north*c-east*s)/length
    local errorAngle = math.acos(math.max(-1, math.min(1, forward))) / (math.pi/2)
    return right, forward, math.min(1, errorAngle), math.min(1, 2-errorAngle)
end

-- Use the same three-yard tolerance along the outgoing segment as at
-- the bend. A missed sample or a rebuilt trail can put the bend behind us.
local function OnDeparture(player, east, north, nextPoint)
    local x, y = Offset(player, nextPoint)
    if not x then return false end
    local dx, dy = x-east, y-north
    local along = -(east*dx + north*dy)
    local lengthSq = dx*dx + dy*dy
    if along <= 0 or along > lengthSq then return false end
    local cross = east*dy - north*dx
    return cross*cross <= 9*lengthSq
end

-- The path is rebuilt less often than the player is sampled. Advance past
-- reached corners, but never look beyond boarding or teleporting.
local function NextCorner(player, target, path)
    if not path then return target end
    if frame.routePath ~= path then frame.routePath, frame.corner = path, 1 end
    for i=frame.corner,#path do
        if path.breaks and path.breaks[i] then break end
        local point = path[i]
        if point == target then break end
        local east, north, yards = Offset(player, point)
        if not yards then return end
        if yards > 3 and (path.breaks and path.breaks[i+1]
            or not OnDeparture(player, east, north, path[i+1] or target)) then
            if point.onRoad ~= nil then
                local aim, index = addon.GroundPaths.RoadAim(player, path, i, yards)
                if aim then
                    frame.corner = index
                    return aim
                end
            end
            return point
        end
        frame.corner = i+1
    end
    return target
end

local function Slope(player, target, path, distance)
    if path and path.rise and math.abs(path.rise) >= 3 then
        return math.max(-.56, math.min(.56, path.rise/10))
    end
    if distance > 35 then return 0 end
    local symbol = addon.MinimapOverlay.ElevationHint(target, player)
    -- At a known change of floor the NPC's horizontal bearing can
    -- point away from the stairs. Show a vertical cue until arrival.
    if distance <= 24 and target.floorNumber then
        if symbol == "↓" or symbol == "B" then return -.5, true end
        if symbol == "↑" or (symbol and type(target.floorNumber) == "number" and target.floorNumber > 1) then
            return .5, true
        end
    end
    if symbol == "↑" then return .5 end
    if symbol == "↓" then return -.5 end
    return 0
end

-- A ridged arrowhead and shaft over a flat base. Project the actual faces
-- so a climb reveals the underside and a turn shows the side walls.
local points = {
    {0,37,3}, {-27,-5,2}, {-10,0,2}, {-10,-29,2},
    {0,-25,7}, {10,-29,2}, {10,0,2}, {27,-5,2}, {0,6,10},
}
local faces = {
    {1,2,3,9,1}, {9,3,4,5,.88}, {9,5,6,7,.68}, {1,9,7,8,.78},
}
for i=1,9 do
    points[i+9] = {points[i][1],points[i][2],-6}
end
for i=1,4 do
    local face = faces[i]
    faces[#faces+1] = {face[4]+9,face[3]+9,face[2]+9,face[1]+9,.6}
end
for i=1,8 do
    local j = i%8+1
    faces[#faces+1] = {i,i+9,j+9,j,i%2==1 and .43 or .32}
end

local function Project(right, forward, pitch)
    local c, s = math.cos(pitch), math.sin(pitch)
    for _, p in ipairs(points) do
        local along, up = p[2]*c-p[3]*s, p[2]*s+p[3]*c
        local away = along*forward-p[1]*right
        p.x, p.y = along*right+p[1]*forward, away*.77+up*.638
        p.depth = up*.77-away*.638
    end
end

local ul, ll = _G.UPPER_LEFT_VERTEX or 1, _G.LOWER_LEFT_VERTEX or 2
local ur, lr = _G.UPPER_RIGHT_VERTEX or 3, _G.LOWER_RIGHT_VERTEX or 4
local function Farther(a, b) return a.depth < b.depth end
local visible = {}
local function DrawFaces(model, red, green)
    local count = 0
    for _, face in ipairs(faces) do
        local a,b,c,d = points[face[1]],points[face[2]],points[face[3]],points[face[4]]
        if (c.x-a.x)*(d.y-b.y) > (c.y-a.y)*(d.x-b.x) then
            count = count+1
            visible[count] = face
            face.depth = a.depth+b.depth+c.depth+d.depth
        end
    end
    for i=#visible,count+1,-1 do visible[i] = nil end
    table.sort(visible, Farther)
    for i, texture in ipairs(model.faces) do
        local face = visible[i]
        if face then
            local a,b,c,d = points[face[1]],points[face[2]],points[face[3]],points[face[4]]
            texture:SetVertexOffset(ul, a.x+32, a.y-32)
            texture:SetVertexOffset(ll, b.x+32, b.y+32)
            texture:SetVertexOffset(lr, c.x-32, c.y+32)
            texture:SetVertexOffset(ur, d.x-32, d.y-32)
            local light = face[5]
            texture:SetColorTexture(red*light,green*light,.14*light,1)
            texture:Show()
        else texture:Hide() end
    end
end

local function Draw(model, facing)
    if model.stairs then facing = 0 end
    if model.facing == facing and model.lastPitch == model.pitch and model.lastBearing == model.bearing
        and model.lastStairs == model.stairs then return end
    model.lastStairs = model.stairs
    model.facing, model.lastPitch, model.lastBearing = facing, model.pitch, model.bearing
    local x,y,r,g = Arrow.Direction(model.east, model.north, facing)
    if model.stairs then x, y, r, g = 0, model.pitch > 0 and 1 or -1, 1, .8 end
    Project(x, y, model.pitch)
    if model.faces then DrawFaces(model, r, g) end
    for i, line in ipairs(model.edges) do
        local a, b = points[i], points[i%8+1]
        line:SetStartPoint("CENTER", model, a.x, a.y)
        line:SetEndPoint("CENTER", model, b.x, b.y)
        if not model.faces then line:SetColorTexture(r,g,.14,1) end
    end
end

local function Center(widget)
    widget:SetPoint("CENTER", UIParent, "CENTER", 0, 170)
end

local function CanProject(fill)
    if not fill.SetVertexOffset then return false end
    fill:SetVertexOffset(ul, 1, 1)
    if not fill.GetVertexOffset then return true end
    local x,y = fill:GetVertexOffset(ul)
    return x == 1 and y == 1
end

local function Create()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(92,96)
    Center(frame)
    grip = addon.DragWindow(frame, "WaypointArrow", 96, 0, Center)
    local model = CreateFrame("Frame", nil, frame)
    model:SetSize(80,80)
    model:SetPoint("TOP")
    frame.model = model
    model.edges = {}
    for i=1,8 do
        local line = model:CreateLine(nil,"BACKGROUND")
        line:SetThickness(4)
        line:SetColorTexture(.04,.028,.015,1)
        model.edges[i] = line
    end
    -- Older clients can still draw the projected silhouette with lines.
    for i=1,#faces do
        local fill = model:CreateTexture(nil,"ARTWORK",nil,i-9)
        fill:SetSize(64,64)
        fill:SetPoint("CENTER")
        if i == 1 then
            local ok, supported = pcall(CanProject, fill)
            if not ok or not supported then fill:Hide() break end
            model.faces = {}
        end
        model.faces[i] = fill
    end
    model.heightLabel = model:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    model.heightLabel:SetPoint("LEFT", model, "RIGHT", 3, 0)
    model.heightLabel:SetShadowOffset(1,-1)
    frame.stone = frame:CreateTexture(nil,"ARTWORK")
    frame.stone:SetSize(40,40)
    frame.stone:SetTexture("Interface\\Icons\\INV_Misc_Rune_01")
    frame.stone:SetPoint("CENTER", model)
    frame.label = frame:CreateFontString(nil,"OVERLAY","GameFontNormal")
    frame.label:SetPoint("BOTTOM")
    frame.label:SetShadowOffset(1,-1)
    local elapsed = 0
    model:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed+dt
        if elapsed < 1/30 then return end
        elapsed = 0
        local facing = GetPlayerFacing()
        if Number(facing) then Draw(self, facing) end
    end)
end

function Arrow.Reset(options)
    if grip then grip.reset() end
    if options.windowPositions then options.windowPositions["QuestLoom:WaypointArrow"] = nil end
end

function Arrow.Hide()
    if frame and frame:IsShown() then
        frame.routePath = nil
        frame:Hide()
    end
end

function Arrow.Update(player, stop, path, advice)
    if not player or not stop or stop.inSearchArea or stop.cityPath == "pending"
        or not Number(player.continentID) or not Number(player.worldX) or not Number(player.worldY) then
        return Arrow.Hide()
    end
    if not frame then Create() end
    local model = frame.model
    if advice and advice.kind == "hearth" then
        model:Hide()
        frame.stone:Show()
        frame.label:SetText("Hearthstone")
        frame:Show()
        return
    end
    local target = advice and advice.from or stop
    local _, _, distance = Offset(player, target)
    local facing = GetPlayerFacing and GetPlayerFacing()
    if not distance or not Number(facing) or path and path.breaks and path.breaks[1] then
        return Arrow.Hide()
    end
    local point = NextCorner(player, target, path)
    if not point then return Arrow.Hide() end
    local east, north, length = Offset(player, point)
    if not length then return Arrow.Hide() end
    local pitch, stairs = Slope(player, target, path, distance)
    model.stairs = stairs
    if length < 2 and pitch == 0 then return Arrow.Hide() end
    if length < .1 then east, north = -math.sin(facing), math.cos(facing) end
    model.east, model.north, model.pitch = east, north, pitch
    model.bearing = math.atan2(east,north)
    Draw(model, facing)
    frame.stone:Hide()
    model:Show()
    model.heightLabel:SetText(pitch > 0 and "Up" or pitch < 0 and "Down" or "")
    local label = stop.kind == "join" and "Join party · " or advice and "Flight · " or ""
    frame.label:SetText(label .. math.floor(distance+.5) .. " yd")
    frame:Show()
end
