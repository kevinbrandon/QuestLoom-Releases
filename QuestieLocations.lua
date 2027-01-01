local _, addon = ...
local QuestLoomRouter = addon.Router
local availability = addon.LootAvailability
local Locations = {}
addon.QuestieLocations = Locations

local provider, areaMaps, dungeons
local startsByMap, priorSteps, observedGivers, successors = {}, {}, {}, {}
local watchedPickupItems = {}
local indexing, indexed, dungeonStarts = nil, false, {}
local EMPTY = {}
local START_FIELDS = { "startedBy", "nextQuestInChain", "preQuestSingle", "preQuestGroup", "zoneOrSort" }
local PLAYER_REQUIREMENTS = { "requiredLevel", "requiredMaxLevel", "requiredRaces", "requiredClasses", "questLevel" }
local SPECIAL_REQUIREMENTS = { "requiredSkill", "requiredMinRep", "requiredMaxRep",
    "requiredSpell", "requiredSpecialization", "requiredRanks", "parentQuest" }
local CHAIN_REQUIREMENTS = { "preQuestSingle", "preQuestGroup", "exclusiveTo", "availableStartingWith",
    "availableUntilCompleted", "disabledByQuest", "breadcrumbForQuestId" }
local PREREQUISITE_FIELDS = { "preQuestSingle", "preQuestGroup" }
local prerequisiteCache = { {}, {} }
local MAX_SUGGESTED_LEVEL_GAP = 4
local LIVE_OFFER_ONLY = {
    -- The New Horde is a starter quest. Eitrigg's Orgrimmar spawn produces a false pickup.
    [787] = true,
    -- The library milestone records omit the number of books already handed in.
    [78150] = true, [79536] = true, [82208] = true, [84394] = true,
}
-- Each capital has its own quest IDs for the same cloth donations.
local SKIP_SUGGESTION = {
    ["a donation of wool"] = true, ["donation of wool"] = true,
    ["a donation of silk"] = true, ["donation of silk"] = true,
}

-- QuestieDB exposes these support tables as Lua text. Compile only the table
-- format and run it without access to WoW or other addon globals.
local function ReadSupportTable(source)
    if type(source) ~= "string" or not source:match("^%s*return%s*{") or not (loadstring and setfenv) then return end
    local chunk = loadstring(source, "QuestLoom QuestieDB support table")
    if not chunk or not pcall(setfenv, chunk, {}) then return end
    local ok, value = pcall(chunk)
    if ok and type(value) == "table" then return value end
end

local function LoadProvider()
    if provider then return true end
    local db, maps, instances = LibQuestieDB
    if db and db.RequireContract and db.RequireContract(4) and db.flavor and db.flavor.name == "Forever" then
        local zones = db.Support.Get("ZoneDB")
        maps = ReadSupportTable(zones and zones.private and zones.private.areaIdToUiMapId)
        if maps then instances = zones.private.dungeons end
    end
    if not maps then db, maps = nil, {} end
    if addon.ForeverProvider then
        addon.DropRates.LoadDatabase()
        provider, areaMaps, dungeons = addon.ForeverProvider.Build(db, maps, instances)
        if provider then
            Locations.Source = db and "ForeverDB + QuestieDB" or "ForeverDB"
            return true
        end
    end
    if not db then return false end
    provider, areaMaps, dungeons = db, maps, instances or EMPTY
    return true
end

function Locations.HasProvider()
    return provider ~= nil
end

function Locations.Provider()
    if LoadProvider() then return provider end
end

-- Keep the picker to five-player dungeons. The provider's wider dungeon
-- table also contains raids, battlegrounds and maps from later expansions.
Locations.DungeonGroups = {
    { name = "Classic dungeons", entries = {
        { "Blackfathom Deeps", {719,10020,10021} },
        { "Blackrock Depths", {1584,1585} },
        { "Blackrock Spire", {1583,17804,10003,10004,10005,10006,10007},
            { "Lower Blackrock Spire", "Upper Blackrock Spire" } },
        { "The Deadmines", {1581,10029}, { "Deadmines" } },
        { "Dire Maul", {2557,2577,10022,10023,10024,10025,10026,10027},
            { "Dire Maul East", "Dire Maul North", "Dire Maul West" } },
        { "Gnomeregan", {721,133,10030,10031,10032} },
        { "Maraudon", {2100,10000} },
        { "Ragefire Chasm", {2437} },
        { "Razorfen Downs", {722} },
        { "Razorfen Kraul", {491,1717} },
        { "Scarlet Monastery", {796,6109,6386,10008,10009,10010},
            { "Scarlet Monastery Graveyard", "Scarlet Monastery Library",
                "Scarlet Monastery Armory", "Scarlet Monastery Cathedral" } },
        { "Scholomance", {2057,10011,10012,10013} },
        { "Shadowfang Keep", {209,10014,10015,10016,10017,10018,10019} },
        { "The Stockade", {717}, { "The Stockades", "Stockade", "Stockades", "Stormwind Stockade" } },
        { "Stratholme", {2017,10001} },
        { "Sunken Temple", {1477,1417}, { "The Temple of Atal'Hakkar", "Temple of Atal'Hakkar" } },
        { "Uldaman", {1337,1517,10033} },
        { "Wailing Caverns", {718} },
        { "Zul'Farrak", {1176,978} },
    } },
    { name = "Forever dungeons", entries = {
        { "Alcaz Prison", {16620} },
        { "Blackmaw Hold", {16554} },
        { "City of Dalaran", {16544,16558,16559,16560,16562}, { "Dalaran" } },
        { "The Drowned City", {16550}, { "Drowned City" } },
        { "Excavation Site: Wetlands", {16732,16877,16878,16879,16880}, { "Excavation Site" } },
        { "Hall of Thanes", {16919}, { "The Hall of Thanes" } },
        { "Krol'dok Stronghold", {16842,17780} },
        { "Ruins of Lordaeron", {16611,16612,16614,16615,16617}, { "The Ruins of Lordaeron" } },
        { "Shaper's Terrace", {16667,16985}, { "The Shaper's Terrace" } },
    } },
}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

function Locations.QuestLevel(id)
    if LoadProvider() and provider.Quest.questLevel then return provider.Quest.questLevel(id) end
end

local function NameKey(name)
    if not Readable(name) or type(name) ~= "string" then return end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return name:lower():gsub("^the%s+", ""):gsub("’", ""):gsub("[%s%p]", "")
end

local dungeonNames, dungeonLabels, dungeonAreas = {}, {}, {}
for _, group in ipairs(Locations.DungeonGroups) do
    for _, row in ipairs(group.entries) do
        local key = NameKey(row[1])
        row.key, dungeonLabels[key], dungeonNames[key] = key, row[1], key
        for _, alias in ipairs(row[3] or EMPTY) do dungeonNames[NameKey(alias)] = key end
        for _, area in ipairs(row[2] or EMPTY) do dungeonAreas[area] = key end
    end
end

function Locations.DungeonLabel(key)
    if type(key) ~= "string" then return end
    return dungeonLabels[key] or key:match("^instance:(.+)$")
end

function Locations.CurrentDungeon()
    if not GetInstanceInfo then return end
    local name, kind, _, _, _, _, _, instance = GetInstanceInfo()
    -- Instance info and the party flag can settle on different frames at a portal.
    if not Readable(kind) or kind ~= "party" then
        if not IsInInstance then return end
        local inside, category = IsInInstance()
        if not Readable(inside) or not inside or not Readable(category) or category ~= "party" then return end
    end
    if Readable(instance) and addon.DungeonByInstance then
        local key = addon.DungeonByInstance(instance)
        if key then return key end
    end
    local key = dungeonNames[NameKey(name)]
        or (_G.GetRealZoneText and dungeonNames[NameKey(_G.GetRealZoneText())])
        or (_G.GetMinimapZoneText and dungeonNames[NameKey(_G.GetMinimapZoneText())])
    if key then return key end
    if Readable(name) and type(name) == "string" and name ~= "" then
        return "instance:" .. name
    end
    if addon.DungeonRun then return addon.DungeonRun.CurrentKey() end
end

local function NameMatchesDungeon(name, key)
    local normalized = NameKey(name)
    if not normalized then return false end
    return dungeonNames[normalized] == key
        or (key:match("^instance:") and normalized == NameKey(Locations.DungeonLabel(key)))
end

local function MapDungeon(mapID, focus)
    if not (C_Map and C_Map.GetMapInfo) then return end
    local fallback
    for _ = 1, 4 do
        if not Readable(mapID) or type(mapID) ~= "number" or mapID <= 0 then break end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if not ok or not Readable(info) or type(info) ~= "table" then break end
        if focus then
            if NameMatchesDungeon(info.name, focus) then return focus end
        else
            local key = dungeonNames[NameKey(info.name)]
            if key then return key end
            if not fallback and Enum and Enum.UIMapType and Enum.UIMapType.Dungeon
                and Readable(info.mapType) and info.mapType == Enum.UIMapType.Dungeon and NameKey(info.name) then
                fallback = "instance:" .. info.name
            end
        end
        if not Readable(info.parentMapID) or info.parentMapID == mapID then break end
        mapID = info.parentMapID
    end
    return fallback
end

Locations.DungeonForMap = MapDungeon
function Locations.DungeonForName(name)
    return dungeonNames[NameKey(name)]
end

