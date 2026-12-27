local _, addon = ...
local Gathering = addon.Gathering

-- Spell IDs select resources or the numeric type returned by UnitCreatureType.
local skills = {
    [2383]="herb", [2580]="ore", [43308]="fish", [2481]="treasure",
    [1494]=1, [19879]=2, [19878]=3, [19880]=4, [19882]=5, [19884]=6, [19883]=7,
    [5502]=6, [5500]=3, [5225]=7, -- Sense Undead, Sense Demons, Track Humanoids
}
local names = {
    ["Find Herbs"]="herb", ["Find Minerals"]="ore", ["Find Fish"]="fish", ["Find Treasure"]="treasure",
    ["Track Beasts"]=1, ["Track Dragonkin"]=2, ["Track Demons"]=3, ["Track Elementals"]=4,
    ["Track Giants"]=5, ["Track Undead"]=6, ["Track Humanoids"]=7, ["Sense Undead"]=6, ["Sense Demons"]=3,
}
local creatures = {Beast=1, Dragonkin=2, Demon=3, Elemental=4, Giant=5, Undead=6, Humanoid=7}

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

local function Active()
    local active = {}
    local function Add(kind)
        if not kind then return end
        active[kind] = true
        if type(kind) == "number" then active.units = true else active.nodes = true end
    end
    if C_Minimap and C_Minimap.GetNumTrackingTypes and C_Minimap.GetTrackingInfo then
        for i = 1, Read(C_Minimap.GetNumTrackingTypes()) or 0 do
            local info, _, enabled, _, _, id = C_Minimap.GetTrackingInfo(i)
            if type(Read(info)) == "table" then
                if Read(info.active) then Add(skills[Read(info.spellID)] or names[Read(info.name)]) end
            elseif Read(enabled) then
                Add(skills[Read(id)] or names[Read(info)])
            end
        end
    end
    -- Some Classic clients expose the selected spell only as a texture.
    if not next(active) and _G.GetTrackingTexture and C_Spell and C_Spell.GetSpellTexture then
        local icon = Read(_G.GetTrackingTexture())
        if icon then
            for id, kind in pairs(skills) do
                if Read(C_Spell.GetSpellTexture(id)) == icon then Add(kind) break end
            end
        end
    end
    return active
end

local function Position(pos, mapID, project)
    if not Read(pos) or not pos.GetXY then return end
    local x, y = pos:GetXY()
    if type(Read(x)) == "number" and type(Read(y)) == "number" and (x ~= 0 or y ~= 0)
        and x >= 0 and y >= 0 and x <= 1 and y <= 1 then return project(mapID, x, y) end
end

-- The minimap doesn't enumerate its tracking dots. Only a matching object
-- reported with a position can promote an old gathering site to a live pin.
local function Vignettes(player, active, project, add)
    local api = _G.C_VignetteInfo
    if not (api and api.GetVignettes and api.GetVignetteInfo and api.GetVignettePosition) then return end
    for _, guid in ipairs(Read(api.GetVignettes()) or {}) do
        local info = Read(guid) and Read(api.GetVignetteInfo(guid))
        local object = info and Read(info.objectGUID)
        local id = type(object) == "string" and object:match("^GameObject%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-")
        local kind = id and Gathering.TrackingKind(tonumber(id))
        if active[kind] then
            local point = Position(api.GetVignettePosition(guid, player.mapID), player.mapID, project)
            if point then add(point, kind, Read(info.name), true) end
        end
    end
end

