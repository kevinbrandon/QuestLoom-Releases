local ADDON, addon = ...
local QuestLoomRouter = addon.Router
local Gathering = addon.Gathering
local Terrain = addon.Terrain
local Profiler = addon.Profiler
local XPMonitor = addon.XPMonitor
local PartyShare, PartyPlan = addon.PartyShare, addon.PartyPlan
local Hearthstone = addon.Hearthstone
local FlightNetwork, TravelPlanner = addon.FlightNetwork, addon.TravelPlanner
local walkingTravel = TravelPlanner.BuildContext()
local travelContext, travelAdvice, travelOrigin, travelHome, travelPins
local travelRoute, travelSnapshot, travelMoney, ridingTaxi
local minimapTravelPin = {}
local bindAdvice
local minimapBindPin = {}
local treasurePins, treasures = {}, {}
local DB
local route = {}
local terrainLegs, terrainDirty = {}, false
local routeCandidates, routePriorities = {}, {}
local deferredGrey = {}
local pickupCandidates, minimapInterests, routedQuests = {}, {}, {}
local routedGathering, visitedGathering = {}, {}
local returningFromGathering
local questOffers, knownTurnIns = {}, {}
local recentTurnIn
local skippedPickups, skippedTasks = {}, {}
local manualNext
local taxiIntent
local currentDungeon, instanceDungeonFocus
local OFFER_LIFETIME = 20 * 60
local INTERACTION_RADIUS = 8
local FOLLOW_UP_WINDOW, FOLLOW_UP_RADIUS, PICKUP_APPROACH = 90, 100, 60
local hasQuestRoom, questSlots, nextPickupExpiry = true, math.huge, math.huge
local lastSortRefresh = 0
local pickupOrigin, lastOrderOrigin
local routeEnabled = false
local ticker
local refreshQueued
local PlayerPosition, MapPosition, WorldPosition, QueueRebuild, QueueRouteRefresh
local minimapMarkers, minimapDots = {}, {}
local minimapLayout
local questLocations = {moved = {}, handIns = {}, skippedObjectives = {}, mapStops = {}}
local minimapOccupied = { count = 0 }
local MINIMAP_RADII = { [0] = 233, 200, 167, 133, 100, 67 }
local EMPTY = {}
local hoveredRouteMarker
local markerElapsed = 0
local hiddenObjectives = {}
local HEARTHSTONE_ICON = "Interface\\Icons\\INV_Misc_Rune_01"

local function SetWorldLayer(frame, canvas, trail, offset)
    -- Inherit the canvas strata. Forever puts quest pins above highlights and fog.
    local manager = canvas ~= addon.Tracker.routeMap and WorldMapFrame and WorldMapFrame.GetPinFrameLevelsManager
        and WorldMapFrame:GetPinFrameLevelsManager()
    local level = manager and manager.GetFrameLevelStart and manager:GetFrameLevelStart(trail and "PIN_FRAME_LEVEL_MAP_HIGHLIGHT"
        or "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST")
    local base = level or ((canvas:GetFrameLevel() or 0) + (trail and 1 or 2))
    frame:SetFrameLevel(math.max(0, base + (offset or 0)))
end

local function AutoDungeonFocus()
    return currentDungeon and DB.options.autoDungeonFocus ~= false
end

local function DungeonFocus()
    local shared = PartyPlan.LeaderOptions()
    if shared then return shared.dungeonFocus or nil end
    if AutoDungeonFocus() then
        -- False keeps All quests selected for the rest of this dungeon visit.
        if instanceDungeonFocus ~= nil then return instanceDungeonFocus or nil end
        return currentDungeon
    end
    return DB.options.dungeonFocus
end

local function UpdateCurrentDungeon()
    local detected = addon.QuestieLocations.CurrentDungeon()
    addon.DungeonRun.Enter(DB, detected)
    if detected ~= currentDungeon then
        currentDungeon, instanceDungeonFocus = detected, nil
        return true
    end
end

local function IsPickupStop(stop)
    return stop.kind == "pickup" and stop.partyMembers ~= nil
        or (stop.pickupCount or 0) > 0 and stop.pickupCount == #stop.questIDs
end

local function ClearRouteTooltip(marker)
    if hoveredRouteMarker == marker then hoveredRouteMarker = nil end
    marker.suppressGlow, marker.tipStop, marker.tipQuests = nil, nil, nil
    if GameTooltip:IsOwned(marker) then GameTooltip:Hide() end
end

local function TokenInstructions(marker, stop)
    if marker:GetParent() == Minimap then return end
    if stop.ownerName then GameTooltip:AddLine("Placed by " .. stop.ownerName, 1, .84, .08) end
    if stop.kind ~= "corpse" and (stop.mapKey or not PartyPlan.ControlsLocked())
        and (not stop.pinID or addon.PartyWaypoints.CanDelete(stop)) then
        GameTooltip:AddLine("Right-click to remove this waypoint.", .72, .8, .8)
    end
    if QuestLoomRouter.SameWaypoint(questLocations.pinnedStop, stop) then
        GameTooltip:AddLine("Highlight pinned. Click to clear.", 1, .84, .08)
    else
        GameTooltip:AddLine("Click to pin the highlight.", .72, .8, .8)
    end
    local movable, reason = addon.Tracker.CanMoveDestination(stop)
    if movable then
        GameTooltip:AddLine((stop.partyMembers or stop.pinID) and "Drag to move this destination for the party."
            or "Drag to move this destination.", .72, .8, .8)
        if stop.movedDestination then GameTooltip:AddLine("Shift-click to restore the original spot.", 1, .84, .08) end
    elseif reason then
        GameTooltip:AddLine(reason, .72, .8, .8, true)
    end
end

local function ShowRouteTooltip(marker)
    local stop = marker.stop
    if not stop then return end
    hoveredRouteMarker = marker
    marker.tipStop, marker.tipQuests = stop, marker.previewQuests
    local detailed = _G.IsShiftKeyDown and _G.IsShiftKeyDown()
    local action
    if IsPickupStop(stop) then
        action = stop.chainParent and "Possible follow-up"
            or stop.possiblePickupCount == stop.pickupCount and "Possible pickup" or "Pick up quest"
    elseif stop.mapKey then action = "Map pin"
    elseif stop.kind == "corpse" then action = "Recover your body"
    elseif stop.kind == "trainer" then action = stop.trainerLabel or "Class trainer"
    elseif stop.kind == "bank" then action = "Bank pickup"
    elseif stop.kind == "vendor" then action = "Vendor"
    elseif stop.kind == "book" then action = "Library book"
    elseif stop.kind == "gear" then action = "Farm gear"
    elseif stop.kind == "recipe" then action = "Buy recipes"
    elseif stop.turnInCount > 0 then action = "Turn in quest" end
    GameTooltip:SetOwner(marker, "ANCHOR_LEFT")
    if marker.previewQuests and #stop.questIDs > 0 then
        -- A shared stop's title, rewards and other totals can include closed quests.
        local first = true
        for i, id in ipairs(stop.questIDs) do
            if marker.previewQuests[id] then
                local name = stop.questNames[i] or stop.mapName
                if first then
                    GameTooltip:SetText(name)
                    GameTooltip:AddLine("Stop " .. marker.index, .72, .80, .80)
                    first = false
                else
                    GameTooltip:AddLine(name, 1, 1, 1, true)
                end
            end
        end
        if first then GameTooltip:SetText("Stop " .. marker.index) end
        if stop.floorHint then GameTooltip:AddLine(stop.floorHint, 1, .84, .59) end
        TokenInstructions(marker, stop)
        GameTooltip:Show()
        return
    end
    GameTooltip:SetText(stop.title or stop.questNames[1] or stop.mapName)
    GameTooltip:AddLine("Stop " .. marker.index .. (action and " · " .. action or ""), 0.72, 0.80, 0.80)
    addon.Tracker.AddStopEntries(GameTooltip, stop, { titleShown = true, compact = not detailed })
    if marker.elevationHint and marker.elevationHint ~= stop.floorHint then
        GameTooltip:AddLine(marker.elevationHint, 0.84, 0.88, 0.94, true)
    end
    TokenInstructions(marker, stop)
    GameTooltip:Show()
end

-- A redraw can replace the route or expanded quest tables under a
-- stationary pointer. WoW sends no second OnEnter for that token.
local function RefreshRouteTooltip(marker)
    if marker == hoveredRouteMarker and (marker.tipStop ~= marker.stop
        or marker.tipQuests ~= marker.previewQuests or not GameTooltip:IsOwned(marker)
        or (GameTooltip.IsShown and not GameTooltip:IsShown())) then
        ShowRouteTooltip(marker)
    end
end

local function SetMarkerHover(marker, enabled)
    if marker.routeHoverEnabled == enabled then return end
    marker.routeHoverEnabled = enabled
    if marker.EnableMouseMotion then marker:EnableMouseMotion(enabled) else marker:EnableMouse(enabled) end
    if not enabled then ClearRouteTooltip(marker) end
end

local function MinimapEmbedded()
    local mover = addon.WindowMover
    return mover and mover.MinimapEmbedded and mover.MinimapEmbedded() or false
end

local function CreateRouteMarker(parent, layer)
    local marker = CreateFrame(layer and "Button" or "Frame", nil, parent)
    marker.hearthBadge = false
    marker.giverSign, marker.giverLabel, marker.giverSite = false, false, false
    marker.previewQuests = false
    marker.elevationLabel, marker.elevationHint = false, false
    marker.previewX = false
    if parent == Minimap then marker:SetFrameStrata("HIGH")
    else SetWorldLayer(marker, parent, false) end
    marker.texture = marker:CreateTexture(nil, "ARTWORK")
    marker.texture:SetAllPoints(marker)
    marker.number = marker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    marker.texture:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    marker.texture:SetVertexColor(1, .84, .08, 1)
    marker.number:SetPoint("CENTER", marker, "CENTER", 0, 0)
    marker.number:SetShadowOffset(0, 0)
    SetMarkerHover(marker, true)
    if layer then
        if layer == parent then marker:SetFrameLevel(parent:GetFrameLevel() + 5) end
        marker:EnableMouse(true)
        marker:SetHitRectInsets(-1, -1, -1, -1)
        marker:RegisterForClicks("LeftButtonUp")
        marker:RegisterForDrag("LeftButton")
        if layer.BindToken then layer:BindToken(marker) end
    end
    marker:SetScript("OnEnter", ShowRouteTooltip)
    marker:SetScript("OnLeave", ClearRouteTooltip)
    marker:SetScript("OnHide", function(self)
        if rawget(self, "cancelDrag") then self.cancelDrag() end
        ClearRouteTooltip(self)
    end)
    return marker
end

local function ShowHearthBadge(marker, after, x, y, hw, hh, occupied)
    local icon = marker.hearthBadge
    if marker.index ~= after then
        if icon then icon:Hide() end
        return
    end
    if not icon then
        icon = marker:CreateTexture(nil, "OVERLAY")
        icon:SetTexture(HEARTHSTONE_ICON)
        icon:SetSize(14, 14)
        marker.hearthBadge = icon
    end
    icon:ClearAllPoints()
    if occupied then
        local overlay = addon.MinimapOverlay
        local bx, by = overlay.ItemBadgePosition(x, y, hw, hh, 14, 14)
        icon:SetPoint("CENTER", marker, "CENTER", bx - x, by - y)
        overlay.Occupy(occupied, bx, by, 7)
    elseif x > .5 then
        icon:SetPoint("RIGHT", marker, "LEFT", -2, 0)
    else
        icon:SetPoint("LEFT", marker, "RIGHT", 2, 0)
    end
    icon:Show()
end

-- Animate on the existing overlay tick, including markers reused for another stop.
function questLocations.DrawPing(marker, stop)
    local rings = rawget(marker, "pingRings")
    local age = stop.flashAt and GetTime() - stop.flashAt
    if not age or age >= 2.6 then
        if rings and rings.active then
            for _, ring in ipairs(rings) do ring:Hide() end
            rings.active = nil
        end
        return
    end
    if not rings then
        rings = {}
        marker.pingRings = rings
        for i=1,3 do
            local ring = marker:CreateTexture(nil, "OVERLAY")
            ring:SetPoint("CENTER", marker)
            ring:SetBlendMode("ADD")
            if i == 1 then
                ring:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            else
                ring:SetAtlas("GarrLanding-CircleGlow")
                ring:SetVertexColor(1, .8, .16)
            end
            rings[i] = ring
        end
    end
    rings.active = true
    rings[1]:SetSize(marker.diameter, marker.diameter)
    rings[1]:SetAlpha((.45 + .45 * math.cos(age * 15)) * math.min(1, 2.6-age))
    rings[1]:Show()
    for i=2,3 do
        local phase = (age + (i-2)*.55) % 1.1 / 1.1
        local size = marker.diameter + 78*phase
        rings[i]:SetSize(size, size)
        rings[i]:SetAlpha((1-phase) * math.min(1, (2.6-age)*3))
        rings[i]:Show()
    end
end

local function SetRouteMarker(marker, stop, index, embedded)
    if marker.stop ~= stop and (rawget(marker, "cancelDrag") or hoveredRouteMarker == marker)
        and not QuestLoomRouter.SameWaypoint(marker.stop, stop) then
        if rawget(marker, "cancelDrag") then marker.cancelDrag() end
        marker.suppressGlow = nil
    end
    marker.stop, marker.index = stop, index
    local pickup = IsPickupStop(stop) or (stop.fieldStep and stop.fieldStep.collect)
    local text = tostring(index) .. (pickup and "+" or "")
    -- Avoid drawing a filled disc inside the scaled native minimap or
    -- behind its turn-in sign on the header. Keep the same hit target.
    local outline = embedded and (marker:GetParent() == Minimap
        or stop.kind == "turnIn" or (stop.turnInCount or 0) > 0) or false
    if marker.outlined ~= outline then
        marker.outlined = outline
        marker.texture:SetShown(not outline)
        local font = marker.number:GetFont()
        if font then marker.number:SetFont(font, 12, outline and "THICKOUTLINE" or "") end
        if outline then marker.number:SetTextColor(1, .84, .08, 1)
        else marker.number:SetTextColor(0, 0, 0, 1) end
    elseif marker.tokenText == text then return end
    marker.number:SetText(text)
    local width = marker.number:GetStringWidth() or 6 * #text
    local diameter = math.max(addon.MinimapOverlay.MIN_TOKEN_SIZE, math.ceil(width) + 5)
    marker.diameter, marker.tokenText = diameter, text
    marker:SetSize(diameter, diameter)
end

local function EnsureMarkers(markers, count, parent, layer, embedded)
    for index = #markers + 1, count do markers[index] = CreateRouteMarker(parent, layer) end
    for index = count + 1, #markers do markers[index]:Hide() end
    -- Site layout precedes token placement. Measure once per order so the
    -- model and its collision bounds match even multi-digit and shared stops.
    if markers.order ~= route or markers.limit ~= count or markers.embedded ~= embedded then
        markers.embedded = embedded
        markers.order, markers.limit, markers.sizes = route, count, {}
        for index = 1, count do
            local marker, stop = markers[index], route[index]
            SetRouteMarker(marker, stop, index, embedded)
            for _, id in ipairs(stop.questIDs) do markers.sizes[id] = marker.diameter end
        end
    end
end

local function EnsureDots(dots, count, parent)
    for index = #dots + 1, count do
        local dot = CreateFrame("Frame", nil, parent)
        dot.texture = dot:CreateTexture(nil, "ARTWORK")
        if parent == Minimap then
            dot.texture:SetAllPoints(dot)
        else
            SetWorldLayer(dot, parent, true)
            local outline = dot:CreateTexture(nil, "BACKGROUND")
            outline:SetAllPoints(dot)
            outline:SetColorTexture(0.06, 0.10, 0.13, 0.85)
            dot.texture:SetPoint("CENTER")
        end
        dot:Hide()
        dots[index] = dot
    end
end

local function ShowDot(dot, parent, x, y, color, alpha, scale)
    if dot.trailScale ~= scale then
        if parent == Minimap then
            dot:SetSize(2 * scale, 2 * scale)
        else
            dot:SetSize(4.5 * scale, 4.5 * scale)
            dot.texture:SetSize(2.75 * scale, 2.75 * scale)
        end
        dot.trailScale = scale
    end
    if color == Gathering.QuestColor then color = DB.options.trailColor or color end
    if dot:GetParent() ~= parent then
        dot:SetParent(parent)
        dot.trailX = nil
        if parent ~= Minimap then SetWorldLayer(dot, parent, true) end
    end
    if dot.color ~= color then
        dot.texture:SetColorTexture(color[1], color[2], color[3], 1)
        dot.color = color
    end
    if dot.trailX ~= x or dot.trailY ~= y then
        dot.trailX, dot.trailY = x, y
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", parent, "CENTER", x, y)
    end
    dot:SetAlpha(alpha)
    dot:Show()
end

