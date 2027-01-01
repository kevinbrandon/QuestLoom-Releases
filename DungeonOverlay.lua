local _, addon = ...
local Overlay = {}
addon.DungeonOverlay = Overlay

-- Cache only the current floor. The recorded positions never depend on
-- UnitPosition, which can be unavailable inside an instance.
local function BuildSites(map, provider)
    map.dungeonSites = addon.DungeonMapSites(map.art, map.guildDungeon, provider)
    map.sitesArt, map.sitesProvider = map.art, provider
    map.dungeonTargetsDirty = true
end

-- Match held quests to actual creatures on this layout. A completed quest
-- whose destination is back in town must not point at the old kill site.
local function Targets(map)
    local locations, targets, number = addon.QuestieLocations, {}, 0
    local spawns = addon.DungeonSpawns[map.art.dungeon.instance]
    if spawns and map.sitesProvider then
        for _, quest in ipairs(addon.PartyShare.DungeonQuests(map.guildDungeon)) do
            local ready = C_QuestLog.IsComplete(quest.id)
            if not issecretvalue or not issecretvalue(ready) then
                local action = ready and "turnIn" or "objective"
                local units = locations.QuestLootUnits(quest.id, action)
                local index
                for _, unit in ipairs(units or {}) do
                    if unit.kind == 1 and spawns[unit.id] then
                        if not index then
                            number = number+1
                            index = number
                        end
                        local entry = targets[unit.id]
                        local line = (ready and "Turn in · " or "Objective · ") .. quest.title
                        if entry then entry.detail = entry.detail .. "\n" .. line
                        else targets[unit.id] = {index=index, detail=line, ready=ready} end
                    end
                end
            end
        end
    end
    for _, site in ipairs(map.dungeonSites) do
        local target = targets[site.npcID]
        site.defeated = map.defeated and map.defeated[site.npcID]
        site.target = not site.defeated and target
        site.detail = site.chest and "Possible chest" or site.defeated and "Boss defeated" or target and target.detail or (site.boss and "Boss" or "Recorded spawn")
    end
    map.dungeonTargetsDirty, map.sitesWidth = false, nil
end

local function DrawSites(map)
    local locations = addon.QuestieLocations
    local provider = map.sitesProvider
    if map.sitesArt ~= map.art or (not provider and (map.dungeonTargetsDirty or locations.HasProvider())) then
        provider = locations.Provider()
    end
    if map.sitesArt ~= map.art or map.sitesProvider ~= provider then BuildSites(map, provider) end
    local defeated, count, total = addon.DungeonRun.Status(map.art.dungeon)
    if map.defeated ~= defeated or map.shownCaption ~= map.captionLabel or map.shownHint ~= map.positionHint then
        map.shownHint = map.positionHint
        map.defeated, map.dungeonTargetsDirty, map.shownCaption = defeated, true, map.captionLabel
        local status = total and total > 0 and (" · Bosses %d/%d"):format(count,total) or ""
        local hint = defeated and (map.positionHint or "Position unavailable") or "Right-click to return"
        map.caption:SetText(map.captionLabel .. status .. " · " .. hint)
        if map.bossHover then map.bossHover:SetShown(status ~= "") end
    end
    if map.dungeonTargetsDirty then Targets(map) end
    local w, h = map:GetWidth(), map:GetHeight()
    local left, top, width, height = addon.TrackerViewportBounds(map)
    if map.sitesWidth == w and map.sitesHeight == h and map.sitesLeft == left and map.sitesTop == top
        and map.sitesViewWidth == width and map.sitesViewHeight == height then return end
    map.sitesViewWidth, map.sitesViewHeight = width, height
    map.sitesWidth, map.sitesHeight, map.sitesLeft, map.sitesTop = w, h, left, top
    local pins, markers, used = map.sitePins or {}, addon.MinimapOverlay, 0
    map.sitePins = pins
    local occupied = map.spawnSpace or {}
    map.spawnSpace, occupied.count = occupied, 0
    -- Place bosses before packs so a common mob cannot hide the only
    -- recorded position for a boss. Zooming reveals more individual sites.
    local marked = {}
    for pass=1,3 do
        for _, site in ipairs(map.dungeonSites) do
            local target = site.target
            local primary = target and not marked[site.npcID]
            local priority = (site.boss or site.defeated or site.chest) and 1 or primary and 2 or 3
            if priority == pass then
                local x, y = site.x*w, site.y*h
                local size = (primary or site.defeated) and 18 or (site.chest or site.boss) and 15 or target and 9 or 6
                if x >= left and x <= left+width and y >= top and y <= top+height
                    and markers.HasSpace(x, y, occupied, size/2+1) then
                    markers.Occupy(occupied, x, y, size/2+1)
                    used = used+1
                    local pin = pins[used] or markers.CreatePin(map)
                    if not pins[used] then
                        pin:SetFrameLevel(map:GetFrameLevel()+3)
                        if pin.EnableMouseClick then pin:EnableMouseClick(false) end
                    end
                    pins[used] = pin
                    if pin.point ~= site and GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                    pin.point, pin.diameter = site, size
                    pin:SetSize(size,size)
                    pin:SetPoint("CENTER", map, "TOPLEFT", x, -y)
                    local icon = pin.serviceIcon
                    icon:SetSize(size,size)
                    if site.chest then
                        icon:SetTexture("Interface\\Icons\\INV_Box_01")
                        icon:SetVertexColor(1,1,1)
                    elseif site.defeated then
                        icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
                        icon:SetVertexColor(1,1,1)
                    elseif site.boss and not primary then
                        icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
                        icon:SetVertexColor(1,1,1)
                    else
                        icon:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                        icon:SetVertexColor(1, target and .81 or .24, target and .08 or .18)
                    end
                    icon:Show()
                    pin.text:SetTextColor(.08,.04,0)
                    pin.text:SetShadowOffset(0,0)
                    pin.text:SetText(primary and (target.ready and "?" or target.index) or "")
                    addon.SetTrackerGlow(pin, primary, size)
                    pin:Show()
                    if primary then marked[site.npcID] = true end
                    if used >= 100 then break end
                end
            end
        end
        if used >= 100 then break end
    end
    for i=used+1,#pins do pins[i]:Hide() end
