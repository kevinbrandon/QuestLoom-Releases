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
