local ADDON, addon = ...
local QuestLoomRouter = addon.Router
local Gathering = addon.Gathering
local Terrain = addon.Terrain
local XPMonitor = addon.XPMonitor
local PartyShare = addon.PartyShare
local DB
local route = {}
local terrainLegs, terrainDirty = {}, false
local routeCandidates, routePriorities = {}, {}
local pickupCandidates, minimapInterests, routedQuests = {}, {}, {}
local routedGathering, visitedGathering = {}, {}
local returningFromGathering
local questOffers, knownTurnIns = {}, {}
local skippedPickups = {}
local manualNext
local OFFER_LIFETIME = 20 * 60
local INTERACTION_RADIUS = 8
local hasQuestRoom, questSlots, nextPickupExpiry = true, math.huge, math.huge
local lastSortRefresh = 0
local pickupOrigin
local routeEnabled = false
local ticker
local refreshQueued = false
local PlayerPosition, MapPosition, WorldPosition, QueueRebuild
local minimapMarkers, worldMapMarkers = {}, {}
local minimapDots, worldMapDots = {}, {}
local markerElapsed = 0
local ITEM_BADGE_WIDTH, ITEM_BADGE_HEIGHT = 28, 18
local WORLD_QUEST_ICON_HEIGHT, WORLD_QUEST_NUMBER_SIZE = 16, 14
local WORLD_TURN_IN = { atlas = "QuestTurnin", fallback = "Interface\\GossipFrame\\ActiveQuestIcon" }
local WORLD_PICKUP = { atlas = "QuestNormal", fallback = "Interface\\GossipFrame\\AvailableQuestIcon" }

local function IsPickupStop(stop)
    return (stop.pickupCount or 0) > 0 and stop.pickupCount == #stop.questIDs
end

