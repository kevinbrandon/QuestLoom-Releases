local _, addon = ...
local Overlay = {}
addon.MinimapOverlay = Overlay

local pins, areas = {}, {}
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

function Overlay.ElevationHint(point, player)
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
        return nil
    end
    if point.floorNumber == "upper" then return "UP", point.floorHint end
    if point.floorNumber then return point.floorNumber == 0 and "B" or point.floorNumber .. "F", point.floorHint end
end

local function CreateElevationBadge(pin)
    local badge = CreateFrame("Frame", nil, pin)
    badge:SetFrameStrata("HIGH")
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
    return badge
end

function Overlay.PaintElevation(pin, point, player, x, y, hw, hh, occupied)
    local symbol, hint = Overlay.ElevationHint(point, player)
    pin.elevationHint = hint or false
    if not symbol then
        if pin.elevationLabel then pin.elevationLabel:Hide() end
        return
    end
    if not pin.elevationLabel then pin.elevationLabel = CreateElevationBadge(pin) end
    local badge = pin.elevationLabel
    local arrow = symbol == "↑" or symbol == "↓"
    local width, height = (arrow or symbol == "B") and 18 or (symbol == "UP" and 28 or 24), 18
    -- Prefer the side away from the player arrow, unless the rim is in the way.
    local left = x < 0
    if ((math.abs(x) + 11 + width) / hw) ^ 2
        + ((math.abs(y) + height / 2) / hh) ^ 2 > 0.95 ^ 2 then left = not left end
    if pin.elevationSymbol ~= symbol or pin.elevationLeft ~= left then
        badge:ClearAllPoints()
        if left then badge:SetPoint("RIGHT", pin, "LEFT", -2, 0)
        else badge:SetPoint("LEFT", pin, "RIGHT", 2, 0) end
        badge:SetSize(width, height)
        badge.text:SetText(symbol)
        if symbol == "↑" then
            badge.text:SetTextColor(0.73, 1, 0.94)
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

local targetPin
local function CreateTargetPin()
    -- Hollow corners leave the player arrow, service icons and numbered stops visible.
    local pin = CreateFrame("Frame", nil, Minimap)
    pin:SetFrameStrata("HIGH")
    pin:SetSize(20, 20)
    pin:EnableMouse(false)
    for _, corner in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
        local dx = corner:find("LEFT") and 1 or -1
        local dy = corner:find("TOP") and -1 or 1
        for _, horizontal in ipairs({ true, false }) do
            local edge = pin:CreateTexture(nil, "BACKGROUND")
            edge:SetPoint(corner, pin, corner)
            edge:SetSize(horizontal and 8 or 4, horizontal and 4 or 8)
            edge:SetColorTexture(0, 0, 0, .9)
            local line = pin:CreateTexture(nil, "ARTWORK")
            line:SetPoint(corner, pin, corner, dx, dy)
            line:SetSize(horizontal and 6 or 2, horizontal and 2 or 6)
            line:SetColorTexture(1, .82, .12, 1)
        end
    end
    return pin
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
    local pos = C_Map.GetPlayerMapPosition(player.mapID, unit)
    if (issecretvalue and issecretvalue(pos)) or not pos or not pos.GetXY then return end
    local x, y = pos:GetXY()
    if not Number(x) or not Number(y) or (x == 0 and y == 0) or x < 0 or y < 0 or x > 1 or y > 1 then return end
    local point = project(player.mapID, x, y)
    if point.continentID == player.continentID and Number(point.worldX) and Number(point.worldY) then
        return player.worldY - point.worldY, player.worldX - point.worldX
    end
end

-- Keep unknown locations outside the map so they never imply a bearing.
local targetBadge
local function TargetHint(badge)
    if not GameTooltip or (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) then return end
    GameTooltip:SetOwner(badge, "ANCHOR_LEFT")
    GameTooltip:SetText(badge.label)
    GameTooltip:AddLine("WoW has not supplied a map position for this target.", .85, .88, .94, true)
    if _G.C_Ping and _G.C_Ping.SendMacroPing then
        GameTooltip:AddLine("Try /ping [@target] for a temporary ping. Your group may see it.", 1, .82, .35, true)
    end
    GameTooltip:Show()
end

local function ShowTargetBadge()
    if not targetBadge then
        targetBadge = CreateTargetPin()
        targetBadge:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT", -2, 2)
        local mark = targetBadge:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        mark:SetPoint("CENTER")
        mark:SetText("?")
        if targetBadge.EnableMouseMotion then targetBadge:EnableMouseMotion(true) end
        local function Clear(badge)
            if GameTooltip and GameTooltip:IsOwned(badge) then GameTooltip:Hide() end
        end
        targetBadge:SetScript("OnEnter", TargetHint)
        targetBadge:SetScript("OnLeave", Clear)
        targetBadge:SetScript("OnHide", Clear)
    end
    local ok, name = pcall(UnitName, "target")
    if not ok or (issecretvalue and issecretvalue(name)) or type(name) ~= "string" then name = "Current target" end
    if name ~= targetBadge.label then
        targetBadge.label = name
        if GameTooltip and GameTooltip:IsOwned(targetBadge) then TargetHint(targetBadge) end
    end
    targetBadge:Show()
