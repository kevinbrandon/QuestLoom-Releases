-- Small, synthetic database. No QuestieDB source or database snapshot is bundled.
local addon = {}
assert(loadfile("LootAvailability.lua"))("QuestLoom", addon)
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
assert(not lib.FindQuestStart(1, start, point), "A hand-in cannot stand in for a missing quest start")
LibQuestieDB.Quest.startedBy = function(id)
    if id == 1 then return {{21,22},{23}} end
    return {[3]={55}}
end
LibQuestieDB.Object = {spawns=function() return {[7]={{52,50}}} end}
assert(not lib.RecipeSpell(2409))
LibQuestieDB.Item.teachesSpell = function(id) if id == 2409 then return 123 end end
assert(lib.RecipeSpell(2409) == 123)
local starter = assert(lib.FindQuestStart(1, start, point))
assert(starter.giver == "2:23" and starter.x == .52, "Choose the closest friendly NPC or object")
assert(not lib.FindQuestStart(2, start, point), "An item alone is not a known start location")
LibQuestieDB.Object, LibQuestieDB.Quest.startedBy = nil, nil
local answer = assert(lib.FindTurnIn(1, start, point))
assert(answer.npcID == 22 and answer.x == 0.6 and answer.mapID == 101)

C_QuestLog.GetQuestObjectives = function()
    return { { type = "item", text = "1/3 Sample item", numFulfilled = 1, numRequired = 3, finished = false } }
