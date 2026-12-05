local ADDON, addon = ...
local QuestLoomRouter = addon.Router
local Gathering = addon.Gathering
local Terrain = addon.Terrain
local XPMonitor = addon.XPMonitor
local DB
local route = {}
local terrainLegs, terrainDirty = {}, false
local routeCandidates, routePriorities = {}, {}
local pickupCandidates, minimapInterests, routedQuests = {}, {}, {}
local routedGathering, visitedGathering = {}, {}
local returningFromGathering
local questOffers, knownTurnIns = {}, {}
local skippedPickups = {}
local OFFER_LIFETIME = 20 * 60
local INTERACTION_RADIUS = 8
local hasQuestRoom, questSlots, nextPickupExpiry = true, math.huge, math.huge
local lastSortRefresh = 0
local pickupOrigin
local routeEnabled = false
local ticker
local refreshQueued = false
local PlayerPosition, MapPosition, QueueRebuild
local minimapMarkers, worldMapMarkers = {}, {}
local minimapDots, worldMapDots = {}, {}
local markerElapsed = 0

local function IsPickupStop(stop)
    return (stop.pickupCount or 0) > 0 and stop.pickupCount == #stop.questIDs
end

local function CreateRouteMarker(parent, size)
    local marker = CreateFrame("Frame", nil, parent)
    marker.elevationLabel, marker.elevationHint = false, false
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
    marker.number:SetText(tostring(index) .. (IsPickupStop(stop) and "+" or ""))
    local color = Gathering.Styles[stop.profession]
    if color then
        marker.texture:SetVertexColor(color[1], color[2], color[3], 1)
    elseif stop.possiblePickupCount == #stop.questIDs then
        marker.texture:SetVertexColor(0.90, 0.72, 1, 1)
    else
        marker.texture:SetVertexColor(1, 0.82, 0.12, 1)
    end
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
            -- An available quest can be at the NPC you're already talking to.
            -- Keep the number clear of the player arrow, leaving the trail at the true position.
            if IsPickupStop(stop) and x * x + y * y < 13 ^ 2 then x = 16 end
            marker:ClearAllPoints()
            marker:SetPoint("CENTER", Minimap, "CENTER", x, y)
            overlay.PaintElevation(marker, stop, player, x, y, hw, hh)
            marker:Show()
            occupied[#occupied + 1] = { x = x, y = y }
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
        local ok, _, position = pcall(C_Map.GetMapPosFromWorldPos, stop.continentID,
            CreateVector2D(stop.worldX, stop.worldY), mapID)
        if ok and position and position.GetXY then return position:GetXY() end
    end
end

local function OnCanvas(x, y)
    return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function UpdateWorldMapRoute(pulse)
    local mapFrame = WorldMapFrame
    if not mapFrame or not mapFrame.IsShown or not mapFrame:IsShown() then
        for _, marker in ipairs(worldMapMarkers) do marker:Hide() end
        for _, dot in ipairs(worldMapDots) do dot:Hide() end
        return
    end
    local mapID = mapFrame.GetMapID and mapFrame:GetMapID()
    local canvas = mapFrame.GetCanvas and mapFrame:GetCanvas()
    if not mapID or not canvas or canvas:GetWidth() <= 0 or canvas:GetHeight() <= 0 then return end
    EnsureMarkers(worldMapMarkers, #route, canvas, 24)
    local points = {}
    local player = routeEnabled and #route > 0 and PlayerPosition()
    if player then
        local x, y = CoordinatesOnMap(player, mapID)
        if OnCanvas(x, y) then points[0] = { x = x, y = y } end
    end
    for index, stop in ipairs(route) do
        local marker = worldMapMarkers[index]
        if marker:GetParent() ~= canvas then marker:SetParent(canvas) end
        SetRouteMarker(marker, stop, index)
        local x, y = CoordinatesOnMap(stop, mapID)
        if routeEnabled and OnCanvas(x, y) then
            points[index] = { x = x, y = y }
            marker:ClearAllPoints()
            marker:SetPoint("CENTER", canvas, "TOPLEFT", canvas:GetWidth() * x, -canvas:GetHeight() * y)
            marker:Show()
        else marker:Hide() end
    end
    local used = 0
    local function DrawLeg(a, b, color, sweep)
        if not routeEnabled or not a or not b then return end
        local width, height = canvas:GetWidth(), canvas:GetHeight()
        local count = 16
        if sweep then
            local dx, dy = (b.x - a.x) * width, (b.y - a.y) * height
            count = math.min(12, math.floor(math.sqrt(dx * dx + dy * dy) / 6))
        end
        if count > 0 then
            used = PlaceTrail(worldMapDots, used, canvas,
                (a.x - 0.5) * width, (0.5 - a.y) * height,
                (b.x - 0.5) * width, (0.5 - b.y) * height, count, pulse, color)
        end
    end
    local previous = points[0]
    for index = 1, VisibleTrailLegs() do
        local stop, point = route[index], points[index]
        local color = Gathering.LegColor(index == 1 and returningFromGathering or route[index - 1], stop)
        local bends = terrainLegs[index]
        for _, bend in ipairs(bends or {}) do
            local x, y = CoordinatesOnMap(bend, mapID)
            local nextPoint = OnCanvas(x, y) and { x = x, y = y }
            DrawLeg(previous, nextPoint, color, true)
            previous = nextPoint
        end
        DrawLeg(previous, point, color, bends ~= nil)
        previous = point
        if stop.spawnPlan then
            for _, bend in ipairs(stop.spawnPlan.path) do
                local x, y = CoordinatesOnMap(bend, mapID)
                local nextPoint = OnCanvas(x, y) and { x = x, y = y }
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

local function WorldPosition(mapID, x, y)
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
    if C_QuestLog.SetMapForQuestPOIs then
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
            if smartRoute and not completed then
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
            if completed then
                if observed then
                    mapID, x, y = observed.mapID, observed.x, observed.y
                else
                    mapID, x, y = NextQuestWaypoint(questID, currentMapID)
                end
            end
            if not IsWaypoint(mapID, x, y) and poi then
                -- GetQuestsOnMap returns coordinates for the map we requested.
                mapID, x, y = currentMapID, poi.x, poi.y
            elseif not mapID and not completed then
                mapID, x, y = NextQuestWaypoint(questID, currentMapID)
            end
            local fromQuestieDB
            local targetLabel, spawnPlan, xpTurnIn, turnInLocation
            if not IsWaypoint(mapID, x, y) and completed then
                local location = addon.QuestieLocations.FindTurnIn(questID, start, MapPosition)
                if location then
                    mapID, x, y = location.mapID, location.x, location.y
                    fromQuestieDB = true
                    turnInLocation = location
                end
            elseif smartRoute and objectives and #objectives > 0 then
                local native = IsWaypoint(mapID, x, y) and MapPosition(mapID, x, y) or nil
                if xpRoute and not xpGroup then
                    local turnIn = knownTurnIns[questID] or addon.QuestieLocations.FindTurnIn(questID, native or start, MapPosition)
                    if turnIn then xpTurnIn = MapPosition(turnIn.mapID, turnIn.x, turnIn.y) end
                end
                if not xpGroup then
                    spawnPlan = addon.QuestieLocations.SpawnPlan(objectives, start, native, xpTurnIn, MapPosition,
                        xpRoute and QuestLoomRouter.RewardXP(questID) or nil)
                end
                local target = not spawnPlan and not (xpGroup and native)
                    and addon.QuestieLocations.PreferredMob(objectives, start, native, MapPosition)
                if spawnPlan then
                    local entry = spawnPlan.entry
                    mapID, x, y, targetLabel = entry.mapID, entry.x, entry.y, spawnPlan.label
                elseif target then
                    mapID, x, y = target.mapID, target.x, target.y
                    targetLabel = target.mob.label
                end
            end
            if IsWaypoint(mapID, x, y) then
                local stop = MakeQuestStop(mapID, x, y, questID, info.title, completed and "turnIn")
                stop.logIndex = row.index
                stop.fromQuestieDB = fromQuestieDB
                stop.targetLabel = targetLabel
                stop.spawnPlan = spawnPlan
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
                    if observed then stop.elevation, stop.elevationMap = observed.elevation, observed.elevationMap end
                    locations.DescribeGiverFloor(stop, key)
                    addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, key)
                end
                if xpRoute and not completed then
                    stop.xpGroup, stop.xpTurnIn = xpGroup, xpTurnIn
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
        group.questNames = { stop.targetLabel and (stop.label .. " · " .. stop.targetLabel) or stop.label }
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
            if not differentGivers and not candidate.spawnPlan and not stop.spawnPlan
                and QuestLoomRouter.Distance(candidate, stop) <= radius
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

local function GetSmartRoute(start)
    local active = MergeNearbyStops(routeCandidates)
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
    local waypointDistances = {}
    if player then
        for _, waypoint in ipairs(routeCandidates) do
            waypointDistances[waypoint.questID] = WorldDistanceSq(player, waypoint)
        end
        for _, waypoint in ipairs(route) do
            for _, pickup in ipairs(waypoint.pickups or {}) do
                waypointDistances[pickup.questID] = WorldDistanceSq(player, waypoint)
            end
        end
    end
    if XPMonitor then XPMonitor.SetTarget(stop, DB.options.partyQuestSort) end
    addon.Tracker.SetRouteState(routeEnabled, route, distance, routePriorities, waypointDistances)
end

local function RefreshRouteIndex()
    routedQuests, routedGathering = {}, {}
    for _, stop in ipairs(route) do
        for _, id in ipairs(stop.questIDs) do routedQuests[id] = true end
        if stop.nodeKey then routedGathering[stop.nodeKey] = true end
    end
end

local function ApplyRouteOrder(start)
    if Terrain then Terrain.BeginPass() end
    lastSortRefresh = GetTime()
    routePriorities = {}
    returningFromGathering = nil
    local sort = DB.options.partyQuestSort
    if not start then
        route = {}
    elseif sort == "route" then
        route = GetSmartRoute(start)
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
        table.sort(ordered, function(a, b) return QuestLoomRouter.QuestLess(a, b, sort) end)
        local batch, quick
        if sort == "xp" and not DB.options.dungeonFocus then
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
    if start and sort == "xp" and #pickupCandidates > 0 then
        QuestLoomRouter.AddXPPickup(route, MergeNearbyStops(pickupCandidates), start, questSlots,
            addon.QuestieLocations.PickupTargetMatcher(route))
    end
    if start and not DB.options.dungeonFocus and DB.options.gatheringDetours and #route > 0 then
        local nodes = Gathering.GetNodes(start.mapID, DB.options, MapPosition)
        route = Gathering.AddDetours(route, nodes, start, visitedGathering, lastSortRefresh,
            sort == "xp" and route[1].pickupCount > 0)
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
        if DB.options.minimapInterests or (hasQuestRoom and (sort == "route" or sort == "xp")) then
            pickupCandidates = GetPickupCandidates(start)
        end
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
        local nearby = player and QuestLoomRouter.FindNearbyTurnIn(route, player)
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

local function PrintHelp()
    print("QuestLoom: /ql show, /ql hide, /ql start, /ql stop, /ql rebuild, /ql next, /ql party, /ql items, /ql review, /ql tracker [on|off], /ql xp reset, /ql reset-skips, /ql debug")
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
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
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
        if XPMonitor then XPMonitor.OnEvent(event, arg1, arg2) end
        if event == "PLAYER_XP_UPDATE" or event == "PLAYER_FLAGS_CHANGED" or event == "PLAYER_LEAVING_WORLD"
            or event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED"
            or event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then return end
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