end

-- These are session pins in normalized dungeon coordinates. Never send
-- them through C_Map or the outdoor travel planner.
local personal, shared = {}, {}

function Overlay.MakePin(instance, x, y, site)
    return {dungeonInstance=instance, x=x, y=y, label=site and site.label or "Dungeon waypoint"}
end

function Overlay.SetShared(pins)
    shared = pins
end

function Overlay.Place(map, instance, x, y, site)
    if site then x, y = site.x, site.y end
    local point = Overlay.MakePin(instance, x, y, site)
    if not addon.PartyWaypoints.Add(point) then
        table.insert(personal, 1, point)
        Overlay.Alert(point)
    end
    Overlay.Draw(map)
end

function Overlay.CanMove(pin)
    return not pin.pinID or addon.PartyPlan.CanCollaborate()
end

function Overlay.Move(pin, instance, x, y)
    if instance ~= pin.dungeonInstance or not Overlay.CanMove(pin) then return end
    if pin.pinID then return addon.PartyWaypoints.Edit(pin, Overlay.MakePin(instance, x, y)) end
    pin.x, pin.y, pin.label = x, y, "Dungeon waypoint"
end

function Overlay.Remove(pin)
    if pin.pinID then return addon.PartyWaypoints.Edit(pin) end
    for i, point in ipairs(personal) do
        if point == pin then table.remove(personal, i) return end
    end
end

local function NewToken(map)
    local token = addon.MinimapOverlay.CreatePin(map, true)
    token:EnableMouse(true)
    token:SetFrameLevel(map:GetFrameLevel()+8)
    token.diameter = 22
    token:SetSize(22,22)
    token.serviceIcon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_6")
    token.serviceIcon:SetSize(22,22)
    token.serviceIcon:Show()
    token:RegisterForDrag("LeftButton")
    map:BindToken(token)
    return token
end

function Overlay.Draw(map)
    DrawSites(map)
    if map.movingToken then return end
    if #shared == 0 and #personal == 0 and (map.tokenCount or 0) == 0 then return end
    local tokens, count = map.tokens or {}, 0
    local function DrawPins(list)
        for _, point in ipairs(list) do
            if point.dungeonInstance == map.art.dungeon.instance then
                count = count+1
                local token = tokens[count] or NewToken(map)
                tokens[count] = token
                if token.stop ~= point then
                    token.cancelDrag()
                    if GameTooltip:IsOwned(token) then GameTooltip:Hide() end
                    token.stop, token.point = point, point
                    point.detail = (point.ownerName and point.ownerName .. "\n" or "") .. "Drag to move · Right-click to remove"
                end
                token.previewX, token.previewY = point.x*map:GetWidth(), point.y*map:GetHeight()
                token:SetPoint("CENTER", map, "TOPLEFT", token.previewX, -token.previewY)
                token:Show()
                Overlay.DrawPing(token, point)
            end
        end
    end
    DrawPins(shared)
    DrawPins(personal)
    for i=count+1,map.tokenCount or 0 do
        local token = tokens[i]
        token.cancelDrag()
        token.stop, token.point = nil, nil
        token:Hide()
    end
    map.tokens, map.tokenCount = tokens, count
end
