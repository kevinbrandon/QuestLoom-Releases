std = "lua51c"
max_line_length = false -- Long UI strings and existing tables are not lint errors.
codes = true

-- WoW and optional-addon APIs. Deliberate host writes are listed by file below.
read_globals = {
    "UnitClassification", "UnitCreatureID", "UnitIsVisible", "UnitReaction", "C_NamePlate",
    "BreakUpLargeNumbers", "C_Bank", "C_Container", "C_GossipInfo", "C_Item", "C_Map",
    "C_Minimap", "C_QuestLog", "C_Spell", "C_Texture", "C_Timer", "C_TooltipInfo", "ColorPickerFrame",
    "CreateFrame", "CreateVector2D", "Enum", "GameFontHighlightSmall", "GameFontNormal", "GameFontNormalSmall",
    "GameTooltip", "GetActiveQuestID", "GetActiveTitle", "GetAvailableQuestInfo", "GetAvailableTitle", "GetBindLocation",
    "GetAddOnMemoryUsage", "GetCursorPosition", "GetCVar", "GetInstanceInfo", "GetInventoryItemID", "GetItemCooldown", "GetItemCount", "GetLootSourceInfo",
    "GetMoney", "GetMaxPlayerLevel", "GetNumActiveQuests", "GetNumAvailableQuests", "GetNumGroupMembers",
    "GetNumLootItems", "GetPlayerFacing", "GetQuestID", "GetQuestLogRewardXP", "GetQuestLogSpecialItemInfo",
    "GetServerTime", "GetTime", "GetTimePreciseSec", "GetTitleText", "GetUnitSpeed", "HaveQuestData", "HaveQuestRewardData", "InputUtil",
    "InCombatLockdown", "IsControlKeyDown", "IsFalling", "IsFlying", "IsInGroup", "IsInInstance", "IsInRaid", "IsIndoors",
    "IsPlayerAtEffectiveMaxLevel", "IsSwimming", "LE_PARTY_CATEGORY_INSTANCE", "LibQuestieDB", "MenuUtil",
    "Minimap", "NUM_BAG_SLOTS", "ObjectiveTrackerFrame", "QuestMapFrame_OpenToQuestDetails", "RAID_CLASS_COLORS",
    "SetPortraitTexture", "Settings", "TooltipDataProcessor", "UIParent", "UnitAffectingCombat", "UnitClass", "UnitExists", "UnitFactionGroup",
    "UnitFullName", "UnitGUID", "UnitInVehicle", "UnitIsAFK", "UnitIsConnected", "UnitIsDead",
    "UnitIsDeadOrGhost", "UnitIsGhost", "UnitLevel", "UnitName", "UnitOnTaxi", "UnitPosition", "UnitRace",
    "UnitXP", "UnitXPMax", "UpdateAddOnMemoryUsage", "WorldMapFrame", "date", "hooksecurefunc", "issecretvalue", "time",
}

files["QuestLoom.lua"] = {
    globals = { "QuestLoomDB", "QuestLoomAccount", "SLASH_QUESTLOOM1", "SLASH_QUESTLOOM2", "SlashCmdList.QUESTLOOM" },
}

-- Test processes intentionally define fake WoW APIs as globals, isolated from each other.
files["tests"] = { read_globals = {}, new_read_globals = {}, allow_defined = true }
