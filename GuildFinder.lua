local _, addon = ...
local Finder = {}
addon.GuildFinder = Finder
local roster = addon.GuildRoster

local PREFIX, CHANNEL = "QuestLoomGuild1", "GUILD"
local MAX_MESSAGE, MAX_SKILLS, MAX_QUESTS = 255, 16, 5
local UPDATE_INTERVAL, HEARTBEAT, LIVE_FOR, KEEP_FOR = 5, 55, 120, 900
local SEND = Enum and Enum.SendAddonMessageResult or { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8 }
local EMPTY = {}
local options, readRoute, changed, guild, guildKey
local inWorld, watching, seeking, registered, ticker
local sent, sentAt, nextPublish, nextRequest, replyAt, withdrawal, sendStatus
local peers, withdrawn = {}, {}
local members, altPackets, clearAlts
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
    if key == guildKey then return end
    guild, guildKey, peers, withdrawn = name, key, {}, {}
    members, altPackets, clearAlts = nil, nil, nil
    seeking, sent, sentAt, nextPublish, nextRequest, replyAt, withdrawal = nil, nil, nil, nil, nil, nil, nil
    sendStatus = nil
    return true
end

local function Publishing()
    return guildKey ~= nil and options ~= nil and options.guildFinderGuild == guildKey
end

local function GuildMembers()
    if not guildKey then return EMPTY end
    if not members then members = roster.Read() end
    return members
end

