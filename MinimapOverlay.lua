local _, addon = ...
local Overlay = {}
addon.MinimapOverlay = Overlay

local pins, areas, questPins = {}, {}, {}
local visible, locations, EMPTY = {}, {}, {} -- Sort projected positions separately from their pool.
local MAX_QUEST_INTERESTS, MAX_AREAS = 6, 6
local styles = {
    turnIn = { 0.47, 1, 0.59, "?", 1 },
    pickup = { 1, 0.83, 0.39, "+", 2 },
    possiblePickup = { 0.85, 0.72, 1, "+", 3 },
}

local LEVEL_GAP = 4

local function Number(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
        and value > -math.huge and value < math.huge
end

function Overlay.UnitElevation(unit)
    if not UnitPosition then return end
    local ok, x, y, z, mapID = pcall(UnitPosition, unit)
    if ok and Number(x) and Number(y) and Number(z) and Number(mapID) and (x ~= 0 or y ~= 0 or z ~= 0) then
        return z, mapID
    end
end

function Overlay.RememberGiver(samples, key, point, npcHeight, npcMap)
    if not key or not Number(point.worldX) or not Number(point.worldY)
        or not Number(point.elevationMap) then return end
    local measured = npcMap == point.elevationMap and Number(npcHeight)
    local height = measured and npcHeight or point.elevation
    if not Number(height) then return end
    local prior = samples[key]
    if not measured and prior and prior.measured and prior.mapID == point.mapID
        and prior.space == point.elevationMap
        and (point.worldX - prior.x) ^ 2 + (point.worldY - prior.y) ^ 2 <= 24 ^ 2 then return end
    if not samples[key] then
        local count, oldest, oldestKey = 0
        for id, entry in pairs(samples) do
            count = count + 1
            if not oldest or entry.at < oldest then oldest, oldestKey = entry.at, id end
        end
        if count >= 512 then samples[oldestKey] = nil end
    end
    samples[key] = { mapID = point.mapID, x = point.worldX, y = point.worldY, height = height,
        space = point.elevationMap, measured = measured,
        at = GetServerTime and GetServerTime() or time and time() or GetTime() }
end

function Overlay.ApplyGiverElevation(point, samples, key)
    local sample = key and samples[key]
    if not sample or sample.mapID ~= point.mapID or not Number(point.worldX) or not Number(point.worldY)
        or not Number(sample.x) or not Number(sample.y) or not Number(sample.height) or not Number(sample.space) then
        return
    end
    if (point.worldX - sample.x) ^ 2 + (point.worldY - sample.y) ^ 2 <= 24 ^ 2 then
        point.elevation, point.elevationMap = sample.height, sample.space
        point.elevationEstimated = not sample.measured
    end
end

function Overlay.DifferentFloors(a, b)
    return a.mapID == b.mapID and (
        (Number(a.elevation) and Number(b.elevation) and Number(a.elevationMap) and a.elevationMap == b.elevationMap
            and math.abs(a.elevation - b.elevation) >= LEVEL_GAP)
        or (a.floorSite and a.floorSite == b.floorSite and a.floorNumber and b.floorNumber
            and a.floorNumber ~= b.floorNumber))
end

-- A matching height on the other side of the zone is not an arrival.
local function NearGiver(point, player, yards)
    return point.mapID == player.mapID and Number(point.worldX) and Number(point.worldY)
        and Number(player.worldX) and Number(player.worldY)
        and (point.worldX-player.worldX)^2 + (point.worldY-player.worldY)^2 <= yards^2
end

-- An indoor minimap can be active even when the client doesn't report IsIndoors.
local indoorRadii = { [0]=150, 120, 90, 60, 40, 25 }
function Overlay.IndoorMap(player)
    if player.knownIndoors then return true end
    if not (Minimap and Minimap.GetZoom and C_Minimap and C_Minimap.GetViewRadius) then return false end
    local zoom = Minimap:GetZoom()
    local radius = Number(zoom) and indoorRadii[zoom]
    if not radius then return false end
    local ok, actual = pcall(C_Minimap.GetViewRadius)
    return ok and Number(actual) and math.abs(actual - radius) < 1
end

function Overlay.ElevationHint(point, player)
    -- In Hadrec's room, a mismatched height must not send the player
    -- downstairs again. Keep the cue outside and at other multi-floor sites.
    if point.floorSite == "sepulcher" and point.floorNumber == "lower"
        -- The stair landing can already count as indoors well outside the room.
        and NearGiver(point, player, 12) and Overlay.IndoorMap(player) then
        return nil, nil, true
    end
    -- An interaction position records the player's height, not necessarily
    -- the NPC's. Don't let that approximation hide a known floor badge.
    if not (point.floorNumber and point.elevationEstimated)
        and point.mapID == player.mapID and Number(point.elevation) and Number(player.elevation)
        and Number(point.elevationMap) and point.elevationMap == player.elevationMap then
        local delta = point.elevation - player.elevation
        if math.abs(delta) >= LEVEL_GAP then
            return delta > 0 and "↑" or "↓",
                string.format("About %.0f yd %s you", math.abs(delta), delta > 0 and "above" or "below")
        end
        return nil, nil, NearGiver(point, player, 24)
    end
    if point.floorHeight and NearGiver(point, player, 24) and player.elevationMap == 0
        and Number(player.elevation) and math.abs(point.floorHeight - player.elevation) < LEVEL_GAP then
        return nil, nil, true
    end
    if point.floorNumber == "upper" then return "↑", point.floorHint end
    if point.floorNumber == "lower" then return "↓", point.floorHint end
    if point.floorNumber then return point.floorNumber == 0 and "B" or point.floorNumber .. "F", point.floorHint end
end

local function CreateElevationBadge(pin)
    local badge = CreateFrame("Frame", nil, pin)
    if pin:GetParent() == Minimap then badge:SetFrameStrata("HIGH") end
    badge:SetFrameLevel((pin:GetFrameLevel() or 0) + 5)
    badge.border = badge:CreateTexture(nil, "BACKGROUND", nil, 0)
    badge.border:SetAllPoints(badge)
    local background = badge:CreateTexture(nil, "BACKGROUND", nil, 1)
    background:SetPoint("TOPLEFT", badge, "TOPLEFT", 1, -1)
    background:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", -1, 1)
    background:SetColorTexture(0.025, 0.035, 0.05, 0.97)
    badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    local font = badge.text:GetFont()
    if font then badge.text:SetFont(font, 15, "OUTLINE") end
    badge.text:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge.arrow = {}
    return badge
end

-- Some client fonts draw a missing-glyph box for Unicode arrows.
local function DrawDirection(badge, symbol)
    local up = symbol == "↑"
    if not up and symbol ~= "↓" then
        for _, line in ipairs(badge.arrow) do line:Hide() end
        badge.text:SetText(symbol)
        return
    end
    badge.text:SetText("")
    if #badge.arrow == 0 then
        for i = 1, 3 do
            local line = badge:CreateLine(nil, "OVERLAY")
            line:SetThickness(3)
            badge.arrow[i] = line
        end
    end
    local tip = up and 5 or -5
    for i, line in ipairs(badge.arrow) do
        line:SetStartPoint("CENTER", badge, (i - 2) * 5, i == 2 and -tip or 0)
        line:SetEndPoint("CENTER", badge, 0, tip)
        if up then line:SetColorTexture(.73, 1, .94, 1)
        else line:SetColorTexture(1, .84, .59, 1) end
        line:Show()
    end
end

function Overlay.PaintElevation(pin, point, player, x, y, hw, hh, occupied)
    local symbol, hint, arrived = Overlay.ElevationHint(point, player)
    pin.onFloor = arrived or false
    pin.elevationHint = hint or false
    if not symbol then
        if pin.elevationLabel then pin.elevationLabel:Hide() end
        return
    end
    if not pin.elevationLabel then pin.elevationLabel = CreateElevationBadge(pin) end
    local badge = pin.elevationLabel
    local arrow = symbol == "↑" or symbol == "↓"
    local width, height = (arrow or symbol == "B") and 18 or 24, 18
    -- Prefer the side away from the player arrow, unless the rim is in the way.
    local left = x < 0
    if not hw then
        left = x > .5
    elseif ((math.abs(x) + 11 + width) / hw) ^ 2
        + ((math.abs(y) + height / 2) / hh) ^ 2 > 0.95 ^ 2 then left = not left end
    if pin.elevationSymbol ~= symbol or pin.elevationLeft ~= left then
        badge:ClearAllPoints()
        if left then badge:SetPoint("RIGHT", pin, "LEFT", -2, 0)
        else badge:SetPoint("LEFT", pin, "RIGHT", 2, 0) end
        badge:SetSize(width, height)
        DrawDirection(badge, symbol)
        if symbol == "↑" then
            badge.border:SetColorTexture(0.43, 0.76, 0.67, 1)
        elseif symbol == "↓" or symbol == "B" then
            badge.text:SetTextColor(1, 0.84, 0.59)
            badge.border:SetColorTexture(0.76, 0.55, 0.31, 1)
        else
            badge.text:SetTextColor(0.97, 0.92, 1)
            badge.border:SetColorTexture(0.61, 0.52, 0.74, 1)
        end
        pin.elevationSymbol, pin.elevationLeft = symbol, left
    end
    badge:Show()
    if occupied then
        local offset = (point.questIDs and 11 or 8) + width / 2
        Overlay.Occupy(occupied, x + (left and -offset or offset), y, width / 2 + 5)
    end
end

local function ProjectOffset(x, y, radius, cosine, sine)
    return (x * cosine - y * sine) / radius, -(x * sine + y * cosine) / radius
end

function Overlay.Project(stop, player, radius, cosine, sine)
    if not stop.continentID or stop.continentID ~= player.continentID or not stop.worldX or not stop.worldY then
        return
    end
    -- World X runs north/south, world Y runs east/west. Minimap offsets use screen axes.
    return ProjectOffset(player.worldY - stop.worldY, player.worldX - stop.worldX, radius, cosine, sine)
end

-- The client may only publish coordinates under the group unit token.
local function TargetUnit()
    local exists = UnitExists and UnitExists("target")
    if (issecretvalue and issecretvalue(exists)) or not exists then return end
    local self = _G.UnitIsUnit and _G.UnitIsUnit("target", "player")
    if (issecretvalue and issecretvalue(self)) or self then return end
    local raid = _G.UnitInRaid and _G.UnitInRaid("target")
    if Number(raid) and raid >= 1 and raid <= 40 then return "raid" .. raid end
    if _G.UnitIsUnit and IsInGroup and IsInGroup() then
        for i = 1, 4 do
            local unit = "party" .. i
            local same = _G.UnitIsUnit("target", unit)
            if not (issecretvalue and issecretvalue(same)) and same then return unit end
        end
    end
    return "target"
end

local function TargetOffset(unit, player, project)
    if UnitPosition then
        local ok, tx, ty, _, space = pcall(UnitPosition, unit)
        if issecretvalue and (issecretvalue(tx) or issecretvalue(ty) or issecretvalue(space)) then return end
        if ok and Number(tx) and Number(ty) and Number(space) and (tx ~= 0 or ty ~= 0) then
            local px, py, _, playerSpace = UnitPosition("player")
            if Number(playerSpace) and space == playerSpace and Number(px) and Number(py) and (px ~= 0 or py ~= 0) then
                return py - ty, px - tx
            end
            return
        end
    end
    if not player then return end
    local pos = C_Map.GetPlayerMapPosition(player.mapID, unit)
    if (issecretvalue and issecretvalue(pos)) or not pos or not pos.GetXY then return end
    local x, y = pos:GetXY()
    if not Number(x) or not Number(y) or (x == 0 and y == 0) or x < 0 or y < 0 or x > 1 or y > 1 then return end
    local point = project(player.mapID, x, y)
    if point.continentID == player.continentID and Number(point.worldX) and Number(point.worldY) then
        return player.worldY - point.worldY, player.worldX - point.worldX
    end
end

-- Nameplates provide a screen anchor only. The map diamond needs live coordinates.
local targetPin, plateMarker, edgeMarker
local function Diamond(parent, size)
    local marker = CreateFrame("Frame", nil, parent)
    marker:SetSize(size, size)
    marker:SetFrameStrata("HIGH")
    marker:EnableMouse(false)
    local r = size / 2
    for _, x in ipairs({ -r, r }) do
        for _, y in ipairs({ -r, r }) do
            for _, outline in ipairs({ true, false }) do
                local line = marker:CreateLine(nil, outline and "BACKGROUND" or "ARTWORK")
                line:SetStartPoint("CENTER", marker, x, 0)
                line:SetEndPoint("CENTER", marker, 0, y)
                line:SetThickness(outline and 5 or 2)
                if outline then line:SetColorTexture(0, .05, .12, .95)
                else line:SetColorTexture(.2, .8, 1, 1) end
            end
        end
    end
    return marker
end

local function PlaceDiamond(marker, parent, x, y)
    if marker.lastX ~= x or marker.lastY ~= y then
        marker:ClearAllPoints()
        marker:SetPoint("CENTER", parent, "CENTER", x, y)
        marker.lastX, marker.lastY = x, y
    end
    marker:Show()
end

local function ShowPlateMarker()
    local api = _G.C_NamePlate
    if not (api and api.GetNamePlateForUnit) then return end
    local plate = api.GetNamePlateForUnit("target")
    if (issecretvalue and issecretvalue(plate)) or not plate or (plate.IsForbidden and plate:IsForbidden())
        or not plate:IsVisible() then return end
    if not plateMarker then
        plateMarker = Diamond(UIParent, 18)
        plateMarker:SetClampedToScreen(true)
        plateMarker:SetClampRectInsets(-10, 10, 10, -10)
    end
    if plateMarker.plate ~= plate then
        plateMarker:ClearAllPoints()
        plateMarker:SetPoint("BOTTOM", plate, "TOP", 0, 6)
        plateMarker.plate = plate
    end
    plateMarker:Show()
    return true
end

local function HidePlateMarker()
    if plateMarker and plateMarker.plate then
        plateMarker:Hide()
        plateMarker:ClearAllPoints()
        plateMarker.plate = nil
    end
end

-- With no plate, a live offset gives a bearing relative to the character.
-- Leave the forward 90 degrees clear since a missing plate can be in view.
local function ShowEdgeMarker(dx, dy)
    local heading = GetPlayerFacing()
    if not Number(heading) then return end
    local x, y = ProjectOffset(dx, dy, 1, math.cos(heading), math.sin(heading))
    if y >= math.abs(x) then return end
    local w, h = UIParent:GetWidth(), UIParent:GetHeight()
    if not Number(w) or not Number(h) or w <= 48 or h <= 48 then return end
    -- Keep the bottom marker above the action bars on short displays too.
    local halfWidth = w / 2 - 24
    local limit = h / 2 - (y < 0 and math.min(110, h * .18) or 24)
    -- Normalize before scaling so diagonal bearings stay on the same side
    -- on ultrawide and standard displays.
    local scale = math.max(math.abs(x), math.abs(y))
    x, y = x / scale * halfWidth, y / scale * limit
    if not edgeMarker then edgeMarker = Diamond(UIParent, 18) end
    PlaceDiamond(edgeMarker, UIParent, x, y)
    return true
end

function Overlay.ClearTarget()
    HidePlateMarker()
    if edgeMarker then edgeMarker:Hide() end
    if targetPin then targetPin:Hide() end
end

function Overlay.UpdateTarget(enabled, player, radius, facing, hw, hh, project)
    if not enabled then return Overlay.ClearTarget() end
    local selected, unit = pcall(TargetUnit)
    if not selected or not unit then return Overlay.ClearTarget() end

    local readable, shown = pcall(ShowPlateMarker)
    local positioned, dx, dy = pcall(TargetOffset, unit, player, project)
    local edge
    if not readable or not shown then
        HidePlateMarker()
        if positioned and dx and GetPlayerFacing and UIParent then
            local ok, visibleEdge = pcall(ShowEdgeMarker, dx, dy)
            edge = ok and visibleEdge
        end
    end
    if edgeMarker and not edge then edgeMarker:Hide() end

    if player and positioned and dx and dx * dx + dy * dy <= (.9 * radius) ^ 2 then
        local x, y = ProjectOffset(dx, dy, radius, math.cos(facing), math.sin(facing))
        if not targetPin then targetPin = Diamond(Minimap, 14) end
        PlaceDiamond(targetPin, Minimap, x * hw, y * hh)
    elseif targetPin then
        targetPin:Hide()
    end
end

function Overlay.ItemBadgePosition(x, y, hw, hh, width, height)
    if hw <= 0 or hh <= 0 then return x, y end
    local halfWidth, halfHeight = width / 2, height / 2
    local dx, dy = halfWidth + 13, halfHeight + 13
    local sideX, sideY = x < 0 and -1 or 1, y < 0 and -1 or 1
    local backupX, backupY
    local function Check(cx, cy)
        -- Leave room for the badge's corners at the rim, not just its center.
        if ((math.abs(cx) + halfWidth) / hw) ^ 2 + ((math.abs(cy) + halfHeight) / hh) ^ 2 > 0.97 ^ 2 then
            return
        end
        backupX, backupY = backupX or cx, backupY or cy
        local fromPlayerX = math.max(0, math.abs(cx) - halfWidth)
        local fromPlayerY = math.max(0, math.abs(cy) - halfHeight)
        if fromPlayerX ^ 2 + fromPlayerY ^ 2 >= 11 ^ 2 then return cx, cy end
    end
    local cx, cy = Check(x + sideX * dx, y)
    if not cx then cx, cy = Check(x - sideX * dx, y) end
    if not cx then cx, cy = Check(x, y + sideY * dy) end
    if not cx then cx, cy = Check(x, y - sideY * dy) end
    return cx or backupX or x, cy or backupY or y
end

function Overlay.ClipLeg(x1, y1, x2, y2, radius)
    local dx, dy = x2 - x1, y2 - y1
    local a = dx * dx + dy * dy
    if a == 0 then return end
    local b = x1 * dx + y1 * dy
    local c = x1 * x1 + y1 * y1 - radius * radius
    local discriminant = b * b - a * c
    if discriminant <= 0 then return end
    local root = math.sqrt(discriminant)
    local first = math.max(0, (-b - root) / a)
    local last = math.min(1, (-b + root) / a)
    if first >= last then return end
    return x1 + first * dx, y1 + first * dy, x1 + last * dx, y1 + last * dy
end

local function CreatePin(parent, clickable)
    local pin = CreateFrame(clickable and "Button" or "Frame", nil, parent or Minimap)
    pin.elevationLabel = false
    if not parent then pin:SetFrameStrata("MEDIUM") end
    pin:SetSize(12, 12)
    if pin.EnableMouseMotion then pin:EnableMouseMotion(true) else pin:EnableMouse(true) end
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.point.label)
        if self.point.recipeItems then
            local unconfirmed = false
            for _, item in ipairs(self.point.recipeItems) do
                GameTooltip:AddLine(item.name, 1, .89, .70, true)
                if item.stock == nil then unconfirmed = true end
            end
            if unconfirmed then GameTooltip:AddLine("Stock unconfirmed", .72, .80, .80) end
        end
        if self.point.detail then GameTooltip:AddLine(self.point.detail, 0.84, 0.88, 0.94, true) end
        if type(self.spawnCount) == "number" and self.spawnCount > 1 then
            GameTooltip:AddLine(self.spawnCount .. " recorded spawn points nearby", .6, .94, 1)
        end
        local hint = self.elevationHint or self.point.floorHint
        if hint and hint ~= self.point.detail then GameTooltip:AddLine(hint, 0.84, 0.88, 0.94, true) end
        GameTooltip:Show()
    end)
    local function ClearTooltip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    pin:SetScript("OnLeave", ClearTooltip)
    pin:SetScript("OnHide", ClearTooltip)
    pin.text = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.text:SetPoint("CENTER")
    pin.text:SetShadowColor(0, 0, 0, 1)
    pin.text:SetShadowOffset(1, -1)
    pin.serviceIcon = pin:CreateTexture(nil, "ARTWORK")
    pin.serviceIcon:SetSize(14, 14)
    pin.serviceIcon:SetPoint("CENTER")
    pin.serviceIcon:Hide()
    return pin