local function ShowTravelPinTooltip(pin)
    local info = pin.info
    GameTooltip:SetOwner(pin, "ANCHOR_LEFT")
    GameTooltip:SetText(info.title)
    if info.detail then GameTooltip:AddLine(info.detail, 1, 1, 1, true) end
    if info.lines then
        for _, line in ipairs(info.lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    end
    GameTooltip:Show()
end

local function PulseTravelPin(pin, pulse)
    if not pin.glow then
        pin.glow = pin:CreateTexture(nil, "ARTWORK")
        pin.glow:SetPoint("CENTER")
        pin.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        pin.glow:SetBlendMode("ADD")
        pin.glow:SetVertexColor(1, .72, .21)
    end
    local phase = .5 + .5 * math.sin(pulse)
    local size = 28 + 12 * phase
    pin.glow:SetSize(size, size)
    pin.glow:SetAlpha(.30 + .55 * phase)
end

local function SetTravelPin(pins, index, parent, anchor, x, y, scale, info, pulse)
    local pin = pins[index]
    if not info then
        if pin then pin:Hide() end
        return
    end
    if not pin then
        pin = CreateFrame("Frame", nil, parent)
        pins[index] = pin
        pin.info, pin.travelText, pin.glow = false, false, false
        pin:SetSize(16, 16)
        if parent == Minimap then pin:SetFrameStrata("HIGH")
        else SetWorldLayer(pin, parent, false) end
        pin.texture = pin:CreateTexture(nil, "OVERLAY")
        pin.texture:SetAllPoints(pin)
        if pin.EnableMouseMotion then pin:EnableMouseMotion(true) else pin:EnableMouse(true) end
        pin:SetScript("OnEnter", ShowTravelPinTooltip)
        local function Clear(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end
        pin:SetScript("OnLeave", Clear)
        pin:SetScript("OnHide", Clear)
    end
    local label = parent ~= Minimap and info.label
    if pin.info ~= info then
        if not pin.info or pin.info.icon ~= info.icon then
            pin.texture:SetTexture(info.icon)
        end
        if label and not pin.travelText then
            pin.travelText = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            local font = pin.travelText:GetFont()
            if font then pin.travelText:SetFont(font, 12, "OUTLINE") end
        end
        if pin.travelText then
            pin.travelText:SetText(label or "")
            if info.atPlayer or pulse then pin.travelText:SetTextColor(1, 0.83, 0.40)
            else pin.travelText:SetTextColor(0.74, 1, 0.94) end
        end
        pin.info = info
        if GameTooltip:IsOwned(pin) then
            if pulse then ShowTravelPinTooltip(pin) else GameTooltip:Hide() end
        end
    end
    if pin:GetParent() ~= parent then
        pin:SetParent(parent)
        if parent ~= Minimap then SetWorldLayer(pin, parent, false) end
    end
    if label then
        local left = x > parent:GetWidth() / 2
        if pin.travelTextLeft ~= left then
            pin.travelTextLeft = left
            pin.travelText:ClearAllPoints()
            pin.travelText:SetPoint(left and "RIGHT" or "LEFT", pin, left and "LEFT" or "RIGHT", left and -4 or 4, 0)
        end
    end
    pin:SetScale(scale)
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", parent, anchor, x / scale, y / scale)
    if pulse then PulseTravelPin(pin, pulse) end
    pin:Show()
end

local function BuildLegPins(plan, stop)
    local pins = {}
    local function Add(station, title, detail, label)
        local icon = label and "Interface\\Icons\\INV_Boots_05" or "Interface\\Minimap\\Tracking\\FlightMaster"
        pins[#pins + 1] = { station = station, title = title, detail = detail, label = label, icon = icon }
    end
    if plan.index == 1 and plan.kind ~= "flight" then
        local title = "Hearth to " .. plan.name
        local detail = stop and stop.vendorHandIns
            and string.format("Hearth, sell, and turn in %d %s on one visit.",
                stop.vendorHandIns, stop.vendorHandIns == 1 and "quest" or "quests")
            or "Use your Hearthstone here."
        if plan.to then detail = detail .. " Then fly to " .. plan.to.name .. "." end
        pins[1] = { atPlayer = true, title = title, detail = detail, label = title,
            icon = HEARTHSTONE_ICON }
    end
    if not (plan.from and plan.to) then return pins end
    local last = plan.finalTo or plan.to
    local walk, walkZone
    if (plan.walkAfter or 0) > 0 then
        local zone = stop and stop.mapName
        if zone and zone ~= "Unknown zone" and stop.mapID ~= last.mapID then
            local targetRegion, name = addon.QuestieLocations.RegionMap(stop.mapID)
            if not targetRegion or targetRegion ~= addon.QuestieLocations.RegionMap(last.mapID) then
                walkZone = name or zone
            end
        end
        walk = walkZone and "Walk to " .. walkZone or "Continue on foot"
    end
    local board = (plan.kind == "hearth" and "After hearthing, board here at " or "Board here at ") .. plan.from.name .. "."
    if walk and last == plan.to then
        board = board .. (walkZone and " After landing, walk to " .. walkZone .. "." or " After landing, continue on foot.")
    end
    Add(plan.from, "Board flight to " .. plan.to.name, board)
    if last ~= plan.to then
        Add(plan.to, "Change flights at " .. plan.to.name, "Continue by flight toward " .. last.name .. ".")
    end
    if walk then Add(last, walk, "Start walking here after landing at " .. last.name .. ".", walk)
    else Add(last, "Land at " .. last.name) end
    return pins
end

local function BuildTravelPins(plan)
    local pins, seen = {}, {}
    while plan do
        for _, pin in ipairs(BuildLegPins(plan, route[plan.index])) do
            local station = pin.station
            local prior = station and seen[station]
            if not prior then
                pin.leg = plan.index
                pins[#pins + 1] = pin
                if station then
                    seen[station] = pin
                    pin.boarding = station == plan.from and plan.index == 1
                end
            end
            -- A return can board at the same master where we just landed.
            -- Keep one pin there and mark when to come back for the flight.
            if station and station == plan.from and plan.index > 1 and plan.kind == "flight" then
                local board = prior or pin
                if not board.boarding then
                    board.boarding = true
                    board.label = QuestLoomRouter.TravelAfter(plan)
                    if prior then
                        board.detail = (board.detail or board.title) .. " " .. board.label .. "."
                        board.title, board.icon = pin.title, pin.icon
                    end
                end
            end
        end
        plan = plan.nextTravel
    end
    return pins
end

local function VisibleTrailLegs(previewLimit)
    if ridingTaxi then return 0 end
    local limit = previewLimit or QuestLoomRouter.NormalizeTrailLegs(DB and DB.options.trackerMapStops)
    local count = limit == "all" and #route or math.min(#route, limit)
    -- The header and world maps preview the whole selection, including legs after a hunt.
    if previewLimit then return count end
    -- Leave the numbered pins in place. The simulated exit of a farming
    -- area is useful for timing, but the player can finish anywhere in it.
    for index = 1, count do
        local stop = route[index]
        if stop.spawnPlan and stop.spawnPlan.searchArea then
            if index == 1 and stop.inSearchArea then return 0 end
            return index
        end
    end
    return count
end

local function ProjectMinimapPin(point, player, radius, cosine, sine, allowEdge)
    local x, y = addon.MinimapOverlay.Project(point, player, radius, cosine, sine)
    local distance = x and math.sqrt(x * x + y * y)
    if not distance or (distance > .89 and not allowEdge) then return end
    local scale = distance > .89 and .89 / distance or 1
    return x * scale, y * scale
end

local function DotAlpha(pulse, index, minimap)
    local opacity = (DB.options.trailOpacity or 100) / 100
    if DB.options.trailPulse == false then return opacity end
    if minimap then return opacity * (.65 + .35 * math.sin(pulse - (index - 1) * .7)) end
    return opacity * (.86 + .14 * math.sin(pulse - index * .7))
end

function questLocations.Pulse(pulse, known)
    local alpha = .67 + .33 * math.sin(pulse)
    local tasks = addon.Tracker.ExpandedStops and addon.Tracker.ExpandedStops()
    local arrived = minimapLayout and minimapLayout.arrived
    for index, stop in ipairs(route) do
        local marker = minimapMarkers[index]
        local single = tasks and tasks[stop]
        if known then
            for _, id in ipairs(stop.questIDs) do
                if known.single[id] then single = true break end
            end
        end
        if marker.onFloor == true then single = false end
        if single or marker.pulsing then
            marker:SetAlpha(single and alpha or 1)
            marker.pulsing = single or false
        end
    end
    addon.MinimapOverlay.PulseQuestPins(alpha, arrived, addon.MinimapOverlay.GiverAlpha(pulse))
end

function addon.MinimapOverlay.ViewRadius()
    if C_Minimap and C_Minimap.GetViewRadius then
        local ok, value = pcall(C_Minimap.GetViewRadius)
        if ok and (not issecretvalue or not issecretvalue(value)) and type(value) == "number" and value > 0 then
            return value
        end
    end
    return Minimap and MINIMAP_RADII[Minimap:GetZoom()] or 133
end

local function UpdateMinimapRoute(pulse, treasurePlayer, getPlayer)
    if not Minimap then return end
    local overlay = addon.MinimapOverlay
    -- Hiding MinimapCluster leaves its child's own shown flag set.
    local visible = Minimap:IsShown() and (not Minimap.IsVisible or Minimap:IsVisible())
    local showGathering = DB and DB.options.gatheringPins
    local services = addon.MinimapServices
    local showServices = visible and DB and services.Enabled(DB.options)
    local showTarget = DB and DB.options.minimapTarget
    local selected = visible and DB and DB.options.questIconOpacity > 0 and addon.Tracker.ExpandedQuests()
    local recipes = DB and addon.ProfessionRoutes
    local player = visible and (treasurePlayer or
        (routeEnabled or showGathering or showServices or showTarget or selected or recipes and recipes.Enabled()) and getPlayer())
    if not player or not player.worldX or not player.worldY then
        overlay.UpdateTarget(showTarget)
        if not minimapLayout then return end
        minimapLayout = nil
        SetTravelPin(minimapTravelPin, 1)
        SetTravelPin(minimapBindPin, 1)
        for _, pin in ipairs(treasurePins) do pin:Hide() end
        for _, marker in ipairs(minimapMarkers) do marker:Hide() end
        for _, dot in ipairs(minimapDots) do dot:Hide() end
        overlay.UpdateRecipes()
        overlay.Update()
        return
    end
    local radius = overlay.ViewRadius()
    local rotates = GetCVar("rotateMinimap") == "1"
    local facing = rotates and GetPlayerFacing() or 0
    local hw, hh = Minimap:GetWidth() / 2, Minimap:GetHeight() / 2
    -- The selected unit can move even while the entire route layout is cached.
    overlay.UpdateTarget(showTarget, player, radius, facing, hw, hh, MapPosition)
    local join = questLocations.join
    local trailLegs = join and 0 or VisibleTrailLegs()
    local info = join or travelPins and travelPins[1]
    local lead = join or info and travelAdvice.index == 1
    local hearthAfter = QuestLoomRouter.HearthDeparture(travelAdvice)
    local bind = bindAdvice and bindAdvice.pin
    local points = routeEnabled and DB.options.minimapInterests ~= false and minimapInterests or nil
    local gathering = showGathering and Gathering.GetAreas(player, radius, MapPosition) or nil
    local servicePoints = showServices and services.Get(player, DB.options, MapPosition)
    local recipeSites = recipes and recipes.MinimapSites(player, routeEnabled)
    local known = selected and questLocations.Get(player, selected)
    local size, opacity = DB.options.questIconSize, DB.options.questIconOpacity

    local dotScale = (DB.options.trailSize or 100) / 100
    local gap = 6 * (DB.options.trailSpacing or 100) / 100
    local layout = minimapLayout or {}
    local prior = layout.player
    local embedded = MinimapEmbedded()
    if prior and minimapMarkers.embedded == embedded
        and prior.mapID == player.mapID and prior.continentID == player.continentID
        and prior.worldX == player.worldX and prior.worldY == player.worldY
        and prior.elevation == player.elevation and prior.elevationMap == player.elevationMap
        and prior.knownIndoors == player.knownIndoors
        and layout.radius == radius and layout.facing == facing and layout.hw == hw and layout.hh == hh
        and layout.route == route and layout.terrainLegs == terrainLegs and layout.trailLegs == trailLegs
        and layout.info == info and layout.lead == lead and layout.hearthAfter == hearthAfter
        and layout.taxi == ridingTaxi and layout.bind == bind
        and layout.points == points and layout.gathering == gathering and layout.services == servicePoints and layout.recipes == recipeSites
        and layout.dotScale == dotScale and layout.gap == gap and layout.trailColor == DB.options.trailColor
        and layout.treasures == treasures and layout.known == known and layout.size == size and layout.opacity == opacity then
        -- Keep animating the drawn trail and bind glow while their positions are stable.
        for index = 1, layout.dots do minimapDots[index]:SetAlpha(DotAlpha(pulse, index, true)) end
        if layout.bindVisible then PulseTravelPin(minimapBindPin[1], pulse) end
        questLocations.Pulse(pulse, known)
        return
    end

    minimapLayout, layout.player, layout.arrived = layout, nil, nil
    EnsureMarkers(minimapMarkers, #route, Minimap, nil, embedded)
    local cosine, sine = math.cos(facing), math.sin(facing)
    local lastX, lastY, used, previous = 0, 0, 0, returningFromGathering
    local occupied = minimapOccupied
    occupied.count = 0
    local sx, sy
    if info and info.atPlayer then
        sx, sy = 18, 0
    elseif info then
        local x, y = ProjectMinimapPin(join or info.station, player, radius, cosine, sine, lead)
        if x then
            sx, sy = x * hw, y * hh
            if sx * sx + sy * sy < 64 then sx = sx + 12 end
        end
    end
    if sx then
        SetTravelPin(minimapTravelPin, 1, Minimap, "CENTER", sx, sy, 1, info)
        overlay.Occupy(occupied, sx, sy)
    else SetTravelPin(minimapTravelPin, 1) end
    layout.dotScale, layout.gap, layout.trailColor = dotScale, gap, DB.options.trailColor
    local nextDot = gap / 2
    local function DrawLeg(x, y, color)
        if lastX and x then
            local ax, ay, bx, by = overlay.ClipLeg(lastX, lastY, x, y, 0.89)
            if ax then
                local dx, dy = (bx - ax) * hw, (by - ay) * hh
                local length = math.sqrt(dx * dx + dy * dy)
                local spacing = math.max(gap, length / 16)
                if lastX * lastX + lastY * lastY > 0.89 ^ 2 then nextDot = gap / 2 end
                local count = math.max(0, math.floor((length - nextDot) / spacing) + 1)
                EnsureDots(minimapDots, used + count, Minimap)
                for i = 1, count do
                    local t = (nextDot + (i - 1) * spacing) / length
                    ShowDot(minimapDots[used + i], Minimap, ax * hw + dx * t, ay * hh + dy * t,
                        color, DotAlpha(pulse, used + i, true), dotScale)
                end
                -- Keep the spacing from the player arrow through short terrain bends.
                nextDot = math.min(gap, nextDot + count * spacing - length)
                used = used + count
            end
        else nextDot = gap / 2 end
        lastX, lastY = x, y
    end
    if join and DB.options.trackerMapStops ~= 0 then
        local x, y = overlay.Project(join, player, radius, cosine, sine)
        DrawLeg(x, y, join.color)
    end
    overlay.BeginTokens(minimapMarkers)
    for index, stop in ipairs(route) do
        local marker = minimapMarkers[index]
        local x, y = overlay.Project(stop, player, radius, cosine, sine)
        marker.routeX, marker.routeY = x, y
        if x and x*x + y*y <= 1 then overlay.ReserveGiver(minimapMarkers, stop, x*hw, y*hh) end
    end
    for index, stop in ipairs(route) do
        local marker = minimapMarkers[index]
        local x, y = rawget(marker, "routeX"), rawget(marker, "routeY")
        if index <= trailLegs then
            local color = stop.partyColor or Gathering.LegColor(previous, stop)
            local bends = terrainLegs[index]
            for vertex, bend in ipairs(bends or EMPTY) do
                local bx, by = overlay.Project(bend, player, radius, cosine, sine)
                if bends.breaks and bends.breaks[vertex] then lastX, lastY, nextDot = bx, by, gap / 2
                else DrawLeg(bx, by, color) end
            end
            if stop.cityPath == "pending" then lastX, lastY, nextDot = x, y, gap / 2
            else DrawLeg(x, y, color) end
            if stop.spawnPlan and not stop.spawnPlan.searchArea then
                for _, bend in ipairs(stop.spawnPlan.path) do
                    local bx, by = overlay.Project(bend, player, radius, cosine, sine)
                    DrawLeg(bx, by, Gathering.LegColor(stop, stop))
                end
            end
            previous = stop
        end
        local distance = x and math.sqrt(x * x + y * y)
        if distance and (distance <= 0.89 or (index == 1 and not lead and not ridingTaxi)) then
            if marker.stop ~= stop then SetRouteMarker(marker, stop, index, embedded) end
            local scale = distance > 0.89 and 0.89 / distance or 1
            x, y = x * scale * hw, y * scale * hh
            local half = math.ceil(marker.diameter / 2)
            local ax, ay = overlay.BesideGiver(minimapMarkers, x, y, half,
                half-hw, half-hh, hw-half, hh-half, occupied, true)
            if ax then x, y = ax, ay end
            marker:ClearAllPoints()
            marker:SetPoint("CENTER", Minimap, "CENTER", x, y)
            ShowHearthBadge(marker, hearthAfter, x, y, hw, hh, occupied)
            overlay.PaintElevation(marker, stop, player, x, y, hw, hh, occupied)
            if marker.onFloor then
                layout.arrived = layout.arrived or {}
                for _, id in ipairs(stop.questIDs) do layout.arrived[id] = true end
            end
            questLocations.DrawPing(marker, stop)
            marker:Show()
            RefreshRouteTooltip(marker)
            overlay.Occupy(occupied, x, y, math.ceil(marker.diameter / 2) + 1, stop.questIDs)
        else
            marker:Hide()
            marker.stop = nil
        end
    end
    local bx, by
    if bind and opacity > 0 then bx, by = ProjectMinimapPin(bind.station, player, radius, cosine, sine, true) end
    if bx then
        bx, by = bx * hw, by * hh
        local half = size / 2
        if bx * bx + by * by < (8 + half) ^ 2 or not overlay.HasSpace(bx, by, occupied, half) then
            bx, by = overlay.ItemBadgePosition(bx, by, hw, hh, size, size)
        end
        -- Scale the entire pin so the pulsing glow and mouse area follow the icon.
        SetTravelPin(minimapBindPin, 1, Minimap, "CENTER", bx, by, size / 16, bind, pulse)
        minimapBindPin[1]:SetAlpha(opacity / 100)
        overlay.Occupy(occupied, bx, by, half + 10)
    else
        SetTravelPin(minimapBindPin, 1)
    end
    for index = used + 1, #minimapDots do minimapDots[index]:Hide() end
    local chestCount = 0
    for _, point in ipairs(treasures) do
        local x, y = ProjectMinimapPin(point, player, radius, cosine, sine, false)
        if x then
            x, y = x * hw, y * hh
            if x*x + y*y < 16^2 or not overlay.HasSpace(x, y, occupied, 7) then
                x, y = overlay.ItemBadgePosition(x, y, hw, hh, 14, 14)
            end
            chestCount = chestCount + 1
            SetTravelPin(treasurePins, chestCount, Minimap, "CENTER", x, y, .875, point)
            overlay.Occupy(occupied, x, y, 7)
        end
    end
    for i = chestCount + 1, #treasurePins do treasurePins[i]:Hide() end
    layout.treasures = treasures
    overlay.UpdateRecipes(recipeSites, player, radius, cosine, sine, hw, hh, occupied)
    layout.recipes = recipeSites
    overlay.Update(points, player, radius, cosine, sine, hw, hh, occupied, routedQuests, gathering, routedGathering,
        servicePoints, known, size, opacity, minimapMarkers.sizes, minimapMarkers.signs)
    questLocations.Pulse(pulse, known)

    layout.player, layout.radius, layout.facing, layout.hw, layout.hh = player, radius, facing, hw, hh
    layout.route, layout.terrainLegs, layout.trailLegs = route, terrainLegs, trailLegs
    layout.info, layout.lead, layout.taxi, layout.bind = info, lead, ridingTaxi, bind
    layout.hearthAfter = hearthAfter
    layout.points, layout.gathering, layout.services = points, gathering, servicePoints
    layout.known, layout.size, layout.opacity = known, size, opacity
    layout.dots, layout.bindVisible = used, bx ~= nil
end

UpdateMinimapRoute = Profiler.Wrap("Minimap redraw", UpdateMinimapRoute)

local function CoordinatesOnMap(stop, mapID, preview)
    if stop.mapID == mapID and stop.x and stop.y then return stop.x, stop.y end
    if preview and preview.Project and preview.art ~= preview.homeArt then
        local x, y = preview:Project(stop)
        if x then return x, y end
    end
    if stop.continentID and stop.worldX and stop.worldY and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local ok, projectedMap, position = pcall(C_Map.GetMapPosFromWorldPos, stop.continentID,
            CreateVector2D(stop.worldX, stop.worldY), mapID)
        if ok and projectedMap == mapID and position and position.GetXY then return position:GetXY() end
    end
end

local function Finite(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
        and value > -math.huge and value < math.huge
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

-- Some zones expose world positions but no rectangle on their continent.
function addon.Tracker.ParentBounds(id, parent)
    local project = MakeTrailProjection(parent)
    if not project then return end
    local x, y = project(MapPosition(id, .25, .25))
    local u, v = project(MapPosition(id, .75, .75))
    if x and u then
        local dx, dy = (u - x) / 2, (v - y) / 2
        return x - dx, u + dx, y - dy, v + dy
    end
end

local function ClipToMap(a, b)
    local dx, dy = b.x - a.x, b.y - a.y
    if dx == 0 and dy == 0 then return end
    if OnCanvas(a.x, a.y) and OnCanvas(b.x, b.y) then return a.x, a.y, b.x, b.y, false end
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

-- The game owns and reuses quest pins. Leave them in its pool and restore
-- their appearance and input as soon as a number no longer represents them.
local function SetPinInput(pin, clicks, motion)
    if pin.SetMouseClickEnabled and pin.SetMouseMotionEnabled then
        pin:SetMouseClickEnabled(clicks)
        pin:SetMouseMotionEnabled(motion)
    else
        pin:EnableMouse(clicks or motion)
    end
end

local function ReplaceWorldObjectives(map, numbered)
    local styles = _G.POIButtonUtil and _G.POIButtonUtil.Style
    if numbered and next(numbered) and styles and styles.QuestInProgress and map.EnumeratePinsByTemplate then
        for pin in map:EnumeratePinsByTemplate("QuestPinTemplate") do
            if not pin:IsForbidden() and pin:IsVisible() and not (pin.IsProtected and pin:IsProtected()) then
                local id, style = pin:GetQuestID(), pin:GetStyle()
                if Finite(id) and numbered[id] and (not issecretvalue or not issecretvalue(style))
                    and style == styles.QuestInProgress then
                    local saved = hiddenObjectives[pin]
                    if not saved then
                        local clicks, motion = pin:IsMouseEnabled(), pin:IsMouseEnabled()
                        if pin.IsMouseClickEnabled then clicks = pin:IsMouseClickEnabled() end
                        if pin.IsMouseMotionEnabled then motion = pin:IsMouseMotionEnabled() end
                        saved = {alpha=pin:GetAlpha(), clicks=clicks, motion=motion}
                        hiddenObjectives[pin] = saved
                    end
                    saved.keep = true
                    if pin:GetAlpha() ~= 0 then pin:SetAlpha(0) end
                    if pin:IsMouseEnabled() then SetPinInput(pin, false, false) end
                end
            end
        end
    end
    for pin, saved in pairs(hiddenObjectives) do
        if saved.keep then
            saved.keep = nil
        elseif not pin:IsForbidden() and not (pin.IsProtected and pin:IsProtected()) then
            if pin:GetAlpha() == 0 then pin:SetAlpha(saved.alpha) end
            if not pin:IsMouseEnabled() then SetPinInput(pin, saved.clicks, saved.motion) end
            hiddenObjectives[pin] = nil
        end
    end
end

-- Keep map projections and frame pools independent. Browsing or closing the
-- world map must never reparent the route shown inside the tracker.
local function NewMapOverlay()
    return { markers = {}, dots = {}, travel = {}, bind = {}, treasure = {}, join = {} }
end

local worldOverlay, trackerOverlay = NewMapOverlay(), NewMapOverlay()

-- Share a pinned destination across both maps. Follow its quest through
-- route reordering rather than pinning the pooled button or its index.
function addon.Tracker.ToggleTokenGlow(map, token)
    if token.stop.movedDestination and _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
        questLocations.SetDestination(token.stop, nil)
        return
    end
    local clear = QuestLoomRouter.SameWaypoint(questLocations.pinnedStop, token.stop)
    if clear then questLocations.pinnedStop = nil
    else questLocations.pinnedStop = token.stop end
    questLocations.pinnedRoute = not clear and route or nil
    token.suppressGlow = clear
    addon.Tracker.RedrawRouteMap(map)
    if hoveredRouteMarker == token then ShowRouteTooltip(token) end
end

function questLocations.MapFocus(expanded, map, preview)
    local marker = hoveredRouteMarker
    if marker and marker:GetParent() == map and map.CursorToken and map:CursorToken() ~= marker then marker = nil end
    if marker and not preview and marker:GetParent() ~= map:GetParent() then marker = nil end
    local stop = marker and not rawget(marker, "suppressGlow") and marker.stop
    local rowID = preview and not stop and addon.Tracker.HoveredQuest and addon.Tracker.HoveredQuest()
    local pinned = questLocations.pinnedStop
    if pinned and questLocations.pinnedRoute ~= route then
        questLocations.pinnedStop, questLocations.pinnedRoute = nil, nil
        for _, candidate in ipairs(route) do
            if QuestLoomRouter.SameWaypoint(pinned, candidate) then
                questLocations.pinnedStop, questLocations.pinnedRoute = candidate, route
                break
            end
        end
        pinned = questLocations.pinnedStop
    end
    -- Pinning the current preview or moving off it reuses its site lookup.
    if not stop and not rowID then stop = pinned end
    if pinned == stop then pinned = nil end
    local key = stop and stop.questIDs or rowID
    if not key then return end
    -- Both maps can be visible while the header previews a second quest.
    -- Keep that combined lookup separate from the pinned quest alone.
    local cache = questLocations.hover or {}
    questLocations.hover = cache
    local slot = pinned and "combined" or "single"
    local hover = cache[slot]
    if hover and hover.key == key and hover.pinned == pinned and hover.expanded == expanded then return hover end
    hover = {key=key, pinned=pinned, expanded=expanded, focus={}}
    cache[slot] = hover
    local active = addon.QuestItems.GetActiveQuests() or EMPTY
    local function Include(id)
        if active[id] then
            hover.focus[id] = true
            if not expanded[id] then
                if not hover.selected then
                    hover.selected = {}
                    for open in pairs(expanded) do hover.selected[open] = true end
                end
                hover.selected[id] = true
            end
        end
    end
    if pinned then for _, id in ipairs(pinned.questIDs) do Include(id) end end
    if stop then for _, id in ipairs(stop.questIDs) do Include(id) end
    elseif rowID then Include(rowID) end
    return hover
end

local function UpdateWorldMapRoute(pulse, preview, getPlayer)
    local overlay = preview and trackerOverlay or worldOverlay
    local worldMapMarkers, worldMapDots = overlay.markers, overlay.dots
    local worldTravelPins, worldBindPin = overlay.travel, overlay.bind
    if preview then preview.pinOverlay = overlay end
    local mapFrame = WorldMapFrame
    local mapID = preview and preview.art.id or mapFrame and mapFrame.IsShown and mapFrame:IsShown()
        and mapFrame.GetMapID and mapFrame:GetMapID()
    local canvas = preview or mapID and mapFrame.GetCanvas and mapFrame:GetCanvas()
    if not canvas or canvas:GetWidth() <= 0 or canvas:GetHeight() <= 0 then
        if not preview then ReplaceWorldObjectives() end
        if overlay.layer and overlay.mapID then
            addon.DrawTrackerSites(overlay.layer, nil)
            overlay.layer:Hide()
        end
        overlay.mapID, overlay.project = nil, nil
        SetTravelPin(worldBindPin, 1)
        SetTravelPin(overlay.join, 1)
        for _, pin in pairs(worldTravelPins) do pin:Hide() end
        for _, pin in ipairs(overlay.treasure) do pin:Hide() end
        for _, marker in ipairs(worldMapMarkers) do marker:Hide() end
        for i = 1, overlay.usedDots or 0 do worldMapDots[i]:Hide() end
        overlay.usedDots = 0
        return
    end
    -- Pin frames are pooled by route number. Keep this map stable while
    -- dragging so a rerank cannot reassign the pressed button before drop.
    local activeLayer = preview or overlay.layer
    if activeLayer and activeLayer.movingToken and overlay.mapID == mapID and routeEnabled then return end
    local zoom = preview and 1 or canvas.GetScale and canvas:GetScale()
    if not Finite(zoom) or zoom <= 0 then zoom = mapFrame.GetCanvasScale and mapFrame:GetCanvasScale() end
    if not Finite(zoom) or zoom <= 0 then zoom = 1 end
    local markerScale = 1 / zoom
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    local chestCount = 0
    for _, point in ipairs(treasures) do
        local x, y = CoordinatesOnMap(point, mapID, preview)
        if OnCanvas(x, y) then
            chestCount = chestCount + 1
            SetTravelPin(overlay.treasure, chestCount, canvas, "TOPLEFT", x * width, -y * height, markerScale * .875, point)
        end
    end
    for i = chestCount + 1, #overlay.treasure do overlay.treasure[i]:Hide() end
    local limit = preview and preview.stopLimit or QuestLoomRouter.NormalizeTrailLegs(DB and DB.options.trackerMapStops)
    local waypointAlpha = preview and preview.waypointAlpha or 1
    local showWaypoints = waypointAlpha > 0 and (preview or not DB or DB.options.worldMapWaypoints ~= false)
    if not showWaypoints then limit = 0 end
    local stopCount = type(limit) == "number" and math.min(limit, #route) or #route
    local expanded = DB and addon.Tracker.ExpandedQuests() or EMPTY
    local bind = showWaypoints and not preview and bindAdvice and bindAdvice.pin
    local bx, by
    if bind then bx, by = CoordinatesOnMap(bind.station, mapID) end
    local showBind, bindOffset = OnCanvas(bx, by), 0
    local numbered = not preview and routeEnabled and stopCount > 0 and {}
    local pinCount = showWaypoints and travelPins and #travelPins or 0
    local hearthAfter = QuestLoomRouter.HearthDeparture(travelAdvice)
    while pinCount > 0 and travelPins[pinCount].leg > math.max(1, stopCount) do pinCount = pinCount - 1 end
    local join = limit ~= 0 and questLocations.join
    local trailLegs = routeEnabled and not join and VisibleTrailLegs(limit) or 0
    local player = DB and (getPlayer or PlayerPosition)()
    local layer = preview
    if not preview and DB then
        layer = overlay.layer
        if not layer then
            layer = addon.CreateWorldRouteLayer(canvas)
            SetWorldLayer(layer, canvas, false, -3)
            overlay.layer, addon.Tracker.worldRouteMap = layer, layer
        elseif layer:GetParent() ~= canvas then
            layer:SetParent(canvas)
            layer:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
            SetWorldLayer(layer, canvas, false, -3)
        end
        if layer.zoom ~= zoom or layer:GetWidth() ~= width * zoom or layer:GetHeight() ~= height * zoom then
            layer.zoom = zoom
            layer:SetScale(markerScale)
            layer:SetSize(width * zoom, height * zoom)
        end
        if layer.art.id ~= mapID then
            local info = C_Map.GetMapInfo(mapID)
            local types = Enum and Enum.UIMapType or EMPTY
            layer.overview = info and (info.mapType == (types.Continent or 2) or info.mapType == (types.World or 1))
        end
        layer.art.id, layer.showGuild = mapID, DB.options.showGuildLocations == true
        layer:Show()
    end
    local embedded = preview and MinimapEmbedded() or false
    EnsureMarkers(worldMapMarkers, stopCount, canvas, layer, embedded)
    if preview then preview.tokens, preview.tokenCount = worldMapMarkers, routeEnabled and stopCount or 0 end
    local hover = layer and routeEnabled and questLocations.MapFocus(expanded, layer, preview)
    if layer then
        local zone = preview and preview.levels and preview.levels[1].art.id or mapID
        local selected = hover and hover.selected or expanded
        local sites = player and selected ~= EMPTY and questLocations.Get(player, selected, zone, selected ~= expanded and hover)
        if preview then
            addon.DrawSkillTracking(preview, player, MapPosition, CoordinatesOnMap, addon.MinimapOverlay.ViewRadius(),
                DB.options.hidePossibleGathering)
        end
        local focus = hover and hover.focus
        if not focus and preview and routeEnabled and expanded ~= EMPTY and DB.options.keepQuestAreaHighlights then
            focus = expanded
        end
        addon.DrawTrackerQuestArea(layer, zone, focus, DB.options.questAreaColor, DB.options.questAreaOpacity)
        addon.DrawTrackerSites(layer, sites, CoordinatesOnMap, DB.options.questIconSize, DB.options.questIconOpacity,
            worldMapMarkers.sizes, focus)
        local x, y
        if player then x, y = CoordinatesOnMap(player, mapID, layer) end
        if not OnCanvas(x, y) then x, y = nil, nil end
        if preview then
            if x then
                preview.player:SetPoint("CENTER", preview, "TOPLEFT", x * preview:GetWidth(), -y * preview:GetHeight())
                preview.player:Show()
            else
                preview.player:Hide()
            end
        end
        if layer.TrackUnits then
            layer.regionAlpha = preview and (1 - waypointAlpha) or (layer.overview and showWaypoints and 1 or 0)
            layer.questRegions = layer.regionAlpha > 0 and questLocations.Regions() or nil
            layer:TrackUnits(x, y, player)
        end
    end
    for index = 1, pinCount do
        local info = travelPins[index]
        local point = info.atPlayer and player or info.station
        local x, y
        if point then x, y = CoordinatesOnMap(point, mapID, preview) end
        if OnCanvas(x, y) then
            local travelScale = preview and .78 or markerScale
            local offset = info.atPlayer and (y < .5 and -18 or 18) * travelScale or 0
            SetTravelPin(worldTravelPins, index, canvas, "TOPLEFT", canvas:GetWidth() * x,
                -canvas:GetHeight() * y + offset, travelScale, info)
            if preview then worldTravelPins[index]:SetAlpha(waypointAlpha) end
        elseif worldTravelPins[index] then worldTravelPins[index]:Hide() end
    end
    -- A map can show a landing without the departure, so the pool may have gaps.
    for index, pin in pairs(worldTravelPins) do if index > pinCount then pin:Hide() end end
    if mapID ~= overlay.mapID then overlay.mapID, overlay.project = mapID, nil end
    local triedProjection
    local function TrailPoint(stop, x, y)
        if not Finite(x) or not Finite(y) then
            if not stop.continentID then return end
            if not overlay.project and not triedProjection then
                overlay.project, triedProjection = MakeTrailProjection(mapID), true
            end
            if not overlay.project then return end
            x, y = overlay.project(stop)
        end
        if Finite(x) and Finite(y) then
            if stop.mapID == mapID and stop.x == x and stop.y == y then return stop end
            return { x = x, y = y }
        end
    end
    local points = (join or trailLegs > 0) and {}
    -- Spawn icons can yield to native tooltips. Only numbers directly
    -- over a native quest giver pass their input through to the game.
    local nativeHover = not preview and DB and PartyPlan.RouteOptions(DB.options).keepQuestAreaHighlights and not (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
    if not preview and layer and layer.sitePins then
        for _, pin in ipairs(layer.sitePins) do
            if not pin.point then break end
            SetMarkerHover(pin, not nativeHover)
        end
    end
    if points and player then
        points[0] = TrailPoint(player, CoordinatesOnMap(player, mapID, layer))
    end
    if join then
        points.join = TrailPoint(join, CoordinatesOnMap(join, mapID, layer))
    end
    addon.MinimapOverlay.BeginTokens(worldMapMarkers)
    -- Native hand-ins can differ from our suggested position, especially
    -- after dragging. Keep their buttons accessible even for unrelated stops.
    local styles = _G.POIButtonUtil and _G.POIButtonUtil.Style
    local signs = worldMapMarkers.signs
    local hasSites = layer and layer.sitePins and layer.sitePins[1] and layer.sitePins[1].point
    if not preview and (numbered or hasSites) and styles and mapFrame.EnumeratePinsByTemplate then
        for pin in mapFrame:EnumeratePinsByTemplate("QuestPinTemplate") do
            if not pin:IsForbidden() and pin:IsVisible() and pin.GetPosition then
                local style = pin:GetStyle()
                if (not issecretvalue or not issecretvalue(style)) and style
                    and (style == styles.QuestComplete or style == styles.QuestAvailable or style == styles.QuestOffer) then
                    local x, y = pin:GetPosition()
                    if Finite(x) and Finite(y) and OnCanvas(x, y) then
                        local site = addon.MinimapOverlay.Occupy(worldMapMarkers.givers, width * zoom * x, height * zoom * y, 14)
                        site.turnIn, site.pickup, site.native = style == styles.QuestComplete, style ~= styles.QuestComplete, true
                        addon.MinimapOverlay.Occupy(signs, site.x, site.y, 6)
                    end
                end
            end
        end
    end
    for index = 1, stopCount do
        local marker = worldMapMarkers[index]
        local x, y = CoordinatesOnMap(route[index], mapID, layer)
        marker.routeX, marker.routeY = x, y
        if OnCanvas(x, y) then
            addon.MinimapOverlay.ReserveGiver(worldMapMarkers, route[index], width * zoom * x, height * zoom * y, marker)
        end
    end
    local giverAlpha = addon.MinimapOverlay.GiverAlpha(pulse)
    for index = 1, stopCount do
        local stop, marker = route[index], worldMapMarkers[index]
        if marker:GetParent() ~= canvas then
            -- Header pins are pooled. A replacement viewport needs its own
            -- input callbacks and camera coordinates on every reused pin.
            if rawget(marker, "cancelDrag") then marker.cancelDrag() end
            marker:SetParent(canvas)
            if preview then
                marker:SetFrameLevel(canvas:GetFrameLevel() + 5)
                if preview.BindToken then preview:BindToken(marker) end
            else
                SetWorldLayer(marker, canvas, false)
            end
        end
        local x, y = rawget(marker, "routeX"), rawget(marker, "routeY")
        if index <= trailLegs then points[index] = TrailPoint(stop, x, y) end
        if routeEnabled and OnCanvas(x, y) then
            if preview then
                marker.previewQuests = expanded
                marker:SetAlpha(waypointAlpha)
            end
            SetRouteMarker(marker, stop, index, embedded)
            if layer then
                local focus = hover and (hover.key == stop.questIDs or hover.pinned == stop)
                if hover and not focus then
                    for _, id in ipairs(stop.questIDs) do
                        if hover.focus[id] then focus = true break end
                    end
                end
                addon.SetTrackerGlow(marker, focus, marker.diameter)
                if preview then addon.MinimapOverlay.PaintElevation(marker, stop, player or EMPTY, x) end
            end
            ShowHearthBadge(marker, hearthAfter, x)
            if showBind and bindOffset == 0 and ((x - bx) * width * zoom) ^ 2 + ((y - by) * height * zoom) ^ 2 < 18 ^ 2 then
                bindOffset = (by < .06 and -20 or 20) * markerScale
            end
            if numbered then
                for _, id in ipairs(stop.questIDs) do numbered[id] = true end
            end
            if marker.worldMapScale ~= markerScale then
                marker:SetScale(markerScale)
                marker.worldMapScale = markerScale
            end
            local px, py = width * zoom * x, height * zoom * y
            local overNative
            px, py, overNative = addon.TrackerTokenPosition(layer, worldMapMarkers, index, px, py, expanded)
            addon.MinimapOverlay.FadeGiver(marker, giverAlpha, overNative)
            if marker.giverSign and waypointAlpha > 0 then addon.MinimapOverlay.Occupy(signs, px, py, 6) end
            local interactive = not overNative
            if marker.routeHoverEnabled ~= interactive then
                marker:EnableMouse(interactive)
                SetMarkerHover(marker, interactive)
            end
            if not layer or layer.movingToken ~= marker then
                marker:ClearAllPoints()
                marker:SetPoint("CENTER", canvas, "TOPLEFT", px, -py)
            end
            questLocations.DrawPing(marker, stop)
            marker:Show()
            RefreshRouteTooltip(marker)
        else
            marker.previewX, marker.previewQuests = false, false
            marker:Hide()
        end
    end
    if not preview then ReplaceWorldObjectives(mapFrame, numbered) end
    if layer and DB then
        if hasSites then addon.MinimapOverlay.FadeNPCs(layer, signs, giverAlpha) end
        local services, shops = addon.MinimapServices.WorldPoints(mapID, player, DB.options, MapPosition, routeEnabled)
        addon.MinimapOverlay.WorldServices(layer, services, shops, CoordinatesOnMap, preview)
    end
    if showBind then
        SetTravelPin(worldBindPin, 1, canvas, "TOPLEFT", bx * width, -by * height + bindOffset, markerScale, bind, pulse)
    else
        SetTravelPin(worldBindPin, 1)
    end
    local crown = join and points.join
    if crown and OnCanvas(crown.x, crown.y) then
        -- Leave the leader's live party portrait visible below the crown.
        SetTravelPin(overlay.join, 1, canvas, "TOPLEFT", crown.x * width,
            -crown.y * height + 15 * markerScale, markerScale, join)
        overlay.join[1]:SetAlpha(waypointAlpha)
    else
        SetTravelPin(overlay.join, 1)
    end
    if not points then
        for i = 1, overlay.usedDots or 0 do worldMapDots[i]:Hide() end
        overlay.usedDots = 0
        return
    end
    -- Carry the distance to the next dot across bends. Several short terrain
    -- segments should look like one trail, even on a zoomed-out zone map.
    local gap = 10 * (DB and DB.options.trailSpacing or 100) / 100
    local dotScale = (DB and DB.options.trailSize or 100) / 100 / zoom
    -- The header canvas can be many screens wide. Keep a margin for
    -- camera motion between ticks, and count hidden dots for pulse phase.
    local left, right, bottom, top
    if preview and preview.layer then
        local x, y, w, h = addon.TrackerViewportBounds(preview)
        left, right = x - width / 2 - 32, x + w - width / 2 + 32
        bottom, top = height / 2 - y - h - 32, height / 2 - y + 32
    end
    local used, phase, nextDot = 0, 0, gap / 2
    local function DrawLeg(a, b, color)
        if not a or not b then
            nextDot = gap / 2
            return
        end
        local x1, y1, x2, y2, clipped = ClipToMap(a, b)
        if not x1 then return end
        local dx, dy = (x2 - x1) * width, (y1 - y2) * height
        local length = math.sqrt(dx * dx + dy * dy) * zoom
        if length == 0 then return end
        -- Bound the pool on exceptionally long or highly magnified segments.
        local spacing = math.max(gap, length / 96)
        if not OnCanvas(a.x, a.y) then nextDot = gap / 2 end
        if clipped and length < nextDot then nextDot = length * .5 end
        local count = math.max(0, math.floor((length - nextDot) / spacing) + 1)
        local ox, oy = (x1 - .5) * width, (.5 - y1) * height
        if not left or (math.max(ox, ox+dx) >= left and math.min(ox, ox+dx) <= right
            and math.max(oy, oy+dy) >= bottom and math.min(oy, oy+dy) <= top) then
            for i = 1, count do
                local t = (nextDot + (i - 1) * spacing) / length
                local x, y = ox + dx * t, oy + dy * t
                if not left or (x >= left and x <= right and y >= bottom and y <= top) then
                    used = used + 1
                    if not worldMapDots[used] then EnsureDots(worldMapDots, used, canvas) end
                    ShowDot(worldMapDots[used], canvas, x, y, color, waypointAlpha * DotAlpha(pulse, phase + i), dotScale)
                end
            end
        end
        nextDot = math.min(gap, nextDot + count * spacing - length)
        phase = phase + count
    end
    local previous = points[0]
    if join then DrawLeg(previous, crown, join.color) end
    for index = 1, trailLegs do
        local stop, point = route[index], points[index]
        local color = stop.partyColor or Gathering.LegColor(index == 1 and returningFromGathering or route[index - 1], stop)
        -- Break the preview trail when one end cannot be projected onto this map.
        local bends = (not preview or previous and point) and terrainLegs[index]
        for vertex, bend in ipairs(bends or EMPTY) do
            local nextPoint = TrailPoint(bend, CoordinatesOnMap(bend, mapID, layer))
            if bends.breaks and bends.breaks[vertex] then
                nextDot = gap / 2
            else
                DrawLeg(previous, nextPoint, color)
            end
            previous = nextPoint
        end
        if stop.cityPath == "pending" then nextDot = gap / 2
        else DrawLeg(previous, point, color) end
        previous = point
        if (not preview or point) and stop.spawnPlan and not stop.spawnPlan.searchArea then
            for _, bend in ipairs(stop.spawnPlan.path) do
                local nextPoint = TrailPoint(bend, CoordinatesOnMap(bend, mapID, layer))
                DrawLeg(previous, nextPoint, Gathering.LegColor(stop, stop))
                previous = nextPoint
            end
        end
    end
    for index = used + 1, overlay.usedDots or 0 do worldMapDots[index]:Hide() end
    overlay.usedDots = used
end

local UpdateTrackerMap = Profiler.Wrap("Tracker map redraw", UpdateWorldMapRoute)
function addon.Tracker.RedrawRouteMap(map)
    if map == worldOverlay.layer then UpdateWorldMapRoute(GetTime() * 4)
    else UpdateTrackerMap(GetTime() * 4, map) end
end
UpdateWorldMapRoute = Profiler.Wrap("World map redraw", UpdateWorldMapRoute)
local DrawRouteMaps = Profiler.Wrap("Map overlay refresh", function(pulse)
    local now = GetTime()
    -- Share one sample across visible maps and alerts in this tick only.
    -- An immediate redraw after a drag or zone change gets a fresh sample.
    local sampled, position
    local function GetPlayer()
        if not sampled then position, sampled = PlayerPosition(), true end
        return position
    end
    local player = DB and (DB.options.treasureRange > 0 and (LibQuestieDB or _G.ForeverDBAPI)
        or DB.options.bookAlertSound and DB.options.bookAlertRange > 0) and GetPlayer()
    treasures = Gathering.GetTreasures(player, MapPosition, now)
    if addon.LibraryBooks then addon.LibraryBooks.CheckAlerts(player, now) end
    local join = questLocations.join
    if addon.WaypointArrow and DB and DB.options.waypointArrow and routeEnabled and not ridingTaxi and (join or route[1]) then
        local advice = not join and travelAdvice and travelAdvice.index == 1 and travelAdvice or nil
        addon.WaypointArrow.Update(GetPlayer(), join or route[1], not join and terrainLegs[1] or nil, advice)
    elseif addon.WaypointArrow then
        addon.WaypointArrow.Hide()
    end
    UpdateMinimapRoute(pulse, player, GetPlayer)
    addon.MinimapOverlay.UpdateGatheringTooltip()
    UpdateWorldMapRoute(pulse, nil, GetPlayer)
    local preview = addon.Tracker.routeMap
    if preview and preview:IsVisible() then UpdateTrackerMap(pulse, preview, GetPlayer)
    elseif preview and preview.dungeonView and preview.dungeonView:IsVisible() then preview.dungeonView:RefreshDungeon() end
end)

local routeVisualUpdater = CreateFrame("Frame")
routeVisualUpdater:SetScript("OnUpdate", function(_, elapsed)
    markerElapsed = markerElapsed + elapsed
    if markerElapsed < 0.1 then return end
    markerElapsed = 0
    addon.DungeonRun.Tick()
    DrawRouteMaps(GetTime() * 4)
end)

local function WorldDistanceSq(player, stop)
    if player and stop and stop.continentID and player.continentID == stop.continentID
        and stop.worldX and stop.worldY and player.worldX and player.worldY then
        local dx, dy = player.worldX - stop.worldX, player.worldY - stop.worldY
        return dx * dx + dy * dy
    end
end

local function EnsureDB()
    if type(QuestLoomDB) ~= "table" then QuestLoomDB = {} end
    if type(QuestLoomAccount) ~= "table" then QuestLoomAccount = {} end
    DB = QuestLoomDB
    addon.CharacterStorage.Init(QuestLoomAccount)
    addon.CharacterStorage.BindOptions(DB)
    if type(DB.skipped) ~= "table" then DB.skipped = {} end
    if type(DB.questGiverElevations) ~= "table" then DB.questGiverElevations = {} end
    if type(DB.gatheringSpawns) ~= "table" then DB.gatheringSpawns = {} end
    Gathering.SetRecordedSpawns(DB.gatheringSpawns)
    DB.options.danceOnLevelUp = DB.options.danceOnLevelUp == true
    if type(DB.options.minimapServices) ~= "table" then DB.options.minimapServices = {} end
    if DB.options.minimapServices.mailbox == nil then DB.options.minimapServices.mailbox = true end
    if type(DB.options.preferGameWaypoints) ~= "table" then DB.options.preferGameWaypoints = {} end
    if type(DB.options.objectiveZones) ~= "table" then DB.options.objectiveZones = {} end
    if type(DB.options.customRoute) ~= "table" then DB.options.customRoute = nil end
    if QuestLoomRouter.DifficultyRank(DB.options.questDifficulty) == 0 then DB.options.questDifficulty = nil end
    DB.options.gatheringEstimates = nil
    if DB.options.includeDungeonQuests == nil then DB.options.includeDungeonQuests = true end
    if not addon.QuestieLocations.DungeonLabel(DB.options.dungeonFocus) then DB.options.dungeonFocus = nil end
    if DB.options.minimapInterests == nil then DB.options.minimapInterests = true end
    DB.options.minimapQuests = nil -- Replaced by live tracker expansion.
    DB.options.questIconSize = math.max(8, math.min(32, tonumber(DB.options.questIconSize) or 14))
    DB.options.questIconOpacity = math.max(0, math.min(100, tonumber(DB.options.questIconOpacity) or 85))
    if DB.options.keepQuestAreaHighlights == nil then DB.options.keepQuestAreaHighlights = true end
    if DB.options.gatheringPins == nil then DB.options.gatheringPins = true end
    DB.options.gatheringTypes = nil
    Gathering.Configure(DB.options)
    addon.FishingWeapons.Init(DB.options, PlayerPosition, WorldDistanceSq, DB)
    if DB.options.gatheringDetours == nil then DB.options.gatheringDetours = true end
    QuestLoomRouter.SetTerrain(Terrain)
    if Terrain then
        if type(DB.terrainPaths) ~= "table" then DB.terrainPaths = {} end
        if DB.options.terrainRouting == nil then DB.options.terrainRouting = true end
        if DB.options.terrainLearn == nil then DB.options.terrainLearn = true end
        Terrain.Init(DB.terrainPaths, DB.options, MapPosition, function() terrainDirty = true end)
    end
end

WorldPosition = function(mapID, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, continentID, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if not ok or (issecretvalue and (issecretvalue(continentID) or issecretvalue(pos))) or not pos or not pos.GetXY then return nil end
    local wx, wy = pos:GetXY()
    if issecretvalue and (issecretvalue(wx) or issecretvalue(wy)) then return nil end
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
    local indoors = IsIndoors and IsIndoors()
    local hidden = issecretvalue and issecretvalue(indoors)
    player.indoors = hidden or indoors
    player.knownIndoors = not hidden and indoors == true
    player.elevation, player.elevationMap = addon.MinimapOverlay.UnitElevation("player")
    if addon.CityPaths then addon.CityPaths.TrackPlayer(player) end
    return player
end

local function QuestWaypointOnMap(questID, mapID)
    if mapID and C_QuestLog.GetNextWaypointForMap then
        local ok, x, y = pcall(C_QuestLog.GetNextWaypointForMap, questID, mapID)
        if ok and (not issecretvalue or not issecretvalue(x)) then
            if type(x) == "table" then y, x = x.y, x.x end
            if (not issecretvalue or not (issecretvalue(x) or issecretvalue(y)))
                and type(x) == "number" and type(y) == "number" then return mapID, x, y end
        end
    end
end

QuestWaypointOnMap = Profiler.Wrap("Read objectives on a map", QuestWaypointOnMap)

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
    return QuestWaypointOnMap(questID, mapHint)
end

NextQuestWaypoint = Profiler.Wrap("Read native quest waypoint", NextQuestWaypoint)

-- Combat temporarily makes a ready Hearthstone unusable. Keep the entire
-- itinerary until regen, including timers queued just before the pull.
local combatActive, resumePending
local function PlanningPaused()
    return combatActive or Hearthstone.InCombat()
end

local function GetQuestPOIs(mapID, readOnly)
    if not mapID or not C_QuestLog.GetQuestsOnMap then return {} end
    -- Only prime the shared POI context with the map closed and outside combat.
    local worldMap = WorldMapFrame
    local mapOpen = worldMap and worldMap.IsShown and worldMap:IsShown()
    if not readOnly and not mapOpen and C_QuestLog.SetMapForQuestPOIs then
        local current
        if C_QuestLog.GetMapForQuestPOIs then
            local ok, value = pcall(C_QuestLog.GetMapForQuestPOIs)
            if ok and (not issecretvalue or not issecretvalue(value)) then current = value end
        end
        if current ~= mapID and not PlanningPaused() then pcall(C_QuestLog.SetMapForQuestPOIs, mapID) end
    end
    local ok, pois = pcall(C_QuestLog.GetQuestsOnMap, mapID)
    if ok and type(pois) == "table" then return pois end
    return {}
end

GetQuestPOIs = Profiler.Wrap("Read quest pins from game", GetQuestPOIs)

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

-- One game POI may represent several objectives. Only infer an icon when
-- all unfinished objectives agree and no more specific source is known.
function questLocations.NativeKind(id)
    local rows = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    if (issecretvalue and issecretvalue(rows)) or type(rows) ~= "table" then return end
    local kind
    for _, row in ipairs(rows) do
        if (issecretvalue and issecretvalue(row)) or type(row) ~= "table" then return end
        if issecretvalue and (issecretvalue(row.finished) or issecretvalue(row.type)) then return end
        if row.finished == false then
            local value = addon.QuestieLocations.ObjectiveAction(row.type, row.text)
                or (row.type == "monster" or row.type == "killcredit") and "fight"
                or row.type == "item" and "loot"
            if not value or kind and kind ~= value then return end
            kind = value
        end
    end
    return kind
end

-- Cache world positions separately from route candidates. A quest can be filtered
-- out of the route, or routed to just one of many recorded objective sites.
function questLocations.Get(player, selected, mapID, cache)
    mapID = mapID or player.mapID
    cache = cache or questLocations
    if cache.selected ~= selected or not cache.points then
        cache.selected, cache.points = selected, {}
    end
    if cache.points[mapID] then return cache.points[mapID] end
    local active = addon.QuestItems.GetActiveQuests() or EMPTY
    local locations, points = addon.QuestieLocations, {single = {}, kinds = {}, creatures = {}}
    local pass = locations.NewObjectivePass(mapID, MapPosition)
    local pois, anchors, hasSites = GetQuestPOIs(mapID, true), {}, {}
    for _, poi in ipairs(pois) do
        if IsQuestID(poi.questID) and selected[poi.questID] and (not issecretvalue or not issecretvalue(poi.isQuestStart))
            and not poi.isQuestStart and Finite(poi.x) and Finite(poi.y) then
            anchors[poi.questID] = poi
        end
    end
    local function Add(id, zone, x, y, detail, kind, npcID, recorded)
        if not Finite(zone) or zone ~= mapID or not Finite(x) or not Finite(y) or not IsWaypoint(zone, x, y) then return end
        local point = MapPosition(zone, x, y)
        point.questID, point.label = id, active[id].title or ("Quest " .. id)
        point.native, point.detail = not detail, detail or "Game quest marker"
        point.questLocation, point.locationKind = true, kind or points.kinds[id]
        point.recorded = recorded
        point.npcID = npcID or points.creatures[id]
        points[#points + 1] = point
    end
    for id in pairs(selected) do
        if active[id] then
            local complete = C_QuestLog.IsComplete(id)
            if not issecretvalue or not issecretvalue(complete) then
                local zone, x, y = NextQuestWaypoint(id, mapID)
                if complete then
                    points.kinds[id] = "turnIn"
                    local giver = knownTurnIns[id] or locations.FindTurnIn(id, player, MapPosition)
                    local key = giver and (giver.giverKey or giver.giver) or locations.KnownTurnInGiver(id, mapID)
                    if giver and giver.npcID then points.creatures[id] = giver.npcID
                    elseif type(key) == "string" then points.creatures[id] = tonumber(key:match("^1:(%d+)$"))
                    elseif locations.QuestNPC then points.creatures[id] = locations.QuestNPC(id, "turnIn") end
                    if giver then Add(id, giver.mapID, giver.x, giver.y, "Known turn-in") end
                else
                    pass.anchor = anchors[id] or (zone == mapID and Finite(x) and Finite(y) and {x=x, y=y})
                    local sites, bounded = locations.GetObjectives(id, mapID, false, pass)
                    hasSites[id] = bounded and #sites > 0
                    local sharedKind = sites[1] and sites[1].locationKind
                    local creature, seen = sites[1] and sites[1].npcID, {}
                    for _, site in ipairs(sites) do
                        if site.locationKind ~= sharedKind then sharedKind = nil end
                        if site.npcID ~= creature then creature = nil end
                        local mob = site.mob and site.mob.label
                        local name = mob or site.name
                        if mob and not mob:find(site.name, 1, true) then name = mob .. " · " .. site.name end
                        local key = site.npcID and (site.npcID .. "/" .. site.x .. "/" .. site.y)
                        if not key or not seen[key] then
                            if key then seen[key] = true end
                            Add(id, site.mapID, site.x, site.y, name .. "\n" .. (addon.QuestieLocations.Source or "QuestieDB") .. " · recorded location",
                                site.locationKind, site.npcID, true)
                        end
                    end
                    local step = locations.RequiredItemStep(id, mapID)
                    if step then
                        points.kinds[id] = step.collect and "loot" or "interact"
                        Add(id, step.mapID, step.x, step.y, step.target)
                    else
                        points.kinds[id] = sharedKind or (#sites == 0 and questLocations.NativeKind(id) or nil)
                        if #sites == 0 and points.kinds[id] and locations.QuestNPC then
                            local anchor = pass.anchor
                            creature = locations.QuestNPC(id, "objective", anchor and {mapID=mapID, x=anchor.x, y=anchor.y})
                            if creature and points.kinds[id] == "loot" then points.kinds[id] = "fight" end
                        end
                        points.creatures[id] = creature
                    end
                end
                if not hasSites[id] then Add(id, zone, x, y) end
            end
        end
    end
    for _, poi in ipairs(pois) do
        local id = poi.questID
        if IsQuestID(id) and selected[id] and active[id] and not hasSites[id] and (not issecretvalue or not issecretvalue(poi.isQuestStart))
            and not poi.isQuestStart then Add(id, mapID, poi.x, poi.y) end
    end
    -- Prefer actual sites when the game also reports a general area marker.
    -- Two reports of the same NPC are still one destination.
    local sites = {}
    for _, point in ipairs(points) do
        local prior = sites[point.questID]
        if not prior or prior.native and not point.native then
            sites[point.questID] = point
        elseif prior.native == point.native and (point.recorded and point.npcID
            or prior.npcID ~= point.npcID or QuestLoomRouter.Distance(prior, point) > INTERACTION_RADIUS) then
            prior.multiple = true
        end
    end
    for _, point in ipairs(points) do
        local site = sites[point.questID]
        if not site.multiple and site.native == point.native then
            point.single, points.single[point.questID] = true, true
        end
    end
    cache.points[mapID] = points
    return points
end

questLocations.Get = Profiler.Wrap("Collect quest map sites", questLocations.Get)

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
            stop.offeredLevel = quest.questLevel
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

local function ReadActiveQuestRows(focus)
    local entryCount, questCount = C_QuestLog.GetNumQuestLogEntries()
    if type(entryCount) == "table" then
        questCount = entryCount.numQuests
        entryCount = entryCount.numShownEntries or questCount
    end
    entryCount = tonumber(entryCount) or 0
    local rows, seen, header, snapshot = {}, {}, nil, {}
    for index = 1, entryCount do
        local info = addon.QuestItems.LogInfo(index, snapshot)
        if info and info.isHeader then
            header = info.title
        elseif info and IsQuestID(info.questID) and (not focus or not info.isHidden) then
            rows[#rows + 1] = { info = info, index = index, header = header }
            seen[info.questID] = true
        end
    end
    -- Collapsing a quest-log heading can hide its quests from GetInfo, even
    -- when the tracker still knows they're active.
    if addon.QuestItems and addon.QuestItems.GetActiveQuests then
        for id, entry in pairs(addon.QuestItems.GetActiveQuests(snapshot) or {}) do
            if not seen[id] then
                local info = entry.index and addon.QuestItems.LogInfo(entry.index, snapshot)
                if not info or not IsQuestID(info.questID) or info.questID ~= id then info = nil end
                if not info or not info.isHidden then
                    rows[#rows + 1] = { info = info or { questID = id, title = entry.title },
                        index = info and entry.index or math.huge, header = entry.header }
                end
            end
        end
    end
    return rows, questCount
end

ReadActiveQuestRows = Profiler.Wrap("Scan accepted quest log", ReadActiveQuestRows)

-- Both maps share the same log snapshot, independent of the route's
-- region, difficulty, skipped quests, party proposals and waypoint limit.
function questLocations.Regions()
    if questLocations.regions then return questLocations.regions end
    local regions, byMap, seen = {}, {}, {}
    for _, row in ipairs(ReadActiveQuestRows(true)) do
        local id = row.info.questID
        if not seen[id] then
            seen[id] = true
            local mapID, name = addon.QuestieLocations.QuestRegionMap(id, row.header)
            if mapID then
                local region = byMap[mapID]
                if not region then
                    region = {mapID=mapID, x=.5, y=.5, name=name, titles={}}
                    regions[#regions+1], byMap[mapID] = region, region
                end
                local title = row.info.title
                if issecretvalue and issecretvalue(title) then title = nil end
                region.titles[#region.titles+1] = title or ("Quest " .. id)
            end
        end
    end
    questLocations.regions = regions
    return regions
end

function questLocations.ActiveLock()
    if PartyPlan.LeaderOptions() then return addon.Tracker.partyRouteLock end
    return addon.Tracker.routeLock
end

-- Reuse a chosen farming site while its unfinished objectives match.
-- A changed stage or a manual map edit needs fresh coordinates.
function questLocations.LockedObjective(id, mapID)
    local lock = questLocations.ActiveLock()
    if not lock or lock.refresh then return end
    local stop = routePriorities[id]
    local mask = lock.objectives[id]
    if stop and stop.kind == "objective" and not stop.fieldStep and not stop.objectiveIndex and mask ~= nil
        and mask == PartyPlan.ObjectiveMask(stop)
        and stop.movedDestination == questLocations.moved[id]
        and not addon.QuestieLocations.RequiredItemStep(id, mapID) then
        return stop
    end
end

-- A preview changes the list only. Follow the player's live region even
-- with a collapsed tracker. Paired clients use the leader's advertised area.
function questLocations.Scope(start, routing)
    if DungeonFocus() or currentDungeon or (IsInInstance and IsInInstance()) then return end
    local region
    if routing.areas then
        region = next(routing.areas)
        if type(region) ~= "number" or next(routing.areas, region) then return end
    elseif not routing.trackerAllAreas then
        region = addon.QuestieLocations.RegionMap(start.mapID)
    end
    local trip = questLocations.flightReturn
    if trip and (region ~= trip.away or routing.areas or PartyPlan.Current()) then
        questLocations.flightReturn, trip = nil, nil
    end
    if region then
        start.routeRegion = region
        start.inRegion = addon.QuestieLocations.RegionFilter(region)
        if not routing.areas then
            local objectives, steps, inside = {}, {}, start.inRegion
            start.returnChain = function(id, objective, point)
                -- On landing, keep the booked excursion's next accepted step
                -- until we leave town. Don't open the rest of the original zone.
                if trip and id == trip.id and (objective == true) == trip.objective
                    and (not point or point.mapID == trip.mapID) then return true end
                local returns = objective and objectives or steps
                if returns[id] == nil then
                    returns[id] = addon.QuestieLocations.ChainReturns(id, inside, QueueRebuild, objective)
                end
                return returns[id]
            end
        end
    end
end

function questLocations.LocalPOI(start, poi)
    local map = poi.mapID
    if not start.inRegion or (issecretvalue and issecretvalue(map)) or type(map) ~= "number" or map <= 0 then return true end
    return map == start.mapID or addon.QuestieLocations.RegionMap(map) == start.routeRegion
end

local function GetQuestStops(start, difficultyContext)
    addon.QuestieLocations.BeginRequiredItemPass()
    local currentMapID = start.mapID
    local routing = PartyPlan.RouteOptions(DB.options)
    -- Lower priorities may need delivery estimates, but must not choose
    -- different objective sites before the primary sort gets to compare them.
    local rateDifficulty = QuestLoomRouter.UsesSort(routing, "difficulty")
    local xpRoute = routing.partyQuestSort == "xp"
    local smartRoute = xpRoute or routing.partyQuestSort == "route" or routing.partyQuestSort == "travel"
        or routing.partyQuestSort == "gold" or routing.partyQuestSort == "areas" or routing.partyQuestSort == "region"
    local needsHub = routing.completionist or QuestLoomRouter.UsesSort(routing, "xp")
        or QuestLoomRouter.UsesSort(routing, "gold") or QuestLoomRouter.UsesSort(routing, "areas")
        or QuestLoomRouter.UsesSort(routing, "region")
    local focus = DungeonFocus()
    local stops = {}
    local mapPOIs, nativePOIs = {}, GetQuestPOIs(currentMapID)
    for _, poi in ipairs(nativePOIs) do
        local marked = poi.isQuestStart
        if IsQuestID(poi.questID) and (not issecretvalue or not issecretvalue(marked))
            and marked ~= true and IsWaypoint(currentMapID, poi.x, poi.y) and questLocations.LocalPOI(start, poi) then
            mapPOIs[poi.questID] = poi
        end
    end
    local rows, questCount = ReadActiveQuestRows(focus)
    local objectiveCache = addon.QuestieLocations.NewObjectivePass(currentMapID, MapPosition, true)
    local function CanRoute(row)
        local id = row.info.questID
        row.difficulty, row.level = QuestLoomRouter.QuestDifficulty(id, row.info.level, difficultyContext)
        row.routeReason = addon.QuestieLocations.RouteQuestReason(id, row.difficulty, row.header, true, QueueRebuild)
        if not row.routeReason and row.difficulty == "grey" then deferredGrey[id] = true end
        return row.routeReason
    end
    local function AddStops(row, questID, poi, completed)
        local info = row.info
        if completed then questLocations.moved[questID], questLocations.skippedObjectives[questID] = nil, nil end
        local xpGroup, difficultyProfile
        if not completed then
            local groupSize = info.suggestedGroup
            xpGroup = focus ~= nil or IsDungeonQuest(info) or ((not issecretvalue or not issecretvalue(groupSize))
                and type(groupSize) == "number" and groupSize > 1)
        end
        local gameMap, gameX, gameY
        local observed = completed and knownTurnIns[questID]
        if completed then gameMap, gameX, gameY = NextQuestWaypoint(questID, currentMapID) end
        if not IsWaypoint(gameMap, gameX, gameY) and poi then
            -- GetQuestsOnMap returns coordinates for the map we requested.
            gameMap, gameX, gameY = currentMapID, poi.x, poi.y
        elseif not completed then
            gameMap, gameX, gameY = NextQuestWaypoint(questID, currentMapID)
        end
        local native = IsWaypoint(gameMap, gameX, gameY) and MapPosition(gameMap, gameX, gameY) or nil
        objectiveCache.anchor = gameMap == currentMapID and native or nil
        local preferGame = native and DB.options.preferGameWaypoints[questID]
        local fieldStep = not completed and addon.QuestieLocations.RequiredItemStep(questID, currentMapID)
        local gameSource = native and "Game quest marker"
        if observed and not preferGame then
            gameMap, gameX, gameY = observed.mapID, observed.x, observed.y
            gameSource = "Game-confirmed turn-in · observed position"
        else
            observed = nil
        end
        local locations = addon.QuestieLocations
        local targets, remaining
        if not completed and not fieldStep and not preferGame then
            targets, remaining = locations.ObjectiveTargets(questID, start, MapPosition, objectiveCache)
        end
        -- A single game pin is a quest-level fallback. Never copy it to
        -- each log row when the database cannot distinguish their sites.
        for i = 1, targets and #targets or 1 do
            local objectivePoint = targets and targets[i]
            local objectiveIndex = objectivePoint and objectivePoint.index or remaining
            local mapID, x, y = gameMap, gameX, gameY
            local source = gameSource
            local fromQuestieDB
            local targetLabel, targetNPC, targetKind, spawnPlan, xpTurnIn, turnInLocation
            local zones, zone
            if not completed and not fieldStep and not xpGroup and not currentDungeon then
                zones, zone = locations.ObjectiveZones(questID, start, MapPosition, objectiveCache,
                    difficultyContext, row.difficulty, routing.questDifficulty, DB.options.objectiveZones[questID], objectiveIndex)
                if start.inRegion and zone and not start.inRegion(zone.point)
                    and zone.mapID ~= DB.options.objectiveZones[questID] then
                    for _, choice in ipairs(zones) do
                        if not choice.blocked and start.inRegion(choice.point) then zone = choice break end
                    end
                end
            end
            if not IsWaypoint(mapID, x, y) and completed then
                local location = addon.QuestieLocations.FindTurnIn(questID, start, MapPosition)
                if not location and start.returnChain and start.returnChain(questID) then
                    location = locations.FindTurnIn(questID, setmetatable({inRegion=false}, {__index=start}), MapPosition)
                end
                if location then
                    mapID, x, y = location.mapID, location.x, location.y
                    fromQuestieDB = true
                    source = (addon.QuestieLocations.Source or "QuestieDB") .. " · recorded quest giver"
                    turnInLocation = location
                end
            elseif fieldStep and not preferGame then
                mapID, x, y, targetLabel = fieldStep.mapID, fieldStep.x, fieldStep.y, fieldStep.target
                source = "Known quest interaction · fixed object"
            elseif zones and not preferGame then
                mapID, x, y = nil, nil, nil
                if zone then
                    mapID, x, y = zone.mapID, zone.point.x, zone.point.y
                    targetLabel, targetNPC = zone.label, zone.npcID
                    targetKind = zone.locationKind
                    fromQuestieDB, source = true, (addon.QuestieLocations.Source or "QuestieDB") .. " · " .. zone.name
                    if smartRoute and targetNPC and not zone.ranked then
                        local sites = {}
                        for _, point in ipairs(locations.GetObjectives(questID, mapID, true, objectiveCache)) do
                            if point.npcID == targetNPC and point.spawn and point.spawn.index == zone.row then
                                sites[#sites + 1] = point
                            end
                        end
                        spawnPlan = locations.SpawnPlan(sites, start, nil, nil, MapPosition,
                            xpRoute and QuestLoomRouter.RewardXP(questID) or nil, objectiveCache)
                        if spawnPlan then x, y = spawnPlan.entry.x, spawnPlan.entry.y end
                    end
                end
            elseif objectivePoint then
                mapID, x, y = objectivePoint.mapID, objectivePoint.x, objectivePoint.y
                targetLabel, targetNPC, targetKind = objectivePoint.label, objectivePoint.npcID, objectivePoint.locationKind
                source, fromQuestieDB = (locations.Source or "QuestieDB") .. " · recorded objective location", true
            elseif not completed and smartRoute and not preferGame and (not native or not xpGroup and native.mapID == currentMapID) then
                -- An explicit, remote or group waypoint cannot be replaced by
                -- local spawns. Avoid decoding and projecting them in that case.
                local objectives = locations.GetObjectives(questID, currentMapID, not xpGroup, objectiveCache)
                if objectives and #objectives > 0 then
                    if needsHub and not xpGroup then
                        local turnIn = knownTurnIns[questID] or locations.FindTurnIn(questID, native or start, MapPosition)
                        if turnIn then xpTurnIn = MapPosition(turnIn.mapID, turnIn.x, turnIn.y) end
                    end
                    if not xpGroup then
                        spawnPlan = locations.SpawnPlan(objectives, start, native, xpTurnIn, MapPosition,
                            xpRoute and QuestLoomRouter.RewardXP(questID) or nil, objectiveCache)
                    end
                    local target = not spawnPlan and locations.PreferredMob(objectives, start, native, MapPosition, objectiveCache)
                    if spawnPlan then
                        local entry = spawnPlan.entry
                        mapID, x, y, targetLabel = entry.mapID, entry.x, entry.y, spawnPlan.label
                        targetNPC = spawnPlan.npcID
                        source = (addon.QuestieLocations.Source or "QuestieDB") .. " · modeled sweep of historical sightings"
                    elseif target then
                        mapID, x, y = target.mapID, target.x, target.y
                        targetLabel = target.mob.label
                        targetNPC = target.npcID
                        source = (addon.QuestieLocations.Source or "QuestieDB") .. " · historical mob sighting"
                    end
                end
            end
            if not completed and not zones and not IsWaypoint(mapID, x, y) then
                local target = addon.QuestieLocations.FindObjectiveWaypoint(questID, start, MapPosition, objectiveCache)
                if target then
                    if target.mapID ~= currentMapID then mapID, x, y = QuestWaypointOnMap(questID, target.mapID) end
                    if IsWaypoint(mapID, x, y) then
                        native = MapPosition(mapID, x, y)
                        preferGame, source = DB.options.preferGameWaypoints[questID], "Game quest marker"
                    else
                        mapID, x, y, targetLabel = target.mapID, target.x, target.y, target.label
                        targetNPC, targetKind = target.npcID, target.locationKind
                        source, fromQuestieDB = (addon.QuestieLocations.Source or "QuestieDB") .. " · recorded objective location", true
                    end
                end
            end
            -- A manual farming spot replaces the whole sweep, including its
            -- exit and search radius, before travel and XP are estimated.
            local moved = questLocations.moved[questID]
            if moved and moved.byObjective then moved = moved.byObjective[objectiveIndex] end
            if fieldStep or moved and PartyPlan.Current() then moved = nil end
            if moved then
                mapID, x, y = moved.mapID, moved.x, moved.y
                spawnPlan, preferGame, source = nil, nil, "Custom farming location"
            end
            local skipped = questLocations.skippedObjectives[questID]
            if IsWaypoint(mapID, x, y) and not (skipped and skipped[objectiveIndex]) then
                local stop = MakeQuestStop(mapID, x, y, questID, info.title, completed and "turnIn")
                stop.objectiveIndex, stop.movedDestination = objectiveIndex, moved
                if routing.completionist and not completed then
                    local work, started = QuestLoomRouter.ObjectiveWork(questID, spawnPlan and spawnPlan.covered)
                    stop.completionStarted = started == true
                    stop.completionWork = work and (15 + work + (spawnPlan and spawnPlan.seconds or 0))
                end
                if fieldStep and not preferGame then
                    stop.fieldStep, stop.label = fieldStep, fieldStep.label
                end
                stop.difficulty, stop.level = row.difficulty, row.level
                if type(row.routeReason) == "string" then stop.greyReason = row.routeReason end
                stop.difficultyTier, stop.nearGrey = QuestLoomRouter.DifficultyTier(stop, difficultyContext,
                    not routing.ignoreGreenPriority)
                stop.logIndex = row.index
                stop.fromQuestieDB = fromQuestieDB
                stop.targetLabel = targetLabel
                stop.npcID = targetNPC
                if not completed then
                    if targetKind then stop.locationKind = targetKind
                    elseif targetNPC or spawnPlan then stop.locationKind = "fight"
                    elseif stop.fieldStep then stop.locationKind = stop.fieldStep.collect and "loot" or "interact"
                    elseif fromQuestieDB and targetLabel then stop.locationKind = "loot"
                    else
                        stop.locationKind = questLocations.NativeKind(questID)
                        if stop.locationKind and locations.QuestNPC then
                            -- Leave an unresolved target open for a location-based
                            -- portrait lookup only when the row is actually shown.
                            stop.questPortrait = locations.QuestNPC(questID, "objective")
                            if stop.questPortrait and stop.locationKind == "loot" then stop.locationKind = "fight" end
                        end
                    end
                end
                stop.spawnPlan = spawnPlan
                stop.xpGroup = xpGroup
                if rateDifficulty then
                    if not completed and not difficultyProfile then
                        difficultyProfile = QuestLoomRouter.DifficultyProfile(questID)
                    end
                    QuestLoomRouter.AssessDifficulty(stop, difficultyContext, difficultyProfile)
                end
                stop.locationSource, stop.nativePosition = source, native
                stop.preferGame = preferGame
                stop.objectiveZones = zones
                if completed then
                    local key = (observed and observed.giverKey) or (turnInLocation and turnInLocation.giver)
                        or locations.KnownTurnInGiver(questID, mapID)
                    if not key then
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
                    stop.turnInGiver = key
                    locations.DescribeGiverFloor(stop, key)
                    addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, key)
                end
                if needsHub and not completed then
                    stop.xpTurnIn = xpTurnIn
                    if not xpGroup and not xpTurnIn then
                        local turnIn = knownTurnIns[questID]
                            or addon.QuestieLocations.FindTurnIn(questID, stop, MapPosition)
                        if turnIn then stop.xpTurnIn = MapPosition(turnIn.mapID, turnIn.x, turnIn.y) end
                    end
                end
                local outside = start.inRegion and not start.inRegion(stop)
                if outside and start.returnChain and start.returnChain(questID, not completed, stop) then
                    stop.returnRegion = start.routeRegion
                end
                if not outside or stop.returnRegion then
                    stops[#stops + 1] = stop
                else
                    questLocations.deferred[questID] = stop
                end
            end
        end
    end
    for _, row in ipairs(rows) do
        local info = row.info
        local questID = info and info.questID
        local poi = questID and mapPOIs[questID]
        local eligible = IsQuestID(questID) and not DB.skipped[questID] and (focus
            and addon.QuestieLocations.MatchesDungeon(focus, questID, row.header, poi and currentMapID)
            or not focus and (routing.includeDungeonQuests or not IsDungeonQuest(info))) and CanRoute(row)
        local completed = eligible and C_QuestLog.IsComplete(questID)
        if issecretvalue and issecretvalue(completed) then completed = false end
        local existing = eligible and not completed and questLocations.LockedObjective(questID, currentMapID)
        if existing and (not start.inRegion or start.inRegion(existing)
            or start.returnChain and start.returnChain(questID, true, existing)) then
            existing.returnRegion = start.inRegion and not start.inRegion(existing) and start.routeRegion or nil
            stops[#stops + 1] = existing
        elseif eligible then
            AddStops(row, questID, poi, completed)
        end
    end
    return stops, questCount, nativePOIs
end

GetQuestStops = Profiler.Wrap("Collect accepted quest stops", GetQuestStops)

local function AppendQuests(group, other)
    for index, id in ipairs(other.questIDs) do
        group.questIDs[#group.questIDs + 1] = id
        group.questNames[#group.questNames + 1] = other.questNames[index]
    end
    if (other.xpTurnIn or other.otherTurnIns) and QuestLoomRouter.UsesSort(PartyPlan.RouteOptions(DB.options), "areas") then
        group.otherTurnIns = group.otherTurnIns or {}
        if other.xpTurnIn then group.otherTurnIns[#group.otherTurnIns + 1] = other.xpTurnIn end
        for _, point in ipairs(other.otherTurnIns or {}) do group.otherTurnIns[#group.otherTurnIns + 1] = point end
    end
    group.turnInCount = group.turnInCount + other.turnInCount
    group.completionStarted = group.completionStarted or other.completionStarted
    group.completionWork = group.completionWork and other.completionWork
        and group.completionWork + other.completionWork
    if PartyPlan.RouteOptions(DB.options).completionist then group.xpGroup = group.xpGroup or other.xpGroup end
    group.completionHub = group.completionHub or other.completionHub
    group.completionBeforeHub = group.completionBeforeHub or other.completionBeforeHub
    group.completionTravel = group.completionTravel or other.completionTravel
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
            if not candidate.objectiveIndex and not stop.objectiveIndex
                and not differentGivers and not candidate.spawnPlan and not stop.spawnPlan
                and candidate.movedDestination == stop.movedDestination
                and (candidate.mapID == stop.mapID or not (candidate.objectiveZones or stop.objectiveZones))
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

local function GetPickupCandidates(start, nativePOIs, difficultyContext)
    local now = GetTime()
    local pickups, seen = {}, {}
    local focus, locations = DungeonFocus(), addon.QuestieLocations
    -- A dungeon offer can be picked up while passing through town even
    -- when routing accepted dungeon objectives is disabled.
    local function Eligible(id)
        return not seen[id] and CanPickUp(id) and locations.MatchesDungeon(focus, id)
    end
    local function Add(stop, suggestedLevel, destination)
        if start.inRegion and not start.inRegion(stop) then return end
        stop.difficulty, stop.level = QuestLoomRouter.QuestDifficulty(stop.questID, suggestedLevel, difficultyContext)
        local reason = locations.RouteQuestReason(stop.questID, stop.difficulty, nil, false, QueueRebuild)
        if reason then
            if not stop.giver then
                locations.DescribePickup(stop, stop.pickupGiver)
                addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, stop.pickupGiver)
            end
            stop.pickupReason = type(reason) == "string" and reason or nil
            destination = destination or pickups
            destination[#destination + 1], seen[stop.questID] = stop, true
        end
    end
    for id, offer in pairs(questOffers) do
        if offer.expiresAt <= now then
            questOffers[id] = nil
        elseif Eligible(id) then
            Add(offer, offer.offeredLevel)
            nextPickupExpiry = math.min(nextPickupExpiry, offer.expiresAt)
        end
    end
    -- Only explicit, inactive quest starts count. Most native quest POIs are
    -- objectives, and the client may not expose every minimap exclamation mark.
    for _, poi in ipairs(nativePOIs or {}) do
        local id, x, y, marked, active = poi.questID, poi.x, poi.y, poi.isQuestStart, poi.inProgress
        if IsQuestID(id) and (not issecretvalue or not (issecretvalue(marked) or issecretvalue(active)
            or issecretvalue(x) or issecretvalue(y))) and marked == true and active ~= true
            and IsWaypoint(start.mapID, x, y) and questLocations.LocalPOI(start, poi) and Eligible(id) then
            local title = poi.title
            if (issecretvalue and issecretvalue(title)) or type(title) ~= "string" then
                local getTitle = C_QuestLog.GetTitleForQuestID
                if getTitle then
                    local ok, value = pcall(getTitle, id)
                    if ok then title = value end
                end
            end
            local stop = MakeQuestStop(start.mapID, x, y, id, title, "pickup")
            stop.nativeOffer = true
            Add(stop, poi.level)
        end
    end
    local scanned = {}
    local function Scan(anchor)
        if scanned[anchor.mapID] then return end
        scanned[anchor.mapID] = true
        for _, pickup in ipairs(locations.GetPickups(anchor, Eligible, QueueRebuild)) do
            if Eligible(pickup.id) then
                local point = pickup.point
                local stop = MakeQuestStop(point.mapID, point.x, point.y, pickup.id, pickup.title, "possiblePickup")
                stop.pickupGiver = point.giver
                Add(stop)
            end
        end
    end
    if not start.inRegion or start.inRegion(start) then Scan(start) end
    if DB.options.minimapInterests and not focus then
        local offer = locations.IndoorPickup(start.mapID, difficultyContext.level)
        if offer and Eligible(offer.id) then
            local stop = MakeQuestStop(offer.mapID, offer.x, offer.y, offer.id, offer.title, "possiblePickup")
            Add(stop, offer.level, minimapInterests)
        end
    end
    -- Upcoming zone stops can also pick up work before the next travel leg.
    for _, stop in ipairs(routeCandidates) do
        if stop.continentID == start.continentID then Scan(stop) end
    end
    table.sort(pickups, function(a, b)
        if a.possiblePickupCount ~= b.possiblePickupCount then return a.possiblePickupCount < b.possiblePickupCount end
        return a.questID < b.questID
    end)
    return pickups
end

GetPickupCandidates = Profiler.Wrap("Find quest pickups", GetPickupCandidates)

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
    local focus = DungeonFocus()
    local function CanCount(id)
        return not questOffers[id] and CanPickUp(id) and locations.MatchesDungeon(focus, id)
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

local function AddSmartRoutePickups(active, start, groups)
    local detours = {}
    for _, pickup in ipairs(groups) do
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

    QuestLoomRouter.AddPickups(active, detours, start)
end

local function NearRecentTurnIn(player, now)
    local distanceSq = recentTurnIn and WorldDistanceSq(player, recentTurnIn)
    return distanceSq and player.mapID == recentTurnIn.mapID and now < recentTurnIn.expiresAt
        and distanceSq <= FOLLOW_UP_RADIUS ^ 2
end

local function AddNearbyFollowUp(start)
    local now = GetTime()
    if not hasQuestRoom or not NearRecentTurnIn(start, now) then return end
    if QuestLoomRouter.FindNearbyTurnIn(route, start) then return end
    local first, eligible = route[1], {}
    local direct = first and WorldDistanceSq(start, first) and QuestLoomRouter.RouteDistance(start, first)
    for _, offer in ipairs(pickupCandidates) do
        local distanceSq = WorldDistanceSq(start, offer)
        if distanceSq and distanceSq <= PICKUP_APPROACH ^ 2 and NearRecentTurnIn(offer, now)
            and not addon.MinimapOverlay.DifferentFloors(start, offer)
            and not (Terrain and Terrain.Blocks(start, offer)) then
            local approach = QuestLoomRouter.RouteDistance(start, offer)
            if not direct or approach + QuestLoomRouter.RouteDistance(offer, first) - direct <= 80 then
                eligible[#eligible + 1] = offer
            end
        end
    end
    local best, bestScore
    for _, group in ipairs(MergeNearbyStops(eligible)) do
        -- Prefer observed offers over historical ones, then the cheaper stop.
        local score = QuestLoomRouter.RouteDistance(start, group)
            + (group.pickupCount == group.possiblePickupCount and 100 or 0)
        if not bestScore or score < bestScore then best, bestScore = group, score end
    end
    if best then
        if best.pickupCount > questSlots then
            local limited = {}
            for i = 1, questSlots do limited[i] = best.pickups[i] end
            best = MergeNearbyStops(limited)[1]
        end
        best.recentFollowUp = true
        table.insert(route, 1, best)
    end
end

local function Unavailable(check)
    if not check then return false end
    local ok, value = pcall(check, "player")
    return not ok or (issecretvalue and issecretvalue(value)) or value == true or value == 1
end

local function PrepareTravel(start)
    if start and PartyPlan.RouteOptions(DB.options).flightRouting and not DungeonFocus() then
        local maps = { [start.mapID] = true }
        local flightRegion = start.inRegion
        for _, pin in ipairs(questLocations.mapStops) do
            maps[pin.mapID] = true
            if flightRegion and not flightRegion(pin) then flightRegion = nil end
        end
        for _, stop in ipairs(routeCandidates) do
            maps[stop.mapID] = true
            -- A returning chain can require an out-of-zone landing or transfer.
            -- Expand only the ticket search, leaving quest selection scoped.
            if stop.returnRegion then flightRegion = nil end
            if stop.xpTurnIn then maps[stop.xpTurnIn.mapID] = true end
        end
        FlightNetwork.RefreshMaps(maps)
        local ok, money
        if GetMoney then ok, money = pcall(GetMoney) end
        local balance = ok and (not issecretvalue or not issecretvalue(money)) and money or nil
        local snapshot = FlightNetwork.Snapshot()
        if snapshot ~= travelSnapshot or balance ~= travelMoney then
            travelContext = TravelPlanner.BuildContext(snapshot, balance, QuestLoomRouter.TravelSeconds, flightRegion)
            travelSnapshot, travelMoney, travelRoute = snapshot, balance, nil
        end
    else
        travelContext, travelSnapshot, travelMoney, travelRoute = nil, nil, nil, nil
    end
    QuestLoomRouter.SetTravelContext(travelContext)
end

PrepareTravel = Profiler.Wrap("Prepare route travel", PrepareTravel)

local function ShowFlights()
    local player = PlayerPosition()
    if player then FlightNetwork.RefreshMaps({ [player.mapID] = true }) end
    local known = FlightNetwork.LearnedNames()
    print(string.format("QuestLoom · %d learned flight paths recorded for this character.", #known))
    for index = 1, #known, 5 do
        print(table.concat(known, " · ", index, math.min(index + 4, #known)))
    end
    print("Open a flight master's map to record the destinations and fares offered there.")
end

local function ReadyHearth()
    if PartyPlan.RouteOptions(DB.options).hearthstoneRouting then
        local _, bind = Hearthstone.CurrentBind()
        if not bind or not Hearthstone.Ready() then return end
        if not pickupOrigin or not pickupOrigin.inRegion or pickupOrigin.inRegion(bind) then return bind end
        local trip = questLocations.flightReturn
        local region = addon.QuestieLocations.RegionMap(bind.mapID)
        if trip and region == trip.home then return bind end
        -- A chain can already be taking us to the inn's region even when
        -- we didn't take a flight here (or reloaded after landing).
        for _, stop in ipairs(routeCandidates) do
            if stop.returnRegion and region and addon.QuestieLocations.RegionMap(stop.mapID) == region then
                return bind
            end
        end
    end
end

-- A teleport ends the current visit. Keep nearby quest work together even
-- when a near-grey hand-in elsewhere won the initial difficulty sort.
local function BeforeHearth(player, previous)
    local first = route[1]
    if first.mapID == player.mapID or first.manualNext or first.customOrder or first.taxiContinuation
        or first.vendorFree == 0 or first.vendorHandIns then return end
    local maxYards, maxWalkSeconds = 400, 75
    local function Nearby(stop)
        if stop.mapID ~= player.mapID or (WorldDistanceSq(player, stop) or math.huge) > maxYards^2
            or addon.MinimapOverlay.DifferentFloors(player, stop) then return false end
        local seconds, source = QuestLoomRouter.TravelSeconds(player, stop)
        return seconds and seconds <= maxWalkSeconds and (source or not Terrain or not Terrain.Blocks(player, stop))
    end
    local front, rest = {}, {}
    local slots = questSlots
    for _, stop in ipairs(route) do
        slots = slots - (stop.pickupCount or 0)
        local quest = stop.kind == "turnIn" or stop.kind == "pickup" or stop.kind == "possiblePickup"
            or stop.kind == "objective" and not stop.xpGroup and stop.difficultyTier <= QuestLoomRouter.DifficultyTiers.normal
        if quest and not stop.chainParent and Nearby(stop) then
            stop.beforeHearth = true
            front[#front + 1] = stop
        else
            rest[#rest + 1] = stop
        end
    end
    -- A hand-in can remove the walking leg that qualified its next pickup.
    -- Keep only previously scheduled offers still eligible in the new scan.
    if previous and previous[1] and previous[1].beforeHearth and slots > 0 and #pickupCandidates > 0 then
        local pending = {}
        for _, stop in ipairs(previous) do
            if not stop.beforeHearth then break end
            for _, offer in ipairs(stop.pickups or EMPTY) do pending[offer.questID] = true end
        end
        if next(pending) then
            local kept = {}
            for _, offer in ipairs(pickupCandidates) do
                if pending[offer.questID] and not routedQuests[offer.questID] and Nearby(offer) then
                    routedQuests[offer.questID] = true
                    kept[#kept + 1] = offer
                    if #kept >= slots then break end
                end
            end
            for _, stop in ipairs(MergeNearbyStops(kept)) do
                stop.beforeHearth = true
                front[#front + 1] = stop
            end
        end
    end
    if #front == 0 then return end
    first.xpRoutePlan = nil
    for _, stop in ipairs(rest) do front[#front + 1] = stop end
    return front
end

local function UpdateTravelAdvice(player, previous)
    if not routeEnabled or not player or #route == 0 or DungeonFocus()
        or route[1].partyMembers or Unavailable(UnitOnTaxi) or Unavailable(UnitIsDeadOrGhost) then
        travelAdvice, travelRoute, travelHome, travelPins = nil, nil, nil, nil
        return
    end
    local home = ReadyHearth()
    local sameHome = home == travelHome or (home and travelHome and home.name == travelHome.name
        and home.x == travelHome.x and home.y == travelHome.y and home.mapID == travelHome.mapID)
    if route == travelRoute and sameHome and travelOrigin and player.mapID == travelOrigin.mapID
        and QuestLoomRouter.Distance(player, travelOrigin) < 8 then return end
    local context = travelContext or walkingTravel
    travelAdvice = TravelPlanner.Plan(player, route, context, home)
    local lock = questLocations.ActiveLock()
    if (not lock or lock.refresh) and travelAdvice and travelAdvice.index == 1
        and travelAdvice.kind == "hearth" and home.mapID ~= player.mapID then
        local reordered = BeforeHearth(player, previous)
        if reordered then
            route = reordered
            travelAdvice = TravelPlanner.Plan(player, route, context, home)
        end
    end
    travelRoute, travelOrigin, travelHome = route, player, home
    travelPins = travelAdvice and BuildTravelPins(travelAdvice)
end

-- Trail vertices describe only the pieces the player actually walks. Break
-- the polyline for the flight or teleport, resuming at the arrival point.
local function TravelTrail(from, stop, advice)
    local path = { breaks = {} }
    local function Arrive(to)
        path[#path + 1] = to
        path.breaks[#path] = true
        from = to
    end
    local function Walk(to, boarding)
        local plan, status
        if from then plan, status = Terrain.Plan(from, to, true) end
        if status == "pending" then return Arrive(to) end
        local bends = plan and plan.path
        if boarding and bends then path.rise = bends.rise end
        for i, bend in ipairs(bends or EMPTY) do
            path[#path + 1] = bend
            if bends.breaks and bends.breaks[i] then path.breaks[#path] = true end
        end
        if boarding then path[#path + 1] = to end
        from = to
    end
    if (advice.kind == "hearth" or not advice.kind) and travelHome then Arrive(travelHome) end
    if advice.from then
        Walk(advice.from, true)
        Arrive(advice.finalTo or advice.to)
    end
    Walk(stop)
    return path
end

local function DescribePosition(position)
    if not position then return "Location unavailable" end
    local map = C_Map.GetMapInfo(position.mapID)
    return string.format("%s · %.1f, %.1f", map and map.name or "Unknown map",
        position.x * 100, position.y * 100)
end

local function CompareBindInns(player, onReady)
    local maps = { [player.mapID] = true }
    for _, stop in ipairs(route) do maps[stop.mapID] = true end
    local inns = addon.QuestieLocations.GetBindInns(maps, onReady)
    if not inns then return nil, true end
    return Hearthstone.SuggestBind(player, route, inns, travelContext and function(a, b)
        return travelContext:TravelSeconds(a, b)
    end)
end

local function BindTime(seconds)
    if seconds < 60 then return string.format("%.0f sec", seconds) end
    return string.format("%.1f min", seconds / 60)
end

local UpdateBindAdvice
local function BindInnsReady()
    if routeEnabled and not PlanningPaused() and PartyPlan.RouteOptions(DB.options).hearthstoneBindSuggestions then
        bindAdvice = nil
        UpdateBindAdvice(PlayerPosition())
    end
end

UpdateBindAdvice = function(player)
    if not routeEnabled or not PartyPlan.RouteOptions(DB.options).hearthstoneBindSuggestions or not player or #route < 2 or DungeonFocus()
        or route[1].partyMembers or Unavailable(UnitOnTaxi) or Unavailable(UnitIsDeadOrGhost) then
        bindAdvice = nil
        return
    end
    if bindAdvice and bindAdvice.route == route and bindAdvice.travel == travelContext
        and player.mapID == bindAdvice.origin.mapID and QuestLoomRouter.Distance(player, bindAdvice.origin) < 30 then return end

    local advice = CompareBindInns(player, BindInnsReady)
    local pin
    if advice then
        local inn, destination = advice.inn, route[advice.returnIndex]
        local lines = {
            DescribePosition(inn),
            string.format("Bind on the way to stop %d. Hearth back for %s (stop %d) if your Hearthstone is ready.",
                advice.bindIndex, destination.title or destination.label, advice.returnIndex),
            string.format("About %s saved after %s to detour and bind.", BindTime(advice.savings), BindTime(advice.detour)),
        }
        if advice.currentBind and advice.savings - advice.improvement >= 1 then
            lines[#lines + 1] = string.format("About %s faster than keeping your bind at %s.",
                BindTime(advice.improvement), advice.currentBind)
        end
        if inn.possible then lines[#lines + 1] = "Database location. Confirm with the innkeeper." end
        pin = { station = inn, title = "Bind at " .. inn.name, label = "Bind here", lines = lines, icon = HEARTHSTONE_ICON }
    end
    bindAdvice = { route = route, travel = travelContext, origin = player, pin = pin }
end

local function BuildRouteTrail(player, distance)
    terrainLegs = {}
    if not Terrain then return distance end
    local previous = player
    local mappedLegs = math.max(1, VisibleTrailLegs(QuestLoomRouter.NormalizeTrailLegs(DB.options.trackerMapStops)))
    local preview = addon.Tracker.routeMap
    if preview and preview.stopLimit and preview:IsVisible() then
        mappedLegs = math.max(mappedLegs, VisibleTrailLegs(preview.stopLimit))
    end
    local leg = travelAdvice
    for index, entry in ipairs(route) do
        entry.terrainHint, entry.cityPath = nil, nil
        local city = previous and Finite(previous.mapID) and Finite(entry.mapID)
            and previous.mapID == entry.mapID and addon.CityPaths and addon.CityPaths.maps[entry.mapID]
        if leg and leg.index == index then
            terrainLegs[index] = TravelTrail(previous, entry, leg)
            entry.terrainHint = leg.from and "Via flight path" or "Via Hearthstone"
            leg = leg.nextTravel
        elseif previous and Terrain.Enabled() then
            local plan, status = Terrain.Plan(previous, entry, index <= mappedLegs)
            if status == "pending" then
                entry.cityPath = status
            elseif plan and plan.city then
                entry.cityPath = "mapped"
            elseif city then
                entry.cityPath = not city.mesh and "missing" or "fallback"
            end
            if status == "pending" then
                entry.terrainHint = city and "Calculating " .. city.name .. " walking path…" or "Calculating walking path…"
            elseif plan then
                terrainLegs[index], entry.terrainHint = plan.path, plan.source
                if index == 1 then distance = plan.yards end
            else
                entry.terrainHint = entry.approachHint or Terrain.Blocks(previous, entry) and "Direct estimate · crosses the mapped river"
                    or "Direct-line travel estimate"
            end
            if entry.cityPath == "mapped" then
                local turns = #plan.path
                entry.terrainHint = entry.terrainHint .. " · ForeverDB Nav · "
                    .. (turns == 0 and "Clear passage" or turns == 1 and "1 bend" or turns .. " bends")
            elseif entry.cityPath == "missing" then
                entry.terrainHint = entry.terrainHint .. " · Restart WoW to load city paths"
            end
        elseif city then
            entry.cityPath = "off"
            entry.terrainHint = "Direct line · Ground paths disabled in Travel"
        end
        previous = QuestLoomRouter.Exit(entry)
    end
    return distance
end

BuildRouteTrail = Profiler.Wrap("Build route trail", BuildRouteTrail)

local function NearestSpawnSq(player, plan)
    local nearest = math.huge
    for _, point in ipairs(plan.searchArea or plan.path) do
        local d = WorldDistanceSq(player, point)
        if d and d < nearest and not addon.MinimapOverlay.DifferentFloors(player, point)
            and (not plan.searchArea or (player.mapID == point.mapID and not (Terrain and Terrain.Blocks(player, point)))) then
            nearest = d
        end
    end
    return nearest
end

local activeSearchQuest
-- The corpse is personal. Keep the ranked itinerary (including any shared
-- route) intact so the temporary first pin never enters a proposal or lock.
function questLocations.UpdateBody(event)
    local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
    local ghost = UnitIsGhost and UnitIsGhost("player")
    if issecretvalue and (issecretvalue(dead) or issecretvalue(ghost)) then return end
    if event == "PLAYER_UNGHOST" or (event ~= "PLAYER_DEAD" and not dead and not ghost) then
        questLocations.body = nil
        if questLocations.livingRoute then
            route, questLocations.livingRoute = questLocations.livingRoute, nil
            terrainLegs = {}
            QueueRebuild()
            return true
        end
        return
    end
    local body = questLocations.body
    local map = C_Map.GetBestMapForUnit("player")
    local function Locate(mapID, position)
        if not Finite(mapID) or (issecretvalue and issecretvalue(position)) or not position then return end
        local x, y = position:GetXY()
        if not Finite(x) or not Finite(y) or not IsWaypoint(mapID, x, y) then return end
        if body and body.mapID == mapID and body.x == x and body.y == y then return body end
        local point = MapPosition(mapID, x, y)
        local info = C_Map.GetMapInfo(mapID)
        point.kind, point.title, point.label = "corpse", "Your body", "Your body"
        point.mapName = info and info.name or "Unknown zone"
        point.questIDs, point.questNames = {}, {"Your body"}
        point.turnInCount, point.pickupCount, point.possiblePickupCount = 0, 0, 0
        return point
    end
    -- PLAYER_ALIVE also fires on release. Never record the graveyard as
    -- the death site while waiting for the client's corpse pin to appear.
    if event == "PLAYER_DEAD" then body = nil end
    if not body and not ghost and Finite(map) and (event == "PLAYER_DEAD" or ghost == false) then
        body = Locate(map, C_Map.GetPlayerMapPosition(map, "player"))
    end
    if C_DeathInfo and C_DeathInfo.GetCorpseMapPosition then
        local function Native(id)
            if Finite(id) then return Locate(id, C_DeathInfo.GetCorpseMapPosition(id)) end
        end
        body = Native(map) or (body and body.mapID ~= map and Native(body.mapID)) or body
    end
    questLocations.body = body
    if not routeEnabled or not body or route[1] == body then return end
    local original = questLocations.livingRoute or route
    questLocations.livingRoute, route = original, {body}
    for index, stop in ipairs(original) do route[index + 1] = stop end
    terrainLegs, travelAdvice, travelRoute, travelPins, bindAdvice = {}, nil, nil, nil, nil
    return true
end

local function UpdateDisplay(player, previous)
    player = player or PlayerPosition()
    local keepPlan = routeEnabled and PlanningPaused()
    if not keepPlan and not questLocations.livingRoute then
        UpdateTravelAdvice(player, previous)
        UpdateBindAdvice(player)
    end
    local stop = route[1]
    local distanceSq = stop and WorldDistanceSq(player, stop)
    local distance = distanceSq and math.sqrt(distanceSq)
    if stop then
        stop.approachHint = nil
        if player and player.mapID ~= stop.mapID and not distanceSq
            and not (travelAdvice and travelAdvice.index == 1) then
            stop.approachHint = stop.mapName and stop.mapName ~= "Unknown zone" and ("Travel to " .. stop.mapName)
                or "Travel required · waypoint on another map"
        end
    end
    local waypointDistances, routedDistances, proximity = {}, {}, {}
    -- Measure against real sightings, including the ones omitted from the
    -- simplified sweep. Leave some room to move while looking for targets.
    local plan = stop and stop.spawnPlan
    if player and plan and stop.questID then
        local nearest = NearestSpawnSq(player, plan)
        if nearest < math.huge then proximity[stop.questID] = nearest end
        local range = activeSearchQuest == stop.questID and 55 or 40
        stop.inSearchArea = plan.searchArea and nearest <= range ^ 2
    elseif stop then
        stop.inSearchArea = nil
    end
    activeSearchQuest = stop and stop.inSearchArea and stop.questID or nil
    if not keepPlan then distance = BuildRouteTrail(player, distance) end
    if player then
        local autoDetails = DB.options.trackerDetailRangeMeters ~= 0
            and not DB.options.trackerCollapsed and DB.options.trackerEnabled ~= false
        local checkAreas = routeEnabled and (autoDetails or DB.options.autoNarrateQuests)
            and (not issecretvalue or not (issecretvalue(player.x) or issecretvalue(player.y)))
            and IsWaypoint(player.mapID, player.x, player.y)
        for _, waypoint in ipairs(routeCandidates) do
            local id = waypoint.questID
            local yardsSq = WorldDistanceSq(player, waypoint)
            if yardsSq and (not waypointDistances[id] or yardsSq < waypointDistances[id]) then waypointDistances[id] = yardsSq end
            -- Test each accepted objective independently, even at a merged stop.
            -- Share the hit with auto-narration without shortening the route trail.
            if checkAreas and waypoint.kind == "objective" and waypoint.mapID == player.mapID
                and not addon.MinimapOverlay.DifferentFloors(player, waypoint) then
                -- Candidates are replaced on quest updates. Reuse hits and misses while stationary.
                if waypoint.areaX ~= player.x or waypoint.areaY ~= player.y then
                    waypoint.areaX, waypoint.areaY = player.x, player.y
                    waypoint.insideArea = addon.QuestieLocations.InQuestArea(id, player)
                end
                if waypoint.insideArea then
                    proximity[id] = 0
                elseif waypoint.spawnPlan and waypoint.spawnPlan ~= plan then
                    local nearest = NearestSpawnSq(player, waypoint.spawnPlan)
                    if nearest < (proximity[id] or math.huge) then proximity[id] = nearest end
                end
            end
        end
        local sale, recipe
        for _, waypoint in ipairs(route) do
            if waypoint.kind == "vendor" then sale = waypoint end
            if waypoint.kind == "recipe" then recipe = waypoint end
            local routedDistance = WorldDistanceSq(player, waypoint)
            routedDistances[waypoint] = routedDistance
            for _, id in ipairs(waypoint.questIDs) do routedDistances[id] = routedDistances[id] or routedDistance end
            for _, pickup in ipairs(waypoint.pickups or {}) do
                waypointDistances[pickup.questID] = WorldDistanceSq(player, pickup)
            end
        end
        if addon.VendorRoute and routeEnabled and not keepPlan and not questLocations.livingRoute then
            if (sale or recipe) and (ridingTaxi or PartyPlan.ControlsLocked() or Unavailable(UnitOnTaxi) or IsFlying and IsFlying()) then
                sale, recipe = nil, nil
            end
            if addon.VendorRoute.UpdateVisits(sale, recipe, routedDistances) then QueueRouteRefresh("rank") end
        end
    end
    if XPMonitor then
        local target
        if stop and stop.partyMembers then
            target = stop.partyForYou and stop or nil
        else
            for _, candidate in ipairs(route) do
                if candidate.kind ~= "corpse" and candidate.kind ~= "vendor" and candidate.kind ~= "recipe" and candidate.kind ~= "gear"
                    and candidate.kind ~= "book" and candidate.kind ~= "trainer" and candidate.kind ~= "bank" then target = candidate break end
            end
        end
        XPMonitor.SetTarget(target, PartyPlan.RouteOptions(DB.options).partyQuestSort)
    end
    if routeEnabled and player and not questLocations.livingRoute and DB.options.autoNarrateQuests then
        addon.SocialReactions.CheckNarration(player, route, routedDistances, WorldDistanceSq, proximity)
    end
    questLocations.join = routeEnabled and not ridingTaxi and not questLocations.livingRoute
        and DB.options.partyRoute and not Unavailable(UnitIsDeadOrGhost)
        and PartyPlan.JoinWaypoint(player) or nil
    addon.Tracker.SetRouteState(routeEnabled, route, distance, routePriorities, waypointDistances, routedDistances,
        travelAdvice, proximity, player, questLocations.join)
end

UpdateDisplay = Profiler.Wrap("Update route display", UpdateDisplay)

local function SuggestHearthstoneBind()
    local player = PlayerPosition()
    if not player or #route < 2 then
        print("QuestLoom · Start a route with at least two stops to compare places to bind.")
        return
    end
    local suggestion, loading = CompareBindInns(player, SuggestHearthstoneBind)
    if loading then
        print("QuestLoom · Checking for inns along this route…")
        return
    end
    local name, home = Hearthstone.CurrentBind()
    if suggestion then
        local inn = suggestion.inn
        local map = C_Map.GetMapInfo(inn.mapID)
        local zone = map and map.name or "Unknown zone"
        print(string.format("QuestLoom · %s in %s (%.1f, %.1f) could save about %ds on this route if you bind on the way and your Hearthstone is ready later.%s",
            inn.name, zone, inn.x * 100, inn.y * 100, suggestion.savings,
            inn.possible and " Database location. Verify with the innkeeper." or ""))
    elseif home then
        print("QuestLoom · No better inn found along this route. Current bind: " .. name)
    elseif name then
        print("QuestLoom · No useful inn found along this route. Use your Hearthstone once to learn the coordinates for " .. name .. ".")
    else
        print("QuestLoom · No useful inn found along this route. Check with an innkeeper to record the location.")
    end
end

local function RefreshRouteIndex()
    routedQuests, routedGathering = {}, {}
    for _, stop in ipairs(route) do
        if stop.vendorGiver then
            addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, stop.vendorGiver)
        end
        for _, id in ipairs(stop.questIDs) do
            if stop.objectiveIndex and not routedQuests[id] and not stop.partyMembers then routePriorities[id] = stop end
            routedQuests[id] = true
        end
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

local function FindQuestCandidate(id, objectiveIndex)
    for _, stop in ipairs(routeCandidates) do
        if stop.questID == id and (not objectiveIndex or stop.objectiveIndex == objectiveIndex) then return stop end
    end
end

local function QuestAction(id, stop, pickup)
    if pickup then return "pickup" end
    local candidate = FindQuestCandidate(id)
    return (candidate or stop).kind
end

local function TaxiSelected(from, to)
    local plan, first = travelAdvice, route[1]
    taxiIntent = nil
    if not routeEnabled or not first or not plan or plan.index ~= 1 or not plan.from or not plan.to
        or plan.from.id ~= from or plan.to.id ~= to then return end
    local target = FindQuestCandidate(first.questID, first.objectiveIndex)
    if not target then return end
    local trip
    if target.returnRegion and plan.nextTravel and not questLocations.flightReturn then
        local back = route[plan.nextTravel.index]
        local step = back and FindQuestCandidate(back.questID, back.objectiveIndex)
        local away = addon.QuestieLocations.RegionMap(target.mapID)
        if away and step and pickupOrigin.inRegion(step) then
            trip = { home = target.returnRegion, away = away, parent = target.questID,
                id = step.questID, mapID = step.mapID, objective = step.kind == "objective" }
        end
    end
    if not trip and (PartyPlan.RouteOptions(DB.options).partyQuestSort ~= "xp" or manualNext) then return end
    taxiIntent = { id = target.questID, action = target.kind, mapID = target.mapID, fieldStep = target.fieldStep,
        objectiveIndex = target.objectiveIndex, trip = trip }
end

local function TaxiFinished(arrived)
    if not taxiIntent or taxiIntent.landed then return end
    if arrived then
        taxiIntent.landed = true
        if taxiIntent.trip then questLocations.flightReturn = taxiIntent.trip end
    else
        taxiIntent = nil
    end
    if routeEnabled then QueueRebuild() end
end

local function TaxiContinuation(start, sort)
    if not taxiIntent then return end
    if sort ~= "xp" or not PartyPlan.RouteOptions(DB.options).flightRouting or DungeonFocus() or manualNext then
        taxiIntent = nil
    elseif taxiIntent.landed and start then
        local candidate = FindQuestCandidate(taxiIntent.id, taxiIntent.objectiveIndex)
        if candidate and candidate.kind == taxiIntent.action and candidate.mapID == taxiIntent.mapID
            and candidate.fieldStep == taxiIntent.fieldStep then return candidate end
        taxiIntent = nil
    end
end

local function PrioritizeManualStop(start)
    if not manualNext then return end
    local stop, index, pickup = FindRoutedQuest(manualNext.id)
    -- Ordinary pickup routing is opportunistic. Keep an explicitly requested
    -- restart even when it is off the route, reusing a scheduled visit if present.
    if manualNext.restart then
        if not start then return end
        local id = manualNext.id
        if not DB.questInventory.abandoned[id] or not CanPickUp(id) then
            manualNext = nil
            return
        end
        if not stop then
            if start.inRegion and not start.inRegion(manualNext.restart) then return end
            pickup = manualNext.restart
            stop, index = MergeNearbyStops({ pickup })[1], 1
            table.insert(route, index, stop)
        end
    end
    if not stop or QuestAction(manualNext.id, stop, pickup) ~= manualNext.action then
        manualNext = nil
        return
    end
    stop.manualNext, stop.manualQuestID = true, manualNext.id
    if index ~= 1 then table.insert(route, 1, table.remove(route, index)) end
    for _, entry in ipairs(route) do entry.xpRoutePlan, entry.xpQuick = nil, nil end
end

-- Plan each difficulty tier from the preceding tier's exit. Merging and XP
-- lookahead stay inside the tier so they cannot promote a difficult objective.
local function OrderTier(stops, origin, sort, completing, estimateOrigin, strategies)
    if strategies then
        return MergeNearbyStops(QuestLoomRouter.OrderByPriority(stops, origin, strategies, nil, completing, estimateOrigin), true)
    end
    if sort == "route" or sort == "areas" or sort == "travel" then
        local merged = MergeNearbyStops(stops)
        if completing then return QuestLoomRouter.OrderForCompletion(merged, origin, sort) end
        if sort == "areas" then return QuestLoomRouter.OrderByArea(merged, origin) end
        if sort == "travel" then return QuestLoomRouter.OrderByTravel(merged, origin) end
        return QuestLoomRouter.Optimize(merged, origin)
    end
    if sort == "xp" then
        stops = QuestLoomRouter.OrderForXP(stops, origin, completing, estimateOrigin)
    elseif completing then
        stops = QuestLoomRouter.OrderForCompletion(stops, origin, sort)
    else
        table.sort(stops, function(a, b) return QuestLoomRouter.QuestLess(a, b, sort) end)
    end
    local plan, quick
    if sort == "xp" and not DungeonFocus() and not QuestLoomRouter.UrgentTurnIn(stops[1]) then
        local quickPickups
        if not completing then
            quickPickups = function(ready)
                return addon.QuestieLocations.QuickHubPickups(ready, pickupCandidates, MapPosition, CanPickUp, QueueRebuild)
            end
        end
        stops, plan, quick = QuestLoomRouter.PlanXPRoute(stops, origin, quickPickups)
        if plan or quick then
            for _, stop in ipairs(stops) do
                stop.nearbyTurnIn, stop.completionTravel, stop.completionBeforeHub = nil, nil, nil
            end
        end
    end
    local merged = MergeNearbyStops(stops, true)
    if quick then merged[1].xpQuick = quick end
    if plan then merged[1].xpRoutePlan = plan end
    return merged
end

OrderTier = Profiler.Wrap("Order quest tier", OrderTier)

-- Session-only. A fresh calculation replaces this snapshot without changing
-- the lock or the user's saved Custom sort. Shops are live insertions.
function questLocations.SnapshotOrder()
    -- Party rows use owner keys and contain only the shared shortlist. Keep
    -- the full personal proposal, including its pickup hubs, independently.
    local personal = questLocations.personalRoute or questLocations.livingRoute or route
    local lock = { objectives = {}, ranks = QuestLoomRouter.WaypointOrder(personal, routePriorities),
        party = QuestLoomRouter.WaypointOrder(PartyPlan.Current() or EMPTY), pickups = {}, nodes = {} }
    for _, stop in ipairs(personal) do
        for _, pickup in ipairs(stop.pickups or EMPTY) do
            -- Re-evaluate conditional offers against the restored hand-in order.
            if not pickup.chainParent and not pickup.dungeonPickup then lock.pickups[#lock.pickups + 1] = pickup end
        end
        if stop.nodeKey then lock.nodes[#lock.nodes + 1] = stop end
    end
    for id, stop in pairs(routePriorities) do lock.objectives[id] = PartyPlan.ObjectiveMask(stop) end
    return lock
end

-- Preserve the itinerary, placing a new giver on the cheapest remaining leg.
-- A follow-up at the hand-in itself belongs to that same numbered waypoint.
function questLocations.InsertFollowUp(start, pickup, anchor)
    local group = MergeNearbyStops({pickup})[1]
    if anchor then
        if anchor.mapID == group.mapID and QuestLoomRouter.Distance(anchor, group) <= INTERACTION_RADIUS
            and not addon.MinimapOverlay.DifferentFloors(anchor, group)
            and not (Terrain and Terrain.Blocks(anchor, group)) then
            AppendQuests(anchor, group)
            return
        end
        for i, stop in ipairs(route) do
            if stop == anchor then
                QuestLoomRouter.InsertPersonalStop(route, start, group, i + 1, QuestLoomRouter.Distance)
                return
            end
        end
    else
        local first = QuestLoomRouter.PersonalStopStart(route, start)
        QuestLoomRouter.InsertPersonalStop(route, start, group, first, QuestLoomRouter.Distance)
    end
end

function questLocations.RememberHandIn(id)
    questLocations.handIns[id] = GetTime() + OFFER_LIFETIME
    local lock = questLocations.ActiveLock()
    if lock then
        lock.turnedIn = lock.turnedIn or {}
        lock.turnedIn[id] = true
    end
end

-- Use the regular scan after hand-in so observed offers take precedence.
-- Keep direct follow-ups even when they exceed the usual detour limit.
function questLocations.AddUnlocked(start)
    if not next(questLocations.handIns) or #pickupCandidates == 0 or PartyPlan.ControlsLocked() then return end
    local slots, candidates = questSlots, {}
    for _, stop in ipairs(route) do slots = slots - (stop.pickupCount or 0) end
    if slots <= 0 then return end
    for _, pickup in ipairs(pickupCandidates) do candidates[pickup.questID] = true end
    local linked = addon.QuestieLocations.AcceptedFollowUps(questLocations.handIns, candidates)
    for _, pickup in ipairs(pickupCandidates) do
        if linked[pickup.questID] and not FindRoutedQuest(pickup.questID) then
            questLocations.InsertFollowUp(start, pickup)
            slots = slots - 1
            if slots <= 0 then break end
        end
    end
end

function questLocations.ProjectChains(start, planPreparation)
    local parents, anchors, slots = {}, {}, questSlots
    for _, stop in ipairs(route) do
        slots = slots - (stop.pickupCount or 0)
        for _, id in ipairs(stop.questIDs) do
            local parent = routePriorities[id]
            if parent and parent.kind == "turnIn" and not anchors[id] then
                parents[#parents + 1], anchors[id] = parent, stop
            end
        end
    end
    local locations = addon.QuestieLocations
    local function Eligible(id) return CanPickUp(id) and not FindRoutedQuest(id) end
    local offers = locations.ChainPickups(parents, Eligible, start.inRegion, QueueRebuild)
    if planPreparation and #route > 1 then
        local trip = questLocations.flightReturn
        if trip and trip.parent and routePriorities[trip.id] then
            local linked = locations.AcceptedFollowUps({[trip.parent]=true}, anchors)
            for _, parent in ipairs(parents) do
                if linked[parent.questID] and locations.RegionMap(parent.mapID) == trip.home
                    and QuestLoomRouter.PrepareVisit(route, anchors[parent.questID], start, {routePriorities[trip.id]}) then
                    return questLocations.ProjectChains(start, false)
                end
            end
        end
        for _, offer in ipairs(offers) do
            local parent = parents[offer.rank]
            local anchor = anchors[parent.questID]
            if slots + offer.rank > 0 and not anchor.customOrder then
                local targets, hub = locations.ChainDestinations(parent, offer, MapPosition, Eligible)
                if targets and QuestLoomRouter.PrepareVisit(route, anchor, start, targets, hub) then
                    -- Re-evaluate group prerequisites in the final order.
                    return questLocations.ProjectChains(start, false)
                end
            end
        end
    end
    if #offers == 0 then return end
    local context = QuestLoomRouter.DifficultyContext()
    for _, offer in ipairs(offers) do
        -- Reserve room for scheduled pickups. Each ready parent frees one slot.
        if slots + offer.rank > 0 then
            local parent, point = parents[offer.rank], offer.point
            local pickup = MakeQuestStop(point.mapID, point.x, point.y, offer.id, offer.title, "possiblePickup")
            pickup.chainParent = parent.questID
            pickup.label = "Possible follow-up · " .. pickup.title
            pickup.pickupReason = "After turning in " .. parent.title
            pickup.difficulty, pickup.level = QuestLoomRouter.QuestDifficulty(offer.id, nil, context)
            locations.DescribePickup(pickup, point.giver)
            addon.MinimapOverlay.ApplyGiverElevation(pickup, DB.questGiverElevations, point.giver)
            questLocations.InsertFollowUp(start, pickup, anchors[parent.questID])
            slots = slots - 1
        end
    end
end

function questLocations.MeasureGoal(stop, start, sort, counts)
    local yardsSq = WorldDistanceSq(start, stop)
    if sort == "distance" then
        stop.distanceSq = yardsSq or addon.PartyProgress.QuestDistanceSq(stop.questID)
    elseif sort == "xp" then
        stop.estimate = QuestLoomRouter.EstimateXP(stop.questID, start, stop, stop.xpTurnIn,
            stop.kind == "turnIn", stop.xpGroup)
    elseif sort == "gold" then
        stop.estimate = QuestLoomRouter.EstimateGold(stop.questID, start, stop)
    end
    if counts then stop.sharedCount = counts[stop.questID] end
    routePriorities[stop.questID] = routePriorities[stop.questID] or stop
    return yardsSq
end

function questLocations.LockedGoals(start, routing, lock)
    -- Reconcile each original hub separately so new goals cannot pull later
    -- visits forward. Fit accepted chain steps after restoring the old order.
    local followUps = QuestLoomRouter.LockedFollowUps(routeCandidates, lock.ranks, lock.turnedIn)
    local groups, byRank = {}, {}
    local function Add(stop, kind)
        local suffix = stop.objectiveIndex and ":" .. stop.objectiveIndex or ""
        local rank = lock.ranks["quest:" .. stop.questID .. ":" .. kind .. suffix]
        local group = byRank[rank]
        if not group then
            group = {}
            groups[#groups + 1] = group
            if rank then byRank[rank] = group end
        end
        group[#group + 1] = stop
    end
    local sort = routing.partyQuestSort
    local counts = QuestLoomRouter.UsesSort(routing, "teammates") and addon.PartyProgress.SharedCounts(routeCandidates)
    for _, stop in ipairs(routeCandidates) do
        questLocations.MeasureGoal(stop, start, sort, counts)
        -- A confirmed stage change retires the old rank even if the
        -- objective later reopens (for example after spending an item).
        local prefix = "quest:" .. stop.questID .. ":"
        lock.ranks[prefix .. (stop.kind == "turnIn" and "objective" or "turnIn")] = nil
        lock.ranks[prefix .. "pickup"] = nil
        Add(stop, stop.kind)
    end
    if hasQuestRoom then
        -- A locked plan can skip discovery entirely. Recheck book ownership
        -- and register the bag watch again without reordering other pickups.
        for _, pickup in ipairs(lock.pickups) do
            if (not start.inRegion or start.inRegion(pickup)) and CanPickUp(pickup.questID) and (pickup.kind ~= "possiblePickup"
                or addon.QuestieLocations.BookPickupAvailable(pickup.questID, pickup.pickupGiver)) then
                Add(pickup, "pickup")
            end
        end
    end
    for _, group in ipairs(groups) do
        for _, stop in ipairs(MergeNearbyStops(group, true)) do route[#route + 1] = stop end
    end
    if routing.gatheringDetours and not DungeonFocus() then
        for _, node in ipairs(lock.nodes) do
            if not visitedGathering[node.nodeKey] and (not start.inRegion or start.inRegion(node)) then
                route[#route + 1] = node
            end
        end
    end
    QuestLoomRouter.ApplyCustomOrder(route, lock.ranks, routePriorities, true)
    questLocations.AddUnlocked(start)
    PrioritizeManualStop(start)
    QuestLoomRouter.FitLockedFollowUps(route, start, lock.ranks, followUps, routePriorities)
end

function questLocations.PlanGoals(start, routing, recalculate, outdoors)
    local sort = routing.partyQuestSort
    local completing = routing.completionist == true and #routeCandidates > 0
    local strategies = QuestLoomRouter.PriorityOrder(routing)
    local inventory = QuestLoomRouter.UsesSort(routing, "items") and addon.QuestItems.Get()
    local deliveries = inventory and inventory.bagsKnown and inventory.turnIns
    local sites
    if deliveries and outdoors and #inventory.pickups > 0 and addon.BankRoute.Enabled(DB) and not PartyPlan.ControlsLocked() then
        sites = addon.BankRoute.Sites(start, DB, MapPosition, QueueRebuild)
    end
    local continuation = TaxiContinuation(start, sort)
    local compareTravel = routing.ignoreGreenPriority and not currentDungeon and (recalculate or not routing.customRoute)
        and (sort == "route" or sort == "xp" or sort == "gold")
    local pickupGroups
    if start then
        local counts = QuestLoomRouter.UsesSort(routing, "teammates") and addon.PartyProgress.SharedCounts(routeCandidates)
        local buckets = {}
        local tierCount = QuestLoomRouter.DifficultyTiers.red
        for _, stop in ipairs(routeCandidates) do
            local source = deliveries and stop.kind == "turnIn" and deliveries[stop.questID]
            if source == "bank" and not (sites and sites[1]) then source = nil end
            stop.itemSource = source or nil
            local yardsSq = questLocations.MeasureGoal(stop, start, sort, counts)
            local rank = stop.difficultyTier
            -- A ready hand-in in a different world space has no walking leg
            -- from the player. Plan the directly mappable work first, including
            -- neighboring zones, then apply the same tiers to deferred stops.
            if stop.mapID ~= start.mapID and not yardsSq then rank = tierCount + rank end
            if stop == continuation then
                route[1] = MergeNearbyStops({ stop })[1]
                route[1].taxiContinuation = true
            else
                local bucket = buckets[rank] or {}
                buckets[rank] = bucket
                bucket[#bucket + 1] = stop
            end
        end
        local origin = continuation and QuestLoomRouter.Exit(route[1]) or start
        for rank = 1, 2 * tierCount do
            if buckets[rank] then
                for _, stop in ipairs(OrderTier(buckets[rank], origin, sort, completing, start, strategies)) do
                    route[#route + 1] = stop
                end
                origin = QuestLoomRouter.Exit(route[#route])
            end
        end
        if not strategies and sort ~= "areas" and sort ~= "travel" and not compareTravel and not manualNext and not continuation and not DungeonFocus() and #route > 1 then
            if sort == "xp" or sort == "gold" and not completing or completing and route[1].kind == "objective" then
                QuestLoomRouter.PromoteNearbyObjective(route, start, addon.MinimapOverlay.DifferentFloors, sort == "xp")
            end
        end
        if not strategies and sort == "route" and not completing and hasQuestRoom and #pickupCandidates > 0 then
            pickupGroups = MergeNearbyStops(pickupCandidates)
            AddSmartRoutePickups(route, start, pickupGroups)
        end
    end
    if not strategies and start and not continuation and not completing and sort == "xp" and #pickupCandidates > 0
        and not QuestLoomRouter.UrgentTurnIn(route[1]) then
        QuestLoomRouter.AddXPPickup(route, MergeNearbyStops(pickupCandidates), start, questSlots,
            addon.QuestieLocations.PickupTargetMatcher(route))
    end
    if start and not continuation and routing.completionist and (completing or #route == 0)
        and not QuestLoomRouter.UrgentTurnIn(route[1]) then AddNearbyFollowUp(start) end
    if not manualNext or manualNext.action ~= "pickup" then PrioritizeManualStop(start) end
    if start and hasQuestRoom and #pickupCandidates > 0 then
        questLocations.AddUnlocked(start)
        QuestLoomRouter.AddRoutePickups(route, pickupGroups or MergeNearbyStops(pickupCandidates), start, questSlots,
            addon.MinimapOverlay.DifferentFloors, completing)
    end
    if manualNext and manualNext.action == "pickup" then PrioritizeManualStop(start) end
    if not strategies and start and (recalculate or not routing.customRoute) and not continuation and not DungeonFocus()
        and (sort == "route" or sort == "xp" or sort == "gold") then
        QuestLoomRouter.PairNearbyObjectives(route, start, addon.MinimapOverlay.DifferentFloors)
        if compareTravel and not manualNext and #route > 1 then
            local adjustment = TravelPlanner.FirstStopTransportAdjustment(start, route, travelContext or walkingTravel, ReadyHearth())
            QuestLoomRouter.LeadWithLocalObjective(route, start, addon.MinimapOverlay.DifferentFloors, adjustment)
        end
    end
    if start and not completing and not DungeonFocus() and routing.gatheringDetours and #route > 0 then
        local nodes = Gathering.GetNodes(start.mapID, MapPosition)
        route = Gathering.AddDetours(route, nodes, start, visitedGathering, lastSortRefresh,
            route[1].manualNext or route[1].taxiContinuation or route[1].localObjective or (sort == "xp" and route[1].pickupCount > 0))
    end
    return sites
end

function questLocations.Shopping(start, outdoors, sort, lock)
    if addon.VendorRoute then
        local first = route[1]
        local protectFirst = first and (first.manualNext or first.taxiContinuation or first.localObjective or QuestLoomRouter.UrgentTurnIn(first)
            or (outdoors and first.turnInCount > 0 and QuestLoomRouter.FindNearbyTurnIn(route, start) == first))
        local compareChains = not lock and outdoors and not protectFirst and (sort == "xp" or sort == "route")
        local home
        local function ShoppingHome()
            if home == nil then home = ReadyHearth() or false end
            return home or nil
        end
        local vendor = addon.VendorRoute.Insert(route, routePriorities, outdoors and start or nil, protectFirst,
            ShoppingHome, travelContext or walkingTravel, compareChains and CanPickUp)
        if compareChains and not vendor then
            TravelPlanner.PromoteChainHandIn(start, route, routePriorities, travelContext or walkingTravel, ShoppingHome(), function(ready)
                return addon.QuestieLocations.HubFollowUpVisits(ready, MapPosition, CanPickUp, QueueRebuild)
            end)
        end
        if addon.ProfessionRoutes then
            local lead = route[1]
            addon.ProfessionRoutes.Insert(route, outdoors and start or nil,
                protectFirst or lead and (lead.chainTravelSaved or lead.vendorHandIns), ShoppingHome, travelContext or walkingTravel)
        end
    end
end

local function ApplyRouteOrder(start, recalculate)
    if questLocations.livingRoute then return end
    if PlanningPaused() then return end
    if taxiIntent and not taxiIntent.landed then return end
    if Terrain then Terrain.BeginPass() end
    if start and pickupOrigin then
        start.routeRegion, start.inRegion = pickupOrigin.routeRegion, pickupOrigin.inRegion
        start.returnChain = pickupOrigin.returnChain
    end
    PrepareTravel(start)
    lastSortRefresh = GetTime()
    lastOrderOrigin = start
    local previous = route
    local lock = questLocations.ActiveLock()
    if lock and not start then UpdateDisplay() return end
    if recalculate then lock = nil end
    route, routePriorities = {}, {}
    returningFromGathering = nil
    local routing = PartyPlan.RouteOptions(DB.options)
    local outdoors = start and not DungeonFocus() and not currentDungeon
        and not (IsInInstance and IsInInstance()) and not Unavailable(UnitIsDeadOrGhost)
    local bankSites
    if lock then
        questLocations.LockedGoals(start, routing, lock)
    else
        bankSites = questLocations.PlanGoals(start, routing, recalculate, outdoors)
        -- Keep shop insertions, but skip chain promotions that reorder ranked quests.
        questLocations.Shopping(start, outdoors, not routing.sortThen and routing.partyQuestSort)
    end
    local partyRoute = PartyPlan.Apply(route, routePriorities, start, lock, recalculate)
    questLocations.personalRoute = partyRoute and route or nil
    if partyRoute and lock then
        QuestLoomRouter.ExtendLockedOrder(route, lock.ranks, routePriorities)
        -- Local shopping stops must never become part of the shared proposal.
        route = {}
        for i, stop in ipairs(partyRoute) do route[i] = stop end
    elseif partyRoute then
        route = partyRoute
    end
    if addon.TrainerRoute and outdoors and not partyRoute and not PartyPlan.ControlsLocked() then
        addon.TrainerRoute.Insert(route, start, DB, MapPosition, QueueRebuild)
    end
    if start and not partyRoute and not PartyPlan.ControlsLocked() then addon.DungeonPickups.Insert(start) end
    addon.GearRoute.Insert(route, start, currentDungeon, DungeonFocus(), skippedTasks, questLocations.moved)
    if addon.LibraryBooks then addon.LibraryBooks.Insert(route, start, currentDungeon, DungeonFocus(), skippedTasks) end
    local bank = outdoors and not partyRoute and not PartyPlan.ControlsLocked() and addon.BankRoute
    -- Personal map pins never enter a shared proposal. Restore explicitly
    -- ranked pins here. New pins go ahead of the finished route below.
    local pinRanks = not partyRoute and (lock and lock.ranks or not recalculate and routing.customRoute)
    for _, pin in ipairs(questLocations.mapStops) do
        pin.manualNext = pin.pinID and true or not (pinRanks and pinRanks[pin.mapKey]) or nil
        if not pin.manualNext then route[#route+1] = pin end
    end
    -- Respect an explicitly dragged bank stop. A new pickup must be placed
    -- against the final quest order, including an existing custom route.
    local customBank = bank and not recalculate and routing.customRoute and routing.customRoute["bank:personal"]
    if customBank then bank.Insert(route, start, DB, MapPosition, QueueRebuild, false, bankSites) end
    if start and not lock and not recalculate and not partyRoute and routing.customRoute then
        -- Return-chain stops are temporarily absent while the prerequisite
        -- index builds. Don't lose their dragged ranks during that first pass.
        if not (start.returnChain and addon.QuestieLocations.PrerequisiteRevision() == 1) then
            routing.customRoute = QuestLoomRouter.RemainingCustomOrder(route, routing.customRoute, routePriorities, DB.skipped, skippedPickups)
        end
        if routing.customRoute then QuestLoomRouter.ApplyCustomOrder(route, routing.customRoute, routePriorities) end
    end
    if bank and not customBank then
        local preferItems = routing.partyQuestSort == "items" and not lock and (recalculate or not routing.customRoute)
        bank.Insert(route, start, DB, MapPosition, QueueRebuild, preferItems, bankSites)
    end
    if lock then
        if not partyRoute then
            QuestLoomRouter.ApplyCustomOrder(route, lock.ranks, routePriorities, true)
            QuestLoomRouter.ExtendLockedOrder(route, lock.ranks, routePriorities)
        end
        questLocations.Shopping(start, outdoors, routing.partyQuestSort, lock)
        if lock.shopOrder and not partyRoute then
            QuestLoomRouter.RestoreDraggedShops(route, lock.shopOrder, routePriorities)
        end
    end
    if outdoors and not partyRoute and not PartyPlan.ControlsLocked() then
        local sort = routing.partyQuestSort
        questLocations.ProjectChains(start, not lock and not manualNext
            and (sort == "region" or sort == "route" or sort == "xp"))
    end
    if #questLocations.mapStops > 0 then
        if route == partyRoute then route = {unpack(route)} end
        for i=#questLocations.mapStops,1,-1 do
            local pin = questLocations.mapStops[i]
            if pin.manualNext then table.insert(route, 1, pin) end
        end
    end
    RefreshRouteIndex()
    UpdateDisplay(start, previous)
    if recalculate then addon.Tracker.routeLock = questLocations.SnapshotOrder() end
end

ApplyRouteOrder = Profiler.Wrap("Rank route stops", ApplyRouteOrder)

local function Rebuild()
    if not routeEnabled then UpdateDisplay() return end
    if questLocations.livingRoute then UpdateDisplay() return end
    if PlanningPaused() then return end
    resumePending = nil
    -- The taxi ticker verifies the arrival and queues a rebuild. Don't rerank
    -- from an intermediate position if the route timer fires first.
    if taxiIntent and not taxiIntent.landed then return end
    local start = PlayerPosition()
    local lock = questLocations.ActiveLock()
    local recalculate = lock and lock.refresh and start ~= nil
    if lock and not start then UpdateDisplay() return end
    if recentTurnIn and not NearRecentTurnIn(start, GetTime()) then recentTurnIn = nil end
    if Terrain then Terrain.BeginPass() end
    -- A full rebuild may follow terrain learning or a change to ground routing.
    -- Moving-player sorts can reuse the same indexed flight graph in between.
    travelSnapshot = nil
    terrainDirty = false
    routeCandidates, deferredGrey, hasQuestRoom, questSlots = {}, {}, true, math.huge
    pickupCandidates, minimapInterests, nextPickupExpiry = {}, {}, math.huge
    pickupOrigin, questLocations.deferred = start, {}
    if start then
        local count, nativePOIs
        local routing = PartyPlan.RouteOptions(DB.options)
        questLocations.Scope(start, routing)
        local difficultyContext = QuestLoomRouter.DifficultyContext()
        addon.QuestieLocations.BeginPickupPass(difficultyContext,
            routing.includeDungeonQuests or DungeonFocus() ~= nil, routing.questDifficulty)
        routeCandidates, count, nativePOIs = GetQuestStops(start, difficultyContext)
        local capacity = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
        if (not issecretvalue or not (issecretvalue(count) or issecretvalue(capacity)))
            and type(count) == "number" and type(capacity) == "number" and capacity > 0 then
            questSlots = math.max(0, capacity - count)
            hasQuestRoom = questSlots > 0
        end
        local planning = not lock or recalculate
        if not planning then
            for _, stop in ipairs(routeCandidates) do
                if stop ~= routePriorities[stop.questID] then lock.objectives[stop.questID] = PartyPlan.ObjectiveMask(stop) end
            end
        end
        local handIns = planning and routing.completionist and CompletionHandIns()
        local now = GetTime()
        for id, expiry in pairs(questLocations.handIns) do
            if expiry <= now then questLocations.handIns[id] = nil
            else nextPickupExpiry = math.min(nextPickupExpiry, expiry) end
        end
        if ((planning or next(questLocations.handIns)) and hasQuestRoom) or DB.options.minimapInterests then
            pickupCandidates = GetPickupCandidates(start, nativePOIs, difficultyContext)
        end
        if handIns and hasQuestRoom then MarkCompletionHubs(handIns) end
        if DB.options.minimapInterests then
            for _, stop in ipairs(routeCandidates) do
                if stop.kind == "turnIn" then minimapInterests[#minimapInterests + 1] = stop end
            end
            for _, stop in ipairs(pickupCandidates) do minimapInterests[#minimapInterests + 1] = stop end
        end
    end
    addon.DungeonPickups.Refresh(start)
    ApplyRouteOrder(start, recalculate)
end

Rebuild = Profiler.Wrap("Rebuild route", Rebuild)

function addon.Tracker.CanMoveDestination(stop)
    if not routeEnabled or questLocations.livingRoute then return false end
    if PlanningPaused() then return false, "Wait until combat ends to move a destination." end
    if taxiIntent and not taxiIntent.landed then return false, "Wait until you land to move a destination." end
    if stop.mapKey then
        if not stop.pinID or PartyPlan.CanCollaborate() then return true end
        return false, "The party leader has locked waypoints."
    end
    if stop.partyMembers and not PartyPlan.IsLeader() then
        if stop.kind ~= "objective" then return false, "This stop has a fixed location." end
        if PartyPlan.CanCollaborate() then return true end
        return false, "The party leader has locked waypoints."
    end
    if PartyPlan.ControlsLocked() or (PartyPlan.Current() and not stop.partyMembers) then
        return false, "This stop has a fixed location."
    end
    if stop.kind == "gear" then return true end
    if stop.kind ~= "objective" or stop.pickupCount > 0 or stop.turnInCount > 0 then
        return false, "This stop has a fixed location."
    end
    for _, id in ipairs(stop.questIDs) do
        local candidate = FindQuestCandidate(id)
        if not candidate or candidate.fieldStep then return false, "This quest step has a fixed location." end
    end
    -- A teammate-only objective has no entry in our personal quest log.
    return #stop.questIDs > 0 or stop.partyMembers ~= nil
end

function addon.Tracker.MoveDestination(source, mapID, x, y)
    if not IsWaypoint(mapID, x, y) then return end
    local point = MapPosition(mapID, x, y)
    if (source and source.mapKey) or (Finite(point.worldX) and Finite(point.worldY)) then questLocations.SetDestination(source, point) end
end

function questLocations.SetDestination(source, point)
    local stop = QuestLoomRouter.CurrentWaypoint(route, source)
    if not stop or not addon.Tracker.CanMoveDestination(stop) then return end
    if stop.mapKey then
        if not point or questLocations.HasPin(point) then return end
        if stop.pinID then return addon.PartyWaypoints.Edit(stop, point) end
        local pin = questLocations.MakeMapPin(point.mapID, point.x, point.y)
        if not pin then return end
        for i, old in ipairs(questLocations.mapStops) do
            if old == stop then
                pin.mapKey, questLocations.mapStops[i] = old.mapKey, pin
                QueueRebuild()
                return
            end
        end
        return
    end
    if point and pickupOrigin and pickupOrigin.inRegion and not pickupOrigin.inRegion(point) then return end
    if stop.partyMembers then
        if not PartyPlan.IsLeader() then return PartyPlan.RequestDestination(stop, point) end
        if source.objectives == stop.objectives and PartyPlan.SetDestination(stop, point) then
            ApplyRouteOrder(PlayerPosition())
        end
        return
    end
    if stop.kind == "gear" then
        questLocations.moved[stop.gearItems[1].key] = point
    elseif stop.objectiveIndex then
        local moved = questLocations.moved[stop.questID] or {}
        moved.byObjective = moved.byObjective or {}
        moved.byObjective[stop.objectiveIndex] = point
        questLocations.moved[stop.questID] = moved
    else
        for _, id in ipairs(stop.questIDs) do questLocations.moved[id] = point end
    end
    Rebuild()
end

local function AdvanceGathering(expires, player)
    local stop = route[1]
    visitedGathering[stop.nodeKey] = expires
    returningFromGathering = player and stop or nil
    local remaining = {}
    for index = 2, #route do remaining[#remaining + 1] = route[index] end
    route = remaining
    if DB.options.customRoute and not PartyPlan.Current() then
        DB.options.customRoute = QuestLoomRouter.RemainingCustomOrder(route, DB.options.customRoute, routePriorities, DB.skipped, skippedPickups)
    end
    RefreshRouteIndex()
    UpdateDisplay(player)
end

local function UpdateRouteTick()
    PartyPlan.Tick()
    if XPMonitor then XPMonitor.Tick() end
    if questLocations.UpdateBody() or questLocations.livingRoute then UpdateDisplay() return end
    if PlanningPaused() then
        -- The overlays still project the saved trail from the moving player.
        resumePending = true
        UpdateDisplay()
        return
    end
    if resumePending then
        -- Combat flags can outlast the regen event and its queued refresh.
        if not refreshQueued then Rebuild() end
        return
    end
    if Unavailable(UnitOnTaxi) then
        if not ridingTaxi then
            ridingTaxi = true
            UpdateDisplay()
        end
        return
    elseif ridingTaxi then
        ridingTaxi = false
        Rebuild()
        return
    end
    local routing = PartyPlan.RouteOptions(DB.options)
    -- The zone event can precede the new map ID, especially after loading.
    -- Check before the lock and full-log shortcuts that skip pickup scans.
    if not refreshQueued and not routing.areas and not routing.trackerAllAreas and not DungeonFocus()
        and not currentDungeon and not (IsInInstance and IsInInstance()) then
        local map = C_Map.GetBestMapForUnit("player")
        if map and (not pickupOrigin or map ~= pickupOrigin.mapID or not pickupOrigin.routeRegion) then
            local region = addon.QuestieLocations.RegionMap(map)
            if region and (not pickupOrigin or region ~= pickupOrigin.routeRegion) then
                Rebuild()
                return
            end
        end
    end
    local sort = routing.partyQuestSort
    local now = GetTime()
    local stop = route[1]
    local player
    if recentTurnIn then
        player = PlayerPosition()
        if not NearRecentTurnIn(player, now) then
            recentTurnIn = nil
            QueueRebuild()
            return
        end
    end
    if Terrain and Terrain.Enabled() and DB.options.terrainLearn then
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
    local lock = questLocations.ActiveLock()
    if lock then
        player = player or PlayerPosition()
        if lock.refresh and player and not refreshQueued then
            Rebuild()
        elseif player and now - lastSortRefresh >= 3 and (routing.vendorRouting or addon.ProfessionRoutes.Enabled())
            and (not lastOrderOrigin or QuestLoomRouter.Distance(lastOrderOrigin, player) >= 20) then
            ApplyRouteOrder(player)
        else
            UpdateDisplay(player)
        end
        return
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
        return
    end
    if hasQuestRoom and now - lastSortRefresh >= 3 then
        player = player or PlayerPosition()
        if player and (not pickupOrigin or player.mapID ~= pickupOrigin.mapID
            or QuestLoomRouter.Distance(pickupOrigin, player) >= 75) then
            QueueRebuild()
            return
        elseif player and #pickupCandidates > 0 and (not lastOrderOrigin
            or QuestLoomRouter.Distance(lastOrderOrigin, player) >= 14) then
            ApplyRouteOrder(player)
            return
        end
    end
    if sort == "region" and now - lastSortRefresh >= 3 then
        player = player or PlayerPosition()
        if player and lastOrderOrigin and QuestLoomRouter.Distance(lastOrderOrigin, player) >= 75 then
            ApplyRouteOrder(player)
            return
        end
    end
    if sort == "route" then
        player = player or PlayerPosition()
        if routing.ignoreGreenPriority and not routing.customRoute and not manualNext and not PartyPlan.Current()
            and player and now - lastSortRefresh >= 3 and lastOrderOrigin
            and QuestLoomRouter.Distance(lastOrderOrigin, player) >= 20 then
            ApplyRouteOrder(player)
            return
        end
        local nearby = not routing.customRoute and not PartyPlan.Current()
            and not manualNext and not QuestLoomRouter.UrgentTurnIn(stop) and player
            and QuestLoomRouter.FindNearbyTurnIn(route, player)
        if nearby and nearby ~= route[1] and stop.kind ~= "bank" then
            ApplyRouteOrder(player)
            return
        end
        if routing.hearthstoneRouting and now - lastSortRefresh >= 3 then
            for index = 1, math.min(5, #route) do
                if route[index].kind == "vendor" then
                    ApplyRouteOrder(player)
                    return
                end
            end
        end
        if addon.ProfessionRoutes.Enabled() and now - lastSortRefresh >= 5 and player
            and (not lastOrderOrigin or QuestLoomRouter.Distance(lastOrderOrigin, player) >= 20) then
            ApplyRouteOrder(player)
            return
        end
        UpdateDisplay(player)
    elseif (sort == "distance" or sort == "teammates" or sort == "xp" or sort == "gold") and now - lastSortRefresh >= 3 then
        player = player or PlayerPosition()
        ApplyRouteOrder(player)
    else
        UpdateDisplay()
    end
end

UpdateRouteTick = Profiler.Wrap("Route update tick", UpdateRouteTick)

QueueRouteRefresh = function(kind)
    if PlanningPaused() then return end
    if refreshQueued then
        if kind == "rebuild" then refreshQueued = kind end
        return
    end
    refreshQueued = kind
    C_Timer.After(0.4, function()
        local pending = refreshQueued
        refreshQueued = nil
        if pending == "rebuild" then Rebuild()
        elseif routeEnabled then
            local start = PlayerPosition()
            if not start or not pickupOrigin or start.mapID ~= pickupOrigin.mapID then Rebuild()
            else ApplyRouteOrder(start) end
        end
    end)
end

QueueRebuild = function() QueueRouteRefresh("rebuild") end

local function StartRoute()
    DB.options.routePaused = nil
    routeEnabled = true
    questLocations.UpdateBody()
    PartyPlan.SetActive(true)
    if XPMonitor then XPMonitor.SetRouteEnabled(true) end
    QueueRebuild()
    UpdateDisplay()
    if not ticker then
        ticker = C_Timer.NewTicker(1, UpdateRouteTick)
    end
end

local function StopRoute()
    DB.options.routePaused = true
    if addon.VendorRoute then addon.VendorRoute.UpdateVisits(nil, nil) end
    resumePending = nil
    routeEnabled, ridingTaxi, questLocations.personalRoute = false, false, nil
    questLocations.livingRoute = nil
    PartyPlan.SetActive(false)
    PrepareTravel(nil)
    if XPMonitor then XPMonitor.SetRouteEnabled(false) end
    route = {}
    manualNext, recentTurnIn, taxiIntent, questLocations.flightReturn = nil, nil, nil, nil
    pickupOrigin, questLocations.deferred = nil, nil
    routeCandidates, routePriorities, deferredGrey = {}, {}, {}
    pickupCandidates, minimapInterests, routedQuests = {}, {}, {}
    routedGathering, returningFromGathering = {}, nil
    if Terrain then Terrain.ResetSample() end
    if ticker then ticker:Cancel() ticker = nil end
    UpdateDisplay()
end

function addon.Tracker.ToggleWaypointAdvice()
    if routeEnabled then StopRoute() else StartRoute() end
end

function questLocations.MakeMapPin(mapID, x, y, site, info)
    if not IsWaypoint(mapID, x, y) then return end
    local zone = C_Map.GetMapInfo(mapID)
    if not zone then return end
    local pin = MapPosition(mapID, x, y)
    local name = site and (site.label or site.name or site.title) or info and info.title
    pin.mapName = zone.name or "Unknown zone"
    pin.kind = "mapPin"
    pin.label = name or pin.mapName
    pin.title, pin.questIDs, pin.questNames = pin.label, {}, {pin.label}
    pin.turnInCount, pin.pickupCount, pin.possiblePickupCount = 0, 0, 0
    pin.detail = string.format("%.1f, %.1f", x*100, y*100)
    if site then
        pin.mapIcon = site.serviceIcon or site.icon or info and info.icon
        if site.recipeItems and site.recipeItems[1] then pin.mapIcon = addon.ProfessionRoutes.ItemIcon(site) end
        pin.elevation, pin.elevationMap = site.elevation, site.elevationMap
        pin.floorNumber, pin.floorHint = site.floorNumber, site.floorHint
        local detail = site.detail or info and info.detail
        pin.mapDetail = detail
        if detail then pin.detail = detail .. " · " .. pin.detail end
    end
    return pin
end

function questLocations.HasPin(point)
    for _, old in ipairs(questLocations.mapStops) do
        if old.mapID == point.mapID and math.abs(old.x-point.x) < .000001 and math.abs(old.y-point.y) < .000001 then
            return true
        end
    end
end

function questLocations.Alert(pin)
    pin.flashAt = GetTime()
    if _G.PlaySound then pcall(_G.PlaySound, _G.SOUNDKIT and _G.SOUNDKIT.MAP_PING or 3175, "SFX") end
    local map = addon.Tracker.routeMap
    if pin.dungeonInstance then
        map = map and map.dungeonView
        if not map or not map:IsVisible() then return end
    end
    if pin.pinID and map and map.FocusWaypoint then map:FocusWaypoint(pin) end
end

function questLocations.UpdatePartyPins(pins, fresh)
    local stops = questLocations.mapStops
    local outdoor
    for i=#stops,1,-1 do
        if stops[i].pinID then
            table.remove(stops, i)
            outdoor = true
        end
    end
    for i=#pins,1,-1 do
        if not pins[i].dungeonInstance then
            table.insert(stops, 1, pins[i])
            outdoor = true
        end
    end
    addon.DungeonOverlay.SetShared(pins)
    if routeEnabled and outdoor then QueueRebuild() end
    if fresh and (routeEnabled or fresh.dungeonInstance) then questLocations.Alert(fresh) end
end

function addon.Tracker.AddMapWaypoint(mapID, x, y, site, info)
    local pin = questLocations.MakeMapPin(mapID, x, y, site, info)
    if not pin or questLocations.HasPin(pin) then return end
    if not routeEnabled then StartRoute() end
    if addon.PartyWaypoints.Add(pin) then return end
    questLocations.pinSerial = (questLocations.pinSerial or 0) + 1
    pin.mapKey = "map:" .. questLocations.pinSerial
    table.insert(questLocations.mapStops, 1, pin)
    QueueRebuild()
    questLocations.Alert(pin)
end

local function SkipWaypoint(source, selectedID)
    if questLocations.livingRoute then return end
    local stop = route[1]
    if source then stop = QuestLoomRouter.CurrentWaypoint(route, source) end
    if not routeEnabled or not stop then return end
    if stop.pinID then return addon.PartyWaypoints.Edit(stop) end
    if stop.mapKey then
        for i, pin in ipairs(questLocations.mapStops) do
            if pin == stop then table.remove(questLocations.mapStops, i) break end
        end
        QueueRebuild()
        return
    end
    if PartyPlan.ControlsLocked() then return end
    if stop.partyMembers then
        PartyPlan.Skip(stop)
        return
    end
    if source and (stop.kind == "book" or stop.kind == "gear") then
        -- Dragging a task out leaves its manual selection intact.
        skippedTasks[stop.bookID or stop.gearItems[1].key] = true
        QueueRouteRefresh("rank")
        return
    end
    if stop.kind == "book" then
        addon.LibraryBooks.Remove(stop.bookID)
        return
    end
    if stop.kind == "gear" then
        addon.GearRoute.Remove(stop.gearItems)
        return
    end
    if stop.kind == "bank" then
        addon.BankRoute.Skip(true)
        QueueRouteRefresh("rank")
        return
    end
    if stop.kind == "trainer" then
        addon.TrainerRoute.Skip(stop)
        QueueRouteRefresh("rank")
        return
    end
    if stop.kind == "vendor" then
        addon.VendorRoute.Skip()
        QueueRouteRefresh("rank")
        return
    end
    if stop.kind == "recipe" then
        addon.ProfessionRoutes.Skip(stop)
        QueueRouteRefresh("rank")
        return
    end
    if stop.nodeKey then
        visitedGathering[stop.nodeKey] = math.huge
        QueueRouteRefresh("rank")
        return
    end
    for _, questID in ipairs(stop.questIDs) do
        if not selectedID or selectedID == questID then
            if manualNext and manualNext.id == questID then manualNext = nil end
            if stop.objectiveIndex and questID == stop.questID then
                local skipped = questLocations.skippedObjectives[questID] or {}
                skipped[stop.objectiveIndex] = true
                questLocations.skippedObjectives[questID] = skipped
            elseif C_QuestLog.IsOnQuest(questID) then
                DB.skipped[questID] = true
            else
                skippedPickups[questID] = true
                addon.DungeonPickups.Clear(questID)
            end
        end
    end
    if stop == route[1] then taxiIntent = nil end
    QueueRebuild()
end

function addon.Tracker.RemoveMapWaypoint(stop)
    if stop and stop.pinID and not addon.PartyWaypoints.CanDelete(stop) then return end
    if not stop or stop.kind == "corpse" then return end
    if QuestLoomRouter.SameWaypoint(questLocations.pinnedStop, stop) then questLocations.pinnedStop = nil end
    SkipWaypoint(stop)
end

local function RebuildResettingSkips()
    if PartyPlan.ControlsLocked() then return end
    DB.skipped, skippedPickups, skippedTasks = {}, {}, {}
    questLocations.skippedObjectives = {}
    PartyPlan.ResetSkips()
    if addon.Tracker.routeLock then addon.Tracker.routeLock.refresh = true end
    visitedGathering = {}
    taxiIntent, questLocations.flightReturn = nil, nil
    if addon.VendorRoute then addon.VendorRoute.ResetSkip() end
    if addon.TrainerRoute then addon.TrainerRoute.Skip(nil) end
    if addon.BankRoute then addon.BankRoute.Skip(nil) end
    addon.ProfessionRoutes.ResetSkip()
    StartRoute()
end

local function KnownQuestOffer(id)
    local offer = questOffers[id]
    if offer and offer.expiresAt > GetTime() and offer.pickupGiver then return offer end
    for _, candidate in ipairs(pickupCandidates) do
        if candidate.questID == id and candidate.nativeOffer then return candidate end
    end
end

-- Personal dungeon preparation is session-only. Keep quest IDs rather than
-- frozen stops so new offers, alternate givers and completed steps stay current.
do
    local pickups, selected, candidates = {}, {}, {}
    addon.DungeonPickups = pickups

    function pickups.Clear(id)
        selected[id] = nil
    end

    function pickups.Set(key, rows, add)
        if add and (PartyPlan.Current() or PartyPlan.ControlsLocked()) then return end
        for _, row in ipairs(rows) do
            local id = row.questID
            if add then
                selected[id] = key
                skippedPickups[id], DB.skipped[id] = nil, nil
            elseif selected[id] == key then
                selected[id] = nil
            end
        end
        if routeEnabled then QueueRebuild() elseif add then StartRoute() end
    end

    local function Collect(key, start, ready, selectedOnly)
        local locations, nearest, rows = addon.QuestieLocations, {}, {}
        local function Eligible(id)
            return (not selectedOnly or selected[id] == key) and not C_QuestLog.IsOnQuest(id)
                and not C_QuestLog.IsQuestFlaggedCompleted(id)
        end
        local function Visit(id, point, title, live)
            local old = nearest[id]
            if old and old.kind == "pickup" then return end
            local stop = MakeQuestStop(point.mapID, point.x, point.y, id, title, live and "pickup" or "possiblePickup")
            stop.outside = start and start.inRegion and not start.inRegion(point) or false
            if old and not live then
                if old.outside ~= stop.outside then
                    if stop.outside then return end
                elseif not start or QuestLoomRouter.Distance(start, old) <= QuestLoomRouter.Distance(start, stop) then return end
            end
            locations.DescribePickup(stop, live and point.pickupGiver or point.giver)
            stop.pickupGiverName = point.pickupGiverName or stop.pickupGiverName
            stop.pickupReason = locations.DungeonLabel(key)
            stop.dungeonPickup, stop.selected = key, selected[id] == key
            nearest[id] = stop
        end
        local notice = locations.VisitDungeonPickups(key, Eligible, ready, Visit)
        -- Speaking with a giver suppresses predictions at that NPC. Prefer
        -- the actual offer, even if no predicted point survived the scan.
        for id, offer in pairs(questOffers) do
            if offer.expiresAt > GetTime() and Eligible(id) and locations.MatchesDungeon(key, id) then
                Visit(id, offer, offer.title, true)
            end
        end
        local context = QuestLoomRouter.DifficultyContext()
        for id, stop in pairs(nearest) do
            stop.difficulty, stop.level = QuestLoomRouter.QuestDifficulty(id, nil, context)
            stop.filtered = not QuestLoomRouter.WithinDifficulty(stop.difficulty, DB.options.questDifficulty)
            rows[#rows + 1] = stop
        end
        table.sort(rows, function(a, b)
            if a.outside ~= b.outside then return not a.outside end
            if a.mapName ~= b.mapName then return a.mapName < b.mapName end
            if a.title ~= b.title then return a.title < b.title end
            return a.questID < b.questID
        end)
        return rows, notice
    end

    function pickups.List(key, ready)
        local start = PlayerPosition()
        if start then questLocations.Scope(start, PartyPlan.RouteOptions(DB.options)) end
        local rows, notice = Collect(key, start, ready)
        local marked = {}
        for id, dungeon in pairs(selected) do
            if dungeon == key then marked[#marked + 1] = {questID=id} end
        end
        local party = PartyPlan.Current() or PartyPlan.ControlsLocked()
        if #rows == 0 then
            return rows, notice or "No eligible pickups with a known location.", marked, party
        end
        if party then notice = "Pickup waypoints need a personal route."
        elseif currentDungeon or (IsInInstance and IsInInstance()) then notice = "Pickup waypoints resume outside the instance."
        elseif DungeonFocus() and DungeonFocus() ~= key then notice = "Change the dungeon filter to route these pickups."
        elseif not hasQuestRoom then notice = "Pickup waypoints resume when you have quest log space."
        elseif rows[#rows].outside then notice = "Choose All areas to route outside this region." end
        return rows, notice, marked, party
    end

    -- Resolve eligibility once per rebuild, not on each moving-player sort.
    function pickups.Refresh(start)
        if #candidates > 0 then candidates = {} end
        if not next(selected) or not start or not hasQuestRoom or currentDungeon or (IsInInstance and IsInInstance()) then return end
        local focus, keys = DungeonFocus(), {}
        for id, key in pairs(selected) do
            if not CanPickUp(id) then selected[id] = nil
            elseif not focus or focus == key then keys[key] = true end
        end
        for key in pairs(keys) do
            for _, stop in ipairs(Collect(key, start, QueueRebuild, true)) do
                if not stop.outside and not stop.filtered then
                    addon.MinimapOverlay.ApplyGiverElevation(stop, DB.questGiverElevations, stop.pickupGiver)
                    candidates[#candidates + 1] = stop
                end
            end
        end
    end

    function pickups.Insert(start)
        if #candidates == 0 then return end
        local offers = {}
        for _, stop in ipairs(candidates) do
            if selected[stop.questID] and not FindRoutedQuest(stop.questID) then offers[#offers + 1] = stop end
        end
        if #offers == 0 then return end
        table.sort(offers, function(a, b) return a.questID < b.questID end)
        local first = QuestLoomRouter.PersonalStopStart(route, start)
        for _, group in ipairs(MergeNearbyStops(offers)) do
            QuestLoomRouter.InsertPersonalStop(route, start, group, first, QuestLoomRouter.Distance)
        end
    end
end

local function RestartQuest(id)
    if not IsQuestID(id) or PartyPlan.ControlsLocked() then return end
    local record = DB.questInventory.abandoned[id]
    if not record or C_QuestLog.IsOnQuest(id) or C_QuestLog.IsQuestFlaggedCompleted(id) then
        return "Quest already active or completed."
    end
    local player = PlayerPosition()
    if not player then return "Your map position is unavailable." end
    local offer = KnownQuestOffer(id)
    if not offer then
        local point = record.start
        if point and not (IsWaypoint(point.mapID, point.x, point.y) and C_Map.GetMapInfo(point.mapID)) then point = nil end
        local observed = point ~= nil
        point = point or addon.QuestieLocations.FindQuestStart(id, player, MapPosition)
        if not point then return "Quest pickup location unknown." end
        offer = MakeQuestStop(point.mapID, point.x, point.y, id, record.title, "possiblePickup")
        offer.pickupReason = observed and "Previously accepted here" or "Recorded quest start"
        offer.recordedStart = observed
        addon.QuestieLocations.DescribePickup(offer, point.giver)
        offer.pickupGiverName = point.name or offer.pickupGiverName
        addon.MinimapOverlay.ApplyGiverElevation(offer, DB.questGiverElevations, point.giver)
        offer.difficulty, offer.level = QuestLoomRouter.QuestDifficulty(id, nil, QuestLoomRouter.DifficultyContext())
    end
    questLocations.Scope(player, PartyPlan.RouteOptions(DB.options))
    if player.inRegion and not player.inRegion(offer) then return "Choose All areas to route to this pickup." end
    DB.skipped[id], skippedPickups[id], taxiIntent = nil, nil, nil
    manualNext = { id = id, action = "pickup", restart = offer }
    if routeEnabled then Rebuild() else StartRoute() end
end

local function InspectQuest(id)
    if not IsQuestID(id) then return end
    local stop, index, pickup = FindRoutedQuest(id)
    local candidate = FindQuestCandidate(id, stop and stop.objectiveIndex) or (questLocations.deferred and questLocations.deferred[id])
    local chosen = pickup or candidate
    local native = candidate and candidate.nativePosition
    local details = { canPrefer = native ~= nil, prefer = DB.options.preferGameWaypoints[id] == true,
        zones = candidate and candidate.objectiveZones, zone = DB.options.objectiveZones[id],
        canMakeNext = index ~= nil and not (pickup and pickup.chainParent), manual = manualNext and manualNext.id == id,
        prerequisites = addon.QuestieLocations.KnownPrerequisites(id), alternatives = {} }
    if stop then
        details.target = (chosen and (chosen.targetLabel or chosen.pickupGiverName or chosen.label) or stop.label)
        details.location = DescribePosition(stop)
        details.source = (pickup and (pickup.nativeOffer and "Game map · quest start"
            or pickup.recordedStart and "Previously accepted here"
            or pickup.kind == "pickup" and "Game-confirmed offer · observed position"
            or (addon.QuestieLocations.Source or "QuestieDB") .. " · unconfirmed offer")) or (candidate and candidate.locationSource)
        if chosen and (stop.x ~= chosen.x or stop.y ~= chosen.y or stop.mapID ~= chosen.mapID) then
            details.source = "Shared route stop · " .. (stop.locationSource or "nearby quest location")
        end
        details.reason = index == 1 and QuestLoomRouter.StopReason(stop, PartyPlan.RouteOptions(DB.options).partyQuestSort, PartyPlan.RouteOptions(DB.options).completionist)
            or ("Route stop #" .. index)
        if index > 1 and candidate and not pickup and candidate.difficultyReason then
            details.reason = details.reason .. " · " .. candidate.difficultyReason
        elseif index > 1 and not stop.customOrder and candidate and candidate.difficultyTier > QuestLoomRouter.DifficultyTiers.normal then
            details.reason = details.reason .. " · " .. (candidate.difficulty == "red" and "Red" or "Orange")
                .. " objective, scheduled after easier work"
        end
        if stop.movedDestination or (not stop.partyMembers and candidate and candidate.movedDestination) then
            details.prefer = false
            details.selection = "Custom farming location. Shift-click the map token to restore the original spot."
        elseif details.prefer and native then
            details.selection = "Your game-marker preference is active."
        elseif details.zones then
            details.selection = details.zone == candidate.mapID and "Using your chosen objective zone."
                or "Automatic zone based on enemy difficulty, expected effort and travel."
        elseif candidate and candidate.fieldStep then
            details.selection = "The quest needs this interaction before its kill objective."
        elseif candidate and candidate.spawnPlan then
            details.selection = "Estimated travel, combat and drops favored this sweep."
        elseif candidate and candidate.targetLabel then
            details.selection = "Preferred a nearby eligible target with a lower mob level."
        elseif candidate and native and candidate.locationSource == "Game quest marker" then
            details.selection = "The game supplied a usable quest waypoint."
        end
        if candidate and candidate.greyReason then
            details.selection = "Kept on route · " .. candidate.greyReason
        end
    elseif candidate and questLocations.deferred and questLocations.deferred[id] then
        details.reason = "Outside the current region"
        details.selection = "Choose All areas to route here."
    elseif deferredGrey[id] then
        details.reason = "Grey quest left off the route"
        details.selection = "No known non-grey unlock, wearable upgrade, or class quest requirement."
    end
    if native and (not stop or QuestLoomRouter.Distance(native, stop) > 8) then
        details.alternatives[#details.alternatives + 1] = "Game marker · " .. DescribePosition(native)
    end
    -- Keep inspection independent of the expanded rows and their minimap cache.
    local player = PlayerPosition()
    local target = chosen or stop
    if target and IsWaypoint(target.mapID, target.x, target.y) then details.mapTarget = target end
    if player and not pickup then
        local zone = details.mapTarget and details.mapTarget.mapID
        if not zone and (addon.QuestItems.GetActiveQuests() or EMPTY)[id] then
            zone = NextQuestWaypoint(id, player.mapID)
        end
        local cache = questLocations.inspector
        if not cache or not cache.selected[id] then
            cache = {selected = {[id] = true}}
            questLocations.inspector = cache
        end
        details.sites = questLocations.Get(player, cache.selected, zone, cache)
    end
    if player and stop and candidate and candidate.kind == "objective" then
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
                .. " (historical " .. (addon.QuestieLocations.Source or "QuestieDB") .. " sighting, not live)"
        end
    end
    return details
end

local function PrintHelp()
    print("QuestLoom: /ql options, /ql config, /ql windows [on|off|status], /ql show, /ql hide, /ql start, /ql stop, /ql rebuild, /ql next, /ql guild, /ql party, /ql share [all], /ql say, /ql items, /ql gear, /ql books, /ql abandon, /ql review, /ql hearth, /ql flights, /ql transit, /ql boats, /ql zeppelins, /ql tracker [on|off], /ql xp reset, /ql reset-skips, /ql profile, /ql scan [debug], /ql voice debug, /ql download, /ql graph [item], /ql path, /ql debug, /ql errors")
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

function questLocations.PathReport()
    local city = addon.CityPaths
    local function Describe(p)
        if not p or not Finite(p.mapID) or not Finite(p.x) or not Finite(p.y) then return "Position unavailable" end
        local where = string.format("%d %.1f,%.1f", p.mapID, p.x*100, p.y*100)
        if not city or not city.maps[p.mapID] then return where end
        local cell, reason = city.Locate(p)
        local z = city.Height(p)
        where = where .. (Finite(z) and string.format(" z %.1f", z) or " · map only")
        return where .. " · " .. (cell and "cell " .. cell or reason or "no cell")
    end
    local loaded = {}
    for _, data in pairs(city and city.maps or EMPTY) do
        if data.mesh then loaded[#loaded+1] = data.name end
    end
    table.sort(loaded)
    print("QuestLoom · " .. (#loaded > 0 and table.concat(loaded, ", ") .. " navigation loaded" or "City data missing · Restart WoW")
        .. " · " .. #route .. " stops")
    print("Player · " .. Describe(PlayerPosition()))
    for i=1,math.min(#route, 10) do
        local stop = route[i]
        print(i .. " · " .. Describe(stop) .. " · " .. (stop.terrainHint or "No path selected"))
    end
end

local function DebugQuestAPI()
    local action = addon.ActionLog.LatestAction()
    if action then
        print("QuestLoom · Last blocked UI action · " .. action)
    end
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
    elseif command == "next" then SkipWaypoint()
    elseif command:match("^mark%s") then
        local kind = command:match("^mark%s+(%a+)$")
        local player = PlayerPosition()
        local key, added = Gathering.MarkHere(kind, player, MapPosition)
        if not Gathering.Styles[kind] then
            print("Use /ql mark herb, /ql mark ore or /ql mark fish.")
        elseif not key then
            print("QuestLoom could not get a map position here.")
        elseif added then
            print(Gathering.Styles[kind].spot .. " saved for this character.")
            if routeEnabled and PartyPlan.RouteOptions(DB.options).gatheringDetours then ApplyRouteOrder(player) end
        else
            print("QuestLoom already has a spot of this type nearby.")
        end
    elseif command == "party" then addon.Tracker.Show()
    elseif command == "party debug" then PartyPlan.ShowDiagnostics()
    elseif command == "guild" then addon.GuildFinderView.Show()
    elseif command == "share" and PartyShare then PartyShare.OpenNext()
    elseif command == "share all" and PartyShare then PartyShare.StartAll()
    elseif command == "say" and addon.QuestCompletionVoice then addon.QuestCompletionVoice.SayNext()
    elseif command == "items" then addon.Tracker.ShowQuestItems()
    elseif command == "inventory" then addon.CharacterInventoryView.Show()
    elseif command == "gear" then addon.Tracker.ShowGear()
    elseif command == "books" or command == "library" then
        addon.SettingsPanel.Open("Questing")
    elseif command == "review" or command == "abandon" then addon.Tracker.ShowQuestReview()
    elseif command == "flights" then ShowFlights()
    elseif command == "fishing" then addon.FishingWeapons.Report()
    elseif command == "thanks" and addon.BuffThanks then addon.BuffThanks.Report()
    elseif command == "transit" then addon.Transit.Report()
    elseif command == "boats" then addon.Transit.Report("Boat")
    elseif command == "zeppelins" or command == "zepplins" or command == "zeps" then addon.Transit.Report("Zeppelin")
    elseif command == "options" or command == "config" then
        if not addon.SettingsPanel.Open() then print("QuestLoom Config is unavailable in this client.") end
    elseif command == "windows" or command == "windows on"
        or command == "windows off" or command == "windows status" then
        local mover = addon.WindowMover
        if not mover then print("QuestLoom · Restart WoW to load the window mover.")
        elseif command == "windows status" then mover.Report()
        elseif command == "windows off" then mover.SetEnabled(false)
        else mover.Enable() end
    elseif command == "hearth" then SuggestHearthstoneBind()
    elseif command == "xp reset" and XPMonitor then XPMonitor.Reset()
    elseif command == "dungeon reset" then
        addon.DungeonRun.Reset()
        print("QuestLoom · Cleared dungeon boss and exploration progress.")
    elseif command == "tracker on" then addon.Tracker.SetEnabled(true)
    elseif command == "tracker off" then addon.Tracker.SetEnabled(false)
    elseif command == "tracker" then addon.Tracker.SetEnabled(not addon.Tracker.IsEnabled())
    elseif command == "show" then addon.Tracker.Show()
    elseif command == "hide" then addon.Tracker.SetCollapsed(true)
    elseif command == "" then addon.Tracker.Toggle()
    elseif command == "reset-skips" then RebuildResettingSkips()
    elseif command == "profile" or command:match("^profile%s") then
        Profiler.Command(command:match("^profile%s+(%S+)$"))
    elseif command == "peers" or command:match("^peers%s") then addon.AuctionNetwork.Command(command)
    elseif command == "download" then addon.AuctionDownload.Open()
    elseif command == "voice debug" then addon.ShowCopyableReport("QuestLoom narration", addon.QuestDialogs.Report(DB.options))
    elseif command == "scan debug" then addon.ShowCopyableReport("QuestLoom auction scan", addon.AuctionScan.Report())
    elseif command == "scan" then print("QuestLoom · " .. addon.AuctionScan.Request())
    elseif command == "graph" or command:match("^graph%s") then
        addon.AuctionGraph.Open(message:match("^%s*%S+%s*(.-)%s*$"))
    elseif command == "path" then questLocations.PathReport()
    elseif command == "debug" then DebugQuestAPI()
    elseif command == "errors" then addon.ActionLog.Show()
    else PrintHelp() end
end

local function DanceOnLevelUp()
    local chat = _G.C_ChatInfo
    if not chat or not chat.PerformEmote then return end
    local locked = chat.InChatMessagingLockdown and chat.InChatMessagingLockdown()
    local _, instanceType = IsInInstance()
    if (issecretvalue and issecretvalue(locked)) or locked or instanceType == "pvp" or instanceType == "arena" then return end
    pcall(chat.PerformEmote, "DANCE", nil, true)
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_TARGET_CHANGED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_DATA_LOAD_RESULT", "QUEST_WATCH_LIST_CHANGED", "QUEST_POI_UPDATE",
    "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "ITEM_DATA_LOAD_RESULT", "BAG_UPDATE_DELAYED", "MERCHANT_SHOW", "TRAINER_SHOW",
    "TRAINER_UPDATE", "TRAINER_SERVICE_INFO_NAME_UPDATE", "MERCHANT_UPDATE", "MERCHANT_CLOSED",
    "UNIT_PET", "UNIT_LEVEL", "PET_BAR_UPDATE", "PET_TRAINING_POINTS",
    "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "SPELLS_CHANGED", "MODIFIER_STATE_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "GOSSIP_SHOW", "GOSSIP_OPTIONS_REFRESHED",
    "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "UNIT_SPELLCAST_START",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_SUCCEEDED", "LOOT_READY", "LOOT_OPENED", "PLAYER_XP_UPDATE", "PLAYER_FLAGS_CHANGED",
    "PLAYER_LEAVING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE",
    "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
    "BOSS_KILL", "ENCOUNTER_END", "ENCOUNTER_START", "CHAT_MSG_SYSTEM", "PLAYER_LOGOUT",
    "CONFIRM_BINDER", "HEARTHSTONE_BOUND", "PLAYER_MONEY", "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "TAXI_NODE_STATUS_CHANGED",
}) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, _difficultySize, success)
    if event == "BOSS_KILL" or event == "ENCOUNTER_END" or event == "ENCOUNTER_START" then
        return addon.DungeonRun.Encounter(event, arg1, arg2, success)
    elseif event == "CHAT_MSG_SYSTEM" then return addon.DungeonRun.SystemMessage(arg1)
    elseif event == "PLAYER_LOGOUT" then
        if DB then addon.DungeonRun.Enter(DB, nil) end
        return
    elseif event == "GROUP_ROSTER_UPDATE" then addon.DungeonRun.RosterChanged()
    elseif event == "LOOT_READY" then addon.DungeonRun.Loot() end
    if event == "PLAYER_LEAVING_WORLD" then
        if addon.QuestDialogs then addon.QuestDialogs.LeavingWorld() end
        if addon.CityPaths then addon.CityPaths.TrackPlayer(nil) end
    end
    if event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_LEAVING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        addon.MinimapOverlay.ClearTarget()
        if event == "PLAYER_TARGET_CHANGED" then return end
    end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        addon.ActionLog.Record(event, arg1, arg2)
        return
    elseif event == "MODIFIER_STATE_CHANGED" then
        local marker = hoveredRouteMarker
        if marker and (arg1 == "LSHIFT" or arg1 == "RSHIFT") and GameTooltip:IsOwned(marker) then
            ShowRouteTooltip(marker)
        end
        return
    elseif event == "ADDON_LOADED" and arg1 == ADDON then
        EnsureDB()
        if addon.BuffThanks then addon.BuffThanks.Init(DB.options) end
        addon.CharacterMoney.Init()
        addon.CharacterMail.Init(DB.options)
        addon.ActionLog.Init(DB)
        addon.BankWindow.Init()
        if addon.WindowMover then addon.WindowMover.Init(DB.options) end
        if addon.InventoryFavorites then addon.InventoryFavorites.Init(DB) end
        addon.AuctionMarket.Init(QuestLoomAccount, DB.options)
        if addon.BagAuctionHighlights then addon.BagAuctionHighlights.Init(DB.options) end
        if addon.LootSpace then addon.LootSpace.Init(DB.options) end
        if DB.options.classTrainerRouting == nil then DB.options.classTrainerRouting = true end
        if DB.options.bankRouting == nil then DB.options.bankRouting = true end
        if addon.VendorRoute then
            addon.VendorRoute.Init(DB, DB.options, MapPosition, function()
                if routeEnabled and PartyPlan.RouteOptions(DB.options).vendorRouting then QueueRouteRefresh("rank") end
            end)
        end
        addon.ProfessionKnowledge.Init()
        Gathering.SetProfessions(addon.CharacterStorage.Current())
        Gathering.SetInventory(addon.CharacterStorage.Current())
        addon.CharacterStorage.Listen(function(kind)
            if kind == "inventory" then Gathering.SetInventory(addon.CharacterStorage.Current()) end
            if kind == "professions" then
                addon.MinimapServices.Invalidate()
                if Gathering.SetProfessions(addon.CharacterStorage.Current()) and routeEnabled then QueueRouteRefresh("rank") end
            end
        end)
        if addon.LibraryBooks then
            addon.LibraryBooks.Init(DB, MapPosition, function()
                if routeEnabled then QueueRebuild() end
            end)
        end
        addon.GearRoute.Init(MapPosition, PlayerPosition, function(added)
            if routeEnabled then QueueRouteRefresh("rank")
            elseif added then StartRoute() end
            addon.Tracker.RefreshGearWaypoints()
        end)
        addon.ProfessionRoutes.Init(QuestLoomAccount, DB.options, MapPosition, PlayerPosition, function()
            if routeEnabled then QueueRouteRefresh("rank") end
        end)
        UpdateCurrentDungeon()
        if PartyShare then PartyShare.Init(DB.options) end
        if type(DB.partyPairingDiagnostics) ~= "table" then DB.partyPairingDiagnostics = {} end
        addon.DungeonOverlay.Alert, addon.DungeonOverlay.DrawPing = questLocations.Alert, questLocations.DrawPing
        addon.PartyWaypoints.Init(questLocations.MakeMapPin, questLocations.UpdatePartyPins)
        PartyPlan.Init(DB.options, MapPosition, function()
            if routeEnabled then QueueRouteRefresh("rank") end
        end, function(previous, current)
            -- A follower must not optimize a different quest proposal
            -- on each move. Keep the session's own lock separate.
            if current.routeLocked then
                addon.Tracker.partyRouteLock = addon.Tracker.partyRouteLock or questLocations.SnapshotOrder()
            else
                addon.Tracker.partyRouteLock = nil
            end
            if Terrain and (previous.stickToRoads ~= current.stickToRoads
                or previous.terrainRouting ~= current.terrainRouting) then Terrain.RoutingChanged() end
            addon.Tracker.PartySettingsChanged()
            if routeEnabled then QueueRebuild() end
        end, function() return DungeonFocus(), addon.Tracker.PartyAreas() end, DB.partyPairingDiagnostics)
        if type(DB.flightNetwork) ~= "table" then DB.flightNetwork = {} end
        if DB.options.flightRouting == nil then DB.options.flightRouting = true end
        FlightNetwork.Init(DB.flightNetwork, PlayerPosition, MapPosition, function()
            addon.MinimapServices.Invalidate()
            if routeEnabled and PartyPlan.RouteOptions(DB.options).flightRouting then QueueRouteRefresh("rank") end
        end, { selected = TaxiSelected, finished = TaxiFinished })
        if type(DB.hearthstone) ~= "table" then DB.hearthstone = {} end
        if DB.options.hearthstoneRouting == nil then DB.options.hearthstoneRouting = true end
        Hearthstone.Init(DB.hearthstone, PlayerPosition, MapPosition, function(landing)
            bindAdvice = nil
            addon.MinimapServices.Invalidate()
            if routeEnabled then QueueRebuild() end
            local map = addon.Tracker.routeMap
            if landing and map then map:RecenterAfterHearth(landing) end
        end)
        if XPMonitor then
            if type(DB.xpRun) ~= "table" then DB.xpRun = {} end
            XPMonitor.Init(DB.xpRun, DB.options)
        end
        addon.Tracker.Init(DB.options, {
            rebuild = RebuildResettingSkips,
            toggleWaypointAdvice = addon.Tracker.ToggleWaypointAdvice,
            toggleRouteLock = function()
                if PartyPlan.ControlsLocked() then return end
                if addon.Tracker.routeLock then
                    addon.Tracker.routeLock = nil
                    if routeEnabled then Rebuild() end
                else
                    addon.Tracker.routeLock = questLocations.SnapshotOrder()
                    if not route[1] then addon.Tracker.routeLock.refresh = true end
                end
            end,
            skip = SkipWaypoint,
            withdrawBank = function(source)
                if not routeEnabled or not DB.options.bankRouting then return end
                for _, stop in ipairs(route) do
                    if stop == source and stop.kind == "bank" then
                        local message = addon.BankRoute.Withdraw(stop, DB.skipped)
                        if message then print("QuestLoom · " .. message) end
                        return
                    end
                end
            end,
            isSkipped = function(id) return DB.skipped[id] end,
            inspectQuest = InspectQuest,
            restartQuest = RestartQuest,
            preferGameMarker = function(id, enabled)
                if not IsQuestID(id) or PartyPlan.ControlsLocked() then return end
                questLocations.moved[id] = nil
                if addon.Tracker.routeLock then addon.Tracker.routeLock.objectives[id] = nil end
                DB.options.preferGameWaypoints[id] = enabled and true or nil
                if enabled then DB.options.objectiveZones[id] = nil end
                if routeEnabled then Rebuild() end
            end,
            moveWaypoint = function(source, target, after)
                if questLocations.livingRoute then return end
                if not routeEnabled or PartyPlan.ControlsLocked() or taxiIntent and not taxiIntent.landed then return end
                local party = PartyPlan.Current()
                local ranks
                if source.zoneQuestID then
                    local candidate = routePriorities[source.zoneQuestID]
                    if not party or not candidate or candidate.kind ~= source.kind or PlanningPaused() then return end
                    ranks = PartyPlan.InsertQuest(candidate, target, after, PlayerPosition())
                else
                    if party and not (source.partyMembers and target.partyMembers) then return end
                    ranks = QuestLoomRouter.MoveWaypoint(route, source, target, after, routePriorities)
                end
                if not ranks then return end
                local lock = questLocations.ActiveLock()
                if lock then
                    if party then
                        lock.party, lock.partyChanged = ranks, true
                    else
                        lock.ranks = ranks
                        if lock.shopOrder or source.kind == "vendor" or source.kind == "recipe"
                            or target.kind == "vendor" or target.kind == "recipe" then lock.shopOrder = ranks end
                    end
                elseif party then
                    PartyPlan.SetCustomOrder(ranks)
                else
                    DB.options.customRoute = ranks
                end
                manualNext, taxiIntent = nil, nil
                ApplyRouteOrder(PlayerPosition())
            end,
            selectZone = function(id, mapID)
                if not routeEnabled or PartyPlan.ControlsLocked() then return end
                local candidate = FindQuestCandidate(id) or (questLocations.deferred and questLocations.deferred[id])
                if not candidate or not candidate.objectiveZones then return end
                local valid = not mapID
                for _, zone in ipairs(candidate.objectiveZones) do
                    if zone.mapID == mapID and not zone.blocked then valid = true end
                end
                if not valid then return end
                questLocations.moved[id] = nil
                if addon.Tracker.routeLock then addon.Tracker.routeLock.objectives[id] = nil end
                DB.options.objectiveZones[id], DB.options.preferGameWaypoints[id] = mapID or nil, nil
                taxiIntent = nil
                Rebuild()
            end,
            makeNext = function(id, enabled)
                if PartyPlan.ControlsLocked() then return end
                if enabled then
                    local stop, _, pickup = FindRoutedQuest(id)
                    if not stop or (pickup and pickup.chainParent) then return end
                    taxiIntent = nil
                    manualNext = { id = id, action = QuestAction(id, stop, pickup) }
                elseif manualNext and manualNext.id == id then
                    manualNext = nil
                end
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            resetXP = XPMonitor and XPMonitor.Reset,
            pauseXP = XPMonitor and XPMonitor.PauseChanged,
            sortChanged = function()
                taxiIntent = nil
                if routeEnabled then Rebuild() end
            end,
            hearthstoneChanged = function()
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) else UpdateDisplay() end
            end,
            hearthstoneBindChanged = function()
                if not PlanningPaused() then UpdateBindAdvice(PlayerPosition()) end
            end,
            flightsChanged = function()
                if not PartyPlan.RouteOptions(DB.options).flightRouting then taxiIntent = nil end
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            showFlights = ShowFlights,
            difficultyChanged = function()
                if routeEnabled then Rebuild() end
            end,
            dungeonsChanged = function()
                if routeEnabled then QueueRebuild() end
            end,
            getDungeonFocus = DungeonFocus,
            dungeonFocusChanged = function(key)
                if AutoDungeonFocus() then instanceDungeonFocus = key or false
                else DB.options.dungeonFocus = key end
                if routeEnabled then Rebuild() else UpdateDisplay() end
            end,
            autoDungeonFocusChanged = function()
                instanceDungeonFocus = nil
                if routeEnabled then Rebuild() else UpdateDisplay() end
            end,
            minimapChanged = function()
                if routeEnabled then QueueRebuild() end
            end,
            gatheringChanged = function()
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            vendorRoutingChanged = function()
                if routeEnabled then ApplyRouteOrder(PlayerPosition()) end
            end,
            terrainChanged = function()
                if Terrain then
                    Terrain.RoutingChanged()
                    if routeEnabled then Rebuild() end
                end
            end,
        })
        if addon.Transit then addon.Transit.Init(QuestLoomAccount, DB.options, addon.Tracker.SetTransitRows) end
        if addon.QuestItems then
            if type(DB.questInventory) ~= "table" then DB.questInventory = {} end
            addon.QuestItems.Init(DB.questInventory, function(state)
                if addon.Tracker.InventoryChanged then addon.Tracker.InventoryChanged(state) end
                local bankChanged = addon.BankRoute and addon.BankRoute.InventoryChanged(state, DB, PlayerPosition)
                if routeEnabled and state.turnInsChanged and addon.Router.UsesSort(PartyPlan.RouteOptions(DB.options), "items") then
                    QueueRebuild()
                elseif bankChanged and routeEnabled and DB.options.bankRouting then QueueRouteRefresh("rank") end
            end)
        end
        addon.GuildProfile.Migrate(DB.options, QuestLoomAccount)
        addon.GuildFinder.Init(DB.options, function() return routeCandidates end, addon.GuildFinderView.Refresh)
        addon.GuildFinder.SetLocalPosition(PlayerPosition)
        addon.GuildFinder.SetObservedQuestOffer(function(id)
            local offer = questOffers[id]
            return offer and offer.expiresAt > GetTime() and offer.pickupGiverName or nil
        end)
        addon.PartyQuestChat.SetEnabled(DB.options.partyQuestChat)
        if addon.QuestCompletionVoice then addon.QuestCompletionVoice.Init(DB.options) end
        addon.SocialReactions.Init(DB.options, DB)
        if DB.options.routePaused then
            if XPMonitor then XPMonitor.Tick() end
    if Unavailable(UnitOnTaxi) then
        if not ridingTaxi then
            ridingTaxi = true
            UpdateDisplay()
        end
        return
    elseif ridingTaxi then
        ridingTaxi = false
        Rebuild()
        return
    end
            UpdateDisplay()
        else StartRoute() end
    elseif DB and event == "ADDON_LOADED" and (arg1 == "QuestieDB" or arg1 == "ForeverDB") then
        questLocations.points, questLocations.inspector, questLocations.hover, questLocations.regions = nil, nil, nil, nil
        addon.MinimapServices.Invalidate()
        if routeEnabled then QueueRebuild() end
    elseif DB and event == "ADDON_LOADED" and arg1 == "QuestLoomVoices" then
        if addon.QuestCompletionVoice then addon.QuestCompletionVoice.RefreshJokes() end
    elseif DB and event == "ADDON_LOADED" and arg1 == "AuctionDB" then
        addon.AuctionMarket.ProviderLoaded()
        if addon.BagAuctionHighlights then addon.BagAuctionHighlights.ProviderLoaded() end
    elseif DB and event ~= "ADDON_LOADED" then
        if event == "PLAYER_ENTERING_WORLD" then
            addon.DropRates.LoadDatabase()
            addon.AuctionMarket.ProviderLoaded()
            addon.FishingWeapons.EquipmentChanged()
        elseif event == "PLAYER_EQUIPMENT_CHANGED" then
            addon.FishingWeapons.EquipmentChanged(arg1)
        elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then
            addon.FishingWeapons.Spell(arg1, arg3)
            if event == "UNIT_SPELLCAST_CHANNEL_START" then return end
        end
        if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_XP_UPDATE" then
            addon.CharacterProgress.ObserveXP()
        elseif event == "PLAYER_LEVEL_UP" then
            C_Timer.After(.25, addon.CharacterProgress.ObserveXP)
        end
        if event == "PLAYER_REGEN_DISABLED" then combatActive = true
        elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then combatActive = nil end
        if addon.TrainerRoute and addon.TrainerRoute.Event(DB, event, arg1, routeEnabled and QueueRouteRefresh) then return end
        if event == "ITEM_DATA_LOAD_RESULT" then
            addon.GearRoute.ItemLoaded(arg1, arg2)
            if addon.QuestieLocations.PickupRewardLoaded(arg1, arg2) and routeEnabled then QueueRebuild() end
            return
        end
        if event == "SKILL_LINES_CHANGED" or event == "CHAT_MSG_SKILL" or event == "SPELLS_CHANGED" then
            if routeEnabled and addon.QuestieLocations.PickupTrainingChanged(event) then QueueRebuild() end
            return
        end
        FlightNetwork.OnEvent(event)
        if event == "PLAYER_MONEY" then
            if routeEnabled and (PartyPlan.RouteOptions(DB.options).flightRouting or addon.ProfessionRoutes.Enabled()) then QueueRouteRefresh("rank") end
            return
        end
        if event == "TAXIMAP_OPENED" or event == "TAXIMAP_CLOSED" or event == "TAXI_NODE_STATUS_CHANGED" then return end
        Hearthstone.OnEvent(event, arg1, arg2, arg3)
        if event == "CONFIRM_BINDER" then
            bindAdvice = nil
            addon.MinimapServices.Invalidate()
        end
        if event == "CONFIRM_BINDER" or event == "HEARTHSTONE_BOUND" then return end
        if PartyShare then PartyShare.OnEvent(event, arg1, DB.options.autoQueuePartyShares) end
        if event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" or event == "QUEST_LOG_UPDATE"
            or event == "QUEST_ACCEPTED" or event == "QUEST_DATA_LOAD_RESULT" or event == "QUEST_POI_UPDATE"
            or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            questLocations.points, questLocations.inspector, questLocations.hover, questLocations.regions = nil, nil, nil, nil
        end
        if addon.QuestieLocations.RequiredItemEvent(event, IsQuestID(arg1) and arg1, QueueRebuild)
            and routeEnabled then QueueRebuild() end
        if XPMonitor then XPMonitor.OnEvent(event, arg1, arg2) end
        if event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST"
            or event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            if questLocations.UpdateBody(event) then UpdateDisplay() end
        end
        if event == "PLAYER_REGEN_ENABLED" and routeEnabled then
            resumePending = true
            QueueRebuild()
        end
        if event == "PLAYER_XP_UPDATE" or event == "PLAYER_FLAGS_CHANGED" or event == "PLAYER_LEAVING_WORLD"
            or event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED"
            or event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST"
            or event == "GROUP_ROSTER_UPDATE" then return end
        if addon.LibraryBooks and (event == "BAG_UPDATE_DELAYED" or event == "PLAYER_ENTERING_WORLD"
            or event == "QUEST_TURNED_IN" or event == "QUEST_LOG_UPDATE" or event == "ZONE_CHANGED_NEW_AREA") then
            if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
                addon.LibraryBooks.SyncZone()
                -- The map can still be nil or point at the previous zone during a loading screen.
                if addon.LibraryBooks.AutoEnabled() then C_Timer.After(1, addon.LibraryBooks.SyncZone) end
            end
            addon.LibraryBooks.Update(event == "QUEST_TURNED_IN" and IsQuestID(arg1) and arg1)
        end
        if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "QUEST_TURNED_IN" then
            addon.GearRoute.Update(event == "QUEST_TURNED_IN" and IsQuestID(arg1) and arg1,
                event ~= "PLAYER_EQUIPMENT_CHANGED")
        end
        if event == "BAG_UPDATE_DELAYED" then
            if routeEnabled then
                if addon.QuestieLocations.PickupInventoryChanged() then QueueRebuild()
                elseif addon.VendorRoute then addon.VendorRoute.InventoryChanged() end
            end
            return
        end
        if event == "MERCHANT_SHOW" then
            if addon.VendorRoute and not currentDungeon and not (IsInInstance and IsInInstance()) then
                local position = PlayerPosition()
                local key = addon.VendorRoute.ObserveMerchant(position)
                if key then
                    local overlay = addon.MinimapOverlay
                    overlay.RememberGiver(DB.questGiverElevations, key, position, overlay.UnitElevation("npc"))
                end
            end
            return
        end
        if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED"
            or event == "LOOT_READY" or event == "LOOT_OPENED" then
            local nodeKey = Gathering.Observe(event, arg1, arg2, arg3, PlayerPosition, MapPosition)
            if nodeKey then
                visitedGathering[nodeKey] = GetTime() + Gathering.RevisitDelay
                if routeEnabled and PartyPlan.RouteOptions(DB.options).gatheringDetours then QueueRebuild() end
            end
            return
        end
        if event == "QUEST_FINISHED" then
            if addon.QuestDialogs then addon.QuestDialogs.OnEvent(event, DB.options) end
            return
        elseif event == "GOSSIP_SHOW" or event == "GOSSIP_OPTIONS_REFRESHED" or event == "QUEST_GREETING"
            or event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
            local changed = ObserveQuestGiver(event)
            if addon.QuestDialogs then addon.QuestDialogs.OnEvent(event, DB.options) end
            if not changed then return end
        elseif IsQuestID(arg1) then
            if event == "QUEST_ACCEPTED" then
                if addon.QuestItems then addon.QuestItems.RememberStart(arg1, KnownQuestOffer(arg1)) end
                questOffers[arg1] = nil
            elseif event == "QUEST_TURNED_IN" then
                questLocations.RememberHandIn(arg1)
            end
            if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" then
                addon.DungeonPickups.Clear(arg1)
                if manualNext and manualNext.restart and manualNext.id == arg1 then manualNext = nil end
            end
            if event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
                questLocations.moved[arg1], questLocations.skippedObjectives[arg1] = nil, nil
                knownTurnIns[arg1], DB.options.objectiveZones[arg1] = nil, nil
            end
        end
        if event == "PLAYER_LEVEL_UP" and DB.options.danceOnLevelUp then DanceOnLevelUp() end
        if event == "QUEST_TURNED_IN" or event == "PLAYER_LEVEL_UP" then
            addon.QuestieLocations.ResetObservedGivers()
        end
        if event == "QUEST_TURNED_IN" and routeEnabled and PartyPlan.RouteOptions(DB.options).completionist then
            recentTurnIn = PlayerPosition()
            if recentTurnIn then recentTurnIn.expiresAt = GetTime() + FOLLOW_UP_WINDOW end
        end
        if event == "PLAYER_ENTERING_WORLD" then
            local character = addon.CharacterStorage.Current()
            Gathering.SetProfessions(character)
            Gathering.SetInventory(character)
            addon.ProfessionRoutes.EnableLearnedProfessions(character)
        end
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            if Terrain then Terrain.ResetSample() end
            if UpdateCurrentDungeon() and not routeEnabled then UpdateDisplay() end
            local entering = event == "PLAYER_ENTERING_WORLD" and arg1 == false
            if entering then addon.DungeonRun.Arrive(arg2) end
            -- The portal's first event can still report the previous zone.
            -- Read again after loading, even if the leader's route never changes.
            C_Timer.After(1, function()
                if UpdateCurrentDungeon() then
                    if entering then addon.DungeonRun.Arrive(arg2) end
                    UpdateDisplay()
                    if routeEnabled then QueueRebuild() end
                end
            end)
        end
        if routeEnabled then QueueRebuild() end
    end
end)
