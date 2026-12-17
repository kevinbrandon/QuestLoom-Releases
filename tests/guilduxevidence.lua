local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildQuestCatalog", "GuildQuestHistory", "GuildQuestCoverage",
    "GuildServices", "GuildProfile" }) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end
local profiles, gear = addon.GuildProfile, addon.GuildGear
local epoch = 1767225600 + 100 * 86400
GetServerTime = function() return epoch end
UnitRace = function() return "Undead", "Scourge", 5 end
UnitFactionGroup = function() return "Horde" end
UnitClass = function() return "Mage", "MAGE", 8 end
local cached = false
local requests = {}
GetInventoryItemID = function(_, slot)
    if slot ~= 2 and slot ~= 17 then return slot == 5 and 6682 or 290000 + slot end
end
_G.GetInventoryItemLink = function(_, slot)
    if slot == 5 then return "item:6682:0:0:0:0:0:0" end
end
C_Item = {
    GetItemInfo = function(link)
        if cached then return "Mage fixture", link, 3, 31, 26, nil, nil, nil, "INVTYPE_CHEST", 1234, nil, nil, nil, 2 end
    end,
    GetItemStats = function()
        return { ITEM_MOD_STAMINA_SHORT = 4, ITEM_MOD_INTELLECT_SHORT = 11,
            ITEM_MOD_HEALING_DONE_SHORT = 20, ITEM_MOD_SPELL_POWER_SHORT = 7, ITEM_MOD_ARMOR_SHORT = 48 }
    end,
    RequestLoadItemDataByID = function(id) requests[id] = (requests[id] or 0) + 1 end,
}
addon.CharacterStorage = { Current = function() return {} end }
local member = { identityGUID = "Fixture-self", classID = 8, level = 33 }
local settings = {}
local function Preview()
    local draft = profiles.Identity(member, settings)
    return { decoded = draft, equipment = gear.Disclose(draft, addon.GuildManifest.latest, {}, settings.shareEquipment) }
end
local first = Preview()
assert(first.equipment.summary == "0 of 15 equipped items scored")
assert(first.equipment.empty == 2 and first.equipment.loading == 15 and #first.equipment.rows == 17)
assert(first.decoded.gear[4] == 63 and first.decoded.gear[2] == 0)
for _, row in ipairs(first.equipment.rows) do assert(row.reason ~= "" and row.state) end
Preview()
assert(requests[6682] == 1, "Rebuilding a preview does not queue duplicate item requests")
cached = true
assert(gear.ItemLoaded(6682, true))
local loaded = Preview()
assert(loaded.equipment.summary == "1 of 15 equipped items scored")
assert(loaded.equipment.rows[4].state == "Scored" and loaded.decoded.gear[4] == loaded.equipment.rows[4].code)
assert(gear.ItemLoaded(290001, false))
assert(Preview().equipment.rows[1].state == "Unavailable")
settings.shareEquipment = false
local private = Preview()
assert(private.equipment.rows[4].state == "Private" and private.decoded.gear[4] == 63 and private.decoded.gear[2] == 63)
