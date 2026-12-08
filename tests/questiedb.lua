-- Small, synthetic database. No QuestieDB source or database snapshot is bundled.
local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
local function locations()
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
    return addon.QuestieLocations
end

local function point(mapID, x, y)
    return { mapID = mapID, x = x, y = y, continentID = 1, worldX = x * 1000, worldY = y * 1000 }
end

local start = point(101, 0.5, 0.5)
C_Map = { GetMapInfo = function() return { mapType = 3 } end }
C_QuestLog = {}
Enum = { UIMapType = { Zone = 3 } }
UnitFactionGroup = function() return "Alliance" end
local contracts, mapSource, drops, flavor = 4, "return { [7] = 101 }", "return { [55] = { [22] = 50 } }", "Forever"
local function provider()
    return {
        RequireContract = function(required) return required <= contracts end,
        flavor = { name = flavor },
        Support = { Get = function(key)
            if key == "ZoneDB" then return { private = { areaIdToUiMapId = mapSource } } end
            if key == "QuestieClassicItemDrops" then return { wowheadData = drops } end
        end },
        Enum = {},
        Quest = {
            finishedBy = function() return { { 21, 22 } } end,
            objectives = function() return { [3] = { { 55 } } } end,
        },
        Item = {
            name = function() return "Sample item" end,
            npcDrops = function() return { 22 } end,
            objectDrops = function() return {} end,
        },
        Npc = {
            spawns = function(id) return { [7] = { { id == 21 and 50 or 60, 50 } } } end,
            friendlyToFaction = function(id) return id == 21 and "H" or "AH" end,
            name = function() return "Sample creature" end,
            minLevel = function() return 8 end,
            maxLevel = function() return 10 end,
        },
    }
end

local lib = locations()
assert(not lib.FindTurnIn(1, start, point))
flavor = "Other"
LibQuestieDB = provider()
assert(not lib.FindTurnIn(1, start, point))
flavor, contracts = "Forever", 3
LibQuestieDB = provider()
assert(not lib.FindTurnIn(1, start, point))
contracts = 4
LibQuestieDB = provider()
local answer = assert(lib.FindTurnIn(1, start, point))
assert(answer.npcID == 22 and answer.x == 0.6 and answer.mapID == 101)

C_QuestLog.GetQuestObjectives = function()
    return { { type = "item", text = "1/3 Sample item", numFulfilled = 1, numRequired = 3, finished = false } }
end
local spawn = assert(lib.GetObjectives(1, 101, true)[1]).spawn
assert(spawn and spawn.level == 9 and spawn.amount == 2 and spawn.credit == 0.5 and not spawn.assumed)

local native = point(101, 0.8, 0.5)
assert(lib.PreferredMob(lib.GetObjectives(1, 101, true), start, native, point).x == 0.6)
LibQuestieDB.Npc.rank = function() return 1 end
local elite = lib.GetObjectives(1, 101, true)
assert(elite[1].mob.rank == 1 and not elite[1].spawn)
assert(not lib.PreferredMob(elite, start, native, point))
assert(lib.PreferredMob(elite, start, nil, point).x == 0.6, "Keep a DB fallback when the game has no waypoint")

-- Invalid tables degrade gracefully, and table construction cannot call WoW globals.
local touched = false
CreateFrame = function() touched = true end
mapSource = "return { [7] = CreateFrame() }"
assert(not locations().FindTurnIn(1, start, point) and not touched)
mapSource = "return {"
assert(not locations().FindTurnIn(1, start, point))
mapSource = "return { [7] = 101 }"
drops = "return { [55] = { [22] = CreateFrame() } }"
LibQuestieDB = provider()
spawn = assert(locations().GetObjectives(1, 101, true)[1]).spawn
assert(not touched and spawn.assumed and spawn.credit == 0.25)
print("Verified optional QuestieDB, flavor/contract checks, faction, drop rates, and isolated support tables")