end

Overlay.CreatePin = CreatePin

local function RecipePin(pool, used, site, parent)
    local pin = pool[used]
    if not pin then
        pin = CreatePin(parent)
        pool[used] = pin
        -- Keep the normal service layer below numbered waypoints.
        pin:SetSize(20, 20)
        pin.serviceIcon:SetSize(18, 18)
        pin.serviceIcon:Show()
        pin.text:ClearAllPoints()
        pin.text:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", 1, -1)
        pin.text:SetFontObject("NumberFontNormalSmall")
    end
    if pin.point ~= site then
        if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
        pin.point = site
        pin.serviceIcon:SetTexture(addon.ProfessionRoutes.ItemIcon(site))
        pin.text:SetText(tostring(#site.recipeItems))
    end
    return pin
end

local recipePins = {}

function Overlay.UpdateRecipes(sites, player, radius, cosine, sine, hw, hh, occupied)
    local used = 0
    for _, site in ipairs(sites or EMPTY) do
        local x, y = Overlay.Project(site, player, radius, cosine, sine)
        if x and x*x + y*y <= .90^2 then
            x, y = x * hw, y * hh
            used = used + 1
            local pin = RecipePin(recipePins, used, site)
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", Minimap, "CENTER", x, y)
            pin:Show()
            Overlay.Occupy(occupied, x, y, 11)
        end
    end
    for i = used + 1, #recipePins do
        recipePins[i]:Hide()
        recipePins[i].point = nil
    end
end

-- Limit links in both map space and yards. Zooming out should not turn
-- distant patches into one large region.
local LINK_RADIUS, LINK_YARDS = .38, 45
local queue = {}
local function DistanceSquared(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return dx*dx + dy*dy
end

local function FitsGroup(candidate, diameterSquared)
    for _, member in ipairs(queue) do
        if DistanceSquared(member, candidate) > diameterSquared then return false end
    end
    return true
end

local function GroupArea(first, reach)
    local seed = visible[first]
    local limit = reach * reach
    seed.grouped, seed.link, queue[1] = true, nil, seed
    local cursor = 1
    while cursor <= #queue do
        local site = queue[cursor]
        for i = first + 1, #visible do
            local other = visible[i]
            if not other.grouped and other.rejected ~= first and other.style == seed.style
                and DistanceSquared(site, other) <= limit then
                if FitsGroup(other, 4 * limit) then
                    other.grouped, other.link, queue[#queue + 1] = true, site, other
                else
                    -- Only reconsider this site when starting a new group.
                    other.rejected = first
                end
            end
        end
        cursor = cursor + 1
    end
end

-- Merge only overlapping spans on a scanline. One region can have several
-- separate spans at the same height, e.g. the two sides of a U-shaped patch.
-- Reuse the row buffers across both layers and all groups.
local scanlines = {}
local function AddSpan(line, left, right)
    local i = 1
    while line[i] and line[i+1] < left do i = i + 2 end
    if not line[i] then
        line[i], line[i+1] = left, right
        return
    end
    if line[i] > right then
        table.insert(line, i, left)
        table.insert(line, i+1, right)
        return
    end
    if left < line[i] then line[i] = left end
    if right <= line[i+1] then return end
    while line[i+2] and line[i+2] <= right do
        right = math.max(right, line[i+3])
        table.remove(line, i+3)
        table.remove(line, i+2)
    end
    line[i+1] = right
end

local function AddDisc(x, y, pad)
    local first = math.ceil((y - pad - 1) / 2)
    local last = math.floor((y + pad - 1) / 2)
    for row = first, last do
        local dy = 2 * row + 1 - y
        local dx = math.sqrt(math.max(0, pad * pad - dy * dy))
        local line = scanlines[row]
        if not line then
            line = {}
            scanlines[row] = line
        end
        AddSpan(line, x - dx, x + dx)
    end
end

local function PaintStrip(area, index, y, left, right)
    local strip = area.strips[index]
    if not strip then
        strip = area:CreateTexture(nil, "BACKGROUND")
        if strip.SetSnapToPixelGrid then strip:SetSnapToPixelGrid(false) end
        if strip.SetTexelSnappingBias then strip:SetTexelSnappingBias(0) end
        area.strips[index] = strip
    end
    local style = area.style
    if strip.style ~= style then
        local tint = style.areaTint or style
        strip:SetColorTexture(tint[1], tint[2], tint[3], tint[4] or .075)
        strip.style = style
    end
    if strip.left ~= left or strip.right ~= right or strip.spanY ~= y then
        local width = right - left
        if strip.spanWidth ~= width then
            strip:SetSize(width, 2)
            strip.spanWidth = width
        end
        strip:SetPoint("CENTER", area, "CENTER", (left + right) / 2, y)
        strip.left, strip.right, strip.spanY = left, right, y
    end
    if index > area.used then strip:Show() end
end

local activeAreas, lastHover = 0, nil
local function PaintArea(index, radius, reach)
    local area = areas[index]
    if not area then
        area = CreateFrame("Frame", nil, Minimap)
        area:SetAllPoints(Minimap)
        area:SetFrameLevel(Minimap:GetFrameLevel() + 1)
        area.used = 0
        area.firstStrip, area.strips, area.members = {}, {}, {}
        areas[index] = area
    end
    area.style = queue[1].style
    local bottom, top = math.huge, -math.huge
    local count = #queue
    if #area.members ~= count then lastHover = nil end
    for i = 1, count do
        local site = queue[i]
        if area.members[i] ~= site.point then lastHover = nil end
        area.members[i] = site.point
        bottom, top = math.min(bottom, site.y), math.max(top, site.y)
    end
    for i = #area.members, count + 1, -1 do area.members[i] = nil end

    -- Two translucent layers follow the sites and their short links.
    -- Use the inner radius to space both layers' samples so every painted
    -- pixel stays inside the outer spans used for hover.
    local used, rimSquared = 0, (radius * .96)^2
    local inner = reach * .25
    local overlap = (inner * 1.5)^2
    for layer = 1, 2 do
        local pad = layer == 1 and reach * .36 or inner
        for i = 1, count do
            local site = queue[i]
            AddDisc(site.x, site.y, pad)
            local link = site.link
            if link then
                local distance = DistanceSquared(link, site)
                if distance > 4 * overlap then
                    local dx, dy = (link.x - site.x) / 3, (link.y - site.y) / 3
                    AddDisc(site.x + dx, site.y + dy, pad)
                    AddDisc(site.x + 2 * dx, site.y + 2 * dy, pad)
                elseif distance > overlap then
                    AddDisc((site.x + link.x) / 2, (site.y + link.y) / 2, pad)
                end
            end
        end
        for row = math.ceil((bottom - pad - 1) / 2), math.floor((top + pad - 1) / 2) do
            local y, line = row * 2 + 1, scanlines[row]
            if line and #line > 0 then
                local rim = math.sqrt(math.max(0, rimSquared - (math.abs(y) + 1)^2))
                if layer == 1 then area.firstStrip[row] = used + 1 end
                for i = 1, #line, 2 do
                    local left, right = math.max(-rim, line[i]), math.min(rim, line[i+1])
                    if right > left then
                        used = used + 1
                        PaintStrip(area, used, y, left, right)
                    end
                    line[i], line[i+1] = nil, nil
                end
            end
        end
        if layer == 1 then area.rows = used end
    end
    for i = 1, count do queue[i] = nil end
    for i = used + 1, area.used do area.strips[i]:Hide() end
    area.used = used
    if index > activeAreas then area:Show() end
end

function Overlay.MinimapCursor()
    if not Minimap or not Minimap.IsVisible or not Minimap:IsVisible() or not Minimap:IsMouseOver() then return end
    -- A route pin, button or window over the map gets its own hover.
    local foci = _G.GetMouseFoci and _G.GetMouseFoci()
    if foci and foci[1] and foci[1] ~= Minimap then return end
    local cx, cy = Minimap:GetCenter()
    local mx, my = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (Number(cx) and Number(cy) and Number(mx) and Number(my) and Number(scale) and scale > 0) then return end
    return mx / scale - cx, my / scale - cy
end

local function HoveredAreas()
    local x, y = Overlay.MinimapCursor()
    if not x then return 0 end
    local mask = 0
    for i = 1, activeAreas do
        local area = areas[i]
        local row = math.floor(y / 2)
        local first = area.firstStrip[row]
        area.hovered = false
        if first then
            for j = first, area.rows do
                local strip = area.strips[j]
                if strip.spanY ~= 2 * row + 1 or strip.left > x then break end
                if x <= strip.right then
                    area.hovered = true
                    break
                end
            end
        end
        if area.hovered then mask = mask + 2^(i-1) end
    end
    return mask
end

-- Forever refreshes GameTooltip for minimap blips every frame. Keep our
-- region list alongside the map, independent of that tooltip and the cursor.
local gatheringTooltip
function Overlay.UpdateGatheringTooltip()
    local mask = activeAreas > 0 and HoveredAreas() or 0
    if mask == 0 then
        if gatheringTooltip and gatheringTooltip:IsShown() then gatheringTooltip:Hide() end
        lastHover = nil
        return
    end
    if not gatheringTooltip then
        gatheringTooltip = CreateFrame("GameTooltip", "QuestLoomGatheringTooltip", UIParent, "GameTooltipTemplate")
        gatheringTooltip:SetFrameStrata("TOOLTIP")
        gatheringTooltip:SetClampedToScreen(true)
    elseif mask == lastHover and gatheringTooltip:IsShown() then
        return
    end
    lastHover = mask
    local names, colors = {}, {}
    for i = 1, activeAreas do
        local area = areas[i]
        if area.hovered then
            local style, named = area.style, false
            for _, site in ipairs(area.members) do
                if site.label and site.label ~= style.spot then
                    named = true
                    if not colors[site.label] then
                        names[#names + 1], colors[site.label] = site.label, style
                    end
                end
            end
            if not named and not colors[style.spot] then
                names[#names + 1], colors[style.spot] = style.spot, style
            end
        end
    end
    table.sort(names)
    gatheringTooltip:SetOwner(Minimap, "ANCHOR_LEFT")
    gatheringTooltip:SetText("Possible resources")
    for _, name in ipairs(names) do
        local color = colors[name]
        gatheringTooltip:AddLine(name, color[1], color[2], color[3])
    end
    gatheringTooltip:Show()
end

function Overlay.Occupy(occupied, x, y, spacing, questIDs)
    local index = (occupied.count or #occupied) + 1
    local point = occupied[index]
    if not point then
        point = {}
        occupied[index] = point
    end
    point.x, point.y, point.spacing, point.questIDs = x, y, spacing, questIDs
    occupied.count = index
    return point
end

function Overlay.HasSpace(x, y, occupied, padding, ignore)
    for index = 1, occupied.count or #occupied do
        local point = occupied[index]
        local dx, dy = point.x - x, point.y - y
        if point ~= ignore and dx * dx + dy * dy < ((point.spacing or 10) + (padding or 0)) ^ 2 then return false, point end
    end
    return true
end

-- Reserve projected quest givers before placing any number, including an
-- earlier objective sharing a later pickup's coordinates. All units are UI pixels.
function Overlay.BeginTokens(markers)
    markers.givers = markers.givers or {}
    markers.givers.count = 0
    markers.signs = markers.signs or {}
    markers.signs.count = 0
end

local function GiverLabel(marker, sign)
    if sign ~= marker.giverSign then
        marker.giverSign = sign
        if sign and not marker.giverLabel then
            local label = marker:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            local font = label:GetFont()
            if font then label:SetFont(font, 23, "THICKOUTLINE") end
            label:SetTextColor(1, .85, .04, 1)
            label:SetShadowOffset(1, -2)
            label:SetPoint("CENTER", marker, "CENTER", 0, 0)
            marker.giverLabel = label
        end
        if marker.giverLabel then marker.giverLabel:SetText(sign or "") end
    end
end

-- Keep the number and its sign on one button. A matching native pin already
-- supplies the sign, so only the number needs to fade over it.
function Overlay.ReserveGiver(markers, stop, x, y, marker)
    local turnIn = (stop.turnInCount or 0) > 0 or stop.kind == "turnIn"
    local pickup = (stop.pickupCount or 0) > 0 or stop.kind == "pickup" or stop.kind == "possiblePickup"
    local sites = markers.givers
    if not marker then
        if turnIn or pickup then
            Overlay.Occupy(sites, x, y, 14)
            Overlay.Occupy(markers.signs, x, y, 6)
        end
        return
    end
    marker.giverSite = false
    if turnIn or pickup then
        for i = 1, sites.count do
            local site = sites[i]
            if (site.x-x)^2 + (site.y-y)^2 < 12^2 then
                if site.native and ((turnIn and site.turnIn) or (pickup and site.pickup)) then
                    marker.giverSite = site
                end
                if site.turnIn then turnIn = false end
                if site.pickup then pickup = false end
            end
        end
        if turnIn or pickup then
            local site = Overlay.Occupy(sites, x, y, 14)
            site.turnIn, site.pickup, site.native = turnIn, pickup, false
            marker.giverSite = site
        end
    end
    GiverLabel(marker, turnIn and (pickup and "?!" or "?") or pickup and "!" or false)
end

-- Hold both endpoints so the sign and the artwork each have time to read.
function Overlay.GiverAlpha(pulse)
    return math.max(0, math.min(1, .5 + math.cos(pulse * .5)))
end

-- Compare against the final sign centers, since the route layout can move
-- a pickup away from its original position to clear the player portrait.
function Overlay.FadeNPCs(map, signs, alpha)
    for _, pin in ipairs(map.sitePins or EMPTY) do
        if type(pin.point) ~= "table" then break end
        local covered = pin.point.npcID and not Overlay.HasSpace(pin.siteX, pin.siteY, signs, pin:GetWidth()/2)
        if covered or pin.fadingNPC == true then
            pin:SetAlpha((map.siteOpacity or 100) / 100 * (covered and alpha or 1))
            pin.fadingNPC = covered or false
        end
    end
end

-- Animate only the artwork. Hit testing, glow, elevation and parent map
-- opacity stay constant through both halves of the cycle.
function Overlay.FadeGiver(marker, alpha, overNative)
    local number = (marker.giverSign or overNative) and alpha or 1
    if marker.giverAlpha ~= number then
        marker.giverAlpha = number
        marker.texture:SetAlpha(number)
        marker.number:SetAlpha(number)
    end
    if marker.giverSign then marker.giverLabel:SetAlpha(1 - number) end
end

local directions = {{1,0}, {-1,0}, {0,1}, {0,-1}, {1,1}, {-1,1}, {1,-1}, {-1,-1}}
function Overlay.BesideGiver(markers, x, y, radius, left, top, right, bottom, occupied, round)
    local sites = markers.givers
    -- The minimap has no second layout pass. Two objectives can use
    -- exactly the same camp, so reserve earlier numbers here as well.
    if not sites or (Overlay.HasSpace(x, y, sites, radius)
        and (not round or Overlay.HasSpace(x, y, occupied, radius))) then return end
    local fallbackX, fallbackY
    for ring = 1, 3 do
        local gap = (14 + radius) * ring
        for _, dir in ipairs(directions) do
            local step = dir[1]*dir[2] == 0 and gap or math.ceil(gap / math.sqrt(2))
            local a, b = x + dir[1]*step, y + dir[2]*step
            if a >= left and a <= right and b >= top and b <= bottom
                and (not round or (a/right)^2 + (b/bottom)^2 <= 1)
                and Overlay.HasSpace(a, b, sites, radius) then
                if Overlay.HasSpace(a, b, occupied, radius) and (not round or a*a+b*b >= (radius+6)^2) then
                    return a, b
                end
                if not fallbackX then fallbackX, fallbackY = a, b end
            end
        end
    end
    return fallbackX, fallbackY
end

-- The layer already compensates for zoom. Only map geometry and the
-- sites themselves affect placement, even when pins overlap.
function Overlay.WorldServices(map, services, recipes, project, preview)
    if not services and not recipes then
        local prior = map.serviceLayout
        if not prior or not prior.points and not prior.shops then return end
    end
    local state = map.serviceLayout or {services={}, recipes={}}
    map.serviceLayout = state
    local w, h, id = map:GetWidth(), map:GetHeight(), map.art.id
    local surface = preview and preview.aboveUndercity
    if state.id == id and state.w == w and state.h == h and state.surface == surface
        and state.points == services and state.shops == recipes then return end
    state.surface = surface
    state.id, state.w, state.h = id, w, h
    state.points, state.shops = services, recipes
    local function Draw(pool, sites)
        local used = 0
        for _, point in ipairs(sites or EMPTY) do
            local x, y
            if not surface or point.mapID ~= 1458 or point.serviceKind == "recipeSource" then
                x, y = project(point, id, preview)
            end
            if Number(x) and Number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                used = used + 1
                local pin = pool[used]
                if point.recipeItems then
                    pin = RecipePin(pool, used, point, map)
                else
                    if not pin then
                        pin = CreatePin(map)
                        pool[used] = pin
                        pin:SetSize(16, 16)
                        pin.serviceIcon:Show()
                    end
                    if pin.point ~= point then
                        if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                        pin.point = point
                        pin.serviceIcon:SetTexture(point.serviceIcon)
                    end
                end
                -- Above the zoom transition tiles, below quest and player pins.
                if preview then pin:SetFrameLevel(map:GetFrameLevel() + 2) end
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", map, "TOPLEFT", x * w, -y * h)
                pin:Show()
            end
        end
        for i = used+1, #pool do
            pool[i]:Hide()
            pool[i].point = nil
        end
    end
    Draw(state.services, services)
    Draw(state.recipes, recipes)
end

local function NearerInterest(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    if a.distance ~= b.distance then return a.distance < b.distance end
    return (a.point.questID or a.point.nodeKey or a.point.serviceKey)
        < (b.point.questID or b.point.nodeKey or b.point.serviceKey)
end

Overlay.ObjectiveIcons = {
    fight = { fallback = addon.MonsterIcons.sword },
    loot = { fallback = "Interface\\Icons\\INV_Misc_Bag_10" },
    interact = { fallback = "Interface\\GossipFrame\\BinderGossipIcon" },
    talk = { fallback = "Interface\\GossipFrame\\GossipGossipIcon" },
}

function Overlay.StyleQuestIcon(icon, kind)
    local style = Overlay.ObjectiveIcons[kind]
    if style then
        icon:SetTexture(style.fallback)
        return
    end
    local atlas = "Quest-In-Progress-Icon-yellow"
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        icon:SetAtlas(atlas, false)
    else
        icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
    end
end

-- Bound each group by both screen distance and yards from a fixed seed.
-- Don't chain adjacent sites across a whole zone or count a game POI as a spawn.
function Overlay.ClusterSites(list, size)
    local reach = math.max(18, size * 1.6)
    local grid = {}
    for _, site in ipairs(list) do
        local point = site.point
        site.spawnCount, site.clustered = 1, false
        if point.questLocation and point.npcID and not point.native then
            local cell = math.floor(site.x / reach) * 100000 + math.floor(site.y / reach)
            local nearest, limit = nil, reach * reach
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local bucket = grid[cell + dx * 100000 + dy]
                    for _, seed in ipairs(bucket or EMPTY) do
                        if seed.point.npcID == point.npcID and seed.point.questID == point.questID then
                            local distance = DistanceSquared(site, seed)
                            if distance < limit and addon.Router.Distance(point, seed.point) <= 160 then
                                nearest, limit = seed, distance
                            end
                        end
                    end
                end
            end
            if nearest then
                site.clustered = true
                nearest.spawnCount = nearest.spawnCount + 1
                nearest.sumX, nearest.sumY = nearest.sumX + site.x, nearest.sumY + site.y
                nearest.members[#nearest.members+1] = site
            else
                local bucket = grid[cell] or {}
                grid[cell], bucket[#bucket+1] = bucket, site
                site.sumX, site.sumY, site.members = site.x, site.y, {site}
            end
        end
    end
    -- Snap to the sighting nearest the center, keeping the portrait inside
    -- irregular quest highlights even when the mathematical center is outside.
    for _, seed in ipairs(list) do
        if seed.spawnCount > 1 then
            local center = {x=seed.sumX / seed.spawnCount, y=seed.sumY / seed.spawnCount}
            local closest, best = seed, DistanceSquared(seed, center)
            for _, member in ipairs(seed.members) do
                local d = DistanceSquared(member, center)
                if d < best then closest, best = member, d end
            end
            seed.x, seed.y, seed.point, seed.distance = closest.x, closest.y, closest.point, closest.distance
        end
        seed.members = nil
    end
end

Overlay.MIN_TOKEN_SIZE = 15

function Overlay.QuestPinSize(site, size, tokens)
    local point = site.point
    if tokens and point.single and point.npcID and site.spawnCount == 1 then
        return tokens[point.questID] or Overlay.MIN_TOKEN_SIZE
    end
    return size
end

local function FitsQuestIcon(location, size, hw, hh, occupied)
    local half, x, y = size / 2, location.x, location.y
    local free, blocker = Overlay.HasSpace(x, y, occupied, half)
    if free then
        return location.distance <= (1 - half / math.min(hw, hh)) ^ 2 and x * x + y * y >= (half + 6) ^ 2
    end
    -- At the exact same site, put the icon beside its route number. Other
    -- crowded sightings stay hidden rather than shifting their coordinates.
    if blocker.questIDs and (location.spawnCount > 1 or DistanceSquared(location, blocker) <= 1) then
        for _, id in ipairs(blocker.questIDs) do
            if id == location.point.questID then
                location.x, location.y = Overlay.ItemBadgePosition(blocker.x, blocker.y, hw, hh, size, size)
                return Overlay.HasSpace(location.x, location.y, occupied, half)
            end
        end
    end
end

local function PrepareQuestModel(model, pin)
    model:SetAllPoints(pin)
end

local function QuestModelChanged(pin)
    pin.serviceIcon:SetShown(not pin.portraitReady)
end

local function RefreshModels(pool, unit)
    for _, pin in ipairs(pool) do
        if pin.portraitID and (not unit or pin.portraitUnit == unit) then
            addon.MonsterIcons.BindModel(pin, pin.portraitID, unit ~= nil, PrepareQuestModel, QuestModelChanged)
        end
    end
end

function Overlay.RefreshQuestModels(unit)
    RefreshModels(questPins, unit)
    local map = addon.Tracker.routeMap
    if map and map.sitePins then RefreshModels(map.sitePins, unit) end
    local world = addon.Tracker.worldRouteMap
    if world and world.sitePins then RefreshModels(world.sitePins, unit) end
end

function Overlay.ReleaseQuestPin(pin)
    addon.MonsterIcons.Bind(pin.serviceIcon, nil)
    if pin.portraitID then addon.MonsterIcons.BindModel(pin, nil, false, PrepareQuestModel, QuestModelChanged) end
    pin:Hide()
    pin.point = nil
end

function Overlay.QuestPin(pool, index, point, parent, size, count)
    local pin = pool[index]
    if not pin then
        pin = CreatePin(parent)
        pin.portraitID, pin.portraitReady, pin.portraitVersion, pin.stopPortrait = false, false, 0, false
        pool[index] = pin
        if parent then
            pin:SetFrameLevel(parent:GetFrameLevel() + (parent == addon.Tracker.routeMap and 2 or 1))
            if pin.EnableMouseClick then pin:EnableMouseClick(false) end
        end
        pin.serviceIcon:Show()
    end
    if pin.point ~= point or pin.spawnCount ~= count then
        if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
        Overlay.StyleQuestIcon(pin.serviceIcon, point.locationKind)
        addon.MonsterIcons.Bind(pin.serviceIcon, point.locationKind == "fight" and point.npcID or nil)
        -- Zooming into scattered spawns must not turn every site into a model.
        local navigation = not parent or parent == addon.Tracker.routeMap or parent == addon.Tracker.worldRouteMap
        local action = point.locationKind == "talk" or point.locationKind == "interact"
        local id = navigation and not action and point.single and count == 1 and point.npcID or nil
        if id or pin.portraitID then
            addon.MonsterIcons.BindModel(pin, id, false, PrepareQuestModel, QuestModelChanged)
        end
        QuestModelChanged(pin)
        pin.point, pin.spawnCount = point, count
    end
    pin:SetSize(size, size)
    pin.serviceIcon:SetSize(size, size)
    if count and count > 1 then
        if type(pin.badge) ~= "table" then
            local badge = CreateFrame("Frame", nil, pin)
            badge:SetFrameLevel(pin:GetFrameLevel() + 3)
            badge:SetAllPoints()
            badge.label = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            badge.label:SetPoint("BOTTOMRIGHT", 5, -3)
            badge.label:SetTextColor(.65, .96, 1)
            badge.label:SetShadowOffset(1, -1)
            local font = badge.label:GetFont()
            if font then badge.label:SetFont(font, 10, "OUTLINE") end
            pin.badge = badge
            pin.halo = pin:CreateTexture(nil, "BACKGROUND")
            pin.halo:SetTexture("Interface\\Minimap\\Minimap-blip")
            pin.halo:SetPoint("CENTER")
        end
        local strength = math.min(1, math.log(count) / math.log(12))
        local diameter = size * (1.25 + .7 * strength)
        pin.halo:SetSize(diameter, diameter)
        pin.halo:SetVertexColor(1, .58, .06, .18 + .35 * strength)
        pin.halo:Show()
        pin.badge.label:SetText("×" .. count)
        pin.badge:Show()
    elseif type(pin.badge) == "table" then
        pin.halo:Hide()
        pin.badge:Hide()
    end
    return pin
end

function Overlay.PulseQuestPins(alpha, arrived, giverAlpha)
    for _, pin in ipairs(questPins) do
        if type(pin.point) ~= "table" then break end
        local pulse = pin.point.single and not (arrived and arrived[pin.point.questID]) and alpha or 1
        if pin.overGiver then pulse = giverAlpha end
        pin.serviceIcon:SetAlpha(pulse)
        if pin.portraitReady then pin.stopPortrait:SetAlpha(pulse) end
    end
end

local function PaintQuestPin(index, location, size, opacity, signs)
    local pin = Overlay.QuestPin(questPins, index, location.point, nil, size, location.spawnCount)
    pin.overGiver = signs and pin.point.npcID and (pin.point.locationKind == "turnIn"
        or not Overlay.HasSpace(location.x, location.y, signs, size / 2)) or false
    pin:SetAlpha(opacity / 100)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", Minimap, "CENTER", location.x, location.y)
    pin:Show()
end

function Overlay.Update(points, player, radius, cosine, sine, hw, hh, occupied, routedQuests,
    gatheringPoints, routedGathering, servicePoints, known, size, opacity, tokens, signs)
    local used, questUsed, gatheringUsed, serviceUsed = 0, 0, 0, 0
    local count, knownUsed = 0, 0
    if points or gatheringPoints or servicePoints or known then
        local function Add(point, style, priority)
            local x, y = Overlay.Project(point, player, radius, cosine, sine)
            local distance = x and x * x + y * y
            if distance and distance <= 0.9 ^ 2 then
                if signs and styles[point.kind] then Overlay.Occupy(signs, x * hw, y * hh, 6) end
                local elevated = (point.floorNumber or point.elevation) and Overlay.ElevationHint(point, player)
                local pinX, pinY = x * hw, y * hh
                -- Show floor hints before ordinary interests in crowded hubs.
                -- Directly overhead, leave the player arrow and numbered stops clear.
                if elevated and point.questID then priority = 0 end
                if elevated and not point.serviceKind and pinX * pinX + pinY * pinY < 16 ^ 2 then
                    pinX = x < 0 and -16 or 16
                    if not Overlay.HasSpace(pinX, pinY, occupied) then pinX = -pinX end
                elseif not point.nodeKey and not point.serviceKind and distance <= 0.025 ^ 2 then
                    return
                end
                count = count + 1
                local location = locations[count]
                if not location then
                    location = {}
                    locations[count] = location
                end
                location.x, location.y, location.distance = pinX, pinY, distance
                location.point, location.style, location.priority = point, style, priority
                location.grouped, location.rejected = false, nil
                visible[count] = location
            end
        end
        for _, point in ipairs(points or EMPTY) do
            local style = styles[point.kind]
            if style and not routedQuests[point.questID] then
                Add(point, style, style[5])
            end
        end
        for _, point in ipairs(gatheringPoints or EMPTY) do
            local priority = point.belowMinimum and 5 or routedGathering[point.nodeKey] and 6 or 7
            Add(point, addon.Gathering.Styles[point.profession], priority)
        end
        for _, point in ipairs(servicePoints or EMPTY) do Add(point, nil, 4) end
        if known and opacity > 0 then
            for _, point in ipairs(known) do Add(point, nil, 8) end
        end
    end
    for index = count + 1, #visible do
        locations[index].point, visible[index] = nil, nil
    end
    if count > 0 then
        if known and opacity > 0 then Overlay.ClusterSites(visible, size) end
        table.sort(visible, NearerInterest)
        for index = 1, count do
            local location = visible[index]
            local isGathering = location.point.nodeKey ~= nil
            local isService = location.point.serviceKind ~= nil
            if isGathering then
                if not location.grouped and gatheringUsed < MAX_AREAS then
                    gatheringUsed = gatheringUsed + 1
                    local mapRadius = math.min(hw, hh)
                    local reach = mapRadius * math.min(LINK_RADIUS, LINK_YARDS / radius)
                    GroupArea(index, reach)
                    PaintArea(gatheringUsed, mapRadius, reach)
                end
            elseif location.point.questLocation then
                local diameter = Overlay.QuestPinSize(location, size, tokens)
                if not location.clustered and knownUsed < 32 and FitsQuestIcon(location, diameter, hw, hh, occupied) then
                    knownUsed = knownUsed + 1
                    PaintQuestPin(knownUsed, location, diameter, opacity, signs)
                    Overlay.Occupy(occupied, location.x, location.y, diameter / 2 + 1)
                end
            elseif (isService and serviceUsed < 6 or not isService and questUsed < MAX_QUEST_INTERESTS)
                and Overlay.HasSpace(location.x, location.y, occupied) then
                used = used + 1
                if isService then serviceUsed = serviceUsed + 1
                else questUsed = questUsed + 1 end
                if not pins[used] then pins[used] = CreatePin() end
                local pin = pins[used]
                local style = location.style
                local icon = isService and location.point.serviceIcon
                local appearance = icon or style
                if pin.point ~= location.point and GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                pin.point = location.point
                if pin.appearance ~= appearance then
                    pin.appearance = appearance
                    if isService then
                        pin.text:SetText("")
                        pin.serviceIcon:SetTexture(icon)
                        pin.serviceIcon:Show()
                    else
                        pin.serviceIcon:Hide()
                        pin.text:SetText(style[4])
                        pin.text:SetTextColor(style[1], style[2], style[3])
                    end
                end
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", Minimap, "CENTER", location.x, location.y)
                Overlay.PaintElevation(pin, location.point, player, location.x, location.y, hw, hh, occupied)
                pin:Show()
                Overlay.Occupy(occupied, location.x, location.y)
            end
            location.point = nil
        end
    end
    for index = used + 1, #pins do pins[index]:Hide() end
    for index = knownUsed + 1, #questPins do
        Overlay.ReleaseQuestPin(questPins[index])
    end
    for index = gatheringUsed + 1, activeAreas do areas[index]:Hide() end
    activeAreas = gatheringUsed
end
