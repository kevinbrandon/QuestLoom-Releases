local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildQuestCatalog", "GuildQuestHistory", "GuildQuestCoverage",
    "GuildServices", "GuildCrafting", "GuildProfile" }) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end
local craft = addon.GuildCrafting
local record = {}
addon.CharacterStorage = {}
local bag = { key = "local bag", snapshot = { containers = { { items = { { id = 2589, count = 5 } } } } } }
local bank = { key = "local bank", snapshot = { containers = { { items = { { id = 2589, count = 2 } } } } } }
local recipe = { yieldMin = 1, yieldMax = 2, materials = { { items = { 2589 }, quantity = 2 }, { items = { 2589 }, quantity = 2 } } }
local plan = assert(craft.Plan(recipe, 2, { bag, bag, bank }, function() return 3, 1770000000 end))
assert(plan.cost == 3 and #plan.deficits == 1 and plan.deficits[1].count == 1 and plan.minimum == 2 and plan.maximum == 4)
assert(not plan.canCraft)
local shopping = {}
assert(not craft.SelectRequest(shopping, { item = 2589, quantity = 4, row = {} }))
assert(craft.SelectRequest(shopping, { item = 2589, quantity = 4, row = { identity = "fixture", name = "Guild Alt" } }))
assert(shopping.shopping["fixture:2589"].quantity == 4)
assert(craft.Status({ snapshot = nil }, 2963, 197, 1) == "Recipe unknown")
record.guildServiceHistory = { version = 1, guilds = { fixture = { rested = 23, free = 5, level = 18, map = 1421 } } }
addon.CharacterStorage.Characters = function() return { { record = record, key = "self" } } end
addon.CharacterStorage.CharacterName = function() return "Fixture Alt" end
assert(#craft.Dashboard("fixture", {}) == 1 and #craft.Dashboard("other guild", {}) == 0)
print("Verified stock accounting and dashboard scope")
