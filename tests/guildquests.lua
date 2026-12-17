local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildQuestCatalog", "GuildQuestHistory", "GuildQuestCoverage",
    "GuildProfile" }) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end

local h = addon.GuildQuestHistory
local record, byQuest = { inventory = { keep = true } }, {}
addon.CharacterStorage = { Current = function() return record end }
addon.Router = { ObjectiveProgress = function(row) return row.have, row.need, nil, row.done end }
GetServerTime = function() return 1767225600 + 118 * 86400 end
C_QuestLog = {
    GetAllCompletedQuestIDs = function() return { 788, 789 } end,
    IsQuestFlaggedCompleted = function(id) return byQuest[id] end,
    IsComplete = function() return false end,
    IsRepeatableQuest = function() return true end,
    GetQuestObjectives = function() return { { have = 1, need = 2, done = false } } end,
}
h.Seed()
assert(h.Completion(788) == true and h.Completion(790) == nil)
h.Accepted(790)
h.Observe({ [790] = { title = "Fixture quest" } })
assert(h.IsActive(790) and h.Records()[790].repeatable and h.Records()[790].objectives[1].have == 1)
h.Observe({})
assert(not h.IsActive(790) and not h.Records()[790].abandoned)
h.Abandoned(790)
assert(h.Records()[790].abandoned and h.Completion(790) == nil)
h.TurnedIn(790)
assert(h.Completion(790) and h.Records()[790].abandoned and record.inventory.keep)
local settings = { destination = 1411 }
assert(h.Pin(settings, 790) and not h.Pin(settings, 790))
assert(h.Pin(settings, 790, { flags = 4 }))

local coverage = addon.GuildQuestCoverage
local note = { revision = 1, combo = addon.GuildManifest.Combo("Orc", 2, "Horde", 1),
    blocks = {}, coverage = { facts = { [790] = true, [794] = false } } }
assert(coverage.State(note, 790) == "Completed at scan")
assert(coverage.State(note, 688821) == "Completion unknown")
assert(coverage.State(note, 794) == "No completion recorded")
assert(#coverage.Find({ { snapshot = note } }, 688821, true) == 0)
assert(coverage.Availability(516, { level = 8, snapshot = note }) == "Blocked · level 16")
addon.QuestieLocations = { GuildQuestRequirements = function() return { minimum = 1, parents = { 794 }, alternatives = {}, excludes = {} } end }
assert(coverage.Availability(788, { level = 8, snapshot = note }) == "Blocked · prerequisite 794")
assert(coverage.Availability(788, { level = 8, snapshot = note }, true) == "Confirmed offer")
print("Verified quest history and conservative availability")
