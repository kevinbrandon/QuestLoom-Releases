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

addon.MapParentRect = ParentRect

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

local function CursorBranch(map, cx, cy, start)
    local locate = C_Map.GetMapInfoAtPosition
    if not locate then return end
    if not map.levels.minimum then LoadParents(map) end
    -- Some clients expose the neighboring zone only on the continent.
    start = start or map.layerIndex
    for i = start, math.min(start + 1, #map.levels) do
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
    if art.dungeon then return tiles end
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

addon.TrackerViewportBounds = ViewportBounds

-- Outdoor minimap textures use the same 64 by 64 world grid as GroundPaths.
-- Keep them on the moving canvas, above discoveries and below the pin frames.
local TILE_YARDS = 1600 / 3
local MAX_ZOOM, INTERIOR_ZOOM = 16, 64

-- Tiny buildings obscure the surrounding streets with a mostly empty
-- overlay. Measure the whole floor plan, including connected rooms, once
-- per shared layout. Texture dimensions include padding and exaggerate it.
local MIN_INTERIOR_SPAN = 40 -- yards
local mappedRooms, noRooms = {}, {}
local function InteriorRooms(rooms)
    if mappedRooms[rooms] then return mappedRooms[rooms] end
    local left, bottom, right, top = math.huge, math.huge, -math.huge, -math.huge
    for _, room in ipairs(rooms) do
        left, bottom = math.min(left, room[1]), math.min(bottom, room[2])
        right, top = math.max(right, room[4]), math.max(top, room[5])
    end
    mappedRooms[rooms] = math.max(right-left, top-bottom) >= MIN_INTERIOR_SPAN and rooms or noRooms
    return mappedRooms[rooms]
end

-- Resolve the player's room in the same world grid as the outdoor tiles.
-- A building can span several cells and several floors at the same x,y.
local function Interior(zone, player)
    local grid = addon.InteriorTiles and addon.InteriorTiles[zone.continentID]
    if not grid or not player or player.continentID ~= zone.continentID
        or not Number(player.worldX) or not Number(player.worldY) then return end
    local row, col = math.floor(32-player.worldX/TILE_YARDS), math.floor(32-player.worldY/TILE_YARDS)
    local buildings = grid[row*64+col]
    if not buildings then return end
    local best, level, distance, footprint, nearest
    for _, site in ipairs(buildings) do
        local angle = math.rad(site[4])
        local c, s = math.cos(angle), math.sin(angle)
        local north, west = player.worldX-site[1], player.worldY-site[2]
        local x, y = -c*north-s*west, s*north-c*west
        local z = player.elevationMap == zone.continentID and Number(player.elevation)
            and player.elevation-site[3] or nil
        for _, room in ipairs(InteriorRooms(site[5])) do
            local dx, dy = math.max(room[1]-x, x-room[4], 0), math.max(room[2]-y, y-room[5], 0)
            local dz = z and math.max(room[3]-z, z-room[6], 0) or 0
            local horizontal = dx*dx + dy*dy
            local d = horizontal + dz*dz
            if horizontal <= 16 and (not nearest or horizontal < nearest) then
                footprint, nearest = site, horizontal
            end
            if d <= 16 and (not distance or d < distance) then
                best, level, distance = site, z, d
            end
        end
    end
    if not footprint then return end
    -- A player in a crypt can have the surface height, or no indoor flag.
    -- Keep the horizontal match available for explicit close inspection.
    local inside = addon.MinimapOverlay.IndoorMap(player)
    return best or footprint, level and math.floor(level), inside or (level and distance == 0)
end

-- A room texture starts at its local lower left. Rotate its UVs inside a
-- north-up bounding rectangle so the route and all pins keep their projection.
local function PlaceRoom(tile, map, zone, site, room, c, s)
    local w, h = room[8], room[9]
    local x, y = room[1]+w/2, room[2]+h/2
    local north, west = site[1]-c*x+s*y, site[2]-s*x-c*y
    local a, b = (math.abs(s)*w+math.abs(c)*h)/2, (math.abs(c)*w+math.abs(s)*h)/2
    local sx, sy = map:GetWidth()/zone.width, map:GetHeight()/zone.height
    tile:SetPoint("CENTER", map, "TOPLEFT", (zone.west-west)*sx, (north-zone.north)*sy)
    tile:SetSize(2*a*sx, 2*b*sy)
    local u, v, r, t = s*a/w, c*b/w, c*a/h, s*b/h
    tile:SetTexCoord(.5-u-v, .5+r-t, .5-u+v, .5+r+t, .5+u-v, .5-r-t, .5+u+v, .5-r+t)
end

-- The surface grid shows the ruins above Undercity and the mountain
-- over Ironforge. Select the playable rooms by their local height.
local undergroundCities = {
    [1458] = {north=1647.72, west=239.83, visible=function(room) return room[3] < -80 end},
    [1455] = {north=-5008.53, west=-849.43, visible=function(room) return room[3] <= 0 and room[6] >= 0 end},
}
local surfaceCities = {
    [1453] = true, -- Stormwind
    [1454] = true, -- Orgrimmar
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
}

local function CitySite(city)
    local grid = addon.InteriorTiles and addon.InteriorTiles[0]
    local row, col = math.floor(32-city.north/TILE_YARDS), math.floor(32-city.west/TILE_YARDS)
    local sites = grid and grid[row*64+col]
    for _, site in ipairs(sites or {}) do
        if site[1] == city.north and site[2] == city.west then return site end
    end
end

local function RoomTile(map, pool, index, file)
    local tile = pool[index] or map:CreateTexture(nil, "ARTWORK", nil, 4)
    pool[index] = tile
    if tile.interiorFile ~= file then
        local ok, loaded = pcall(tile.SetTexture, tile, file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        if not ok or loaded == false then ok, loaded = pcall(tile.SetTexture, tile, file) end
        tile.interiorFile = ok and loaded ~= false and file or nil
    end
    return tile
end

local ruinsName
local function InRuins(readZone)
    if not readZone then return false end
    local name = readZone()
    if (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then return false end
    if name == "Ruins of Lordaeron" or name == "The Ruins of Lordaeron" then return true end
    if ruinsName == nil and C_Map and C_Map.GetAreaInfo then
        local localized = C_Map.GetAreaInfo(153)
        if not issecretvalue or not issecretvalue(localized) then ruinsName = localized or false end
    end
    return name == ruinsName
end

local function AboveUndercity(player)
    if not player or (player.mapID ~= 1458 and player.mapID ~= 1420) then return false end
    -- UnitPosition can return a placeholder zero on both floors. A real
    -- height takes priority while riding the lift across a subzone boundary.
    if player.elevationMap == 0 and Number(player.elevation) and player.elevation ~= 0 then
        return player.elevation >= 20
    end
    if player.mapID == 1420 or InRuins(_G.GetSubZoneText) or InRuins(_G.GetMinimapZoneText) then return true end
    -- Some parts of the gate courtyard report only "Undercity". In the
    -- room data the central tunnels end 137 yards north of the origin.
    -- Leave the underground wings on either side visible.
    local city = undergroundCities[1458]
    return player.continentID == 0 and Number(player.worldX) and Number(player.worldY)
        and player.worldX > city.north + 138 and math.abs(player.worldY - city.west) < 70
end

local function DrawInterior(map, player)
    local pool = map.interior
    local zoom = map.layer and map.zoom * math.min(map.layer.w, map.layer.h) or 0
    local city = undergroundCities[map.art.id]
    local zone = (city or zoom >= MAX_ZOOM - .00001) and addon.GroundPaths.ZoneBounds(map.art.id)
    local site, level, inside
    if zone and city then site, inside = CitySite(city), true
    elseif zone then site, level, inside = Interior(zone, player) end
    -- Beyond the outdoor scale, inspect the point under the last zoom
    -- gesture. Reproject after panning so a remote room never follows us.
    if zone and not city and zoom > MAX_ZOOM + .00001 then
        local left, top, w, h = ViewportBounds(map)
        local x, y = left + (pool.aimX or .5)*w, top + (pool.aimY or .5)*h
        local px, py = map.playerX and map.playerX*map:GetWidth(), map.playerY and map.playerY*map:GetHeight()
        if not px or not py or px < left or px > left+w or py < top or py > top+h then
            site, level = nil, nil
        end
        if not site then
            site = Interior(zone, {continentID=zone.continentID, worldX=zone.north-y*zone.height/map:GetHeight(),
                worldY=zone.west-x*zone.width/map:GetWidth()})
        end
    end
    if not inside and zoom <= MAX_ZOOM + .00001 then site = nil end
    -- At high zoom the same building can also be selected through Tirisfal.
    if site and map.aboveUndercity and site[1] == undergroundCities[1458].north
        and site[2] == undergroundCities[1458].west then site = nil end
    if pool.site == site and (not site or (pool.zone == zone and pool.level == level and pool.city == city
        and pool.width == map:GetWidth() and pool.height == map:GetHeight())) then return end
    pool.site, pool.level, pool.zone, pool.city = site, level, zone, city
    pool.width, pool.height = map:GetWidth(), map:GetHeight()
    local used = 0
    if site then
        local angle = math.rad(site[4])
        local c, s = math.cos(angle), math.sin(angle)
        for _, room in ipairs(site[5]) do
            local visible = not level or (level >= math.floor(room[3]-4) and level <= room[6]+4)
            if city then visible = city.visible(room) end
            if visible then
                local tile = RoomTile(map, pool, used+1, room[7])
                if tile.interiorFile then
                    PlaceRoom(tile, map, zone, site, room, c, s)
                    tile:Show()
                    used = used+1
                else tile:Hide() end
            end
        end
    end
    for i = used+1, pool.used do pool[i]:Hide() end
    pool.used = used
    -- City rooms sit directly on the surrounding terrain. Only darken
    -- the ground when inspecting an indoor floor such as a cave.
    if used > 0 and not city then
        if not pool.shade then
            pool.shade = map:CreateTexture(nil, "ARTWORK", nil, 3)
            pool.shade:SetAllPoints(map)
        end
        pool.shade:SetColorTexture(0, 0, 0, .88)
        pool.shade:Show()
    elseif pool.shade then pool.shade:Hide() end
end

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
    return true
end

local function TrimTerrain(pool, used)
    for i = used + 1, pool.used do pool[i]:Hide() end
    pool.used = used
    if used == 0 then pool.zone, pool.loaded, pool.covered = nil, false, false end
end

local function TerrainZone(map, live)
    local layer = map.layer
    -- A composite world view has no single outdoor tile grid.
    if layer == map.world then return end
    if not live or layer == map.homeLevels[1] then return addon.GroundPaths.ZoneBounds(map.art.id) end
    -- A city can be smaller than the viewport. Its parent may be a continent
    -- without zone bounds, but the grid still uses the same home coordinates.
    if not layer.terrainZone then
        local home = addon.GroundPaths.ZoneBounds(map.homeArt.id)
        if not home then return end
        layer.terrainZone = {
            continentID = home.continentID,
            west = home.west - layer.x * home.width, north = home.north - layer.y * home.height,
            width = layer.w * home.width, height = layer.h * home.height,
        }
    end
    return layer.terrainZone
end

local function DrawTerrain(map)
    local pool = map.terrain
    local zoom = math.min(map.layer.w, map.layer.h) * map.zoom
    local city = surfaceCities[map.art.id]
    local dungeon = map.art.dungeon
    local live = map.live and map.levels == map.homeLevels
    local regional = map.mosaic and map.layer.w < map.continent.w
    local zone = dungeon or (city or live or regional or zoom > 3)
        and addon.MinimapTiles and TerrainZone(map, live)
    local files = dungeon and dungeon.tiles or zone and addon.MinimapTiles[zone.continentID]
    if not files then return TrimTerrain(pool, 0) end

    local left, top, w, h = ViewportBounds(map)
    local tw, th = TILE_YARDS * map:GetWidth() / zone.width, TILE_YARDS * map:GetHeight() / zone.height
    if tw <= 0 or th <= 0 then return TrimTerrain(pool, 0) end
    -- Fade a little later in very large zones to bound the visible grid to 7 by 7.
    local span = math.max(w / tw, h / th)
    -- A city and its surrounding zone can have very different 1x scales.
    -- Fade by the actual ground in view so crossing the gate keeps the same tiles.
    local fade
    if map.mosaic then fade = (6 - span) / 2
    elseif city then fade = 1
    elseif live then fade = 5 - span
    else fade = (zoom - 3) / 2 end
    local alpha = dungeon and 1 or math.min(1, fade, 6 - span)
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
    local used, loaded = 0, 0
    for row = y0, y1 do
        for col = x0, x1 do
            local file = files[row * 64 + col]
            if file then
                used = used + 1
                if TerrainTile(map, used, file, col - west, row - north) then loaded = loaded + 1 end
            end
        end
    end
    pool.loaded = loaded > 0
    pool.covered = alpha == 1 and loaded == (x1 - x0 + 1) * (y1 - y0 + 1)
    TrimTerrain(pool, used)
end

-- QuestPOIFrame accepts textures for the fill and rim. Keep the native blue
-- and supply solid textures for the other colors.
addon.QuestAreaColors = {"Blue", "Teal", "Green", "Gold", "Orange", "Red", "Pink", "Purple", "White"}
addon.QuestAreaTextures = { Blue = "Interface\\WorldMap\\UI-QuestBlob-Inside" }
for i = 2, #addon.QuestAreaColors do
    local name = addon.QuestAreaColors[i]
    addon.QuestAreaTextures[name] = "Interface\\AddOns\\QuestLoom\\Area" .. name .. ".tga"
end

-- Use the same quest polygons as the world map on an independent layer.
-- The header may be drawing the zone inside a larger continent canvas.
local function PaintArea(map, zone, focus)
    local area = map.questArea
    if not area then
        area = CreateFrame("QuestPOIFrame", nil, map)
        area:Hide()
        area:EnableMouse(false)
        area:SetFrameLevel(map:GetFrameLevel() + 1)
        map.questArea = area
    end
    local fill = addon.QuestAreaTextures[map.areaColor]
    local native = map.areaColor == "Blue"
    area:SetFillTexture(fill)
    area:SetBorderTexture(native and "Interface\\WorldMap\\UI-QuestBlob-Outside" or fill)
    area:SetBorderScalar(native and 1 or .25)
    local alpha = math.floor(map.areaOpacity * 255 / 100 + .5)
    area:SetFillAlpha(alpha)
    area:SetBorderAlpha(math.min(255, math.floor(alpha * 1.5)))
    local layer = map.layer
    local w = map:GetWidth() / (layer and layer.w or 1)
    local h = map:GetHeight() / (layer and layer.h or 1)
    area:SetPoint("TOPLEFT", map, "TOPLEFT", layer and -layer.x * w or 0, layer and layer.y * h or 0)
    area:SetSize(w, h)
    area:SetMapID(zone)
    area:DrawNone()
    -- A completed quest has a destination pin, but no active objective
    -- area. Don't ask the native renderer to paint a stale objective.
    local drawn = false
    for id in pairs(focus) do
        local complete = C_QuestLog and C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
        if (not issecretvalue or not issecretvalue(complete)) and not complete then
            area:DrawBlob(id, true)
            drawn = true
        end
    end
    if drawn then area:Show() else area:Hide() end
end

function addon.DrawTrackerQuestArea(map, zone, focus, color, opacity)
    if not focus or not next(focus) or opacity == 0 then
        if map.areaFocus and map.questArea then map.questArea:Hide() end
        map.areaFocus = nil
        return
    end
    if not addon.QuestAreaTextures[color] then color = "Blue" end
    opacity = opacity or 50
    if map.areaFocus == focus and map.areaZone == zone and map.areaLayer == map.layer
        and map.areaColor == color and map.areaOpacity == opacity
        and map.areaWidth == map:GetWidth() and map.areaHeight == map:GetHeight() then return end
    map.areaColor, map.areaOpacity = color, opacity
    map.areaFocus, map.areaZone, map.areaLayer = focus, zone, map.layer
    map.areaWidth, map.areaHeight = map:GetWidth(), map:GetHeight()
    -- Quests without drawable POIs still get individual icon highlights.
    if not pcall(PaintArea, map, zone, focus) and map.questArea then map.questArea:Hide() end
end

function addon.SetTrackerGlow(pin, focused, size)
    local glow = rawget(pin, "questGlow")
    if not focused then
        if glow then glow:Hide() end
        return
    end
    if not glow then
        glow = pin:CreateTexture(nil, "BACKGROUND", nil, -1)
        glow:SetPoint("CENTER")
        glow:SetTexture("Interface\\Minimap\\Minimap-blip")
        glow:SetBlendMode("ADD")
        glow:SetVertexColor(.68, .88, 1, .95)
        pin.questGlow = glow
    end
    glow:SetSize(size * 2.4, size * 2.4)
    glow:Show()
end

-- Keep spawn icons at their true map positions. Cull offscreen sites and
-- separate dense groups as the view zooms in, without scaling up the icons.
function addon.DrawTrackerSites(map, points, project, size, opacity, tokens, focus)
    if not points and not map.sitePins then return end
    local w, h = map:GetWidth(), map:GetHeight()
    local left, top, width, height = ViewportBounds(map)
    -- Pins are anchored to the canvas. Panning only changes the layout
    -- when a site crosses an edge. Measure from the last full layout so
    -- a succession of small moves cannot accumulate into a missed crossing.
    if map.drawnSites == points and map.siteLayer == map.layer and map.siteZoom == map.zoom
        and map.siteSize == size and map.siteOpacity == opacity and map.siteTokens == tokens and map.siteFocus == focus
        and map.siteWidth == w and map.siteHeight == h and map.siteProject == project
        and map.siteViewWidth == width and map.siteViewHeight == height
        and (left == map.siteX or math.abs(left-map.siteX) < map.siteMarginX)
        and (top == map.siteY or math.abs(top-map.siteY) < map.siteMarginY) then return end
    map.drawnSites, map.siteLayer, map.siteZoom = points, map.layer, map.zoom
    map.siteX, map.siteY, map.siteProject = left, top, project
    map.siteViewWidth, map.siteViewHeight = width, height
    map.siteMarginX, map.siteMarginY = math.huge, math.huge
    map.siteSize, map.siteOpacity, map.siteTokens = size, opacity, tokens
    map.siteFocus = focus
    map.siteWidth, map.siteHeight = w, h
    local pins, used = map.sitePins or {}, 0
    map.sitePins = pins
    if points and opacity > 0 then
        local visible = {}
        for _, point in ipairs(points) do
            local x, y = project(point, map.art.id, map)
            if x and y then
                x, y = x * w, y * h
                map.siteMarginX = math.min(map.siteMarginX, math.abs(x-left), math.abs(x-(left+width)))
                map.siteMarginY = math.min(map.siteMarginY, math.abs(y-top), math.abs(y-(top+height)))
                if x >= left and x <= left + width and y >= top and y <= top + height then
                    visible[#visible+1] = {x=x, y=y, point=point, order=#visible+1, focused=focus and focus[point.questID]}
                end
            else
                -- An unresolved cross-zone projection can become available on the next pan.
                map.siteMarginX, map.siteMarginY = 0, 0
            end
        end
        local overlay, occupied = addon.MinimapOverlay, {}
        overlay.ClusterSites(visible, size)
        table.sort(visible, function(a, b)
            if a.focused ~= b.focused then return a.focused == true end
            if a.spawnCount ~= b.spawnCount then return a.spawnCount > b.spawnCount end
            return a.order < b.order
        end)
        for _, site in ipairs(visible) do
            local diameter = overlay.QuestPinSize(site, size, tokens)
            local radius = diameter / 2 + (site.spawnCount > 1 and 3 or 0)
            if not site.clustered and overlay.HasSpace(site.x, site.y, occupied, radius) then
                used = used + 1
                overlay.Occupy(occupied, site.x, site.y, radius)
                local pin = overlay.QuestPin(pins, used, site.point, map, diameter, site.spawnCount)
                addon.SetTrackerGlow(pin, site.focused, diameter)
                pin.siteX, pin.siteY = site.x, site.y
                pin:SetAlpha(opacity / 100)
                pin:SetPoint("CENTER", map, "TOPLEFT", site.x, -site.y)
                pin:Show()
                if used == 32 then break end
            end
        end
    end
    for i = used + 1, #pins do
        addon.MinimapOverlay.ReleaseQuestPin(pins[i])
    end
end

-- Move only the number, keeping the player, destination and number collinear.
-- Try past the obstruction first, then toward the player at a map edge.
local function OnBearing(markers, x, y, radius, left, top, right, bottom, occupied, px, py)
    local overlay, sites = addon.MinimapOverlay, markers.givers
    local free, first = overlay.HasSpace(x, y, occupied, radius)
    if free and sites then free, first = overlay.HasSpace(x, y, sites, radius) end
    if free then return x, y end

    local dx, dy = x - px, y - py
    local distance = math.sqrt(dx*dx + dy*dy)
    if distance == 0 then return end
    dx, dy = dx / distance, dy / distance
    for sign = 1, -1, -2 do
        local blocker = first
        -- Bound work in crowded camps and stay within the existing three-ring search.
        for _ = 1, 5 do
            local bx, by = blocker.x-px, blocker.y-py
            local gap = (blocker.spacing or 10) + radius + 1
            -- Project the blocker onto the ray, then clear its near or far edge.
            local cross = bx*dy - by*dx
            local along = bx*dx + by*dy + sign*math.sqrt(math.max(0, gap*gap - cross*cross))
            if along <= 0 or math.abs(along-distance) > 3*(14+radius) then break end
            local a, b = px + along*dx, py + along*dy
            if a < left or a > right or b < top or b > bottom then break end
            free, blocker = overlay.HasSpace(a, b, occupied, radius)
            if free and sites then free, blocker = overlay.HasSpace(a, b, sites, radius) end
            if free then return a, b end
        end
    end
end

-- The trail stays at the true location. Keep its first token in view when
-- zoomed in on the player and leave room for the portrait and spawn icons.
function addon.TrackerTokenPosition(map, markers, index, x, y, expanded)
    local marker = markers[index]
    local radius = math.ceil(marker.diameter / 2)
    local left, top, w, h = ViewportBounds(map)
    local right, bottom = left + w - radius, top + h - radius
    local px, py = map.playerX and map.playerX * map:GetWidth(), map.playerY and map.playerY * map:GetHeight()
    local visible = px and px >= left and px <= left+w and py >= top and py <= top+h
    if index == 1 and visible then
        local dx, dy = x - px, y - py
        local t = 1
        if dx > 0 then t = math.min(t, (right - px) / dx)
        elseif dx < 0 then t = math.min(t, (left + radius - px) / dx) end
        if dy > 0 then t = math.min(t, (bottom - py) / dy)
        elseif dy < 0 then t = math.min(t, (top + radius - py) / dy) end
        x, y = px + dx * math.max(0, t), py + dy * math.max(0, t)
    elseif x < left or x > left+w or y < top or y > top+h then
        marker.previewX = false
        return x, y
    end
    left, top = left + radius, top + radius
    x, y = math.max(left, math.min(right, x)), math.max(top, math.min(bottom, y))
    local step = marker.diameter + 2
    local spawn
    -- Revealing a folded quest must never displace the token under the mouse.
    if map.sitePins and (not expanded or expanded[marker.stop.questID]) then
        for _, pin in ipairs(map.sitePins) do
            if type(pin.point) ~= "table" then break end
            if pin.point.questID == marker.stop.questID
                and (pin.siteX - x)^2 + (pin.siteY - y)^2 < (pin:GetWidth()/2 + radius)^2 then
                spawn = pin
                break
            end
        end
    end
    local overlay = addon.MinimapOverlay
    local occupied = markers.tokenSpace or {}
    markers.tokenSpace, occupied.count = occupied, 0
    if visible then overlay.Occupy(occupied, px, py, 18) end
    for i = 1, index - 1 do
        local prior = markers[i]
        if prior.previewX then overlay.Occupy(occupied, prior.previewX, prior.previewY, prior.diameter/2 + 1) end
    end
    -- Share the giver's center only when the pair fits. If displaced,
    -- a QuestLoom sign travels with its number, while a native pin stays put.
    local site = marker.giverSite
    if site and not spawn and site.x >= left and site.x <= right and site.y >= top and site.y <= bottom
        and overlay.HasSpace(site.x, site.y, occupied, radius)
        and overlay.HasSpace(site.x, site.y, markers.givers, radius, site) then
        marker.previewX, marker.previewY = site.x, site.y
        return site.x, site.y, site.native
    end
    local ax, ay
    if visible then
        if spawn then overlay.Occupy(occupied, spawn.siteX, spawn.siteY, spawn:GetWidth()/2 + 2) end
        ax, ay = OnBearing(markers, x, y, radius, left, top, right, bottom, occupied, px, py)
    end
    if not ax then
        if spawn then
            local gap = spawn:GetWidth()/2 + radius + 2
            x = spawn.siteX - gap >= left and spawn.siteX - gap or math.min(right, spawn.siteX + gap)
        end
        ax, ay = overlay.BesideGiver(markers, x, y, radius, left, top, right, bottom, occupied)
    end
    if ax then
        x, y = ax, ay
    else
        for attempt = 0, 4 do
            local offset = math.ceil(attempt / 2) * (attempt % 2 == 1 and step or -step)
            local candidate = y + offset
            if candidate >= top and candidate <= bottom and overlay.HasSpace(x, candidate, occupied, radius)
                and (not markers.givers or overlay.HasSpace(x, candidate, markers.givers, radius)) then
                y = candidate
                break
            end
        end
    end
    marker.previewX, marker.previewY = x, y
    return x, y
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
    if player then rim:SetVertexColor(1, .8, .2)
    elseif unit then rim:SetVertexColor(.3, .87, 1)
    else rim:SetVertexColor(.35, .95, .5) end
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    if unit then addon.PartyProgress.DrawPortrait(pin.icon, unit) end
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

local function UnitMapPoint(map, unit)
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
    return {mapID=id, x=x, y=y}
end

local function PartyPosition(map, unit)
    if map.art.dungeon then return addon.DungeonRun.Position(unit, map.art.dungeon) end
    local point = UnitMapPoint(map, unit)
    if point then return map:Project(point) end
end

local function GuildPoint(map, unit, key, member)
    local dungeon, point = map.guildDungeon
    if unit and dungeon and (map.art.dungeon or map.guildEntrance) then
        local x, y, _, found = addon.DungeonPosition(unit)
        if found then
            if found ~= dungeon then return end
            if map.guildEntrance then return nil, dungeon end
            return {x=x, y=y}
        end
    elseif unit then
        local ok, pos = pcall(UnitMapPoint, map, unit)
        if ok then point = pos end
    end
    if not point and addon.GuildFinder.MapPosition then
        point = addon.GuildFinder.MapPosition(key, member)
        if point then point.shared = true end
    end
    if not dungeon then
        if point and point.dungeon then return end
        return point, map.guildZoneIDs[member.zone]
    end

    local locations = addon.QuestieLocations
    if point then
        if point.dungeon and point.dungeon ~= dungeon then return end
        if map.art.dungeon and point.dungeon == dungeon then
            return {x=point.dungeonX, y=point.dungeonY, shared=point.shared}
        end
        if not map.guildEntrance and not map.art.dungeon and point.mapID == map.art.id then return point end
        if point.dungeon or locations.DungeonForMap(point.mapID, dungeon) then return nil, dungeon end
        return
    end
    if locations.DungeonForName(member.zone) == dungeon then return nil, dungeon end
end

-- The roster normally gives only a localized zone. Keep those names together
-- and distinguish them from guildmates with a readable live unit position.
local function GuildLocations(map)
    local _, members = addon.GuildFinder.GuildRoster()
    local points, zones = {}, {}
    if not members then return points end
    if not map.guildDungeon and not map.guildZoneIDs then
        map.guildZoneIDs = {}
        for _, id in ipairs(addon.GuildManifest.latest.zones) do
            local info = C_Map.GetMapInfo(id)
            if info and info.name then map.guildZoneIDs[info.name] = id end
        end
    end
    for key, member in pairs(members) do
        if member.online and not member.current and member.name then
            local guid = member.identityGUID
            local unit = guid and _G.UnitTokenFromGUID and _G.UnitTokenFromGUID(guid)
            if issecretvalue and issecretvalue(unit) then unit = nil end
            if guid and not unit and addon.GuildWorkspace then unit = addon.GuildWorkspace.VisibleUnit(guid) end
            local pin = map.party and map.party[unit]
            if unit ~= "player" and not (pin and pin:IsShown()) then
                local point, id = GuildPoint(map, unit, key, member)
                if point then
                    point.member, point.unit = member, unit
                    point.names = {member.name}
                    points[#points + 1] = point
                elseif id then
                    if not zones[id] then
                        local label = map.guildDungeon and addon.QuestieLocations.DungeonLabel(id) or member.zone
                        zones[id] = {mapID=id, x=.5, y=.5, zone=label, dungeon=map.guildDungeon, names={}}
                        points[#points + 1] = zones[id]
                    end
                    local names = zones[id].names
                    names[#names + 1] = member.name
                    if not zones[id].member or member.name < zones[id].member.name then
                        zones[id].member, zones[id].unit = member, unit
                    end
                end
            end
        end
    end
    for _, point in ipairs(points) do table.sort(point.names) end
    return points
end

if addon.Profiler then GuildLocations = addon.Profiler.Wrap("Collect guild map locations", GuildLocations) end

local function GuildTooltip(pin)
    local point = pin.point
    GameTooltip:SetOwner(pin, "ANCHOR_LEFT")
    GameTooltip:SetText(point.zone and (point.zone .. (point.dungeon and " · In dungeon" or " · Zone only"))
        or (point.shared and "Shared guildmate location" or "Guildmate location"))
    for i = 1, math.min(20, #point.names) do GameTooltip:AddLine(point.names[i], .55, 1, .6) end
    if #point.names > 20 then GameTooltip:AddLine("+" .. (#point.names - 20) .. " more") end
    GameTooltip:Show()
end

local function GuildPin(map)
    local pin = UnitPin(map, nil, 20)
    pin:SetFrameLevel(map:GetFrameLevel() + 3)
    if pin.EnableMouseMotion then pin:EnableMouseMotion(true) else pin:EnableMouse(true) end
    addon.GuildPortrait.Prepare(pin)
    pin.count = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.count:SetPoint("BOTTOMRIGHT", 3, -3)
    pin.count:SetTextColor(.55, 1, .6)
    local function Clear(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    pin:SetScript("OnEnter", GuildTooltip)
    pin:SetScript("OnLeave", Clear)
    pin:SetScript("OnHide", Clear)
    return pin
end

-- Keep the player fixed. Fan out overlapping party portraits and connect
-- them to their real positions without bringing offscreen units into view.
local offsets = {{32,0}, {-32,0}, {0,32}, {0,-32}, {24,24}, {-24,24}, {24,-24}, {-24,-24}}
local function PlaceUnitPin(map, pin, x, y, occupied)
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

local function RegionTooltip(pin)
    local region = pin.region
    GameTooltip:SetOwner(pin, "ANCHOR_LEFT")
    GameTooltip:SetText(region.name)
    local n = #region.titles
    GameTooltip:AddLine(n .. (n == 1 and " quest in your log" or " quests in your log"), 1, .84, .08)
    for _, title in ipairs(region.titles) do GameTooltip:AddLine(title, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- Dark medallions distinguish totals from the solid gold route numbers.
local function RegionPin(map)
    local pin = CreateFrame("Frame", nil, map)
    pin:SetSize(24, 24)
    pin:SetFrameLevel(map:GetFrameLevel() + 4)
    local function Disc(layer, size, r, g, b)
        local disc = pin:CreateTexture(nil, layer)
        disc:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
        disc:SetSize(size, size)
        disc:SetPoint("CENTER")
        disc:SetVertexColor(r, g, b, 1)
    end
    Disc("BACKGROUND", 24, 1, .78, .15)
    Disc("ARTWORK", 21, .09, .06, .025)
    pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pin.label:SetPoint("CENTER")
    pin.label:SetTextColor(1, .9, .48)
    if pin.EnableMouseMotion then pin:EnableMouseMotion(true) end
    local function Clear(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    pin:SetScript("OnEnter", RegionTooltip)
    pin:SetScript("OnLeave", Clear)
    pin:SetScript("OnHide", Clear)
    return pin
end

local function DrawRegionCounts(map, occupied)
    if not map.questRegions and not map.regionPins then return end
    local pins, used = map.regionPins or {}, 0
    if map.questRegions then
        for _, region in ipairs(map.questRegions) do
            local x, y = map:Project(region)
            if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                used = used + 1
                local pin = pins[used] or RegionPin(map)
                pins[used] = pin
                if pin.region ~= region then
                    pin.region = region
                    pin.label:SetText(tostring(#region.titles))
                    if GameTooltip:IsOwned(pin) then RegionTooltip(pin) end
                end
                pin:SetAlpha(map.regionAlpha)
                PlaceUnitPin(map, pin, x * map:GetWidth(), y * map:GetHeight(), occupied)
            end
        end
    end
    for i = used + 1, #pins do pins[i]:Hide() pins[i].region = nil end
    map.regionPins = pins
end

local function PositionSource(pin, source)
    local approximate = source and source ~= "Shared"
    if approximate and not pin.estimate then
        pin.estimate = pin:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        pin.estimate:SetPoint("BOTTOMRIGHT", 4, -2)
        pin.estimate:SetText("~")
        pin.estimate:SetShadowOffset(1, -1)
    end
    if pin.estimate then pin.estimate:SetShown(approximate == true) end
    pin:SetAlpha(approximate and .76 or 1)
end

local function DrawParty(map)
    local occupied = map.unitOccupancy or {}
    map.unitOccupancy = occupied
    occupied.count = 0
    if map.playerX then
        addon.MinimapOverlay.Occupy(occupied, map.playerX * map:GetWidth(), map.playerY * map:GetHeight(), 16)
    end
    for i = 1, 4 do
        local unit = "party" .. i
        local pin = map.party[unit]
        local ok, x, y, _, source = pcall(PartyPosition, map, unit)
        if ok and Number(x) and Number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            if not pin then
                pin = UnitPin(map, unit, 20)
                map.party[unit] = pin
            end
            if pin.dirty then
                addon.PartyProgress.DrawPortrait(pin.icon, unit)
                pin.dirty = nil
            end
            if map.art.dungeon then PositionSource(pin, source) end
            PlaceUnitPin(map, pin, x * map:GetWidth(), y * map:GetHeight(), occupied)
        elseif pin then
            pin:Hide()
            pin.dirty = true
        end
    end
    DrawRegionCounts(map, occupied)
    return occupied
end

local function DrawGuild(map, occupied)
    if not map.showGuild and not map.guildPins then return end
    local pins, used = map.guildPins or {}, 0
    if map.showGuild then
        local now = GetTime()
        if not map.guildRefresh or now >= map.guildRefresh then
            map.guildPoints, map.guildRefresh = GuildLocations(map), now + 2
        end
        for _, point in ipairs(map.guildPoints) do
            local x, y
            if map.guildDungeon then x, y = point.x, point.y
            else x, y = map:Project(point) end
            if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                used = used + 1
                local pin = pins[used] or GuildPin(map)
                pins[used] = pin
                if pin.point ~= point then
                    addon.GuildPortrait.Set(pin, point.unit, point.member.identityGUID, point.member.classID)
                    pin.point = point
                    pin.count:SetText(point.zone and tostring(#point.names) or "")
                    if GameTooltip:IsOwned(pin) then GuildTooltip(pin) end
                end
                if point.zone and (map.guildDungeon or point.mapID == map.art.id) then
                    -- Inside the zone, avoid implying an exact spot at its center.
                    if pin.line then pin.line:Hide() end
                    pin:SetPoint("CENTER", map.viewport, "TOPLEFT", 15, map.caption and -38 or -15)
                    pin:Show()
                else
                    PlaceUnitPin(map, pin, x * map:GetWidth(), y * map:GetHeight(), occupied)
                end
            end
        end
    end
    for i = used + 1, #pins do pins[i]:Hide() pins[i].point = nil end
    map.guildPins = pins
end

addon.DrawGuildPins = DrawGuild

local function RefreshUnitPortraits(map, event, unit)
    if event == "GROUP_ROSTER_UPDATE" then unit = nil end
    if issecretvalue and issecretvalue(unit) then return end
    if map.player and (not unit or unit == "player") then addon.PartyProgress.DrawPortrait(map.player.icon, "player") end
    for token, pin in pairs(map.party) do
        if not unit or unit == token then pin.dirty = true end
    end
end

-- Convert the cursor through the panned, scaled canvas. The scroll frame
-- clips that canvas, so a drop outside the window must cancel even at zoom.
local function WorldCursor(map)
    local canvas = map:GetParent()
    local left, top, scale = canvas:GetLeft(), canvas:GetTop(), canvas:GetEffectiveScale()
    if not Number(left) or not Number(top) or not Number(scale) or scale <= 0 then return end
    local x, y = GetCursorPosition()
    return (x / scale - left) / canvas:GetWidth(), (top - y / scale) / canvas:GetHeight()
end

local function WorldDrop(map, source)
    local scroll = WorldMapFrame.ScrollContainer
    if scroll and not scroll:IsMouseOver() then return end
    local id = map.art.id
    local x, y = WorldCursor(map)
    if not x or x < 0 or y < 0 or x > 1 or y > 1 or id ~= WorldMapFrame:GetMapID() then return end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    if id == source.mapID or (info and Number(info.mapType) and info.mapType >= 3) then return id, x, y end

    -- On continent/world views, invert the same zone rectangles used to
    -- display the marker. Never store a continent fraction as a zone point.
    local zone = source.mapID
    if C_Map.GetMapInfoAtPosition then
        local ok, child = pcall(C_Map.GetMapInfoAtPosition, id, x, y)
        if ok and child and child.mapType == 3 then zone = child.mapID end
    end
    if not zone then return end
    local left, top = Project(map, {mapID=zone, x=0, y=0})
    local right, bottom = Project(map, {mapID=zone, x=1, y=1})
    if left and right and x >= left and x <= right and y >= top and y <= bottom then
        return zone, (x-left)/(right-left), (y-top)/(bottom-top)
    end
end

local function BindWorldToken(map, token)
    local source, dragged, startMap
    local function Drag()
        local x, y = WorldCursor(map)
        if not x then return end
        token:ClearAllPoints()
        token:SetPoint("CENTER", map:GetParent(), "TOPLEFT", x * map:GetWidth(), -y * map:GetHeight())
    end
    local function Cancel()
        if map.movingToken == token then map.movingToken = nil end
        token:SetScript("OnUpdate", nil)
        source, startMap = nil, nil
    end
    token.cancelDrag = Cancel
    token:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    token:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" and button ~= "RightButton" then return end
        dragged, source, startMap = false, token.stop, map.art.id
    end)
    token:SetScript("OnClick", function(_, button)
        if not dragged and source and addon.Router.SameWaypoint(source, token.stop) then
            source = nil
            if button == "RightButton" then return addon.Tracker.RemoveMapWaypoint(token.stop) end
            if IsControlKeyDown and IsControlKeyDown() and addon.SocialReactions
                and addon.SocialReactions.ToggleNarration(token.stop.manualQuestID or token.stop.questID) then return end
            addon.Tracker.ToggleTokenGlow(map, token)
        end
    end)
    token:SetScript("OnDragStart", function()
        dragged = true
        if not source or not addon.Router.SameWaypoint(source, token.stop) or not addon.Tracker.CanMoveDestination(source) then return end
        map.movingToken = token
        token:SetScript("OnUpdate", Drag)
        Drag()
    end)
    token:SetScript("OnDragStop", function()
        local moving = map.movingToken == token and source
        local id, x, y
        if moving and startMap == map.art.id then id, x, y = WorldDrop(map, moving) end
        Cancel()
        if id then addon.Tracker.MoveDestination(moving, id, x, y) end
        if moving then addon.Tracker.RedrawRouteMap(map) end
    end)
end

-- Blizzard supplies the canvas and terrain. Keep this layer in screen pixels
-- so the header's portrait, spawn and token layout works at any canvas scale.
function addon.CreateWorldRouteLayer(canvas)
    local map = CreateFrame("Frame", nil, canvas)
    map:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
    map:EnableMouse(false)
    map.viewport, map.art, map.rects, map.Project = map, {}, {}, Project
    map.BindToken = BindWorldToken
    map.party = {} -- Blizzard already draws the player and heading on this canvas.
    map:RegisterEvent("UNIT_PORTRAIT_UPDATE")
    map:RegisterEvent("GROUP_ROSTER_UPDATE")
    map:SetScript("OnEvent", RefreshUnitPortraits)
    function map:TrackUnits(x, y)
        self.playerX, self.playerY = x, y
        DrawGuild(self, DrawParty(self))
    end
    return map
end

-- Preserve the outdoor camera while inspecting an instance. Some entrances
-- share the same approach, so allow switching between their two layouts.
local function EntranceDistance(map, guide, x, y)
    local dx, dy = (x-guide.x/100)*map:GetWidth(), (y-guide.y/100)*map:GetHeight()
    local d = dx*dx + dy*dy
    if d <= 48*48 then return d end
end

local function DungeonEntrance(map, cx, cy)
    if not addon.DungeonTiles then return end
    local layer = map.layer
    local x, y = (cx-layer.x)/layer.w, (cy-layer.y)/layer.h
    local nearest, distance
    for key, guide in pairs(addon.DungeonGuides) do
        if guide.mapID == map.art.id and addon.DungeonTiles[key] then
            local d = EntranceDistance(map, guide, x, y)
            if d and (not distance or d < distance or d == distance and key < nearest) then
                nearest, distance = key, d
            end
        end
    end
    return nearest
end

function addon.DrawDungeonRooms(map, zone, z)
    local pool = map.interior
    if pool.zone == zone and pool.level == z and pool.width == map:GetWidth() and pool.height == map:GetHeight() then return end
    pool.zone, pool.level, pool.width, pool.height = zone, z, map:GetWidth(), map:GetHeight()
    local used = 0
    for _, site in ipairs(zone.sites) do
        local c, s = math.cos(math.rad(site[4])), math.sin(math.rad(site[4]))
        local height = z and z-site[3]
        for _, room in ipairs(site[5]) do
            local tile = RoomTile(map, pool, used+1, room[7])
            if tile.interiorFile then
                -- Keep the whole route through the dungeon visible, with
                -- rooms on the player's floor above overlapping levels.
                local here = height and height >= room[3]-4 and height <= room[6]+4
                tile:SetDrawLayer("ARTWORK", here and 6 or 4)
                PlaceRoom(tile, map, zone, site, room, c, s)
                tile:Show()
                used = used+1
            else tile:Hide() end
        end
    end
    for i=used+1,pool.used do pool[i]:Hide() end
    pool.used = used
end

-- Minimap terrain is always centered on the actual player. An estimate
-- or a rotated map would put native party dots in the wrong rooms.
local function OverlayDiameter(map, zone)
    if map.positionHint ~= "Live" or not map.playerX or not C_Minimap or not C_Minimap.GetViewRadius
        or not GetCVar or GetCVar("rotateMinimap") ~= "0" then return end
    local ok, radius = pcall(C_Minimap.GetViewRadius)
    if not ok or not Number(radius) then return end
    local sx, sy = map:GetWidth()/zone.width, map:GetHeight()/zone.height
    local diameter = 2*radius*sx
    if math.abs(sx-sy) <= .01*sx and diameter >= 72 and diameter <= map.viewport:GetWidth()*1.75 then
        return diameter
    end
end

-- Keep the inset controls at UI scale. Only the native renderer's host
-- scales, so the corner buttons work even at the smallest inset size.
local function InsetBounds(owner)
    local view = owner.viewport
    local bottom = owner.grips and owner.grips[1]:IsShown() and 20 or 5
    local w, h = math.max(1,view:GetWidth()-10), math.max(1,view:GetHeight()-bottom-22)
    return w, h, bottom, math.min(w, h, math.max(64,view:GetHeight()*.75))
end

local function LayoutInset(owner, host)
    local w, h, bottom, maximum = InsetBounds(owner)
    local layout = owner.minimapSettings and owner.minimapSettings.headerInset
    if type(layout) ~= "table" then layout = nil end
    local wanted = layout and Number(layout.size) and layout.size or math.min(128,w*.23,h*.4)
    local size = math.min(maximum,math.max(48,wanted))
    local x = layout and Number(layout.x) and math.max(0,math.min(1,layout.x)) or 0
    local y = layout and Number(layout.y) and math.max(0,math.min(1,layout.y)) or 1
    local left, top = 5+x*(w-size), 22+y*(h-size)
    local box = host.box
    if box.left ~= left or box.top ~= top or box.size ~= size then
        box.left, box.top, box.size = left, top, size
        box:SetSize(size,size)
        box:SetPoint("TOPLEFT",owner.viewport,"TOPLEFT",left,-top)
    end
    if host.displaySize ~= size then
        host.displaySize = size
        host:SetScale(size/128)
    end
    host.toggle:SetPoint("BOTTOMLEFT",owner.viewport,"BOTTOMLEFT",5,bottom)
end

local function CreateInset(owner)
    local view = owner.viewport
    local host = CreateFrame("Frame",nil,view)
    host:SetSize(128,128)
    host:SetClipsChildren(true)
    host.folded = false
    local box = CreateFrame("Frame",nil,view)
    host.box = box
    box:SetFrameLevel(owner:GetFrameLevel()+12)
    box:EnableMouse(true)
    box:EnableMouseWheel(true)
    local widest = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    widest:SetPoint("TOP", 0, -4)
    widest:Hide()
    box:SetScript("OnMouseWheel", function(_, delta)
        local zoom = addon.WindowMover.ZoomInset(host, delta)
        if zoom == 0 and not widest:IsShown() then
            widest:SetText("Widest")
            widest:Show()
            C_Timer.After(1.2, function() widest:Hide() end)
        elseif zoom ~= 0 then
            widest:Hide()
        end
    end)
    box:RegisterForDrag("LeftButton")
    local grip = addon.WindowLayout.ResizeGrip(box)
    box.grip = grip
    grip:SetPoint("BOTTOMRIGHT")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnClick",function()
        owner.minimapSettings.headerInset = nil
        LayoutInset(owner,host)
    end)
    local function Begin(control)
        local startX, startY = GetCursorPosition()
        local scale = view:GetEffectiveScale()
        local left, top, size = box.left-5, box.top-22, box.size
        local saved = owner.minimapSettings
        local layout = {size=size}
        local function Update()
            local mx, my = GetCursorPosition()
            local dx, dy = (mx-startX)/scale, (startY-my)/scale
            local w, h, _, limit = InsetBounds(owner)
            local x, y = left, top
            if control == grip then
                local delta = math.abs(dx)>math.abs(dy) and dx or dy
                layout.size = math.min(limit,math.max(48,size+delta))
            else
                x, y = x+dx, y+dy
            end
            -- Save the fraction of travel along each axis so the inset
            -- stays on the same edge when switching header sizes.
            layout.x = math.max(0,math.min(1,x/math.max(1,w-layout.size)))
            layout.y = math.max(0,math.min(1,y/math.max(1,h-layout.size)))
            saved.headerInset = layout
            LayoutInset(owner,host)
        end
        control:SetScript("OnUpdate",Update)
    end
    local function Finish(control)
        local update = control:GetScript("OnUpdate")
        if update then control:SetScript("OnUpdate",nil) update() end
    end
    for _, control in ipairs({box,grip}) do
        control:SetScript("OnDragStart",Begin)
        control:SetScript("OnDragStop",Finish)
        control:SetScript("OnMouseUp",Finish)
        control:SetScript("OnHide",function(self) self:SetScript("OnUpdate",nil) end)
    end
    local toggle = CreateFrame("Button",nil,view)
    host.toggle = toggle
    toggle:SetSize(20,20)
    toggle:SetFrameLevel(box:GetFrameLevel()+2)
    toggle:SetScript("OnClick",function()
        if addon.AurasRestricted() then return end
        host.folded = not host.folded
        owner:RefreshMinimap()
    end)
    function host:UpdateControls(shown)
        box:SetShown(shown and not self.overlay or false)
        toggle:SetShown(shown or (self.folded and self.enabled) or false)
        if self.iconFolded ~= self.folded then
            self.iconFolded = self.folded
            toggle:SetNormalTexture(self.folded and "Interface\\Buttons\\UI-PlusButton-UP"
                or "Interface\\Buttons\\UI-MinusButton-UP")
        end
    end
    return host
end

-- One host belongs to the expanded header across floor changes. The
-- outdoor map can show another zone entirely, so always use an inset there.
local function NearbyView(owner)
    local view, mover = owner.viewport, addon.WindowMover
    if not mover or not mover.HeaderMinimap or not view:IsVisible() or not owner.homeArt then return end
    local map = owner.dungeonView
    local zone = map and map.viewport:IsShown() and map.art and map.art.dungeon
    local active = zone and addon.DungeonRun.Active(zone)
    local diameter = active and OverlayDiameter(map,zone)
    local host = owner.nearby
    if not host then
        owner.minimapSettings = owner.minimapSettings or {}
        host = CreateInset(owner)
        owner.nearby = host
    end
    local overlay = not not diameter
    if host.overlay ~= overlay then
        host.overlay = overlay
        host:ClearAllPoints()
        host:SetPoint("CENTER",diameter and map.player or host.box,"CENTER")
        host:SetFrameLevel(diameter and map:GetFrameLevel() or owner:GetFrameLevel()+9)
    end
    if diameter then
        if host.displaySize ~= diameter then
            host.displaySize = diameter
            host:SetScale(diameter/128)
        end
        local _, _, bottom = InsetBounds(owner)
        host.toggle:SetPoint("BOTTOMLEFT",view,"BOTTOMLEFT",5,bottom)
    else
        LayoutInset(owner,host)
    end
    local shown, enabled = mover.HeaderMinimap(not host.folded and host or nil, not (active or owner.activeDungeon))
    host.enabled = enabled
    host:UpdateControls(shown)
end

local function DrawDungeon(map)
    local zone = map.art.dungeon
    local x, y, z, source = addon.DungeonRun.Position("player", zone)
    map.positionHint = x and (source or "Live") or "Position unavailable"
    if x then
        PositionSource(map.player, source)
        map.player:SetPoint("CENTER", map, "TOPLEFT", x*map:GetWidth(), -y*map:GetHeight())
        map.player:Show()
    else map.player:Hide() end
    map:TrackUnits(x, y)
    addon.DrawDungeonRooms(map, zone, z)
    addon.DungeonRun.DrawFog(map)
    addon.DungeonOverlay.Draw(map)
    if map.viewport:IsVisible() then map.header:RefreshMinimap() end
end

local function BossList(map)
    local killed, count, total, names = addon.DungeonRun.Status(map.art.dungeon)
    if not names then return end
    GameTooltip:SetOwner(map.bossHover, "ANCHOR_LEFT")
    GameTooltip:SetText(("Bosses %d/%d"):format(count, total))
    for _, boss in ipairs(names) do
        if killed[boss.id] then GameTooltip:AddLine(boss.label .. " · Defeated", .5, 1, .5, true)
        else GameTooltip:AddLine(boss.label, .85, .85, .85, true) end
    end
    GameTooltip:Show()
end

local function ShowDungeon(owner, key, recenter)
    local zone = key and addon.DungeonTiles and addon.DungeonTiles[key]
    local map = owner.dungeonView
    if not zone then
        if map then map.viewport:Hide() end
        owner.wheel:Show()
        owner:Show()
        return
    end
    if not map then
        map = addon.CreateRouteMap(owner.viewport, DrawDungeon, owner)
        owner.dungeonView, map.header = map, owner
        map.viewport:SetPoint("CENTER", owner.viewport)
        local background = map:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints(map)
        background:SetColorTexture(.025, .025, .025, 1)
        local banner = CreateFrame("Frame", nil, map.viewport)
        banner:SetFrameLevel(map:GetFrameLevel()+5)
        banner:SetAllPoints(map.viewport)
        map.caption = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        map.caption:SetPoint("TOPLEFT", 6, -6)
        map.caption:SetPoint("TOPRIGHT", -6, -6)
        map.caption:SetJustifyH("LEFT")
        local hover = CreateFrame("Frame", nil, banner)
        map.bossHover = hover
        hover:SetPoint("TOPLEFT", 5, -3)
        hover:SetSize(235, 18)
        if hover.EnableMouseMotion then hover:EnableMouseMotion(true) end
        hover:SetScript("OnEnter", function() BossList(map) end)
        hover:SetScript("OnLeave", function()
            if GameTooltip:IsOwned(hover) then GameTooltip:Hide() end
        end)
        hover:Hide()
        map.RefreshDungeon = DrawDungeon
    end
    local base = owner.homeArt
    map.guildDungeon, map.guildRefresh = key, nil
    local focus = {zoom=1, x=.5, y=.5}
    if recenter then
        local x, y = addon.DungeonRun.Position("player", zone)
        if x then
            -- At 1x the entire floor is clamped into view. Zoom just enough
            -- to center the player without exposing empty space at an edge.
            local edge = math.min(x, y, 1-x, 1-y)
            focus = {zoom=math.min(MAX_ZOOM, math.max(2, .5/math.max(edge,.001))), x=x, y=y}
        end
    end
    if not map.homeArt or map.homeArt.dungeon ~= zone or map.homeArt.w ~= base.w or map.homeArt.h ~= base.h then
        local guide = addon.DungeonGuides[key]
        map.alternate = nil
        for other, entry in pairs(addon.DungeonGuides) do
            if key ~= other and entry.mapID == guide.mapID and entry.x == guide.x and entry.y == guide.y
                and addon.DungeonTiles[other] then map.alternate = other break end
        end
        local label = addon.QuestieLocations.DungeonLabel(key)
        if map.alternate then label = label .. " · Shift-click for " .. addon.QuestieLocations.DungeonLabel(map.alternate) end
        map.captionLabel = label
        map:Fit({dungeon=zone, w=base.w, h=base.h, cols=0, rows=0}, owner.tileScale, focus)
    else
        map:Fit(map.homeArt, owner.tileScale, focus)
    end
    if map.interior.used == 0 and not map.terrain.loaded then
        map.viewport:Hide()
        owner.wheel:Show()
        owner:Show()
        return
    end
    owner.wheel:Hide()
    owner:Hide()
    map.viewport:Show()
end

-- Index rectangles once per continent in camera units. A zone can be
-- nested (e.g. a city), and its parent need not have any art of its own.
local function RegionIndex(map, continent)
    local root = continent.art.id
    local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local ok, children = pcall(C_Map.GetMapChildrenInfo, root, zone, true)
    if not ok or type(children) ~= "table" then return end
    local index, byID = {}, {[root]=continent}
    local function Place(id, depth)
        if byID[id] then return byID[id] end
        if depth >= 4 then return end
        local rect = Parent(map.rects, id)
        if not rect or rect.w >= 1 or rect.h >= 1 then return end
        local base = Place(rect.id, depth + 1)
        if not base then return end
        local layer = {id=id, x=base.x + rect.x * base.w, y=base.y + rect.y * base.h,
            w=rect.w * base.w, h=rect.h * base.h, nested=base ~= continent}
        byID[id] = layer
        -- Keep city rectangles for projection and navigation. The surrounding
        -- zone fades directly into terrain or the playable underground rooms.
        if not surfaceCities[id] and not undergroundCities[id] then index[#index+1] = layer end
        return layer
    end
    for _, info in ipairs(children) do
        if Number(info.mapID) and info.mapID > 0 and (not info.mapType or info.mapType == zone) then
            Place(info.mapID, 0)
        end
    end
    -- Keep the selected area even if the client's child list omits it.
    for _, level in ipairs(map.levels) do
        if level == continent then break end
        local layer = Place(level.art.id, 0)
        if not layer then return end
        layer.art = level.art
    end
    if #index == 0 then return end
    -- Stable order through changes of the active pin canvas. Smaller maps
    -- go over the larger maps they overlap.
    table.sort(index, function(a, b)
        if a.w == b.w then return a.id < b.id end
        return a.w > b.w
    end)
    return index
end

local function Regions(map)
    if not C_Map then return end
    local mosaic = C_Map.GetMapChildrenInfo and map.CreateMaskTexture
    if not map.levels.minimum then
        if not mosaic then return end
        LoadParents(map)
    end
    if map.regionLevels ~= map.levels then
        map.regionLevels, map.continent, map.regions, map.world = map.levels, nil, nil, nil
        map.region = nil
        for i, layer in ipairs(map.levels) do
            local ok, info = pcall(C_Map.GetMapInfo, layer.art.id)
            if ok and info and info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2) then
                map.region = map.levels[i - 1]
                if mosaic and layer.regions == nil then layer.regions = RegionIndex(map, layer) or false end
                map.continent, map.regions, map.world = layer, layer.regions, map.levels[i + 1]
                break
            end
        end
    end
    if map.continent and (map.layer.w <= map.continent.w
        or map.layer == map.world and map.zoom > map.levels.minimum) then return map.regions end
end

-- Measure the outer zone, not a nested city or the canvas selected while
-- panning. Finish within three wheel steps, or sooner at continent scale.
local function WaypointAlpha(map)
    local region = map.region
    if map.regionLevels ~= map.levels or not region then return 1 end
    local size = math.min(region.w, region.h)
    local extent = size * map.zoom
    if extent >= .99999 then return 1 end
    local cutoff = math.max(.55, size / math.min(map.continent.w, map.continent.h))
    if extent <= cutoff then return 0 end
    local t = (extent - cutoff) / (1 - cutoff)
    return t * t * (3 - 2 * t)
end

-- One continuous mask across the whole sheet, including exploration
-- overlays. Never trim individual tile seams, terrain or interactive pins.
local function MaskSheet(frame)
    if not frame.mask then
        frame.mask = frame:CreateMaskTexture()
        frame.mask:SetTexture("Interface\\AddOns\\QuestLoom\\RegionMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        frame.mask:SetAllPoints(frame)
    end
    local function Apply(pool)
        for i = (pool.masked or 0) + 1, #pool do pool[i]:AddMaskTexture(frame.mask) end
        pool.masked = #pool
    end
    Apply(frame.tiles)
    Apply(frame.overlays)
end

-- Reserve one level between the world and the region pool for a continent.
local MAX_SHEETS = 32

-- The header and its dungeon view follow player events. The objective
-- inspector uses the same camera with a fixed zone and its own pin pool.
function addon.CreateRouteMap(summary, drawInspection, dungeonOwner, entrance)
    local view = CreateFrame("Button", nil, summary)
    view:SetClipsChildren(true)
    view:EnableMouse(true)
    view:EnableMouseWheel(true)
    view:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    view:RegisterForDrag("LeftButton")
    local map = CreateFrame("Frame", nil, view)
    if not drawInspection or entrance then map:SetFrameLevel(view:GetFrameLevel() + MAX_SHEETS + 2) end
    -- The guide's outdoor page can display a parent map without
    -- changing floors. Interior pages keep their own coordinate system.
    local function Outdoor()
        return not drawInspection or entrance and map.homeArt.id == entrance.mapID
    end
    map.viewport, map.tiles, map.Project = view, {}, Project
    map.terrain = {used = 0}
    map.interior = {used = 0}
    local detail = CreateFrame("Frame", nil, map)
    detail:SetFrameLevel(map:GetFrameLevel() + 1)
    detail.tiles = {}
    if not drawInspection or dungeonOwner then map.player, map.party = UnitPin(map, "player", 28), {} end

    local lastX, lastY, dragged, dragging, target, delay, returning
    local pressed, source, rightSource, centerOnLoad, backing, useWorldBounds
    local preview, outside, burstStart, burstCount
    local function Stop()
        preview = nil
        burstStart, burstCount = nil, nil
        pressed, source, rightSource, map.movingToken = nil, nil, nil, nil
        view:SetScript("OnUpdate", nil)
        map:SetScript("OnUpdate", nil)
        delay, returning = nil, nil
        dragging, lastX, lastY, target = nil, nil, nil, nil
    end
    local function Position(frame, layer)
        frame:SetPoint("TOPLEFT", view, "TOPLEFT", (layer.x * map.zoom - map.panX) * view:GetWidth(),
            (map.panY - layer.y * map.zoom) * view:GetHeight())
    end
    local function Draw(frame, layer)
        local art = layer.art
        addon.DrawMapTiles(frame, frame.tiles, art, layer.w * map.zoom * view:GetWidth() / art.w,
            layer.h * map.zoom * view:GetHeight() / art.h)
        DrawExploration(frame, layer)
        Position(frame, layer)
    end
    -- Only the live header can pan past the edge of a zone. The surrounding
    -- world grid extends beyond it, with parent art underneath at wider scales.
    local function CameraBounds(layer, zoom, x, y)
        local levels = map.levels
        if map.live and levels == map.homeLevels and (layer == levels[1] or layer ~= levels[#levels])
            and math.min(layer.w, layer.h) * zoom >= .99999 then
            return math.max(layer.x * zoom - .5, math.min((layer.x + layer.w) * zoom - .5, x)),
                math.max(layer.y * zoom - .5, math.min((layer.y + layer.h) * zoom - .5, y))
        end
        return Clamp(layer, zoom, x, y)
    end
    -- Manual panning changes the camera limits only. A visible portrait
    -- still resumes follow once the gesture and its delay have ended.
    local function ViewBounds(layer, zoom, x, y)
        if useWorldBounds then return Clamp(map.levels[#map.levels], zoom, x, y) end
        return CameraBounds(layer, zoom, x, y)
    end
    local function DrawParentEdges()
        if map.terrain.covered then
            if backing then backing:Hide() end
            return
        end
        local layer
        if map.mosaic then
            -- Skip the world underneath when the viewport lies wholly
            -- within the opaque center of the continent mask.
            local c, z, x, y = map.continent, map.zoom, map.panX, map.panY
            if not map.world then
                layer = c
            elseif (c.x + .14 * c.w) * z > x or (c.x + .86 * c.w) * z < x + 1
                or (c.y + .14 * c.h) * z > y or (c.y + .86 * c.h) * z < y + 1 then
                layer = map.world
            end
        elseif map.live and map.levels == map.homeLevels then
            local x, y = Clamp(map.layer, map.zoom, map.panX, map.panY)
            if math.abs(x - map.panX) > .00001 or math.abs(y - map.panY) > .00001 then
                if not map.levels.minimum then LoadParents(map) end
                layer = map.levels[map.layerIndex + 1]
            end
        end
        if not layer then
            if backing then backing:Hide() end
            return
        end
        if not backing then
            backing = CreateFrame("Frame", nil, map)
            backing:SetFrameLevel(view:GetFrameLevel())
            backing.tiles = {}
        end
        if backing.layer ~= layer or backing.zoom ~= map.zoom or backing.scale ~= map.tileScale
            or backing.overlays.source ~= layer.explored then
            Draw(backing, layer)
            backing.layer, backing.zoom, backing.scale = layer, map.zoom, map.tileScale
        else
            Position(backing, layer)
        end
        if backing.wash then backing.wash:Hide() end
        backing:Show()
    end
    local sheets, used = {}, 0
    local function DrawSheet(slot, layer, fade)
        if layer.art == nil then
            local ok, art = pcall(addon.MapArt, layer.id)
            layer.art = ok and art or false
        end
        if not layer.art then return false end
        local frame = sheets[slot]
        if not frame then
            frame = CreateFrame("Frame", nil, map)
            frame:SetFrameLevel(view:GetFrameLevel() + slot + 1)
            frame.tiles = {}
            sheets[slot] = frame
        end
        if frame.layer ~= layer or frame.zoom ~= map.zoom or frame.scale ~= map.tileScale
            or frame.overlays.source ~= layer.explored then
            Draw(frame, layer)
            MaskSheet(frame)
            frame.layer, frame.zoom, frame.scale = layer, map.zoom, map.tileScale
            frame:SetAlpha(fade * fade * (3 - 2 * fade))
        else
            Position(frame, layer)
        end
        frame:Show()
        return true
    end
    -- Start with only the native world art, even when the continent
    -- already spans more than 60% of the viewport at minimum zoom.
    local function DetailFade(layer)
        local size = math.min(layer.w, layer.h)
        local start = math.max(.6, size * (map.levels.minimum or 0))
        return math.min(1, (size * map.zoom - start) / (1 - start))
    end
    local function DrawRegions()
        local count = 0
        local visible = map.mosaic and not map.terrain.covered
        local continentFade = visible and map.world and DetailFade(map.continent)
        if continentFade and continentFade > 0 then DrawSheet(0, map.continent, continentFade)
        elseif sheets[0] then sheets[0]:Hide() end
        if visible then
            local zoom, x, y = map.zoom, map.panX, map.panY
            -- Soften enlarged pixels in gaps between zones. Keep this
            -- wash on the continent even when the world below is culled.
            local base = map.world and sheets[0] or backing
            local wash = .35 * math.min(1, math.max(0, (map.continent.w * zoom - 3) / 3))
            if wash > 0 and not base.wash then
                base.wash = base:CreateTexture(nil, "OVERLAY")
                base.wash:SetAllPoints(base)
                base.wash:SetColorTexture(.52, .54, .48, 1)
                if base.mask then base.wash:AddMaskTexture(base.mask) end
            end
            if base.wash then
                base.wash:SetAlpha(wash)
                base.wash:SetShown(wash > 0)
            end
            -- Leave the overview intact at continent scale. Fade by each
            -- sheet's on-screen size, independent of the active pin canvas.
            local overview = (math.min(map.continent.w, map.continent.h) * zoom - 1) / .6
            for _, layer in ipairs(map.regions) do
                local size = math.min(layer.w, layer.h) * zoom
                local fade = math.min(1, overview, (size - (layer.nested and .6 or .24)) / .4)
                if fade > 0 and layer.x * zoom < x + 1 and layer.y * zoom < y + 1
                    and (layer.x + layer.w) * zoom > x and (layer.y + layer.h) * zoom > y
                    and DrawSheet(count + 1, layer, fade) then
                    count = count + 1
                    if count == MAX_SHEETS then break end
                end
            end
        end
        for i = count + 1, used do sheets[i]:Hide() end
        used = count
    end
    local function Pan(x, y)
        map.panX, map.panY = ViewBounds(map.layer, map.zoom, x, y)
        Position(map, map.layer)
        DrawTerrain(map)
        DrawParentEdges()
        if map.mosaic then DrawRegions() end
        if drawInspection then drawInspection(map) end
        if detail:IsShown() then Position(detail, map.levels[map.layerIndex - 1]) end
    end
    local function CenterTarget()
        if not map.playerX or not map.layer or dragging or target or lastX then return end
        local layer = map.layer
        local x = (layer.x + map.playerX * layer.w) * map.zoom
        local y = (layer.y + map.playerY * layer.h) * map.zoom
        -- Pan and zoom use viewport units. Visibility in the full texture
        -- alone is insufficient when the player has been dragged offscreen.
        if not returning and (x < map.panX or x > map.panX + 1 or y < map.panY or y > map.panY + 1) then return end
        return ViewBounds(layer, map.zoom, x - .5, y - .5)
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
        if preview then return end
        local x, y = CenterTarget()
        if x and (returning or x ~= map.panX or y ~= map.panY) then
            if wait then delay = wait end
            map:SetScript("OnUpdate", Follow)
        end
    end
    function map:TrackUnits(x, y, player)
        self.playerX, self.playerY = x, y
        if centerOnLoad and x then
            centerOnLoad = nil
            local layer = self.layer
            Pan((layer.x + x * layer.w) * self.zoom - .5, (layer.y + y * layer.h) * self.zoom - .5)
        end
        if not dungeonOwner then
            self.aboveUndercity = AboveUndercity(player)
            DrawInterior(self, player)
        end
        local occupied = DrawParty(self)
        if dungeonOwner then self.showGuild = dungeonOwner.showGuild end
        DrawGuild(self, occupied)
        ResumeFollow()
    end
    function map:RefreshGuild()
        self.guildRefresh, self.guildPoints = nil, nil
        DrawGuild(self, self.showGuild and DrawParty(self))
        local dungeon = self.dungeonView
        if dungeon and dungeon.viewport:IsShown() then
            dungeon.guildRefresh = nil
            dungeon:RefreshDungeon()
        end
    end
    -- The pin canvas can change at a gate without bounding the drag there.
    local function LayerIndex(zoom, x, y)
        for i, level in ipairs(map.levels) do
            local px, py = CameraBounds(level, zoom, x, y)
            if i == #map.levels or (math.abs(x - px) < .00001 and math.abs(y - py) < .00001
                and math.min(level.w, level.h) * zoom >= .99999) then return i end
        end
    end
    local function Render(zoom, x, y)
        map.zoom, map.panX, map.panY = zoom, x, y
        local i = LayerIndex(zoom, x, y)
        map.layer, map.art, map.layerIndex = map.levels[i], map.levels[i].art, i
        local child = map.levels[i - 1]
        local index = Outdoor() and Regions(map)
        if not drawInspection then map.waypointAlpha = WaypointAlpha(map) end
        if index then
            if not map.mosaic then
                for _, tile in ipairs(map.tiles) do tile:Hide() end
                for _, tile in ipairs(map.overlays or {}) do tile:Hide() end
                map.tiles.art = nil
                if map.overlays then map.overlays.source = nil end
            end
            map:SetSize(map.layer.w * zoom * view:GetWidth(), map.layer.h * zoom * view:GetHeight())
            Position(map, map.layer)
        else
            Draw(map, map.layer)
        end
        map.mosaic = index and true or false
        DrawTerrain(map)
        DrawParentEdges()
        DrawRegions()
        local alpha = not index and child and DetailFade(child)
        if alpha and alpha > 0 and not (map.live and map.terrain.covered) then
            Draw(detail, child)
            detail:SetAlpha(alpha)
            detail:Show()
        else detail:Hide() end
        if drawInspection then
            if undergroundCities[map.art.id] or map.interior.site then DrawInterior(map) end
            drawInspection(map)
        elseif addon.Tracker.RedrawRouteMap then addon.Tracker.RedrawRouteMap(map) end
    end
    local function RefreshExploration()
        if not map.layer or not view:IsVisible() then return end
        if map.mosaic then DrawRegions() else DrawExploration(map, map.layer) end
        if detail:IsShown() then DrawExploration(detail, map.levels[map.layerIndex - 1]) end
        if backing and backing:IsShown() then DrawExploration(backing, backing.layer) end
    end
    view:SetScript("OnShow", function()
        RefreshExploration()
        if map.RefreshMinimap then map:RefreshMinimap() end
    end)
    view:SetScript("OnEvent", function(_, event, unit)
        if event == "QUEST_LOG_UPDATE" then
            map.dungeonTargetsDirty = true
            return
        end
        if event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" then
            if not view:IsVisible() or not map.layer then return end
            if event == "PLAYER_ALIVE" then
                local ghost = UnitIsGhost and UnitIsGhost("player")
                if (issecretvalue and issecretvalue(ghost)) or not ghost then return end
            end
            -- Death and releasing spirit can put the player outside the viewport.
            -- Allow one return, even if the next valid position arrives later.
            Stop()
            useWorldBounds = nil
            returning = true
            if not map.playerX and map.levels ~= map.homeLevels then
                map.levels = map.homeLevels
                local zoom = math.max(1, math.min(MAX_ZOOM, map.zoom))
                local x, y = Clamp(map.levels[1], zoom, map.panX, map.panY)
                Render(zoom, x, y)
            elseif event == "PLAYER_DEAD" then
                ResumeFollow()
            end
            return
        end
        if event ~= "MAP_EXPLORATION_UPDATED" then
            RefreshUnitPortraits(map, event, unit)
            return
        end
        if not map.levels then return end
        for _, layer in ipairs(map.levels) do layer.explored = nil end
        for _, layer in ipairs(map.homeLevels) do layer.explored = nil end
        if map.regions then
            for _, layer in ipairs(map.regions) do layer.explored = nil end
        end
        RefreshExploration()
    end)
    pcall(view.RegisterEvent, view, "MAP_EXPLORATION_UPDATED")
    if dungeonOwner then pcall(view.RegisterEvent, view, "QUEST_LOG_UPDATE") end
    if not drawInspection or dungeonOwner then
        pcall(view.RegisterEvent, view, "UNIT_PORTRAIT_UPDATE")
        pcall(view.RegisterEvent, view, "GROUP_ROSTER_UPDATE")
        pcall(view.RegisterEvent, view, "PLAYER_DEAD")
        pcall(view.RegisterEvent, view, "PLAYER_ALIVE")
    end
    -- Preview a party ping without moving the player pin, selecting a new
    -- quest area or disturbing the user's zoom once the preview ends.
    function map:FocusWaypoint(point)
        if not view:IsVisible() or not self.layer or dragging or pressed or lastX then return end
        if point.dungeonInstance ~= (self.homeArt.dungeon and self.homeArt.dungeon.instance) then return end
        local levels = self.homeLevels
        if point.mapID ~= self.homeArt.id then
            local ok, art = pcall(addon.MapArt, point.mapID)
            if not ok or not art then return end
            levels = {{art=art, x=0, y=0, w=1, h=1}}
        end
        local prior = preview or {levels=self.levels, zoom=self.zoom, x=self.panX, y=self.panY,
            bounds=useWorldBounds, center=centerOnLoad}
        local zoom = math.max(2, math.min(MAX_ZOOM, self.zoom * math.min(self.layer.w, self.layer.h)))
        Stop()
        preview, centerOnLoad, useWorldBounds = prior, nil, nil
        self.levels = levels
        local x, y = Clamp(levels[1], zoom, point.x * zoom - .5, point.y * zoom - .5)
        Render(zoom, x, y)
        -- Manual interaction cancels the return. A second ping extends the
        -- preview and retains the camera from before the first ping.
        local token = {}
        prior.token = token
        C_Timer.After(4, function()
            if preview ~= prior or prior.token ~= token then return end
            preview, self.levels = nil, prior.levels
            useWorldBounds, centerOnLoad = prior.bounds, prior.center
            Render(prior.zoom, prior.x, prior.y)
        end)
    end
    function map:RecenterAfterHearth(point)
        if not view:IsVisible() or not self.layer then return end
        local zoom = math.max(1, math.min(MAX_ZOOM, self.zoom * math.min(self.layer.w, self.layer.h)))
        local levels = self.homeLevels
        if point.mapID ~= self.homeArt.id then
            -- The landing can arrive before the tracker changes zones, or
            -- while another area is selected. Only move the map camera.
            local ok, art = pcall(addon.MapArt, point.mapID)
            if not ok or not art then return end
            levels = {{art = art, x = 0, y = 0, w = 1, h = 1, hearth = true}}
        end
        Stop()
        useWorldBounds = nil
        if self.layer ~= levels[1] then
            self.levels = levels
            local x, y = Clamp(levels[1], zoom, point.x * zoom - .5, point.y * zoom - .5)
            Render(zoom, x, y)
        end
        returning = true
        self:TrackUnits(point.x, point.y)
    end
    -- Convert the old camera center through world coordinates while waiting
    -- for the first player sample on the new map. All layers use home units.
    local function RegionView(art)
        if not addon.GroundPaths or not map.homeArt then return 1, .5, .5 end
        local from = addon.GroundPaths.ZoneBounds(map.homeArt.id)
        local to = addon.GroundPaths.ZoneBounds(art.id)
        if not from or not to or from.continentID ~= to.continentID then return 1, .5, .5 end
        local west = from.west - (map.panX + .5) * from.width / map.zoom
        local north = from.north - (map.panY + .5) * from.height / map.zoom
        local zoom = math.min(INTERIOR_ZOOM, map.zoom * to.width / from.width)
        return zoom, (to.west - west) / to.width, (to.north - north) / to.height
    end
    function map:Fit(art, scale, focus, live)
        if preview and art == self.homeArt and scale == self.tileScale and not focus then return end
        if preview then
            self.levels, self.zoom, self.panX, self.panY = preview.levels, preview.zoom, preview.x, preview.y
        end
        Stop()
        local wasLive = self.live
        if live ~= nil then self.live = live end
        if self.homeArt ~= art then
            useWorldBounds = nil
            local current = self.levels and self.levels[1]
            if current and current.hearth and current.art.id == art.id then
                current.art, current.hearth = art, nil
            else
                local zoom, x, y = 1, .5, .5
                if live and wasLive then zoom, x, y = RegionView(art) end
                self.playerX, self.playerY = nil, nil
                self.rects = {}
                self.levels = {{art = art, x = 0, y = 0, w = 1, h = 1}}
                if zoom < 1 then LoadParents(self) end
                self.zoom = math.max(zoom, self.levels.minimum or 1)
                self.panX = math.max(0, math.min(1, x)) * self.zoom - .5
                self.panY = math.max(0, math.min(1, y)) * self.zoom - .5
                centerOnLoad = live
            end
            self.homeArt, self.homeLevels = art, self.levels
        end
        self.tileScale = scale
        view:SetSize(art.w * scale, art.h * scale)
        if focus then
            self.zoom = focus.zoom
            self.panX, self.panY = Clamp(self.levels[1], self.zoom, focus.x * self.zoom - .5, focus.y * self.zoom - .5)
        end
        Render(self.zoom, self.panX, self.panY)
    end
    local function Cursor()
        local x, y = GetCursorPosition()
        local scale = view:GetEffectiveScale()
        return (x / scale - view:GetLeft()) / view:GetWidth(), (view:GetTop() - y / scale) / view:GetHeight()
    end
    -- Use the rendered center, including edge clamping and collision offsets.
    function map:CursorToken(includeHitRect)
        if not self.tokenCount or self.tokenCount == 0 then return end
        local x, y = Cursor()
        if x < 0 or y < 0 or x > 1 or y > 1 then return end
        local left, top, width, height = ViewportBounds(self)
        x, y = left + x * width, top + y * height
        for i = self.tokenCount, 1, -1 do
            local token = self.tokens[i]
            if token.previewX and ((x-token.previewX)^2 + (y-token.previewY)^2 <= (token.diameter/2)^2
                or includeHitRect and token:IsMouseOver()) then
                return token
            end
        end
    end
    -- Services and spawn icons accept hover while clicks reach the viewport.
    -- Follow the visible pin's coordinates even on the rim of its hit area.
    local function Hit(pool)
        for i=pool and #pool or 0,1,-1 do
            local pin = pool[i]
            if pin:IsShown() and pin:IsMouseOver() then
                if pin.point then return pin.point end
                if pin.info and not pin.info.atPlayer then return pin.info.station or pin.info, pin.info end
            end
        end
    end
    local function DropPoint()
        local x, y = Cursor()
        if x < 0 or y < 0 or x > 1 or y > 1 then return end
        local cx, cy = (map.panX + x) / map.zoom, (map.panY + y) / map.zoom
        if dungeonOwner then return map.art.dungeon.instance, cx, cy end
        -- Store zone coordinates even when the viewport shows its parent.
        local levels = CursorBranch(map, cx, cy) or map.levels
        for _, level in ipairs(levels) do
            local id = level.art.id
            local u, v = (cx-level.x)/level.w, (cy-level.y)/level.h
            if u >= 0 and u <= 1 and v >= 0 and v <= 1 then
                if source and id == source.mapID then return id, u, v end
                local info = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
                local mapType = info and info.mapType
                if (Number(mapType) and mapType >= 3) or (not mapType and id == map.homeArt.id) then
                    return id, u, v
                end
            end
        end
    end
    local function PlaceWaypoint()
        local services, overlay = map.serviceLayout, map.pinOverlay
        local point, info = Hit(map.sitePins)
        if not point and services then point = Hit(services.recipes) or Hit(services.services) end
        if not point and overlay then
            point, info = Hit(overlay.travel)
            if not point then point, info = Hit(overlay.bind) end
            if not point then point, info = Hit(overlay.treasure) end
        end
        if point and point.mapID and point.x and point.y then
            addon.Tracker.AddMapWaypoint(point.mapID, point.x, point.y, point, info)
        else
            local id, x, y = DropPoint()
            if id then addon.Tracker.AddMapWaypoint(id, x, y) end
        end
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
    local function ReturnToDungeon()
        local key = outside.key
        outside = nil
        map.returnHint:Hide()
        if map.activeDungeon == key and addon.DungeonRun.CurrentKey() == key then
            map:ShowDungeon(key, true)
        end
    end
    local function Zoom(_, delta)
        -- The header and dungeon share a viewport. Forward any wheel event
        -- delivered to the header while its outdoor canvas is hidden.
        if map.dungeonView and map.dungeonView.viewport:IsShown() then
            return map.dungeonView:Zoom(delta)
        end
        if dragging or pressed or delta == 0 then return end
        if outside then outside.last = GetTime() end
        local previous = target and target.zoom or map.zoom
        local zoom = previous * 1.25 ^ delta
        -- Count separate ticks against the full floor. One large delta or
        -- the tail of an in-progress zoom must not leave the dungeon.
        if dungeonOwner and dungeonOwner.activeDungeon then
            if zoom < 1 and previous <= 1 and map.zoom <= 1 then
                local now = GetTime()
                if not burstStart or now-burstStart > .45 then burstStart, burstCount = now, 0 end
                burstCount = burstCount+1
                if burstCount >= 4 then dungeonOwner:ShowDungeon(nil) end
                return
            end
            burstStart, burstCount = nil, nil
            zoom = math.max(1, zoom)
        elseif zoom < 1 and (dungeonOwner or map.entranceGuide and not Outdoor()) and IsInInstance then
            local inside, kind = IsInInstance()
            if inside and (kind == "party" or not kind) then zoom = 1 end
        end
        if dungeonOwner and zoom < 1 then dungeonOwner:ShowDungeon(nil) return end
        if zoom < 1 and Outdoor() and not map.levels.minimum then LoadParents(map) end
        local x, y = Cursor()
        local cx, cy = (map.panX + x) / map.zoom, (map.panY + y) / map.zoom
        if map.entranceGuide and zoom < 1 and previous <= 1 and not Outdoor() then
            map.changeFloor(false)
            return
        end
        if delta > 0 and map.zoom * math.min(map.layer.w, map.layer.h) >= MAX_ZOOM - .00001 then
            if map.entranceGuide and map.art.id == map.entranceGuide.mapID and EntranceDistance(map, map.entranceGuide, cx, cy) then
                map.changeFloor(true)
                return
            elseif not drawInspection then
                local key = DungeonEntrance(map, cx, cy)
                if key then map:ShowDungeon(key) return end
            end
        end
        zoom = math.max(map.levels.minimum or 1, zoom)
        local branch, adjacent
        if delta > 0 and not drawInspection then branch, adjacent = CursorBranch(map, cx, cy) end
        local levels = branch or map.levels
        if adjacent and not map.mosaic then
            -- Only skip the intervening zoom steps on clients that
            -- cannot show neighboring sheets over the continent.
            zoom = math.max(zoom, 1 / math.min(levels[1].w, levels[1].h))
        end
        local level, limited = levels[#levels], false
        for _, layer in ipairs(levels) do
            if cx >= layer.x and cy >= layer.y and cx <= layer.x + layer.w and cy <= layer.y + layer.h then
                local size = math.min(layer.w, layer.h)
                if not limited then
                    local limit = not drawInspection and layer == map.layer
                        and previous * size >= MAX_ZOOM - .00001 and INTERIOR_ZOOM or MAX_ZOOM
                    zoom = math.min(math.max(previous, limit / size), zoom)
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
        map.interior.aimX, map.interior.aimY = x, y
        map:SetScript("OnUpdate", nil)
        delay, returning = 1, nil
        map.levels = levels
        centerOnLoad = nil
        local px, py = ViewBounds(level, zoom, cx * zoom - x, cy * zoom - y)
        target = {zoom = zoom, x = px, y = py, remaining = .16}
        if branch then Render(map.zoom, map.panX, map.panY) end
        view:SetScript("OnUpdate", Animate)
    end
    map.Zoom = Zoom
    view:SetScript("OnMouseWheel", Zoom)
    -- Catch wheel input above pins, models and resize handles. Use the fixed
    -- viewport bounds, never the much larger zoomed canvas. Clicks, drags
    -- and tooltip hovers still go to the controls underneath.
    local wheel = CreateFrame("Frame", nil, view)
    map.wheel = wheel
    wheel:SetAllPoints(view)
    wheel:SetFrameLevel(map:GetFrameLevel() + 8)
    wheel:EnableMouse(false)
    wheel:EnableMouseWheel(true)
    wheel:SetScript("OnMouseWheel", Zoom)
    local function DragPan(x, y)
        if drawInspection then return Pan(x, y) end
        if not map.levels.minimum then LoadParents(map) end
        local levels, zoom = map.levels, map.zoom
        if #levels == 1 then return Pan(x, y) end
        x, y = Clamp(levels[#levels], zoom, x, y)
        if x == map.panX and y == map.panY then return end
        useWorldBounds = true
        local i = LayerIndex(zoom, x, y)
        if i > 1 or levels[i] == map.continent then
            local branch = CursorBranch(map, (x + .5) / zoom, (y + .5) / zoom, i)
            if branch then map.levels = branch end
        end
        -- Reproject pins only on a canvas change. Ordinary motion reuses
        -- the map frames and only updates the visible terrain grid.
        if map.levels ~= levels or i ~= map.layerIndex then Render(zoom, x, y)
        else Pan(x, y) end
    end
    local function Drag()
        if outside then outside.last = GetTime() end
        local x, y = Cursor()
        -- Only a press on terrain owns a pan. A fixed or temporarily
        -- unavailable waypoint still owns the entire gesture.
        if pressed then
            if not map.movingToken then return end
            local left, top, width, height = ViewportBounds(map)
            pressed:ClearAllPoints()
            pressed:SetPoint("CENTER", map, "TOPLEFT", left + x * width, -top - y * height)
            return
        end
        if x == lastX and y == lastY then return end
        DragPan(map.panX + lastX - x, map.panY + lastY - y)
        lastX, lastY = x, y
    end
    local function DragStop()
        if not dragging then return end
        Drag()
        local moving = map.movingToken and source
        local id, x, y
        if moving then id, x, y = DropPoint() end
        Stop()
        if moving then
            if dungeonOwner then
                if id then addon.DungeonOverlay.Move(moving, id, x, y) end
                addon.DungeonOverlay.Draw(map)
            else
                if id then addon.Tracker.MoveDestination(moving, id, x, y) end
                addon.Tracker.RedrawRouteMap(map)
            end
        end
        ResumeFollow(1)
    end
    local function DragStart()
        if not lastX or dragging then return end
        dragged, dragging = true, true
        if source then
            local canMove = dungeonOwner and addon.DungeonOverlay.CanMove or addon.Tracker.CanMoveDestination
            if canMove(source) then map.movingToken = pressed end
        end
        if not pressed then view:SetScript("OnUpdate", Drag) end
        Drag()
    end
    -- A press on a small pin may reach the viewport or miss the native
    -- drag callbacks. Use four UI pixels of motion to distinguish a click.
    local function Moved()
        local x, y = Cursor()
        local dx, dy = (x-lastX)*view:GetWidth(), (y-lastY)*view:GetHeight()
        return dx*dx + dy*dy >= 16
    end
    local function MouseUp(_, button)
        if button ~= "LeftButton" or not lastX then return end
        if pressed and not dragging and Moved() then DragStart() end
        if dragging then
            DragStop()
        elseif pressed then
            view:SetScript("OnUpdate", nil)
            lastX, lastY = nil, nil
            pressed, source = nil, nil
        end
    end
    local function TrackPress()
        if _G.IsMouseButtonDown and _G.IsMouseButtonDown("LeftButton") == false then
            MouseUp(view, "LeftButton")
        elseif dragging then
            Drag()
        elseif Moved() then
            DragStart()
        end
    end
    local function MouseDown(buttonFrame, button)
        if dragging or pressed then return end
        dragged, centerOnLoad = false, nil
        if button == "RightButton" then
            local token = buttonFrame ~= view and buttonFrame or map:CursorToken()
            rightSource = token and token.stop
            return
        end
        if button ~= "LeftButton" then return end
        Stop()
        lastX, lastY = Cursor()
        if not drawInspection or dungeonOwner then
            -- Ctrl modifies clicks for zoom, never the owner of a drag.
            pressed = buttonFrame ~= view and buttonFrame or map:CursorToken(true)
            if pressed then
                source = pressed.stop
                view:SetScript("OnUpdate", TrackPress)
            end
        end
    end
    local function Click(buttonFrame, button)
        if dragging then return end
        local token = buttonFrame ~= view and buttonFrame or pressed or map:CursorToken()
        if pressed then MouseUp(buttonFrame, button) end
        pressed, source = nil, nil
        lastX, lastY = nil, nil
        if not dragged and IsControlKeyDown() then
            if not dungeonOwner and button == "LeftButton" and token and token.stop and addon.SocialReactions
                and addon.SocialReactions.ToggleNarration(token.stop.manualQuestID or token.stop.questID) then return end
            Zoom(view, button == "RightButton" and -1 or 1)
        elseif dungeonOwner then
            if dragged and button == "LeftButton" then return end
            if button == "RightButton" then
                if token and token.stop then
                    if rightSource == token.stop then addon.DungeonOverlay.Remove(token.stop) end
                    addon.DungeonOverlay.Draw(map)
                elseif not rightSource then dungeonOwner:ShowDungeon(nil) end
                rightSource = nil
            elseif map.alternate and _G.IsShiftKeyDown and _G.IsShiftKeyDown() then
                dungeonOwner:ShowDungeon(map.alternate)
            elseif not token then
                local id, x, y = DropPoint()
                if id then addon.DungeonOverlay.Place(map, id, x, y, Hit(map.sitePins)) end
            end
        elseif button == "RightButton" and token and token.stop and not drawInspection then
            -- A route refresh can reuse this button between press and release.
            if rightSource and addon.Router.SameWaypoint(rightSource, token.stop) then
                addon.Tracker.RemoveMapWaypoint(token.stop)
            end
            rightSource = nil
        elseif button == "RightButton" then
            if outside then ReturnToDungeon() return end
            Stop()
            centerOnLoad, useWorldBounds = nil, nil
            map.levels = map.homeLevels
            Render(1, 0, 0)
        elseif not dragged and token and button == "LeftButton" then
            addon.Tracker.ToggleTokenGlow(map, token)
        elseif not dragged and not token and button == "LeftButton" then
            local owner = dungeonOwner or map
            local group = map.pickSite and Hit(map.sitePins)
            if group then map.pickSite(group)
            elseif owner.toggleSize then owner.toggleSize()
            elseif not drawInspection then PlaceWaypoint()
            elseif map.art.id and _G.OpenWorldMap then _G.OpenWorldMap(map.art.id) end
        end
    end
    -- Bind directly to the numbered buttons. A hoverable child can consume
    -- a click before it reaches the viewport, even when the cursor is still.
    local function Bind(button)
        button:SetScript("OnMouseDown", MouseDown)
        button:SetScript("OnMouseUp", MouseUp)
        button:SetScript("OnDragStart", DragStart)
        button:SetScript("OnDragStop", DragStop)
        button:SetScript("OnClick", Click)
    end
    function map.BindToken(_, token)
        token:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        token.cancelDrag = function()
            if pressed == token then
                dragged = true
                Stop()
            end
        end
        Bind(token)
    end
    if not drawInspection then
        map.RefreshMinimap = NearbyView
        function map:ShowDungeon(key, recenter)
            Stop()
            outside = nil
            if self.returnHint then self.returnHint:Hide() end
            ShowDungeon(self, key, recenter)
            self:RefreshMinimap()
            if not key and self.activeDungeon then
                local peek = {key=self.activeDungeon, last=GetTime()}
                outside = peek
                if not self.returnHint then
                    local hint = CreateFrame("Frame", nil, view)
                    self.returnHint = hint
                    hint:SetAllPoints(view)
                    hint:SetFrameLevel(self:GetFrameLevel()+6)
                    hint.label = hint:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    hint.label:SetPoint("TOPLEFT", 6, -6)
                    hint.label:SetShadowOffset(1,-1)
                end
                self.returnHint.label:SetText("Right-click to return to " .. addon.QuestieLocations.DungeonLabel(peek.key))
                self.returnHint:Show()
                self.levels, useWorldBounds, centerOnLoad = self.homeLevels, nil, nil
                Render(1, 0, 0)
                local function CheckReturn()
                    if outside ~= peek then return end
                    local left = 5 - (GetTime()-peek.last)
                    if left > 0 then C_Timer.After(left, CheckReturn)
                    elseif dragging or lastX then C_Timer.After(.25, CheckReturn)
                    else ReturnToDungeon() end
                end
                C_Timer.After(5, CheckReturn)
            end
        end
    end
    Bind(view)
    view:SetScript("OnHide", function()
        Stop()
        if map.nearby then addon.WindowMover.HeaderMinimap(nil) end
    end)
    return map
end

local function InspectionTarget(map)
    local marker = CreateFrame("Frame", nil, map)
    marker:SetFrameLevel(map:GetFrameLevel() + 2)
    marker:EnableMouse(false)
    -- Open corners leave the creature and its cluster count readable.
    for _, corner in ipairs({"TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT"}) do
        local x = corner:find("LEFT") and -1 or 1
        local y = corner:find("TOP") and 1 or -1
        for _, horizontal in ipairs({true, false}) do
            local shadow = marker:CreateTexture(nil, "BACKGROUND")
            shadow:SetColorTexture(.12, .06, 0, .95)
            shadow:SetSize(horizontal and 10 or 4, horizontal and 4 or 10)
            shadow:SetPoint(corner, marker, corner, x, y)
            local bar = marker:CreateTexture(nil, "ARTWORK")
            bar:SetColorTexture(1, .83, .16, 1)
            bar:SetSize(horizontal and 8 or 2, horizontal and 2 or 8)
            bar:SetPoint(corner)
        end
    end
    return marker
end

local function SitePosition(point)
    return point.x, point.y
end

local function DrawInspection(map)
    addon.DrawTrackerSites(map, map.sites, SitePosition, map.iconSize, map.opacity)
    local marker, target = map.targetPin, map.target
    if target then
        marker:SetSize(map.iconSize + 12, map.iconSize + 12)
        marker:SetPoint("CENTER", map, "TOPLEFT", target.x * map:GetWidth(), -target.y * map:GetHeight())
    end
    marker:SetShown(target ~= nil)
end

function addon.LayoutInspectorMap(frame, info, size, opacity)
    local map, target, sites = frame.questMap, info.mapTarget, info.sites
    local anchor = target or (sites and sites[1])
    local art = map and map.homeArt
    if not anchor then
        art = nil
    elseif not art or art.id ~= anchor.mapID then
        local ok, result = pcall(addon.MapArt, anchor.mapID)
        art = ok and result
    end
    if not art then
        if map then
            map.viewport:Hide()
            map.caption:Hide()
            addon.DrawTrackerSites(map, nil)
        end
        return 0
    end
    if not map then
        map = addon.CreateRouteMap(frame, DrawInspection)
        frame.questMap = map
        map.viewport:SetPoint("TOP", frame.status, "BOTTOM", 0, -9)
        map.targetPin = InspectionTarget(map)
        map.caption = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        map.caption:SetPoint("TOP", map.viewport, "BOTTOM", 0, -5)
    end
    local maxHeight = math.max(76, frame:GetHeight() - (info.zones and 284 or 254))
    local scale = math.min((frame:GetWidth() - 30) / art.w, maxHeight / art.h)
    local focus
    if map.questID ~= frame.questID or map.homeArt ~= art or not map.viewport:IsShown()
        or map.prefer ~= info.prefer or map.kind ~= (target and target.kind) then
        local left, right, top, bottom = anchor.x, anchor.x, anchor.y, anchor.y
        for _, point in ipairs(sites or {}) do
            left, right = math.min(left, point.x), math.max(right, point.x)
            top, bottom = math.min(top, point.y), math.max(bottom, point.y)
        end
        focus = {x=(left+right)/2, y=(top+bottom)/2, zoom=math.max(1, .8 / math.max(.14, right-left, bottom-top))}
    end
    map.questID, map.prefer, map.kind = frame.questID, info.prefer, target and target.kind
    map.target, map.sites, map.iconSize, map.opacity = target, sites, size, opacity
    if focus or map.tileScale ~= scale then map:Fit(art, scale, focus) else DrawInspection(map) end
    local count = 0
    for _, point in ipairs(sites or {}) do if point.recorded then count = count + 1 end end
    local caption = count > 0 and (count .. (count == 1 and " recorded location" or " recorded locations")) or ""
    if target then
        caption = "|cffffd342[ ] Route target|r" .. (count > 0 and "   ·   " .. caption or "")
    end
    map.caption:SetText(caption ~= "" and caption or "Quest location")
    map.caption:Show()
    map.viewport:Show()
    return art.h * scale + 21
end
