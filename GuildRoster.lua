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
    Call(guild and guild.GuildRoster or _G.GuildRoster)
end

local function AddSkill(skills, name, rank)
    name = Text(name)
    if name then skills[#skills + 1] = name .. (Number(rank) and " " .. rank or "") end
end

local function Add(members, name, level, zone, online, guid, skills, current)
    local key = Roster.Key(name)
    if not key or not Number(level) then return end
    local prior = members[key]
    if prior then
        -- The legacy roster can fill a missing value while club data loads.
        prior.zone = prior.zone or Text(zone)
        prior.guid = prior.guid or Text(guid)
        if prior.online == nil and Readable(online, "boolean") then prior.online = online end
        return
    end
    members[key] = { name = name, level = level, zone = Text(zone), guid = Text(guid), skills = skills,
        current = Readable(current, "boolean") and current }
    if Readable(online, "boolean") then members[key].online = online end
end

local function ReadClub(members)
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
            local skills = {}
            AddSkill(skills, info.profession1Name, info.profession1Rank)
            AddSkill(skills, info.profession2Name, info.profession2Rank)
            Add(members, info.name, info.level, info.zone, online, info.guid, skills, info.isSelf)
        end
    end
end

local function ReadLegacy(members)
    local count = Number(Call(_G.GetNumGuildMembers))
    if not count or not _G.GetGuildRosterInfo then return end
    for index = 1, count do
        local ok, name, _, _, level, _, zone, _, _, online, _, _, _, _, _, _, _, guid = pcall(_G.GetGuildRosterInfo, index)
        if ok then Add(members, name, level, zone, online, guid, {}) end
    end
end

function Roster.Read()
    local members, own = {}, {}
    local player = UnitGUID and Text(UnitGUID("player"))
    for _, entry in ipairs(addon.CharacterStorage.Characters()) do
        own[entry.key] = entry
    end
    ReadClub(members)
    ReadLegacy(members)
    for _, member in pairs(members) do
        member.current = member.current or (player ~= nil and player == member.guid)
        local entry = own[member.guid]
        member.alt = not member.current and entry ~= nil
        if member.alt and entry.record then
            local knowledge = addon.ProfessionKnowledge
            local skills = {}
            for _, row in ipairs(knowledge.List(entry.record)) do
                skills[#skills + 1] = row.name .. " " .. knowledge.RankLabel(row.skill)
            end
            if #skills > 0 then member.savedSkills = skills end
            member.savedProfile = entry.record.guildMatchProfile
        end
        member.guid = nil
    end
    return members
end
