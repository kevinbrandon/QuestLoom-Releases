local _, addon = ...
local Finder = {}
addon.GuildFinder = Finder
local roster, parties = addon.GuildRoster, addon.GuildParties
local profiles, sync = addon.GuildProfile, addon.GuildSync

local PREFIX, CHANNEL = "QuestLoomGuild1", "GUILD"
local MAX_MESSAGE, MAX_SKILLS, MAX_QUESTS = 255, 16, 5
local MAX_MATCH_QUESTS, MAX_MATCH_PARTS = 64, 12
local UPDATE_INTERVAL, HEARTBEAT, LIVE_FOR, KEEP_FOR = 5, 55, 120, 900
local SEND = Enum and Enum.SendAddonMessageResult or { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8 }
local EMPTY = {}
local options, readRoute, changed, guild, guildKey, guildScope, clubID
local inWorld, watching, registered, ticker
local sent, sentAt, nextPublish, nextRequest, replyAt, withdrawal, sendStatus
local peers, withdrawn = {}, {}
local members, altPackets, clearAlts, matchPackets, matchSignature, submittedGoals
local rosterStats, nextRoster, recheckAt, lastRequest, checks
local storageListener
local matchVersion = 0
local partySearch
local localPosition, observedQuestOffer
local positions, lastPosition, positionAt = {}, nil, nil
local Tick

