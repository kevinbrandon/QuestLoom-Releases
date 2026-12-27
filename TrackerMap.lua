local _, addon = ...

local function Number(n)
    return (not issecretvalue or not issecretvalue(n)) and type(n) == "number" and math.abs(n) < math.huge
end

-- Native rectangles also describe continents drawn on the composite world
-- map, where a position in one instance's world space is insufficient.
local function ParentRect(id)
    local info = C_Map.GetMapInfo(id)
    local parent = info and info.parentMapID
    local world = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
    if not Number(parent) or parent <= 0 or parent == id or (Number(info.mapType) and info.mapType <= world) then return end
    local l, r, t, b
    if C_Map.GetMapRectOnMap then l, r, t, b = C_Map.GetMapRectOnMap(id, parent) end
    if not (Number(l) and Number(r) and Number(t) and Number(b) and r > l and b > t) then
        if not addon.Tracker.ParentBounds then return end
        l, r, t, b = addon.Tracker.ParentBounds(id, parent)
    end
    if Number(l) and Number(r) and Number(t) and Number(b) and r > l and b > t then
        return {id = parent, x = l, y = t, w = r - l, h = b - t}
    end
end

local function Parent(cache, id)
    if cache[id] == nil then
        local ok, rect = pcall(ParentRect, id)
        cache[id] = ok and rect or false
    end
    return cache[id]
end

local function Project(map, point)
    local id, x, y = point.mapID, point.x, point.y
    if not id or not Number(x) or not Number(y) then return end
    for _ = 1, 5 do
        if id == map.art.id then return x, y end
        local rect = Parent(map.rects, id)
        if not rect then return end
        id, x, y = rect.id, rect.x + x * rect.w, rect.y + y * rect.h
    end
end

