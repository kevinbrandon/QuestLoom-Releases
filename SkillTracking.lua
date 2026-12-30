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
    return nil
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

-- The minimap does not enumerate its tracking dots. Coalesce event bursts
-- and only read the APIs on a visible header's next scheduled update.
local function Watch(state)
    local events = CreateFrame("Frame")
    for _, event in ipairs({"MINIMAP_UPDATE_TRACKING", "VIGNETTE_MINIMAP_UPDATED",
        "VIGNETTES_UPDATED", "PLAYER_ENTERING_WORLD"}) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "MINIMAP_UPDATE_TRACKING" or event == "PLAYER_ENTERING_WORLD" then
            state.active = nil
        end
        state.nodes = nil
    end)
    state.events = events
end

local function Public(value)
    return type(Read(value)) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function CleanName(value)
    if type(Read(value)) == "string" then
        return value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
    end
end

local function Vignettes(player, active, project)
    local api, nodes = _G.C_VignetteInfo, {}
    if not (api and api.GetVignettes and api.GetVignetteInfo and api.GetVignettePosition) then return nodes end
    local list = api.GetVignettes()
    if not Public(list) then return nodes end
    for _, guid in ipairs(list) do
        local info = Read(guid) and api.GetVignetteInfo(guid)
        if Public(info) and Read(info.onMinimap) == true and Read(info.isDead) ~= true
            and not (issecretvalue and issecretvalue(info.objectGUID)) then
            local object = info.objectGUID
            local id = type(object) == "string" and object:match("^GameObject%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-")
            local name = CleanName(info.name)
            local kind = id and Gathering.TrackingKind(tonumber(id))
            -- Some resource markers supply a name and position without
            -- an object ID. Never classify a player or NPC by name.
            if not kind and name and (id or object == nil or object == "") then
                kind = Gathering.TrackingKindByName(name)
            end
            if active[kind] then
                local point = Position(api.GetVignettePosition(guid, player.mapID), player.mapID, project)
                if point then nodes[#nodes+1] = {point=point, kind=kind, name=name} end
            end
        end
    end
    return nodes
end

local function MinimapLabels()
    local labels = {}
    local function Add(text)
        if type(Read(text)) ~= "string" then return end
        -- A single minimap tooltip line can contain several names.
        for label in text:gsub("|n", "\n"):gmatch("[^\r\n]+") do
            labels[CleanName(label)] = true
        end
    end
    local getter = C_TooltipInfo and C_TooltipInfo.GetMinimapMouseover
    if getter then
        local ok, data = pcall(getter)
        if not ok or not Public(data) or not Public(data.lines) then return end
        for _, line in ipairs(data.lines) do
            if Public(line) then Add(line.leftText) end
        end
    elseif GameTooltip and GameTooltip:IsOwned(Minimap) and GameTooltip:IsShown() then
        -- Classic clients can expose only the already displayed tooltip.
        for i = 1, math.min(8, Read(GameTooltip:NumLines()) or 0) do
            local line = _G["GameTooltipTextLeft" .. i]
            if line then Add(line:GetText()) end
        end
    end
    return labels
end

-- Ordinary herb and mineral blips often have only a native mouseover.
-- Require both the exact localized name and a single nearby recorded site.
-- Never move the cursor, sample pixels, or turn the cursor into a spawn.
local function Mouseover(points, player, radius, x, y)
    local facing = 0
    if GetCVar("rotateMinimap") == "1" then
        facing = Read(GetPlayerFacing())
        if type(facing) ~= "number" then return end
    end
    local cos, sin = math.cos(facing), math.sin(facing)
    local hw, hh = Minimap:GetWidth()/2, Minimap:GetHeight()/2
    local labels, match
    for _, site in ipairs(points) do
        if not site.live and type(site.kind) == "string" then
            local dx, dy = addon.MinimapOverlay.Project(site.point, player, radius, cos, sin)
            if dx and (dx*hw-x)^2 + (dy*hh-y)^2 <= 8^2 then
                labels = labels or MinimapLabels()
                if not labels then return end
                if labels[site.label] then
                    if match and (match.worldX ~= site.point.worldX or match.worldY ~= site.point.worldY) then return end
                    match = site.point
                end
            end
        end
    end
    return match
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
        if not located[id] and (LibQuestieDB or _G.ForeverDBAPI) then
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
        GameTooltip:AddLine(self.live and "Tracked now" or self.recent and "Recently seen on minimap" or "Possible spawn", .8, .87, .93)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    -- Tooltip scripts can enable clicks implicitly. Let the map handle drags.
    if pin.SetMouseClickEnabled then pin:SetMouseClickEnabled(false) end
    if pin.SetMouseMotionEnabled then pin:SetMouseMotionEnabled(true) end
    pin.halo = pin:CreateTexture(nil, "BACKGROUND", nil, -1)
    pin.halo:SetPoint("CENTER")
    pin.halo:SetSize(19, 19)
    pin.halo:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    pin.halo:SetVertexColor(1, .82, .14, .32)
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

local function Scan(state, player, project, radius, now)
    local changed = state.zone ~= player.mapID or state.space ~= player.continentID
    if changed then
        state.zone, state.space = player.mapID, player.continentID
        state.cache, state.active = {}, nil
    end
    -- Slow fallback for clients that omit a tracking or vignette event.
    local refresh = not state.active or now >= state.refresh
    if refresh then
        if not state.active then state.seen = {} end
        state.active, state.refresh, state.nodes = Active(), now + 5, nil
    end
    local active = state.active
    if not active.units and not active.nodes then
        state.radius = radius
        if next(state.seen) then state.seen = {} end
        if #state.points > 0 then state.points, state.dirty = {}, true end
        return
    end
    local rebuild = refresh or active.units or state.radius ~= radius or state.x ~= player.worldX
        or state.y ~= player.worldY or (active.nodes and not state.nodes)
    if rebuild then
        state.radius, state.x, state.y = radius, player.worldX, player.worldY
        local points = {}
        local function Add(point, kind, name, live)
            if point.continentID ~= player.continentID or not point.worldX or not point.worldY then return end
            local distance = (point.worldX-player.worldX)^2 + (point.worldY-player.worldY)^2
            if distance <= radius^2 then
                points[#points+1] = {point=point, kind=kind, label=name or "Tracked spawn", live=live, distance=distance}
            end
        end
        if active.units then Units(player, active, project, Add, state.cache) end
        if active.nodes then
            -- Load localized resource names before matching markers without IDs.
            Gathering.VisitTracked(player, radius, project, active, function(point)
                Add(point, point.profession, point.label or point.title)
            end)
            state.nodes = state.nodes or Vignettes(player, active, project)
            for _, node in ipairs(state.nodes) do Add(node.point, node.kind, node.name, true) end
        end
        state.points = points
    end
    local seen = state.seen
    if active.nodes and #state.points > 0 then
        local x, y = addon.MinimapOverlay.MinimapCursor()
        if x then
            local match = Mouseover(state.points, player, radius, x, y)
            if match then seen[match] = now + 4 end
        end
    end
    if next(seen) then
        for point, expiry in pairs(seen) do
            if now >= expiry or not active[point.profession] then seen[point] = nil end
        end
        for _, site in ipairs(state.points) do
            local recent = seen[site.point] and true
            if site.recent ~= recent then site.recent, rebuild = recent, true end
        end
    end
    if rebuild then
        state.dirty = true
        table.sort(state.points, function(a, b)
            if a.live ~= b.live then return a.live == true end
            if a.recent ~= b.recent then return a.recent == true end
            return a.distance < b.distance
        end)
    end
end

if addon.Profiler then Scan = addon.Profiler.Wrap("Scan header tracking", Scan) end

function addon.DrawSkillTracking(map, player, project, coordinates, radius, hidePossible)
    local state = map.skillTracking
    local now = GetTime()
    if not state then
        state = {pins={}, points={}, occupied={}}
        map.skillTracking = state
        Watch(state)
    end
    if not player or not player.worldX or not player.worldY or not player.continentID then
        state.nextScan, state.zone = nil, nil
        if #state.points > 0 then state.points, state.dirty = {}, true end
    elseif not state.nextScan or now >= state.nextScan or state.zone ~= player.mapID or state.radius ~= radius then
        state.nextScan = now + .25
        Scan(state, player, project, radius, now)
    end
    -- Pins move with the canvas. A pan alone doesn't change their map
    -- coordinates. Keep scanning above so confirmations can expire.
    local w, h = map:GetWidth(), map:GetHeight()
    if not state.dirty and state.art == map.art.id and state.layer == map.layer
        and state.width == w and state.height == h and state.hidePossible == hidePossible then return end
    state.dirty, state.art, state.layer = nil, map.art.id, map.layer
    state.width, state.height, state.hidePossible = w, h, hidePossible
    local used, occupied, pins = 0, state.occupied, state.pins
    occupied.count = 0
    for _, site in ipairs(state.points) do
        local resource = type(site.kind) == "string"
        local confirmed = site.live == true or site.recent == true
        local x, y
        if not hidePossible or confirmed or not resource then x, y = coordinates(site.point, map.art.id, map) end
        if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            x, y = x*w, y*h
            if addon.MinimapOverlay.HasSpace(x, y, occupied, 5) then
                addon.MinimapOverlay.Occupy(occupied, x, y, 5)
                used = used + 1
                local pin = pins[used] or NewPin(map)
                pins[used] = pin
                if pin.kind ~= site.kind or pin.label ~= site.label or pin.live ~= site.live or pin.recent ~= site.recent then
                    if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                    pin.kind, pin.label, pin.live, pin.recent = site.kind, site.label, site.live, site.recent
                    local c = Gathering.Styles[site.kind] or (site.kind == "treasure" and treasure or creature)
                    for _, edge in ipairs(pin.edges) do edge:SetColorTexture(c[1], c[2], c[3], 1) end
                    pin:SetAlpha(resource and not confirmed and .45 or 1)
                    pin.halo:SetShown(resource and confirmed)
                    if resource then pin.fill:SetVertexColor(1, .94, .24)
                    else pin.fill:SetVertexColor(c[1], c[2], c[3]) end
                    pin.fill:SetShown(confirmed)
                end
                if pin.drawX ~= x or pin.drawY ~= y then
                    pin:SetPoint("CENTER", map, "TOPLEFT", x, -y)
                    pin.drawX, pin.drawY = x, y
                end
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
