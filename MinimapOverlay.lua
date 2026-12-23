local _, addon = ...
local Overlay = {}
addon.MinimapOverlay = Overlay

local pins = {}
local visible, locations, EMPTY = {}, {}, {} -- Sort projected positions separately from their pool.
local MAX_QUEST_INTERESTS = 6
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

function Overlay.Project(stop, player, radius, cosine, sine)
    if not stop.continentID or stop.continentID ~= player.continentID or not stop.worldX or not stop.worldY then
        return
    end
    -- World X runs north/south, world Y runs east/west. Minimap offsets use screen axes.
    local x, y = player.worldY - stop.worldY, player.worldX - stop.worldX
    return (x * cosine - y * sine) / radius, -(x * sine + y * cosine) / radius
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
    pin.text = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.text:SetPoint("CENTER")
    pin.text:SetShadowColor(0, 0, 0, 1)
    pin.text:SetShadowOffset(1, -1)
    pin.serviceIcon = pin:CreateTexture(nil, "ARTWORK")
    pin.serviceIcon:SetSize(14, 14)
    pin.serviceIcon:SetPoint("CENTER")
    pin.serviceIcon:Hide()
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
    return pin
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
                elseif distance <= 0.025 ^ 2 then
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
            if not routedGathering[point.nodeKey] then
                Add(point, addon.Gathering.Styles[point.profession], 5)
            end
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
            if (isGathering and gatheringUsed < 12 or isService and serviceUsed < 6
                or not isService and not isGathering and questUsed < MAX_QUEST_INTERESTS)
                and Overlay.HasSpace(location.x, location.y, occupied) then
                used = used + 1
                if isGathering then gatheringUsed = gatheringUsed + 1
                elseif isService then serviceUsed = serviceUsed + 1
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
end