local function CreateRouteMarker(parent, size)
    local marker = CreateFrame("Frame", nil, parent)
    marker.elevationLabel, marker.elevationHint = false, false
    marker.itemBadgeEnabled, marker.itemBorder = false, false
    marker.worldQuestIcon, marker.worldQuestStyle, marker.turnInNumberOffset = false, false, 0
    marker:SetSize(size, size)
    marker:SetFrameStrata("HIGH")
    marker.texture = marker:CreateTexture(nil, "ARTWORK")
    marker.texture:SetAllPoints(marker)
    marker.texture:SetTexture("Interface\\Minimap\\Minimap-blip")
    marker.texture:SetVertexColor(1, 0.82, 0.12, 1)
    marker.number = marker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    marker.number:SetPoint("CENTER", marker, "CENTER", 0, -1)
    marker.number:SetTextColor(1, 1, 1, 1)
    marker.number:SetShadowOffset(1, -1)
    do
        if marker.EnableMouseMotion then marker:EnableMouseMotion(true) else marker:EnableMouse(true) end
        marker:SetScript("OnEnter", function(self)
            if not self.stop then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            local title = "Route stop " .. self.index
            if IsPickupStop(self.stop) then
                title = title .. (self.stop.possiblePickupCount == self.stop.pickupCount
                    and " · Possible pickup" or " · Pick up quest")
            elseif (self.stop.turnInCount or 0) > 0 then
                title = title .. " · Turn in quest"
            end
            GameTooltip:SetText(title)
            addon.Tracker.AddStopEntries(GameTooltip, self.stop)
            if self.elevationHint and self.elevationHint ~= self.stop.floorHint then
                GameTooltip:AddLine(self.elevationHint, 0.84, 0.88, 0.94, true)
            end
            GameTooltip:Show()
        end)
        local function ClearTooltip(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end
        marker:SetScript("OnLeave", ClearTooltip)
        marker:SetScript("OnHide", ClearTooltip)
    end
    return marker
end

local function SetRouteMarker(marker, stop, index)
    if marker.stop ~= stop and GameTooltip:IsOwned(marker) then GameTooltip:Hide() end
    marker.stop, marker.index = stop, index
    local pickup = IsPickupStop(stop) or (stop.fieldStep and stop.fieldStep.collect)
    marker.number:SetText(tostring(index) .. (pickup and "+" or ""))
    local color = Gathering.Styles[stop.profession]
    if color then
        marker.texture:SetVertexColor(color[1], color[2], color[3], 1)
    elseif stop.possiblePickupCount == #stop.questIDs then
        marker.texture:SetVertexColor(0.90, 0.72, 1, 1)
    else
        marker.texture:SetVertexColor(1, 0.82, 0.12, 1)
    end
end

local function StyleMinimapItemBadge(marker, enabled)
    if marker.itemBadgeEnabled == enabled then return end
    if enabled and not marker.itemBorder then
        local border = marker:CreateTexture(nil, "BACKGROUND", nil, 0)
        border:SetAllPoints(marker)
        border:SetColorTexture(0.86, 0.68, 0.34, 1)
        local fill = marker:CreateTexture(nil, "BACKGROUND", nil, 1)
        fill:SetPoint("TOPLEFT", marker, "TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", marker, "BOTTOMRIGHT", -1, 1)
        fill:SetColorTexture(0.025, 0.035, 0.05, 0.97)
        marker.itemBorder, marker.itemFill = border, fill
    end
    marker.itemBadgeEnabled = enabled
    if marker.itemBorder then
        marker.itemBorder:SetShown(enabled)
        marker.itemFill:SetShown(enabled)
    end
    marker.texture:SetShown(not enabled)
    marker:SetSize(enabled and ITEM_BADGE_WIDTH or 18, enabled and ITEM_BADGE_HEIGHT or 18)
    marker.number:SetFontObject(enabled and GameFontNormal or GameFontNormalSmall)
    marker.number:ClearAllPoints()
    marker.number:SetPoint("CENTER", marker, "CENTER", 0, enabled and 0 or -1)
end

local function OffsetMinimapTurnInNumber(marker, enabled, x, y, hw, hh)
    local offset = 0
    if enabled then
        offset = y < 0 and -15 or 15
        if (x / hw) ^ 2 + ((math.abs(y) + 21) / hh) ^ 2 > 0.96 ^ 2 then offset = -offset end
    end
    if marker.turnInNumberOffset ~= offset then
        marker.turnInNumberOffset = offset
        marker.number:ClearAllPoints()
        marker.number:SetPoint("CENTER", marker, "CENTER", 0, enabled and offset or marker.itemBadgeEnabled and 0 or -1)
        if enabled then marker.number:SetTextColor(1, 0.82, 0.12, 1)
        else marker.number:SetTextColor(1, 1, 1, 1) end
    end
    return offset
end

local function EnsureMarkers(markers, count, parent, size)
    for index = #markers + 1, count do markers[index] = CreateRouteMarker(parent, size) end
    for index = count + 1, #markers do markers[index]:Hide() end
end

local function EnsureDots(dots, count, parent)
    for index = #dots + 1, count do
        local dot = CreateFrame("Frame", nil, parent)
        local size = parent == Minimap and 2 or 3
        dot:SetSize(size, size)
        dot:SetFrameStrata("HIGH")
        dot.texture = dot:CreateTexture(nil, "ARTWORK")
        dot.texture:SetAllPoints(dot)
        dot.texture:SetColorTexture(0.15, 0.95, 1, 1)
        dot:Hide()
        dots[index] = dot
    end
end

local function PlaceTrail(dots, used, parent, x1, y1, x2, y2, count, pulse, color)
    local last = used + count
    EnsureDots(dots, last, parent)
    for offset = 1, count do
        local dot = dots[used + offset]
        if dot:GetParent() ~= parent then dot:SetParent(parent) end
        if dot.color ~= color then
            dot.texture:SetColorTexture(color[1], color[2], color[3], 1)
            dot.color = color
        end
        local t = offset / (count + 1)
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", parent, "CENTER", x1 + (x2 - x1) * t, y1 + (y2 - y1) * t)
        local phase = (offset - 1) * 0.7
        dot:SetAlpha(0.3 + 0.7 * (0.5 + 0.5 * math.sin(pulse - phase)))
        dot:Show()
    end
    return last
end

local function VisibleTrailLegs()
    local limit = QuestLoomRouter.NormalizeTrailLegs(DB and DB.options.routeTrailLegs)
    if limit == "all" then return #route end
    return math.min(#route, limit)
end

local function UpdateMinimapRoute(pulse)
    if not Minimap then return end
    local overlay = addon.MinimapOverlay
    EnsureMarkers(minimapMarkers, #route, Minimap, 18)
    local showGathering = DB and DB.options.gatheringPins
    local player = (routeEnabled or showGathering) and Minimap:IsShown() and PlayerPosition()
    if not player or not player.worldX or not player.worldY then
        for _, marker in ipairs(minimapMarkers) do marker:Hide() end
        for _, dot in ipairs(minimapDots) do dot:Hide() end
        overlay.Update()
        return
    end
    local radius
    if C_Minimap and C_Minimap.GetViewRadius then
        local ok, value = pcall(C_Minimap.GetViewRadius)
        if ok and type(value) == "number" and value > 0 then radius = value end
    end
    if not radius then radius = ({ [0] = 233, [1] = 200, [2] = 167, [3] = 133, [4] = 100, [5] = 67 })[Minimap:GetZoom()] or 133 end
    local rotates = GetCVar("rotateMinimap") == "1"
    local facing = rotates and GetPlayerFacing() or 0
    local cosine, sine = math.cos(facing), math.sin(facing)
    local hw, hh = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2
    local lastX, lastY, used, previous = 0, 0, 0, returningFromGathering
    local trailLegs = VisibleTrailLegs()
    local occupied = {}
    local function DrawLeg(x, y, color)
        if lastX and x then
            local ax, ay, bx, by = overlay.ClipLeg(lastX, lastY, x, y, 0.89)
            if ax then
                local dx, dy = (bx - ax) * hw, (by - ay) * hh
                local count = math.min(16, math.floor(math.sqrt(dx * dx + dy * dy) / 6))
                if count > 0 then
                    used = PlaceTrail(minimapDots, used, Minimap, ax * hw, ay * hh, bx * hw, by * hh, count, pulse,
                        color)
                end
            end
        end
        lastX, lastY = x, y
    end
    for index, stop in ipairs(route) do
        local marker = minimapMarkers[index]
        SetRouteMarker(marker, stop, index)
        local x, y = overlay.Project(stop, player, radius, cosine, sine)
        if index <= trailLegs then
            local color = Gathering.LegColor(previous, stop)
            for _, bend in ipairs(terrainLegs[index] or {}) do
                local bx, by = overlay.Project(bend, player, radius, cosine, sine)
                DrawLeg(bx, by, color)
            end
            DrawLeg(x, y, color)
            if stop.spawnPlan then
                for _, bend in ipairs(stop.spawnPlan.path) do
                    local bx, by = overlay.Project(bend, player, radius, cosine, sine)
                    DrawLeg(bx, by, Gathering.LegColor(stop, stop))
                end
            end
            previous = stop
        end
        local distance = x and math.sqrt(x * x + y * y)
        if distance and (distance <= 0.89 or index == 1) then
            local scale = distance > 0.89 and 0.89 / distance or 1
            x, y = x * scale * hw, y * scale * hh
            local itemBadge = stop.fieldStep ~= nil
            StyleMinimapItemBadge(marker, itemBadge)
            -- An available quest can be at the NPC you're already talking to.
            -- Keep the number clear of the player arrow, leaving the trail at the true position.
            if itemBadge then
                occupied[#occupied + 1] = { x = x, y = y }
                x, y = overlay.ItemBadgePosition(x, y, hw, hh, ITEM_BADGE_WIDTH, ITEM_BADGE_HEIGHT)
            elseif IsPickupStop(stop) and x * x + y * y < 13 ^ 2 then
                x = 16
            end
            marker:ClearAllPoints()
            marker:SetPoint("CENTER", Minimap, "CENTER", x, y)
            local numberOffset = OffsetMinimapTurnInNumber(marker, not itemBadge and stop.turnInCount > 0, x, y, hw, hh)
            if numberOffset ~= 0 then occupied[#occupied + 1] = { x = x, y = y + numberOffset } end
            overlay.PaintElevation(marker, stop, player, x, y, hw, hh)
            marker:Show()
            occupied[#occupied + 1] = { x = x, y = y, spacing = itemBadge and ITEM_BADGE_WIDTH / 2 + 5 or nil }
        else
            marker:Hide()
        end
    end
    for index = used + 1, #minimapDots do minimapDots[index]:Hide() end
    local points = routeEnabled and DB.options.minimapInterests ~= false and minimapInterests or nil
    local gathering = showGathering and Gathering.GetNodes(player.mapID, DB.options, MapPosition) or nil
    overlay.Update(points, player, radius, cosine, sine, hw, hh, occupied, routedQuests, gathering, routedGathering)
end

local function CoordinatesOnMap(stop, mapID)
    if stop.mapID == mapID then return stop.x, stop.y end
    if stop.continentID and stop.worldX and stop.worldY and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, projectedMap, position = pcall(C_Map.GetMapPosFromWorldPos, stop.continentID,
            CreateVector2D(stop.worldX, stop.worldY), mapID)
        if ok and projectedMap == mapID and position and position.GetXY then return position:GetXY() end
    end
end

local function Finite(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function OnCanvas(x, y)
    return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function MakeTrailProjection(mapID)
    -- Sample inside the map. Inverting its two axes lets us keep endpoints
    -- outside the viewport even when the game's inverse returns no position.
    local space, ox, oy = WorldPosition(mapID, .25, .25)
    local xSpace, xx, xy = WorldPosition(mapID, .75, .25)
    local ySpace, yx, yy = WorldPosition(mapID, .25, .75)
    if not space or space ~= xSpace or space ~= ySpace then return end
    local ax, ay, bx, by = xx - ox, xy - oy, yx - ox, yy - oy
    local determinant = ax * by - ay * bx
    if not Finite(determinant) or determinant == 0 then return end
    return function(point)
        if point.continentID ~= space or not Finite(point.worldX) or not Finite(point.worldY) then return end
        local dx, dy = point.worldX - ox, point.worldY - oy
        return .25 + .5 * (dx * by - dy * bx) / determinant,
            .25 + .5 * (ax * dy - ay * dx) / determinant
    end
end

local function ClipToMap(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    if dx == 0 and dy == 0 then return end
    local first, last = 0, 1
    local function ClipAxis(start, delta)
        if delta == 0 then return start >= 0 and start <= 1 end
        local near, far = -start / delta, (1 - start) / delta
        first = math.max(first, math.min(near, far))
        last = math.min(last, math.max(near, far))
        return first < last
    end
    if not ClipAxis(a.x, dx) or not ClipAxis(a.y, dy) then return end
    return a.x + first * dx, a.y + first * dy, a.x + last * dx, a.y + last * dy, first > 0 or last < 1
end

local function StyleWorldMapQuest(marker, stop)
    local style = stop.turnInCount > 0 and WORLD_TURN_IN or IsPickupStop(stop) and WORLD_PICKUP or false
    if marker.worldQuestStyle ~= style then
        marker.worldQuestStyle = style
        marker.number:ClearAllPoints()
        if style then
            local icon = marker.worldQuestIcon
            if not icon then
                icon = marker:CreateTexture(nil, "ARTWORK")
                icon:SetPoint("CENTER", marker, "CENTER")
                marker.worldQuestIcon = icon
            end
            local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(style.atlas)
            local aspect = 1
            if atlas then
                icon:SetAtlas(style.atlas, false)
                if Finite(atlas.width) and atlas.width > 0 and Finite(atlas.height) and atlas.height > 0 then
                    aspect = atlas.width / atlas.height
                end
            else
                icon:SetTexture(style.fallback)
            end
            icon:SetSize(WORLD_QUEST_ICON_HEIGHT * aspect, WORLD_QUEST_ICON_HEIGHT)
            marker.number:SetPoint("LEFT", icon, "RIGHT", 1, 0)
            local font = marker.number:GetFont()
            if font then marker.number:SetFont(font, WORLD_QUEST_NUMBER_SIZE, "OUTLINE") end
            marker.number:SetTextColor(1, 0.82, 0.12, 1)
        else
            marker.number:SetPoint("CENTER", marker, "CENTER", 0, -1)
            marker.number:SetFontObject(GameFontNormalSmall)
            marker.number:SetTextColor(1, 1, 1, 1)
        end
        marker.texture:SetShown(not style)
        if marker.worldQuestIcon then marker.worldQuestIcon:SetShown(not not style) end
    end
    if style then
        marker.number:SetText(tostring(marker.index))
        local possible = style == WORLD_PICKUP and stop.possiblePickupCount == stop.pickupCount
        marker.worldQuestIcon:SetAlpha(possible and 0.65 or 1)
    end
end

local projectionMap, projectTrail
local function UpdateWorldMapRoute(pulse)
    local mapFrame = WorldMapFrame
    local mapID = mapFrame and mapFrame.IsShown and mapFrame:IsShown() and mapFrame.GetMapID and mapFrame:GetMapID()
    local canvas = mapID and mapFrame.GetCanvas and mapFrame:GetCanvas()
    if not canvas or canvas:GetWidth() <= 0 or canvas:GetHeight() <= 0 then
        projectionMap, projectTrail = nil, nil
        for _, marker in ipairs(worldMapMarkers) do marker:Hide() end
        for _, dot in ipairs(worldMapDots) do dot:Hide() end
        return
    end
    EnsureMarkers(worldMapMarkers, #route, canvas, 18)
    local zoom = canvas.GetScale and canvas:GetScale()
    if not Finite(zoom) or zoom <= 0 then zoom = mapFrame.GetCanvasScale and mapFrame:GetCanvasScale() end
    if not Finite(zoom) or zoom <= 0 then zoom = 1 end
    local markerScale = 1 / zoom
    if mapID ~= projectionMap then projectionMap, projectTrail = mapID, nil end
    local triedProjection
    local function TrailPoint(stop, x, y)
        if not Finite(x) or not Finite(y) then
            if not stop.continentID then return end
            if not projectTrail and not triedProjection then
                projectTrail, triedProjection = MakeTrailProjection(mapID), true
            end
            if not projectTrail then return end
            x, y = projectTrail(stop)
        end
        if Finite(x) and Finite(y) then return { x = x, y = y } end
    end
    local points = {}
    local trailLegs = routeEnabled and VisibleTrailLegs() or 0
    local player = trailLegs > 0 and PlayerPosition()
    if player then
        points[0] = TrailPoint(player, CoordinatesOnMap(player, mapID))
    end
    for index, stop in ipairs(route) do
        local marker = worldMapMarkers[index]
        if marker:GetParent() ~= canvas then marker:SetParent(canvas) end
        SetRouteMarker(marker, stop, index)
        local x, y = CoordinatesOnMap(stop, mapID)
        if index <= trailLegs then points[index] = TrailPoint(stop, x, y) end
        if routeEnabled and OnCanvas(x, y) then
            StyleWorldMapQuest(marker, stop)
            if marker.worldMapScale ~= markerScale then
                marker:SetScale(markerScale)
                marker.worldMapScale = markerScale
            end
            marker:ClearAllPoints()
            -- SetPoint offsets use the marker's scale, so cancel it to keep the pin on the trail endpoint.
            marker:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * x / markerScale,
                -canvas:GetHeight() * y / markerScale)
            marker:Show()
        else marker:Hide() end
    end
    local used = 0
    local function DrawLeg(a, b, color, sweep)
        if not routeEnabled or not a or not b then return end
        local x1, y1, x2, y2, clipped = ClipToMap(a, b)
        if not x1 then return end
        local width, height = canvas:GetWidth(), canvas:GetHeight()
        local count = 16
        if sweep or clipped then
            local dx, dy = (x2 - x1) * width, (y2 - y1) * height
            count = math.min(sweep and 12 or 16, math.floor(math.sqrt(dx * dx + dy * dy) / 6))
            if clipped then count = math.max(1, count) end
        end
        if count > 0 then
            used = PlaceTrail(worldMapDots, used, canvas,
                (x1 - 0.5) * width, (0.5 - y1) * height,
                (x2 - 0.5) * width, (0.5 - y2) * height, count, pulse, color)
        end
    end
    local previous = points[0]
    for index = 1, trailLegs do
        local stop, point = route[index], points[index]
        local color = Gathering.LegColor(index == 1 and returningFromGathering or route[index - 1], stop)
        local bends = terrainLegs[index]
        for _, bend in ipairs(bends or {}) do
            local nextPoint = TrailPoint(bend, CoordinatesOnMap(bend, mapID))
            DrawLeg(previous, nextPoint, color, true)
            previous = nextPoint
        end
        DrawLeg(previous, point, color, bends ~= nil)
        previous = point
        if stop.spawnPlan then
            for _, bend in ipairs(stop.spawnPlan.path) do
                local nextPoint = TrailPoint(bend, CoordinatesOnMap(bend, mapID))
                DrawLeg(previous, nextPoint, Gathering.LegColor(stop, stop), true)
                previous = nextPoint
            end
        end
    end
    for index = used + 1, #worldMapDots do worldMapDots[index]:Hide() end
end

local routeVisualUpdater = CreateFrame("Frame")
routeVisualUpdater:SetScript("OnUpdate", function(_, elapsed)
    markerElapsed = markerElapsed + elapsed
    if markerElapsed < 0.1 then return end
    markerElapsed = 0
    local pulse = GetTime() * 4
    UpdateMinimapRoute(pulse)
    UpdateWorldMapRoute(pulse)
end)
local function EnsureDB()
    if type(QuestLoomDB) ~= "table" then QuestLoomDB = {} end
    DB = QuestLoomDB
    if type(DB.skipped) ~= "table" then DB.skipped = {} end
    if type(DB.questGiverElevations) ~= "table" then DB.questGiverElevations = {} end
    if type(DB.gatheringSpawns) ~= "table" then DB.gatheringSpawns = {} end
    Gathering.SetRecordedSpawns(DB.gatheringSpawns)
    if type(DB.options) ~= "table" then DB.options = {} end
    if type(DB.options.preferGameWaypoints) ~= "table" then DB.options.preferGameWaypoints = {} end
    DB.options.routeTrailLegs = QuestLoomRouter.NormalizeTrailLegs(DB.options.routeTrailLegs)
    DB.options.gatheringEstimates = nil
    if DB.options.includeDungeonQuests == nil then DB.options.includeDungeonQuests = true end
    if not addon.QuestieLocations.DungeonLabel(DB.options.dungeonFocus) then DB.options.dungeonFocus = nil end
    if DB.options.minimapInterests == nil then DB.options.minimapInterests = true end
    if DB.options.gatheringPins == nil then DB.options.gatheringPins = true end
    if type(DB.options.gatheringTypes) ~= "table" then
        DB.options.gatheringTypes = { herb = true, ore = true, fish = true }
    end
    QuestLoomRouter.SetTerrain(Terrain)
    if Terrain then
        if type(DB.terrainPaths) ~= "table" then DB.terrainPaths = {} end
        if DB.options.terrainRouting == nil then DB.options.terrainRouting = true end
        if DB.options.terrainLearn == nil then DB.options.terrainLearn = true end
        Terrain.Init(DB.terrainPaths, DB.options, MapPosition)
    end
end

WorldPosition = function(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, continentID, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if not ok or not pos or not pos.GetXY then return nil end
    local wx, wy = pos:GetXY()
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return continentID, wx, wy
end

MapPosition = function(mapID, x, y)
    local continentID, wx, wy = WorldPosition(mapID, x, y)
    return { mapID = mapID, x = x, y = y, continentID = continentID, worldX = wx, worldY = wy }
end

PlayerPosition = function()
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return nil end
    local position = C_Map.GetPlayerMapPosition(mapID, "player")
    if not position then return nil end
    local x, y = position:GetXY()
    local player = MapPosition(mapID, x, y)
    player.elevation, player.elevationMap = addon.MinimapOverlay.UnitElevation("player")
    return player
end

-- The Forever client can expose native result structs as a table, while some
-- compatible clients return the same values as multiple Lua returns.
local function NextQuestWaypoint(questID, mapHint)
    local first, x, y = C_QuestLog.GetNextWaypoint(questID)
    if type(first) == "table" then
        local mapID = first.uiMapID or first.mapID
        x, y = first.x, first.y
        if type(mapID) == "number" and type(x) == "number" and type(y) == "number" then
            return mapID, x, y
        end
    elseif type(first) == "number" and type(x) == "number" and type(y) == "number" then
        return first, x, y
    end

    -- Some local quest POIs only resolve when asked against the current map.
    if mapHint and C_QuestLog.GetNextWaypointForMap then
        local ok, mapX, mapY = pcall(C_QuestLog.GetNextWaypointForMap, questID, mapHint)
        if ok then
            if type(mapX) == "table" then mapY, mapX = mapX.y, mapX.x end
            if type(mapX) == "number" and type(mapY) == "number" then
                return mapHint, mapX, mapY
            end
        end
    end
    return nil
end

local function GetQuestPOIs(mapID)
    if not mapID or not C_QuestLog.GetQuestsOnMap then return {} end
    -- The open world map owns the shared POI context. Don't switch it to the
    -- player's zone while Blizzard and other addons are drawing a viewed zone.
    local worldMap = WorldMapFrame
    local mapOpen = worldMap and worldMap.IsShown and worldMap:IsShown()
    if not mapOpen and C_QuestLog.SetMapForQuestPOIs then
        local current
        if C_QuestLog.GetMapForQuestPOIs then
            local ok, value = pcall(C_QuestLog.GetMapForQuestPOIs)
            if ok and (not issecretvalue or not issecretvalue(value)) then current = value end
        end
        if current ~= mapID then pcall(C_QuestLog.SetMapForQuestPOIs, mapID) end
    end
    local ok, pois = pcall(C_QuestLog.GetQuestsOnMap, mapID)
    if ok and type(pois) == "table" then return pois end
    return {}
end

local function IsDungeonQuest(info)
    local marked, legacy, title = info.isDungeonQuest, info.isDungeon, info.title
    if ((not issecretvalue or not issecretvalue(marked)) and marked == true)
        or ((not issecretvalue or not issecretvalue(legacy)) and legacy == true) then return true end
    if (not issecretvalue or not issecretvalue(title)) and type(title) == "string"
        and title:lower():match("%(dungeon%)%s*$") then return true end
    if C_QuestLog.GetQuestTagInfo and info.questID then
        local ok, tag, tagName = pcall(C_QuestLog.GetQuestTagInfo, info.questID)
        if ok and (not issecretvalue or not issecretvalue(tag)) then
            local dungeonTag = Enum and Enum.QuestTag and Enum.QuestTag.Dungeon
            if type(tag) == "table" then
                local name = tag.tagName or tag.name or ""
                local tagID = tag.tagID
                if (dungeonTag and (not issecretvalue or not issecretvalue(tagID)) and tagID == dungeonTag)
                    or ((not issecretvalue or not issecretvalue(name)) and tostring(name):lower() == "dungeon") then
                    return true
                end
            elseif (dungeonTag and tag == dungeonTag)
                or ((not issecretvalue or not issecretvalue(tagName)) and tostring(tagName or tag):lower() == "dungeon") then
                return true
            end
        end
    end
    return false
end

addon.IsDungeonQuest = IsDungeonQuest

local function MakeQuestStop(mapID, x, y, questID, title, action)
    local stop = MapPosition(mapID, x, y)
    local mapInfo = C_Map.GetMapInfo(mapID)
    if (issecretvalue and issecretvalue(title)) or type(title) ~= "string" then
        title = "Quest " .. questID
    end
    local prefix = action == "turnIn" and "Turn in: " or action == "pickup" and "Pick up: "
        or action == "possiblePickup" and "Possible pickup: " or ""
    stop.questID, stop.title, stop.label = questID, title, prefix .. title
    stop.kind = action or "objective"
    stop.mapName = mapInfo and mapInfo.name or "Unknown zone"
    stop.turnInCount = action == "turnIn" and 1 or 0
    stop.pickupCount = (action == "pickup" or action == "possiblePickup") and 1 or 0
    stop.possiblePickupCount = action == "possiblePickup" and 1 or 0
    return stop
end

local function IsQuestID(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number" and value > 0
end

local function IsWaypoint(mapID, x, y)
    return type(mapID) == "number" and mapID > 0 and type(x) == "number" and type(y) == "number"
        and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (x ~= 0 or y ~= 0)
end

local function ObserveQuestGiver(event)
    local giver = UnitGUID("npc")
    if (issecretvalue and issecretvalue(giver)) or not giver then return false end
    local position = PlayerPosition()
    if not position then return false end

    local offers, activeQuests = {}, {}
    if event == "GOSSIP_SHOW" or event == "GOSSIP_OPTIONS_REFRESHED" then
        if not (C_GossipInfo and C_GossipInfo.GetAvailableQuests) then return false end
        offers = C_GossipInfo.GetAvailableQuests()
        activeQuests = C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests()
    elseif event == "QUEST_GREETING" then
        if not (GetNumAvailableQuests and GetAvailableQuestInfo and GetAvailableTitle) then return false end
        for index = 1, GetNumAvailableQuests() do
            local _, _, repeatable, _, questID = GetAvailableQuestInfo(index)
            offers[#offers + 1] = { questID = questID, title = GetAvailableTitle(index), repeatable = repeatable }
        end
        if GetNumActiveQuests and GetActiveTitle and GetActiveQuestID then
            for index = 1, GetNumActiveQuests() do
                local _, isComplete = GetActiveTitle(index)
                activeQuests[#activeQuests + 1] = { questID = GetActiveQuestID(index), isComplete = isComplete }
            end
        end
    elseif event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
        local id = GetQuestID and GetQuestID()
        if IsQuestID(id) then
            local complete = event == "QUEST_COMPLETE" or C_QuestLog.IsComplete(id)
            if (not issecretvalue or not issecretvalue(complete)) and complete then
                activeQuests[1] = { questID = id, isComplete = true }
            end
        end
    elseif GetQuestID and GetTitleText then
        offers[1] = { questID = GetQuestID(), title = GetTitleText() }
    end

    local key = addon.QuestieLocations.GiverKey(giver)
    local overlay = addon.MinimapOverlay
    position.giverKey = key
    local npcHeight, npcMap = overlay.UnitElevation("npc")
    overlay.RememberGiver(DB.questGiverElevations, key, position, npcHeight, npcMap)
    local changed = false
    if event == "GOSSIP_SHOW" or event == "GOSSIP_OPTIONS_REFRESHED" or event == "QUEST_GREETING" then
        if addon.QuestieLocations.ObserveGiver(giver, GetTime() + OFFER_LIFETIME) then changed = true end
        for questID, offer in pairs(questOffers) do
            if offer.giver == giver then questOffers[questID], changed = nil, true end
        end
    end
    for _, quest in ipairs(offers or {}) do
        local id = quest.questID
        if IsQuestID(id) and not quest.repeatable then
            local stop = MakeQuestStop(position.mapID, position.x, position.y, id, quest.title, "pickup")
            stop.giver = giver
            addon.QuestieLocations.DescribePickup(stop, key)
            local giverName = not stop.pickupGiverName and UnitName and UnitName("npc")
            if (not issecretvalue or not issecretvalue(giverName)) and type(giverName) == "string" then
                stop.pickupGiverName = giverName
            end
            overlay.ApplyGiverElevation(stop, DB.questGiverElevations, key)
            stop.expiresAt = GetTime() + OFFER_LIFETIME
            questOffers[id], changed = stop, true
        end
    end
    -- The player's position while talking to the giver is an approximation of the turn-in spot.
    for _, quest in ipairs(activeQuests or {}) do
        if quest.isComplete and IsQuestID(quest.questID) then
            knownTurnIns[quest.questID], changed = position, true
        end
    end
    return changed
end

local function GetQuestStops(start)
    addon.QuestieLocations.BeginRequiredItemPass()
    local currentMapID = start.mapID
    local xpRoute = DB.options.partyQuestSort == "xp"
    local smartRoute = DB.options.partyQuestSort == "route" or xpRoute
    local focus = DB.options.dungeonFocus
    local stops, entryCount, questCount = {}, C_QuestLog.GetNumQuestLogEntries()
    if type(entryCount) == "table" then
        questCount = entryCount.numQuests
        entryCount = entryCount.numShownEntries or questCount
    end
    entryCount = tonumber(entryCount) or 0
    local mapPOIs = {}
    for _, poi in ipairs(GetQuestPOIs(currentMapID)) do
        if poi.questID and IsWaypoint(currentMapID, poi.x, poi.y) then
            mapPOIs[poi.questID] = poi
        end
    end
    local rows, seen, header = {}, {}, nil
    for index = 1, entryCount do
        local info = C_QuestLog.GetInfo(index)
        if info and info.isHeader then
            header = info.title
        elseif info and IsQuestID(info.questID) and (not focus or not info.isHidden) then
            rows[#rows + 1] = { info = info, index = index, header = header }
            seen[info.questID] = true
        end
    end
    if focus and addon.QuestItems and addon.QuestItems.GetActiveQuests then
        for id, entry in pairs(addon.QuestItems.GetActiveQuests() or {}) do
            if not seen[id] then
                local info = entry.index and C_QuestLog.GetInfo(entry.index)
                if not info or info.questID ~= id or not info.isHidden then
                    rows[#rows + 1] = { info = { questID = id, title = entry.title },
                        index = entry.index or math.huge, header = entry.header }
                end
            end
        end
    end
    for _, row in ipairs(rows) do
        local info = row.info
        local questID = info and info.questID
        local poi = questID and mapPOIs[questID]
        if IsQuestID(questID) and not DB.skipped[questID] and (focus
            and addon.QuestieLocations.MatchesDungeon(focus, questID, row.header, poi and currentMapID)
            or not focus and (DB.options.includeDungeonQuests or not IsDungeonQuest(info))) then
            local completed = C_QuestLog.IsComplete(questID)
            if issecretvalue and issecretvalue(completed) then completed = false end
            local xpGroup
            if (smartRoute or DB.options.completionist) and not completed then
                local groupSize = info.suggestedGroup
                xpGroup = focus ~= nil or IsDungeonQuest(info) or ((not issecretvalue or not issecretvalue(groupSize))
                    and type(groupSize) == "number" and groupSize > 1)
            end
            local objectives
            if not completed and smartRoute then
                objectives = addon.QuestieLocations.GetObjectives(questID, currentMapID, not xpGroup)
            end
            local mapID, x, y
            local observed = completed and knownTurnIns[questID]
            if completed then mapID, x, y = NextQuestWaypoint(questID, currentMapID) end
            if not IsWaypoint(mapID, x, y) and poi then
                -- GetQuestsOnMap returns coordinates for the map we requested.
                mapID, x, y = currentMapID, poi.x, poi.y
            elseif not mapID and not completed then
                mapID, x, y = NextQuestWaypoint(questID, currentMapID)
            end
            local native = IsWaypoint(mapID, x, y) and MapPosition(mapID, x, y) or nil
            local preferGame = native and DB.options.preferGameWaypoints[questID]
            local fieldStep = not completed and addon.QuestieLocations.RequiredItemStep(questID, currentMapID)
            local source = native and "Game quest marker"
            if observed and not preferGame then
                mapID, x, y = observed.mapID, observed.x, observed.y
                source = "Game-confirmed turn-in · observed position"
            else
                observed = nil
            end
            local fromQuestieDB
            local targetLabel, spawnPlan, xpTurnIn, turnInLocation
            if not IsWaypoint(mapID, x, y) and completed then
                local location = addon.QuestieLocations.FindTurnIn(questID, start, MapPosition)
                if location then
                    mapID, x, y = location.mapID, location.x, location.y
                    fromQuestieDB = true
                    source = "QuestieDB · recorded quest giver"
                    turnInLocation = location
                end
            elseif fieldStep and not preferGame then
                mapID, x, y, targetLabel = fieldStep.mapID, fieldStep.x, fieldStep.y, fieldStep.target
                source = "Known quest interaction · fixed object"
            elseif smartRoute and objectives and #objectives > 0 then
                if xpRoute and not xpGroup then
                    local turnIn = knownTurnIns[questID] or addon.QuestieLocations.FindTurnIn(questID, native or start, MapPosition)
                    if turnIn then xpTurnIn = MapPosition(turnIn.mapID, turnIn.x, turnIn.y) end
                end
                if not xpGroup and not preferGame then
                    spawnPlan = addon.QuestieLocations.SpawnPlan(objectives, start, native, xpTurnIn, MapPosition,
                        xpRoute and QuestLoomRouter.RewardXP(questID) or nil)
                end
                local target = not preferGame and not spawnPlan and not (xpGroup and native)
                    and addon.QuestieLocations.PreferredMob(objectives, start, native, MapPosition)
                if spawnPlan then
                    local entry = spawnPlan.entry
                    mapID, x, y, targetLabel = entry.mapID, entry.x, entry.y, spawnPlan.label
                    source = "QuestieDB · modeled sweep of historical sightings"
                elseif target then
                    mapID, x, y = target.mapID, target.x, target.y
                    targetLabel = target.mob.label
                    source = "QuestieDB · historical mob sighting"
                end
            end
            if IsWaypoint(mapID, x, y) then
                local stop = MakeQuestStop(mapID, x, y, questID, info.title, completed and "turnIn")
                if DB.options.completionist and not completed then
                    local _, started = QuestLoomRouter.ObjectiveWork(questID)
                    stop.completionStarted = started == true
                end
                if fieldStep and not preferGame then
                    stop.fieldStep, stop.label = fieldStep, fieldStep.label
                end
                stop.logIndex = row.index
                stop.fromQuestieDB = fromQuestieDB
                stop.targetLabel = targetLabel
                stop.spawnPlan = spawnPlan
                stop.xpGroup = xpGroup
                stop.locationSource, stop.nativePosition = source, native
                stop.preferGame = preferGame
                if completed then
                    local locations = addon.QuestieLocations
                    local key = (observed and observed.giverKey) or (turnInLocation and turnInLocation.giver)
                        or locations.KnownTurnInGiver(questID, mapID)
                    if not key and next(DB.questGiverElevations) then
                        local giver = locations.FindTurnIn(questID, stop, MapPosition)
                        if giver and giver.mapID == mapID
                            and QuestLoomRouter.Distance(stop, MapPosition(mapID, giver.x, giver.y)) <= 24 then
                            key = giver.giver
                        end
                    end
                    if observed then
                        stop.elevation, stop.elevationMap = observed.elevation, observed.elevationMap
                        stop.elevationEstimated = true
                    end
                    locations.DescribeGiverFloor(stop, key)
                    addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, key)
                end
                if xpRoute and not completed then
                    stop.xpTurnIn = xpTurnIn
                    if not xpGroup and not xpTurnIn then
                        local turnIn = knownTurnIns[questID]
                            or addon.QuestieLocations.FindTurnIn(questID, stop, MapPosition)
                        if turnIn then stop.xpTurnIn = MapPosition(turnIn.mapID, turnIn.x, turnIn.y) end
                    end
                end
                stops[#stops + 1] = stop
            end
        end
    end
    return stops, questCount
end

local function AppendQuests(group, other)
    for index, id in ipairs(other.questIDs) do
        group.questIDs[#group.questIDs + 1] = id
        group.questNames[#group.questNames + 1] = other.questNames[index]
    end
    group.turnInCount = group.turnInCount + other.turnInCount
    group.completionStarted = group.completionStarted or other.completionStarted
    if DB.options.completionist then group.xpGroup = group.xpGroup or other.xpGroup end
    group.completionHub = group.completionHub or other.completionHub
    group.completionBeforeHub = group.completionBeforeHub or other.completionBeforeHub
    group.pickupCount = group.pickupCount + other.pickupCount
    group.possiblePickupCount = group.possiblePickupCount + other.possiblePickupCount
    if other.pickups then
        group.pickups = group.pickups or {}
        for _, pickup in ipairs(other.pickups) do group.pickups[#group.pickups + 1] = pickup end
    end
end

local function MergeNearbyStops(stops, keepOrder)
    local merged = {}
    for _, stop in ipairs(stops) do
        local group = {}
        for key, value in pairs(stop) do group[key] = value end
        group.questIDs = { stop.questID }
        group.questNames = { stop.fieldStep and (stop.label .. " · " .. stop.targetLabel .. " (" .. stop.title .. ")")
            or stop.targetLabel and (stop.label .. " · " .. stop.targetLabel) or stop.label }
        if stop.pickupCount > 0 then group.pickups = { stop } end

        local foundIndex
        -- In a fixed sort, merging across an intervening stop would change the order.
        local firstGroup = keepOrder and math.max(1, #merged) or 1
        for index = firstGroup, #merged do
            local candidate = merged[index]
            -- Interacting with one quest giver does not finish a visit to another across town.
            local radius = (candidate.targetLabel or stop.targetLabel
                or candidate.turnInCount + candidate.pickupCount + stop.turnInCount + stop.pickupCount > 0)
                and INTERACTION_RADIUS or 45
            local differentGivers = candidate.pickupGiver and stop.pickupGiver
                and candidate.pickupGiver ~= stop.pickupGiver
            local distance = QuestLoomRouter.Distance(candidate, stop)
            if not differentGivers and not candidate.spawnPlan and not stop.spawnPlan
                and distance <= ((candidate.preferGame or stop.preferGame) and 1 or radius)
                and not addon.MinimapOverlay.DifferentFloors(candidate, stop)
                and not (Terrain and Terrain.Blocks(candidate, stop)) then foundIndex = index break end
        end
        local found = foundIndex and merged[foundIndex]
        if not found then
            merged[#merged + 1] = group
        elseif not keepOrder and found.turnInCount == 0 and group.turnInCount > 0 then
            AppendQuests(group, found)
            merged[foundIndex] = group
        else
            AppendQuests(found, group)
        end
    end
    return merged
end

local function CanPickUp(id)
    return not skippedPickups[id] and not DB.skipped[id] and not C_QuestLog.IsOnQuest(id)
        and not C_QuestLog.IsQuestFlaggedCompleted(id)
end

local function GetPickupCandidates(start)
    local now = GetTime()
    local pickups = {}
    local focus = DB.options.dungeonFocus
    for id, offer in pairs(questOffers) do
        if offer.expiresAt <= now then
            questOffers[id] = nil
        elseif CanPickUp(id) and (focus and addon.QuestieLocations.MatchesDungeon(focus, id)
            or not focus and (DB.options.includeDungeonQuests or not IsDungeonQuest(offer))) then
            pickups[#pickups + 1] = offer
            nextPickupExpiry = math.min(nextPickupExpiry, offer.expiresAt)
        end
    end
    local possible = addon.QuestieLocations.GetPickups(start, function(id)
        return not questOffers[id] and CanPickUp(id) and addon.QuestieLocations.MatchesDungeon(focus, id)
    end, QueueRebuild)
    for _, pickup in ipairs(possible) do
        if focus or DB.options.includeDungeonQuests or not IsDungeonQuest({ questID = pickup.id,
            title = pickup.title, isDungeonQuest = pickup.isDungeonQuest }) then
            local point = pickup.point
            local stop = MakeQuestStop(point.mapID, point.x, point.y, pickup.id, pickup.title, "possiblePickup")
            addon.QuestieLocations.DescribePickup(stop, point.giver)
            addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, point.giver)
            pickups[#pickups + 1] = stop
        end
    end
    table.sort(pickups, function(a, b)
        if a.possiblePickupCount ~= b.possiblePickupCount then return a.possiblePickupCount < b.possiblePickupCount end
        return a.questID < b.questID
    end)
    return pickups
end

local function CompletionHandIns()
    if #routeCandidates < 2 then return end
    local maps = {}
    for _, stop in ipairs(routeCandidates) do
        if stop.turnInCount > 0 and stop.continentID and stop.worldX and stop.worldY then
            local stops = maps[stop.mapID] or {}
            stops[#stops + 1], maps[stop.mapID] = stop, stops
        end
    end
    if next(maps) then return maps end
end

local function MarkCompletionHubs(handIns)
    local locations, counts = addon.QuestieLocations, {}
    local function Record(id, offer, confirmed)
        if not offer.continentID or not offer.worldX or not offer.worldY then return end
        for _, stop in ipairs(handIns[offer.mapID] or {}) do
            if stop.continentID == offer.continentID and QuestLoomRouter.Distance(stop, offer) <= 125 then
                local count = counts[stop] or { seen = {}, confirmed = 0, possible = 0 }
                counts[stop] = count
                if not count.seen[id] then
                    count.seen[id] = true
                    local key = confirmed and "confirmed" or "possible"
                    count[key] = count[key] + 1
                end
            end
        end
    end
    for _, pickup in ipairs(pickupCandidates) do
        if pickup.kind == "pickup" then Record(pickup.questID, pickup, true) end
    end
    local focus = DB.options.dungeonFocus
    local function CanCount(id, dungeon)
        return not questOffers[id] and CanPickUp(id) and locations.MatchesDungeon(focus, id)
            and (focus or DB.options.includeDungeonQuests or not dungeon)
    end
    for mapID in pairs(handIns) do
        locations.VisitPickupPoints(mapID, CanCount, QueueRebuild, function(id, point)
            Record(id, MapPosition(point.mapID, point.x, point.y), false)
        end)
    end
    for stop, count in pairs(counts) do
        if count.confirmed + count.possible >= 2 then
            stop.completionHub = { confirmed = count.confirmed, possible = count.possible, title = stop.title }
        end
    end
end

local function GetSmartRoute(start, completing)
    local active = MergeNearbyStops(routeCandidates)
    if completing then return QuestLoomRouter.OrderForCompletion(active, start, "route") end
    if not hasQuestRoom then return QuestLoomRouter.Optimize(active, start) end
    local detours = {}
    for _, pickup in ipairs(MergeNearbyStops(pickupCandidates)) do
        local nearest, bestDistance = nil, INTERACTION_RADIUS
        for _, stop in ipairs(active) do
            local distance = QuestLoomRouter.Distance(stop, pickup)
            if distance <= bestDistance and not addon.MinimapOverlay.DifferentFloors(stop, pickup)
                and not (Terrain and Terrain.Blocks(stop, pickup)) then
                nearest, bestDistance = stop, distance
            end
        end
        if nearest then
            AppendQuests(nearest, pickup)
        else
            detours[#detours + 1] = pickup
        end
    end

    local ordered = QuestLoomRouter.Optimize(active, start)
    QuestLoomRouter.AddPickups(ordered, detours, start)
    return ordered
end

local function WorldDistanceSq(player, stop)
    if player and stop and stop.continentID and player.continentID == stop.continentID
        and stop.worldX and stop.worldY and player.worldX and player.worldY then
        local dx, dy = player.worldX - stop.worldX, player.worldY - stop.worldY
        return dx * dx + dy * dy
    end
end

local function UpdateDisplay(player)
    player = player or PlayerPosition()
    local stop = route[1]
    local distanceSq = stop and WorldDistanceSq(player, stop)
    local distance = distanceSq and math.sqrt(distanceSq)
    terrainLegs = {}
    if Terrain then
        local previous = player
        for index, entry in ipairs(route) do
            entry.terrainHint = nil
            if DB.options.terrainRouting and previous then
                local plan = Terrain.Plan(previous, entry)
                if plan then
                    terrainLegs[index], entry.terrainHint = plan.path, plan.source
                    if index == 1 then distance = plan.yards end
                else
                    entry.terrainHint = Terrain.Blocks(previous, entry) and "Direct estimate · crosses the mapped river"
                        or "Direct-line travel estimate"
                end
            end
            previous = QuestLoomRouter.Exit(entry)
        end
    end
    local waypointDistances, routedDistances = {}, {}
    if player then
        for _, waypoint in ipairs(routeCandidates) do
            waypointDistances[waypoint.questID] = WorldDistanceSq(player, waypoint)
        end
        for _, waypoint in ipairs(route) do
            local routedDistance = WorldDistanceSq(player, waypoint)
            for _, id in ipairs(waypoint.questIDs) do routedDistances[id] = routedDistance end
            for _, pickup in ipairs(waypoint.pickups or {}) do
                waypointDistances[pickup.questID] = routedDistance
            end
        end
    end
    if XPMonitor then XPMonitor.SetTarget(stop, DB.options.partyQuestSort) end
    addon.Tracker.SetRouteState(routeEnabled, route, distance, routePriorities, waypointDistances, routedDistances)
end

local function RefreshRouteIndex()
    routedQuests, routedGathering = {}, {}
    for _, stop in ipairs(route) do
        for _, id in ipairs(stop.questIDs) do routedQuests[id] = true end
        if stop.nodeKey then routedGathering[stop.nodeKey] = true end
    end
end

local function FindRoutedQuest(id)
    for index, stop in ipairs(route) do
        for _, member in ipairs(stop.questIDs) do
            if id == member then
                for _, pickup in ipairs(stop.pickups or {}) do
                    if pickup.questID == id then return stop, index, pickup end
                end
                return stop, index
            end
        end
    end
end

local function FindQuestCandidate(id)
    for _, stop in ipairs(routeCandidates) do
        if stop.questID == id then return stop end
    end
end

local function QuestAction(id, stop, pickup)
    if pickup then return "pickup" end
    local candidate = FindQuestCandidate(id)
    return (candidate or stop).kind
end

local function PrioritizeManualStop()
    if not manualNext then return end
    local stop, index, pickup = FindRoutedQuest(manualNext.id)
    if not stop or QuestAction(manualNext.id, stop, pickup) ~= manualNext.action then
        manualNext = nil
        return
    end
    stop.manualNext, stop.manualQuestID = true, manualNext.id
    if index ~= 1 then table.insert(route, 1, table.remove(route, index)) end
    for _, entry in ipairs(route) do entry.xpBatch, entry.xpQuick = nil, nil end
end

local function ApplyRouteOrder(start)
    if Terrain then Terrain.BeginPass() end
    lastSortRefresh = GetTime()
    routePriorities = {}
    returningFromGathering = nil
    local sort = DB.options.partyQuestSort
    local completing = DB.options.completionist == true and #routeCandidates > 0
    if not start then
        route = {}
    elseif sort == "route" then
        route = GetSmartRoute(start, completing)
    elseif #routeCandidates == 0 then
        route = {}
    else
        local ordered = {}
        local counts = sort == "teammates" and addon.PartyProgress.SharedCounts(routeCandidates)
        for index, stop in ipairs(routeCandidates) do
            if sort == "distance" then
                stop.distanceSq = addon.PartyProgress.QuestDistanceSq(stop.questID) or WorldDistanceSq(start, stop)
                routePriorities[stop.questID] = { distanceSq = stop.distanceSq }
            elseif sort == "xp" then
                stop.estimate = QuestLoomRouter.EstimateXP(stop.questID, start, stop, stop.xpTurnIn,
                    stop.kind == "turnIn", stop.xpGroup)
                routePriorities[stop.questID] = { estimate = stop.estimate }
            elseif counts then
                stop.sharedCount = counts[stop.questID]
                routePriorities[stop.questID] = { sharedCount = stop.sharedCount }
            end
            ordered[index] = stop
        end
        if completing then
            ordered = QuestLoomRouter.OrderForCompletion(ordered, start, sort)
        else
            table.sort(ordered, function(a, b) return QuestLoomRouter.QuestLess(a, b, sort) end)
        end
        local batch, quick
        if sort == "xp" and not completing and not DB.options.dungeonFocus then
            ordered, batch, quick = QuestLoomRouter.PlanXPHub(ordered, start, function(ready)
                return addon.QuestieLocations.QuickHubPickups(ready, pickupCandidates, MapPosition, CanPickUp, QueueRebuild)
            end)
        end
        route = MergeNearbyStops(ordered, true)
        if quick and route[1] then route[1].xpQuick = quick end
        if batch then
            for _, stop in ipairs(route) do
                for _, questID in ipairs(stop.questIDs) do
                    if batch.members[questID] then stop.xpBatch = batch break end
                end
            end
        end
    end
    if start and not completing and sort == "xp" and #pickupCandidates > 0 then
        QuestLoomRouter.AddXPPickup(route, MergeNearbyStops(pickupCandidates), start, questSlots,
            addon.QuestieLocations.PickupTargetMatcher(route))
    end
    PrioritizeManualStop()
    if start and not completing and not DB.options.dungeonFocus and DB.options.gatheringDetours and #route > 0 then
        local nodes = Gathering.GetNodes(start.mapID, DB.options, MapPosition)
        route = Gathering.AddDetours(route, nodes, start, visitedGathering, lastSortRefresh,
            route[1].manualNext or (sort == "xp" and route[1].pickupCount > 0))
    end
    RefreshRouteIndex()
    UpdateDisplay(start)
end

local function Rebuild()
    if not routeEnabled then UpdateDisplay() return end
    local start = PlayerPosition()
    if Terrain then Terrain.BeginPass() end
    terrainDirty = false
    routeCandidates, hasQuestRoom, questSlots = {}, true, math.huge
    pickupCandidates, minimapInterests, nextPickupExpiry = {}, {}, math.huge
    addon.QuestieLocations.BeginPickupPass()
    pickupOrigin = start
    if start then
        local count
        routeCandidates, count = GetQuestStops(start)
        local capacity = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
        if (not issecretvalue or not (issecretvalue(count) or issecretvalue(capacity)))
            and type(count) == "number" and type(capacity) == "number" and capacity > 0 then
            questSlots = math.max(0, capacity - count)
            hasQuestRoom = questSlots > 0
        end
        local sort = DB.options.partyQuestSort
        local handIns = DB.options.completionist and CompletionHandIns()
        local allowPickupStops = not DB.options.completionist or #routeCandidates == 0
        if handIns or DB.options.minimapInterests
            or (allowPickupStops and hasQuestRoom and (sort == "route" or sort == "xp")) then
            pickupCandidates = GetPickupCandidates(start)
        end
        if handIns then MarkCompletionHubs(handIns) end
        if DB.options.minimapInterests then
            for _, stop in ipairs(routeCandidates) do
                if stop.kind == "turnIn" then minimapInterests[#minimapInterests + 1] = stop end
            end
            for _, stop in ipairs(pickupCandidates) do minimapInterests[#minimapInterests + 1] = stop end
        end
    end
    ApplyRouteOrder(start)
end

local function AdvanceGathering(expires, player)
    local stop = route[1]
    visitedGathering[stop.nodeKey] = expires
    returningFromGathering = player and stop or nil
    local remaining = {}
    for index = 2, #route do remaining[#remaining + 1] = route[index] end
    route = remaining
    RefreshRouteIndex()
    UpdateDisplay(player)
end

local function UpdateRouteTick()
    if XPMonitor then XPMonitor.Tick() end
    local sort = DB.options.partyQuestSort
    local now = GetTime()
    local stop = route[1]
    local player
    if Terrain and DB.options.terrainRouting and DB.options.terrainLearn then
        player = PlayerPosition()
        if Terrain.Sample(player, now, Terrain.CanRecord(player)) then terrainDirty = true end
    end
    if stop and stop.nodeKey and (not IsFlying or not IsFlying()) and (not UnitOnTaxi or not UnitOnTaxi("player")) then
        player = player or PlayerPosition()
        local distanceSq = WorldDistanceSq(player, stop)
        if distanceSq and distanceSq <= Gathering.ArrivalDistance ^ 2
            and not (Terrain and Terrain.Blocks(player, stop)) then
            AdvanceGathering(now + Gathering.RevisitDelay, player)
            return
        end
    end
    if terrainDirty and now - lastSortRefresh >= 5 then
        QueueRebuild()
        return
    end
    if stop and stop.spawnPlan and pickupOrigin and now - lastSortRefresh >= 3 then
        player = player or PlayerPosition()
        if player and QuestLoomRouter.Distance(pickupOrigin, player) > 130 then
            QueueRebuild()
            return
        end
    end
    if now >= nextPickupExpiry then
        QueueRebuild()
    elseif sort == "route" then
        player = player or PlayerPosition()
        local nearby = not manualNext and player and QuestLoomRouter.FindNearbyTurnIn(route, player)
        if nearby and nearby ~= route[1] then
            ApplyRouteOrder(player)
            return
        end
        if player and #routeCandidates == 0 and hasQuestRoom and now - lastSortRefresh >= 5
            and (not pickupOrigin or QuestLoomRouter.Distance(pickupOrigin, player) >= 100) then
            QueueRebuild()
        end
        UpdateDisplay(player)
    elseif (sort == "distance" or sort == "teammates" or sort == "xp") and now - lastSortRefresh >= 3 then
        player = player or PlayerPosition()
        if sort == "xp" and hasQuestRoom and player
            and (not pickupOrigin or QuestLoomRouter.Distance(pickupOrigin, player) >= 100) then
            QueueRebuild()
        else
            ApplyRouteOrder(player)
        end
    else
        UpdateDisplay()
    end
end

QueueRebuild = function()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.4, function()
        refreshQueued = false
        Rebuild()
    end)
end

local function StartRoute()
    DB.options.routePaused = nil
    routeEnabled = true
    if XPMonitor then XPMonitor.SetRouteEnabled(true) end
    QueueRebuild()
    UpdateDisplay()
    if not ticker then
        ticker = C_Timer.NewTicker(1, UpdateRouteTick)
    end
end

local function StopRoute()
    DB.options.routePaused = true
    routeEnabled = false
    if XPMonitor then XPMonitor.SetRouteEnabled(false) end
    route = {}
    manualNext = nil
    routeCandidates, routePriorities = {}, {}
    pickupCandidates, minimapInterests, routedQuests = {}, {}, {}
    routedGathering, returningFromGathering = {}, nil
    if Terrain then Terrain.ResetSample() end
    if ticker then ticker:Cancel() ticker = nil end
    UpdateDisplay()
end

local function SkipCurrentStop()
    if not route[1] then return end
    if route[1].nodeKey then
        AdvanceGathering(math.huge)
        return
    end
    if route[1].manualNext then manualNext = nil end
    for _, questID in ipairs(route[1].questIDs) do
        if C_QuestLog.IsOnQuest(questID) then
            DB.skipped[questID] = true
        else
            skippedPickups[questID] = true
        end
    end
    QueueRebuild()
end

local function RebuildResettingSkips()
    DB.skipped, skippedPickups = {}, {}
    visitedGathering = {}
    StartRoute()
end

local function DescribePosition(position)
    if not position then return "Location unavailable" end
    local map = C_Map.GetMapInfo(position.mapID)
    return string.format("%s · %.1f, %.1f", map and map.name or "Unknown map",
        position.x * 100, position.y * 100)
end

local function InspectQuest(id)
    if not IsQuestID(id) then return end
    local stop, index, pickup = FindRoutedQuest(id)
    local candidate = FindQuestCandidate(id)
    local chosen = pickup or candidate
    local native = candidate and candidate.nativePosition
    local details = { canPrefer = native ~= nil, prefer = DB.options.preferGameWaypoints[id] == true,
        canMakeNext = index ~= nil, manual = manualNext and manualNext.id == id,
        prerequisites = addon.QuestieLocations.KnownPrerequisites(id), alternatives = {} }
    if stop then
        details.target = (chosen and (chosen.targetLabel or chosen.pickupGiverName or chosen.label) or stop.label)
        details.location = DescribePosition(stop)
        details.source = (pickup and (pickup.kind == "pickup" and "Game-confirmed offer · observed position"
            or "QuestieDB · unconfirmed offer")) or (candidate and candidate.locationSource)
        if chosen and (stop.x ~= chosen.x or stop.y ~= chosen.y or stop.mapID ~= chosen.mapID) then
            details.source = "Shared route stop · " .. (stop.locationSource or "nearby quest location")
        end
        details.reason = index == 1 and QuestLoomRouter.StopReason(stop, DB.options.partyQuestSort, DB.options.completionist)
            or ("Route stop #" .. index)
        if details.prefer and native then
            details.selection = "Your game-marker preference is active."
        elseif candidate and candidate.fieldStep then
            details.selection = "The quest needs this interaction before its kill objective."
        elseif candidate and candidate.spawnPlan then
            details.selection = "Estimated travel, combat and drops favored this sweep."
        elseif candidate and candidate.targetLabel then
            details.selection = "Preferred a nearby eligible target with a lower mob level."
        elseif candidate and native and candidate.locationSource == "Game quest marker" then
            details.selection = "The game supplied a usable quest waypoint."
        end
    end
    if native and (not stop or QuestLoomRouter.Distance(native, stop) > 8) then
        details.alternatives[#details.alternatives + 1] = "Game marker · " .. DescribePosition(native)
    end
    local player = stop and candidate and candidate.kind == "objective" and PlayerPosition()
    if player then
        local nearest, nearestDistance
        for _, point in ipairs(addon.QuestieLocations.GetObjectives(id, player.mapID, false)) do
            if point.routeEligible and point.mob then
                local location = MapPosition(point.mapID, point.x, point.y)
                if QuestLoomRouter.Distance(stop, location) > 40
                    and (not native or QuestLoomRouter.Distance(native, location) > 40) then
                    local distance = QuestLoomRouter.Distance(player, location)
                    if distance < (nearestDistance or 1000) then
                        nearest, nearestDistance = point, distance
                    end
                end
            end
        end
        if nearest then
            details.alternatives[#details.alternatives + 1] = nearest.mob.label .. " · " .. DescribePosition(nearest)
                .. " (historical QuestieDB sighting, not live)"
        end
    end
    return details
end

local function PrintHelp()
    print("QuestLoom: /ql show, /ql hide, /ql start, /ql stop, /ql rebuild, /ql next, /ql party, /ql share [all], /ql items, /ql review, /ql tracker [on|off], /ql xp reset, /ql reset-skips, /ql debug")
end

local function DescribeTable(value)
    if type(value) ~= "table" then return tostring(value) end
    local fields = {}
    for key, item in pairs(value) do
        fields[#fields + 1] = tostring(key) .. "=" .. tostring(item)
    end
    table.sort(fields)
    return "{" .. table.concat(fields, ", ") .. "}"
end

local function DebugQuestAPI()
    local countResult, extraCount = C_QuestLog.GetNumQuestLogEntries()
    print("QuestLoom debug: GetNumQuestLogEntries=" .. DescribeTable(countResult)
        .. "; second return=" .. tostring(extraCount))
    local count = type(countResult) == "table"
        and (countResult.numShownEntries or countResult.numQuests) or tonumber(countResult)
    count = math.min(tonumber(count) or 0, 10)
    local currentMapID = C_Map.GetBestMapForUnit("player")
    print("QuestLoom debug: current UI map=" .. tostring(currentMapID)
        .. "; GetNextWaypointForMap=" .. tostring(C_QuestLog.GetNextWaypointForMap ~= nil)
        .. "; loaded POI map=" .. tostring(C_QuestLog.GetMapForQuestPOIs and C_QuestLog.GetMapForQuestPOIs() or nil))
    local pois = GetQuestPOIs(currentMapID)
    print("QuestLoom debug: quest POIs on current map=" .. #pois)
    for index = 1, math.min(#pois, 8) do
        local poi = pois[index]
        print("QuestLoom debug: map POI " .. index .. " quest=" .. tostring(poi.questID)
            .. " pos=" .. tostring(poi.x) .. "," .. tostring(poi.y)
            .. " poiMap=" .. tostring(poi.mapID))
    end
    print("QuestLoom debug: sampling " .. count .. " visible quest-log entries")
    for index = 1, count do
        local info = C_QuestLog.GetInfo(index)
        if info then
            local questID = info.questID
            print("QuestLoom debug: entry " .. index .. "=" .. DescribeTable(info))
            if questID then
                local ok, first, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
                if not ok then
                    print("QuestLoom debug: waypoint error for " .. questID .. ": " .. tostring(first))
                else
                    print("QuestLoom debug: waypoint " .. questID .. "=" .. DescribeTable(first)
                        .. "; returns=" .. tostring(x) .. "," .. tostring(y))
                    if C_QuestLog.GetNextWaypointForMap and currentMapID then
                        local mapOK, mapFirst, mapSecond = pcall(
                            C_QuestLog.GetNextWaypointForMap, questID, currentMapID)
                        print("QuestLoom debug: map waypoint " .. questID .. "="
                            .. (mapOK and (DescribeTable(mapFirst) .. "; returns="
                                .. tostring(mapSecond)) or ("error: " .. tostring(mapFirst))))
                    end
                end
            end
        end
    end
end

SLASH_QUESTLOOM1 = "/ql"
SLASH_QUESTLOOM2 = "/questloom"
SlashCmdList.QUESTLOOM = function(message)
    if not DB then return end
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if command == "start" then StartRoute()
    elseif command == "stop" then StopRoute()
    elseif command == "rebuild" then RebuildResettingSkips()
    elseif command == "next" then SkipCurrentStop()
    elseif command == "party" then addon.Tracker.Show()
    elseif command == "share" and PartyShare then PartyShare.OpenNext()
    elseif command == "share all" and PartyShare then PartyShare.QueueActive()
    elseif command == "items" then addon.Tracker.ShowQuestItems()
    elseif command == "review" then addon.Tracker.ShowQuestReview()
    elseif command == "xp reset" and XPMonitor then XPMonitor.Reset()
    elseif command == "tracker on" then addon.Tracker.SetEnabled(true)
    elseif command == "tracker off" then addon.Tracker.SetEnabled(false)
    elseif command == "tracker" then addon.Tracker.SetEnabled(not addon.Tracker.IsEnabled())
    elseif command == "show" then addon.Tracker.Show()
    elseif command == "hide" then addon.Tracker.SetCollapsed(true)
    elseif command == "" then addon.Tracker.Toggle()
    elseif command == "reset-skips" then RebuildResettingSkips()
    elseif command == "debug" then DebugQuestAPI()
    else PrintHelp() end
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_DATA_LOAD_RESULT", "QUEST_WATCH_LIST_CHANGED",
    "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "ZONE_CHANGED_NEW_AREA", "GOSSIP_SHOW", "GOSSIP_OPTIONS_REFRESHED",
    "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "UNIT_SPELLCAST_START",
    "UNIT_SPELLCAST_SUCCEEDED", "LOOT_READY", "LOOT_OPENED", "PLAYER_XP_UPDATE", "PLAYER_FLAGS_CHANGED",
    "PLAYER_LEAVING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE",
}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        EnsureDB()
        if XPMonitor then
            if type(DB.xpRun) ~= "table" then DB.xpRun = {} end
            XPMonitor.Init(DB.xpRun, DB.options)
        end
        addon.Tracker.Init(DB.options, {
            rebuild = RebuildResettingSkips,
            skip = SkipCurrentStop,
            inspectQuest = InspectQuest,
            preferGameMarker = function(id, enabled)
                if not IsQuestID(id) then return end
                DB.options.preferGameWaypoints[id] = enabled and true or nil
                if routeEnabled then Rebuild() end
            end,
            makeNext = function(id, enabled)
                if enabled then
                    local stop, _, pickup = FindRoutedQuest(id)
                    if not stop then return end
                    manualNext = { id = id, action = QuestAction(id, stop, pickup) }
                elseif manualNext and manualNext.id == id then
                    manualNext = nil
                end
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            resetXP = XPMonitor and XPMonitor.Reset,
            pauseXP = XPMonitor and XPMonitor.PauseChanged,
            sortChanged = function()
                if routeEnabled then Rebuild() end
            end,
            dungeonsChanged = function()
                if routeEnabled then QueueRebuild() end
            end,
            dungeonFocusChanged = function()
                if routeEnabled then Rebuild() else UpdateDisplay() end
            end,
            minimapChanged = function()
                if routeEnabled then QueueRebuild() end
            end,
            gatheringChanged = function()
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            terrainChanged = function()
                if Terrain then
                    Terrain.ResetSample()
                    Terrain.BeginPass()
                    if routeEnabled then Rebuild() end
                end
            end,
            markGathering = function(kind)
                local player = PlayerPosition()
                local key, added = Gathering.MarkHere(kind, player, MapPosition)
                if not key then
                    print("QuestLoom could not get a map position here.")
                elseif added then
                    print(Gathering.Styles[kind].spot .. " marked on your minimap.")
                    if routeEnabled and DB.options.gatheringDetours then ApplyRouteOrder(player) end
                else
                    print("QuestLoom already has a spot of this type nearby.")
                end
            end,
        })
        if addon.QuestItems then
            if type(DB.questInventory) ~= "table" then DB.questInventory = {} end
            addon.QuestItems.Init(DB.questInventory, addon.Tracker.InventoryChanged)
        end
        if DB.options.routePaused then
            if XPMonitor then XPMonitor.Tick() end
            UpdateDisplay()
        else StartRoute() end
    elseif DB and event == "ADDON_LOADED" and arg1 == "QuestieDB" then
        if routeEnabled then QueueRebuild() end
    elseif DB and event ~= "ADDON_LOADED" then
        if PartyShare then PartyShare.OnEvent(event, arg1, DB.options.autoQueuePartyShares) end
        if addon.QuestieLocations.RequiredItemEvent(event, IsQuestID(arg1) and arg1, QueueRebuild)
            and routeEnabled then QueueRebuild() end
        if XPMonitor then XPMonitor.OnEvent(event, arg1, arg2) end
        if event == "PLAYER_XP_UPDATE" or event == "PLAYER_FLAGS_CHANGED" or event == "PLAYER_LEAVING_WORLD"
            or event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED"
            or event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST"
            or event == "GROUP_ROSTER_UPDATE" then return end
        if event == "BAG_UPDATE_DELAYED" then
            if routeEnabled and addon.QuestieLocations.PickupInventoryChanged() then QueueRebuild() end
            return
        end
        if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED"
            or event == "LOOT_READY" or event == "LOOT_OPENED" then
            local nodeKey = Gathering.Observe(event, arg1, arg2, arg3, PlayerPosition, MapPosition)
            if nodeKey then
                visitedGathering[nodeKey] = GetTime() + Gathering.RevisitDelay
                if routeEnabled and DB.options.gatheringDetours then QueueRebuild() end
            end
            return
        end
        if event == "GOSSIP_SHOW" or event == "GOSSIP_OPTIONS_REFRESHED" or event == "QUEST_GREETING"
            or event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
            if not ObserveQuestGiver(event) then return end
        elseif IsQuestID(arg1) then
            if event == "QUEST_ACCEPTED" then questOffers[arg1] = nil end
            if event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then knownTurnIns[arg1] = nil end
        end
        if event == "QUEST_TURNED_IN" or event == "PLAYER_LEVEL_UP" then
            addon.QuestieLocations.ResetObservedGivers()
        end
        if Terrain and (event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA") then
            Terrain.ResetSample()
        end
        if routeEnabled then QueueRebuild() end
    end
end)