end
local spawn = assert(lib.GetObjectives(1, 101, true)[1]).spawn
assert(lib.GetObjectives(1, 101, false)[1].locationKind == "fight")
do
    local recorded, live = LibQuestieDB.Quest.objectives, C_QuestLog.GetQuestObjectives
    local rows = {
        {type="monster", text="0/1 Sample creature spoken to", finished=false, numRequired=1, numFulfilled=0},
        {type="object", text="0/1 Lever pulled", finished=false},
    }
    C_QuestLog.GetQuestObjectives = function() return rows end
    LibQuestieDB.Object = {name=function() return "Lever" end, spawns=function() return {[7]={{52,50}}} end}
    LibQuestieDB.Quest.objectives = function() return {{{22}}, {{23}}} end
    local sites = lib.GetObjectives(1, 101, true)
    assert(#sites == 2 and sites[1].locationKind == "talk" and sites[2].locationKind == "interact")
    assert(not sites[1].spawn and not lib.PreferredMob(sites, start, nil, point))
    rows[1].type, rows[1].finished = "talk", true
    sites = lib.GetObjectives(1, 101, true)
    assert(#sites == 1 and sites[1].locationKind == "interact")
    assert(lib.ObjectiveAction("event", "Speak with the guard") == "talk")
    assert(lib.ObjectiveAction("killcredit", "0/1 Talk to the guard") == "talk")
    assert(lib.ObjectiveAction("event", "Interact with the lever") == "interact")
    assert(not lib.ObjectiveAction("monster", "0/1 Guard slain"))
    assert(not lib.ObjectiveAction("item", "0/1 Talking Scroll"))
    LibQuestieDB.Quest.objectives, C_QuestLog.GetQuestObjectives, LibQuestieDB.Object = recorded, live, nil
end
do
    local creatures, objects = LibQuestieDB.Item.npcDrops, LibQuestieDB.Item.objectDrops
    LibQuestieDB.Object = {spawns=function() return {[7]={{52,50}}} end}
    LibQuestieDB.Item.npcDrops = function() return {} end
    LibQuestieDB.Item.objectDrops = function() return {23} end
    assert(lib.GetObjectives(1, 101, false)[1].locationKind == "loot")
    LibQuestieDB.Item.npcDrops, LibQuestieDB.Item.objectDrops, LibQuestieDB.Object = creatures, objects, nil
end
assert(spawn and spawn.level == 9 and spawn.amount == 2 and spawn.credit == 0.5 and not spawn.assumed)
assert(lib.QuestNPC(1, "objective") == 22 and lib.CreatureName(22) == "Sample creature")
assert(not lib.QuestNPC(1, "pickup"), "Never substitute a turn-in NPC for a quest starter")
local singleDropper = LibQuestieDB.Item.npcDrops
LibQuestieDB.Item.npcDrops = function() return {22,23} end
assert(not lib.QuestNPC(1, "objective"), "Only an actual farming waypoint can disambiguate multiple sources")
LibQuestieDB.Item.npcDrops = singleDropper

local native = point(101, 0.8, 0.5)
assert(lib.PreferredMob(lib.GetObjectives(1, 101, true), start, native, point).x == 0.6)
LibQuestieDB.Npc.rank = function() return 1 end
do
    local function Rate(rank, level)
        LibQuestieDB.Npc.rank = function() return rank end
        local player = {level=level}
        local entry = {kind="objective", difficulty="yellow"}
        addon.Router.AssessDifficulty(entry, player, addon.Router.DifficultyProfile(1))
        return entry
    end
    local boss, rare, normal = Rate(3,10), Rate(4,10), Rate(0,10)
    assert(boss.difficultyReason:find("Boss") and rare.difficultyKey == normal.difficultyKey)
    assert(Rate(0,8).difficultyKey > normal.difficultyKey)
    local ranked = Rate(1,10)
    assert(normal.difficultyKey < ranked.difficultyKey and ranked.difficultyKey < boss.difficultyKey)
end
local elite = lib.GetObjectives(1, 101, true)
assert(elite[1].mob.rank == 1 and not elite[1].spawn)
assert(not lib.PreferredMob(elite, start, native, point))
assert(lib.PreferredMob(elite, start, nil, point).x == 0.6, "Keep a DB fallback when the game has no waypoint")

do
    local noop = function() end
    local priorFrame, priorSpawns, priorRank = CreateFrame, LibQuestieDB.Npc.spawns, LibQuestieDB.Npc.rank
    local probe = {Hide=noop, SetSize=noop, SetFillTexture=noop, SetBorderTexture=noop}
    function probe:SetMapID(mapID) self.zone = mapID end
    function probe:DrawNone() self.id = nil end
    function probe:DrawBlob(id, draw) if draw then self.id = id end end
    function probe:UpdateMouseOverTooltip(x, y)
        if self.zone == 101 and self.id == 1 and y == .5 then
            if x == .6 or x == .9 then return 1 end
            if x == .51 then return 2 end
        end
    end
    CreateFrame = function(kind) if kind == "QuestPOIFrame" then return probe end end
    LibQuestieDB.Npc.spawns = function() return {[7]={{51,50},{60,50},{60,54},{90,50}}} end
    LibQuestieDB.Npc.rank = function() return 0 end
    local db = locations()
    assert(db.InQuestArea(1, point(101, .6, .5)) and db.InQuestArea(1, point(101, .9, .5)))
    assert(not db.InQuestArea(1, point(101, .51, .5)), "A different quest's area is not a hit")
    assert(not db.InQuestArea(1, point(102, .6, .5)), "Probe the player's map")
    local pass = db.NewObjectivePass(101, point)
    local sites, bounded = db.GetObjectives(1, 101, true, pass)
    assert(bounded and #sites == 2 and sites[1].x == .6 and sites[2].x == .9,
        "Keep disjoint areas for this quest and reject another quest's highlight")
    assert(db.FindObjectiveWaypoint(1, start, point, pass).x == .6, "Do not route to the nearer excluded spawn")
    assert(#db.GetObjectives(2, 101, false, pass) == 4, "A quest without an area retains its own sightings")
    probe.UpdateMouseOverTooltip = function() error("Unavailable") end
    assert(not db.InQuestArea(1, point(101, .6, .5)))
    assert(#db.GetObjectives(1, 101, false, pass) == 4, "A restricted area API must not break the map")
    CreateFrame, LibQuestieDB.Npc.spawns, LibQuestieDB.Npc.rank = priorFrame, priorSpawns, priorRank
end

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

do
    local db, spawnReads, projections = locations(), 0, 0
    local priorObjectives = C_QuestLog.GetQuestObjectives
    local finished, progress, allowProjection = false, 1, false
    mapSource, drops = "return { [7] = 101, [8] = 102 }", "return { [55] = { [22] = 50 } }"
    LibQuestieDB = provider()
    LibQuestieDB.Npc.spawns = function()
        spawnReads = spawnReads + 1
        return {[7]={{60, 50}}, [8]={{30, 40}, {50, 45, 2}}}
    end
    C_QuestLog.GetQuestObjectives = function()
        return {{type="item",text="Sample item",numFulfilled=progress,numRequired=3,finished=finished}}
    end
    local function project(mapID, x, y)
        projections = projections + 1
        if allowProjection then return point(mapID, x, y) end
    end
    local first = db.NewObjectivePass(101, project)
    assert(not db.FindObjectiveWaypoint(1, start, project, first) and projections == 2 and spawnReads == 1)
    assert(not db.FindObjectiveWaypoint(1, start, project, first) and projections == 2)
    assert(#db.GetObjectives(1, 101, true, first) == 1 and spawnReads == 1, "Share decoded full sources with the local view")
    allowProjection = true
    local second = db.NewObjectivePass(101, project)
    assert(db.FindObjectiveWaypoint(1, start, project, second).mapID == 101 and projections == 4,
        "Retry a missing projection on the next rebuild")
    local third = db.NewObjectivePass(101, project)
    progress = 2
    assert(db.GetObjectives(1, 101, true, third)[1].spawn.amount == 1, "Always read live remaining objective counts")
    assert(db.FindObjectiveWaypoint(1, start, project, third).mapID == 101 and projections == 4 and spawnReads == 1)
    finished = true
    assert(not db.FindObjectiveWaypoint(1, start, project, third) and #db.GetObjectives(1, 101, true, third) == 0)
    finished = false
    local changedMap = db.NewObjectivePass(102, project)
    assert(db.FindObjectiveWaypoint(1, start, project, changedMap) and projections == 6 and spawnReads == 1)
    local liveReads, dbReads = 0, 0
    local live, recorded = C_QuestLog.GetQuestObjectives, LibQuestieDB.Quest.objectives
    C_QuestLog.GetQuestObjectives = function(id) liveReads = liveReads + 1 return live(id) end
    LibQuestieDB.Quest.objectives = function(id) dbReads = dbReads + 1 return recorded(id) end
    local pass = db.NewObjectivePass(101, project, true)
    db.ObjectiveTargets(1, start, project, pass)
    db.GetObjectives(1, 101, true, pass)
    assert(db.FindObjectiveWaypoint(1, start, project, pass).mapID == 101)
    assert(liveReads == 1 and dbReads == 1, "The route shares one set of rows and source groups")
    finished = true
    assert(not db.FindObjectiveWaypoint(1, start, project, db.NewObjectivePass(101, project, true)))
    assert(liveReads == 2 and dbReads == 2, "The next rebuild immediately sees a completed objective")
    C_QuestLog.GetQuestObjectives = priorObjectives
end
print("Verified bounded static objective sources, successful projection reuse, retries and live quest progress")

do
    local priorFrame, priorRows = CreateFrame, C_QuestLog.GetQuestObjectives
    local db, reads, probes = locations(), 0, 0
    LibQuestieDB = provider()
    LibQuestieDB.Quest.objectives = function(id) return {{{id}}} end
    local sites = {}
    for i = 1, 512 do sites[i] = {i / 10, 50} end
    LibQuestieDB.Npc.spawns = function() reads = reads + 1 return {[8]=sites} end
    CreateFrame = function() probes = probes + 1 end
    C_QuestLog.GetQuestObjectives = function() return {{type="monster", finished=false}} end
    for _ = 1, 2 do
        local pass = db.NewObjectivePass(101, point, true)
        for id = 1, 5 do
            assert(db.FindObjectiveWaypoint(id, start, point, pass).mapID == 102)
        end
    end
    assert(reads == 6, "The fifth source overflows without evicting the four reused sources")
    assert(probes == 0, "Remote-only sightings need no local area probe")
    CreateFrame, C_QuestLog.GetQuestObjectives = priorFrame, priorRows
end

do
    -- A quest received in one zone can have a remote objective without a
    -- usable waypoint. Follow that objective, then the ready hand-in.
    local priorMap, priorObjectives = C_Map.GetMapInfo, C_QuestLog.GetQuestObjectives
    local questDB = provider()
    LibQuestieDB = questDB
    mapSource = "return { [7] = 101, [8] = 102 }"
    questDB.Quest.zoneOrSort = function() return 7 end
    questDB.Quest.finishedBy = function() return {{21}} end
    questDB.Npc.friendlyToFaction = function() return "AH" end
    local ambiguous = false
    questDB.Npc.spawns = function(id)
        if id == 21 then return {[7]={{50, 50}}} end
        return {[8]={{60, 50}}, [7]=ambiguous and {{40, 40}} or nil}
    end
    C_Map.GetMapInfo = function(id) return { mapType=3, name=id == 101 and "Origin City" or "Remote Valley" } end
    local ready = false
    C_QuestLog.IsComplete = function() return ready end
    local db = locations()
    assert(db.QuestListLocation(1, "Origin City") == 102)
    ready = true
    assert(db.QuestListLocation(1, "Origin City") == 101)
    ready, ambiguous = false, true
    assert(db.QuestListLocation(1, "Origin City") == 101, "Don't invent a single DB destination for a multi-zone objective")
    local spawnReads, mapReads, available = 0, 0, true
    local dense = {}
    for i = 1, 100 do dense[i] = {i, 50} end
    questDB.Npc.spawns = function(id)
        spawnReads = spawnReads + 1
        if id == 21 then return {[7]={{50,50}}} end
        return {[7]={{0,0},{42,42,1}}, [8]=dense}
    end
    C_Map.GetMapInfo = function(id)
        mapReads = mapReads + 1
        if available then return {mapType=3, name=id == 101 and "Origin City" or "Remote Valley"} end
    end
    local groupReads, recorded = 0, questDB.Quest.objectives
    questDB.Quest.objectives = function(id) groupReads = groupReads + 1 return recorded(id) end
    local cache = {sources={}, groups={}}
    for i = 1, 40 do assert(db.QuestListLocation(i, "Origin City", nil, nil, cache) == 102) end
    assert(mapReads == 2 and spawnReads == 1, "Classify the map once regardless of spawn and quest counts")
    available = false
    cache = {previous=cache.sources, sources={}, previousGroups=cache.groups, groups={}}
    assert(not db.QuestListLocation(1, "Origin City", nil, nil, cache))
    assert(groupReads == 40 and cache.groups[1] and not cache.groups[2],
        "The tracker keeps only static objective groups still in use")
    available = true
    cache = {previous=cache.sources, sources={}}
    assert(db.QuestListLocation(1, "Origin City", nil, nil, cache) == 102 and spawnReads == 1,
        "Reuse only static source maps and retry native map lookups")
    ready = true
    assert(db.QuestListLocation(1, "Origin City", nil, nil, cache) == 101 and spawnReads == 2,
        "The hand-in replaces cached objective sites immediately")
    C_Map.GetMapInfo, C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete = priorMap, priorObjectives, nil
end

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
quest.zoneOrSort = function(id) return id == 81002 and 8 or 10014 end
quest.name = function(id) return "Quest " .. id end
quest.questFlags = function() return 0 end
quest.specialFlags = quest.questFlags
quest.requiredSourceItems = function() return {} end
quest.GetAll = function(id, fields)
    if fields[1] == "startedBy" then
        assert(fields[5] == "zoneOrSort")
        return { { { id - 81000 } }, [5]=quest.zoneOrSort(id) }
    end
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
local guideReady, guidePoints = 0, {}
local function GuideReady() guideReady = guideReady + 1 end
local function GuidePoint(id, at, title)
    assert(id == 81001 and title == "Quest 81001", "Exclude other dungeons, wrong faction and low level")
    guidePoints[at.mapID] = true
end
assert(lib.VisitDungeonPickups("shadowfangkeep", include, GuideReady, GuidePoint))
assert(lib.VisitDungeonPickups("shadowfangkeep", include, GuideReady, GuidePoint))
lib.VisitPickupPoints(102, include, function() ready = true end, record)
assert(not ready and not next(visited))
queue[1]()
assert(ready and guideReady == 1 and #queue == 1, "The drawer and route share one index")
assert(not lib.VisitDungeonPickups("shadowfangkeep", include, GuideReady, GuidePoint))
assert(guidePoints[101] and guidePoints[102], "Find outdoor givers on both maps for the dungeon floor alias")
lib.VisitDungeonPickups("deadmines", include, GuideReady, function() error("Wrong dungeon") end)
lib.VisitPickupPoints(102, include, function() end, record)
assert(visited[81001] == 2 and visited[81002] == 2 and not visited[81003] and not visited[81004])
local remote = lib.GetPickups(point(102, .5, .5), include, function() end)
assert(#remote == 2 and remote[1].point.x == .5 and remote[2].point.x == .5)
local localOffers = lib.GetPickups(start, include, function() end)
assert(#localOffers == 2 and localOffers[1].point.mapID == 101)
print("Verified eligible pickup sources in a remote zone without adding extra normal discovery markers")

-- Library objects and their librarians share a quest ID, even when the
-- provider omits the item objective. Use the catalog for ownership.
do
    local oldDB, oldItems, oldLevel = LibQuestieDB, C_Item, UnitLevel
    local carried, banked = 0, 0
    C_Item = {GetItemCount=function(id, bank)
        assert(id == 209851)
        return carried + (bank and banked or 0)
    end}
    UnitLevel = function() return 19 end
    assert(loadfile("LibraryBooks.lua"))("QuestLoom", addon)
    addon.LibraryBooks.Init({}, point, function() end)
    LibQuestieDB = provider()
    LibQuestieDB.Enum = oldDB.Enum
    LibQuestieDB.Object = {spawns=function() return {[8]={{40,50}}} end}
    local q = LibQuestieDB.Quest
    q.GetAllIds = function() return {78149} end
    q.questFlags, q.specialFlags, q.zoneOrSort = quest.questFlags, quest.specialFlags, quest.zoneOrSort
    q.name, q.requiredSourceItems = quest.name, quest.requiredSourceItems
    q.objectives = function() return {} end
    q.GetAll = function(_, fields)
        if fields[1] == "startedBy" then return {{{22},{123}}} end
        return {}
    end
    local db = locations()
    local function scan(map)
        db.BeginPickupPass()
        return db.GetPickups(point(map,.5,.5), include, function() end)
    end
    scan(102)
    queue[#queue]()
    assert(#scan(101) == 0 and #scan(102) == 1)
    carried = 1
    assert(db.PickupInventoryChanged() and not db.PickupInventoryChanged())
    assert(#scan(102) == 0 and scan(101)[1].point.npcID == 22, "Carrying the book enables only its librarian")
    carried, banked = 0, 1
    assert(db.PickupInventoryChanged() and #scan(101) == 0 and #scan(102) == 0)
    banked = 0
    assert(db.PickupInventoryChanged() and #scan(102) == 1, "A missing book can be suggested again")
    LibQuestieDB, C_Item, UnitLevel, addon.LibraryBooks, addon.QuestieLocations = oldDB, oldItems, oldLevel, nil, lib
end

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

LibQuestieDB.Enum.npcFlags.BANKER, LibQuestieDB.Enum.npcFlags.REPAIR = 256, 16384
LibQuestieDB.Enum.npcFlags.AUCTIONEER = 4096
LibQuestieDB.Enum.npcFlags.TRAINER = 16
LibQuestieDB.Npc.subName = function(id) return id == 2 and "Fishing Trainer" or "Other Trainer" end
LibQuestieDB.Npc.npcFlags = function(id) return id == 1 and 16640 or 4096 + 16 end
local mapSet = { [102] = true }
local townsReady = 0
local function TownReady() townsReady = townsReady + 1 end
assert(not serviceLib.GetTownService("TRAINER", mapSet, TownReady))
assert(not serviceLib.GetTownService("BANKER", mapSet, TownReady))
assert(not serviceLib.GetTownService("REPAIR", mapSet, TownReady) and scans == 2)
queue[#queue]()
assert(townsReady == 1 and #serviceLib.GetTownService("BANKER", mapSet) == 2
    and #serviceLib.GetTownService("REPAIR", mapSet) == 2)
assert(#serviceLib.GetTownService("BANKER") >= 2, "Include cities outside the current quest maps")
local auctioneers = serviceLib.GetTownService("AUCTIONEER", mapSet)
assert(#auctioneers == 2 and auctioneers[1].npcID == 2 and auctioneers[2].npcID == 2)
assert(#serviceLib.GetFlightMasters(mapSet) == 2 and scans == 2)
local trainers = serviceLib.GetTownService("TRAINER", mapSet)
assert(scans == 2 and #trainers == 2 and trainers[1].specialty == "Fishing Trainer" and trainers[2].npcID == 2)
print("Verified lazy town index shared by bank, repairs, auction and faction-compatible trainer filters")

LibQuestieDB.Enum.npcFlags.VENDOR = 128
LibQuestieDB.Npc.npcFlags = function(id) return id == 2 and 4096 or 128 end
assert(not serviceLib.GetTownService("VENDOR", mapSet, TownReady) and scans == 3)
queue[#queue]()
local vendors = serviceLib.GetTownService("VENDOR", mapSet)
assert(townsReady == 2 and #vendors == 2 and vendors[1].npcID == 1 and vendors[2].npcID == 1)
print("Verified vendor flags, faction eligibility, requested maps and the on-demand vendor index")

do
    local original, lookups, loaded = LibQuestieDB.Object, 0, 0
    local objectIDs = {}
    for i=1,201 do objectIDs[i]=i end
    LibQuestieDB.Object = {
        GetAllIds=function() return objectIDs end,
        GetRaw=function(id, field)
            assert(field=="name")
            lookups=lookups+1
            return id==201 and "Mailbox" or "Mailbox Key"
        end,
        name=function() return "Boîte aux lettres" end,
        spawns=function(id)
            assert(id==201)
            return {[7]={{11,22}}, [8]={{33,44},{99,98,1},{0,0},{101,40}}}
        end,
    }
    local function Ready() loaded=loaded+1 end
    local before=#queue
    assert(not serviceLib.GetMailboxes(mapSet, Ready))
    assert(not serviceLib.GetMailboxes({[101]=true}, Ready) and #queue==before+1 and lookups==0)
    queue[#queue]()
    assert(lookups>0 and lookups<201 and loaded==0)
    for i=2,10 do if loaded==0 then queue[before+i]() end end
    local here = serviceLib.GetMailboxes(mapSet)
    assert(loaded==1 and #here==1 and here[1].x==.33 and here[1].y==.44 and here[1].mapID==102)
    assert(serviceLib.GetMailboxes({[101]=true})[1].x==.11 and lookups==201)
    LibQuestieDB.Object=original
    print("Verified lazy mailbox lookup across locales, map filtering, phase checks and bounded work")
end

-- Database-only starts, including a cycle, a blocked branch, and multi-step rewards.
do
    local rows, questIDs, tasks = {}, {}, {}
    local active, finished = {}, {}
    local function add(id, category, fields)
        local row = fields or {}
        row.zoneOrSort, row.name = category, "Quest " .. id
        if id < 20 then row.startedBy = {{21}} end
        rows[id], questIDs[#questIDs + 1] = row, id
    end
    add(1, 8)                                          -- ordinary grey
    add(2, 8, {nextQuestInChain=21})
    add(21, 8, {nextQuestInChain=22})
    add(22, 209, {questLevel=25})                      -- non-grey dungeon follow-up
    add(3, 8, {childQuests={23}})
    add(23, -61)                                       -- player's class
    add(4, 8, {childQuests={24}})
    add(24, -62)                                       -- another class
    add(5, 8)                                          -- direct gear upgrade
    add(25, 8, {nextQuestInChain=31})
    add(31, 8, {nextQuestInChain=25})                   -- no qualifying quest beyond a cycle
    add(6, 8, {childQuests={26}})
    add(26, 8)                                         -- gear downgrade
    add(7, 8, {childQuests={27}})
    add(27, -70, {childQuests={7}})                    -- profession alone
    add(8, 8, {questLevel=25})                         -- still green
    add(9, 8, {nextQuestInChain=29})
    add(29, 8, {nextQuestInChain=22})
    add(10, -61)                                       -- matching class start
    add(11, 8, {nextQuestInChain=30})
    add(30, 209, {questLevel=25, exclusiveTo={50}})
    add(12, 8, {questLevel=0})                         -- uncertain difficulty
    add(13, 8)
    add(32, 8, {questLevel=25, preQuestSingle={13,50}}) -- another prereq already fulfilled
    add(14, 8)
    add(33, 8, {questLevel=25, preQuestSingle={-14}})   -- active-only link isn't a completion prerequisite
    add(15, 8)
    add(34, 8, {questLevel=25, preQuestGroup={15}})
    add(16, 8, {nextQuestInChain=25})
    add(17, 8, {nextQuestInChain=35})
    add(35, 209)                                      -- grey dungeon alone
    add(18, 8, {questLevel=30})
    add(19, 8, {questLevel=30})
    add(787, 8, {questLevel=1, startedBy={{3144}}})
    add(90001, 8, {questLevel=1, startedBy={{3144}}})
    rows[18].name, rows[19].name = "A Donation of Wool", "A Donation of Silk"
    active[29], finished[50] = true, true

    LibQuestieDB = provider()
    LibQuestieDB.Enum = { raceMaskById={1}, classKeys={TEST=1, OTHER=2},
        sortKeys={TEST=-61, OTHER=-62, TRADE=-70}, professionKeys={TRADE=1}, questFlags={}, specialFlags={} }
    local q = LibQuestieDB.Quest
    q.GetAllIds = function() return questIDs end
    q.GetAll = function(id, fields)
        local values = {}
        for i, field in ipairs(fields) do values[i] = rows[id][field] end
        return values
    end
    q.questFlags, q.specialFlags, q.requiredSourceItems = function() end, function() end, function() end
    q.zoneOrSort = function(id) return rows[id].zoneOrSort end
    q.name = function(id) return rows[id].name end
    q.questLevel = function(id) return rows[id].questLevel or 6 end
    q.exclusiveTo = function(id) return rows[id].exclusiveTo end
    LibQuestieDB.Npc.friendlyToFaction = function() return "AH" end
    local item = LibQuestieDB.Item
    item.GetAllIds = function() return {101,102} end
    item.class = function() return 4 end
    item.questRewards = function(id) return {id == 101 and 5 or 26} end
    local upgrade = true
    addon.GearPlanner = {RewardUpgradeCheck=function()
        return function(id) if id == 101 and upgrade then return "Reward boots" end end
    end}
    UnitLevel = function() return 30 end
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return finished[id] or false end
    C_QuestLog.IsOnQuest = function(id) return active[id] or false end
    C_Timer.After = function(_, f) tasks[#tasks + 1] = f end
    lib = locations()
    local function scan(dungeon, ceiling)
        local found = {}
        lib.BeginPickupPass({level=30, greenRange=6}, dungeon, ceiling)
        lib.VisitPickupPoints(101, include, function() end, function(id, _, _, reason)
            found[id] = reason or true
        end)
        return found
    end
    local function drain()
        while #tasks > 0 do table.remove(tasks, 1)() end
    end
    scan(true)
    drain()
    local early = scan(true)
    assert(not early[2] and early[8] and early[12])
    drain()
    scan(true)
    drain()
    local found = scan(true)
    assert(found[2] == "Prerequisite for Quest 22" and found[15] == "Prerequisite for Quest 34"
        and found[5] == "Gear upgrade · Reward boots" and found[10] == "Class quest")
    for _, id in ipairs({1,3,4,6,7,9,11,13,14,16,17}) do assert(not found[id], "Unexpected grey exception " .. id) end
    assert(found[8] and found[12] and scan(false)[2] == found[2],
        "Keep possible pickups that unlock a dungeon when accepted dungeon routing is off")
    assert(not found[18] and not found[19] and not scan(true, "yellow")[19])
    assert(lib.RouteQuestReason(18, "yellow", nil, true), "Keep accepted donations eligible")
    rows[18].name = "A Donation of Mageweave"
    assert(scan(true)[18], "Other donations remain eligible")
    active[2] = true
    lib.BeginPickupPass({level=30, greenRange=6}, false)
    assert(not lib.RouteQuestReason(2, "grey", nil, true, function() end),
        "Keep the existing dungeon preference for accepted grey chains")
    lib.BeginPickupPass({level=30, greenRange=6}, true)
    assert(lib.RouteQuestReason(2, "grey", nil, true, function() end) == "Prerequisite for Quest 22",
        "Already accepting a prerequisite doesn't invalidate the exception")
    upgrade, active[29], finished[22] = false, false, true
    found = scan(true)
    assert(not found[2] and not found[5] and not found[9])
    found = scan(true, "grey")
    assert(found[1] and not found[8] and not found[12], "The cap includes an ordinary grey offer with known difficulty")
    assert(not found[787] and found[90001], "The New Horde needs a live offer without excluding Eitrigg's other quests")
    assert(lib.RouteQuestReason(787, "grey", nil, true), "Accepted quests still respect the selected difficulty")
    found = scan(true, "green")
    assert(found[1] and found[8] and not found[12])
    print("Verified grey starts require a non-grey unlock, direct class quest or upgrade")
end

do
    local outdoors, cookingIntro, engineering, cooking, material, other, spec = 82001, 82002, 82003, 82004,
        82005, 82006, 82007
    local eng, cook, recipe, goblin = 202, 185, 82010, 82011
    local rows = {
        [outdoors] = { zoneOrSort=-666, questLevel=6 },
        [cookingIntro] = { zoneOrSort=-666, questLevel=6, preQuestSingle={outdoors} },
        [engineering] = { zoneOrSort=-666, questLevel=6, preQuestSingle={outdoors},
            requiredSkill={eng, 1}, requiredSpell=-recipe },
        [cooking] = { zoneOrSort=-304, questLevel=23, requiredSkill={cook, 15} },
        [material] = { zoneOrSort=7, questLevel=23, requiredSkill={cook, 25}, requiredSpell=recipe },
        [other] = { zoneOrSort=-89, questLevel=23 },
        [spec] = { zoneOrSort=-201, questLevel=23, requiredSkill={eng, 20}, requiredSpecialization=eng },
    }
    local learned, spells, finished, tasks = {}, {}, {}, {}
    local level, reads = 6, 0
    _G.C_SkillInfo = { GetSkillLineInfoByID=function(id)
        reads = reads + 1
        return learned[id] and { rank=learned[id] }
    end }
    _G.C_SpellBook = { IsSpellKnown=function(id) return spells[id] == true end }
    UnitLevel = function() return level end
    GetTime = function() return 10 end
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return finished[id] == true end
    C_QuestLog.IsOnQuest = function() return false end
    C_Timer.After = function(_, f) tasks[#tasks + 1] = f end
    LibQuestieDB = provider()
    LibQuestieDB.Enum = {
        raceMaskById={1}, classKeys={TEST=1}, questFlags={}, specialFlags={},
        sortKeys={CAMPING=-666, COOKING=-304, ENGINEERING=-201, unrelated=-89},
        professionKeys={ENGINEERING=eng, COOKING=cook},
        specializationKeys={ENGINEERING=eng, ENGINEERING_GOBLIN=goblin},
    }
    LibQuestieDB.Npc.friendlyToFaction = function() return "AH" end
    local q = LibQuestieDB.Quest
    q.GetAllIds = function() return {outdoors,cookingIntro,engineering,cooking,material,other,spec} end
    q.GetAll = function(id, fields)
        local result = {}
        for i, key in ipairs(fields) do
            result[i] = key == "startedBy" and {{21}} or rows[id][key]
        end
        return result
    end
    q.zoneOrSort = function(id) return rows[id].zoneOrSort end
    q.questLevel = function(id) return rows[id].questLevel end
    q.requiredSkill = function(id) return rows[id].requiredSkill end
    q.questFlags, q.specialFlags, q.requiredSourceItems = function() end, function() end, function() end
    lib = locations()
    local function scan()
        local found = {}
        lib.BeginPickupPass({level=level, greenRange=6})
        lib.VisitPickupPoints(101, function(id) return not finished[id] end, function() end, function(id, _, _, reason)
            found[id] = reason or true
        end)
        return found
    end
    scan()
    while #tasks > 0 do table.remove(tasks, 1)() end
    local picks = scan()
    assert(picks[outdoors] and not picks[cookingIntro] and not picks[engineering], "Don't skip The Great Outdoors prerequisite")
    finished[outdoors] = true
    picks = scan()
    assert(picks[cookingIntro] and not picks[engineering], "The Cooking intro teaches Cooking, Engineering must be learned")
    assert(lib.ObserveGiver("Creature-0-0-0-0-21-1", 60))
    learned[eng] = 1
    assert(lib.PickupTrainingChanged("SKILL_LINES_CHANGED") and not lib.PickupTrainingChanged("SKILL_LINES_CHANGED"))
    local before = reads
    picks = scan()
    assert(picks[engineering] and picks[cookingIntro] and reads - before == 2, "Learning can reopen a previously checked offer")
    spells[recipe] = true
    assert(lib.PickupTrainingChanged("SPELLS_CHANGED") and not scan()[engineering])
    level, learned[cook], learned[eng] = 32, 14, 20
    assert(lib.PickupTrainingChanged("SKILL_LINES_CHANGED"))
    picks = scan()
    assert(not picks[cooking] and not picks[material] and not picks[other] and picks[spec] == "Profession quest")
    learned[cook], spells[goblin] = 25, true
    assert(lib.PickupTrainingChanged("CHAT_MSG_SKILL"))
    picks = scan()
    assert(picks[cooking] == "Profession quest" and picks[material] == "Profession quest" and not picks[spec])
    learned[cook] = 26
    assert(not lib.PickupTrainingChanged("SKILL_LINES_CHANGED"), "Skip skill gains that don't change eligibility")
    learned[cook], spells[recipe] = nil, false
    assert(lib.PickupTrainingChanged("CHAT_MSG_SKILL"))
    picks = scan()
    assert(not picks[cooking] and not picks[material] and picks[engineering] == "Profession quest")
    print("Verified Camping unlocks, live learning, rank and recipe gates, specialization and unlearning")
end

do
    local root, first, second, other = 920001, 920002, 920003, 920004
    local rows = {
        [root] = { startedBy = {{21}}, nextQuestInChain = first },
        [first] = { startedBy = {{21}}, preQuestSingle = {root}, requiredLevel = 8 },
        [second] = { startedBy = {{21}}, preQuestGroup = {root, first}, requiredLevel = 8 },
        [other] = { startedBy = {{21}}, preQuestSingle = {root}, requiredLevel = 20 },
    }
    local competing, reported, pending = false, 0, {}
    mapSource = "return { [7] = 101 }"
    LibQuestieDB = provider()
    LibQuestieDB.Enum = { raceMaskById = {1}, classKeys = { TEST = 1 }, specialFlags = {}, questFlags = {} }
    UnitLevel = function() return 13 end
    UnitRace = function() return "Test race", "TestRace", 1 end
    UnitClass = function() return "Test class", "TEST", 1 end
    C_Timer.After = function(_, callback) pending[#pending + 1] = callback end
    C_QuestLog.IsOnQuest = function() return false end
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    C_QuestLog.GetQuestObjectives = function() error("Projected visits use only static quest data") end
    local q = LibQuestieDB.Quest
    q.name = function(id) return 'Step ' .. id end
    q.GetAllIds = function() return {root, first, second, other} end
    q.GetAll = function(id, fields)
        local result = {}
        for i, field in ipairs(fields) do
            result[i] = competing and id == other and field == "requiredLevel" and 8 or rows[id][field]
        end
        return result
    end
    q.objectives = function(id)
        return id == first and { [1] = { {22} } } or {}
    end
    q.finishedBy = function() return {{21}} end
    q.zoneOrSort = function() return 7 end
    q.questLevel = function(id) return id == second and 18 or 13 end
    q.questFlags, q.specialFlags, q.requiredSourceItems = function() end, function() end, function() end
    LibQuestieDB.Npc.friendlyToFaction = function() return "AH" end
    local db = locations()
    local handIn = point(101, .50, .50)
    handIn.questIDs = {root}
    local function visits(allowed)
        return db.HubFollowUpVisits({handIn}, point, function(id) return id ~= allowed end,
            function() reported = reported + 1 end)
    end
    assert(not next(visits()))
    while #pending > 0 do table.remove(pending, 1)() end
    assert(db.ChainReturns(root, function(site) return site.mapID == 101 end))
    assert(not db.ChainReturns(second, function() return true end))
    assert(db.ChainReturns(second, function(site) return site.mapID == 101 end, nil, true),
        "An unfinished chain objective can return for its final hand-in")
    assert(not db.ChainReturns(root, function() return false end))
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id ~= root end
    assert(not db.ChainReturns(root, function() return true end))
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    assert(db.CanAcceptShare(root) and not db.CanAcceptShare(first))
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == root end
    assert(not db.CanAcceptShare(root) and db.CanAcceptShare(first))
    assert(not db.CanAcceptShare(second) and not db.CanAcceptShare(other), "Missing group prerequisite or level")
    C_QuestLog.IsOnQuest = function(id) return id == first end
    assert(not db.CanAcceptShare(first))
    C_QuestLog.IsOnQuest = function() return false end
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    local linked = db.AcceptedFollowUps({[root]=true}, {[first]=true, [second]=true})
    assert(linked[first] and linked[second] and not linked[other], "Only accept actual new steps of the chain")
    local chain = assert(visits()[handIn])
    assert(reported == 1 and #chain == 2 and chain[1].id == first and chain[2].id == second)
    assert(chain[1].target.x == .60 and chain[1].finish.x == .50 and chain[2].target == nil)
    assert(not visits(first)[handIn], "A skipped follow-up also prevents projecting its dependent quest")
    db.BeginPickupPass({ level = 13, greenRange = 5 }, true, "yellow")
    chain = assert(visits()[handIn])
    assert(#chain == 1 and chain[1].id == first, "Travel comparisons stop at follow-ups above the cap")
    local parents = {{questID=root, mapID=101, x=.50, y=.50}}
    local function offers(skip, region)
        return db.ChainPickups(parents, function(id) return id ~= skip end, region)
    end
    assert(db.ObserveGiver("Creature-0-1-2-3-21-0000", GetTime() + 60))
    local picks = offers()
    assert(#picks == 1 and picks[1].id == first and picks[1].rank == 1 and picks[1].point.x == .50)
    assert(#offers(first) == 0 and #offers(nil, function() return false end) == 0)
    parents[1].returnRegion, parents[1].turnInGiver = 102, assert(picks[1].point.giver)
    assert(#offers(nil, function() return false end) == 1, "Same giver outside the region can offer the return quest")
    parents[1].turnInGiver = "1:9999"
    assert(#offers(nil, function() return false end) == 0, "A different remote giver stays out of scope")
    parents[1].returnRegion, parents[1].turnInGiver = nil, nil
    db.BeginPickupPass({ level = 13, greenRange = 5 })
    parents[2] = {questID=first, mapID=101, x=.50, y=.50}
    picks = offers(first)
    assert(#picks == 1 and picks[1].id == second and picks[1].rank == 2, "Wait for the last mandatory hand-in")
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == root end
    parents[2] = nil
    db.ResetObservedGivers()
    assert(#offers() == 0, "Don't forecast an already available quest")
    local available = db.GetPickups(start, function(id) return id == first end)
    assert(#available == 1 and available[1].id == first, "A hand-in releases the old negative giver observation")
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    db.BeginPickupPass()
    competing = true
    assert(not visits()[handIn], "Competing eligible branches need a live choice")
    print("Verified quest chains, the objective and return legs, unmet requirements, and branches")
end

-- A courier goes out, comes back, then hands off to a nearby officer.
-- The later field quest drops an item at an independently scheduled site.
-- Use entirely different identifiers and coordinates from Silverpine.
do
    local out, back, report, fight, fork = 81001, 81002, 81003, 81004, 81005
    local rows = {
        [out]={startedBy={{31}}, nextQuestInChain=back},
        [back]={startedBy={{32}}, preQuestSingle={out}},
        [report]={startedBy={{31}}, preQuestSingle={back}},
        [fight]={startedBy={{33}}, preQuestSingle={report}, questLevel=24},
        [fork]={startedBy={{33}}, preQuestSingle={report}, requiredLevel=50},
    }
    local finish = {[out]=32,[back]=31,[report]=33,[fight]=33}
    local dropsObjective, done = {[3]={{55}}}, {}
    local spawns = {[31]={[7]={{15,20}}},[32]={[8]={{84,76}}},[33]={[7]={{17,20}}},[22]={[7]={{71,65}}}}
    mapSource = "return { [7]=501,[8]=502 }"
    LibQuestieDB = provider()
    local q, npc = LibQuestieDB.Quest, LibQuestieDB.Npc
    LibQuestieDB.Enum = {raceMaskById={1}, classKeys={TEST=1}, specialFlags={}, questFlags={}}
    UnitLevel = function() return 17 end
    C_Timer.After = function(_, callback) callback() end
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return done[id] or false end
    npc.spawns = function(id) return spawns[id] end
    q.name = function(id) return "Delivery " .. id end
    q.GetAllIds = function() return {out,back,report,fight,fork} end
    q.GetAll = function(id, fields)
        local result = {}
        for i, field in ipairs(fields) do result[i] = rows[id][field] end
        return result
    end
    q.objectives = function(id) if id == fight then return dropsObjective end end
    q.finishedBy = function(id) return {{finish[id]}} end
    q.zoneOrSort = function() return 7 end
    q.questLevel = function(id) return rows[id].questLevel or 16 end
    q.questFlags, q.specialFlags, q.requiredSourceItems = function() end, function() end, function() end
    local db, router = locations(), addon.Router
    db.BeginPickupPass({level=17, greenRange=6},true,"orange")
    local function home(p) return p.mapID == 501 end
    local function away(p) return p.mapID == 502 end
    local function eligible(id) return not done[id] end
    db.ChainReturns(out, home)
    assert(db.ChainReturns(out, home))
    local function stop(id, map, x, y)
        local s = point(map,x,y)
        s.questID, s.questIDs, s.kind = id, {id}, "turnIn"
        return s
    end
    local city, keep, side = stop(out,502,.84,.76),stop(91,501,.70,.64),stop(92,501,.01,.8)
    city.turnInGiver, city.returnRegion = "1:32", 501
    local offer = assert(db.ChainPickups({city}, eligible, home)[1])
    assert(offer.id == back)
    local function destination(allowed) return db.ChainDestinations(city,offer,point,allowed or eligible) end
    local targets, hub = destination()
    assert(targets and targets[1].mapID == 501 and targets[1].x == .71 and hub.x == .15)
    local oldItem = C_Item
    C_Item = {GetItemCount=function(id, bank) assert(id == 215 and not bank) return 1 end}
    q.guaranteedItems = function(id) if id == back then return {215} end end
    LibQuestieDB.Item.class = function() return 12 end
    assert(not destination(), "Already carrying the guaranteed quest item")
    q.guaranteedItems, C_Item = nil, oldItem
    local function order(origin)
        local stops = {side, keep, city}
        router.PrepareVisit(stops,city,origin,targets,hub)
        return stops
    end
    assert(order(hub)[1] == city and order(point(501,.9,.1))[2] == city)
    assert(order(keep)[3] == city, "Don't leave a turn-in that's already in reach")
    city.customOrder = true
    assert(order(hub)[3] == city, "Respect explicit ranks")
    city.customOrder, side.manualNext = nil, true
    assert(order(hub)[1] == side)
    side.manualNext = nil
    keep.mapID = 503
    assert(order(hub)[3] == city, "Same coordinates on another map cannot establish an overlap")
    keep.mapID = 501
    assert(not destination(function(id) return id ~= report end), "A skipped bridge stops the projection")
    rows[fork].requiredLevel = 10
    assert(not destination(), "A choice of follow-ups is ambiguous")
    rows[fork].requiredLevel = 50
    spawns[22][7][2] = {20,80}
    assert(not destination(), "Scattered drops cannot predict the field visit")
    spawns[22][7][2] = nil
    assert(not db.ChainReturns(back, away), "A starting giver alone is insufficient")
    done[out] = true
    assert(db.ChainReturns(back, away), "Recognize a return to the original giver even after a reload")
    assert(not db.ChainReturns(back, function() return false end))
    finish[back] = 33
    assert(not db.ChainReturns(back, away), "Unrelated deliveries do not inherit the exception")
    finish[back] = 31
    local delivery = stop(back,501,.15,.20)
    local nextOffer = assert(db.ChainPickups({delivery},eligible,home)[1])
    assert(nextOffer.id == report and db.ChainDestinations(delivery,nextOffer,point,eligible))
    local officer = stop(report,501,.17,.20)
    done[back] = true
    assert(#db.ChainPickups({officer},eligible,home) == 0, "Future location evidence never adds a red pickup")
    -- A second field visit only becomes relevant after a hub change and
    -- more than 64 hand-ins. No intermediate quest is in the live log.
    local first, chainIDs = 82000, {}
    for offset = 0, 70 do
        local id = first + offset
        chainIDs[#chainIDs+1] = id
        rows[id] = {startedBy={{offset > 2 and 35 or 32}}, preQuestSingle=offset > 0 and {id-1} or nil}
        finish[id] = offset >= 2 and 35 or 32
    end
    spawns[34], spawns[35] = {[8]={{12,12}}}, {[8]={{10,30}}}
    q.GetAllIds = function() return chainIDs end
    q.objectives = function(id)
        if id == first+2 then return {{{34}}} end
        if id == first+70 then return dropsObjective end
    end
    local chainDB, root = locations(), stop(first,502,.84,.76)
    chainDB.BeginPickupPass({level=17, greenRange=6},true,"orange")
    chainDB.ChainReturns(first,home)
    assert(chainDB.ChainReturns(first,home), "Recognize a return at the end of a long chain")
    local nextStep = assert(chainDB.ChainPickups({root},eligible,nil)[1])
    local sites, origin = chainDB.ChainDestinations(root,nextStep,point,eligible)
    assert(#sites == 2 and sites[1].mapID == 502 and sites[2].mapID == 501)
    local ordered = {side,keep,root}
    router.PrepareVisit(ordered,root,origin,sites,origin)
    assert(ordered[1] == root and #ordered == 3, "Plan ahead without adding speculative stops")
    local visits = assert(chainDB.HubFollowUpVisits({root},point,eligible)[root])
    assert(#visits == 70 and visits[70].id == first+70 and visits[70].target.mapID == 501)
    local function skipBridge(id) return id ~= first+35 end
    assert(#chainDB.ChainDestinations(root,nextStep,point,skipBridge) == 1)
    assert(#chainDB.HubFollowUpVisits({root},point,skipBridge)[root] == 34)
    print("Verified return deliveries and converging chains, skipped steps, scattered targets, branches and level limits")
end