-- Use only native dungeon maps. Provider area IDs and synthetic floors
-- cannot be passed to the Forever map canvas.
function Locations.DungeonMaps(key)
    local result, seen = {}, {}
    local function Add(id)
        if Readable(id) and id and not seen[id] and MapDungeon(id, key) then
            seen[id] = true
            result[#result + 1] = id
        end
    end
    if C_Map and C_Map.GetMapChildrenInfo and Enum and Enum.UIMapType and Enum.UIMapType.Dungeon then
        local ok, maps = pcall(C_Map.GetMapChildrenInfo, 947, Enum.UIMapType.Dungeon, true)
        for _, info in ipairs(ok and maps or EMPTY) do Add(info.mapID) end
    end
    if C_Map and C_Map.GetBestMapForUnit and Locations.CurrentDungeon() == key then
        Add(C_Map.GetBestMapForUnit("player"))
    end
    return result
end

local function NativeQuestMap(getter, id)
    if not getter then return end
    local ok, map = pcall(getter, id)
    if not ok or not Readable(map) then return end
    if type(map) == "table" then
        if not Readable(map.uiMapID) then return end
        map = map.uiMapID or map.mapID
    end
    if Readable(map) and type(map) == "number" and map > 0 then return map end
end

function Locations.MatchesDungeon(key, id, header, mapHint)
    if not key then return true end
    if LoadProvider() and provider.Quest.zoneOrSort then
        local category = provider.Quest.zoneOrSort(id)
        local known = dungeonAreas[category]
        if known and dungeonLabels[key] then return known == key end
    end
    if NameMatchesDungeon(header, key) or MapDungeon(mapHint, key) then return true end
    local log = C_QuestLog or EMPTY
    return (MapDungeon(NativeQuestMap(log.GetQuestUiMapID, id), key)
        or MapDungeon(NativeQuestMap(log.GetNextWaypoint, id), key)) ~= nil
end

-- A micro map belongs to its enclosing zone. An instance has its own sharing filter.
function Locations.RegionMap(mapID)
    if not (C_Map and C_Map.GetMapInfo and Enum and Enum.UIMapType) then return end
    for _ = 1, 6 do
        if not Readable(mapID) or type(mapID) ~= "number" or mapID <= 0 then return end
        local info = C_Map.GetMapInfo(mapID)
        if not Readable(info) or not info or not Readable(info.mapType) or type(info.mapType) ~= "number" then return end
        if info.mapType == Enum.UIMapType.Zone then
            if Readable(info.name) and type(info.name) == "string" and info.name ~= "" then return mapID, info.name end
            return
        end
        if info.mapType ~= Enum.UIMapType.Micro and info.mapType ~= Enum.UIMapType.Orphan then return end
        mapID = info.parentMapID
    end
end

-- The Barrens rectangle also covers parts of Stonetalon. A marker can
-- therefore be expressed in local coordinates while lying in another zone.
-- Resolve the continent rectangle once per pass, independent of map zoom.
function Locations.RegionFilter(region)
    local locate = C_Map.GetMapInfoAtPosition
    local rect
    if locate and addon.MapParentRect then
        local ok, bounds = pcall(addon.MapParentRect, region)
        if ok then rect = bounds end
    end
    local parents = { [region] = region }
    return function(point)
        local map = point.mapID
        if not Readable(map) or type(map) ~= "number" then return false end
        local x, y = point.x, point.y
        if not Readable(x) or not Readable(y) or type(x) ~= "number" or type(y) ~= "number" then return false end
        if rect and map == region then
            map, x, y = rect.id, rect.x + x * rect.w, rect.y + y * rect.h
        elseif map ~= region and not (rect and map == rect.id) then
            if parents[map] == nil then parents[map] = Locations.RegionMap(map) or false end
            return parents[map] == region
        end
        if locate then
            local ok, info = pcall(locate, map, x, y)
            if ok and Readable(info) and type(info) == "table" and Readable(info.mapID) and type(info.mapID) == "number" then
                local id = info.mapID
                if parents[id] == nil then parents[id] = Locations.RegionMap(id) or false end
                if parents[id] then return parents[id] == region end
            end
        end
        return point.mapID == region
    end
end

local zonesByHeader
local function HeaderRegion(header)
    if not Readable(header) or type(header) ~= "string" or not (C_Map and C_Map.GetMapChildrenInfo) then return end
    if not zonesByHeader and Enum and Enum.UIMapType then
        local world = C_Map.GetFallbackWorldMapID and C_Map.GetFallbackWorldMapID() or 947 -- Azeroth
        local zones = C_Map.GetMapChildrenInfo(world, Enum.UIMapType.Zone, true)
        if Readable(zones) and type(zones) == "table" and #zones > 0 then
            zonesByHeader = {}
            for _, zone in ipairs(zones) do
                if Readable(zone) and Readable(zone.name) and type(zone.name) == "string"
                    and Readable(zone.mapID) and type(zone.mapID) == "number" then
                    local previous = zonesByHeader[zone.name]
                    -- A duplicated localized name needs a quest-specific map to disambiguate it.
                    if previous == nil or previous == zone.mapID then zonesByHeader[zone.name] = zone.mapID
                    else zonesByHeader[zone.name] = false end
                end
            end
        end
    end
    return zonesByHeader and zonesByHeader[header]
end

local function QuestArea(id)
    if LoadProvider() and provider.Quest.zoneOrSort then
        local area = provider.Quest.zoneOrSort(id)
        if Readable(area) then return area end
    end
end

local function RegionForArea(area)
    return Locations.RegionMap(areaMaps and areaMaps[area])
end

function Locations.QuestRegionMap(id, header)
    local area = QuestArea(id)
    if dungeonAreas[area] or (dungeons and dungeons[area]) then return end
    local region, name = RegionForArea(area)
    if region then return region, name end
    if dungeonNames[NameKey(header)] then return end
    region, name = Locations.RegionMap(HeaderRegion(header))
    if region then return region, name end
    local log = C_QuestLog or EMPTY
    region, name = Locations.RegionMap(NativeQuestMap(log.GetQuestUiMapID, id))
    if region then return region, name end
    return Locations.RegionMap(NativeQuestMap(log.GetNextWaypoint, id))
end

local function LocationForMap(mapID, cache)
    if not Readable(mapID) or type(mapID) ~= "number" or mapID <= 0 then return end
    -- Only keep native map results for one draw. A map that isn't loaded
    -- yet must be retried on the next update.
    if cache and cache[mapID] then
        local entry = cache[mapID]
        return entry[1], entry[2]
    end
    local dungeon = MapDungeon(mapID)
    local key, name
    if dungeon then key, name = dungeon, Locations.DungeonLabel(dungeon)
    else key, name = Locations.RegionMap(mapID) end
    if cache then cache[mapID] = key and {key, name} or EMPTY end
    return key, name
end

local DatabaseDestination

-- Local quest markers can exist without a next waypoint. Read the viewed
-- map while browsing and the player's region when closed, without switching
-- the shared POI context.
function Locations.ViewedQuestMaps(currentArea)
    local frame, log = WorldMapFrame, C_QuestLog
    local mapID = currentArea
    if frame and frame.IsShown and frame:IsShown() then
        mapID = frame.GetMapID and frame:GetMapID()
    end
    if not log or not log.GetQuestsOnMap or not Readable(mapID) or type(mapID) ~= "number" then return EMPTY end
    local loaded = log.GetMapForQuestPOIs and log.GetMapForQuestPOIs()
    if not Readable(loaded) or (loaded and loaded ~= mapID) then return EMPTY end
    local ok, rows = pcall(log.GetQuestsOnMap, mapID)
    if not ok or not Readable(rows) or type(rows) ~= "table" then return EMPTY end
    local maps = {}
    for _, row in ipairs(rows) do
        local id, start, destination = row.questID, row.isQuestStart, row.mapID
        if Readable(id) and type(id) == "number" and id > 0 and Readable(start) and not start then
            if not Readable(destination) or type(destination) ~= "number" or destination <= 0 then destination = mapID end
            local previous = maps[id]
            if previous == nil or previous == destination then maps[id] = destination else maps[id] = false end
        end
    end
    return maps, mapID
end

-- Group by the next stop. Quest categories describe the chain and can point
-- to a different region or dungeon than the current objective or hand-in.
function Locations.QuestListLocation(id, header, mapHint, focus, spawnCache, viewedMap)
    local location, name = LocationForMap(mapHint, spawnCache)
    if location then return location, name end
    local log = C_QuestLog or EMPTY
    location, name = LocationForMap(NativeQuestMap(log.GetNextWaypoint, id), spawnCache)
    if location then return location, name end

    location, name = LocationForMap(viewedMap, spawnCache)
    if location then return location, name end

    location, name = DatabaseDestination(id, spawnCache)
    if location then return location, name end

    local area = QuestArea(id)
    local dungeon = dungeonAreas[area] or dungeonNames[NameKey(header)]
    if not dungeon and focus and NameMatchesDungeon(header, focus) then dungeon = focus end
    if dungeon then return dungeon, Locations.DungeonLabel(dungeon) end
    local instanceArea = dungeons and dungeons[area]
    if not instanceArea then
        location, name = RegionForArea(area)
        if location then return location, name end
        location, name = Locations.RegionMap(HeaderRegion(header))
        if location then return location, name end
    end
    local questMap = NativeQuestMap(log.GetQuestUiMapID, id)
    if instanceArea then
        dungeon = MapDungeon(questMap)
        if dungeon then return dungeon, Locations.DungeonLabel(dungeon) end
    else
        return LocationForMap(questMap, spawnCache)
    end
end

-- QuestieDB's Forever data also contains the Season of Discovery city
-- supply officers. The camps have distinct NPC IDs and inventories, even
-- where the names match (e.g. Gishah 256384 and alchemist Durelle 248196).
local legacySupplyOfficers = {
    [214070] = true, [214096] = true, [214098] = true, -- Horde
    [213077] = true, [214099] = true, [214101] = true, -- Alliance
}

local function ReadEntityLocations(entity, kind, id, key, filterMap, mapsOnly, treasure)
    local points = {}
    if kind == 1 and legacySupplyOfficers[id] then return points end
    local spawns
    if treasure and entity.treasureSpawns then
        spawns = entity.treasureSpawns(id, filterMap)
    else
        spawns = entity.spawns(id)
    end
    local faction = kind == 1 and entity.friendlyToFaction and entity.friendlyToFaction(id)
    if mapsOnly then points.faction = faction end
    for areaID, spawnsInArea in pairs(spawns or EMPTY) do
        local mapID = areaMaps[areaID]
        if mapID and mapID > 0 and (not filterMap or mapID == filterMap) then
            for _, spawn in ipairs(spawnsInArea) do
                local x, y, phase = spawn[1], spawn[2], spawn[3]
                if (not phase or phase == 0) and type(x) == "number" and type(y) == "number"
                    and x >= 0 and x <= 100 and y >= 0 and y <= 100 and (x ~= 0 or y ~= 0) then
                    if mapsOnly then
                        points[#points + 1] = mapID
                        break
                    end
                    points[#points + 1] = { mapID = mapID, x = x / 100, y = y / 100,
                        giver = key, faction = faction, npcID = kind == 1 and id or nil }
                end
            end
        end
    end
    return points
end

-- Resource objects can occur in many zones. Use the same area conversion
-- and phase checks as quest objectives, without scanning all world objects.
function Locations.GatheringSpawns(mapID, objectID, treasure)
    if not LoadProvider() then return EMPTY end
    local objects = provider.Object
    if not (objects and objects.spawns and objects.name) then return EMPTY end
    local name = objects.name(objectID)
    if type(name) ~= "string" or name == "" then return EMPTY end
    return ReadEntityLocations(objects, 2, objectID, nil, mapID, false, treasure), name
end

function Locations.TrackedCreatureSpawns(mapID, npcID)
    if not LoadProvider() or not provider.Npc or not provider.Npc.spawns then return EMPTY end
    return ReadEntityLocations(provider.Npc, 1, npcID, nil, mapID)
end

-- Resolve only the sources the player chooses, never the whole loot table.
function Locations.GearSpawns(kind, id, region, dungeon)
    if not id or availability.BetaSource(kind, id) or availability.Egg(kind, id) or not LoadProvider() then return EMPTY end
    local entity = kind == 1 and provider.Npc or kind == 2 and provider.Object
    if not (entity and entity.spawns) then return EMPTY end
    local result, allowed = {}, {}
    for _, point in ipairs(ReadEntityLocations(entity, kind, id)) do
        local map = point.mapID
        if allowed[map] == nil then
            local instance = MapDungeon(map, dungeon)
            allowed[map] = instance == dungeon and (not region or map == region or Locations.RegionMap(map) == region)
        end
        if allowed[map] then result[#result + 1] = point end
    end
    return result
end

-- Keep only a working set of static sights, not the decoded database or live
-- objective progress. Oversized sources can still be reused within one pass.
local objectiveSources, sourceOrder, sourcePointCount = {}, {}, 0
local function RememberObjectiveSource(key, points, pass)
    if #points > 512 then return end
    while #sourceOrder >= 64 or sourcePointCount + #points > 2048 do
        -- A long log can exceed the whole cache on each scan. Keep entries
        -- already used in this pass and let the overflow stay pass-local.
        if pass.sources and pass.sources[sourceOrder[1]] then return end
        local oldest = table.remove(sourceOrder, 1)
        sourcePointCount = sourcePointCount - #objectiveSources[oldest]
        objectiveSources[oldest] = nil
    end
    objectiveSources[key], sourceOrder[#sourceOrder + 1] = points, key
    sourcePointCount = sourcePointCount + #points
end

local function EntityLocations(entities, supportCache, filterMap, objectivePass)
    local points = {}
    local single = objectivePass and not filterMap and entities
        and #(entities[1] or EMPTY) + #(entities[2] or EMPTY) == 1
    for kind = 1, 2 do
        local entity = kind == 1 and provider.Npc or provider.Object
        for _, id in ipairs(entities and entities[kind] or EMPTY) do
            local key = kind .. ":" .. id
            local locations = supportCache and supportCache[key]
            if not locations then
                local cacheKey = objectivePass and (filterMap and filterMap .. "/" .. key or key)
                if cacheKey then
                    locations = (filterMap and (objectivePass.sources[key] or objectiveSources[key])) or objectiveSources[cacheKey]
                end
                if not locations then
                    locations = ReadEntityLocations(entity, kind, id, key, filterMap)
                    if cacheKey then RememberObjectiveSource(cacheKey, locations, objectivePass) end
                end
                if supportCache then supportCache[key] = locations end
            end
            -- Objective searches only read these lists. Avoid copying a
            -- whole spawn table for each stage of a single-source search.
            if single then return locations end
            for _, point in ipairs(locations) do
                if not filterMap or point.mapID == filterMap then points[#points + 1] = point end
            end
        end
    end
    return points
end

-- Ask a private copy of Blizzard's quest layer about normalized map coordinates.
-- Never change the live map's highlighted quest, mouse state or POI context.
local areaFrame
local function DrawQuestArea(id, mapID)
    if not areaFrame then
        local frame = CreateFrame("QuestPOIFrame", nil, UIParent)
        frame:Hide()
        frame:SetSize(1000, 667)
        frame:SetFillTexture("Interface\\WorldMap\\UI-QuestBlob-Inside")
        frame:SetBorderTexture("Interface\\WorldMap\\UI-QuestBlob-Outside")
        areaFrame = frame
    end
    areaFrame:SetMapID(mapID)
    areaFrame:DrawNone()
    areaFrame:DrawBlob(id, true)
end

local function Inside(id, point)
    local hit = areaFrame:UpdateMouseOverTooltip(point.x, point.y)
    return Readable(hit) and hit == id
end

local function ProbePlayer(id, player)
    DrawQuestArea(id, player.mapID)
    return Inside(id, player)
end

function Locations.InQuestArea(id, player)
    if not CreateFrame then return false end
    local ok, inside = pcall(ProbePlayer, id, player)
    return ok and inside
end

local function ProbeQuestArea(id, mapID, sites, anchor)
    DrawQuestArea(id, mapID)
    local kept, matched = {}, false
    for _, site in ipairs(sites) do
        if site.mapID ~= mapID then
            kept[#kept + 1] = site
        elseif Inside(id, site) then
            matched = true
            kept[#kept + 1] = site
        end
    end
    -- A positive hit at the game pin can rule out every recorded site.
    -- Other quests have only a point, with no area to test against.
    if matched or (anchor and Inside(id, anchor)) then return kept end
end

local function AreaSites(id, sites, pass)
    if not pass or not pass.areaMap or #sites == 0 or not CreateFrame then return sites end
    -- A local blob cannot exclude any remote sites.
    for _, site in ipairs(sites) do
        if site.mapID == pass.areaMap then
            local ok, filtered = pcall(ProbeQuestArea, id, pass.areaMap, sites, pass.anchor)
            if ok and filtered then return filtered, true end
            break
        end
    end
    return sites
end

local objectiveZone, objectiveProjector, objectivePositions

function Locations.NewObjectivePass(mapID, makePosition, snapshot)
    if not objectivePositions or mapID ~= objectiveZone or makePosition ~= objectiveProjector then
        objectiveZone, objectiveProjector = mapID, makePosition
        objectivePositions = setmetatable({}, {__mode = "k"})
    end
    return { areaMap = mapID, sources = {}, localSources = {}, maps = {}, positions = {}, sharedPositions = objectivePositions,
        rows = snapshot and {}, groups = snapshot and {} }
end

local function ObjectivePosition(point, makePosition, cache)
    local shared = cache and cache.sharedPositions
    local position = cache and cache.positions[point]
    if position == nil and shared then position = shared[point] end
    if position == nil then
        position = makePosition(point.mapID, point.x, point.y) or false
        if shared and position and position.continentID and position.worldX and position.worldY then
            shared[point] = position
        elseif cache then cache.positions[point] = position end
    end
    return position
end

local function GiverMatchesFaction(point, faction)
    return not point.faction or point.faction == "AH"
        or (faction == "Alliance" and point.faction == "A") or (faction == "Horde" and point.faction == "H")
end

local function NearestGiver(entities, start, makePosition)
    local faction = UnitFactionGroup("player")
    local best, bestDistance
    for _, point in ipairs(EntityLocations(entities)) do
        if GiverMatchesFaction(point, faction) and C_Map.GetMapInfo(point.mapID) and (not start.inRegion or start.inRegion(point)) then
            local position = makePosition(point.mapID, point.x, point.y)
            local distance = QuestLoomRouter.Distance(start, position)
            if not bestDistance or distance < bestDistance then best, bestDistance = point, distance end
        end
    end
    return best
end

function Locations.FindTurnIn(questID, start, makePosition)
    if LoadProvider() then return NearestGiver(provider.Quest.finishedBy(questID), start, makePosition) end
end

-- A requested restart can be outside the normal nearby pickup search.
function Locations.FindQuestStart(questID, start, makePosition)
    if not LoadProvider() then return end
    local quest = provider.Quest
    if quest.startedBy then return NearestGiver(quest.startedBy(questID), start, makePosition) end
    local row = quest.GetAll and quest.GetAll(questID, START_FIELDS)
    if row then return NearestGiver(row[1], start, makePosition) end
end

local function BuildPickupIndex(onReady)
    -- The dungeon guide can start the index while routing is paused. Wake
    -- both consumers if routing resumes before the last batch finishes.
    if indexing then
        if onReady then indexing[onReady] = true end
        return
    end
    indexing = {}
    if onReady then indexing[onReady] = true end
    local ids, giverCache = provider.Quest.GetAllIds(), {}
    local cursor = 1
    local function RecordSuccessor(from, to)
        if from and from > 0 and to and to > 0 then
            local entries = successors[from] or {}
            entries[to], successors[from] = true, entries
        end
    end
    local function Batch()
        local last = math.min(cursor + 149, #ids)
        for i = cursor, last do
            local id = ids[i]
            local row = provider.Quest.GetAll(id, START_FIELDS)
            if row then
                local givers, followUp = row[1], row[2]
                if followUp and followUp > 0 then
                    local previous = priorSteps[followUp] or {}
                    previous[#previous + 1] = id
                    priorSteps[followUp] = previous
                    RecordSuccessor(id, followUp)
                end
                for _, pre in ipairs(row[3] or EMPTY) do RecordSuccessor(pre, id) end
                for _, pre in ipairs(row[4] or EMPTY) do RecordSuccessor(pre, id) end
                local hasObjectStarter = givers and givers[2] and #givers[2] > 0
                local handInNPCs, handInItem
                if hasObjectStarter and givers[1] and #givers[1] > 0 then
                    local objectives = provider.Quest.objectives(id)
                    local items = objectives and objectives[3]
                    if items and #items == 1 and not (objectives[1] or objectives[2] or objectives[4]
                        or objectives[5] or objectives[6]) then
                        local finishers = provider.Quest.finishedBy(id)
                        handInNPCs = {}
                        for _, npc in ipairs(finishers and finishers[1] or EMPTY) do handInNPCs[npc] = true end
                        for _, npc in ipairs(givers[1]) do
                            if handInNPCs[npc] then handInItem = items[1][1] break end
                        end
                    end
                end
                local dungeon = dungeonAreas[row[5]]
                for _, point in ipairs(EntityLocations(givers, giverCache)) do
                    if dungeon then
                        local maps = dungeonStarts[dungeon] or {}
                        local quests = maps[point.mapID] or {}
                        quests[id], maps[point.mapID], dungeonStarts[dungeon] = true, quests, maps
                    end
                    local map = startsByMap[point.mapID] or {}
                    local locations = map[id] or { points = {}, handInItem = handInItem, handInNPCs = handInNPCs }
                    locations.points[#locations.points + 1] = point
                    map[id], startsByMap[point.mapID] = locations, map
                end
            end
        end
        cursor = last + 1
        if cursor <= #ids then
            C_Timer.After(0.01, Batch)
        else
            local listeners = indexing
            indexing, indexed = nil, true
            for ready in pairs(listeners) do ready() end
        end
    end
    if addon.Profiler then Batch = addon.Profiler.Wrap("QuestieDB pickup index slice", Batch) end
    C_Timer.After(0, Batch)
end

-- Check single-bit membership without truncating Forever's high race bits to 32 bits.
local function HasBit(mask, flag)
    return mask and flag and flag > 0 and math.floor(mask / flag) % 2 == 1
end

local travelServices = { kinds = { "INNKEEPER", "FLIGHT_MASTER" }, label = "QuestieDB travel service index slice" }
local townServices = { kinds = { "BANKER", "REPAIR", "AUCTIONEER", "TRAINER" }, label = "QuestieDB town service index slice" }
local vendorServices = { kinds = { "VENDOR" }, label = "QuestieDB vendor index slice" }

-- Keep optional town services out of the travel planner's warmup pass.
local function GetServiceLocations(group, kind, maps, onReady)
    if not LoadProvider() then return EMPTY end
    local npc, flags = provider.Npc, provider.Enum and provider.Enum.npcFlags
    if not flags or not flags[kind] or not npc or not npc.npcFlags or not npc.GetAllIds then return EMPTY end
    if group.ready then
        local faction, result = UnitFactionGroup("player"), {}
        -- A personal bank trip can require a city outside the quest maps.
        for mapID in pairs(maps or group.index[kind]) do
            for _, site in ipairs(group.index[kind][mapID] or EMPTY) do
                if site.faction and GiverMatchesFaction(site, faction) then result[#result + 1] = site end
            end
        end
        return result
    end
    if group.listeners then
        if onReady then group.listeners[onReady] = true end
        return nil
    end
    local byKind, listeners = {}, {}
    group.index, group.listeners = byKind, listeners
    for _, service in ipairs(group.kinds) do byKind[service] = {} end
    if onReady then listeners[onReady] = true end
    local ids, index = npc.GetAllIds(), 1
    local function Batch()
        local last = math.min(index + 249, #ids)
        for i = index, last do
            local id = ids[i]
            local mask = npc.npcFlags(id)
            local points
            for service, byMap in pairs(byKind) do
                local merchantTrainer = service == "TRAINER" and HasBit(mask, flags.VENDOR)
                    and addon.TrainerRoute and npc.subName and addon.TrainerRoute.CompanionKind(npc.subName(id))
                if merchantTrainer or HasBit(mask, flags[service]) then
                    if not points then
                        points = EntityLocations({ { id } })
                        local name = npc.name(id)
                        for _, point in ipairs(points) do point.name, point.possible = name, true end
                    end
                    local specialty = service == "TRAINER" and npc.subName and npc.subName(id)
                    for _, point in ipairs(points) do
                        if type(specialty) == "string" and specialty ~= "" then point.specialty = specialty end
                        local sites = byMap[point.mapID] or {}
                        sites[#sites + 1], byMap[point.mapID] = point, sites
                    end
                end
            end
        end
        index = last + 1
        if index <= #ids then C_Timer.After(.01, Batch)
        else
            group.ready, group.listeners = true, nil
            for listener in pairs(listeners) do listener() end
        end
    end
    if addon.Profiler then Batch = addon.Profiler.Wrap(group.label, Batch) end
    C_Timer.After(0, Batch)
end

function Locations.GetBindInns(maps, onReady)
    return GetServiceLocations(travelServices, "INNKEEPER", maps, onReady)
end

function Locations.GetFlightMasters(maps, onReady)
    return GetServiceLocations(travelServices, "FLIGHT_MASTER", maps, onReady)
end

-- Mailboxes are world objects, so the NPC flag index cannot find them.
-- Read the base name across locales and only decode spawns for matches.
local mailboxes, mailboxListeners
function Locations.GetMailboxes(maps, onReady)
    if mailboxes then
        local results = {}
        for mapID in pairs(maps) do
            for _, point in ipairs(mailboxes[mapID] or EMPTY) do results[#results+1] = point end
        end
        return results
    end
    if not LoadProvider() then return EMPTY end
    local objects = provider.Object
    if not (objects and objects.GetAllIds and objects.spawns and (objects.GetRaw or objects.name)) then return EMPTY end
    if mailboxListeners then
        if onReady then mailboxListeners[onReady] = true end
        return
    end
    local listeners, byMap, cursor = {}, {}, 1
    mailboxListeners = listeners
    if onReady then listeners[onReady] = true end
    local ids
    local function Batch()
        ids = ids or objects.GetAllIds()
        local last = math.min(cursor + 95, #ids)
        for i = cursor, last do
            local id = ids[i]
            local name = objects.GetRaw and objects.GetRaw(id, "name") or objects.name and objects.name(id)
            if name == "Mailbox" then
                for _, point in ipairs(ReadEntityLocations(objects, 2, id)) do
                    point.name = name
                    local sites = byMap[point.mapID] or {}
                    sites[#sites+1], byMap[point.mapID] = point, sites
                end
            end
        end
        cursor = last + 1
        if cursor <= #ids then C_Timer.After(.01, Batch) return end
        mailboxes, mailboxListeners = byMap, nil
        for listener in pairs(listeners) do listener() end
    end
    if addon.Profiler then Batch = addon.Profiler.Wrap("QuestieDB mailbox index slice", Batch) end
    C_Timer.After(0, Batch)
end

function Locations.GetTownService(kind, maps, onReady)
    if kind == "VENDOR" then return GetServiceLocations(vendorServices, kind, maps, onReady) end
    if kind == "BANKER" or kind == "REPAIR" or kind == "AUCTIONEER" or kind == "TRAINER" then
        return GetServiceLocations(townServices, kind, maps, onReady)
    end
    return EMPTY
end

function Locations.IsEventVendor(id)
    if not id then return false end
    -- QuestieDB and older databases may lack ForeverDB's event links.
    if id == 15011 or id == 15012 then return true end -- Harvest Festival
    local npc = LoadProvider() and provider.Npc
    local events = npc and npc.eventIDs and npc.eventIDs(id)
    return type(events) == "table" and next(events) ~= nil
end

local function MatchesPlayer(required, flag)
    return not required or required <= 0 or HasBit(required, flag)
end

local function TurnedIn(id)
    return id and id ~= 0 and C_QuestLog.IsQuestFlaggedCompleted(math.abs(id))
end

-- Positive edges run from a step to the quest it unlocks. Negative IDs are
-- sometimes used for "while active" gates. Exclusions and expiry are not edges.
local REVIEW_FIELDS = { "name", "zoneOrSort", "requiredClasses", "requiredRaces",
    "preQuestSingle", "preQuestGroup", "nextQuestInChain", "childQuests",
    "parentQuest", "availableStartingWith", "breadcrumbForQuestId", "questFlags", "breadcrumbs",
    "requiredSkill", "requiredSpecialization", "requiredRanks" }

function Locations.KnownPrerequisites(id)
    if not LoadProvider() or not provider.Quest.GetAll then return end
    local quest = provider.Quest
    local row = quest.GetAll(id, { "name", "preQuestSingle", "preQuestGroup" })
    if not row or not row[1] then return end
    local names, seen = {}, {}
    for _, ids in ipairs({ row[2] or EMPTY, row[3] or EMPTY }) do
        for _, prerequisite in ipairs(ids) do
            if type(prerequisite) == "number" and prerequisite ~= 0 and math.abs(prerequisite) ~= id
                and not seen[prerequisite] then
                seen[prerequisite] = true
                names[#names + 1] = (quest.name(math.abs(prerequisite)) or ("Quest " .. math.abs(prerequisite)))
                    .. (prerequisite < 0 and " (active quest link)" or "")
            end
        end
    end
    return names
end

function Locations.GuildQuestRequirements(id)
    if not LoadProvider() or not provider.Quest.GetAll then return end
    local quest = provider.Quest
    local base = quest.GetAll(id, PLAYER_REQUIREMENTS)
    local chain = quest.GetAll(id, CHAIN_REQUIREMENTS)
    local extra = quest.GetAll(id, SPECIAL_REQUIREMENTS)
    local source = quest.GetAll(id, { "startedBy", "questFlags", "specialFlags", "requiredSourceItems", "seasonalType" })
    if not (base and chain and extra and source) then return end
    local alternative, mandatory, exclusions = chain[1] or EMPTY, chain[2] or EMPTY, chain[3] or EMPTY
    local flags = provider.Enum
    local special
    for i = 4, 7 do if extra[i] then special = true end end
    for i = 4, 7 do if chain[i] and chain[i] ~= 0 then special = true end end
    if source[4] or source[5] or LIVE_OFFER_ONLY[id] then special = true end
    local repeatable = HasBit(source[3], flags.specialFlags.REPEATABLE) or HasBit(source[2], flags.questFlags.DAILY)
        or HasBit(source[2], flags.questFlags.WEEKLY) or HasBit(source[2], flags.questFlags.MONTHLY)
    local giver = source[1] and source[1][1] and source[1][1][1]
    local creature = provider.Npc
    return { minimum = base[1], maximum = base[2], race = base[3], class = base[4], level = base[5],
        parents = mandatory, alternatives = #alternative > 0 and { alternative } or EMPTY, excludes = exclusions,
        skill = extra[1], minRep = extra[2], maxRep = extra[3], special = special, repeatable = repeatable,
        giver = giver and creature and creature.name and creature.name(giver) }
end

function Locations.PrerequisiteRevision()
    if not LoadProvider() or not provider.Quest.GetAll then return 0 end
    return indexed and 2 or 1
end

-- An accepted follow-up may have several alternative starters. Any positive
-- link to a previous step is enough here, unlike a mandatory party dependency.
local NEXT_QUEST = { "nextQuestInChain" }
function Locations.AcceptedFollowUps(previous, candidates)
    local found = {}
    if not next(candidates) or not LoadProvider() or not provider.Quest.GetAll then return found end
    if indexed then
        for parent in pairs(previous) do
            for id in pairs(successors[parent] or EMPTY) do
                if candidates[id] then found[id] = true end
            end
        end
    else
        -- The pickup index may still be warming up, or disabled while locked.
        for id in pairs(candidates) do
            local fields = provider.Quest.GetAll(id, PREREQUISITE_FIELDS)
            for i = 1, 2 do
                for _, parent in ipairs(fields and fields[i] or EMPTY) do
                    if previous[parent] then found[id] = true end
                end
            end
        end
        for parent in pairs(previous) do
            local row = provider.Quest.GetAll(parent, NEXT_QUEST)
            if row and candidates[row[1]] then found[row[1]] = true end
        end
    end
    return found
end

-- Party plans need completion dependencies that hold for every member.
-- Multiple alternatives and active quest gates do not prove a prerequisite.
function Locations.RequiredQuestAncestors(id, revision)
    local cache = prerequisiteCache[revision]
    if not cache then return EMPTY end
    if cache[id] then return cache[id] end
    local queue, seen, cursor = { id }, { [id] = true }, 1
    while queue[cursor] do
        local step = queue[cursor]
        cursor = cursor + 1
        local fields = provider.Quest.GetAll(step, PREREQUISITE_FIELDS)
        if fields then
            local alternatives, required = fields[1] or EMPTY, fields[2] or EMPTY
            if #alternatives > 0 then
                required = #alternatives == 1 and alternatives or EMPTY
            elseif #required == 0 and revision == 2 then
                local previous = priorSteps[step]
                required = previous and #previous == 1 and previous or EMPTY
            end
            for _, earlier in ipairs(required) do
                if type(earlier) == "number" and earlier > 0 and not seen[earlier] then
                    seen[earlier], queue[#queue + 1] = true, earlier
                end
            end
        end
    end
    seen[id] = nil
    cache[id] = seen
    return seen
end
local reviewNodes, reviewEdges, reviewLineParents, reviewCallbacks, routeUnlocks
local gearDrops, gearRewards, gearListeners
local headerKinds = {}

local function ReviewSorts(enum)
    local classes, professions, known = { [-1004] = "MONK" }, {}, {}
    local function Header(name, kind)
        local key = NameKey(name)
        if key and key ~= "" then headerKinds[key] = kind end
    end
    Header("Class", "class")
    Header(_G.CLASS, "class")
    Header("Profession", "profession")
    Header("Professions", "profession")
    Header(_G.PROFESSIONS, "profession")
    Header("Camping", "profession")
    local trades = _G.C_TradeSkillUI
    for name, skill in pairs(enum.professionKeys) do
        Header(name, "profession")
        if trades and trades.GetTradeSkillDisplayName then Header(trades.GetTradeSkillDisplayName(skill), "profession") end
    end
    for _, names in ipairs({ _G.LOCALIZED_CLASS_NAMES_MALE or EMPTY, _G.LOCALIZED_CLASS_NAMES_FEMALE or EMPTY }) do
        for token, name in pairs(names) do Header(token, "class"); Header(name, "class") end
    end
    for key, sort in pairs(enum.sortKeys) do
        known[sort] = true
        if enum.classKeys[key] or key == "DEATHKNIGHT" then
            classes[sort] = key:gsub("_", "")
            Header(key, "class")
        elseif enum.professionKeys[key] or key == "CAMPING" then
            professions[sort] = true
        end
    end
    return classes, professions, known
end

local function LiveReviewKind(id, header)
    local kind = headerKinds[NameKey(header)]
    if kind then return kind end
    if not C_QuestLog.GetQuestTagInfo then return end
    local tag = C_QuestLog.GetQuestTagInfo(id)
    if not Readable(tag) then return "unknown" end
    if type(tag) ~= "table" then return end
    if not Readable(tag.tagID) or not Readable(tag.tradeskillLineID) or not Readable(tag.worldQuestType)
        or not Readable(tag.tagName) then return "unknown" end
    if tag.tagID == 21 or (Enum and Enum.QuestTag and Enum.QuestTag.Class and tag.tagID == Enum.QuestTag.Class) then
        return "class"
    end
    if (type(tag.tradeskillLineID) == "number" and tag.tradeskillLineID > 0)
        or (tag.worldQuestType and Enum and Enum.QuestTagType and tag.worldQuestType == Enum.QuestTagType.Profession) then
        return "profession"
    end
    return headerKinds[NameKey(tag.tagName)]
end

local function AddUnlock(edges, from, to)
    if type(from) ~= "number" or type(to) ~= "number" or from == 0 or to == 0 then return end
    from, to = math.abs(from), math.abs(to)
    if from == to then return end
    local nextSteps = edges[from] or {}
    nextSteps[to] = true
    edges[from] = nextSteps
end

function Locations.PrepareQuestReview(onReady)
    if not LoadProvider() then return "unavailable" end
    if reviewNodes then return "ready" end
    if reviewCallbacks then
        reviewCallbacks[onReady] = true
        return "loading"
    end
    local enum = provider.Enum
    if not (enum and enum.sortKeys and enum.professionKeys and enum.classKeys) then return "unavailable" end
    local classes, professions, knownSorts = ReviewSorts(enum)
    reviewCallbacks = { [onReady] = true }
    local nodes, edges, lineParents, providerDungeonAreas, unlocks, followUps = {}, {}, {}, {}, {}, {}
    for areaID, dungeon in pairs(dungeons) do
        providerDungeonAreas[areaID] = true
        for _, alias in ipairs(dungeon[2] or EMPTY) do providerDungeonAreas[alias] = true end
    end
    local ids = provider.Quest.GetAllIds()
    local cursor = 1
    local function Batch()
        local last = math.min(cursor + 199, #ids)
        for i = cursor, last do
            local id = ids[i]
            local row = provider.Quest.GetAll(id, REVIEW_FIELDS)
            if row and row[1] then
                local category, classMask = row[2], row[3]
                nodes[id] = { name = row[1], classMask = classMask, raceMask = row[4],
                    areaID = category and category > 0 and category or nil,
                    knownCategory = category and (category > 0 or knownSorts[category]),
                    profession = professions[category] or (row[14] and (row[14][1] or 0) > 0)
                        or (row[15] or 0) > 0 or (row[16] and #row[16] > 0),
                    classSort = classes[category],
                    classQuest = classes[category] ~= nil or (classMask and classMask > 0
                        and classMask ~= enum.classKeys.ALL_CLASSES and classMask ~= 2047),
                    dungeon = dungeonAreas[category] ~= nil or providerDungeonAreas[category] or HasBit(row[12], enum.questFlags.RAID),
                    alternatives = row[5], group = row[6] }
                local alternatives = row[5] and #row[5] > 0
                for _, pre in ipairs(row[5] or EMPTY) do
                    AddUnlock(edges, pre, id)
                    if pre > 0 then AddUnlock(unlocks, pre, id) end
                end
                for _, pre in ipairs(row[6] or EMPTY) do
                    AddUnlock(edges, pre, id)
                    if not alternatives and pre > 0 then AddUnlock(unlocks, pre, id) end
                end
                if row[7] and row[7] > 0 then followUps[id] = row[7] end
                AddUnlock(edges, id, row[7])
                AddUnlock(lineParents, row[7], id)
                for _, child in ipairs(row[8] or EMPTY) do
                    AddUnlock(edges, id, child)
                    AddUnlock(lineParents, child, id)
                end
                AddUnlock(lineParents, id, row[9])
                AddUnlock(edges, row[9], id)
                AddUnlock(edges, row[10], id)
                AddUnlock(edges, id, row[11])
                for _, pre in ipairs(row[13] or EMPTY) do AddUnlock(edges, pre, id) end
            end
        end
        cursor = last + 1
        if cursor <= #ids then
            C_Timer.After(0.01, Batch)
        else
            -- A named follow-up is useful when the destination has no explicit
            -- prerequisite record. Breadcrumbs and active/parallel links do not count.
            for from, to in pairs(followUps) do
                local node = nodes[to]
                if node and #(node.alternatives or EMPTY) == 0 and #(node.group or EMPTY) == 0 then
                    AddUnlock(unlocks, from, to)
                end
            end
            local listeners = reviewCallbacks
            reviewNodes, reviewEdges, reviewLineParents, reviewCallbacks = nodes, edges, lineParents, nil
            routeUnlocks = unlocks
            for callback in pairs(listeners) do callback() end
        end
    end
    C_Timer.After(0, Batch)
    return "loading"
end

-- Only a verified, standalone row is eligible. Other chains and links to
-- unknown rows still warrant review, even when we can't name a protected goal.
function Locations.QuestChainRisk(id, header)
    local root = reviewNodes and reviewNodes[id]
    if not root then return "unknown" end
    local live = LiveReviewKind(id, header)
    if live then return live, root.name, id end
    local _, class = UnitClass("player")
    local _, _, race = UnitRace("player")
    local classFlag = provider.Enum.classKeys[class] or (class == "DEATHKNIGHT" and provider.Enum.classKeys.DEATH_KNIGHT)
    local raceFlag = provider.Enum.raceMaskById[race]
    if not classFlag or not raceFlag then return "unknown" end

    local queue, seen, hasLink = { id }, { [id] = true }, false
    local index = 1
    while queue[index] do
        local at = queue[index]
        index = index + 1
        local node = reviewNodes[at]
        local usable = node and MatchesPlayer(node.classMask, classFlag)
            and MatchesPlayer(node.raceMask, raceFlag) and (not node.classSort or node.classSort == class)
        if at == id or usable then
            local kind = node.classQuest and "class" or node.profession and "profession" or node.dungeon and "dungeon"
            local turnedIn = at ~= id and C_QuestLog.IsQuestFlaggedCompleted and TurnedIn(at)
            if kind and (not issecretvalue or not issecretvalue(turnedIn)) and not turnedIn then
                return kind, node.name, at
            end
            for nextID in pairs(reviewEdges[at] or EMPTY) do
                if not seen[nextID] then
                    seen[nextID] = true
                    queue[#queue + 1] = nextID
                    hasLink = true
                end
            end
        end
    end
    if hasLink then return "chain" end
    -- A final step may use a zone category even though its explicit quest line
    -- is for a class or profession. Ordinary prerequisite gates are not line membership.
    queue, seen, index = { id }, { [id] = true }, 1
    while queue[index] do
        for parent in pairs(reviewLineParents[queue[index]] or EMPTY) do
            if not seen[parent] then
                seen[parent] = true
                local node = reviewNodes[parent]
                if not node then return "unknown" end
                local kind = node.classQuest and "class" or node.profession and "profession"
                if kind then return kind, node.name, parent, "ancestor" end
                queue[#queue + 1] = parent
            end
        end
        index = index + 1
    end
    return root.knownCategory and "standalone" or "unknown"
end

-- Prefer the quest's own area. A quest waypoint also works for non-geographic log categories.
function Locations.QuestReviewRegion(id)
    if not C_Map then return end
    local area = reviewNodes and reviewNodes[id] and reviewNodes[id].areaID
    local function Name(value)
        if Readable(value) and type(value) == "string" and value ~= "" then return value end
    end
    if area and C_Map.GetAreaInfo then
        local name = Name(C_Map.GetAreaInfo(area))
        if name then return name end
    end
    local function MapName(mapID)
        if not Readable(mapID) or type(mapID) ~= "number" or mapID <= 0 or not C_Map.GetMapInfo then return end
        local info = C_Map.GetMapInfo(mapID)
        if Readable(info) and info then return Name(info.name) end
    end
    local name = MapName(area and areaMaps[area])
    if name then return name end
    local log = C_QuestLog or EMPTY
    return MapName(NativeQuestMap(log.GetQuestUiMapID, id)) or MapName(NativeQuestMap(log.GetNextWaypoint, id))
end

local function Started(id)
    if not id or id == 0 then return false end
    local complete = TurnedIn(id)
    if not Readable(complete) or complete then return true end
    local active = C_QuestLog.IsOnQuest(math.abs(id))
    return not Readable(active) or active
end

local function ItemCount(id, includeBank)
    local getCount = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not getCount then return end
    local ok, count = pcall(getCount, id, includeBank == true)
    if ok and Readable(count) and type(count) == "number" and count >= 0 then return count end
end

local function HasCarriedItem(id)
    return (ItemCount(id) or 0) > 0
end

-- The kill objective omits the preparatory interactions described in the
-- quest itself. These are fixed quest objects, not historical mob positions.
-- https://questing.wiki/wow-forever/quests/409/
-- https://db.icy-veins.com/wow-forever/quests/431
local candleQuest, candleItem, summonQuest = 409, 3080, 410
local candleCrate = { mapID = 1420, x = .682, y = .420,
    label = "Pick up Candle of Beckoning", target = "Crate of Candles", collect = true }
local candleTable = { mapID = 1420, x = .666, y = .449,
    label = "Use Candle of Beckoning", target = "Lillith's Dinner Table" }
local watchCandle, carriedCandle, summonedUntil

function Locations.BeginRequiredItemPass()
    watchCandle = false
end

function Locations.RequiredItemStep(questID, mapID)
    if questID ~= candleQuest or mapID ~= candleCrate.mapID then return end
    watchCandle, carriedCandle = true, ItemCount(candleItem)
    if carriedCandle == nil then return end
    if carriedCandle > 0 then return candleTable end
    if summonedUntil and (GetTime() < summonedUntil or (InCombatLockdown and InCombatLockdown())) then return end
    return candleCrate
end

function Locations.RequiredItemEvent(event, questID, onRetry)
    if event == "QUEST_TURNED_IN" and questID == summonQuest then
        -- The altar consumes the candle before the kill is recorded.
        local deadline = GetTime() + 60
        summonedUntil = deadline
        C_Timer.After(60, function() if summonedUntil == deadline then onRetry() end end)
    elseif ((event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED") and questID == candleQuest)
        or event == "PLAYER_DEAD" then
        local wasSummoned = summonedUntil ~= nil
        summonedUntil = nil
        return wasSummoned
    elseif event == "PLAYER_REGEN_ENABLED" and summonedUntil and GetTime() >= summonedUntil then
        summonedUntil = nil
        return true
    end
end

local function WatchItem(items, id)
    local watch = items[id]
    if not watch then
        watch = { carried = HasCarriedItem(id), givers = {} }
        items[id] = watch
    end
    return watch
end

-- The object and the librarian can share a quest ID. Only the object
-- disappears on collection, even if the database omits its item objective.
function Locations.BookPickupAvailable(id, giver)
    local item = addon.LibraryBooks and addon.LibraryBooks.ItemID(id)
    if not item then return true end
    local watch = WatchItem(watchedPickupItems, item)
    if giver and giver:sub(1, 2) == "1:" then return watch.carried end
    if watch.owned == nil then watch.owned = watch.carried or (ItemCount(item, true) or 0) > 0 end
    return not watch.owned and not addon.LibraryBooks.Selected(id)
end

function Locations.PickupInventoryChanged()
    local changed = watchCandle and ItemCount(candleItem) ~= carriedCandle
    for id, watch in pairs(watchedPickupItems) do
        local carried = HasCarriedItem(id)
        if watch.owned ~= nil then
            local owned = carried or (ItemCount(id, true) or 0) > 0
            if owned ~= watch.owned then watch.owned, changed = owned, true end
        end
        if carried ~= watch.carried then
            watch.carried, changed = carried, true
            if carried then
                for npc in pairs(watch.givers) do observedGivers["1:" .. npc] = nil end
            end
        end
    end
    return changed
end

local skillRequirements, spellStates = {}, {}
local professionSorts, professionSpecs, specializationSpells

local function PreparePickupProfessions()
    if professionSorts then return end
    local enum = provider.Enum
    professionSorts, professionSpecs, specializationSpells = {}, {}, {}
    for name, skill in pairs(enum.professionKeys or EMPTY) do
        local sort = enum.sortKeys and enum.sortKeys[name]
        if sort then professionSorts[sort] = skill end
        professionSpecs[skill] = {}
    end
    for name, spell in pairs(enum.specializationKeys or EMPTY) do
        local base = name:match("^([^_]+)_")
        local skill = base and enum.professionKeys and enum.professionKeys[base]
        if skill then
            local spells = professionSpecs[skill]
            spells[#spells + 1], specializationSpells[spell] = spell, true
        end
    end
end

local function ReadSkillRank(id)
    local api = _G.C_SkillInfo
    -- Query by ID so a collapsed header in the Skills panel doesn't hide a profession.
    local row = api and api.GetSkillLineInfoByID and api.GetSkillLineInfoByID(id)
    if not Readable(row) or type(row) ~= "table" then return 0 end
    local rank = row.rank
    return Readable(rank) and type(rank) == "number" and rank > 0 and rank or 0
end

local function HasSkill(id, minimum)
    local watch = skillRequirements[id]
    if not watch then
        watch = { rank = ReadSkillRank(id), met = 0, nextRank = math.huge }
        skillRequirements[id] = watch
    end
    if watch.rank < minimum then
        watch.nextRank = math.min(watch.nextRank, minimum)
        return false
    end
    watch.met = math.max(watch.met, minimum)
    return true
end

local function ReadSpellState(id)
    local api = _G.C_SpellBook
    local check = api and api.IsSpellKnown or _G.IsPlayerSpell
    if not check then return 0 end
    local known = check(id)
    if not Readable(known) or type(known) ~= "boolean" then return 0 end
    return known and 1 or -1
end

local function SpellState(id)
    if spellStates[id] == nil then spellStates[id] = ReadSpellState(id) end
    return spellStates[id]
end

function Locations.PickupTrainingChanged(event)
    local changed = false
    if event ~= "SPELLS_CHANGED" then
        for id, watch in pairs(skillRequirements) do
            local rank = ReadSkillRank(id)
            if rank ~= watch.rank and (rank < watch.met or rank >= watch.nextRank) then changed = true end
            watch.rank = rank
        end
    end
    if event ~= "SKILL_LINES_CHANGED" then
        for id, before in pairs(spellStates) do
            local state = ReadSpellState(id)
            if state ~= before then spellStates[id], changed = state, true end
        end
    end
    -- A giver we've already checked may now have a different offer.
    if changed then Locations.ResetObservedGivers() end
    return changed
end

local function MeetsSpecialization(id)
    PreparePickupProfessions()
    local spells = professionSpecs[id]
    if not spells then return specializationSpells[id] and SpellState(id) == 1 end
    if not HasSkill(id, 1) then return false end
    -- A base profession in this field means the character has not specialized.
    for _, spell in ipairs(spells) do
        if SpellState(spell) ~= -1 then return false end
    end
    return true
end

local function UncheckedGate(value)
    return (type(value) == "table" and next(value) ~= nil) or (type(value) == "number" and value ~= 0)
end

-- Future objectives can explain a trip even above today's suggestion
-- range. They still need to pass actual acceptance requirements.
local function CanSuggest(id, level, race, class, items, hasHandIn, projected, mode)
    local sharing = mode == "share"
    if LIVE_OFFER_ONLY[id] then return false end
    local quest, enum = provider.Quest, provider.Enum
    if quest.blocked and quest.blocked(id) then return false end
    local title = quest.name and quest.name(id)
    if type(title) == "string" and SKIP_SUGGESTION[title:lower()] then return false end
    local profile = quest.GetAll(id, PLAYER_REQUIREMENTS)
    if not profile or (profile[1] or 0) > level or ((profile[2] or 0) > 0 and level > profile[2])
        or ((profile[5] or 0) > level + MAX_SUGGESTED_LEVEL_GAP and not hasHandIn and not mode)
        or not MatchesPlayer(profile[3], race) or not MatchesPlayer(profile[4], class) then return false end

    local flags = quest.questFlags(id)
    if HasBit(quest.specialFlags(id), enum.specialFlags.REPEATABLE) or HasBit(flags, enum.questFlags.DAILY)
        or HasBit(flags, enum.questFlags.WEEKLY) or HasBit(flags, enum.questFlags.MONTHLY) then return false end
    local special = quest.GetAll(id, SPECIAL_REQUIREMENTS)
    if not special then return false end
    local skill, minRep, maxRep, spell, spec, ranks, parent = unpack(special, 1, 7)
    -- Leave reputation, training tiers, and parent-specific offers for the live game to confirm.
    if UncheckedGate(minRep) or UncheckedGate(maxRep) or UncheckedGate(ranks) or UncheckedGate(parent) then return false end
    if UncheckedGate(skill) then
        if type(skill) ~= "table" or type(skill[1]) ~= "number" or skill[1] <= 0
            or (skill[2] ~= nil and type(skill[2]) ~= "number")
            or not HasSkill(skill[1], math.max(1, skill[2] or 0)) then return false end
    end
    -- A negative spell ID means a recipe or spell the character must not already know.
    if spell and spell ~= 0 and SpellState(math.abs(spell)) ~= (spell > 0 and 1 or -1) then return false end
    if spec and spec > 0 and not MeetsSpecialization(spec) then return false end
    for _, itemID in ipairs(quest.requiredSourceItems(id) or EMPTY) do
        if not WatchItem(items, itemID).carried then return false end
    end

    local chain = quest.GetAll(id, CHAIN_REQUIREMENTS)
    if not chain then return false end
    local alternatives, group, exclusive, opensWith, endsWith, disabledBy, breadcrumb = unpack(chain, 1, 7)
    projected = projected or EMPTY
    if ((opensWith or 0) ~= 0 and not (projected[opensWith] or Started(opensWith))) or TurnedIn(endsWith)
        or projected[endsWith] or (not projected[disabledBy] and (disabledBy or 0) ~= 0
            and C_QuestLog.IsOnQuest(math.abs(disabledBy))) or projected[breadcrumb] or Started(breadcrumb) then return false end
    for _, other in ipairs(exclusive or EMPTY) do
        if projected[other] or Started(other) then return false end
    end
    local function Meets(quests, all)
        for _, required in ipairs(quests) do
            local complete = projected[required] or TurnedIn(required)
            if sharing then
                if required < 0 then complete = C_QuestLog.IsOnQuest(-required) end
                complete = Readable(complete) and complete == true
            end
            if not all and complete then return true end
            if all and not complete then return false end
        end
        return all
    end
    if alternatives and #alternatives > 0 then
        return Meets(alternatives, false) and (not sharing or not group or Meets(group, true))
    end
    if group and #group > 0 then
        return Meets(group, true)
    elseif priorSteps[id] and not Meets(priorSteps[id], false) then
        return false
    end
    return true
end

-- The recipient checks its own log and requirements. Never infer eligibility
-- from a missing party progress row or send prerequisite history.
function Locations.CanAcceptShare(id)
    if not LoadProvider() or not provider.Quest.GetAllIds or not provider.Quest.GetAll
        or not provider.Quest.name or not provider.Quest.name(id) or not provider.Enum then return false end
    if not indexed then BuildPickupIndex() return false end
    local active, done = C_QuestLog.IsOnQuest(id), TurnedIn(id)
    if not Readable(active) or not Readable(done) or active ~= false or done ~= false then return false end
    local _, _, race = UnitRace("player")
    local _, class = UnitClass("player")
    local level, enum = UnitLevel("player"), provider.Enum
    if not Readable(level) or type(level) ~= "number" or level <= 0 or not Readable(race) or not Readable(class) then
        return false
    end
    local raceFlag = enum.raceMaskById[race]
    local classFlag = enum.classKeys[class] or (class == "DEATHKNIGHT" and enum.classKeys.DEATH_KNIGHT)
    PreparePickupProfessions()
    return CanSuggest(id, level, raceFlag, classFlag, {}, false, nil, "share")
end

function Locations.GiverKey(guid)
    local kind, id = guid:match("^([^-]+)%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return "1:" .. id end
    if kind == "GameObject" then return "2:" .. id end
end

-- The ordinary zone map and Questie spawn coordinates are 2D. Only add
-- indoor directions where the giver and building are known. Approximate
-- Eastern Kingdoms heights from database.stonetavern.app/npc/<id> are
-- used only to recognize arrival before we have a local NPC measurement.
local brillNotes = {
    ["1:1500"] = { name = "Coleman Farthing", site = "gallows-end", hint = "Inside Gallows' End Tavern" },
    ["1:1521"] = { name = "Gretchen Dedmar", site = "gallows-end", floor = 2, height = 41, hint = "Upstairs in Gallows' End Tavern" },
    ["1:2129"] = { name = "Dark Cleric Beryl", site = "gallows-end", floor = 2, height = 41, hint = "Upstairs in Gallows' End Tavern" },
    ["1:2211"] = { name = "Captured Mountaineer", site = "gallows-end", floor = 0, height = 27,
        hint = "Cellar of Gallows' End Tavern" },
}

-- Forever's Meal Appeal starts upstairs. The quest ends at a different NPC.
local mealAppeal = { id = 97246, title = "Meal Appeal", level = 15, mapID = 1454,
    giver = "1:268701", x = .557, y = .721 }
local pickupNotes = {
    [1420] = brillNotes,
    [1421] = {
        ["1:1952"] = { name = "High Executor Hadrec", site = "sepulcher", floor = "lower", height = 105,
            hint = "Downstairs in the Sepulcher" },
    },
    [mealAppeal.mapID] = {
        [mealAppeal.giver] = { name = "Thatog", site = "sorans-armory", floor = "upper",
            hint = "Upstairs in Soran's Leather and Steel Armory" },
    },
}

-- A stock exclamation mark may have no quest POI. Only fill a gap in the
-- local minimap, never override an indexed quest's eligibility checks.
function Locations.IndoorPickup(mapID, level)
    if mapID ~= mealAppeal.mapID or not level or level < 5 or level + MAX_SUGGESTED_LEVEL_GAP < mealAppeal.level
        or (startsByMap[mapID] or EMPTY)[mealAppeal.id]
        or (observedGivers[mealAppeal.giver] or 0) > GetTime() then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if Readable(faction) and faction == "Horde" then return mealAppeal end
end

function Locations.DescribeGiverFloor(stop, key)
    local note = (pickupNotes[stop.mapID] or EMPTY)[key]
    if note and note.floor then
        stop.floorSite, stop.floorNumber, stop.floorHint = note.site, note.floor, note.hint
        stop.floorHeight = note.height
    end
end

function Locations.KnownTurnInGiver(questID, mapID)
    if mapID == 1421 and questID == 449 then return "1:1952" end
    if mapID ~= 1420 then return end
    if questID == 5650 or questID == 5651 then return "1:2129" end
    if questID == 375 then return "1:1521" end
    if questID == 492 then return "1:2211" end
end

function Locations.DescribePickup(stop, key)
    if not key and stop.mapID == mealAppeal.mapID and stop.questID == mealAppeal.id then key = mealAppeal.giver end
    stop.pickupGiver = key
    local note = (pickupNotes[stop.mapID] or EMPTY)[key]
    if note then
        stop.pickupGiverName, stop.pickupSite, stop.pickupHint = note.name, note.site, note.hint
    end
    Locations.DescribeGiverFloor(stop, key)
    if not stop.pickupGiverName and key and key:sub(1, 2) == "1:" and LoadProvider() then
        stop.pickupGiverName = provider.Npc.name(tonumber(key:sub(3)))
    end
end

function Locations.ObserveGiver(guid, expiresAt)
    local key = Locations.GiverKey(guid)
    if not key or (key ~= mealAppeal.giver and not LoadProvider()) then return false end
    observedGivers[key] = expiresAt
    return true
end

function Locations.ResetObservedGivers()
    observedGivers = {}
end

local pickupReasons, pickupDifficulty, pickupCeiling, allowDungeonGoal, rewardUpgrade
local itemRequests, requestedThisPass = {}, 0

function Locations.PickupRewardLoaded(id, success)
    if not Readable(id) or not itemRequests[id] then return false end
    itemRequests[id] = nil
    if Readable(success) and success == false then itemRequests[id] = false end
    return true
end

function Locations.BeginPickupPass(context, includeDungeons, ceiling)
    watchedPickupItems = {}
    skillRequirements, spellStates = {}, {}
    pickupReasons, pickupDifficulty, allowDungeonGoal = {}, context, includeDungeons ~= false
    pickupCeiling = ceiling
    requestedThisPass, rewardUpgrade = 0, nil
end

local function RequestReward(id)
    if itemRequests[id] == nil and requestedThisPass < 24 and C_Item and C_Item.RequestLoadItemDataByID then
        itemRequests[id], requestedThisPass = true, requestedThisPass + 1
        C_Item.RequestLoadItemDataByID(id)
    end
end

-- Follow outgoing unlocks only. A completed or already accepted branch no longer needs this pickup.
local function ReachableGoal(id, level)
    if Started(id) then return false end
    local quest = provider.Quest
    local cap = quest.requiredMaxLevel and quest.requiredMaxLevel(id)
    if cap and cap > 0 and level and level > cap then return false end
    local expired = quest.availableUntilCompleted and TurnedIn(quest.availableUntilCompleted(id))
    if not Readable(expired) or expired then return false end
    for _, alternative in ipairs(quest.exclusiveTo and quest.exclusiveTo(id) or EMPTY) do
        if Started(alternative) then return false end
    end
    return true
end

local function NonGreyUnlock(root, active, onReady)
    if not UnitClass or not UnitRace then return end
    if Locations.PrepareQuestReview(onReady) ~= "ready" then return end
    local _, class = UnitClass("player")
    local _, _, race = UnitRace("player")
    local enum = provider.Enum
    local classFlag = enum.classKeys[class] or (class == "DEATHKNIGHT" and enum.classKeys.DEATH_KNIGHT)
    local raceFlag = enum.raceMaskById and enum.raceMaskById[race]
    local queue, seen, index = {}, {[root]=true}, 1
    local function QueueChildren(id)
        for child in pairs(routeUnlocks[id] or EMPTY) do
            if not seen[child] then seen[child], queue[#queue + 1] = true, child end
        end
    end
    QueueChildren(root)
    while queue[index] do
        local id = queue[index]
        index = index + 1
        local node = reviewNodes[id]
        if node and MatchesPlayer(node.classMask, classFlag) and MatchesPlayer(node.raceMask, raceFlag)
            and (not node.classSort or node.classSort == class) and (not active or allowDungeonGoal or not node.dungeon)
            and ReachableGoal(id, pickupDifficulty.level) then
            local alreadyOpen
            for _, alt in ipairs(node.alternatives or EMPTY) do
                local met = alt > 0 and TurnedIn(alt) or alt < 0 and C_QuestLog.IsOnQuest(-alt)
                if not Readable(met) or met then alreadyOpen = true break end
            end
            if not alreadyOpen then
                local band = QuestLoomRouter.QuestDifficulty(id, Locations.QuestLevel(id), pickupDifficulty)
                if band and band ~= "grey" then return "Prerequisite for " .. node.name end
                if band == "grey" then QueueChildren(id) end
            end
        end
    end
end

local function GreyQuestReason(id, header, active, onReady)
    local name, class
    if UnitClass then name, class = UnitClass("player") end
    local key = NameKey(header)
    if LiveReviewKind(id, header) == "class" or (key and
        (key == NameKey("Class") or key == NameKey(_G.CLASS) or key == NameKey(name) or key == NameKey(class))) then
        return "Class quest"
    end
    if LoadProvider() then
        local enum = provider.Enum or EMPTY
        local category = QuestArea(id)
        local classKey = class == "DEATHKNIGHT" and "DEATH_KNIGHT" or class
        local sort = enum.sortKeys and (enum.sortKeys[classKey] or enum.sortKeys[class])
        if (sort and category == sort) or (reviewNodes and reviewNodes[id] and reviewNodes[id].classQuest) then
            return "Class quest"
        end
        PreparePickupProfessions()
        if category and (category == (enum.sortKeys or EMPTY).CAMPING or professionSorts[category])
            or (provider.Quest.requiredSkill and UncheckedGate(provider.Quest.requiredSkill(id))) then
            return "Profession quest"
        end
    end
    local gear = addon.GearPlanner
    if gear then
        rewardUpgrade = rewardUpgrade or gear.RewardUpgradeCheck(pickupDifficulty.level, RequestReward)
        local upgrade
        local nativeReady = active and gear.VisitNativeQuestRewards and gear.VisitNativeQuestRewards(id, function(itemID)
            upgrade = upgrade or rewardUpgrade(itemID)
        end)
        if not upgrade and not nativeReady and Locations.PrepareGear(onReady) == "ready" then
            for _, itemID in ipairs(gearRewards[id] or EMPTY) do
                upgrade = rewardUpgrade(itemID)
                if upgrade then break end
            end
        end
        if upgrade then return "Gear upgrade · " .. upgrade end
    end
    -- An available prerequisite can lead to a dungeon pickup even if
    -- accepted quests are currently being routed outdoors only.
    return NonGreyUnlock(id, active, onReady)
end

function Locations.RouteQuestReason(id, band, header, active, onReady)
    if pickupCeiling then return QuestLoomRouter.WithinDifficulty(band, pickupCeiling) end
    if band ~= "grey" then return true end
    if not pickupReasons then Locations.BeginPickupPass() end
    if pickupReasons[id] == nil then
        pickupDifficulty = pickupDifficulty or QuestLoomRouter.DifficultyContext()
        pickupReasons[id] = GreyQuestReason(id, header, active, onReady) or false
    end
    return pickupReasons[id]
end

local function PossiblePickup(id, onReady)
    local band = QuestLoomRouter.QuestDifficulty(id, Locations.QuestLevel(id), pickupDifficulty or QuestLoomRouter.DifficultyContext())
    return Locations.RouteQuestReason(id, band, nil, false, onReady)
end

-- Also used to check quest offers at a destination in a different zone.
-- Yield every eligible giver location so a closer alternate can't hide a hub.
function Locations.VisitPickupPoints(mapID, canInclude, onReady, visit, projected, candidates, explicit)
    if not LoadProvider() then return end
    local map = C_Map.GetMapInfo(mapID)
    if not map or not (Enum and Enum.UIMapType) or map.mapType ~= Enum.UIMapType.Zone then return end
    if not indexed then
        BuildPickupIndex(onReady)
        return
    end

    local _, _, raceID = UnitRace("player")
    local _, classFile = UnitClass("player")
    local level, faction, now = UnitLevel("player"), UnitFactionGroup("player"), GetTime()
    if not Readable(level) or type(level) ~= "number" or level < 1 then return end
    local race = provider.Enum.raceMaskById[raceID]
    local classKey = classFile == "DEATHKNIGHT" and "DEATH_KNIGHT" or classFile
    local class = provider.Enum.classKeys[classKey] or provider.Enum.classKeys[classFile]
    local sorts = provider.Enum.sortKeys or EMPTY
    local classSort = sorts[classKey] or sorts[classFile] or (classFile == "MONK" and -1004)
    PreparePickupProfessions()
    local locations = startsByMap[mapID] or EMPTY
    for id in pairs(candidates or locations) do
        local location = locations[id]
        local category = location and provider.Quest.zoneOrSort(id)
        local skill = professionSorts[category]
        if category and (category > 0 or category == classSort or category == sorts.CAMPING
            or (skill and HasSkill(skill, 1))) and canInclude(id, dungeons[category] ~= nil) then
            local book = addon.LibraryBooks and addon.LibraryBooks.ItemID(id)
            local item = book or location.handInItem
            local handIn = item and WatchItem(watchedPickupItems, item)
            if handIn then
                for npc in pairs(location.handInNPCs or EMPTY) do handIn.givers[npc] = true end
            end
            local carried = handIn and handIn.carried
            local reason = CanSuggest(id, level, race, class, watchedPickupItems, carried, projected)
                and (not projected or not CanSuggest(id, level, race, class, watchedPickupItems, carried))
                and (explicit or PossiblePickup(id, onReady))
            if reason then
                for _, point in ipairs(location.points) do
                    local hasAccess = true
                    if book then
                        hasAccess = Locations.BookPickupAvailable(id, point.giver)
                    elseif handIn and point.npcID then
                        hasAccess = handIn.carried or not location.handInNPCs[point.npcID]
                    elseif handIn then
                        hasAccess = not handIn.carried
                    end
                    if hasAccess and (projected or (observedGivers[point.giver] or 0) <= now)
                        and GiverMatchesFaction(point, faction) then
                        visit(id, point, dungeons[category] ~= nil, type(reason) == "string" and reason or nil)
                    end
                end
            end
        end
    end
end

-- Only inspect the chosen dungeon's indexed starts. A deliberate pickup
-- can include grey quests, but must still pass the character and chain gates.
function Locations.VisitDungeonPickups(key, canInclude, onReady, visit)
    if not LoadProvider() or not provider.Quest.GetAllIds then return "Quest pickups require QuestieDB or ForeverDB." end
    if not indexed then
        BuildPickupIndex(onReady)
        return "Looking up quest givers…"
    end
    for mapID, ids in pairs(dungeonStarts[key] or EMPTY) do
        Locations.VisitPickupPoints(mapID, canInclude, onReady, function(id, point)
            visit(id, point, provider.Quest.name(id))
        end, nil, ids, true)
    end
end

-- Simulate ready hand-ins in itinerary order. A group prerequisite unlocks
-- only at its last hand-in. Never assume a predicted pickup was completed.
function Locations.ChainPickups(parents, canInclude, inRegion, onReady)
    if #parents == 0 or not LoadProvider() or not provider.Quest.GetAllIds then return EMPTY end
    if not indexed then
        BuildPickupIndex(onReady)
        return EMPTY
    end
    local projected, found, results = {}, {}, {}
    for rank, parent in ipairs(parents) do
        local id = parent.questID
        projected[id] = true
        if successors[id] then
            local map = Locations.RegionMap(parent.mapID) or parent.mapID
            Locations.VisitPickupPoints(map, function(child)
                return not found[child] and canInclude(child)
            end, onReady, function(child, point)
                -- A returning chain already visits this NPC outside the region.
                -- Project that NPC's next offer without opening other remote givers.
                if inRegion and not inRegion(point) and not (parent.returnRegion and parent.mapID == point.mapID
                    and parent.turnInGiver and parent.turnInGiver == point.giver) then return end
                local d = (parent.x - point.x)^2 + (parent.y - point.y)^2
                local offer = found[child]
                if not offer then
                    offer = { id = child, title = provider.Quest.name(child), rank = rank }
                    found[child], results[#results + 1] = offer, offer
                end
                if not offer.distance or d < offer.distance then offer.point, offer.distance = point, d end
            end, projected, successors[id])
        end
    end
    table.sort(results, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.id < b.id
    end)
    return results
end

function Locations.GetPickups(start, canInclude, onReady)
    if not LoadProvider() then return EMPTY end
    local nearest, picks = {}, {}
    Locations.VisitPickupPoints(start.mapID, canInclude, onReady, function(id, point, isDungeonQuest, reason)
        local dx, dy = start.x - point.x, start.y - point.y
        local distance = dx * dx + dy * dy
        if not nearest[id] or distance < nearest[id].distance then
            nearest[id] = { id = id, point = point, distance = distance, isDungeonQuest = isDungeonQuest, reason = reason }
        end
    end)
    for id, offer in pairs(nearest) do
        offer.title = provider.Quest.name(id)
        picks[#picks + 1] = offer
    end
    return picks
end

local function NearWaypoint(a, b, yards)
    return a and b and a.mapID == b.mapID and a.continentID and a.continentID == b.continentID
        and a.worldX and a.worldY and b.worldX and b.worldY and QuestLoomRouter.Distance(a, b) <= yards
end

-- Advance one projected hand-in, keeping a single completion set for the
-- whole chain. Only count quests that become eligible at this step.
local function VisitUnlocks(questIDs, completed, canInclude, visit, mode)
    if not indexed then return end
    local _, _, raceID = UnitRace("player")
    local _, classFile = UnitClass("player")
    local level = UnitLevel("player")
    if not Readable(level) or type(level) ~= "number" or level < 1 then return end
    local race, class = provider.Enum.raceMaskById[raceID], provider.Enum.classKeys[classFile]
    local follows = {}
    for _, parent in ipairs(questIDs) do
        for id in pairs(successors[parent] or EMPTY) do
            if not completed[id] and canInclude(id)
                and not CanSuggest(id, level, race, class, watchedPickupItems, false, completed, mode) then
                follows[id] = true
            end
        end
    end
    for _, id in ipairs(questIDs) do completed[id] = true end
    for id in pairs(follows) do
        if not completed[id] and CanSuggest(id, level, race, class, watchedPickupItems, false, completed, mode) then
            visit(id)
        end
    end
end

-- An actual choice needs player input before either branch can affect ordering.
local function NextUnlock(questIDs, completed, canInclude, mode)
    local child, ambiguous
    VisitUnlocks(questIDs, completed, canInclude, function(id)
        if child then ambiguous = true end
        child = id
    end, mode)
    if not ambiguous then return child end
end

-- A DB unlock can affect planning. It remains a possible offer until the
-- game confirms it. Only known short deliveries are scored for their XP.
function Locations.QuickHubPickups(ready, pickups, makePosition, canInclude, onReady)
    if not LoadProvider() then return EMPTY end
    if not indexed then BuildPickupIndex(onReady) end
    local router, quest = QuestLoomRouter, provider.Quest
    local results, seen = {}, {}
    local function Add(anchor, id, at, unlock, confirmed)
        if seen[id] or not canInclude(id) or not NearWaypoint(anchor, at, 125) then return end
        local category, objectives = quest.zoneOrSort(id), quest.objectives(id)
        if not category or category <= 0 or dungeons[category] or type(objectives) ~= "table"
            or next(objectives) ~= nil then return end
        local giver = Locations.FindTurnIn(id, at, makePosition)
        local finish = giver and makePosition(giver.mapID, giver.x, giver.y)
        if not NearWaypoint(at, finish, 455) then return end
        local xp = router.RewardXP(id)
        if not xp or xp <= 0 then return end
        seen[id] = true
        results[#results + 1] = { anchor = anchor, start = at, finish = finish,
            title = quest.name(id), xp = xp, unlock = unlock, confirmed = confirmed }
    end
    for _, pickup in ipairs(pickups) do
        if pickup.kind == "pickup" then
            for _, anchor in ipairs(ready) do Add(anchor, pickup.questID, pickup, false, true) end
        end
    end
    for _, anchor in ipairs(ready) do
        VisitUnlocks({anchor.questID}, {}, canInclude, function(id)
            local entries = startsByMap[anchor.mapID] and startsByMap[anchor.mapID][id]
            if entries and not seen[id] and PossiblePickup(id, onReady) then
                for _, point in ipairs(entries.points) do
                    if point.npcID and GiverMatchesFaction(point, UnitFactionGroup("player")) then
                        Add(anchor, id, makePosition(point.mapID, point.x, point.y), true, false)
                    end
                end
            end
        end)
    end
    return results
end

local objectiveTypes = { "monster", "object", "item" }

-- Conversations sometimes use kill credit. Check the actual instruction
-- before treating a creature as a combat target. Item drops keep their source.
function Locations.ObjectiveAction(kind, text)
    if not Readable(kind) or kind == "item" then return end
    if kind == "object" or kind == "interact" or kind == "gameobject" then return "interact" end
    if kind == "talk" or kind == "talkto" or kind == "talkTo" or kind == "speak" or kind == "gossip" then
        return "talk"
    end
    if not Readable(text) or type(text) ~= "string" then return end
    text = text:lower():gsub("^%s*%d+%s*/%s*%d+%s*", "")
    if text:match("^speak to ") or text:match("^speak with ") or text:match("^talk to ")
        or text:match("^talk with ") or text:match("^converse with ") or text:match("^report to ")
        or text:match("%f[%a]spoken to%f[%A]") or text:match("%f[%a]spoken with%f[%A]")
        or text:match("%f[%a]talked to%f[%A]") or text:match("%f[%a]talked with%f[%A]") then
        return "talk"
    end
    if text:match("^interact with ") or text:match("%f[%a]interacted with%f[%A]") then return "interact" end
end

local function ObjectiveStatus(native, kind, group, onlyGroup)
    local matchingRows, matchingNames = 0, 0
    local typePending, namePending = false, false
    local name = group.name and group.name:lower()
    local description = group.text and group.text ~= "" and group.text:lower()
    local matchingIndex, namedIndex
    for index, row in ipairs(native) do
        local kindValue, text, finished = row.type, row.text, row.finished
        if not issecretvalue or not (issecretvalue(kindValue) or issecretvalue(text) or issecretvalue(finished)) then
            -- Preserve the database source type even for a conversation
            -- credited as a kill. Only translate types without a direct group.
            if kindValue == "killcredit" then
                kindValue = "monster"
            elseif kindValue ~= "monster" and kindValue ~= "object" and kindValue ~= "item" then
                local action = Locations.ObjectiveAction(kindValue, text)
                if action then kindValue = action == "talk" and "monster" or "object" end
            end
            if kindValue == kind then
                matchingRows = matchingRows + 1
                matchingIndex = index
                local pending = finished == false
                if finished == nil then
                    local have, need = QuestLoomRouter.ObjectiveProgress(row)
                    pending = have and need and have < need or false
                end
                typePending = typePending or pending
                text = type(text) == "string" and text:lower()
                if text and ((name and text:find(name, 1, true)) or (description and text:find(description, 1, true))) then
                    matchingNames = matchingNames + 1
                    namedIndex = index
                    namePending = namePending or pending
                end
            end
        end
    end
    if matchingNames > 0 then return namePending, matchingNames == 1 and namePending, namedIndex end
    return matchingRows == 0 or typePending, onlyGroup and matchingRows == 1 and typePending, matchingIndex
end

local function GroupAction(kind, group, row)
    if kind == 2 then return "interact" end
    if kind == 1 then
        return (row and Locations.ObjectiveAction(row.type, row.text)) or Locations.ObjectiveAction(nil, group.text)
    end
end

local function ObjectiveGroups(objectives)
    local groups = { {}, {}, {} }
    local sharedRoots = {}
    for _, credit in ipairs(objectives[5] or EMPTY) do
        local mobs, root, description = credit[1], credit[2], credit[3]
        if mobs and #mobs > 0 then
            if root then sharedRoots[root] = true end
            local name = root and provider.Npc.name(root) or provider.Npc.name(mobs[1])
            groups[1][#groups[1] + 1] = { name = name, text = description, sources = { mobs }, sharedCredit = true }
        end
    end
    for kind = 1, 3 do
        local entity = kind == 1 and provider.Npc or kind == 2 and provider.Object or provider.Item
        for _, objective in ipairs(objectives[kind] or EMPTY) do
            local id = objective[1]
            if kind ~= 1 or not sharedRoots[id] then
                local sources = kind == 3 and { entity.npcDrops(id), entity.objectDrops(id) } or { [kind] = { id } }
                local group = { id = id, name = entity.name(id), text = objective[2], sources = sources }
                groups[kind][#groups[kind] + 1] = group
            end
        end
    end
    return groups
end

-- Only a synchronous route rebuild opts into sharing live log reads.
-- Long-lived map passes must still see changes to progress immediately.
local function ObjectiveRows(id, pass)
    local rows = pass and pass.rows
    if rows and rows[id] then return rows[id] end
    local native = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    if not Readable(native) or type(native) ~= "table" or (_G.issecrettable and _G.issecrettable(native)) then return end
    if rows then rows[id] = native end
    return native
end

local function RecordedGroups(id, pass)
    local groups = pass and pass.groups
    if groups and groups[id] then return groups[id] end
    -- The tracker carries only static descriptions used on the previous
    -- draw. Match them against fresh progress and map data every time.
    local previous = pass and pass.previousGroups
    if groups and previous and previous[id] then
        groups[id] = previous[id]
        return groups[id]
    end
    local objectives = provider.Quest.objectives(id)
    if not objectives then return end
    local result = ObjectiveGroups(objectives)
    if groups then groups[id] = result end
    return result
end

-- A game pin may mark a camp rather than a particular dropper. Pick one
-- representative near that pin for display only. Reuse the bounded spawn
-- cache and avoid projecting an entire zone or running a new farming sweep.
local staticPass = {sources = EMPTY}
local function NearbyDropper(sources, point)
    if not point.mapID or not point.x or not point.y then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if not Readable(faction) then faction = nil end
    local best, distance
    for _, site in ipairs(EntityLocations(sources, nil, point.mapID, staticPass)) do
        -- Zone maps are 3:2. Limit the search to 3% of the map width.
        local dx, dy = site.x - point.x, (site.y - point.y) * 2 / 3
        local d = dx * dx + dy * dy
        if d <= .03 * .03 and (not distance or d < distance)
            and not (site.faction and site.faction ~= "AH" and GiverMatchesFaction(site, faction)) then
            best, distance = site.npcID, d
        end
    end
    return best
end

function Locations.QuestNPC(id, action, point)
    if not id or not LoadProvider() then return end
    local db, sources, item = provider.Quest
    if action == "pickup" or action == "turnIn" then
        local lookup = action == "pickup" and db.startedBy or action == "turnIn" and db.finishedBy
        sources = lookup and lookup(id)
    elseif action == "objective" and db.objectives then
        local native = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
        if not Readable(native) or type(native) ~= "table" then return end
        local pending = 0
        for _, row in ipairs(native) do
            if not Readable(row.finished) then return end
            if not row.finished then pending = pending + 1 end
        end
        if pending ~= 1 then return end
        local objectives = db.objectives(id)
        if not objectives then return end
        for kind, groups in ipairs(ObjectiveGroups(objectives)) do
            for _, group in ipairs(groups) do
                local _, matched = ObjectiveStatus(native, objectiveTypes[kind], group, #groups == 1)
                if matched then
                    if sources then return end
                    sources, item = group.sources, kind == 3
                end
            end
        end
    end
    if not sources or (sources[2] and next(sources[2])) or (sources[3] and next(sources[3])) then return end
    if not sources[1] or #sources[1] == 0 then return end
    if #sources[1] == 1 then return sources[1][1] end
    if point and item then return NearbyDropper(sources, point) end
end

function Locations.CreatureName(id)
    if id and LoadProvider() and provider.Npc and provider.Npc.name then return provider.Npc.name(id) end
end

function Locations.CreatureSpecialty(id)
    if id and LoadProvider() and provider.Npc and provider.Npc.subName then return provider.Npc.subName(id) end
end

local lootRankOrder = {[3] = 1, [2] = 2, [4] = 3, [1] = 4}
local function SortLootUnits(units)
    table.sort(units, function(a, b)
        local x, y = lootRankOrder[a.rank] or 5, lootRankOrder[b.rank] or 5
        if x ~= y then return x < y end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return units
end

local function LootUnit(kind, id)
    if availability.BetaSource(kind, id) then return end
    local npc = kind == 1
    local entity = npc and provider.Npc or provider.Object
    if not entity then return end
    local name = entity.name and entity.name(id)
    local key = (npc and "npc:" or "object:") .. id
    return {key = key, kind = kind, id = id, name = name or (npc and "Creature " or "Object ") .. id,
        rank = npc and entity.rank and entity.rank(id) or nil, questItems = {},
        minLevel = npc and entity.minLevel and entity.minLevel(id) or nil,
        maxLevel = npc and entity.maxLevel and entity.maxLevel(id) or nil}
end

function Locations.ObservedLootUnit(id, name, rank, level)
    local unit = LoadProvider() and LootUnit(1, id)
        or {key = "npc:" .. id, kind = 1, id = id, name = "Creature " .. id, questItems = {}}
    unit.name, unit.rank, unit.searchLoot = name or unit.name, rank or unit.rank, true
    if level then unit.minLevel, unit.maxLevel = level, level end
    return unit
end

function Locations.LootItemName(id)
    local name = LoadProvider() and provider.Item and provider.Item.name and provider.Item.name(id)
    if not name and C_Item and C_Item.GetItemInfo then name = C_Item.GetItemInfo(id) end
    return Readable(name) and name or ("Item " .. id)
end

function Locations.QuestLootUnits(id, action, native)
    if not LoadProvider() then return end
    local units, known = {}, {}
    local function Add(sources, role, requiredItem)
        for kind = 1, 2 do
            for _, source in ipairs(sources and sources[kind] or EMPTY) do
                local key = (kind == 1 and "npc:" or "object:") .. source
                local unit = known[key]
                if not unit then
                    unit = LootUnit(kind, source)
                    if unit then known[key], units[#units + 1] = unit, unit end
                end
                if unit then
                    if requiredItem then unit.questItems[requiredItem] = true end
                    unit.role = unit.role or role
                    if role == "Objective" then unit.searchLoot = true end
                end
            end
        end
    end
    local db = provider.Quest
    if action == "pickup" or action == "turnIn" then
        local giver = action == "pickup" and db.startedBy or action == "turnIn" and db.finishedBy
        local sources = giver and giver(id)
        Add(sources, action == "pickup" and "Quest giver" or "Turn in here")
        if action == "pickup" and sources and sources[3] and provider.Item then
            for _, itemID in ipairs(sources[3]) do
                local item = provider.Item
                Add({item.npcDrops and item.npcDrops(itemID), item.objectDrops and item.objectDrops(itemID)},
                    "Objective", itemID)
            end
        end
    elseif db.objectives then
        local objectives = db.objectives(id)
        if native == nil then native = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id) end
        if not Readable(native) or type(native) ~= "table" then native = EMPTY end
        if objectives then
            for kind, groups in ipairs(ObjectiveGroups(objectives)) do
                for _, group in ipairs(groups) do
                    if ObjectiveStatus(native, objectiveTypes[kind], group, #groups == 1) then
                        Add(group.sources, "Objective", kind == 3 and group.id or nil)
                    end
                end
            end
        end
    end
    return SortLootUnits(units)
end

-- Bound the batch and wall-clock time for optional full-provider lookups.
local function ScanProviderIDs(getIDs, current, read, done, label)
    local ids, cursor
    local function Batch()
        if not current() then return end
        if not ids then ids, cursor = getIDs() or EMPTY, 1 end
        local last = math.min(cursor + 199, #ids)
        local clock = GetTimePreciseSec
        local deadline = clock and clock() + .002
        while cursor <= last do
            read(ids[cursor])
            cursor = cursor + 1
            if deadline and cursor % 16 == 0 and clock() >= deadline then break end
        end
        if cursor <= #ids then C_Timer.After(.01, Batch) else done() end
    end
    if addon.Profiler then Batch = addon.Profiler.Wrap(label or "Loot lookup slice", Batch) end
    C_Timer.After(0, Batch)
end

local recipeVendors, recipeListeners, recipeItems
-- Gor'mak remains a regular vendor. Catalog entries use NPC IDs and
-- merchant visits use giver keys, including visits saved before this filter.
local GORMAK = 248197
local GORMAK_GIVER = "1:" .. GORMAK
function Locations.ExcludedRecipeVendor(id)
    return id == GORMAK or id == GORMAK_GIVER
end

-- Nyalah Brightfire's Brilliant Smallfish listing is absent from the Forever item-to-vendor index.
-- https://questing.wiki/wow-forever/npcs/257006/?inventory=6325
local extraRecipeSellers = { [6325] = 257006 }
-- Vayn Moongaze's Nightclaw plans and patterns have item records without seller links.
-- https://www.wow-professions.com/forever/npc/vayn-moongaze
local VAYN_MOONGAZE, NIGHTCLAW_DRUIDS = 254151, 2758
local honoredNightclawRecipes = {
    [276928] = true, [276932] = true, [276934] = true, [276938] = true, [276940] = true, [276944] = true,
    [276946] = true, [276950] = true, [276952] = true, [276956] = true, [276958] = true, [276962] = true,
    [276964] = true, [276968] = true, [276970] = true, [276974] = true,
}
for id = 276928, 276975 do extraRecipeSellers[id] = VAYN_MOONGAZE end

function Locations.RecipeSpell(itemID)
    local item = LoadProvider() and provider.Item
    if item and item.teachesSpell then return item.teachesSpell(itemID) end
end

function Locations.RecipeVendorStanding(giver, itemID)
    if giver == "1:" .. VAYN_MOONGAZE and extraRecipeSellers[itemID] == VAYN_MOONGAZE then
        return NIGHTCLAW_DRUIDS, honoredNightclawRecipes[itemID] and 6 or 5
    end
end

function Locations.GetRecipeVendors(maps, onReady)
    if not LoadProvider() then return EMPTY end
    local item, npc = provider.Item, provider.Npc
    if not (item and item.GetAllIds and item.class and item.subClass and item.name) then return EMPTY end
    if recipeVendors then
        local sites, faction = {}, UnitFactionGroup("player")
        for mapID in pairs(maps) do
            for _, site in ipairs(recipeVendors[mapID] or EMPTY) do
                if GiverMatchesFaction(site, faction) then sites[#sites + 1] = site end
            end
        end
        return sites
    end
    if recipeListeners then
        if onReady then recipeListeners[onReady] = true end
        return
    end
    recipeListeners = {}
    if onReady then recipeListeners[onReady] = true end
    local skills, sellers, byMap, items = addon.ProfessionKnowledge.RecipeSkills, {}, {}, {}
    local canMapVendors = npc and npc.name and npc.spawns and npc.friendlyToFaction
    ScanProviderIDs(item.GetAllIds, function() return true end, function(id)
        if item.class(id) ~= 9 then return end
        local skill = skills[item.subClass(id)]
        if not skill then return end
        local name = item.name(id)
        if not name or name == "" then return end
        local spell = item.teachesSpell and item.teachesSpell(id)
        local recipe = { id = id, name = name, skill = skill, spell = spell }
        -- Reuse this sliced pass for scrolls that only drop or come from quests.
        -- Only match localized names when the provider lacks a taught spell.
        local key = spell and spell > 0 and spell or skill .. ":" .. addon.ProfessionKnowledge.ShortRecipeName(name)
        local list = items[key] or {}
        list[#list + 1], items[key] = recipe, list
        if not canMapVendors then return end
        local vendors, extra = item.vendors and item.vendors(id), extraRecipeSellers[id]
        if not vendors and not extra then return end
        local function AddSeller(npcID)
            if Locations.ExcludedRecipeVendor(npcID) then return end
            local sites = sellers[npcID]
            if not sites then
                sites = EntityLocations({ { npcID } })
                local seller = npc.name(npcID)
                for _, site in ipairs(sites) do
                    if site.faction and seller and seller ~= "" then
                        site.name, site.recipes = seller, {}
                        local sitesOnMap = byMap[site.mapID] or {}
                        sitesOnMap[#sitesOnMap + 1], byMap[site.mapID] = site, sitesOnMap
                    end
                end
                sellers[npcID] = sites
            end
            for _, site in ipairs(sites) do
                if site.recipes then site.recipes[#site.recipes + 1] = recipe end
            end
        end
        for _, npcID in ipairs(vendors or EMPTY) do
            AddSeller(npcID)
            if npcID == extra then extra = nil end
        end
        if extra then AddSeller(extra) end
    end, function()
        local listeners = recipeListeners
        recipeVendors, recipeListeners, recipeItems = byMap, nil, items
        for listener in pairs(listeners) do listener() end
    end, "QuestieDB recipe vendor index slice")
end

-- Resolve spawns only for the selected recipe. World drops can list hundreds
-- of creatures, so give a bounded set of examples, one point per source.
function Locations.RecipeSources(spell, skill, name, onReady)
    if not recipeItems and not Locations.GetRecipeVendors(EMPTY, onReady) then return nil, "loading" end
    if not recipeItems then return EMPTY, "unavailable" end
    local matches = recipeItems[spell] or recipeItems[skill .. ":" .. addon.ProfessionKnowledge.ShortRecipeName(name)]
    local item, quest, faction = provider.Item, provider.Quest, UnitFactionGroup("player")
    local results = {}
    for _, recipe in ipairs(matches or EMPTY) do
        local id, sources = recipe.id, {}
        local function MapSource(label, entities, friendly)
            local best, mapped
            local supported = { provider.Npc and provider.Npc.spawns and entities[1],
                provider.Object and provider.Object.spawns and entities[2] }
            for _, point in ipairs(EntityLocations(supported)) do
                mapped = true
                if (not friendly or GiverMatchesFaction(point, faction)) and (not best or point.mapID < best.mapID) then
                    best = point
                end
            end
            if best or not mapped then
                sources[#sources + 1] = { label = label, point = best }
            end
        end
        for _, qid in ipairs(item.questRewards and item.questRewards(id) or EMPTY) do
            local title = quest and quest.name and quest.name(qid) or ("Quest " .. qid)
            local starters = quest and quest.startedBy and quest.startedBy(qid)
            if starters and (starters[1] or starters[2]) then
                MapSource("Quest · " .. title, starters, true)
            else
                sources[#sources + 1] = { label = "Quest · " .. title }
            end
        end
        local function Drops(kind, ids, entity)
            if not (entity and entity.spawns) then return end
            for index, source in ipairs(ids or EMPTY) do
                if index > 8 then break end
                if not availability or not (availability.BetaSource(kind, source) or availability.Egg(kind, source)) then
                    local label = entity.name and entity.name(source) or ("Source " .. source)
                    MapSource("Possible drop · " .. label, { [kind] = { source } })
                end
            end
        end
        Drops(1, item.npcDrops and item.npcDrops(id), provider.Npc)
        Drops(2, item.objectDrops and item.objectDrops(id), provider.Object)
        local extra = extraRecipeSellers[id]
        local function Vendor(npcID)
            if Locations.ExcludedRecipeVendor(npcID) then return end
            local npc = provider.Npc
            if npc and npc.name and npc.spawns and not legacySupplyOfficers[npcID] then
                MapSource("Vendor · " .. (npc.name(npcID) or npcID), { { npcID } }, true)
            end
        end
        for _, npcID in ipairs(item.vendors and item.vendors(id) or EMPTY) do
            Vendor(npcID)
            if npcID == extra then extra = nil end
        end
        if extra then Vendor(extra) end
        results[#results + 1] = { id = id, name = recipe.name, sources = sources }
    end
    return results
end

local function HasLootSpawns(entity)
    return entity and entity.GetAllIds and (entity.zoneID or entity.spawns)
end

-- Some bosses have loot but no dungeon spawn coordinates in QuestieDB.
-- Include them in the drop search without inventing gear waypoints.
local additionalBosses = {
    uldaman = { [7228]=true },
    excavationsitewetlands = { [260322]=true },
    cityofdalaran = { [245999]=true, [246008]=true, [246003]=true, [247032]=true },
    drownedcity = { [260243]=true, [263886]=true },
    shapersterrace = { [261809]=true, [261974]=true, [262081]=true, [262297]=true, [272561]=true, [261993]=true },
}

local function ScanLootSpawns(entity, kind, areas, units, current, done, bosses, filter)
    if not HasLootSpawns(entity) or not next(areas) then
        done()
        return
    end
    ScanProviderIDs(entity.GetAllIds, current, function(id)
        if filter and not filter(entity, id) then return end
        local matched = (bosses and bosses[id]) or (entity.zoneID and areas[entity.zoneID(id)])
        if not matched and entity.inAreas then
            matched = entity.inAreas(id,areas)
        elseif not matched and entity.spawns then
            for area in pairs(entity.spawns(id) or EMPTY) do
                if areas[area] then matched = true break end
            end
        end
        if matched then
            local unit = LootUnit(kind, id)
            if unit then unit.searchLoot, units[#units + 1] = true, unit end
        end
    end, done)
end

local function IsChest(entity, id)
    if addon.DungeonChestNames and addon.DungeonChestNames[id] then return true end
    local name = entity.name and entity.name(id)
    if not name then return false end
    name = name:lower()
    return name:match("chest$") or name:match("coffer$") or name:match("strongbox$") or name:match("cache$")
end

function Locations.ScanDungeonLootUnits(key, uiMapID, current, done)
    if not LoadProvider() or not HasLootSpawns(provider.Npc) then return false end
    local areas, units = {}, {}
    for area, dungeon in pairs(dungeonAreas) do
        if dungeon == key then areas[area] = true end
    end
    local floors = Locations.DungeonMaps(key)
    if uiMapID and MapDungeon(uiMapID, key) then floors[#floors+1] = uiMapID end
    for _, floor in ipairs(floors) do
        if provider.bossItems then areas[-floor] = true end
        for area, mapID in pairs(areaMaps) do
            if mapID == floor then areas[area] = true end
        end
    end
    local function Finish() done(SortLootUnits(units)) end
    ScanLootSpawns(provider.Npc, 1, areas, units, current, function()
        if #floors == 0 then Finish() return end
        ScanLootSpawns(provider.Object, 2, areas, units, current, Finish, nil, IsChest)
    end, additionalBosses[key])
    return true
end

local lootRegions = {}

function Locations.ScanAreaLootUnits(uiMapID, current, done)
    if not LoadProvider() or not (HasLootSpawns(provider.Npc) or HasLootSpawns(provider.Object)) then return false end
    local areas, units = {}, {}
    local function Finish()
        if current() then done(SortLootUnits(units)) end
    end
    if provider.bossItems and uiMapID then areas[-uiMapID] = true end
    for area, mapID in pairs(areaMaps) do
        local zone = lootRegions[mapID]
        if zone == nil then
            zone = Locations.RegionMap(mapID) or false
            lootRegions[mapID] = zone
        end
        if mapID == uiMapID or zone == uiMapID then areas[area] = true end
    end
    ScanLootSpawns(provider.Npc, 1, areas, units, current, function()
        ScanLootSpawns(provider.Object, 2, areas, units, current, Finish)
    end)
    return true
end

local dropRates, dropCorrections
local function DropChance(item, npc, forQuest)
    dropCorrections = dropCorrections or provider.Support.Get("QuestieItemDropCorrections") or EMPTY
    local forever = dropCorrections.Forever and dropCorrections.Forever[item]
    local era = dropCorrections.Era and dropCorrections.Era[item]
    local rate = forever and forever[npc]
    if forQuest and rate ~= 0 and provider.neededChance then
        local needed = provider.neededChance(npc,item)
        if needed then return needed, false end
    end
    local classic = not rate
    if not rate then rate = era and era[npc] end
    local keys = provider.Enum and provider.Enum.dropCorrectionKeys
    if not rate or (keys and rate == keys.WOWHEAD) then
        if not dropRates then
            local source = provider.Support.Get("QuestieClassicItemDrops")
            dropRates = ReadSupportTable(source and source.wowheadData) or EMPTY
        end
        rate, classic = dropRates[item] and dropRates[item][npc], true
    end
    if type(rate) == "number" and rate >= 0 then return math.min(1, rate / 100), classic end
end

-- Restrict supplemental rates to loot browsing and gear comparisons. Generic
-- corpse samples cannot measure quest eligibility for XP sweep estimates.
function Locations.DropLookup()
    local fallback
    return function(kind, source, item)
        local chance, classic
        if kind == 1 and provider then
            chance, classic = DropChance(item, source)
            if chance == 0 and not classic then return {chance=0,classic=false} end
        end
        if addon.DropRates then
            fallback = fallback or addon.DropRates.ForScan()
            local sample = fallback(kind,source,item)
            if sample and (sample.sample or not chance) then return sample end
        end
        if chance then return {chance=chance, classic=classic} end
    end
end

function Locations.ScanUnitDrops(units, current, done)
    local item = LoadProvider() and provider.Item
    local indexedItems = item and item.GetAllIds and item.npcDrops
    if not indexedItems and not addon.DropRates then return false end
    local wanted, loot = {{}, {}}, {}
    for _, unit in ipairs(units) do
        if unit.searchLoot then
            local drops = {}
            for id in pairs(unit.questItems) do drops[id] = true end
            wanted[unit.kind][unit.id], loot[unit.key] = drops, drops
        end
    end
    if not next(loot) then done(loot) return true end
    local rate = Locations.DropLookup()
    local function AddItems(npc)
        local drops = wanted[1][npc]
        local function Add(id)
            if type(id) == "number" and id > 0 and not availability.BetaItem(id) and not drops[id] then
                drops[id] = rate(1,npc,id) or true
            end
        end
        for _, id in ipairs(provider and provider.bossItems and provider.bossItems[npc] or EMPTY) do Add(id) end
        if addon.DropRates then addon.DropRates.VisitItems(npc,Add) end
    end
    if not indexedItems then
        local found = false
        for npc, drops in pairs(wanted[1]) do
            if not current() then return false end
            AddItems(npc)
            if next(drops) then found = true end
        end
        if found then done(loot) end
        return found
    end
    local function Supplement()
        if not addon.DropRates or not next(wanted[1]) then done(loot) return end
        local function IDs()
            local ids = {}
            for npc in pairs(wanted[1]) do ids[#ids+1] = npc end
            return ids
        end
        ScanProviderIDs(IDs, current, AddItems, function() done(loot) end)
    end
    local getters = {item.npcDrops, item.objectDrops}
    ScanProviderIDs(item.GetAllIds, current, function(itemID)
        if availability.BetaItem(itemID) then return end
        for kind, lookup in ipairs(wanted) do
            if getters[kind] and next(lookup) then
                for _, source in ipairs(getters[kind](itemID) or EMPTY) do
                    local drops = lookup[source]
                    if drops then drops[itemID] = rate(kind, source, itemID) or true end
                end
            end
        end
    end, Supplement)
    return true
end

-- A completed A -> B delivery followed by B -> A is still a return
-- trip after a reload. Require the same two givers in opposite roles.
local function ReverseDelivery(id, inRegion)
    local quest = provider.Quest
    if not quest.finishedBy or not quest.objectives or next(quest.objectives(id) or EMPTY) then return end
    local row = quest.GetAll(id, START_FIELDS)
    if not row then return end
    local faction, sources = UnitFactionGroup("player"), {}
    local function CommonGiver(a, b, localOnly)
        if not a or not b then return end
        local matches = {}
        for _, point in ipairs(EntityLocations(a, sources)) do
            if GiverMatchesFaction(point, faction) and (not not inRegion(point)) == localOnly then
                matches[point.giver] = true
            end
        end
        for _, point in ipairs(EntityLocations(b, sources)) do
            if matches[point.giver] then return true end
        end
    end
    for _, list in ipairs({row[3] or EMPTY, row[4] or EMPTY, priorSteps[id] or EMPTY}) do
        for _, parent in ipairs(list) do
            local done = parent > 0 and TurnedIn(parent)
            if Readable(done) and done and CommonGiver(row[1], quest.finishedBy(parent), true) then
                local previous = quest.GetAll(parent, START_FIELDS)
                if previous and CommonGiver(previous[1], quest.finishedBy(id), false) then return true end
            end
        end
    end
end

-- Only real future stops count. A quest category or a starting NPC back
-- home on the current step is not evidence of a return trip.
function Locations.ChainReturns(id, inRegion, onReady, objective)
    if not LoadProvider() or not provider.Quest.GetAllIds or not provider.Quest.GetAll then return false end
    if not indexed then BuildPickupIndex(onReady) return false end
    if not objective and ReverseDelivery(id, inRegion) then return true end
    local faction, db = UnitFactionGroup("player"), provider.Quest
    local sources = {}
    local function Local(entities)
        for _, point in ipairs(EntityLocations(entities, sources, nil, staticPass)) do
            if GiverMatchesFaction(point, faction) and inRegion(point) then return true end
        end
    end
    -- A chain's final step can send us out for an objective and back for
    -- the hand-in. Never treat that hand-in as future work once ready.
    if objective and db.finishedBy then
        local row = db.GetAll(id, START_FIELDS)
        if row and (priorSteps[id] or successors[id] or next(row[3] or EMPTY) or next(row[4] or EMPTY))
            and Local(db.finishedBy(id)) then return true end
    end
    if not successors[id] then return false end
    local level = UnitLevel("player")
    if not Readable(level) then return false end
    -- Branches may converge on a shared successor. Inspect each quest once.
    local seen, queue, cursor = {[id]=true}, {id}, 1
    while cursor <= #queue do
        for child in pairs(successors[queue[cursor]] or EMPTY) do
            if not seen[child] then
                seen[child] = true
                if ReachableGoal(child, level) and not (db.blocked and db.blocked(child)) then
                    local row = db.GetAll(child, START_FIELDS)
                    if row then
                        if Local(row[1]) or db.finishedBy and Local(db.finishedBy(child)) then return true end
                        local objectives = db.objectives and db.objectives(child)
                        if objectives then
                            for _, groups in ipairs(ObjectiveGroups(objectives)) do
                                for _, group in ipairs(groups) do
                                    if Local(group.sources) then return true end
                                end
                            end
                        end
                        queue[#queue + 1] = child
                    end
                end
            end
        end
        cursor = cursor + 1
    end
    return false
end

-- Search once across recorded maps. Keep the best reachable site for
-- the whole quest, or one per matched log row when resolving several.
function Locations.FindObjectiveWaypoint(id, start, makePosition, cache, projected, rows)
    if not LoadProvider() or not provider.Quest.objectives then return end
    local groups = RecordedGroups(id, cache)
    if not groups then return end
    local native = rows or not projected and ObjectiveRows(id, cache) or EMPTY
    local single = #groups[1] + #groups[2] + #groups[3] == 1
    local area = QuestArea(id)
    local assignedMap = areaMaps[area]
    local targets = {}

    for kind, entries in ipairs(groups) do
        for _, group in ipairs(entries) do
            local _, matched, row = ObjectiveStatus(native, objectiveTypes[kind], group, #entries == 1)
            -- Without a live objective list, only a single recorded objective
            -- is unambiguous. Don't route to an unconfirmed stage.
            if matched or (#native == 0 and single) then
                local key = rows and row or 1
                local best = targets[key]
                local sites = EntityLocations(group.sources, cache.sources, nil, cache.sharedPositions and cache)
                if not projected then sites = AreaSites(id, sites, cache) end
                for _, point in ipairs(sites) do
                    local mapID = point.mapID
                    local mapped = cache.maps[mapID]
                    if mapped == nil then
                        mapped = C_Map.GetMapInfo(mapID) ~= nil
                        cache.maps[mapID] = mapped
                    end
                    local remote = mapped and start.inRegion and not start.inRegion(point)
                    if mapped and (not remote or start.returnChain and start.returnChain(id, true)) then
                        local position = ObjectivePosition(point, makePosition, cache)
                        if position then
                            local connected = mapID == start.mapID
                                or (position.continentID == start.continentID and position.continentID
                                    and position.worldX and position.worldY and start.worldX and start.worldY)
                            local rank = connected and 0 or mapID == assignedMap and 1 or 2
                            if remote then rank = rank + 3 end
                            local distance = connected and QuestLoomRouter.Distance(start, position) or 0
                            if not best or rank < best.rank or (rank == best.rank and
                                (distance < best.distance or (distance == best.distance and mapID < best.mapID))) then
                                best = best or {}
                                best.mapID, best.x, best.y, best.npcID = mapID, point.x, point.y, point.npcID
                                best.label, best.locationKind = group.name or group.text, GroupAction(kind, group, native[row])
                                best.rank, best.distance = rank, distance
                                targets[key] = best
                            end
                        end
                    end
                end
            end
        end
    end
    if rows then return targets end
    return targets[1]
end

-- Several droppers or spawn sites can credit the same log objective.
-- Only split rows the live log can distinguish, never one pin per spawn.
function Locations.ObjectiveTargets(id, start, project, pass)
    local rows = ObjectiveRows(id, pass)
    if not rows or #rows < 2 then return end
    local pending = {}
    for index, row in ipairs(rows) do
        if not Readable(row) or type(row) ~= "table" or (_G.issecrettable and _G.issecrettable(row)) then return end
        local have, need, _, done = QuestLoomRouter.ObjectiveProgress(row)
        if done ~= true and not (have and need and need > 0 and have >= need) then pending[#pending + 1] = index end
    end
    if #pending == 1 then return nil, pending[1] end
    if #pending == 0 then return end
    local targets = Locations.FindObjectiveWaypoint(id, start, project, pass, false, rows)
    if not targets then return end
    local matched = {}
    for _, index in ipairs(pending) do
        if targets[index] then
            targets[index].index = index
            matched[#matched + 1] = targets[index]
        end
    end
    if #matched > 0 then return matched end
end

-- Only tightly grouped sites predict a useful visit. Scattered or missing
-- locations do not prevent looking further down the quest chain.
local function FieldSite(group, makePosition)
    local sites = EntityLocations(group.sources)
    local target
    for _, site in ipairs(sites) do
        local position = makePosition(site.mapID, site.x, site.y)
        target = target or position
        if not NearWaypoint(target, position, 250) then return end
    end
    return target
end

function Locations.ChainDestinations(parent, offer, makePosition, canInclude)
    if not indexed or not provider.Quest.objectives or not provider.Quest.finishedBy then return end
    local quest = provider.Quest
    -- A single guaranteed quest item already in the bags gives no
    -- preparation benefit. Never infer ownership from a choice of rewards.
    local rewards = quest.guaranteedItems and quest.guaranteedItems(offer.id)
    if rewards and #rewards == 1 and provider.Item and provider.Item.class
        and provider.Item.class(rewards[1]) == 12 and HasCarriedItem(rewards[1]) then return end
    local at = makePosition(offer.point.mapID, offer.point.x, offer.point.y)
    if not NearWaypoint(parent, at, 125) then return end
    local giver = Locations.FindTurnIn(offer.id, at, makePosition)
    local hub = giver and makePosition(giver.mapID, giver.x, giver.y)
    local id, completed, targets = offer.id, {[parent.questID]=true}, {}
    while id do
        local objectives = quest.objectives(id)
        if objectives and next(objectives) then
            for _, groups in ipairs(ObjectiveGroups(objectives)) do
                for _, group in ipairs(groups) do
                    local site = FieldSite(group, makePosition)
                    if site then targets[#targets + 1] = site end
                end
            end
        end
        id = NextUnlock({id}, completed, canInclude, "future")
    end
    if #targets > 0 then return targets, hub or parent end
end

-- A travel quote needs each leg to be known. The initial pickup belongs
-- at the hand-in hub. Subsequent quests can take us to other hubs.
function Locations.HubFollowUpVisits(ready, makePosition, canInclude, onReady)
    if not LoadProvider() then return EMPTY end
    if not indexed then
        BuildPickupIndex(onReady)
        return EMPTY
    end
    local results, quest, included = {}, provider.Quest, {}
    local function Eligible(id)
        return not included[id] and canInclude(id) and (not pickupCeiling or PossiblePickup(id, onReady))
    end
    for _, root in ipairs(ready) do
        local anchor, parentIDs = root, root.questIDs or {root.questID}
        local chain, completed = {}, {}
        while true do
            local id = NextUnlock(parentIDs, completed, Eligible)
            if not id then break end
            local category = quest.zoneOrSort(id)
            if not category or category <= 0 or dungeons[category] or dungeonAreas[category] then break end
            local pickup = Locations.FindQuestStart(id, anchor, makePosition)
            local at = pickup and makePosition(pickup.mapID, pickup.x, pickup.y)
            if not at or (#chain == 0 and not NearWaypoint(anchor, at, 125)) then break end
            local target
            local objectives = quest.objectives(id)
            if objectives and next(objectives) then
                -- Quote the nearest known site for a single objective, without
                -- consulting live quest progress for a future quest.
                local cache = Locations.NewObjectivePass(at.mapID, makePosition)
                local point = Locations.FindObjectiveWaypoint(id, at, makePosition, cache, true)
                target = point and makePosition(point.mapID, point.x, point.y)
                if not target then break end
            end
            local giver = Locations.FindTurnIn(id, target or at, makePosition)
            local finish = giver and makePosition(giver.mapID, giver.x, giver.y)
            if not finish then break end
            included[id] = true
            chain[#chain + 1] = {id=id, start=at, target=target, finish=finish}
            anchor, parentIDs = finish, {id}
        end
        if #chain > 0 then results[root] = chain end
    end
    return results
end

-- Retain only static source maps used by this draw. A source that leaves
-- the tracker falls out on the next draw, as do failed lookups.
local function SourceMaps(kind, id, cache)
    local key = kind .. ":" .. id
    local current = cache and cache.sources
    if current and current[key] then return current[key] end
    local maps = cache and cache.previous and cache.previous[key]
    if not maps then
        local entity = kind == 1 and provider.Npc or provider.Object
        maps = ReadEntityLocations(entity, kind, id, nil, nil, true)
    end
    if current and #maps > 0 then current[key] = maps end
    return maps
end

-- An unnumbered or remote quest may have no native waypoint. Classify it
-- when its remaining DB objectives (or ready hand-in) agree on one area.
DatabaseDestination = function(id, spawnCache)
    if not LoadProvider() then return end
    local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
    local key, name
    local function Check(sources, faction)
        for kind = 1, 2 do
            for _, source in ipairs(sources and sources[kind] or EMPTY) do
                local maps = SourceMaps(kind, source, spawnCache)
                if not faction or GiverMatchesFaction(maps, faction) then
                    for _, mapID in ipairs(maps) do
                        local location, label = LocationForMap(mapID, spawnCache)
                        if location then
                            if key and key ~= location then return false end
                            key, name = location, label
                        end
                    end
                end
            end
        end
        return true
    end
    if Readable(complete) and complete == true then
        local faction = UnitFactionGroup and UnitFactionGroup("player")
        if not Readable(faction) then faction = nil end
        if provider.Quest.finishedBy and not Check(provider.Quest.finishedBy(id), faction) then return end
    elseif provider.Quest.objectives then
        local recorded = RecordedGroups(id, spawnCache)
        if not recorded then return end
        local native = ObjectiveRows(id) or EMPTY
        for kind, groups in ipairs(recorded) do
            for _, group in ipairs(groups) do
                if ObjectiveStatus(native, objectiveTypes[kind], group, #groups == 1) and not Check(group.sources) then
                    return
                end
            end
        end
    end
    return key, name
end

local pickupTargetCache = {}
local function PickupTargets(id, unfinished)
    if not unfinished and pickupTargetCache[id] then return pickupTargetCache[id] end
    local targets = {}
    local objectives = provider.Quest.objectives(id)
    if objectives then
        local native = unfinished and C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
        if not Readable(native) or type(native) ~= "table" then native = nil end
        for kind, groups in ipairs(ObjectiveGroups(objectives)) do
            for _, group in ipairs(groups) do
                if not native or ObjectiveStatus(native, objectiveTypes[kind], group, #groups == 1) then
                    for sourceKind = 1, 2 do
                        for _, source in ipairs(group.sources[sourceKind] or EMPTY) do
                            targets[(sourceKind == 1 and "npc:" or "object:") .. source] = true
                        end
                    end
                end
            end
        end
    end
    if not unfinished then pickupTargetCache[id] = targets end
    return targets
end

-- Share the time-sliced index between the gear planner and grey pickup discovery.
function Locations.PrepareGear(onReady)
    if gearDrops then return "ready" end
    if not LoadProvider() then return "unavailable" end
    local item = provider.Item
    if not (item and item.GetAllIds and item.class and item.questRewards and item.npcDrops) then return "unavailable" end
    if gearListeners then gearListeners[onReady] = true; return "loading" end
    gearListeners = { [onReady] = true }
    local ids, cursor, drops, rewards = item.GetAllIds(), 1, {}, {}
    local function Index(index, sources, itemID)
        for _, id in ipairs(sources or EMPTY) do
            local list = index[id] or {}
            index[id] = list
            list[#list + 1] = itemID
        end
    end
    local function Batch()
        local last = math.min(cursor + 199, #ids)
        for i = cursor, last do
            local id = ids[i]
            local class = item.class(id)
            if (class == 2 or class == 4) and availability.GearItem(id) then
                Index(drops, item.npcDrops(id), id)
                Index(rewards, item.questRewards(id), id)
            end
        end
        cursor = last + 1
        if cursor <= #ids then C_Timer.After(0.01, Batch); return end
        gearDrops, gearRewards = drops, rewards
        local listeners = gearListeners
        gearListeners = nil
        for callback in pairs(listeners) do callback() end
    end
    C_Timer.After(0, Batch)
    return "loading"
end

function Locations.VisitQuestGear(id, active, level, visit)
    if not gearDrops then return end
    local function Visit(items, kind, npc, npcID)
        for _, item in ipairs(items or EMPTY) do
            local required = provider.Item.requiredLevel and provider.Item.requiredLevel(item)
            if not required or required <= level then visit(item, kind, npc, npcID) end
        end
    end
    Visit(gearRewards[id], "possible")
    if active then
        local done = C_QuestLog.IsComplete(id)
        if not Readable(done) or done then return end
    end
    for key in pairs(PickupTargets(id, active)) do
        local npc = tonumber(key:match("^npc:(%d+)$"))
        if npc and gearDrops[npc] and not availability.BetaSource(1, npc) then
            Visit(gearDrops[npc], "drop", provider.Npc.name(npc) or ("NPC " .. npc), npc)
        end
    end
end

function Locations.PickupTargetMatcher(route)
    if #route == 0 or not LoadProvider() then return end
    local targets = {}
    for index = 1, math.min(3, #route) do
        local stop = route[index]
        if stop.kind == "objective" then
            for _, id in ipairs(stop.questIDs) do
                for target in pairs(PickupTargets(id, true)) do targets[target] = true end
            end
        end
    end
    if not next(targets) then return end
    return function(stop, count)
        for index = 1, count do
            for target in pairs(PickupTargets(stop.questIDs[index])) do
                if targets[target] then return true end
            end
        end
    end
end

local function MobInfo(npcID, cache)
    if not npcID then return end
    if cache[npcID] ~= nil then return cache[npcID] end
    local npc = provider.Npc
    local minimum, maximum = npc.minLevel and npc.minLevel(npcID), npc.maxLevel and npc.maxLevel(npcID)
    minimum = type(minimum) == "number" and minimum > 0 and minimum or nil
    maximum = type(maximum) == "number" and maximum > 0 and maximum or nil
    local name = npc.name(npcID)
    local mob
    if name and (minimum or maximum) then
        minimum, maximum = minimum or maximum, maximum or minimum
        minimum, maximum = math.min(minimum, maximum), math.max(minimum, maximum)
        local levels = minimum < maximum and minimum .. "–" .. maximum or tostring(maximum)
        mob = { minLevel = minimum, maxLevel = maximum, label = name .. " (Lv " .. levels .. ")",
            rank = npc.rank and npc.rank(npcID) }
    end
    cache[npcID] = mob or false
    return mob
end

local function BetterZone(a, b)
    if a.blocked ~= b.blocked then return not a.blocked end
    if a.remote ~= b.remote then return not a.remote end
    if a.risk ~= b.risk then return a.risk < b.risk end
    if a.seconds ~= b.seconds then return a.seconds < b.seconds end
    if a.mapID ~= b.mapID then return a.mapID < b.mapID end
    return a.point.giver < b.point.giver
end

-- Compare only sources that advance the same live objective. Different stages
-- in different zones are not interchangeable. Project sites only after finding
-- at least two zones, and keep just the best source per zone.
function Locations.ObjectiveZones(id, start, project, pass, player, band, ceiling, preferred, onlyRow)
    if not player.level or not LoadProvider() or not provider.Quest.objectives then return end
    local recorded = RecordedGroups(id, pass)
    if not recorded then return end
    local native = ObjectiveRows(id, pass)
    if not native then return end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if not Readable(faction) then faction = nil end
    local router, mobs, zones, names = QuestLoomRouter, {}, {}, {}
    local function Compare(group, kind, row)
        local sites = EntityLocations(group.sources, pass.sources, nil, pass)
        local first, multiple
        for _, site in ipairs(sites) do
            if first and first ~= site.mapID then multiple = true break end
            first = site.mapID
        end
        if not multiple then return end
        sites = AreaSites(id, sites, pass)
        local have, need = router.ObjectiveProgress(native[row])
        local remaining = have and need and math.max(1, need - have) or 1
        local sources, maps = {}, {}
        for _, site in ipairs(sites) do
            local map, npc = site.mapID, site.npcID
            if names[map] == nil then
                local _, name = Locations.RegionMap(map)
                names[map] = name or false
            end
            local allied = site.faction and site.faction ~= "AH" and GiverMatchesFaction(site, faction)
            if names[map] and not allied then
                local key = site.giver .. "/" .. map
                local source = sources[key]
                if not source then
                    local mob = MobInfo(npc, mobs)
                    local level = mob and mob.maxLevel
                    local delta = level and level - player.level or 0
                    local difficulty = level and router.LevelDifficulty(level, player)
                    if not difficulty and delta < -2 then difficulty = "green" end
                    local ranked = mob and mob.rank and mob.rank ~= 0
                    local blocked = ceiling and npc and not router.WithinDifficulty(difficulty, ceiling) or false
                    local chance = kind == 3 and npc and DropChance(group.id, npc, true)
                    local kills = remaining / (chance and chance > 0 and chance or (kind == 3 and npc and .25 or 1))
                    local combat = npc and math.max(8, 16 + math.max(-5, delta) + 4 * math.max(0, delta)) or 0
                    -- Prefer ordinary, level-appropriate enemies over risky shortcuts.
                    local risk = ranked and 4 or npc and not level and 3 or delta >= 5 and 3
                        or delta >= 3 and 2 or (band == "orange" or band == "red") and delta > 0 and 1 or 0
                    source = { mapID = map, name = names[map], row = row, npcID = npc,
                        locationKind = kind == 2 and "interact" or nil,
                        label = mob and mob.label or group.name, ranked = ranked, blocked = blocked,
                        risk = risk, work = kills * combat, chance = chance or nil }
                    sources[key] = source
                end
                local at = source.chance ~= 0 and ObjectivePosition(site, project, pass)
                local yards = at and router.Distance(start, at)
                if yards and (not source.distance or yards < source.distance) then
                    source.point, source.distance = site, yards
                    source.remote = map ~= start.mapID and (not at.continentID or at.continentID ~= start.continentID
                        or not at.worldX or not start.worldX)
                    source.seconds = source.work + yards * 1.25 / 7
                    maps[map] = true
                end
            end
        end
        local map = next(maps)
        if not map or not next(maps, map) then return end
        for _, source in pairs(sources) do
            local old = zones[source.mapID]
            if source.point and (not old or BetterZone(source, old)) then
                zones[source.mapID] = source
            end
        end
    end
    for kind, groups in ipairs(recorded) do
        for _, group in ipairs(groups) do
            local _, matched, row = ObjectiveStatus(native, objectiveTypes[kind], group, #groups == 1)
            if matched and (not onlyRow or row == onlyRow) and (kind ~= 1 or not GroupAction(kind, group, native[row])) then
                Compare(group, kind, row)
            end
        end
    end
    if not next(zones) then return end
    local choices = {}
    for _, zone in pairs(zones) do choices[#choices + 1] = zone end
    table.sort(choices, BetterZone)
    local chosen = zones[preferred]
    if not chosen or chosen.blocked then chosen = choices[1] end
    if chosen.blocked then return choices end
    return choices, chosen
end

-- Match live rows without enumerating or projecting spawn sites. A quest
-- with alternate sources only inherits the rank of its chosen enemy.
function Locations.DifficultyTargets(id, rows)
    if not LoadProvider() or not provider.Quest.objectives then return end
    local objectives = provider.Quest.objectives(id)
    if not objectives then return end
    local targets = {}
    for kind, groups in ipairs(ObjectiveGroups(objectives)) do
        for _, group in ipairs(groups) do
            local _, matched, index = ObjectiveStatus(rows, objectiveTypes[kind], group, #groups == 1)
            if matched and not GroupAction(kind, group, rows[index]) then
                if targets[index] ~= nil then targets[index] = false
                else targets[index] = group end
            end
        end
    end
    return targets
end

function Locations.DifficultyEnemy(group, preferred, item)
    local sources = group.sources
    local enemies = sources[1] or EMPTY
    local id
    if preferred then
        for _, npc in ipairs(enemies) do
            if npc == preferred then id = npc break end
        end
    end
    if not id and #enemies == 1 and not (sources[2] and sources[2][1]) then id = enemies[1] end
    if not id then return end
    local npc = provider.Npc
    local level = (npc.maxLevel and npc.maxLevel(id)) or (npc.minLevel and npc.minLevel(id))
    local chance = item and group.id and DropChance(group.id, id, true)
    if chance == 0 then return end
    return npc.rank and npc.rank(id), level, chance
end

function Locations.GetObjectives(questID, mapID, wantSpawns, objectivePass)
    if not LoadProvider() then return EMPTY end
    local groups = RecordedGroups(questID, objectivePass)
    if not groups then return EMPTY end
    local native = ObjectiveRows(questID, objectivePass) or EMPTY

    local points, cache, mobs = {}, {}, {}
    if objectivePass then
        cache = objectivePass.localSources[mapID] or {}
        objectivePass.localSources[mapID] = cache
    end
    local faction = UnitFactionGroup("player")
    if issecretvalue and issecretvalue(faction) then faction = nil end
    for kind, nativeType in ipairs(objectiveTypes) do
        for _, group in ipairs(groups[kind]) do
            local visible, routeEligible, row = ObjectiveStatus(native, nativeType, group, #groups[kind] == 1)
            if group.name and visible then
                local objects = group.sources[2]
                local action = GroupAction(kind, group, routeEligible and native[row])
                routeEligible = routeEligible and not action and (not objects or #objects == 0)
                local amount
                if wantSpawns and routeEligible and not group.sharedCredit and (kind == 1 or kind == 3) then
                    local have, needed = QuestLoomRouter.ObjectiveProgress(native[row])
                    if have and needed and needed > have then amount = needed - have end
                end
                local occupied, chances = {}, {}
                for _, point in ipairs(EntityLocations(group.sources, cache, mapID, objectivePass)) do
                    local cell = (point.npcID or 0) .. ":" .. (math.floor(point.x * 350) * 351 + math.floor(point.y * 350))
                    if not occupied[cell] then
                        occupied[cell] = true
                        local mob = MobInfo(point.npcID, mobs)
                        local spawn
                        -- The DB also marks attackable neutral mobs (such as
                        -- zhevras) as AH. Only exclude known single-faction allies.
                        local allied = point.faction and point.faction ~= "AH" and GiverMatchesFaction(point, faction)
                        if amount and mob and (mob.rank == nil or mob.rank == 0) and not allied then
                            local chance = kind == 1 and 1
                            if kind == 3 then
                                chance = chances[point.npcID]
                                if chance == nil then
                                    chance = DropChance(group.id, point.npcID, true) or false
                                    chances[point.npcID] = chance
                                end
                            end
                            spawn = { npcID = point.npcID, index = row, amount = amount,
                                label = mob.label, level = math.floor((mob.minLevel + mob.maxLevel) / 2 + 0.5),
                                credit = chance or 0.25, item = kind == 3, assumed = not chance }
                        end
                        points[#points + 1] = { mapID = mapID, x = point.x, y = point.y, name = group.name, npcID = point.npcID,
                            locationKind = action or not point.npcID and "loot" or not allied and "fight" or nil,
                            sourcePoint = objectivePass and point or nil,
                            mob = mob, routeEligible = routeEligible, spawn = spawn }
                    end
                end
            end
        end
    end
    return AreaSites(questID, points, objectivePass)
end

function Locations.SpawnPlan(points, start, native, turnIn, makePosition, reward, cache)
    local level = UnitLevel and UnitLevel("player")
    if (issecretvalue and issecretvalue(level)) or type(level) ~= "number" then return end
    local partySize = IsInGroup and IsInGroup() and GetNumGroupMembers and GetNumGroupMembers() or 1
    if (issecretvalue and issecretvalue(partySize)) or type(partySize) ~= "number" or partySize < 1 then partySize = 1 end
    local atMax = IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel()
    if issecretvalue and issecretvalue(atMax) then atMax = false end
    local xpMax = UnitXPMax and UnitXPMax("player")
    if (not issecretvalue or not issecretvalue(xpMax)) and xpMax == 0 then atMax = true end
    local raw = {}
    for _, point in ipairs(points) do
        local spawn = point.spawn
        if spawn then
            spawn.at = ObjectivePosition(point.sourcePoint or point, makePosition, cache)
            raw[#raw + 1] = spawn
        end
    end
    return QuestLoomRouter.PlanSpawnSweep(raw, start, native, level, partySize, atMax, turnIn, reward)
end

function Locations.PreferredMob(points, start, nativePosition, makePosition, cache)
    local router = QuestLoomRouter
    if nativePosition and nativePosition.mapID ~= start.mapID then return end
    local nearest = math.huge
    local candidates = {}
    for _, point in ipairs(points) do
        -- Ranked mobs may be single roaming targets, not interchangeable
        -- spawns. Use their historical locations only as a missing-pin fallback.
        if point.routeEligible and point.mob
            and (not nativePosition or not point.mob.rank or point.mob.rank == 0) then
            local position = point.position or ObjectivePosition(point.sourcePoint or point, makePosition, cache)
            if position then
                local distance = router.Distance(start, position)
                candidates[#candidates + 1] = { point = point, distance = distance }
                nearest = math.min(nearest, distance)
            end
        end
    end
    local maxDistance = nearest + 140
    if nativePosition then maxDistance = math.min(maxDistance, router.Distance(start, nativePosition) + 140) end
    local best
    for _, candidate in ipairs(candidates) do
        local mob = candidate.point.mob
        local bestMob = best and best.point.mob
        if candidate.distance <= maxDistance and (not bestMob or mob.maxLevel < bestMob.maxLevel
            or (mob.maxLevel == bestMob.maxLevel and mob.minLevel < bestMob.minLevel)
            or (mob.maxLevel == bestMob.maxLevel and mob.minLevel == bestMob.minLevel and candidate.distance < best.distance)) then
            best = candidate
        end
    end
    return best and best.point
end

if addon.Profiler then
    local Wrap = addon.Profiler.Wrap
    Locations.FindTurnIn = Wrap("Find recorded quest giver", Locations.FindTurnIn)
    Locations.FindObjectiveWaypoint = Wrap("Search fallback quest locations", Locations.FindObjectiveWaypoint)
    Locations.GetObjectives = Wrap("Read local objective spawns", Locations.GetObjectives)
    Locations.SpawnPlan = Wrap("Plan objective sweep", Locations.SpawnPlan)
    Locations.PreferredMob = Wrap("Choose preferred mob", Locations.PreferredMob)
    Locations.RouteQuestReason = Wrap("Check quest route eligibility", Locations.RouteQuestReason)
end