local function Units(player, active, project, add, cache)
    if not _G.UnitCreatureType then return end
    local seen, missing, located = {}, {}, {}
    local function Visit(unit)
        if type(Read(unit)) ~= "string" or not Read(UnitExists(unit)) then return end
        local guid = Read(UnitGUID(unit))
        if type(guid) ~= "string" or seen[guid] or guid == Read(UnitGUID("player")) then return end
        if _G.UnitIsVisible and not Read(_G.UnitIsVisible(unit)) then return end
        if Read(UnitIsDeadOrGhost(unit)) ~= false then return end
        local label, code = _G.UnitCreatureType(unit)
        local kind = Read(code) or creatures[Read(label)]
        if not active[kind] then return end
        local name = Read(UnitName(unit)) or Read(label)
        local id = tonumber(guid:match("^Creature%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-"))
        local ok, pos = pcall(C_Map.GetPlayerMapPosition, player.mapID, unit)
        local point = ok and Position(pos, player.mapID, project)
        if not point and UnitPosition then
            local valid, x, y, _, space = pcall(UnitPosition, unit)
            if valid and type(Read(x)) == "number" and type(Read(y)) == "number" and (x ~= 0 or y ~= 0)
                and Read(space) == player.continentID then
                point = {continentID=space, worldX=x, worldY=y}
            end
        end
        if point then
            seen[guid] = true
            if id then located[id] = true end
            add(point, kind, name, true)
        elseif id then
            missing[id] = {kind=kind, name=name}
        end
    end
    Visit("target")
    Visit("mouseover")
    local api = _G.C_NamePlate
    local plates = api and api.GetNamePlates and Read(api.GetNamePlates())
    for _, plate in ipairs(plates or {}) do
        if Read(plate) and (not plate.IsForbidden or not plate:IsForbidden()) then
            Visit(plate.GetUnit and Read(plate:GetUnit()) or Read(plate.namePlateUnitToken) or Read(plate.unitToken))
        end
    end
    -- Without coordinates, show only possible sites of a currently observed
    -- matching creature. Never infer a player's position from a nameplate.
    for id, unit in pairs(missing) do
        if not located[id] and LibQuestieDB then
            if not cache[id] then
                local sites = {}
                for _, site in ipairs(addon.QuestieLocations.TrackedCreatureSpawns(player.mapID, id)) do
                    sites[#sites+1] = project(player.mapID, site.x, site.y)
                end
                cache[id] = sites
            end
            for _, point in ipairs(cache[id]) do add(point, unit.kind, unit.name) end
        end
    end
end

local treasure, creature = {1,.86,.18}, {1,.36,.28}
local function NewPin(map)
    local pin = CreateFrame("Frame", nil, map)
    pin:SetFrameLevel(map:GetFrameLevel() + 2)
    pin:SetSize(11, 11)
    pin:EnableMouse(false)
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.label)
        GameTooltip:AddLine(self.live and "Tracked now" or "Possible spawn", .8, .87, .93)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    -- Tooltip scripts can enable clicks implicitly. Let the map handle drags.
    if pin.SetMouseClickEnabled then pin:SetMouseClickEnabled(false) end
    if pin.SetMouseMotionEnabled then pin:SetMouseMotionEnabled(true) end
    pin.edges = {}
    for _, x in ipairs({-5, 5}) do
        for _, y in ipairs({-5, 5}) do
            for _, outline in ipairs({true, false}) do
                local edge = pin:CreateLine(nil, outline and "BACKGROUND" or "ARTWORK")
                edge:SetStartPoint("CENTER", pin, x, 0)
                edge:SetEndPoint("CENTER", pin, 0, y)
                edge:SetThickness(outline and 4 or 2)
                if outline then edge:SetColorTexture(0, 0, 0, .9)
                else pin.edges[#pin.edges+1] = edge end
            end
        end
    end
    pin.fill = pin:CreateTexture(nil, "ARTWORK")
    pin.fill:SetPoint("CENTER")
    pin.fill:SetSize(7, 7)
    pin.fill:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    return pin
end

function addon.DrawSkillTracking(map, player, project, coordinates, radius)
    local state = map.skillTracking
    local now = GetTime()
    if not state then
        state = {pins={}, points={}}
        map.skillTracking = state
    end
    if not player or not player.worldX or not player.worldY or not player.continentID then
        state.points, state.nextScan = {}, nil
    elseif not state.nextScan or now >= state.nextScan or state.zone ~= player.mapID or state.radius ~= radius then
        if state.zone ~= player.mapID then state.cache = {} end
        state.zone, state.radius, state.nextScan = player.mapID, radius, now + .25
        local active, points = Active(), {}
        local function Add(point, kind, name, live)
            if point.continentID ~= player.continentID or not point.worldX or not point.worldY then return end
            local distance = (point.worldX-player.worldX)^2 + (point.worldY-player.worldY)^2
            if distance <= radius^2 then
                points[#points+1] = {point=point, kind=kind, label=name or "Tracked spawn", live=live, distance=distance}
            end
        end
        if active.units then Units(player, active, project, Add, state.cache) end
        if active.nodes then
            Vignettes(player, active, project, Add)
            Gathering.VisitTracked(player, radius, project, active, function(point)
                Add(point, point.profession, point.label or point.title)
            end)
        end
        table.sort(points, function(a, b)
            if a.live ~= b.live then return a.live == true end
            return a.distance < b.distance
        end)
        state.points = points
    end
    local used, occupied, pins = 0, {}, state.pins
    local w, h = map:GetWidth(), map:GetHeight()
    for _, site in ipairs(state.points) do
        local x, y = coordinates(site.point, map.art.id, map)
        if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            x, y = x*w, y*h
            if addon.MinimapOverlay.HasSpace(x, y, occupied, 5) then
                addon.MinimapOverlay.Occupy(occupied, x, y, 5)
                used = used + 1
                local pin = pins[used] or NewPin(map)
                pins[used] = pin
                if pin.kind ~= site.kind or pin.label ~= site.label or pin.live ~= site.live then
                    if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                    pin.kind, pin.label, pin.live = site.kind, site.label, site.live
                    local c = Gathering.Styles[site.kind] or (site.kind == "treasure" and treasure or creature)
                    for _, edge in ipairs(pin.edges) do edge:SetColorTexture(c[1], c[2], c[3], 1) end
                    pin.fill:SetVertexColor(c[1], c[2], c[3])
                    pin.fill:SetShown(site.live == true)
                end
                pin:SetPoint("CENTER", map, "TOPLEFT", x, -y)
                pin:Show()
                if used == 48 then break end
            end
        end
    end
    for i = used+1, #pins do
        if GameTooltip:IsOwned(pins[i]) then GameTooltip:Hide() end
        pins[i]:Hide()
    end
end