-- A destination can be a different map from the player. Preserve alternate
-- givers for hub scoring but keep one nearest marker per quest for discovery.
mapSource = "return { [7] = 101, [8] = 102 }"
LibQuestieDB = provider()
local queue = {}
C_Timer = { After = function(_, callback) queue[#queue + 1] = callback end }
UnitRace = function() return "Test race", "TestRace", 1 end
UnitClass = function() return "Test class", "TEST", 1 end
UnitLevel = function() return 14 end
GetTime = function() return 10 end
LibQuestieDB.Enum = { raceMaskById = { 1 }, classKeys = { TEST = 1 }, specialFlags = {}, questFlags = {} }
local quest = LibQuestieDB.Quest
local ids = { 81001, 81002, 81003, 81004 }
quest.GetAllIds = function() return ids end
quest.zoneOrSort = function() return 8 end
quest.name = function(id) return "Quest " .. id end
quest.questFlags = function() return 0 end
quest.specialFlags = quest.questFlags
quest.requiredSourceItems = function() return {} end
quest.GetAll = function(id, fields)
    if fields[1] == "startedBy" then return { { { id - 81000 } } } end
    if fields[1] == "requiredLevel" then return { id == 81003 and 22 or 10 } end
    return {}
end
LibQuestieDB.Npc.friendlyToFaction = function(id) return id == 4 and "H" or "AH" end
LibQuestieDB.Npc.spawns = function(id)
    return { [7] = { { 50, 50 } }, [8] = { { 5 * id, 50 }, { 50, 50 } } }
end
local visited, ready = {}, false
lib = locations()
lib.BeginPickupPass()
local function include() return true end
local function record(id, at)
    assert(at.mapID == 102)
    visited[id] = (visited[id] or 0) + 1
end
lib.VisitPickupPoints(102, include, function() ready = true end, record)
assert(not ready and not next(visited))
queue[1]()
assert(ready)
lib.VisitPickupPoints(102, include, function() end, record)
assert(visited[81001] == 2 and visited[81002] == 2 and not visited[81003] and not visited[81004])
local remote = lib.GetPickups(point(102, .5, .5), include, function() end)
assert(#remote == 2 and remote[1].point.x == .5 and remote[2].point.x == .5)
local localOffers = lib.GetPickups(start, include, function() end)
assert(#localOffers == 2 and localOffers[1].point.mapID == 101)
print("Verified eligible pickup sources in a remote zone without adding extra normal discovery markers")

LibQuestieDB.Enum.npcFlags = { INNKEEPER = 128 }
LibQuestieDB.Npc.GetAllIds = function() return { 1, 2, 4 } end
LibQuestieDB.Npc.npcFlags = function(id) return id == 2 and 1 or 129 end
local innCallbackCount = 0
local function innsReady() innCallbackCount = innCallbackCount + 1 end
local previous = #queue
assert(not lib.GetBindInns({ [102] = true }, innsReady))
assert(not lib.GetBindInns({ [102] = true }, innsReady) and #queue == previous + 1)
queue[#queue]()
local inns = lib.GetBindInns({ [102] = true }, innsReady)
assert(innCallbackCount == 1 and #inns == 2)
for _, inn in ipairs(inns) do
    assert(inn.mapID == 102 and inn.npcID == 1 and inn.possible, "Only friendly flagged inns on requested maps")
end
print("Verified lazy QuestieDB inn index, faction and map filters")

local previousGetIds = LibQuestieDB.Npc.GetAllIds
local scans = 0
LibQuestieDB.Npc.GetAllIds = function() scans = scans + 1 return previousGetIds() end
LibQuestieDB.Enum.npcFlags.FLIGHT_MASTER = 8
LibQuestieDB.Npc.npcFlags = function(id) return id == 2 and 128 or 8 end
local serviceLib = locations()
assert(not serviceLib.GetFlightMasters({ [102] = true }, function() end))
assert(not serviceLib.GetBindInns({ [102] = true }, function() end))
queue[#queue]()
local masters = serviceLib.GetFlightMasters({ [102] = true })
local taverns = serviceLib.GetBindInns({ [102] = true })
assert(scans == 1 and #masters == 2 and masters[1].npcID == 1 and #taverns == 2 and taverns[1].npcID == 2)
print("Verified flight masters and innkeepers share a faction-filtered and map-indexed NPC pass")