-- Express all layers in units of the original zone. A single camera can
-- then cross a map boundary without changing the point under the cursor.
local function LoadParents(map)
    local levels = map.levels
    local child = levels[1]
    for _ = 1, 4 do
        local rect = Parent(map.rects, child.art.id)
        if not rect or rect.w >= 1 or rect.h >= 1 then break end
        local w, h = child.w / rect.w, child.h / rect.h
        if w > 1000 or h > 1000 then break end
        local ok, art = pcall(addon.MapArt, rect.id)
        if not ok or not art then break end
        child = { art = art, x = child.x - rect.x * w, y = child.y - rect.y * h, w = w, h = h }
        levels[#levels + 1] = child
    end
    levels.minimum = math.max(1 / child.w, 1 / child.h)
end

-- A neighboring zone need not be a child of the visible map. Walk up to
-- their common parent, then place the new maps in the same camera space.
local function Branch(map, id, cx, cy, depth)
    for i, level in ipairs(map.levels) do
        if level.art.id == id then
            if depth == 0 then return end
            local levels = {minimum = map.levels.minimum}
            for j = i, #map.levels do levels[#levels + 1] = map.levels[j] end
            return levels, i
        end
    end
    if depth >= 4 then return end
    local rect = Parent(map.rects, id)
    if not rect or rect.w >= 1 or rect.h >= 1 then return end
    local levels, common = Branch(map, rect.id, cx, cy, depth + 1)
    if not levels then return end
    local parent = levels[1]
    local x, y = parent.x + rect.x * parent.w, parent.y + rect.y * parent.h
    local w, h = rect.w * parent.w, rect.h * parent.h
    if cx < x or cx > x + w or cy < y or cy > y + h then return end
    local ok, art = pcall(addon.MapArt, id)
    if not ok or not art then return end
    table.insert(levels, 1, {art=art, x=x, y=y, w=w, h=h})
    return levels, common
end

local function CursorBranch(map, cx, cy)
    local locate = C_Map.GetMapInfoAtPosition
    if not locate then return end
    if not map.levels.minimum then LoadParents(map) end
    -- Some clients expose the neighboring zone only on the continent.
    for i = map.layerIndex, math.min(map.layerIndex + 1, #map.levels) do
        local level = map.levels[i]
        local x, y = (cx - level.x) / level.w, (cy - level.y) / level.h
        if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            local ok, info = pcall(locate, level.art.id, x, y)
            if ok and info and Number(info.mapID) and info.mapID > 0
                and (not info.mapType or info.mapType <= (Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3)) then
                if info.mapID == map.levels[1].art.id then return end
                local levels, common = Branch(map, info.mapID, cx, cy, 0)
                if levels then return levels, common > map.layerIndex end
            end
        end
    end
end

-- Partial exploration tiles use a power-of-two file with transparent padding.
local function TextureExtent(pixels)
    local size = 16
    while size < pixels do size = size * 2 end
    return pixels / size
end

local function ExploredTiles(art)
    local tiles = {}
    local api = _G.C_MapExplorationInfo
    if not api or not api.GetExploredMapTextures then return tiles end
    local ok, regions = pcall(api.GetExploredMapTextures, art.id)
    if not ok or not regions then return tiles end
    for _, region in ipairs(regions) do
        local w, h = region.textureWidth, region.textureHeight
        if not region.isShownByMouseOver and Number(w) and Number(h) and w > 0 and h > 0
            and Number(region.offsetX) and Number(region.offsetY) and region.fileDataIDs then
            local columns = math.ceil(w / art.tw)
            for index, file in ipairs(region.fileDataIDs) do
                local x = ((index - 1) % columns) * art.tw
                local y = math.floor((index - 1) / columns) * art.th
                if y >= h then break end
                if Number(file) and file > 0 then
                    tiles[#tiles + 1] = { file = file, x = region.offsetX + x, y = region.offsetY + y,
                        w = math.min(art.tw, w - x), h = math.min(art.th, h - y),
                        order = region.isDrawOnTopLayer and 1 or 0 }
                end
            end
        end
    end
    return tiles
end

local function DrawExploration(frame, layer)
    local art = layer.art
    layer.explored = layer.explored or ExploredTiles(art)
    frame.overlays = frame.overlays or {}
    local pool = frame.overlays
    local sx, sy = frame:GetWidth() / art.w, frame:GetHeight() / art.h
    for i, tile in ipairs(layer.explored) do
        local texture = pool[i] or frame:CreateTexture(nil, "ARTWORK")
        pool[i] = texture
        if pool.source ~= layer.explored then
            texture:SetDrawLayer("ARTWORK", tile.order)
            texture:SetTexture(tile.file, nil, nil, "TRILINEAR")
            texture:SetTexCoord(0, TextureExtent(tile.w), 0, TextureExtent(tile.h))
            texture:Show()
        end
        texture:SetPoint("TOPLEFT", frame, "TOPLEFT", tile.x * sx, -tile.y * sy)
        texture:SetSize(tile.w * sx, tile.h * sy)
    end
    if pool.source ~= layer.explored then
        for i = #layer.explored + 1, #pool do pool[i]:Hide() end
        pool.source = layer.explored
    end
end

local function Clamp(level, zoom, x, y)
    return math.max(level.x * zoom, math.min((level.x + level.w) * zoom - 1, x)),
        math.max(level.y * zoom, math.min((level.y + level.h) * zoom - 1, y))
end

local function ViewportBounds(map)
    if not map.layer then return 0, 0, map:GetWidth(), map:GetHeight() end
    local width, height = map.viewport:GetWidth(), map.viewport:GetHeight()
    return (map.panX - map.layer.x * map.zoom) * width,
        (map.panY - map.layer.y * map.zoom) * height, width, height
end

-- Outdoor minimap textures use the same 64 by 64 world grid as GroundPaths.
-- Keep them on the moving canvas, above discoveries and below the pin frames.
local TILE_YARDS = 1600 / 3
local function TerrainTile(map, index, file, x, y)
    local pool = map.terrain
    local tile = pool[index]
    if not tile then
        tile = map:CreateTexture(nil, "ARTWORK", nil, 2)
        if tile.SetSnapToPixelGrid then tile:SetSnapToPixelGrid(false) end
        if tile.SetTexelSnappingBias then tile:SetTexelSnappingBias(0) end
        pool[index] = tile
    end
    if tile.file ~= file then
        local ok, loaded = pcall(tile.SetTexture, tile, file, nil, nil, "TRILINEAR")
        tile.file = ok and loaded ~= false and file or nil
    end
    if not tile.file then tile:Hide() return end
    tile:SetPoint("TOPLEFT", map, "TOPLEFT", x * pool.tw, -y * pool.th)
    tile:SetSize(pool.tw, pool.th)
    tile:SetAlpha(pool.alpha)
    tile:Show()
end

local function TrimTerrain(pool, used)
    for i = used + 1, pool.used do pool[i]:Hide() end
    pool.used = used
    if used == 0 then pool.zone = nil end
end

local function DrawTerrain(map)
    local pool = map.terrain
    local zoom = math.min(map.layer.w, map.layer.h) * map.zoom
    local zone = zoom > 3 and addon.MinimapTiles and addon.GroundPaths.ZoneBounds(map.art.id)
    local files = zone and addon.MinimapTiles[zone.continentID]
    if not files then return TrimTerrain(pool, 0) end

    local left, top, w, h = ViewportBounds(map)
    local tw, th = TILE_YARDS * map:GetWidth() / zone.width, TILE_YARDS * map:GetHeight() / zone.height
    if tw <= 0 or th <= 0 then return TrimTerrain(pool, 0) end
    -- Fade a little later in very large zones to bound the visible grid to 7 by 7.
    local alpha = math.min(1, (zoom - 3) / 2, 6 - math.max(w / tw, h / th))
    if alpha <= 0 then return TrimTerrain(pool, 0) end
    local west, north = 32 - zone.west / TILE_YARDS, 32 - zone.north / TILE_YARDS
    local x0, y0 = math.max(0, math.floor(west + left / tw)), math.max(0, math.floor(north + top / th))
    local x1 = math.min(63, math.ceil(west + (left + w) / tw) - 1)
    local y1 = math.min(63, math.ceil(north + (top + h) / th) - 1)
    -- During a drag or player follow the canvas already moves every tile.
    if pool.zone == zone and pool.tw == tw and pool.th == th and pool.alpha == alpha
        and pool.x0 == x0 and pool.y0 == y0 and pool.x1 == x1 and pool.y1 == y1 then return end
    pool.zone, pool.tw, pool.th, pool.alpha = zone, tw, th, alpha
    pool.x0, pool.y0, pool.x1, pool.y1 = x0, y0, x1, y1
    local used = 0
    for row = y0, y1 do
        for col = x0, x1 do
            local file = files[row * 64 + col]
            if file then
                used = used + 1
                TerrainTile(map, used, file, col - west, row - north)
            end
        end
    end
    TrimTerrain(pool, used)
end

-- Keep spawn icons at their true map positions. Cull offscreen sites and
-- separate dense groups as the view zooms in, without scaling up the icons.
function addon.DrawTrackerSites(map, points, project, size, opacity)
    if not points and not map.sitePins then return end
    if map.drawnSites == points and map.siteLayer == map.layer and map.siteZoom == map.zoom
        and map.siteSize == size and map.siteOpacity == opacity
        and map.siteX == map.panX and map.siteY == map.panY
        and map.siteWidth == map:GetWidth() and map.siteHeight == map:GetHeight() then return end
    map.drawnSites, map.siteLayer, map.siteZoom = points, map.layer, map.zoom
    map.siteX, map.siteY = map.panX, map.panY
    map.siteSize, map.siteOpacity = size, opacity
    map.siteWidth, map.siteHeight = map:GetWidth(), map:GetHeight()
    local pins, used = map.sitePins or {}, 0
    map.sitePins = pins
    if points and opacity > 0 then
        local w, h = map:GetWidth(), map:GetHeight()
        local left, top, width, height = ViewportBounds(map)
        local visible = {}
        for _, point in ipairs(points) do
            local x, y = project(point, map.art.id, map)
            if x and y then
                x, y = x * w, y * h
                if x >= left and x <= left + width and y >= top and y <= top + height then
                    visible[#visible+1] = {x=x, y=y, point=point, order=#visible+1}
                end
            end
        end
        local overlay, occupied = addon.MinimapOverlay, {}
        overlay.ClusterSites(visible, size)
        table.sort(visible, function(a, b)
            if a.spawnCount ~= b.spawnCount then return a.spawnCount > b.spawnCount end
            return a.order < b.order
        end)
        for _, site in ipairs(visible) do
            local radius = size / 2 + (site.spawnCount > 1 and 3 or 0)
            if not site.clustered and overlay.HasSpace(site.x, site.y, occupied, radius) then
                used = used + 1
                overlay.Occupy(occupied, site.x, site.y, radius)
                local pin = overlay.QuestPin(pins, used, site.point, map, size, site.spawnCount)
                pin.siteX, pin.siteY = site.x, site.y
                pin:SetAlpha(opacity / 100)
                pin:SetPoint("CENTER", map, "TOPLEFT", site.x, -site.y)
                pin:Show()
                if used == 32 then break end
            end
        end
    end
    for i = used + 1, #pins do
        addon.MonsterIcons.Bind(pins[i].serviceIcon, nil)
        pins[i]:Hide()
        pins[i].point = nil
    end
end

-- Leave the cluster and its count unobscured. Move only the number, keeping
-- the trail endpoint at the real stop.
function addon.NearbyTrackerSite(map, stop, x, y)
    if not map.sitePins or stop.kind ~= "objective" then return end
    for _, pin in ipairs(map.sitePins) do
        if type(pin.point) ~= "table" then break end
        if pin.point.questID == stop.questID and pin.point.npcID
            and (pin.siteX - x)^2 + (pin.siteY - y)^2 < map.siteSize^2 then return pin end
    end
end

-- WoW measures facing counterclockwise from north. Keep the chevron in
-- portrait pixels so zooming the terrain never changes its clearance.
local function UpdateFacing(pin)
    local angle = GetPlayerFacing and GetPlayerFacing()
    if not Number(angle) then
        if pin.heading ~= nil then
            for _, line in ipairs(pin.arrow) do line:Hide() end
            pin.heading = nil
        end
        return
    end
    if angle == pin.heading then return end
    pin.heading = angle
    local x, y = -math.sin(angle), math.cos(angle)
    local radius = pin:GetWidth() / 2 + 4
    for i, line in ipairs(pin.arrow) do
        local wing = i % 2 == 1 and -6 or 6
        line:SetStartPoint("CENTER", pin, radius * x + wing * y, radius * y - wing * x)
        line:SetEndPoint("CENTER", pin, (radius + 7) * x, (radius + 7) * y)
        line:Show()
    end
end

local function UnitPin(map, unit, size)
    local pin = CreateFrame("Frame", nil, map)
    local player = unit == "player"
    pin:SetFrameLevel(map:GetFrameLevel() + (player and 7 or 6))
    pin:SetSize(size, size)
    pin:EnableMouse(false)
    local rim = pin:CreateTexture(nil, "BACKGROUND")
    rim:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    rim:SetSize(size + 4, size + 4)
    rim:SetPoint("CENTER")
    if player then rim:SetVertexColor(1, .8, .2) else rim:SetVertexColor(.3, .87, 1) end
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    addon.PartyProgress.DrawPortrait(pin.icon, unit)
    if player and pin.CreateLine then
        pin.arrow = {}
        for i = 1, 4 do
            local line = pin:CreateLine(nil, "OVERLAY", nil, i <= 2 and 0 or 1)
            line:SetThickness(i <= 2 and 5 or 3)
            if i <= 2 then line:SetColorTexture(.09, .05, 0, 1)
            else line:SetColorTexture(1, .82, .2, 1) end
            line:Hide()
            pin.arrow[i] = line
        end
        pin:SetScript("OnUpdate", UpdateFacing)
    end
    pin:Hide()
    return pin
end

local function PartyPosition(map, unit)
    local exists = UnitExists(unit)
    if (issecretvalue and issecretvalue(exists)) or not exists then return end
    local connected = UnitIsConnected(unit)
    if (issecretvalue and issecretvalue(connected)) or not connected then return end
    local id = C_Map.GetBestMapForUnit(unit)
    if not Number(id) then id = map.art.id end
    local pos = C_Map.GetPlayerMapPosition(id, unit)
    if (issecretvalue and issecretvalue(pos)) or not pos then return end
    local x, y = pos:GetXY()
    if not Number(x) or not Number(y) or (x == 0 and y == 0) then return end
    return map:Project({mapID=id, x=x, y=y})
end

-- Keep the player fixed. Fan out overlapping party portraits and connect
-- them to their real positions without bringing offscreen units into view.
local offsets = {{32,0}, {-32,0}, {0,32}, {0,-32}, {24,24}, {-24,24}, {24,-24}, {-24,-24}}
local function PlaceTeammate(map, pin, x, y, occupied)
    local overlay = addon.MinimapOverlay
    if pin.line then pin.line:Hide() end
    if not overlay.HasSpace(x, y, occupied, 12) then
        local left, top, w, h = ViewportBounds(map)
        if x >= left and x <= left+w and y >= top and y <= top+h then
            for _, offset in ipairs(offsets) do
                local px, py = x + offset[1], y + offset[2]
                if px >= left+12 and px <= left+w-12 and py >= top+12 and py <= top+h-12
                    and overlay.HasSpace(px, py, occupied, 12) then
                    if not pin.line and pin.CreateLine then
                        pin.line = pin:CreateLine(nil, "BACKGROUND", nil, -1)
                        pin.line:SetThickness(1)
                        pin.line:SetColorTexture(.3, .87, 1, .8)
                        pin.line:SetStartPoint("CENTER", pin, 0, 0)
                    end
                    if pin.line then
                        pin.line:SetEndPoint("CENTER", pin, x - px, py - y)
                        pin.line:Show()
                    end
                    x, y = px, py
                    break
                end
            end
        end
    end
    overlay.Occupy(occupied, x, y, 12)
    pin:SetPoint("CENTER", map, "TOPLEFT", x, -y)
    pin:Show()
end

local function DrawParty(map)
    local occupied = {}
    if map.playerX then
        addon.MinimapOverlay.Occupy(occupied, map.playerX * map:GetWidth(), map.playerY * map:GetHeight(), 16)
    end
    for i = 1, 4 do
        local unit = "party" .. i
        local pin = map.party[unit]
        local ok, x, y = pcall(PartyPosition, map, unit)
        if ok and Number(x) and Number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            if not pin then
                pin = UnitPin(map, unit, 20)
                map.party[unit] = pin
            end
            if pin.dirty then
                addon.PartyProgress.DrawPortrait(pin.icon, unit)
                pin.dirty = nil
            end
            PlaceTeammate(map, pin, x * map:GetWidth(), y * map:GetHeight(), occupied)
        elseif pin then
            pin:Hide()
            pin.dirty = true
        end
    end
end

function addon.CreateRouteMap(summary)
    local view = CreateFrame("Button", nil, summary)
    view:SetClipsChildren(true)
    view:EnableMouse(true)
    view:EnableMouseWheel(true)
    view:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    view:RegisterForDrag("LeftButton")
    local map = CreateFrame("Frame", nil, view)
    map.viewport, map.tiles, map.Project = view, {}, Project
    map.terrain = {used = 0}
    local detail = CreateFrame("Frame", nil, map)
    detail:SetFrameLevel(map:GetFrameLevel() + 1)
    detail.tiles = {}
    map.player, map.party = UnitPin(map, "player", 28), {}

    local lastX, lastY, dragged, panning, target, delay, returning
    local function Stop()
        view:SetScript("OnUpdate", nil)
        map:SetScript("OnUpdate", nil)
        delay, returning = nil, nil
        panning, lastX, lastY, target = nil, nil, nil, nil
    end
    local function Position(frame, layer)
        frame:SetPoint("TOPLEFT", view, "TOPLEFT", (layer.x * map.zoom - map.panX) * view:GetWidth(),
            (map.panY - layer.y * map.zoom) * view:GetHeight())
    end
    local function Pan(x, y)
        map.panX, map.panY = Clamp(map.layer, map.zoom, x, y)
        Position(map, map.layer)
        DrawTerrain(map)
        if detail:IsShown() then Position(detail, map.levels[map.layerIndex - 1]) end
    end
    local function CenterTarget()
        if not map.playerX or not map.layer or panning or target or lastX then return end
        local layer = map.layer
        local x = (layer.x + map.playerX * layer.w) * map.zoom
        local y = (layer.y + map.playerY * layer.h) * map.zoom
        -- Pan and zoom use viewport units. Visibility in the full texture
        -- alone is insufficient when the player has been dragged offscreen.
        if not returning and (x < map.panX or x > map.panX + 1 or y < map.panY or y > map.panY + 1) then return end
        return Clamp(layer, map.zoom, x - .5, y - .5)
    end
    local function Follow(_, elapsed)
        local x, y = CenterTarget()
        if not x then map:SetScript("OnUpdate", nil) return end
        if delay and delay > 0 then
            delay = delay - elapsed
            return
        end
        local dx, dy = x - map.panX, y - map.panY
        if math.abs(dx) * view:GetWidth() < .5 and math.abs(dy) * view:GetHeight() < .5 then
            Pan(x, y)
            returning = nil
            map:SetScript("OnUpdate", nil)
            return
        end
        local step = 1 - math.exp(-10 * elapsed)
        Pan(map.panX + dx * step, map.panY + dy * step)
    end
    local function ResumeFollow(wait)
        local x, y = CenterTarget()
        if x and (returning or x ~= map.panX or y ~= map.panY) then
            if wait then delay = wait end
            map:SetScript("OnUpdate", Follow)
        end
    end
    function map:TrackUnits(x, y)
        self.playerX, self.playerY = x, y
        DrawParty(self)
        ResumeFollow()
    end
    local function Draw(frame, layer)
        local art = layer.art
        addon.DrawMapTiles(frame, frame.tiles, art, layer.w * map.zoom * view:GetWidth() / art.w,
            layer.h * map.zoom * view:GetHeight() / art.h)
        DrawExploration(frame, layer)
        Position(frame, layer)
    end
    local function Render(zoom, x, y)
        map.zoom, map.panX, map.panY = zoom, x, y
        -- Use the most detailed map that covers the viewport. Fade its
        -- smaller child in at its real location before switching canvases.
        local child
        for i, level in ipairs(map.levels) do
            local px, py = Clamp(level, zoom, x, y)
            if i == #map.levels or (math.abs(x - px) < .00001 and math.abs(y - py) < .00001
                and math.min(level.w, level.h) * zoom >= .99999) then
                map.layer, map.art, map.layerIndex = level, level.art, i
                child = map.levels[i - 1]
                break
            end
        end
        Draw(map, map.layer)
        DrawTerrain(map)
        local alpha = child and (math.min(child.w, child.h) * zoom - .6) / .4
        if alpha and alpha > 0 then
            Draw(detail, child)
            detail:SetAlpha(math.min(1, alpha))
            detail:Show()
        else detail:Hide() end
        if addon.Tracker.RedrawRouteMap then addon.Tracker.RedrawRouteMap(map) end
    end
    local function RefreshExploration()
        if not map.layer or not view:IsVisible() then return end
        DrawExploration(map, map.layer)
        if detail:IsShown() then DrawExploration(detail, map.levels[map.layerIndex - 1]) end
    end
    view:SetScript("OnShow", RefreshExploration)
    view:SetScript("OnEvent", function(_, event, unit)
        if event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" then
            if not view:IsVisible() or not map.layer then return end
            if event == "PLAYER_ALIVE" then
                local ghost = UnitIsGhost and UnitIsGhost("player")
                if (issecretvalue and issecretvalue(ghost)) or not ghost then return end
            end
            -- Death and releasing spirit can put the player outside the viewport.
            -- Allow one return, even if the next valid position arrives later.
            Stop()
            returning = true
            if not map.playerX and map.levels ~= map.homeLevels then
                map.levels = map.homeLevels
                local zoom = math.max(1, math.min(16, map.zoom))
                local x, y = Clamp(map.levels[1], zoom, map.panX, map.panY)
                Render(zoom, x, y)
            elseif event == "PLAYER_DEAD" then
                ResumeFollow()
            end
            return
        end
        if event ~= "MAP_EXPLORATION_UPDATED" then
            if event == "GROUP_ROSTER_UPDATE" then unit = nil end
            if issecretvalue and issecretvalue(unit) then return end
            if not unit or unit == "player" then addon.PartyProgress.DrawPortrait(map.player.icon, "player") end
            for token, pin in pairs(map.party) do
                if not unit or unit == token then pin.dirty = true end
            end
            return
        end
        for _, layer in ipairs(map.levels) do layer.explored = nil end
        for _, layer in ipairs(map.homeLevels) do layer.explored = nil end
        RefreshExploration()
    end)
    pcall(view.RegisterEvent, view, "MAP_EXPLORATION_UPDATED")
    pcall(view.RegisterEvent, view, "UNIT_PORTRAIT_UPDATE")
    pcall(view.RegisterEvent, view, "GROUP_ROSTER_UPDATE")
    pcall(view.RegisterEvent, view, "PLAYER_DEAD")
    pcall(view.RegisterEvent, view, "PLAYER_ALIVE")
    function map:RecenterAfterHearth(point)
        if not view:IsVisible() or not self.layer then return end
        local zoom = math.max(1, math.min(16, self.zoom * math.min(self.layer.w, self.layer.h)))
        local levels = self.homeLevels
        if point.mapID ~= self.homeArt.id then
            -- The landing can arrive before the tracker changes zones, or
            -- while another area is selected. Only move the map camera.
            local ok, art = pcall(addon.MapArt, point.mapID)
            if not ok or not art then return end
            levels = {{art = art, x = 0, y = 0, w = 1, h = 1, hearth = true}}
        end
        Stop()
        if self.layer ~= levels[1] then
            self.levels = levels
            local x, y = Clamp(levels[1], zoom, point.x * zoom - .5, point.y * zoom - .5)
            Render(zoom, x, y)
        end
        returning = true
        self:TrackUnits(point.x, point.y)
    end
    function map:Fit(art, scale)
        Stop()
        if self.homeArt ~= art then
            local current = self.levels and self.levels[1]
            self.homeArt = art
            if current and current.hearth and current.art.id == art.id then
                current.art, current.hearth = art, nil
            else
                self.playerX, self.playerY = nil, nil
                self.rects = {}
                self.levels = {{art = art, x = 0, y = 0, w = 1, h = 1}}
                self.zoom, self.panX, self.panY = 1, 0, 0
            end
            self.homeLevels = self.levels
        end
        self.tileScale = scale
        view:SetSize(art.w * scale, art.h * scale)
        Render(self.zoom, self.panX, self.panY)
    end
    local function Cursor()
        local x, y = GetCursorPosition()
        local scale = view:GetEffectiveScale()
        return (x / scale - view:GetLeft()) / view:GetWidth(), (view:GetTop() - y / scale) / view:GetHeight()
    end
    local function Animate(_, elapsed)
        local t = math.min(1, elapsed / target.remaining)
        target.remaining = target.remaining - elapsed
        local zoom = t == 1 and target.zoom or map.zoom * (target.zoom / map.zoom) ^ (1 - (1 - t)^2)
        -- Interpolate translation by the same scale fraction as zoom.
        local f = target.zoom == map.zoom and t or (zoom - map.zoom) / (target.zoom - map.zoom)
        local x, y = map.panX + (target.x - map.panX) * f, map.panY + (target.y - map.panY) * f
        if t == 1 then
            x, y, target = target.x, target.y, nil
            view:SetScript("OnUpdate", nil)
        end
        Render(zoom, x, y)
    end
    local function Zoom(_, delta)
        if panning or delta == 0 then return end
        local previous = target and target.zoom or map.zoom
        local zoom = previous * 1.25 ^ delta
        if zoom < 1 and not map.levels.minimum then LoadParents(map) end
        local x, y = Cursor()
        local cx, cy = (map.panX + x) / map.zoom, (map.panY + y) / map.zoom
        zoom = math.max(map.levels.minimum or 1, zoom)
        local branch, adjacent
        if delta > 0 then branch, adjacent = CursorBranch(map, cx, cy) end
        local levels = branch or map.levels
        if adjacent then
            -- Cross directly to the neighboring zone without stopping on
            -- an enlarged continent for several wheel steps.
            zoom = math.max(zoom, 1 / math.min(levels[1].w, levels[1].h))
        end
        local level, limited = levels[#levels], false
        for _, layer in ipairs(levels) do
            if cx >= layer.x and cy >= layer.y and cx <= layer.x + layer.w and cy <= layer.y + layer.h then
                local size = math.min(layer.w, layer.h)
                if not limited then
                    zoom = math.min(math.max(previous, 16 / size), zoom)
                    limited = true
                end
                if zoom * size >= .99999 then
                    level = layer
                    zoom = math.max(1 / size, zoom)
                    break
                end
            end
        end
        if zoom == previous and not branch then return end
        map:SetScript("OnUpdate", nil)
        delay, returning = 1, nil
        map.levels = levels
        local px, py = Clamp(level, zoom, cx * zoom - x, cy * zoom - y)
        target = {zoom = zoom, x = px, y = py, remaining = .16}
        if branch then Render(map.zoom, map.panX, map.panY) end
        view:SetScript("OnUpdate", Animate)
    end
    view:SetScript("OnMouseWheel", Zoom)
    -- Catch wheel input above pins, models and resize handles. Use the fixed
    -- viewport bounds, never the much larger zoomed canvas. Clicks, drags
    -- and tooltip hovers still go to the controls underneath.
    local wheel = CreateFrame("Frame", nil, view)
    wheel:SetAllPoints(view)
    wheel:SetFrameLevel(map.player:GetFrameLevel() + 1)
    wheel:EnableMouse(false)
    wheel:EnableMouseWheel(true)
    wheel:SetScript("OnMouseWheel", Zoom)
    view:SetScript("OnMouseDown", function(_, button)
        dragged = false
        if button ~= "LeftButton" then return end
        Stop()
        lastX, lastY = Cursor()
    end)
    local function Drag()
        local x, y = Cursor()
        if x == lastX and y == lastY then return end
        Pan(map.panX + lastX - x, map.panY + lastY - y)
        lastX, lastY = x, y
    end
    view:SetScript("OnDragStart", function()
        dragged = true
        if not lastX then return end
        panning = true
        view:SetScript("OnUpdate", Drag)
        Drag()
    end)
    view:SetScript("OnDragStop", function()
        if panning then Drag() end
        Stop()
        ResumeFollow(1)
    end)
    view:SetScript("OnHide", Stop)
    view:SetScript("OnClick", function(_, button)
        lastX, lastY = nil, nil
        if not dragged and IsControlKeyDown() then
            Zoom(view, button == "RightButton" and -1 or 1)
        elseif button == "RightButton" then
            Stop()
            map.levels = map.homeLevels
            Render(1, 0, 0)
        elseif not dragged and _G.OpenWorldMap then
            _G.OpenWorldMap(map.art.id)
        end
    end)
    return map
end