local function Readable(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

local function PublicTable(value)
    return Readable(value, "table") and not (_G.issecrettable and _G.issecrettable(value))
end

local function Integer(value, min, max)
    return Readable(value, "number") and value >= min and value <= max and value % 1 == 0
end

local function Name(value, limit)
    return Readable(value, "string") and #value > 0 and #value <= limit and not value:find("[%c|]")
end

local function BattleTag(value)
    return Name(value, 52) and value:match("^[^#%s,;]+#%d+$") or nil
end

function Finder.OwnBattleTag()
    if not _G.BNGetInfo then return end
    local ok, _, tag = pcall(_G.BNGetInfo)
    if ok then return BattleTag(tag) end
end

local function CurrentGuild()
    local member = _G.IsInGuild and _G.IsInGuild()
    if not Readable(member, "boolean") or not member or not _G.GetGuildInfo then return end
    local name, _, _, realm = _G.GetGuildInfo("player")
    if not Name(name, 128) then return end
    return name, name .. "\031" .. (Name(realm, 96) and realm or "")
end

local function UpdateGuild()
    local name, key = CurrentGuild()
    local club = key and (roster.ClubID() or (key == guildKey and clubID)) or nil
    local scope = key and (club and key .. "\031" .. club or key) or nil
    if scope == guildScope then return end
    guildScope, clubID = scope, club
    positions, lastPosition, positionAt = {}, nil, nil
    rosterStats, nextRoster, recheckAt, lastRequest, checks = nil, nil, nil, nil, 0
    profiles.SetScope(scope)
    guild, guildKey, peers, withdrawn = name, key, {}, {}
    members, altPackets, clearAlts = nil, nil, nil
    sent, sentAt, nextPublish, nextRequest, replyAt, withdrawal = nil, nil, nil, nil, nil, nil
    matchPackets, matchSignature, submittedGoals = nil, nil, nil
    partySearch = nil
    sendStatus = nil
    return true
end

local function Publishing()
    return guildKey ~= nil and options ~= nil and options.guildFinderGuild == guildKey
end

local function RefreshCrafters()
    if addon.Tracker and addon.Tracker.RefreshCrafters then addon.Tracker.RefreshCrafters() end
end

local function RefreshGuildViews()
    RefreshCrafters()
    if addon.SettingsPanel and addon.SettingsPanel.RefreshTab then addon.SettingsPanel.RefreshTab("Guild") end
    if addon.GuildLootView then addon.GuildLootView.RosterChanged() end
end

local function GuildMembers()
    if not guildKey then return EMPTY end
    if not members then
        local complete
        members, complete, rosterStats = roster.Read()
        recheckAt = rosterStats.issue and GetTime() + UPDATE_INTERVAL or nil
        profiles.Reconcile(members, complete)
    end
    return members
end

function Finder.GuildRoster()
    UpdateGuild()
    if inWorld and guildScope then
        -- A partial roster can fill in without another roster event.
        if recheckAt and GetTime() >= recheckAt then members = nil end
        return guildScope, GuildMembers()
    end
end

function Finder.GuildSettings()
    if not (inWorld and guildScope) then return end
    local settings = profiles.Settings(options, guildScope)
    if settings then
        if options.guildLoginSummary == nil then options.guildLoginSummary = settings.loginSummary == true end
        settings.loginSummary = nil
    end
    return settings
end

function Finder.GuildScope()
    return inWorld and guildScope or nil
end

function Finder.UIContext()
    UpdateGuild()
    local _, key = addon.CharacterStorage.Current()
    return guildScope, key
end

function Finder.GroupTravel(dungeon)
    if not (dungeon and localPosition and readRoute and addon.GuildGroups and addon.QuestieLocations) then return end
    for _, stop in ipairs(readRoute()) do
        if stop.questID and stop.mapID and addon.QuestieLocations.MatchesDungeon(dungeon, stop.questID, nil, stop.mapID) then
            return addon.GuildGroups.LocalTravel(localPosition(), stop)
        end
    end
end

function Finder.SetLocalPosition(read) localPosition = read end
function Finder.SetObservedQuestOffer(read) observedQuestOffer = read end
function Finder.ObservedQuestOffer(id) return observedQuestOffer and observedQuestOffer(id) end

function Finder.StartParty()
    local chat = addon.PartyQuestChat
    if options and chat and chat.PartyChannel() and addon.PartyPlan then
        options.partyRoute = true
        addon.PartyPlan.SettingsChanged()
    end
end

function Finder.SharedQuestGoals()
    local goals = {}
    local now = GetTime()
    for _, profile in pairs(peers) do
        if not profile.left and now - profile.at < LIVE_FOR then
            for _, goal in ipairs(profile.matchGoals or profile.goals or EMPTY) do goals[goal.id] = true end
        end
    end
    return goals
end

local function LinkingAlts()
    return Publishing() and options.guildFinderBattleTag == true and options.guildFinderAlts == true
end

local function SharingQuests()
    return Publishing() and options.guildFinderQuests == true
end

local function Register()
    local chat = _G.C_ChatInfo
    if not (chat and chat.RegisterAddonMessagePrefix and chat.SendAddonMessage) then return end
    if registered then return true end
    local ok, result = pcall(chat.RegisterAddonMessagePrefix, PREFIX)
    registered = ok and ((Readable(result, "number") and (result == 0 or result == 1))
        or (Readable(result, "boolean") and result))
    if not registered and chat.IsAddonMessagePrefixRegistered then
        ok, result = pcall(chat.IsAddonMessagePrefixRegistered, PREFIX)
        registered = ok and Readable(result, "boolean") and result
    end
    return registered
end

local function Send(message)
    local _, key = CurrentGuild()
    if not (guildKey and key == guildKey and #message <= MAX_MESSAGE) then return end
    if not Register() then
        sendStatus = "Guild addon messages unavailable"
        return
    end
    local chat = _G.C_ChatInfo
    if chat.InChatMessagingLockdown then
        local locked = chat.InChatMessagingLockdown()
        if not Readable(locked, "boolean") or locked then
            sendStatus = "Guild updates paused by WoW"
            return
        end
    end
    local engine = addon.GuildExchange and addon.GuildExchange.Current()
    if engine and not engine.queue.Allow(#message,message == "X" or message == "L") then return end
    local ok, result = pcall(chat.SendAddonMessage, PREFIX, message, CHANNEL)
    if ok and ((Readable(result, "number") and result == SEND.Success) or (Readable(result, "boolean") and result)) then
        if engine then engine.queue.sent=engine.queue.sent+#message end
        sendStatus = nil
        return true
    end
    local busy = Readable(result, "number") and (result == SEND.AddonMessageThrottle or result == SEND.ChannelThrottle)
    sendStatus = busy and "Guild channel busy" or "Guild update blocked by WoW"
end

local function PlayerLevel()
    local level = UnitLevel and UnitLevel("player")
    if Integer(level, 1, 255) then return level end
end

local function PlayerClass()
    if not UnitClass then return end
    local _, file, id = UnitClass("player")
    if Integer(id, 1, 255) then return id end
    if Readable(file, "string") then return parties.ClassID(file) end
end

local function PlayerXP(level)
    local cap = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if Integer(cap, 1, 255) and level >= cap then return 0, 0 end
    local xp, maximum = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
    if Integer(maximum, 1, 0x7fffffff) and Integer(xp, 0, maximum) then return xp, maximum end
end

local function PlayerMap()
    local id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    return Integer(id, 1, 0x7fffffff) and id or 0
end

local function Outstanding(questID)
    if not C_QuestLog.GetQuestObjectives then return 0 end
    local ok, objectives = pcall(C_QuestLog.GetQuestObjectives, questID)
    if not ok or not PublicTable(objectives) or #objectives > 16 then return 0 end
    local mask = 0
    for index, objective in ipairs(objectives) do
        if not PublicTable(objective) then return 0 end
        local have, need, _, finished = addon.Router.ObjectiveProgress(objective)
        if finished ~= true and not (have and need and need > 0 and have >= need) then
            if finished == nil and not (have and need and need > 0) then return 0 end
            mask = mask + 2 ^ (index - 1)
        end
    end
    return mask
end

local function Goals()
    local active = addon.QuestItems.GetActiveQuests()
    if not active or not (C_QuestLog and C_QuestLog.IsComplete) then return EMPTY end
    local goals, seen = {}, {}
    local function Add(id)
        if #goals == MAX_MATCH_QUESTS or not Integer(id, 1, 0x7fffffff) or not active[id] or seen[id] then return end
        local ready = C_QuestLog.IsComplete(id)
        if not Readable(ready, "boolean") then return end
        seen[id] = true
        goals[#goals + 1] = { id = id, stage = ready and "t" or "o", mask = ready and 0 or Outstanding(id) }
    end
    -- Guild goals use local quest candidates and progress from the player's log.
    for _, stop in ipairs(readRoute and readRoute() or EMPTY) do
        Add(stop.questID)
        if #goals == MAX_MATCH_QUESTS then return goals end
    end
    local rest = {}
    for id in pairs(active) do
        if not seen[id] then rest[#rest + 1] = id end
    end
    table.sort(rest, function(a, b)
        local first, second = active[a].index or math.huge, active[b].index or math.huge
        if first ~= second then return first < second end
        return a < b
    end)
    for _, id in ipairs(rest) do
        Add(id)
        if #goals == MAX_MATCH_QUESTS then break end
    end
    return goals
end

function Finder.PrivateQuestGoals() return Goals() end

local function EncodeSkills()
    local record = addon.CharacterStorage.Current()
    if not record then return "" end
    local rows = {}
    -- Reserve space for every reported profession before adding quest offers.
    for _, row in ipairs(addon.ProfessionKnowledge.List(record)) do
        local skill = row.skill
        if Integer(row.id, 1, 0xffff) and Integer(skill.rank, 1, 0xfff) then
            local cap = Integer(skill.cap, skill.rank, 0xfff) and skill.cap or 0
            rows[#rows + 1] = ("%04x%03x%03x"):format(row.id, skill.rank, cap)
            if #rows == MAX_SKILLS then break end
        end
    end
    return table.concat(rows)
end

local function Hex(value)
    return value and ("%x"):format(value) or ""
end

local function EncodeGoals(goals, limit)
    local rows = {}
    for index = 1, math.min(limit, #goals) do
        local goal = goals[index]
        rows[index] = ("%x,%s,%x"):format(goal.id, goal.stage, goal.mask)
    end
    if limit == MAX_MATCH_QUESTS then table.sort(rows) end
    return table.concat(rows, "/")
end

local function Profile(sharing)
    local level = PlayerLevel()
    if not level then return end
    local xp, maximum = PlayerXP(level)
    local tag = sharing and options.guildFinderBattleTag and Finder.OwnBattleTag() or ""
    local quests = sharing and SharingQuests()
    local goals = quests and Goals() or EMPTY
    local header = ("P%x,%x,%s,%s,"):format(level, PlayerMap(), Hex(xp), Hex(maximum))
    local seeking = sharing and sync and sync.Seeking()
    local skills = EncodeSkills():sub(1, math.floor((MAX_MESSAGE - #header - #tag - 4) / 10) * 10)
    local snapshot = xp ~= nil and header .. (quests and "1,;;" or "0,;;") .. EncodeGoals(goals, MAX_QUESTS)
    local body = header .. (seeking and "1," or "0,") .. tag .. ";" .. skills .. ";"
    if seeking then
        for count = math.min(#goals, MAX_QUESTS), 1, -1 do
            local encoded = EncodeGoals(goals, count)
            if #body + #encoded <= MAX_MESSAGE then body = body .. encoded break end
        end
    end
    return body, snapshot, goals
end

local function SkillLabel(id)
    local name = addon.ProfessionKnowledge.SkillLabel(id)
    if name then return name end
    local api = _G.C_SkillInfo
    if api and api.GetSkillLineInfoByID then
        local ok, info = pcall(api.GetSkillLineInfoByID, id)
        if ok and PublicTable(info) and Name(info.name, 96) then return info.name end
    end
    return "Profession " .. id
end

local function DecodeSkills(text)
    if #text % 10 ~= 0 or #text > MAX_SKILLS * 10 then return end
    local seen, skills = {}, {}
    for id, rank, cap in text:gmatch("(%x%x%x%x)(%x%x%x)(%x%x%x)") do
        id, rank, cap = tonumber(id, 16), tonumber(rank, 16), tonumber(cap, 16)
        if id == 0 or seen[id] or rank == 0 or (cap ~= 0 and cap < rank) then return end
        seen[id] = rank
        skills[#skills + 1] = SkillLabel(id) .. " " .. rank .. (cap > 0 and "/" .. cap or "")
    end
    table.sort(skills)
    return skills, seen
end

local function DecodeGoals(text, allowed, limit)
    if text == "" then return EMPTY end
    if not allowed then return end
    local goals, seen = {}, {}
    for row in (text .. "/"):gmatch("([^/]*)/") do
        local id, stage, mask = row:match("^(%x+),([ot]),(%x+)$")
        id, mask = tonumber(id or "", 16), tonumber(mask or "", 16)
        if not Integer(id, 1, 0x7fffffff) or not Integer(mask, 0, 0xffff)
            or (stage == "t" and mask ~= 0) or #goals == (limit or MAX_QUESTS) or seen[id] then return end
        seen[id] = true
        goals[#goals + 1] = { id = id, stage = stage, mask = mask }
    end
    return goals
end

local function Decode(body)
    local level, map, xp, maximum, looking, tag, skills, goals =
        body:match("^P(%x+),(%x+),(%x*),(%x*),([01]),([^;]*);(%x*);([^;]*)$")
    if not level or (tag ~= "" and not BattleTag(tag)) then return end
    level, map = tonumber(level, 16), tonumber(map, 16)
    if not Integer(level, 1, 255) or not Integer(map, 0, 0x7fffffff) then return end
    if xp ~= "" or maximum ~= "" then
        xp, maximum = tonumber(xp, 16), tonumber(maximum, 16)
        if not Integer(maximum, 0, 0x7fffffff) or not Integer(xp, 0, maximum) then return end
    else
        xp, maximum = nil, nil
    end
    looking = looking == "1"
    local ranks
    skills, ranks = DecodeSkills(skills)
    goals = DecodeGoals(goals, looking)
    if not skills or not goals then return end
    return { level = level, map = map, xp = xp, maximum = maximum, tag = tag ~= "" and tag or nil,
        skills = skills, skillRanks = ranks, goals = goals, looking = looking }
end

local function SnapshotTime()
    local at = GetServerTime and GetServerTime() or time()
    if Integer(at, 1, 0xffffffff) then return at end
end

local function RememberProfile(body, encoded, final)
    local record = body and addon.CharacterStorage.Current()
    local at = record and SnapshotTime()
    if not at then return end
    local saved = record.guildMatchProfile
    if type(saved) == "table" and saved.guild == guildKey then
        -- Starting a new session doesn't advertise old goals as a live offer.
        -- Keep the last shared ones in the personal snapshot until the player clears them or shares new ones.
        if options.guildFinderQuests == nil and Name(saved.body, MAX_MESSAGE) then
            local previousGoals = saved.body:match("^P%x+,%x+,%x+,%x+,1,;;([^;]+)$")
            if previousGoals and DecodeGoals(previousGoals, true) then
                body = body:gsub(",0,;;$", ",1,;;" .. previousGoals)
                encoded = saved.quests or previousGoals
            end
        end
        if not final and saved.body == body and saved.quests == encoded
            and Integer(saved.at, 1, at) and at - saved.at < HEARTBEAT then return end
    end
    record.guildMatchProfile = { guild = guildKey, at = at, body = body, quests = encoded }
end

local function DecodeSnapshot(body, at)
    local now = SnapshotTime()
    if not now or not Integer(at, 1, now + 60) or not Name(body, MAX_MESSAGE) then return end
    local profile = Decode(body)
    if not profile or profile.tag or profile.xp == nil then return end
    profile.snapshotAt = at
    return profile
end

local function SavedProfile(member)
    local saved = member.savedProfile
    if type(saved) == "table" and saved.guild == guildKey then
        local profile = DecodeSnapshot(saved.body, saved.at)
        if profile and Readable(saved.quests, "string") and #saved.quests <= MAX_MATCH_QUESTS * 16 then
            profile.matchGoals = DecodeGoals(saved.quests, true, MAX_MATCH_QUESTS)
        end
        return profile
    end
end

local function MatchPackets(alias, class, goals)
    matchVersion = math.max(matchVersion + 1, (SnapshotTime() or 0) * 1000)
    local header = ("Q%s;%.0f,"):format(alias, matchVersion)
    local width = MAX_MESSAGE - #header - 7
    local count = math.max(1, math.ceil(#goals / width))
    local packets = {}
    for part = 1, count do
        packets[part] = header .. ("%x,%x,%x;"):format(part, count, class or 0)
            .. goals:sub((part - 1) * width + 1, part * width)
    end
    return packets
end

local function AltPackets()
    if not LinkingAlts() or not Finder.OwnBattleTag() then return end
    local names, guildMembers = {}, GuildMembers()
    for key, member in pairs(guildMembers) do
        if member.alt and not member.ambiguous and #key <= 96 and not key:find(";", 1, true) then names[#names + 1] = key end
    end
    if #names == 0 then return end
    table.sort(names)
    local packets, packet = {}, "A+;"
    for _, name in ipairs(names) do
        if #packet + #name + 1 > MAX_MESSAGE then
            packets[#packets + 1], packet = packet, "A"
        end
        packet = packet .. name .. ";"
    end
    packets[#packets + 1] = packet
    for _, name in ipairs(names) do
        local member = guildMembers[name]
        local profile = SavedProfile(member)
        if profile then
            local snapshot = ("S%s;%x;%s"):format(name, profile.snapshotAt, member.savedProfile.body)
            if #snapshot <= MAX_MESSAGE then
                packets[#packets + 1] = snapshot
                if profile.matchGoals and #profile.matchGoals > #profile.goals then
                    for _, part in ipairs(MatchPackets(name, member.classID, member.savedProfile.quests)) do
                        packets[#packets + 1] = part
                    end
                end
            end
        end
    end
    return packets
end

local function SendDetails(goals)
    for _ = 1, 3 do
        local packets = matchPackets or altPackets
        if not packets or not Send(packets[1]) then return end
        table.remove(packets, 1)
        if #packets == 0 then
            if packets == matchPackets then
                matchPackets, submittedGoals = nil, goals
            else altPackets = nil end
        end
    end
end

local function Publish(now)
    if withdrawal and Send("X") then withdrawal = nil end
    if not Publishing() or (nextPublish and now < nextPublish) then return end
    local body, snapshot, goals = Profile(true)
    if not body then return end
    local encoded = EncodeGoals(goals, MAX_MATCH_QUESTS)
    RememberProfile(snapshot, encoded)
    if clearAlts then
        if not Send("A") then
            nextPublish = now + UPDATE_INTERVAL
            return
        end
        clearAlts = nil
    end
    local reply = replyAt and now >= replyAt
    local update = body ~= sent or now - sentAt >= HEARTBEAT or reply
    local class = PlayerClass()
    local signature = (class or 0) .. ":" .. encoded
    local refreshMatch = signature ~= matchSignature or reply or (sentAt and now - sentAt >= HEARTBEAT)
    if not update and not altPackets and not matchPackets and not refreshMatch then return end
    if update and Send(body) then
        sent, sentAt, replyAt = body, now, nil
        if not altPackets or reply then altPackets = AltPackets() end
    end
    if sent and refreshMatch then
        matchPackets, matchSignature = MatchPackets("", class, encoded), signature
    end
    SendDetails(goals)
    nextPublish = now + UPDATE_INTERVAL
end

-- Location sharing is independent of viewing the map or sharing a profile.
-- Only the consent is saved. Never put coordinates in retained snapshots.
function Finder.MapSharing()
    return guildScope ~= nil and options.guildMapGuild == guildScope
end

local function EncodePosition(id, x, y)
    if not Integer(id, 1, 65535) then return end
    if not (Readable(x, "number") and Readable(y, "number") and x >= 0 and y >= 0 and x <= 1 and y <= 1) then return end
    x, y = math.floor(x * 65535 + .5), math.floor(y * 65535 + .5)
    if x + y > 0 then return ("%x,%x,%x"):format(id, x, y) end
end

local function PositionMessage()
    if not (localPosition and Finder.MapSharing()) then return end
    local ok, point = pcall(localPosition)
    local native = ok and PublicTable(point) and EncodePosition(point.mapID, point.x, point.y)
    if addon.DungeonPosition then
        local x, y, _, key = addon.DungeonPosition("player")
        if key then
            local room = EncodePosition(addon.DungeonTiles[key].instance, x, y)
            if not room then return end
            -- Some clients also supply a separate native map for the current floor.
            if native and addon.QuestieLocations.DungeonForMap(point.mapID, key) then
                room = room .. ":" .. native
            end
            return "MI" .. room
        end
    end
    if native then return "M" .. native end
end

local function PublishPosition(now)
    if not inWorld or not guildScope then return end
    if Finder.MapSharing() and positionAt and now - positionAt < UPDATE_INTERVAL then return end
    local body = PositionMessage()
    if not body and not lastPosition then return end
    if body == lastPosition and now - positionAt < 15 then return end
    if Send(body or "MX") then lastPosition, positionAt = body, body and now end
end

local function DecodePosition(data)
    local id, x, y = data:match("^(%x+),(%x+),(%x+)$")
    if not id or #id > 4 or #x > 4 or #y > 4 then return end
    id, x, y = tonumber(id, 16), tonumber(x, 16), tonumber(y, 16)
    if id == 0 or x + y == 0 then return end
    return id, x/65535, y/65535
end

local function ReceivePosition(key, guid, body, now)
    if body == "MX" then positions[key] = nil return end
    if #body > 31 then return end
    local member = GuildMembers()[key]
    if not member or member.ambiguous or member.current or not member.online
        or (member.identityGUID and Name(guid, 96) and member.identityGUID ~= guid) then return end
    local pos = {guid=member.identityGUID, at=now}
    if body:sub(1, 2) == "MI" then
        local room, floor = body:match("^MI([^:]+):(.+)$")
        local instance, x, y = DecodePosition(room or body:sub(3))
        local dungeon = instance and addon.DungeonByInstance(instance)
        if not dungeon then return end
        pos.dungeon, pos.dungeonX, pos.dungeonY = dungeon, x, y
        if floor then
            pos.mapID, pos.x, pos.y = DecodePosition(floor)
            if not pos.mapID or not addon.QuestieLocations.DungeonForMap(pos.mapID, dungeon) then return end
        end
    else
        pos.mapID, pos.x, pos.y = DecodePosition(body:sub(2))
        if not pos.mapID then return end
    end
    positions[key] = pos
end

function Finder.MapPosition(key, member)
    local pos = positions[key]
    if not pos then return end
    if not member.online or member.ambiguous or pos.guid ~= member.identityGUID or GetTime() - pos.at >= 25 then
        positions[key] = nil
        return
    end
    return {mapID=pos.mapID, x=pos.x, y=pos.y, dungeon=pos.dungeon, dungeonX=pos.dungeonX, dungeonY=pos.dungeonY}
end

local function UpdateTicker()
    local needed = inWorld and guildKey and (watching or Publishing() or withdrawal or Finder.MapSharing()
        or lastPosition or (sync and sync.NeedsTick()))
    if needed and not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(UPDATE_INTERVAL, Tick)
    elseif not needed and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function Finder.WakeGuild() UpdateTicker() end

Tick = function()
    UpdateGuild()
    Publish(GetTime())
    PublishPosition(GetTime())
    if sync and inWorld and guildKey then sync.Tick(GetTime()) end
    UpdateTicker()
    if watching then changed() end
end

function Finder.SetIntent(value)
    UpdateGuild()
    if not (sync and inWorld and guildKey) then return end
    sync.SetIntent(value)
    nextPublish = nil
    Tick()
end

local function IsSelf(sender, guid)
    local player = UnitGUID and UnitGUID("player")
    if Name(guid, 96) and Name(player, 96) then return guid == player end
    local first, last
    if UnitFullName then first, last = UnitFullName("player") end
    if not Name(first, 96) then return false end
    sender, first = roster.Key(sender), roster.Key(first)
    if not Name(last, 96) then return sender == first end
    last = last:lower()
    local full = first:sub(-#last - 1) == " " .. last and first or first .. " " .. last
    return sender == full
end

local function ReceiveMatch(body, peer, now)
    if not peer or peer.left or now - peer.at >= LIVE_FOR then return end
    local alias, version, part, count, class, fragment =
        body:match("^Q([^;]*);(%d+),(%x+),(%x+),(%x+);([%x,ot/]*)$")
    if not alias then return end
    version, part, count, class = tonumber(version), tonumber(part, 16), tonumber(count, 16), tonumber(class, 16)
    if not Integer(version, 1, 0x1fffffffffffff) or not Integer(count, 1, MAX_MATCH_PARTS)
        or not Integer(part, 1, count) or not Integer(class, 0, 255) then return end
    local profile = peer
    if alias ~= "" then
        if not peer.alts or not peer.alts[alias] or not GuildMembers()[alias] then return end
        profile = peer.altProfiles and peer.altProfiles[alias]
    end
    if not profile or (profile.matchVersion and version <= profile.matchVersion) then return end
    local batch = profile.matchBatch
    if part == 1 and (not batch or version >= batch.version) then
        batch = { version = version, count = count, class = class, parts = {} }
        profile.matchBatch = batch
    end
    if not batch or batch.version ~= version or batch.count ~= count or batch.class ~= class
        or part ~= #batch.parts + 1 then return end
    batch.parts[part] = fragment
    if part ~= count then return end
    profile.matchBatch = nil
    local goals = DecodeGoals(table.concat(batch.parts), true, MAX_MATCH_QUESTS)
    if not goals then return end
    profile.matchVersion, profile.matchGoals = version, goals
    profile.classID = class > 0 and class or nil
end

local function Receive(prefix, body, channel, sender, guid)
    if not inWorld or not Readable(prefix, "string") or prefix ~= PREFIX
        or not Readable(channel, "string") or channel ~= CHANNEL
        or not Name(body, MAX_MESSAGE) or not Name(sender, 96) or IsSelf(sender, guid) then return end
    UpdateGuild()
    if not guildKey then return end
    local now = GetTime()
    if body == "?" then
        if Publishing() and not replyAt then
            replyAt = math.max(now, sentAt and sentAt + UPDATE_INTERVAL or now) + math.random() * UPDATE_INTERVAL
        end
        return
    end
    local key = roster.Key(sender)
    if not key then return end
    if body:sub(1, 1) == "M" then return ReceivePosition(key, guid, body, now) end
    local peer = peers[key]
    if body == "X" then
        peers[key] = nil
        withdrawn[key] = SnapshotTime()
        for _, publisher in pairs(peers) do
            if publisher.altProfiles then publisher.altProfiles[key] = nil end
        end
    elseif body == "L" then
        positions[key] = nil
        if peer then
            peer.left = true
            peer.matchVersion, peer.matchBatch = nil, nil
        end
    elseif body:sub(1, 1) == "A" then
        if not peer or not peer.tag or peer.left or now - peer.at >= LIVE_FOR then return end
        if body == "A" then
            peer.alts, peer.altProfiles, peer.keepsAltLinks = nil, nil, nil
        else
            local guildMembers = GuildMembers()
            peer.alts = peer.alts or {}
            for alias in body:sub(2):gmatch("([^;]+);") do
                if alias == "+" then peer.keepsAltLinks = true
                elseif alias ~= key and guildMembers[alias] then peer.alts[alias] = true end
            end
        end
    elseif body:sub(1, 1) == "S" then
        if not peer or not peer.tag or not peer.alts or peer.left or now - peer.at >= LIVE_FOR then return end
        local alias, at, snapshot = body:match("^S([^;]+);(%x+);(.+)$")
        if not alias or not peer.alts[alias] or not GuildMembers()[alias] then return end
        local profile = DecodeSnapshot(snapshot, tonumber(at, 16))
        if not profile or (withdrawn[alias] and profile.snapshotAt <= withdrawn[alias]) then return end
        peer.altProfiles = peer.altProfiles or {}
        local previous = peer.altProfiles[alias]
        if not previous or previous.snapshotAt <= profile.snapshotAt then
            if previous and previous.snapshotAt == profile.snapshotAt then
                profile.matchGoals, profile.classID, profile.matchVersion = previous.matchGoals, previous.classID, previous.matchVersion
            end
            peer.altProfiles[alias] = profile
        end
    elseif body:sub(1, 1) == "Q" then
        ReceiveMatch(body, peer, now)
    elseif peer and peer.body == body then
        if peer.left then peer.matchGoals = nil end
        peer.at, peer.left, peer.observedAt = now, nil, SnapshotTime()
        if not peer.keepsAltLinks then peer.alts = nil end
    else
        local profile = Decode(body)
        if not profile then return end
        profile.name, profile.body, profile.at, profile.observedAt = sender, body, now, SnapshotTime()
        if peer and not peer.left then
            profile.matchVersion, profile.matchBatch = peer.matchVersion, peer.matchBatch
            profile.matchGoals, profile.classID = peer.matchGoals, peer.classID
        end
        if peer and peer.tag == profile.tag then
            profile.altProfiles, profile.keepsAltLinks = peer.altProfiles, peer.keepsAltLinks
            if profile.keepsAltLinks then profile.alts = peer.alts end
        end
        peers[key] = profile
    end
    if watching then changed() end
end

function Finder.Status()
    local sharing = Publishing()
    return guild, sharing, sharing and options.guildFinderBattleTag == true, SharingQuests(), sendStatus,
        LinkingAlts()
end

function Finder.SetSharing(enabled)
    UpdateGuild()
    if not inWorld or not guildKey or enabled == Publishing() then return end
    if enabled then
        options.guildFinderGuild = guildKey
        options.guildFinderQuests = true
        options.guildFinderBattleTag, options.guildFinderAlts, withdrawal = nil, nil, nil
    else
        options.guildFinderGuild, options.guildFinderBattleTag, options.guildFinderAlts, options.guildFinderQuests = nil, nil, nil, nil
        local record = addon.CharacterStorage.Current()
        if record then record.guildMatchProfile = nil end
        withdrawal = true
    end
    sent, nextPublish, altPackets, clearAlts = nil, nil, nil, nil
    matchPackets, matchSignature, submittedGoals = nil, nil, nil
    Tick()
end

function Finder.SetMapSharing(enabled)
    UpdateGuild()
    if not inWorld or not guildScope then return end
    options.guildMapGuild = enabled and guildScope or nil
    Tick()
end

function Finder.SetAccountSharing(enabled)
    UpdateGuild()
    if not Publishing() or (enabled and not Finder.OwnBattleTag()) then return end
    options.guildFinderBattleTag = enabled or nil
    if not enabled then options.guildFinderAlts, clearAlts = nil, nil end
    -- If a changed privacy setting gets throttled, the next tick retries it.
    nextPublish, altPackets = nil, nil
    Tick()
end

function Finder.SetAltSharing(enabled)
    UpdateGuild()
    if not Publishing() or not options.guildFinderBattleTag or (enabled and not Finder.OwnBattleTag()) then return end
    options.guildFinderAlts = enabled or nil
    members, nextPublish, altPackets, clearAlts, replyAt = nil, nil, nil, not enabled or nil, GetTime()
    if enabled then roster.Request() end
    Tick()
end

function Finder.SetQuestSharing(enabled)
    UpdateGuild()
    if not Publishing() then return end
    options.guildFinderQuests = enabled == true
    if not enabled then
        local record = addon.CharacterStorage.Current()
        local saved = record and record.guildMatchProfile
        if type(saved) == "table" and saved.guild == guildKey and Name(saved.body, MAX_MESSAGE) then
            saved.body = saved.body:gsub(",1,;;.*$", ",0,;;")
            saved.quests = nil
        end
    end
    nextPublish, matchPackets, matchSignature = nil, nil, nil
    Tick()
end

local function RefreshRoster(requestProfiles)
    UpdateGuild()
    if not (inWorld and guildKey) then return end
    local now = GetTime()
    -- Only throttle outgoing requests. A click must always re-read the local
    -- APIs and reconcile sharing, even directly after opening the window.
    if not nextRoster or now >= nextRoster then
        nextRoster = now + 20
        lastRequest = roster.Request() and "Requested an update from WoW." or "WoW could not accept a roster request."
    else
        lastRequest = "Checked locally."
    end
    checks = checks + 1
    members = nil
    GuildMembers()
    if requestProfiles and (not nextRequest or now >= nextRequest) then
        nextRequest = now + 20
        Send("?")
    end
    if watching then changed() end
end

function Finder.Request() RefreshRoster(true) end
function Finder.RetryRoster() RefreshRoster(false) end

function Finder.RosterStatus()
    local stats = rosterStats
    if not stats then return "Waiting for WoW to load your roster." end
    local summary = ("Roster check %d · %d members · %d with character IDs · %d ambiguous"):format(
        checks or 0, stats.total, stats.guids, stats.ambiguous)
    local request = lastRequest
    if request and nextRoster then
        local remaining = math.ceil(nextRoster - GetTime())
        request = request .. (remaining > 0 and (" Next WoW request available in %d s."):format(remaining)
            or " Retry to request an update from WoW.")
    end
    return summary, request, stats.issue or stats.method
end

function Finder.SetWatching(value)
    watching = value or nil
    UpdateGuild()
    if not watching then partySearch = nil end
    if watching and inWorld and guildKey then Register() end
    UpdateTicker()
end

local function Zone(map)
    if map > 0 and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, map)
        if ok and PublicTable(info) and Name(info.name, 96) then return info.name end
    end
    return "Location unavailable"
end

local function XPStatus(row)
    if row.maximum == 0 then return "Max level" end
    if not row.maximum then return "XP unavailable" end
    local percent = math.floor(100 * row.xp / row.maximum)
    return ("%d%% · %d / %d XP"):format(percent, row.xp, row.maximum), percent
end

function Finder.Header()
    local record = addon.CharacterStorage.Current()
    if not record then return end
    local class = addon.GuildParties.Class(PlayerClass())
    local map = PlayerMap()
    return table.concat({ addon.CharacterStorage.CharacterName(record),
        ("%d %s"):format(PlayerLevel() or 0, class and class.name or ""), Zone(map) }, " · ")
end

function Finder.LocalXP(record)
    local saved = record and record.guildMatchProfile
    if type(saved) == "table" and saved.guild == guildKey then
        local row = DecodeSnapshot(saved.body, saved.at)
        if row then return row.xp, row.maximum end
    end
end

function Finder.OwnProfile()
    UpdateGuild()
    local record = addon.CharacterStorage.Current()
    if not record then return end
    local sharing = Publishing()
    local submitted = sharing and sent
    -- Decode the submitted payload so the card reflects what actually went
    -- out, including its disclosure settings and any quest goals that fit.
    local body, goals
    if submitted then body, goals = submitted, submittedGoals
    else
        local draft, _, currentGoals = Profile(sharing)
        body, goals = draft, currentGoals
    end
    local profile = body and Decode(body)
    if not profile then return end
    profile.name = addon.CharacterStorage.CharacterName(record)
    profile.displayGoals, profile.classID = goals or EMPTY, PlayerClass()
    profile.zone = Zone(profile.map)
    profile.xpText, profile.percent = XPStatus(profile)
    local member = roster.Self(GuildMembers())
    profiles.Merge(profile, member)
    profile.identity = profile.identity or select(2, addon.CharacterStorage.Current())
    profile.intent, profile.availableNow = sync and sync.Intent(), true
    profile.partyAccount, profile.key = "local", roster.Key(profile.name)
    if withdrawal then
        profile.shareStatus = "Withdrawal pending"
    elseif not sharing then
        profile.shareStatus = "Live profile off"
    elseif not submitted then
        profile.shareStatus = "Waiting to share"
    else
        local minutes = math.floor((GetTime() - sentAt) / 60)
        profile.shareStatus = minutes > 0 and ("Last sent %d min ago"):format(minutes) or "Sent to guild"
    end
    return profile
end

local function Fits(profile, terms)
    if terms == "" then return true end
    local class = parties.Class(profile.classID)
    local fields = table.concat({ profile.name, profile.tag or "", class and class.name or "", profile.zone, "level " .. profile.level,
        profile.ownerAlias or "",
        profile.xpText, table.concat(profile.rosterSkills or profile.skills, " ") }, " "):lower()
    for term in terms:gmatch("%S+") do
        local key, value = term:match("^(%a+):(.+)$")
        local matched
        if key == "class" then matched = class and class.name:lower():find(value, 1, true)
        elseif key == "zone" then matched = profile.zone:lower():find(value, 1, true)
        elseif key == "role" then
            local bits = addon.GuildFlags.Flags
            local flag = bits[value]
            matched = flag and addon.GuildFlags.Has(profile.intent and profile.intent.flags or profile.snapshot and profile.snapshot.flags, flag)
        elseif key == "level" then
            local low, high = value:match("^(%d+)%-(%d+)$")
            low, high = tonumber(low or value), tonumber(high or value)
            local level = profile.facts and profile.facts.level.value or profile.level
            matched = low and high and level >= low and level <= high
        elseif key == "owner" and value == "online" then matched = profile.availableNow or profile.availableThrough
        elseif key == "alt" and value == "offline" then matched = not profile.availableNow and (profile.alt or profile.ownerID or profile.availableThrough)
        elseif key == "fresh" then
            local now, hours = profiles.ServerTime(), tonumber(value)
            local at = profile.observedAt or profile.snapshotAt or profile.snapshot and profile.snapshot.observedAt
            matched = hours and hours >= 0 and now and at and at <= now and now - at <= hours * 3600
        elseif key == "known" and value == "yes" then matched = profile.snapshot ~= nil or profile.live
        elseif key == "dungeon" and addon.QuestieLocations then
            for _, goal in ipairs(profile.displayGoals or EMPTY) do
                if addon.QuestieLocations.MatchesDungeon(value, goal.id) then matched = true break end
            end
        else matched = fields:find(term, 1, true) end
        if not matched then return false end
    end
    return true
end

local function AddAlias(aliases, name, tag, snapshot, owner)
    local alias = aliases[name]
    if alias == nil then
        aliases[name] = { tag = tag, snapshot = snapshot, owner = owner }
    elseif alias then
        if alias.tag:lower() ~= tag:lower() then
            aliases[name] = false
        else
            if snapshot and (not alias.snapshot or alias.snapshot.snapshotAt < snapshot.snapshotAt) then
                alias.snapshot = snapshot
            end
            if owner and (not alias.owner or owner < alias.owner) then alias.owner = owner end
        end
    end
end

function Finder.Profiles(search, altsOnly, lookingOnly)
    UpdateGuild()
    local rows, groups = {}, {}
    local guildMembers = GuildMembers()
    if not next(peers) and not next(guildMembers) then return rows end
    local now = GetTime()
    local terms = (search or ""):lower()
    local candidates, aliases = {}, {}
    local ownTag = LinkingAlts() and Finder.OwnBattleTag() or nil
    local ownRecord = ownTag and addon.CharacterStorage.Current()
    local ownName = ownRecord and addon.CharacterStorage.CharacterName(ownRecord)
    local function Add(key, profile, member)
        profile.alt = member and member.alt
        if altsOnly and not profile.alt then return end
        profile.key = key
        profile.fixed = nil
        profile.ambiguous = member and member.ambiguous
        profile.ownerID, profile.ownerAlias, profile.ownerConflict = nil, nil, nil
        local intent = sync and sync.Lookup(key, now)
        profile.intent = (member and member.identityGUID and intent and member.identityGUID == intent.identity) and intent or nil
        profile.classID = (member and member.classID) or profile.classID
        profile.availableNow = profile.live or (member and member.online and not profile.left)
        profile.partyLevel = (not profile.live and member and member.level) or profile.level
        profile.contactable = not profile.alt and profile.availableNow
        profile.displayGoals = profile.matchGoals or profile.goals or EMPTY
        local alias = aliases[key]
        if alias and profile.tag and profile.tag:lower() ~= alias.tag:lower() then alias = nil end
        local tag = profile.tag or (alias and alias.tag)
        if profile.alt or (ownTag and tag and tag:lower() == ownTag:lower()) then
            profile.partyAccount = "local"
        else
            profile.partyAccount = tag and "account:" .. tag:lower() or "character:" .. key
        end
        local owner = (profile.alt and ownName) or (not profile.alt and alias and alias.owner)
        profile.availableThrough = not profile.availableNow and owner or nil
        local ownerIntent = profile.availableThrough and sync and sync.Lookup(roster.Key(profile.availableThrough), now)
        profile.ownerSwitching = ownerIntent and ownerIntent.switching or nil
        if not profile.fromRoster then
            profile.zone = profile.map > 0 and Zone(profile.map) or (member and member.zone) or "Location unavailable"
            profile.xpText, profile.percent = XPStatus(profile)
            profile.rosterSkills = #profile.skills == 0 and member and (member.savedSkills or member.skills) or nil
            profile.savedSkills = profile.rosterSkills ~= nil and member.savedSkills ~= nil
        end
        profile.rosterRanks = member and member.rosterRanks
        profiles.Merge(profile, member)
        local snapshot = profile.snapshot
        if snapshot then
            if snapshot.goals and not profile.live then profile.displayGoals = snapshot.goals end
            if snapshot.ownerName and snapshot.origin ~= profile.identity then
                profile.ownerAlias = snapshot.ownerName
                if snapshot.online and not profile.availableNow then profile.availableThrough = snapshot.ownerName end
            end
            if #snapshot.professions > 0 and not profile.live and not profile.savedSkills then
                local skills = {}
                for _,skill in ipairs(snapshot.professions) do
                    local skillID = addon.GuildManifest.latest.professions[skill.id]
                    skills[#skills+1] = SkillLabel(skillID) .. " " .. skill.skill
                end
                profile.rosterSkills = skills
            end
        end
        profile.legacyPartyAccount = profile.partyAccount
        if lookingOnly and not (profile.availableNow and (profile.intent or (profile.live and profile.looking))) then return end
        profile.accountKey = profile.alt and "my guild alts" or (profile.tag or profile.name):lower()
        local score = profile.live and 2 or profile.availableNow and 1 or 0
        groups[profile.accountKey] = math.max(groups[profile.accountKey] or 0, score)
        rows[#rows + 1] = profile
    end
    for key, profile in pairs(peers) do
        local age, member = now - profile.at, guildMembers[key]
        if age >= KEEP_FOR and not member then
            peers[key] = nil
        else
            profile.age = age
            profile.live = not profile.left and age < LIVE_FOR and (not member or member.online ~= false)
            candidates[key] = profile
            if profile.tag then
                for alias in pairs(profile.live and profile.alts or EMPTY) do
                    AddAlias(aliases, alias, profile.tag, nil, profile.name)
                end
                for alias, snapshot in pairs(profile.altProfiles or EMPTY) do
                    AddAlias(aliases, alias, profile.tag, snapshot)
                end
            end
        end
    end
    local wallTime = SnapshotTime()
    for key, member in pairs(guildMembers) do
        if not member.current then
            local alias, direct = aliases[key], candidates[key]
            local snapshot, tag
            if member.alt then
                snapshot, tag = SavedProfile(member), ownTag
            elseif alias and (not direct or not direct.tag or direct.tag:lower() == alias.tag:lower()) then
                snapshot, tag = alias.snapshot, alias.tag
            end
            if snapshot and (not direct or (not direct.live and snapshot.snapshotAt >= (direct.observedAt or 0))) then
                snapshot.name, snapshot.tag, snapshot.localSnapshot = member.name, tag, member.alt
                snapshot.left = direct and direct.left
                snapshot.age = math.max(0, (wallTime or snapshot.snapshotAt) - snapshot.snapshotAt)
                candidates[key] = snapshot
            elseif not direct then
                candidates[key] = { name = member.name, tag = tag,
                    level = member.level, zone = member.zone or "Location unavailable",
                    skills = member.savedSkills or member.skills, savedSkills = member.savedSkills ~= nil,
                    fromRoster = true, online = member.online, xpText = "XP unavailable" }
            end
        end
    end
    for key, profile in pairs(candidates) do
        local member = guildMembers[key]
        if not (member and member.current) then Add(key, profile, member) end
    end
    if addon.GuildOwners then addon.GuildOwners.Attach(rows) end
    if terms ~= "" then for i = #rows, 1, -1 do if not Fits(rows[i], terms) then table.remove(rows, i) end end end
    table.sort(rows, function(a, b)
        if a.accountKey ~= b.accountKey then
            local first, second = groups[a.accountKey], groups[b.accountKey]
            if first ~= second then return first > second end
            return a.accountKey < b.accountKey
        end
        if (a.live == true) ~= (b.live == true) then return a.live == true end
        if (a.availableNow == true) ~= (b.availableNow == true) then return a.availableNow == true end
        return a.name < b.name
    end)
    return rows
end

function Finder.SuggestParties(size, search, onReady, filters, purpose)
    UpdateGuild()
    if not inWorld or not guildKey then return EMPTY end
    local candidates = {}
    local function Add(profile, availableThrough, goals)
        if not profile.key then return end
        local level = profile.partyLevel or profile.level
        if filters then
            if filters.minimum and level < filters.minimum or filters.maximum and level > filters.maximum then return end
            local intent = profile.intent
            local flags = intent and intent.flags or filters.planning and profile.snapshot and profile.snapshot.flags
            if filters.role and profile.partyAccount~="local" and not addon.GuildFlags.Has(flags, filters.role) then return end
        end
        candidates[#candidates + 1] = {
            key = profile.key, name = profile.name, partyAccount = profile.partyAccount or profile.legacyPartyAccount,
            level = level,
            classID = profile.classID, map = profile.map, zone = profile.zone, xpText = profile.xpText,
            tag = profile.tag, skills = profile.rosterSkills or profile.skills, goals = goals,
            availableThrough = availableThrough, availableNow = profile.availableNow, intent = profile.intent,
            snapshot = profile.snapshot, ownerAlias = profile.ownerAlias, ownerID = profile.ownerID, facts = profile.facts,
            alt = profile.alt, live = profile.live, observedAt = profile.observedAt,
        }
    end
    local own = Finder.OwnProfile()
    local profilesList = Finder.Profiles("")
    if own then
        own.key, own.partyAccount = roster.Key(own.name), "local"
        if addon.GuildOwners then addon.GuildOwners.Attach(profilesList, own) end
        Add(own, nil, own.displayGoals)
    end
    for _, profile in ipairs(profilesList) do
        if profile.availableNow or (not filters and profile.availableThrough)
            or (filters and (filters.planning or (filters.mode == "switching" and profile.availableThrough and profile.ownerSwitching))) then
            local goals = (profile.live or profile.availableThrough or filters and filters.planning) and profile.displayGoals or EMPTY
            Add(profile, profile.availableThrough, goals)
        end
    end
    local terms = (search or ""):lower()
    for _, profile in ipairs(candidates) do profile.matchesSearch = Fits(profile, terms) end
    local function Matches(profile) return profile.matchesSearch end
    if not onReady then return parties.Suggest(candidates, size, Matches) end

    table.sort(candidates, function(a, b) return a.key < b.key end)
    local query = tostring(size or 0) .. "\n" .. terms
    if filters then
        query = table.concat({ query, filters.minimum or 0, filters.maximum or 60, filters.role or 0, filters.mode or "ready" }, ":")
    end
    local inputs = { query }
    for _, profile in ipairs(candidates) do
        inputs[#inputs + 1] = table.concat({ profile.key, profile.name, profile.partyAccount, profile.level,
            profile.classID or 0, profile.map or 0, profile.availableThrough or "", profile.matchesSearch and 1 or 0,
            EncodeGoals(profile.goals, MAX_MATCH_QUESTS) }, "\031")
    end
    local signature = table.concat(inputs, "\n")
    local function AvailableResults(results)
        if not results then return EMPTY end
        local available, visible = {}, {}
        for _, profile in ipairs(candidates) do available[profile.key] = profile.partyAccount end
        for _, party in ipairs(results) do
            local present = true
            for _, profile in ipairs(party.members) do
                if available[profile.key] ~= profile.partyAccount then present = false break end
            end
            if present then visible[#visible + 1] = party end
        end
        return visible
    end
    partySearch = partySearch or {}
    local slot = purpose or "main"
    local running = partySearch[slot]
    local sameQuery = running and running.query == query
    if sameQuery and running.signature == signature then
        return running.results or AvailableResults(running.previous), running.results == nil, profilesList
    end
    -- Let the current search finish while guild updates arrive. A new query can replace it immediately.
    if sameQuery and not running.results then return AvailableResults(running.previous), true, profilesList end
    local job = { query = query, signature = signature, previous = sameQuery and running.results or nil }
    partySearch[slot] = job
    if #candidates <= 24 or not C_Timer or not C_Timer.After then
        job.results = parties.Suggest(candidates, size, Matches)
        return job.results, false, profilesList
    end

    local step = parties.Begin(candidates, size, Matches)
    local function Continue()
        if not partySearch or partySearch[slot] ~= job then return end
        job.results = step(6)
        if job.results then
            job.previous = nil
            onReady()
        else C_Timer.After(0, Continue) end
    end
    C_Timer.After(0, Continue)
    return AvailableResults(job.previous), true, profilesList
end

function Finder.Init(saved, route, onChanged)
    options, readRoute, changed = saved, route, onChanged
    if addon.GuildWorkspace then addon.GuildWorkspace.Init(saved) end
    if addon.GuildWorkspace and addon.CharacterStorage.Listen and not storageListener then
        storageListener = true
        addon.CharacterStorage.Listen(function(kind)
            if kind == "professions" then
                addon.GuildWorkspace.InvalidatePreview()
                if addon.GuildLootView then addon.GuildLootView.RosterChanged() end
            end
            if (kind == "professions" or kind == "inventory") and addon.GuildExchange then addon.GuildExchange.Mark(kind) end
            if watching then changed() end
        end)
    end
    if addon.GuildLootView then addon.GuildLootView.Init(options) end
    if sync then
        sync.Init(options, Finder.GuildRoster, function()
            RefreshCrafters()
            UpdateTicker()
            if addon.GuildLootView then addon.GuildLootView.RosterChanged() end
            if watching then changed() end
            if addon.GuildServiceView then addon.GuildServiceView.Refresh() end
        end)
    end
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE",
        "GUILD_ROSTER_UPDATE", "INITIAL_CLUBS_LOADED", "CLUB_MEMBER_UPDATED", "CLUB_MEMBERS_UPDATED",
        "CLUB_MEMBER_PRESENCE_UPDATED", "PLAYER_LOGOUT", "PLAYER_XP_UPDATE", "UPDATE_EXHAUSTION", "ZONE_CHANGED_NEW_AREA",
        "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "QUEST_DATA_LOAD_RESULT",
        "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
        "TRAIT_TREE_CURRENCY_INFO_UPDATED", "UPDATE_FACTION", "MAIL_SEND_INFO_UPDATE", "MAIL_CLOSED", "MAIL_SEND_SUCCESS" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, prefix, body, channel, sender, ...)
        if event == "MAIL_SEND_INFO_UPDATE" or event == "MAIL_CLOSED" or event == "MAIL_SEND_SUCCESS" then
            if addon.GuildLootView then addon.GuildLootView.MailChanged(event) end
            return
        end
        local exchange = addon.GuildExchange
        if exchange then
            if event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then exchange.Mark("quests")
            elseif event == "UPDATE_FACTION" then exchange.Mark("settings")
            elseif event == "PLAYER_LEVEL_UP" then exchange.Mark("supplies")
            elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_XP_UPDATE" then exchange.Mark("zone")
            elseif event:find("TALENT") or event:find("TRAIT") then exchange.Mark("gear") end
        end
        if event == "QUEST_LOG_UPDATE" then return end
        if event == "PLAYER_LEVEL_UP" or event:find("TALENT") or event:find("TRAIT") then
            if addon.GuildLootView then addon.GuildLootView.RosterChanged() end
            if event == "PLAYER_LEVEL_UP" then return end
        end
        if event == "CHAT_MSG_ADDON" then
            if not sync or not sync.Receive(prefix, body, channel, sender) then Receive(prefix, body, channel, sender, select(6, ...)) end
        elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" or event == "PLAYER_EQUIPMENT_CHANGED" then
            local changedItem = event == "PLAYER_EQUIPMENT_CHANGED" or addon.GuildGear and addon.GuildGear.ItemLoaded(prefix, body)
            if changedItem and exchange then exchange.Mark("gear") end
            if changedItem and addon.GuildLootView then addon.GuildLootView.RosterChanged() end
            if changedItem and addon.GuildWorkspace then addon.GuildWorkspace.InvalidateEquipment() end
            if watching then changed() end
        elseif event == "BAG_UPDATE_DELAYED" or event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED"
            or event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            if event == "BAG_UPDATE_DELAYED" and inWorld and addon.GuildServices then addon.GuildServices.Record() end
            if watching then changed() end
        elseif event == "QUEST_DATA_LOAD_RESULT" then
            if watching and Readable(prefix, "number") and addon.GuildPresentation and addon.GuildPresentation.QuestLoaded(prefix) then changed() end
        elseif event == "PLAYER_XP_UPDATE" or event == "UPDATE_EXHAUSTION" or event == "ZONE_CHANGED_NEW_AREA" then
            if addon.GuildServices and inWorld then addon.GuildServices.Record() end
            if addon.GuildWorkspace then addon.GuildWorkspace.InvalidatePreview() end
            if watching then changed() end
        elseif event == "QUEST_TURNED_IN" or event == "PLAYER_TALENT_UPDATE" or event == "UPDATE_FACTION"
            or event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "TRAIT_TREE_CURRENCY_INFO_UPDATED" then
            if addon.GuildWorkspace then addon.GuildWorkspace.InvalidatePreview() end
            if watching then changed() end
        elseif event == "PLAYER_LOGOUT" then
            if lastPosition then Send("MX") end
            if sync and sync.Seeking() then sync.SetIntent(nil) end
            if withdrawal then Send("X")
            elseif Publishing() then
                if clearAlts then Send("A") end
                local finalProfile, snapshot, goals = Profile(true)
                RememberProfile(snapshot, EncodeGoals(goals, MAX_MATCH_QUESTS), true)
                if finalProfile and finalProfile ~= sent then Send(finalProfile) end
                if sent or finalProfile then Send("L") end
            end
            if exchange and exchange.Current() then exchange.Current().Leave() exchange.Stop() end
            inWorld = nil
            UpdateTicker()
        elseif event == "GUILD_ROSTER_UPDATE" or event == "INITIAL_CLUBS_LOADED"
            or ((event == "CLUB_MEMBER_UPDATED" or event == "CLUB_MEMBERS_UPDATED" or event == "CLUB_MEMBER_PRESENCE_UPDATED")
                and Readable(prefix, "number") and prefix == roster.ClubID()) then
            local joined = UpdateGuild()
            members = nil
            RefreshGuildViews()
            if joined then
                if inWorld and guildKey then Register() end
                Tick()
            elseif watching then changed() end
        else
            if event == "PLAYER_ENTERING_WORLD" then
                inWorld = true
                if options.explainTransition then
                    print("QuestLoom · Manage any previous guild note text manually in WoW. Guild Info now uses addon messages.")
                    options.explainTransition = nil
                end
            end
            if UpdateGuild() or event == "PLAYER_ENTERING_WORLD" then
                RefreshGuildViews()
                if inWorld and guildKey then
                    Register()
                    if sync then sync.Register() end
                    if watching then Finder.Request() else roster.Request() end
                end
                Tick()
                if addon.GuildServices and inWorld and guildKey then
                    addon.GuildServices.Record()
                    local settings = Finder.GuildSettings()
                    if event == "PLAYER_ENTERING_WORLD" and settings and options.guildLoginSummary and C_Timer and C_Timer.After then
                        local loginGuild = guildScope
                        C_Timer.After(2, function()
                            if guildScope == loginGuild and options.guildLoginSummary and addon.GuildWorkspace and not addon.GuildWorkspace.Visible() then
                                addon.GuildWorkspace.Open("Overview")
                            end
                        end)
                    end
                end
            end
        end
    end)
end