local function LinkingAlts()
    return Publishing() and options.guildFinderBattleTag == true and options.guildFinderAlts == true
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
    local ok, result = pcall(chat.SendAddonMessage, PREFIX, message, CHANNEL)
    if ok and ((Readable(result, "number") and result == SEND.Success) or (Readable(result, "boolean") and result)) then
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
        if #goals == MAX_QUESTS or not Integer(id, 1, 0x7fffffff) or not active[id] or seen[id] then return end
        local ready = C_QuestLog.IsComplete(id)
        if not Readable(ready, "boolean") then return end
        seen[id] = true
        goals[#goals + 1] = { id = id, stage = ready and "t" or "o", mask = ready and 0 or Outstanding(id) }
    end
    -- Guild goals use local quest candidates and progress from the player's log.
    for _, stop in ipairs(readRoute and readRoute() or EMPTY) do
        Add(stop.questID)
        if #goals == MAX_QUESTS then return goals end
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
        if #goals == MAX_QUESTS then break end
    end
    return goals
end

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

local function Profile(sharing)
    local level = PlayerLevel()
    if not level then return end
    local xp, maximum = PlayerXP(level)
    local tag = sharing and options.guildFinderBattleTag and Finder.OwnBattleTag() or ""
    local looking = sharing and seeking
    local header = ("P%x,%x,%s,%s,%d,"):format(level, PlayerMap(), Hex(xp), Hex(maximum), looking and 1 or 0)
    local skills = EncodeSkills():sub(1, math.floor((MAX_MESSAGE - #header - #tag - 2) / 10) * 10)
    local body, goals = header .. tag .. ";" .. skills .. ";", ""
    if looking then
        local rows, length = {}, #body
        for _, goal in ipairs(Goals()) do
            local row = ("%x,%s,%x"):format(goal.id, goal.stage, goal.mask)
            length = length + #row + (#rows > 0 and 1 or 0)
            if length > MAX_MESSAGE then break end
            rows[#rows + 1] = row
        end
        goals = table.concat(rows, "/")
    end
    return body .. goals, xp ~= nil and header .. ";;" .. goals or nil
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
        seen[id] = true
        skills[#skills + 1] = SkillLabel(id) .. " " .. rank .. (cap > 0 and "/" .. cap or "")
    end
    table.sort(skills)
    return skills
end

local function DecodeGoals(text, looking)
    if text == "" then return EMPTY end
    if not looking then return end
    local goals, seen = {}, {}
    for row in (text .. "/"):gmatch("([^/]*)/") do
        local id, stage, mask = row:match("^(%x+),([ot]),(%x+)$")
        id, mask = tonumber(id or "", 16), tonumber(mask or "", 16)
        if not Integer(id, 1, 0x7fffffff) or not Integer(mask, 0, 0xffff)
            or (stage == "t" and mask ~= 0) or #goals == MAX_QUESTS or seen[id] then return end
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
    skills, goals = DecodeSkills(skills), DecodeGoals(goals, looking)
    if not skills or not goals then return end
    return { level = level, map = map, xp = xp, maximum = maximum, tag = tag ~= "" and tag or nil,
        skills = skills, goals = goals, looking = looking }
end

local function SnapshotTime()
    local at = GetServerTime and GetServerTime() or time()
    if Integer(at, 1, 0xffffffff) then return at end
end

local function RememberProfile(body, final)
    local record = body and addon.CharacterStorage.Current()
    local at = record and SnapshotTime()
    if not at then return end
    local saved = record.guildMatchProfile
    if type(saved) == "table" and saved.guild == guildKey then
        -- Starting a new session doesn't advertise old goals as a live offer.
        -- Keep the last shared ones in the personal snapshot until the player clears them or shares new ones.
        if seeking == nil and Name(saved.body, MAX_MESSAGE) then
            local previousGoals = saved.body:match("^P%x+,%x+,%x+,%x+,1,;;([^;]+)$")
            if previousGoals and DecodeGoals(previousGoals, true) then
                body = body:gsub(",0,;;$", ",1,;;" .. previousGoals)
            end
        end
        if not final and saved.body == body and Integer(saved.at, 1, at) and at - saved.at < HEARTBEAT then return end
    end
    record.guildMatchProfile = { guild = guildKey, at = at, body = body }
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
        return DecodeSnapshot(saved.body, saved.at)
    end
end

local function AltPackets()
    if not LinkingAlts() or not Finder.OwnBattleTag() then return end
    local names, guildMembers = {}, GuildMembers()
    for key, member in pairs(guildMembers) do
        if member.alt and #key <= 96 and not key:find(";", 1, true) then names[#names + 1] = key end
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
            if #snapshot <= MAX_MESSAGE then packets[#packets + 1] = snapshot end
        end
    end
    return packets
end

local function SendAlts()
    for _ = 1, 3 do
        if not altPackets or not Send(altPackets[1]) then return end
        table.remove(altPackets, 1)
        if #altPackets == 0 then altPackets = nil end
    end
end

local function Publish(now)
    if withdrawal and Send("X") then withdrawal = nil end
    if not Publishing() or (nextPublish and now < nextPublish) then return end
    local body, snapshot = Profile(true)
    if not body then return end
    RememberProfile(snapshot)
    if clearAlts then
        if not Send("A") then
            nextPublish = now + UPDATE_INTERVAL
            return
        end
        clearAlts = nil
    end
    local reply = replyAt and now >= replyAt
    local update = body ~= sent or now - sentAt >= HEARTBEAT or reply
    if not update and not altPackets then return end
    if update and Send(body) then
        sent, sentAt, replyAt = body, now, nil
        if not altPackets or reply then altPackets = AltPackets() end
    end
    SendAlts()
    nextPublish = now + UPDATE_INTERVAL
end

local function UpdateTicker()
    local needed = inWorld and guildKey and (watching or Publishing() or withdrawal)
    if needed and not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(UPDATE_INTERVAL, Tick)
    elseif not needed and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

Tick = function()
    UpdateGuild()
    Publish(GetTime())
    UpdateTicker()
    if watching then changed() end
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
    local peer = peers[key]
    if body == "X" then
        peers[key] = nil
        withdrawn[key] = SnapshotTime()
        for _, publisher in pairs(peers) do
            if publisher.altProfiles then publisher.altProfiles[key] = nil end
        end
    elseif body == "L" then
        if peer then peer.left = true end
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
        if not previous or previous.snapshotAt <= profile.snapshotAt then peer.altProfiles[alias] = profile end
    elseif peer and peer.body == body then
        peer.at, peer.left, peer.observedAt = now, nil, SnapshotTime()
        if not peer.keepsAltLinks then peer.alts = nil end
    else
        local profile = Decode(body)
        if not profile then return end
        profile.name, profile.body, profile.at, profile.observedAt = sender, body, now, SnapshotTime()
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
    return guild, sharing, sharing and options.guildFinderBattleTag == true, sharing and seeking == true, sendStatus,
        LinkingAlts()
end

function Finder.SetSharing(enabled)
    UpdateGuild()
    if not inWorld or not guildKey or enabled == Publishing() then return end
    if enabled then
        options.guildFinderGuild = guildKey
        options.guildFinderBattleTag, options.guildFinderAlts, withdrawal = nil, nil, nil
    else
        options.guildFinderGuild, options.guildFinderBattleTag, options.guildFinderAlts, seeking = nil, nil, nil, nil
        local record = addon.CharacterStorage.Current()
        if record then record.guildMatchProfile = nil end
        withdrawal = true
    end
    sent, nextPublish, altPackets, clearAlts = nil, nil, nil, nil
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

function Finder.SetSeeking(enabled)
    UpdateGuild()
    if not Publishing() then return end
    seeking = enabled == true
    if not seeking then
        local record = addon.CharacterStorage.Current()
        local saved = record and record.guildMatchProfile
        if type(saved) == "table" and saved.guild == guildKey and Name(saved.body, MAX_MESSAGE) then
            saved.body = saved.body:gsub(",1,;;.*$", ",0,;;")
        end
    end
    nextPublish, altPackets = nil, nil
    Tick()
end

function Finder.Request()
    UpdateGuild()
    local now = GetTime()
    if not (inWorld and guildKey) or (nextRequest and now < nextRequest) then return end
    nextRequest = now + 20
    roster.Request()
    members = nil
    Send("?")
    if watching then changed() end
end

function Finder.SetWatching(value)
    watching = value or nil
    UpdateGuild()
    if watching and inWorld and guildKey then Register() end
    UpdateTicker()
end

local function Overlaps(a, b)
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then return true end
        a, b = math.floor(a / 2), math.floor(b / 2)
    end
    return false
end

local function Match(profile, map, level, goals, ancestors)
    if not profile.looking or not level or math.abs(level - profile.level) > 5 then return 0 end
    local nearby = map > 0 and profile.map == map
    local common, catchUp = 0
    for _, own in ipairs(goals) do
        for _, other in ipairs(profile.goals) do
            if own.id == other.id then
                if own.stage == other.stage and (own.stage == "t" or Overlaps(own.mask, other.mask)) then
                    common = common + 1
                elseif own.stage ~= other.stage then catchUp = true end
            elseif nearby and (ancestors(own.id)[other.id] or ancestors(other.id)[own.id]) then
                catchUp = true
            end
        end
    end
    if common > 0 then
        return 30 + common * 3 + (nearby and 1 or 0),
            common == 1 and "1 shared quest" or (common .. " shared quests")
    end
    if nearby and catchUp then return 20, "Catch up on a shared quest chain" end
    if nearby then return 10, "Level together in this zone" end
    return 0, profile.live and "Looking for quest partners" or nil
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

function Finder.OwnProfile()
    UpdateGuild()
    local record = addon.CharacterStorage.Current()
    if not record then return end
    local sharing = Publishing()
    local submitted = sharing and sent
    -- Decode the submitted payload so the card reflects what actually went
    -- out, including its disclosure settings and any quest goals that fit.
    local body = submitted or Profile(sharing)
    local profile = body and Decode(body)
    if not profile then return end
    profile.name = addon.CharacterStorage.CharacterName(record)
    profile.zone = Zone(profile.map)
    profile.xpText, profile.percent = XPStatus(profile)
    if withdrawal then
        profile.shareStatus = "Withdrawal pending"
    elseif not sharing then
        profile.shareStatus = "Private preview"
    elseif not submitted then
        profile.shareStatus = "Waiting to share"
    else
        local minutes = math.floor((GetTime() - sentAt) / 60)
        profile.shareStatus = minutes > 0 and ("Last sent %d min ago"):format(minutes) or "Sent to guild"
    end
    return profile
end

local function Fits(profile, terms)
    local fields = table.concat({ profile.name, profile.tag or "", profile.zone, "level " .. profile.level,
        profile.xpText, table.concat(profile.rosterSkills or profile.skills, " ") }, " "):lower()
    for term in terms:gmatch("%S+") do
        if not fields:find(term, 1, true) then return false end
    end
    return true
end

local function AddAlias(aliases, name, tag, snapshot)
    local alias = aliases[name]
    if alias == nil then
        aliases[name] = { tag = tag, snapshot = snapshot }
    elseif alias then
        if alias.tag:lower() ~= tag:lower() then
            aliases[name] = false
        elseif snapshot and (not alias.snapshot or alias.snapshot.snapshotAt < snapshot.snapshotAt) then
            alias.snapshot = snapshot
        end
    end
end

function Finder.Profiles(search, seekingOnly, altsOnly)
    UpdateGuild()
    local rows, groups = {}, {}
    local guildMembers = GuildMembers()
    if not next(peers) and not next(guildMembers) then return rows end
    local now, map, level = GetTime(), PlayerMap(), PlayerLevel()
    local zone = Zone(map)
    local terms = (search or ""):lower()
    local localGoals, revision, cache
    local candidates, aliases = {}, {}
    local ownTag = LinkingAlts() and Finder.OwnBattleTag() or nil
    local function Ancestors(id)
        if not revision then revision = addon.QuestieLocations.PrerequisiteRevision() end
        if revision == 0 then return EMPTY end
        cache = cache or {}
        if not cache[id] then cache[id] = addon.QuestieLocations.RequiredQuestAncestors(id, revision) end
        return cache[id]
    end
    local function Add(profile, member)
        profile.alt = member and member.alt
        if (altsOnly and not profile.alt) or (seekingOnly and not (profile.live and profile.looking)) then return end
        profile.contactable = not profile.alt and (profile.live or (member and member.online))
        if not profile.fromRoster then
            profile.zone = profile.map > 0 and Zone(profile.map) or (member and member.zone) or "Location unavailable"
            profile.xpText, profile.percent = XPStatus(profile)
            profile.rosterSkills = #profile.skills == 0 and member and (member.savedSkills or member.skills) or nil
            profile.savedSkills = profile.rosterSkills ~= nil and member.savedSkills ~= nil
        end
        if not Fits(profile, terms) then return end
        if not profile.fromRoster then
            if profile.looking and not localGoals then localGoals = Goals() end
            profile.score, profile.match = Match(profile, map, level, localGoals or EMPTY, Ancestors)
        end
        profile.accountKey = profile.alt and "my guild alts" or (profile.tag or profile.name):lower()
        local score = profile.score * 2 + ((profile.live or profile.contactable) and 1 or 0)
        groups[profile.accountKey] = math.max(groups[profile.accountKey] or 0, score)
        rows[#rows + 1] = profile
    end
    for key, profile in pairs(peers) do
        local age, member = now - profile.at, guildMembers[key]
        if age >= KEEP_FOR and not member then
            peers[key] = nil
        else
            profile.age, profile.live = age, not profile.left and age < LIVE_FOR
            candidates[key] = profile
            if profile.tag then
                for alias in pairs(profile.live and profile.alts or EMPTY) do AddAlias(aliases, alias, profile.tag) end
                for alias, snapshot in pairs(profile.altProfiles or EMPTY) do
                    AddAlias(aliases, alias, profile.tag, snapshot)
                end
            end
        end
    end
    if not seekingOnly then
        local wallTime = SnapshotTime()
        for key, member in pairs(guildMembers) do
            if not member.current then
                local alias, direct = aliases[key], candidates[key]
                local snapshot, tag
                if member.alt then
                    snapshot, tag = SavedProfile(member), ownTag
                elseif alias then
                    snapshot, tag = alias.snapshot, alias.tag
                end
                if snapshot and (not direct or (not direct.live and snapshot.snapshotAt >= (direct.observedAt or 0))) then
                    snapshot.name, snapshot.tag, snapshot.localSnapshot = member.name, tag, member.alt
                    snapshot.age = math.max(0, (wallTime or snapshot.snapshotAt) - snapshot.snapshotAt)
                    candidates[key] = snapshot
                elseif not direct then
                    local nearby = map > 0 and member.zone == zone and level and math.abs(level - member.level) <= 5
                    candidates[key] = { name = member.name, tag = tag,
                        level = member.level, zone = member.zone or "Location unavailable",
                        skills = member.savedSkills or member.skills, savedSkills = member.savedSkills ~= nil,
                        fromRoster = true, online = member.online,
                        xpText = "XP unavailable", score = nearby and 4 or 0,
                        match = nearby and "Same leveling area" or nil }
                end
            end
        end
    end
    for key, profile in pairs(candidates) do
        local member = guildMembers[key]
        if not (member and member.current) then Add(profile, member) end
    end
    table.sort(rows, function(a, b)
        if a.accountKey ~= b.accountKey then
            local first, second = groups[a.accountKey], groups[b.accountKey]
            if first ~= second then return first > second end
            return a.accountKey < b.accountKey
        end
        if a.score ~= b.score then return a.score > b.score end
        if (a.live == true) ~= (b.live == true) then return a.live == true end
        return a.name < b.name
    end)
    return rows
end

function Finder.Init(saved, route, onChanged)
    options, readRoute, changed = saved, route, onChanged
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_ADDON", "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE",
        "GUILD_ROSTER_UPDATE", "INITIAL_CLUBS_LOADED", "CLUB_MEMBER_UPDATED", "CLUB_MEMBERS_UPDATED",
        "CLUB_MEMBER_PRESENCE_UPDATED", "PLAYER_LOGOUT" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, prefix, body, channel, sender, ...)
        if event == "CHAT_MSG_ADDON" then
            Receive(prefix, body, channel, sender, select(6, ...))
        elseif event == "PLAYER_LOGOUT" then
            if withdrawal then Send("X")
            elseif Publishing() then
                if clearAlts then Send("A") end
                local finalProfile, snapshot = Profile(true)
                RememberProfile(snapshot, true)
                if finalProfile and finalProfile ~= sent then Send(finalProfile) end
                if sent or finalProfile then Send("L") end
            end
            inWorld = nil
            UpdateTicker()
        elseif event == "GUILD_ROSTER_UPDATE" or event == "INITIAL_CLUBS_LOADED"
            or ((event == "CLUB_MEMBER_UPDATED" or event == "CLUB_MEMBERS_UPDATED" or event == "CLUB_MEMBER_PRESENCE_UPDATED")
                and Readable(prefix, "number") and prefix == roster.ClubID()) then
            local joined = UpdateGuild()
            members = nil
            if joined then
                if inWorld and guildKey then Register() end
                Tick()
            elseif watching then changed() end
        else
            if event == "PLAYER_ENTERING_WORLD" then inWorld = true end
            if UpdateGuild() or event == "PLAYER_ENTERING_WORLD" then
                if inWorld and guildKey then
                    Register()
                    if watching then Finder.Request() else roster.Request() end
                end
                Tick()
            end
        end
    end)
end
