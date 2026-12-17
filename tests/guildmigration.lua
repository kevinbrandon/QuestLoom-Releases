local addon = {}
assert(loadfile("GuildProfile.lua"))("QuestLoom", addon)
local settings = { guildFinderGuild = "local", guildNotes = { guilds = { personal = {
    enabled = true, cacheDetails = true, receipt = { before = "mine" }, attempt = { backup = "copy" },
    validationBackup = { before = "original" }, manualBackup = { before = "other" }, planFlags = 8 } } } }
local account = { characters = { "original" }, guildDetailCache = {} }
addon.GuildProfile.Migrate(settings, account)
local copy = settings.localRecovery.personal
addon.GuildProfile.Migrate(settings, account)
assert(settings.localRecovery.personal == copy and copy.receipt == "mine" and copy.manualBackup == "other")
assert(copy.validationBackup == "original" and copy.attempt == "copy" and settings.explainTransition)
assert(settings.guildFinderGuild == "local" and account.characters[1] == "original")
local prefs = settings.guildProfiles.personal
assert(prefs.planFlags == 8 and not prefs.enabled and not prefs.cacheDetails and not settings.guildNotes)
assert(not account.guildDetailCache and not account.guildProfileCache)
