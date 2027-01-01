-- Synthetic accounts use underscores and a single digit to avoid real BattleTags.
local forbiddenCalls=0
local time, wire, clients = 100, {}, {}
local zones = { [1421] = "Silverpine Forest", [1420] = "Tirisfal Glades" }
local names = { [171] = "Alchemy", [197] = "Tailoring" }

local function Client(name, guild, tag, map, quests, known)
    local client = { name = name, guid = "Test-GUID-" .. name, guild = guild, tag = tag,
        map = map, quests = quests, skills = known or {}, saved = {}, level = 18, xp = 750, maximum = 1000 }
    client.record = { name = name, professions = client.skills }
    local env, addon = setmetatable({}, { __index = _G }), {}
    env._G = env
    local function Forbidden() forbiddenCalls = forbiddenCalls+1 error("Unexpected dedicated guild API") end
    env.GuildRosterSetPublicNote, env.GuildRosterSetOfficerNote = Forbidden, Forbidden
    env.GetGuildInfoText, env.SetGuildInfoText = Forbidden, Forbidden
    env.GetTime = function() return time end
    env.GetServerTime = function() return 1765000000 + time end
    env.IsInGuild = function() return client.guild ~= nil end
    env.GetGuildInfo = function() return client.guild end
    env.BNGetInfo = function() return 1234, client.tag end
    env.UnitGUID = function() return client.guid end
    env.UnitPosition = function() if client.room then return unpack(client.room) end end
    addon.DungeonTiles = {ragefirechasm={instance=389, north=200, west=150, width=200, height=100}}
    addon.QuestieLocations = {DungeonForMap=function(id) return id == 222 end}
    setfenv(assert(loadfile("DungeonGuides.lua")), env)("QuestLoom", addon)
    env.UnitFullName = function() return client.name:match("^(%S+) (.+)$") end
    env.UnitLevel = function() return client.level end
    env.UnitClass = function() return nil, nil, client.classID or 1 end
    env.UnitXP = function() return client.xp end
    env.UnitXPMax = function() return client.maximum end
    env.GetMaxPlayerLevel = function() return 60 end
    env.C_Map = {
        GetBestMapForUnit = function() return client.map end,
        GetMapInfo = function(id) return zones[id] and { name = zones[id] } end,
    }
    env.C_QuestLog = {
        IsComplete = function(id) return client.quests[id].ready == true end,
        GetQuestObjectives = function(id) return client.quests[id].objectives end,
    }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix)
            assert(prefix == "QuestLoomGuild1" or prefix == "QuestLoomGuild2")
            client.registered = true
            return 0
        end,
        InChatMessagingLockdown = function() return client.locked == true end,
        SendAddonMessage = function(prefix, body, channel)
            assert(client.registered and client.guild and channel == "GUILD")
            assert(#body <= 255 and not body:find("Test%-GUID") and not body:find("Private recipe", 1, true))
            if client.throttled then return 3 end
            wire[#wire + 1] = { prefix = prefix, body = body, channel = channel, sender = client.name,
                guid = client.guid, guild = client.guild }
            return 0
        end,
    }
    env.C_GuildInfo = { GuildRoster = function() client.rosterRequests = (client.rosterRequests or 0) + 1 end }
    env.GetNumGuildMembers = function() return #(client.legacyRoster or {}) end
    env.GetGuildRosterInfo = function(index)
        local member = client.legacyRoster[index]
        return member.name, nil, nil, member.level, nil, member.zone, nil, nil, member.online,
            nil, nil, nil, nil, nil, nil, nil, member.guid
    end
    env.C_Club = {
        GetGuildClubId = function() return client.roster and 42 end,
        GetClubMembers = function(id)
            assert(id == 42)
            local ids = {}
            for i = 1, #client.roster do ids[i] = i end
            return ids
        end,
        GetMemberInfo = function(id, index)
            assert(id == 42)
            return client.roster[index]
        end,
    }
    env.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function(_, event, callback) if event == "OnEvent" then client.event = callback end end,
        }
    end
    client.timers = {}
    env.C_Timer = {
        NewTicker = function(delay, callback)
            assert(delay == 5 and not client.tick)
            client.tick = callback
            return { Cancel = function() client.tick = nil end }
        end,
        After = function(_, callback) client.timers[#client.timers + 1] = callback end,
    }
    addon.CharacterStorage = {
        Current = function() return client.record end,
        CharacterName = function(record) return record.name end,
        Characters = function() return client.characters or { { key = client.guid, record = client.record } } end,
    }
    addon.ProfessionKnowledge = {
        SkillLabel = function(id) return names[id] end,
        List = function(record)
            local rows = {}
            for id, skill in pairs(record.professions) do rows[#rows + 1] = { id = id, name = names[id], skill = skill } end
            return rows
        end,
        RankLabel = function(skill) return skill.cap and (skill.rank .. "/" .. skill.cap) or tostring(skill.rank) end,
    }
    addon.QuestItems = {
        GetActiveQuests = function() return client.quests end,
    }
    setfenv(assert(loadfile("Router.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildParties.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildFlags.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildManifest.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildRoster.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildSync.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildProfile.lua")), env)("QuestLoom", addon)
    setfenv(assert(loadfile("GuildFinder.lua")), env)("QuestLoom", addon)
    client.finder = addon.GuildFinder
    client.finder.Init(client.saved, function() return { { questID = 9999 }, { questID = 424 } } end, function() end)
    clients[#clients + 1] = client
    client.event(nil, "PLAYER_ENTERING_WORLD")
    return client
end

local function Receive(client, packet, channel, sender, prefix, body)
    client.event(nil, "CHAT_MSG_ADDON", prefix or packet.prefix, body or packet.body, channel or packet.channel,
        sender or packet.sender, nil, nil, nil, nil, nil)
end

local function Deliver()
    local packets = wire
    wire = {}
    for _, packet in ipairs(packets) do
        for _, client in ipairs(clients) do
            if client.registered and client.guild == packet.guild then Receive(client, packet) end
        end
    end
    return packets
end

local function Packet(packets, prefix)
    for _, packet in ipairs(packets) do
        if packet.body:sub(1, #prefix) == prefix then return packet end
    end
end

local objective = { numFulfilled = 0, numRequired = 1 }
local alpha = Client("Adel River", "Sample Guild", "Test_02#1", 1421, { [424] = { objectives = { objective } } })
local beta = Client("Bela Vale", "Sample Guild", "Test_01#1", 1421, { [424] = { objectives = { objective } } },
    { [171] = { rank = 145, cap = 225, recipes = { { name = "Private recipe" } } } })
local alt = Client("Dara Brook", "Sample Guild", "Test_01#1", 1421, { [98298] = { objectives = { objective } } },
    { [197] = { rank = 99, cap = 150 } })
local outsider = Client("Elli Hill", "Different Guild", "Test_01#1", 1421, {})
do
    local scope = assert(alpha.finder.GuildScope())
    alpha.saved.guildProfiles = { [scope] = { loginSummary = true } }
    local profile = alpha.finder.GuildSettings()
    assert(alpha.saved.guildLoginSummary == true and profile.loginSummary == nil)
    alpha.saved.guildLoginSummary, profile.loginSummary = false, true
    assert(alpha.finder.GuildSettings() == profile and alpha.saved.guildLoginSummary == false)
end
assert(#wire == 0 and beta.registered and not beta.tick, "Guild profile sharing starts in receive-only mode")
local own = beta.finder.OwnProfile()
assert(own.name == beta.name and own.shareStatus == "Live profile off" and own.tag == nil)
assert(own.zone == "Silverpine Forest" and own.percent == 75 and own.skills[1] == "Alchemy 145/225")
assert(#wire == 0 and not beta.record.guildMatchProfile, "The local preview never shares or saves a profile")

alpha.finder.SetWatching(true)
alpha.finder.Request()
assert(#wire == 1 and wire[1].body == "?", "Browsing requests profiles without publishing the viewer's data")
Deliver()
beta.finder.SetSharing(true)
local initial = assert(Deliver()[1])
own = beta.finder.OwnProfile()
assert(own.shareStatus == "Sent to guild" and own.tag == nil and #own.displayGoals == 1)
local rows = alpha.finder.Profiles("alchemy silverpine 75%")
assert(#rows == 1 and rows[1].name == beta.name and rows[1].xp == 750 and rows[1].maximum == 1000)
assert(rows[1].skills[1] == "Alchemy 145/225" and rows[1].skillRanks[171] == 145 and rows[1].tag == nil)
assert(rows[1].displayGoals[1].id == 424, "A new guild profile shares quests without an availability flag")
assert(#outsider.finder.Profiles("") == 0 and #beta.finder.Profiles("") == 0)
assert(#alpha.finder.Profiles("Test_01#1") == 0)

beta.finder.SetAccountSharing(true)
alt.finder.SetSharing(true)
alt.finder.SetAccountSharing(true)
alpha.finder.SetSharing(true)
Deliver()
rows = alpha.finder.Profiles("test_01#1")
assert(#rows == 2 and rows[1].accountKey == rows[2].accountKey)
local matches = alpha.finder.SuggestParties(2, "bela")
assert(#matches == 1 and matches[1].shared[1].id == 424 and matches[1].shared[1].sameStep,
    "Suggest the shared quest and exclude a second character from Bela's account")
assert(#alpha.finder.Profiles("test_01#1 tailoring") == 1)
assert(#alpha.finder.Profiles("test_01#1 tailoring 25%") == 0)
own = beta.finder.OwnProfile()
assert(own.tag == "Test_01#1" and #own.displayGoals == 1
    and own.displayGoals[1].id == 424 and own.displayGoals[1].mask == 1)

for _, channel in ipairs({ "PARTY", "INSTANCE_CHAT", "WHISPER", "CHANNEL" }) do
    Receive(alpha, initial, channel, "Outside sender")
end
Receive(alpha, initial, nil, "Outside sender", "QuestLoomPlan1")
Receive(alpha, initial, nil, "Outside sender", nil, "P12,58d,500,1,0,;00ab0910e1;")
Receive(alpha, initial, nil, "Outside sender", nil, initial.body .. string.rep("A", 256))
assert(#alpha.finder.Profiles("outside") == 0, "Reject non-guild packets, other prefixes, and malformed profiles")

alt.event(nil, "PLAYER_LOGOUT")
Deliver()
rows = alpha.finder.Profiles("tailoring")
assert(#rows == 1 and not rows[1].live and #alpha.finder.SuggestParties(2, "dara") == 0,
    "Keep a recent profile visible without suggesting an unavailable character")
assert(#alpha.finder.Profiles("test_01#1") == 2, "Recent alts stay grouped with the account")

time = 110
beta.map, beta.xp = 1420, 920
assert(beta.finder.OwnProfile().percent == 75, "The self card reflects the last submitted profile")
beta.tick()
Deliver()
assert(beta.finder.OwnProfile().percent == 92)
assert(#alpha.finder.Profiles("tirisfal 92% alchemy") == 1)
assert(#alpha.finder.Profiles("silverpine alchemy") == 0)
beta.locked = true
beta.finder.SetAccountSharing(false)
assert(#wire == 0 and #alpha.finder.Profiles("test_01#1 alchemy") == 1)
assert(beta.finder.OwnProfile().tag == "Test_01#1", "Show what was last submitted while updates are paused")
beta.locked = false
time = 120
beta.tick()
Deliver()
assert(beta.finder.OwnProfile().tag == nil)
assert(#alpha.finder.Profiles("test_01#1 alchemy") == 0 and #alpha.finder.Profiles("bela alchemy") == 1)

beta.level = 60
time = 132
beta.tick()
Deliver()
assert(#alpha.finder.Profiles("max level bela") == 1)
beta.throttled = true
beta.finder.SetSharing(false)
assert(#wire == 0 and beta.tick)
assert(select(5, beta.finder.Status()) == "Guild channel busy")
assert(beta.finder.OwnProfile().shareStatus == "Withdrawal pending")
time = 140
beta.throttled = false
beta.tick()
assert(not beta.tick and Deliver()[1].body == "X")
assert(#alpha.finder.Profiles("bela") == 0, "Withdrawing after a throttle removes the profile")
assert(beta.finder.OwnProfile().shareStatus == "Live profile off")

beta.finder.SetSharing(true)
Deliver()
beta.guild = "Different Guild"
beta.event(nil, "PLAYER_GUILD_UPDATE")
assert(not beta.tick and not select(2, beta.finder.Status()) and #wire == 0)
assert(#beta.finder.Profiles("") == 0 and #outsider.finder.Profiles("") == 0,
    "A new guild needs a fresh opt-in")
time = 270
assert(#alpha.finder.Profiles("bela") == 1 and not alpha.finder.Profiles("bela")[1].live)
time = 1050
assert(#alpha.finder.Profiles("") == 0, "Recent profiles expire during the session")
alpha.guild = nil
alpha.event(nil, "PLAYER_GUILD_UPDATE")
assert(not alpha.finder.Status() and not alpha.tick and #wire == 0)

print("Verified guild-only opt-in profiles, search, quest matches, withdrawal, and the player's preview and submitted profile")

local owner = Client("Avery Ash", "Roster Guild", "Test_04#1", 1421, {})
local viewer = Client("Casey Birch", "Roster Guild", "Test_07#1", 1421, {})
local otherGuild = Client("Dana Cedar", "Other Guild", "Test_03#1", 1421, {})
local roster = {
    { name = "Avery-Ash", guid = owner.guid, level = 18, zone = "Silverpine Forest", presence = 1 },
    { name = "Avery-Elm", guid = "Test-GUID-Alt", level = 21, zone = "Tirisfal Glades", presence = 3,
        profession1Name = "Alchemy", profession1Rank = 145 },
    { name = "Casey-Birch", guid = viewer.guid, level = 24, zone = "Silverpine Forest", presence = 1 },
    { name = "Dana-Maple", guid = "Test-GUID-OtherAlt", level = 34, presence = 3 },
}
owner.roster, viewer.roster = roster, roster
owner.characters = {
    { key = owner.guid },
    { key = "Test-GUID-Alt", record = { professions = { [171] = { rank = 198, cap = 225 } } } },
    { key = "Test-GUID-NotInGuild" },
}
viewer.finder.SetWatching(true)
viewer.finder.Request()
Deliver()
assert(viewer.rosterRequests == 2 and #viewer.finder.Profiles("") == 3)
rows = viewer.finder.Profiles("alchemy tirisfal")
assert(#rows == 1 and rows[1].fromRoster and rows[1].online == false and rows[1].xpText == "XP unavailable")
rows = owner.finder.Profiles("", true)
assert(#rows == 1 and rows[1].name == "Avery-Elm" and rows[1].alt and not rows[1].contactable)
rows = owner.finder.Profiles("alchemy 198/225", true)
assert(#rows == 1 and rows[1].savedSkills and rows[1].skills[1] == "Alchemy 198/225",
    "Switching characters still shows the existing local profession scan")
assert(#viewer.finder.Profiles("", true) == 0, "Other guildmates' characters are not listed as your alts")

owner.finder.SetSharing(true)
owner.finder.SetAccountSharing(true)
Deliver()
assert(#viewer.finder.Profiles("test_04#1") == 1, "BattleTag sharing alone never links offline alts")
owner.finder.SetAltSharing(true)
local links = Deliver()
assert(Packet(links, "A+;").body == "A+;avery elm;", "Share only account characters confirmed on the current guild roster")
rows = viewer.finder.Profiles("test_04#1")
assert(#rows == 2 and rows[1].name == "Avery Ash" and rows[2].name == "Avery-Elm"
    and rows[1].accountKey == rows[2].accountKey and rows[2].xpText == "XP unavailable")
assert(rows[2].skills[1] == "Alchemy 145" and rows[2].rosterRanks.Alchemy == 145 and not rows[2].savedSkills,
    "Linking alts does not broadcast their locally scanned professions")
assert(#otherGuild.finder.Profiles("test_04#1") == 0)
owner.finder.SetAltSharing(false)
Deliver()
assert(#viewer.finder.Profiles("test_04#1") == 1, "An updated live profile withdraws the alt links")
owner.finder.SetAltSharing(true)
Deliver()
owner.event(nil, "PLAYER_LOGOUT")
Deliver()
assert(#viewer.finder.Profiles("test_04#1") == 1 and #viewer.finder.Profiles("alchemy") == 1)

local fresh = Client("Casey Birch", "Roster Guild", nil, 1421, {})
fresh.roster = {
    { name = "Casey-Birch", isSelf = true, level = 24, zone = "Silverpine Forest", presence = 1 },
    { name = "Avery-Elm", level = 21, presence = 3, profession1Name = "Alchemy", profession1Rank = 145 },
}
fresh.legacyRoster = {
    { name = "Avery-Elm", level = 21, zone = "Tirisfal Glades", online = false },
    { name = "Avery-Ash", level = 18, zone = "Silverpine Forest", online = true },
}
fresh.event(nil, "GUILD_ROSTER_UPDATE")
rows = fresh.finder.Profiles("alchemy tirisfal")
assert(#rows == 1 and rows[1].fromRoster and rows[1].tag == nil)
rows = fresh.finder.Profiles("avery ash")
assert(#rows == 1 and rows[1].fromRoster and rows[1].contactable, "Legacy roster fills missing club entries")
assert(#fresh.finder.Profiles("test_04#1") == 0, "WoW's roster is available after reload without saving a directory")
viewer.guild, viewer.roster = "New Guild", {}
viewer.event(nil, "PLAYER_GUILD_UPDATE")
assert(#viewer.finder.Profiles("") == 0, "Changing guilds clears both roster and linked profiles")
Deliver()
print("Verified native roster status, known guild alts, opt-in live BattleTag links, and roster access without shared files")

local main = Client("Robin Flint", "Switch Guild", "Test_06#1", 1421, { [424] = { objectives = { objective } } },
    { [171] = { rank = 35, cap = 75 } })
local guildmate = Client("Birch Cloud", "Switch Guild", nil, 1421, {})
local otherCharacterGUID = "Test-GUID-Robin Vale"
local switchRoster = {
    { name = "Robin-Flint", level = 18, guid = main.guid, presence = 1 },
    { name = "Robin-Vale", level = 18, guid = otherCharacterGUID, presence = 3 },
    { name = "Birch-Cloud", level = 18, guid = guildmate.guid, presence = 1 },
}
main.roster, guildmate.roster = switchRoster, switchRoster
main.finder.SetSharing(true)
main.finder.SetAccountSharing(true)
local mainLive = Deliver()
main.xp = 842
main.event(nil, "PLAYER_LOGOUT")
Deliver()
switchRoster[1].presence = 3
guildmate.event(nil, "GUILD_ROSTER_UPDATE")
local savedProfile = main.record.guildMatchProfile
assert(savedProfile and not savedProfile.body:find(main.tag, 1, true)
    and savedProfile.body:find(",1,;;", 1, true))
assert(not guildmate.record.guildMatchProfile, "Never save received guild profiles to the account")
time = time + 1800
rows = guildmate.finder.Profiles("robin flint 84%")
assert(#rows == 1 and not rows[1].live and rows[1].xp == 842 and rows[1].displayGoals[1].id == 424
    and rows[1].displayGoals[1].mask == 1 and #guildmate.finder.SuggestParties(2, "robin flint") == 0,
    "A guildmate can open the finder after logout and see the last received XP and quest goals")

local switched = Client("Robin Vale", "Switch Guild", main.tag, 1420, {})
local later = Client("Larch Reed", "Switch Guild", nil, 1420, {})
switchRoster[2].presence = 1
switched.roster, later.roster = switchRoster, switchRoster
switched.characters = {
    { key = switched.guid, record = switched.record },
    { key = main.guid, record = main.record },
}
rows = switched.finder.Profiles("robin flint 84%", true)
assert(#rows == 1 and rows[1].localSnapshot and rows[1].xp == 842 and rows[1].displayGoals[1].id == 424
    and rows[1].rosterSkills[1] == "Alchemy 35/75", "Switching reconstructs the offline card from the account")
assert(#later.finder.Profiles("robin flint 84%") == 0, "A fresh guildmate has no retained peer data on disk")

switched.finder.SetSharing(true)
switched.finder.SetAccountSharing(true)
Deliver()
assert(#later.finder.Profiles("robin flint 84%") == 0)
switched.finder.SetAltSharing(true)
local switchPackets = Deliver()
assert(Packet(switchPackets, "Srobin flint;"))
rows = later.finder.Profiles("test_06#1 robin flint 84%")
assert(#rows == 1 and not rows[1].live and rows[1].displayGoals[1].id == 424 and not rows[1].localSnapshot)
assert(#later.finder.SuggestParties(2, "robin flint") > 0, "A linked alt is suggested while its owner is online")
assert(#otherGuild.finder.Profiles("test_06#1") == 0)

switched.throttled = true
switched.finder.SetAltSharing(false)
switched.finder.SetQuestSharing(true)
switched.throttled = false
time = time + 5
switched.tick()
Deliver()
assert(#later.finder.Profiles("robin flint 84%") == 0 and #guildmate.finder.Profiles("robin flint 84%") == 1,
    "Disabling alt links withdraws their snapshots and leaves separately received profiles intact")

switched.finder.SetAltSharing(true)
Deliver()
switched.event(nil, "PLAYER_LOGOUT")
Deliver()
time = time + 1800
assert(#later.finder.Profiles("robin flint 84%") == 1, "Received alt snapshots remain visible after both characters log out")
assert(#later.finder.SuggestParties(2, "robin flint") == 0)
Receive(later, mainLive[1], nil, nil, nil, "X")
assert(#later.finder.Profiles("robin flint 84%") == 0, "A withdrawal removes a character's archived data")
Receive(later, Packet(switchPackets, "P"))
Receive(later, Packet(switchPackets, "A"))
Receive(later, Packet(switchPackets, "Srobin flint;"))
assert(#later.finder.Profiles("robin flint 84%") == 0, "A delayed snapshot cannot revive a withdrawn profile")

local returned = Client(main.name, main.guild, main.tag, 1421, main.quests)
returned.record = main.record
returned.roster = switchRoster
returned.xp = 900
returned.saved.guildFinderGuild = main.saved.guildFinderGuild
returned.saved.guildFinderQuests = main.saved.guildFinderQuests
returned.event(nil, "PLAYER_ENTERING_WORLD")
Deliver()
assert(#returned.finder.OwnProfile().displayGoals == 1
    and returned.record.guildMatchProfile.body:find(",1,;;", 1, true),
    "An opted-in character still shares active quest goals on login")
returned.finder.SetQuestSharing(false)
assert(returned.record.guildMatchProfile.body:find(",0,;;", 1, true),
    "Explicitly turning off quest sharing clears the saved goals")
returned.finder.SetSharing(false)
assert(not returned.record.guildMatchProfile, "Turning off profile sharing clears the saved profile")
Deliver()
print("Verified own account snapshots, background guild delivery, offline XP and quests, linked alt sharing, and withdrawal")

local sharedQuest, longLog = 190101, {}
for index = 1, 39 do longLog[9000 + index] = { index = index, objectives = { objective } } end
longLog[sharedQuest] = { index = 40, objectives = { objective } }
local tank = Client("Harper Vale", "Party Guild", "Test_05#1", 1421, longLog)
local healer = Client("Morgan Brook", "Party Guild", nil, 1421, { [sharedQuest] = { objectives = { objective } } })
local damage = Client("Parker Rose", "Party Guild", nil, 1421, { [sharedQuest] = { objectives = { objective } } })
local reader = Client("Taylor Reed", "Party Guild", nil, 1421, {})
tank.classID, healer.classID, damage.classID = 1, 5, 8
reader.level, healer.level = 32, 19
local partyRoster = {
    { name = tank.name, level = tank.level, guid = tank.guid, presence = 1, classID = 1 },
    { name = healer.name, level = healer.level, guid = healer.guid, presence = 1, classID = 5 },
    { name = damage.name, level = damage.level, guid = damage.guid, presence = 1, classID = 8 },
    { name = reader.name, level = reader.level, guid = reader.guid, presence = 1, classID = 3 },
}
for _, client in ipairs({ tank, healer, damage, reader }) do client.roster = partyRoster end

tank.finder.SetSharing(true)
local tankPackets = Deliver()
assert(Packet(tankPackets, "P") and Packet(tankPackets, "Q;") and #tankPackets > 2)
healer.finder.SetSharing(true)
damage.finder.SetSharing(true)
Deliver()
matches = reader.finder.SuggestParties(3)
assert(#matches == 1 and matches[1].both and matches[1].shared[1].id == sharedQuest and matches[1].shared[1].count == 3,
    "A read-only guildmate can find a balanced party using a shared quest near the end of a full log")
assert(#reader.finder.Profiles("mage") == 1 and not reader.record.guildMatchProfile)
partyRoster[2].presence = 3
reader.event(nil, "GUILD_ROSTER_UPDATE")
assert(#reader.finder.SuggestParties(3) == 0 and #reader.finder.Profiles("morgan")[1].displayGoals == 1,
    "A native offline update removes the character from suggestions even without a logout message")
partyRoster[2].presence = 1
reader.event(nil, "GUILD_ROSTER_UPDATE")

local lateReader = Client("Jamie Pine", "Party Guild", nil, 1421, {})
lateReader.roster = partyRoster
Receive(lateReader, Packet(tankPackets, "P"))
Receive(lateReader, Packet(tankPackets, "Q;"))
assert(#lateReader.finder.Profiles("harper")[1].displayGoals == 0, "Partial quest updates never appear")
for index = 3, #tankPackets do Receive(lateReader, tankPackets[index]) end
assert(#lateReader.finder.Profiles("harper")[1].displayGoals == 40)

tank.finder.SetQuestSharing(false)
Deliver()
assert(#reader.finder.Profiles("harper")[1].displayGoals == 0
    and #reader.finder.Profiles("harper")[1].skills == 0
    and reader.finder.SuggestParties(3)[1].shared[1].count == 2,
    "Withdrawing quest data leaves level and class available for a party")

tank.finder.SetQuestSharing(true)
tank.event(nil, "PLAYER_LOGOUT")
Deliver()
partyRoster[1].presence = 3
local tankAlt = Client("Harper Grove", tank.guild, tank.tag, 1420, {})
local switchReader = Client("Gale Fir", tank.guild, nil, 1421, {})
partyRoster[#partyRoster + 1] = { name = tankAlt.name, level = 18, guid = tankAlt.guid, presence = 1, classID = 8 }
tankAlt.roster, switchReader.roster = partyRoster, partyRoster
tankAlt.characters = { { key = tankAlt.guid, record = tankAlt.record }, { key = tank.guid, record = tank.record } }
tankAlt.finder.SetSharing(true)
tankAlt.finder.SetAccountSharing(true)
Deliver()
tankAlt.finder.SetAltSharing(true)
local altStart = Deliver()
assert(Packet(altStart, "Sharper vale;"))
assert(#switchReader.finder.Profiles("harper vale")[1].displayGoals == 5)
time = time + 5
tankAlt.tick()
assert(Packet(Deliver(), "Qharper vale;"))
local altProfile = switchReader.finder.Profiles("harper vale")[1]
assert(altProfile.availableThrough == tankAlt.name and #altProfile.displayGoals == 40,
    "A linked alt publishes the full saved quest log while its owner is on another guild character")
tankAlt.finder.SetIntent({ flags = 34, dungeon = 209, access = true })
Deliver()
local currentPartner = switchReader.finder.Profiles("harper", false, true)
assert(#currentPartner == 1 and currentPartner[1].intent.access and currentPartner[1].name == tankAlt.name)
tankAlt.finder.SetIntent(nil)
Deliver()
assert(#switchReader.finder.Profiles("harper", false, true) == 0)
print("Verified passive guild suggestions, full live and linked quest logs, atomic updates, class roles, and quest withdrawal")

local busyViewer = Client("Gale Hill", "Busy Guild", nil, 1421, {})
busyViewer.roster = {}
for index = 1, 35 do
    busyViewer.roster[index] = { name = "Player " .. index, level = 18, presence = 1, classID = 8 }
end
local completed = 0
local function Ready() completed = completed + 1 end
local result, pending = busyViewer.finder.SuggestParties(4, "", Ready)
assert(#result == 0 and pending)
for index = 1, 8 do
    busyViewer.roster[1].level = 18 + index % 2
    busyViewer.event(nil, "GUILD_ROSTER_UPDATE")
    result = busyViewer.finder.SuggestParties(4, "", Ready)
    local timers = busyViewer.timers
    busyViewer.timers = {}
    for _, callback in ipairs(timers) do callback() end
end
assert(completed > 0 and #result > 0 and #result[1].members == 4,
    "Suggestions finish and remain visible while roster updates arrive")

do
    local scout = Client("Map Scout", "Map Guild", nil, 1421, {})
    local watcher = Client("Map Watcher", "Map Guild", nil, 1420, {})
    watcher.legacyRoster = {
        {name=scout.name, guid=scout.guid, level=18, online=true},
        {name=watcher.name, guid=watcher.guid, level=18, online=true},
    }
    watcher.event(nil, "GUILD_ROSTER_UPDATE")
    local _, mapRoster = watcher.finder.GuildRoster()
    local key = "map scout"
    local function Location() return watcher.finder.MapPosition(key, mapRoster[key]) end
    local x = .375
    scout.finder.SetLocalPosition(function() return {mapID=1421, x=x, y=.5} end)
    assert(not scout.finder.MapSharing() and not Packet(Deliver(), "M"))
    scout.finder.SetMapSharing(true)
    local packet = assert(Packet(Deliver(), "M"))
    local pos = assert(Location())
    assert(pos.mapID == 1421 and math.abs(pos.x - x) < .00002 and math.abs(pos.y - .5) < .00002)
    time = time + 5
    scout.tick()
    assert(not Packet(Deliver(), "M"), "No stationary position spam")
    x, time = .7, time + 5
    scout.tick()
    Deliver()
    assert(math.abs(Location().x - x) < .00002)
    time = time + 26
    assert(not Location(), "Old positions expire")
    Receive(watcher, packet, "PARTY")
    Receive(watcher, packet, nil, nil, nil, "M58d,fffff,1")
    assert(not Location())
    scout.tick()
    Deliver()
    assert(Location(), "Stationary heartbeat restores the position")
    scout.room = {175, 50, 0, 389}
    scout.finder.SetLocalPosition(function() return nil end)
    time = time + 5
    scout.tick()
    assert(Packet(Deliver(), "MI"))
    pos = assert(Location())
    assert(pos.dungeon=="ragefirechasm" and not pos.mapID and math.abs(pos.dungeonX-.5)<.00002
        and math.abs(pos.dungeonY-.25)<.00002, "Room coordinates work without a native map")
    scout.finder.SetLocalPosition(function() return {mapID=222, x=.1, y=.4} end)
    time = time + 5
    scout.tick()
    assert(Packet(Deliver(), "MI"))
    assert(Location().mapID==222 and Location().dungeon=="ragefirechasm")
    Receive(watcher, packet, nil, nil, nil, "MIffff,1,1")
    Receive(watcher, packet, nil, nil, nil, "MI185,1,1:1,2,3")
    assert(Location().mapID==222, "Unknown instances and inconsistent native floors are rejected")
    scout.finder.SetMapSharing(false)
    assert(Packet(Deliver(), "MX") and not Location())
    scout.finder.SetMapSharing(true)
    Deliver()
    scout.guild = "Another Guild"
    scout.event(nil, "PLAYER_GUILD_UPDATE")
    assert(not scout.finder.MapSharing() and not Packet(Deliver(), "M"))
end
assert(forbiddenCalls==0,"Dedicated guild note APIs must not be called even through pcall")
