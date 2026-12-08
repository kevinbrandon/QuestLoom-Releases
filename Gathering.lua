local _, addon = ...
local QuestLoomRouter = addon.Router
local Gathering = {}
addon.Gathering = Gathering

Gathering.Styles = {
    herb = { 0.35, 0.98, 0.43, "H", name = "Herbalism", spot = "Herb spot", mark = "Mark herb here" },
    ore = { 1, 0.64, 0.25, "M", name = "Mining", spot = "Ore vein", mark = "Mark vein here" },
    fish = { 0.85, 0.56, 1, "F", name = "Fishing", spot = "Fishing spot", mark = "Mark fishing spot here" },
}
Gathering.Types = { "herb", "ore", "fish" }
Gathering.ArrivalDistance = 10
Gathering.RevisitDelay = 15 * 60

local QUEST_COLOR = { 0.15, 0.95, 1 }
local empty = {}
local maps = {}
local recorded = {}
local pendingGather

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

function Gathering.SetRecordedSpawns(spawns)
    recorded, maps = spawns, {}
end

local function HasCoordinates(x, y)
    return type(x) == "number" and type(y) == "number" and x > 0 and x < 1 and y > 0 and y < 1
end

local function BuildMap(mapID, makePosition)
    local entry = { all = {}, filters = {} }
    local map = C_Map.GetMapInfo(mapID)
    for index, node in ipairs(recorded[mapID] or empty) do
        local style = Gathering.Styles[node.kind]
        if style and HasCoordinates(node.x, node.y) then
            local point = makePosition(mapID, node.x, node.y)
            point.nodeKey = mapID .. ":recorded:" .. index
            point.profession, point.kind = node.kind, node.kind
            point.label = type(node.name) == "string" and node.name or style.spot
            point.detail = style.name .. (node.manual and " · Marked here" or " · Gathered here · Approximate position")
            point.mapName = map and map.name or style.name
            point.questIDs, point.questNames = empty, { point.label, point.detail }
            point.turnInCount, point.pickupCount, point.possiblePickupCount = 0, 0, 0
            entry.all[#entry.all + 1] = point
        end
    end
    return entry
end

function Gathering.GetNodes(mapID, options, makePosition)
    if not mapID or not recorded[mapID] then return empty end
    local filter = options.gatheringTypes
    local mask = 0
    for index, kind in ipairs(Gathering.Types) do
        if filter[kind] then mask = mask + 2 ^ (index - 1) end
    end
    if mask == 0 then return empty end

    local entry = maps[mapID]
    if not entry then
        entry = BuildMap(mapID, makePosition)
        maps[mapID] = entry
    end
    if not entry.filters[mask] then
        local selected = {}
        for _, point in ipairs(entry.all) do
            if filter[point.profession] then selected[#selected + 1] = point end
        end
        entry.filters[mask] = selected
    end
    return entry.filters[mask]
end

local function GatheringKind(spellID)
    if not Readable(spellID) or type(spellID) ~= "number" then return end
    if spellID == 2366 then return "herb" end
    if spellID == 2575 then return "ore" end
    if not (C_Spell and C_Spell.GetSpellName) then return end
    local name = C_Spell.GetSpellName(spellID)
    if not Readable(name) or not name then return end
    local herb, ore = C_Spell.GetSpellName(2366), C_Spell.GetSpellName(2575)
    if Readable(herb) and name == herb then return "herb" end
    if Readable(ore) and name == ore then return "ore" end
end

local function ObjectID(guid)
    if Readable(guid) and type(guid) == "string" then
        return tonumber(guid:match("^GameObject%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-"))
    end
end

local function SaveObservation(kind, name, position, makePosition, manual)
    local mapID = position.mapID
    local nearby = recorded[mapID] or {}
    recorded[mapID] = nearby
    for index, other in ipairs(nearby) do
        if other.kind == kind and HasCoordinates(other.x, other.y)
            and QuestLoomRouter.Distance(position, makePosition(mapID, other.x, other.y)) <= 8 then
            if not manual and other.manual then
                other.name, other.manual = name, nil
                maps[mapID] = nil
            end
            return mapID .. ":recorded:" .. index, false
        end
    end
    nearby[#nearby + 1] = { kind = kind, name = name, x = position.x, y = position.y, manual = manual }
    maps[mapID] = nil
    return mapID .. ":recorded:" .. #nearby, true
end

function Gathering.MarkHere(kind, position, makePosition)
    local style = Gathering.Styles[kind]
    if not style or not position or not position.mapID or not HasCoordinates(position.x, position.y) then return end
    return SaveObservation(kind, style.spot, position, makePosition, true)
end

function Gathering.Observe(event, unit, castGUID, spellID, playerPosition, makePosition)
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        local node = pendingGather
        if not node or not node.succeeded then return end
        if GetTime() - node.succeeded > 5 then pendingGather = nil return end
        local id
        if GetNumLootItems and GetLootSourceInfo then
            for slot = 1, GetNumLootItems() do
                id = ObjectID(GetLootSourceInfo(slot))
                if id then break end
            end
        end
        if id and node.id and id ~= node.id then pendingGather = nil return end
        if not id and not node.id then return end
        pendingGather = nil
        local object = LibQuestieDB and LibQuestieDB.Object
        local name = node.name or (object and object.name(id or node.id))
        return SaveObservation(node.kind, name or Gathering.Styles[node.kind].spot, node.position, makePosition)
    end

    if not Readable(unit) or unit ~= "player" or not Readable(castGUID) or not castGUID then return end
    local kind = GatheringKind(spellID)
    if not kind then return end
    if event == "UNIT_SPELLCAST_START" or not pendingGather or pendingGather.cast ~= castGUID then
        pendingGather = nil
        local position = playerPosition()
        if not position or not position.mapID or not HasCoordinates(position.x, position.y) then return end
        local id = UnitGUID and ObjectID(UnitGUID("softinteract"))
        local name = id and UnitName and UnitName("softinteract")
        pendingGather = { kind = kind, cast = castGUID, position = position, id = id, name = Readable(name) and name or nil }
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then pendingGather.succeeded = GetTime() end
end

function Gathering.LegColor(previous, nextStop)
    local profession = nextStop.profession or (previous and previous.profession)
    return Gathering.Styles[profession] or QUEST_COLOR
end

function Gathering.AddDetours(questRoute, nodes, start, visited, now, keepFirst)
    if #questRoute == 0 or #nodes == 0 then return questRoute end
    local router = QuestLoomRouter
    local preserveFirst = keepFirst or router.FindNearbyTurnIn(questRoute, start) == questRoute[1]
    local route, placed = {}, {}
    local previous, remaining, added = start, 120, 0
    for index, target in ipairs(questRoute) do
        if added < 3 and index <= 6 and not router.UrgentTurnIn(target) and not (index == 1 and preserveFirst)
            and not (keepFirst and target.pickupCount and target.pickupCount > 0)
            and previous.continentID and previous.continentID == target.continentID then
            local direct = router.JourneyDistance(previous, target)
            local best, bestExtra, bestDistance
            for _, node in ipairs(nodes) do
                if node.continentID == previous.continentID and not placed[node.nodeKey]
                    and (visited[node.nodeKey] or 0) <= now then
                    local distance = router.Distance(previous, node)
                    local extra = math.max(0, router.JourneyDistance(previous, node)
                        + router.JourneyDistance(node, target) - direct)
                    if distance > Gathering.ArrivalDistance and extra <= math.min(55, remaining)
                        and (not bestExtra or extra < bestExtra or (extra == bestExtra and distance < bestDistance)) then
                        best, bestExtra, bestDistance = node, extra, distance
                    end
                end
            end
            if best then
                route[#route + 1] = best
                placed[best.nodeKey] = true
                remaining, added = remaining - bestExtra, added + 1
            end
        end
        route[#route + 1] = target
        previous = router.Exit(target)
    end
    return route
end
