local _, addon = ...
local Roster = {}
addon.GuildRoster = Roster

local function Readable(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

local function PublicTable(value)
    return Readable(value, "table") and not (_G.issecrettable and _G.issecrettable(value))
end

local function Text(value)
    return Readable(value, "string") and value ~= "" and not value:find("[%c|]") and value or nil
end

local function Number(value)
    return Readable(value, "number") and value > 0 and value < math.huge and value % 1 == 0 and value or nil
end

local function Call(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok then return value end
end

function Roster.Key(name)
    return Text(name) and (name:lower():gsub("%-", " ")) or nil
end

function Roster.ClubID()
    local club = _G.C_Club
    return club and Number(Call(club.GetGuildClubId))
end

function Roster.Request()
    local guild = _G.C_GuildInfo
    local request = guild and guild.GuildRoster or _G.GuildRoster
    if not request then return false end
    local ok, result = pcall(request)
    return ok and (not Readable(result, "boolean") or result)
end

local function AddSkill(skills, ranks, name, rank)
    name = Text(name)
    if name then
        ranks[name] = Number(rank)
        skills[#skills + 1] = name .. (ranks[name] and " " .. rank or "")
    end
end

local function Add(members, name, level, zone, online, guid, skills, current, classID, legacy, ranks)
    local key = Roster.Key(name)
    if not key or not Number(level) then return false end
    guid = Text(guid)
    local prior = members[key]
    if prior and (prior.ambiguous or (prior.guid and guid and prior.guid ~= guid)
        or ((not prior.guid or not guid) and prior.name:lower() ~= name:lower())) then
        -- Unqualified names and Forever surnames can normalize to the same key.
        -- Keep the rows independent and leave the wire alias unresolved.
        if not prior.ambiguous then
            prior.ambiguous = true
            members[key .. "\0311"], members[key] = prior, { ambiguous = true, collision = true, count = 1 }
        end
        local collision = members[key]
        if guid then
            for i = 1, collision.count do
                local candidateKey = key .. "\031" .. i
                if members[candidateKey].guid == guid then key, prior = candidateKey, members[candidateKey] break end
            end
        end
        if key == Roster.Key(name) then
            collision.count = collision.count + 1
            key, prior = key .. "\031" .. collision.count, nil
        end
    end
    if prior then
        -- The legacy roster can fill a missing value while club data loads.
        if Readable(current, "boolean") and current then prior.current = true end
        prior.zone = prior.zone or Text(zone)
        prior.guid = prior.guid or Text(guid)
        prior.classID = prior.classID or Number(classID)
        if prior.online == nil and Readable(online, "boolean") then prior.online = online end
    else
        prior = { name = name, level = level, zone = Text(zone), guid = guid, skills = skills, rosterRanks = ranks and next(ranks) and ranks,
            classID = Number(classID), current = Readable(current, "boolean") and current,
            ambiguous = key:find("\031", 1, true) ~= nil }
        members[key] = prior
        if Readable(online, "boolean") then prior.online = online end
    end
    if legacy then
        if prior.legacyIndex then prior.ambiguous = true end
        prior.legacyIndex = legacy.index
    end
    return true
end

local function ReadClub(members, player)
    local id = Roster.ClubID()
    if not id then return end
    local club = _G.C_Club
    local ids = Call(club.GetClubMembers, id)
    if not PublicTable(ids) then return end
    local presence = Enum and Enum.ClubMemberPresence or { Online = 1, Offline = 3, Away = 4, Busy = 5 }
    for _, memberID in ipairs(ids) do
        local info = Number(memberID) and Call(club.GetMemberInfo, id, memberID)
        if PublicTable(info) then
            local status = info.presence
            local online
            if Readable(status, "number") then
                if status == presence.Online or status == presence.Away or status == presence.Busy then
                    online = true
                elseif status == presence.Offline then online = false end
            end
            local skills, ranks = {}, {}
            AddSkill(skills, ranks, info.profession1Name, info.profession1Rank)
            AddSkill(skills, ranks, info.profession2Name, info.profession2Rank)
            if (Readable(info.isRemoteChat, "boolean") and info.isRemoteChat)
                or (Readable(status, "number") and presence.OnlineMobile == status) then online = false end
            -- Bind the club's explicit self row before merging legacy names.
            -- Forever can use a space in one source and a hyphen in the other.
            local current = Readable(info.isSelf, "boolean") and info.isSelf
            local guid = Text(info.guid) or (current and player)
            Add(members, info.name, info.level, info.zone, online, guid, skills, current, info.classID, nil, ranks)
        end
    end
end

local function ReadLegacy(members)
    local count = Number(Call(_G.GetNumGuildMembers))
    if not count or not _G.GetGuildRosterInfo then return end
    local complete = true
    for index = 1, count do
        local ok, name, _, _, level, className, zone, _, _, online, _, class, _, _, mobile, _, _, guid =
            pcall(_G.GetGuildRosterInfo, index)
        if ok then
            if Readable(mobile, "boolean") and mobile then online = false end
            local classID = Text(class) and addon.GuildParties.ClassID(class) or nil
            classID = classID or (Text(className) and addon.GuildParties.ClassID(className:upper()))
            local legacy = { index = index }
            if not Add(members, name, level, zone, online, guid, {}, nil, classID, legacy) then complete = false end
        else complete = false end
    end
    return complete
end

-- Some Forever roster rows arrive without a GUID. Only resolve our own
-- full character name or the club's self marker, never another player's ID.
local function ResolvePlayer(members, player)
    if not player then return "Player ID unavailable" end
    local record, key = addon.CharacterStorage.Current()
    if not record or key and key ~= player then return "Character data unavailable" end
    local name = Roster.Key(addon.CharacterStorage.CharacterName(record))
    local candidate, conflict
    for _, member in pairs(members) do
        if member.current or member.guid == player or (name and Roster.Key(member.name) == name) then
            if member.ambiguous or candidate or (member.guid and member.guid ~= player) then conflict = true end
            candidate = member
        end
    end
    if conflict then return "Conflicting entries for your character" end
    if not candidate then return next(members) and "Your character is missing from the roster" or "WoW returned an empty roster" end
    local method = candidate.current and "Club self marker" or candidate.guid and "Player ID" or "Full character name"
    candidate.current, candidate.guid = true, player
    return nil, method
end

function Roster.Read()
    local members, own = {}, {}
    local player = UnitGUID and Text(UnitGUID("player"))
    for _, entry in ipairs(addon.CharacterStorage.Characters()) do
        own[entry.key] = entry
    end
    ReadClub(members, player)
    local complete = ReadLegacy(members)
    local realm = _G.GetRealmName and Text(_G.GetRealmName())
    local issue, method = ResolvePlayer(members, player)
    if issue or method == "Full character name" then complete = false end
    local stats = { total = 0, guids = 0, ambiguous = 0, issue = issue, method = method }
    for key, member in pairs(members) do
        if member.ambiguous or not member.guid then complete = false end
        if member.collision then
            members[key] = nil
        else
            stats.total = stats.total + 1
            if member.guid then stats.guids = stats.guids + 1 end
            if issue and (member.current or player and member.guid == player) then member.ambiguous = true end
            if member.ambiguous then stats.ambiguous = stats.ambiguous + 1 end
            local entry = own[member.guid]
            member.alt = not member.current and not member.ambiguous and entry ~= nil
            if member.alt and entry.record then
                local knowledge = addon.ProfessionKnowledge
                local skills = {}
                for _, row in ipairs(knowledge.List(entry.record)) do
                    skills[#skills + 1] = row.name .. " " .. knowledge.RankLabel(row.skill)
                end
                if #skills > 0 then member.savedSkills = skills end
                member.savedProfile = entry.record.guildMatchProfile
            end
            member.identity = member.guid or (not member.ambiguous and realm and ("name:" .. realm .. ":" .. member.name:lower()))
            member.identityGUID = member.guid
            member.guid = nil
        end
    end
    return members, complete, stats
end

function Roster.Self(members)
    local player = UnitGUID and Text(UnitGUID("player"))
    if not player then return end
    local found
    for _, member in pairs(members) do
        if member.identityGUID == player then
            if member.ambiguous or found then return end
            found = member
        end
    end
    return found
end

if addon.Profiler then Roster.Read = addon.Profiler.Wrap("Read guild roster", Roster.Read) end