end

function Overlay.UpdateTarget(player, radius, facing, hw, hh, project)
    local selected, unit
    if player then selected, unit = pcall(TargetUnit) end
    if selected and unit then
        local ok, dx, dy = pcall(TargetOffset, unit, player, project)
        if not ok or not dx then
            if targetPin then targetPin:Hide() end
            ShowTargetBadge()
            return
        end
        if targetBadge then targetBadge:Hide() end
        if dx * dx + dy * dy <= (.9 * radius) ^ 2 then
            local x, y = ProjectOffset(dx, dy, radius, math.cos(facing), math.sin(facing))
            x, y = x * hw, y * hh
            if not targetPin then targetPin = CreateTargetPin() end
            if targetPin.lastX ~= x or targetPin.lastY ~= y then
                targetPin:ClearAllPoints()
                targetPin:SetPoint("CENTER", Minimap, "CENTER", x, y)
                targetPin.lastX, targetPin.lastY = x, y
            end
            targetPin:Show()
            return
        end
    end
    if targetPin then targetPin:Hide() end
    if targetBadge then targetBadge:Hide() end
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

local function CreatePin()
    local pin = CreateFrame("Frame", nil, Minimap)
    pin.elevationLabel = false
    pin:SetFrameStrata("MEDIUM")
    pin:SetSize(12, 12)
    if pin.EnableMouseMotion then pin:EnableMouseMotion(true) else pin:EnableMouse(true) end
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.point.label)
        if self.point.detail then GameTooltip:AddLine(self.point.detail, 0.84, 0.88, 0.94, true) end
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
        strip:SetColorTexture(style[1], style[2], style[3], .075)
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

local function HoveredAreas()
    if not Minimap:IsVisible() or not Minimap:IsMouseOver() then return 0 end
    -- A route pin, button or window over the map gets its own hover.
    local foci = _G.GetMouseFoci and _G.GetMouseFoci()
    if foci and foci[1] and foci[1] ~= Minimap then return 0 end
    local cx, cy = Minimap:GetCenter()
    local mx, my = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    if not (Number(cx) and Number(cy) and Number(mx) and Number(my) and Number(scale) and scale > 0) then return 0 end
    local x, y = mx / scale - cx, my / scale - cy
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

function Overlay.Occupy(occupied, x, y, spacing)
    local index = (occupied.count or #occupied) + 1
    local point = occupied[index]
    if not point then
        point = {}
        occupied[index] = point
    end
    point.x, point.y, point.spacing = x, y, spacing
    occupied.count = index
end

function Overlay.HasSpace(x, y, occupied, padding)
    for index = 1, occupied.count or #occupied do
        local point = occupied[index]
        local dx, dy = point.x - x, point.y - y
        if dx * dx + dy * dy < ((point.spacing or 10) + (padding or 0)) ^ 2 then return false end
    end
    return true
end

local function NearerInterest(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    if a.distance ~= b.distance then return a.distance < b.distance end
    return (a.point.questID or a.point.nodeKey or a.point.serviceKey)
        < (b.point.questID or b.point.nodeKey or b.point.serviceKey)
end

function Overlay.Update(points, player, radius, cosine, sine, hw, hh, occupied, routedQuests,
    gatheringPoints, routedGathering, servicePoints)
    local used, questUsed, gatheringUsed, serviceUsed = 0, 0, 0, 0
    local count = 0
    if points or gatheringPoints or servicePoints then
        local function Add(point, style, priority)
            local x, y = Overlay.Project(point, player, radius, cosine, sine)
            local distance = x and x * x + y * y
            if distance and distance <= 0.9 ^ 2 then
                local elevated = (point.floorNumber or point.elevation) and Overlay.ElevationHint(point, player)
                local pinX, pinY = x * hw, y * hh
                -- Show floor hints before ordinary interests in crowded hubs.
                -- Directly overhead, leave the player arrow and numbered stops clear.
                if elevated and point.questID then priority = 0 end
                if elevated and pinX * pinX + pinY * pinY < 16 ^ 2 then
                    pinX = x < 0 and -16 or 16
                    if not Overlay.HasSpace(pinX, pinY, occupied) then pinX = -pinX end
                elseif not point.nodeKey and distance <= 0.025 ^ 2 then
                    if not point.serviceKind then return end
                    pinX = x < 0 and -14 or 14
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
    end
    for index = count + 1, #visible do
        locations[index].point, visible[index] = nil, nil
    end
    if count > 0 then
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
    for index = gatheringUsed + 1, activeAreas do areas[index]:Hide() end
    activeAreas = gatheringUsed
end
