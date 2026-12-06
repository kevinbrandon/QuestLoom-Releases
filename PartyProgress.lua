local _, addon = ...
local QuestLoomRouter = addon.Router
local PartyProgress = {}
addon.PartyProgress = PartyProgress

local NEARBY_YARDS = 1000

local function IsReadable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function IsInParty()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return not IsInRaid(LE_PARTY_CATEGORY_INSTANCE)
    end
    return IsInGroup() and not IsInRaid()
end

local function QuestEntry(id, info, index, header)
    local title = info and info.title
    if not IsReadable(title) or type(title) ~= "string" then title = C_QuestLog.GetTitleForQuestID(id) end
    if not IsReadable(title) or type(title) ~= "string" then title = "Quest " .. id end
    local level = info and info.level
    return {
        id = id, title = title, logIndex = index, header = header, info = info,
        level = IsReadable(level) and type(level) == "number" and level or nil,
    }
end

local function ActiveQuests()
    local count = C_QuestLog.GetNumQuestLogEntries()
    if not IsReadable(count) then return {} end
    if type(count) == "table" then count = count.numShownEntries or count.numQuests end
    if not IsReadable(count) then return {} end
    local quests, header = {}, nil
    for index = 1, tonumber(count) or 0 do
        local info = C_QuestLog.GetInfo(index)
        if info and info.isHeader then
            header = IsReadable(info.title) and info.title or nil
        elseif info and not info.isHidden
            and IsReadable(info.questID) and type(info.questID) == "number" and info.questID > 0 then
            quests[#quests + 1] = QuestEntry(info.questID, info, index, header)
        end
    end
    return quests
end

PartyProgress.ActiveQuests = ActiveQuests

function PartyProgress.QuestDistanceSq(questID)
    local getter = C_QuestLog.GetDistanceSqToQuest
    if not getter then return nil end
    local ok, distanceSq, onContinent = pcall(getter, questID)
    if not ok or not IsReadable(distanceSq) then return nil end
    if type(distanceSq) == "table" then
        distanceSq, onContinent = distanceSq.distanceSq, distanceSq.onContinent
    end
    if IsReadable(onContinent) and onContinent == true and IsReadable(distanceSq)
        and type(distanceSq) == "number" and distanceSq >= 0 and distanceSq < math.huge then
        return distanceSq
    end
end

local function PlainTooltipText(value)
    if not IsReadable(value) or type(value) ~= "string" then return nil end
    return value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
end

local function DungeonQuestWithoutDistance(quest, instanceName)
    if instanceName and PlainTooltipText(quest.header) == instanceName then
        return instanceName
    end
    if quest.info then
        local ok, isDungeon = pcall(addon.IsDungeonQuest, quest.info)
        if ok and isDungeon then return "Dungeon quest" end
    end
end

local function NativeProgress(questID, names)
    local getter = C_TooltipInfo and C_TooltipInfo.GetQuestPartyProgress
    local types = Enum and Enum.TooltipDataLineType
    local progress = {}
    if not getter or not types then return progress end
    local ok, tooltip = pcall(getter, questID, true, true)
    if not ok or not IsReadable(tooltip) or not tooltip then return progress end
    local lines = tooltip.lines
    if not IsReadable(lines) or type(lines) ~= "table" then return progress end

    local member
    for _, line in ipairs(lines) do
        local kind = line.type
        local value = PlainTooltipText(line.leftText)
        if IsReadable(kind) then
            kind = kind or types.None
            local name = value and value:lower()
            local match = name and (names[name] or names[name:match("^[^%s-]+") or ""])
            if kind == types.QuestPlayer or (kind == types.None and match and names[name]) then
                member = match
            elseif member and (kind == types.QuestObjective or kind == types.None) then
                local status = value and value:gsub("^%-%s*", ""):lower()
                if status == "not on quest" then
                    progress[member] = false
                elseif value and status ~= "" then
                    local objectives = progress[member] or {}
                    progress[member] = objectives
                    local complete = line.completed
                    if IsReadable(complete) and complete then
                        value = "|cff85dc98" .. value .. "|r"
                    end
                    objectives[#objectives + 1] = value
                end
            end
        end
    end
    return progress
end

local function CurrentParty()
    local members, nativeNames = {}, {}
    local function AddName(name, key)
        local alias = PlainTooltipText(name)
        if not alias or alias == "" then return end
        alias = alias:lower()
        if nativeNames[alias] == nil then
            nativeNames[alias] = key
        elseif nativeNames[alias] ~= key then
            nativeNames[alias] = false
        end
    end
    if IsInParty() then
        for index = 1, 4 do
            local unit = "party" .. index
            local first, surname = UnitName(unit)
            local fullName, realm = UnitFullName(unit)
            local name = PlainTooltipText(fullName) or PlainTooltipText(first)
            if name and name ~= "" then
                realm = PlainTooltipText(realm)
                local key = realm and realm ~= "" and (name .. "-" .. realm) or name
                local connected = UnitIsConnected(unit)
                local _, classFile
                if UnitClass then _, classFile = UnitClass(unit) end
                members[#members + 1] = {
                    unit = unit, name = name, key = key, offline = IsReadable(connected) and connected == false,
                    classFile = IsReadable(classFile) and classFile or nil,
                }
                AddName(name, unit)
                AddName(key, unit)
                AddName(first, unit)
                if IsReadable(first) and IsReadable(surname) and first and surname and surname ~= "" then
                    AddName(first .. " " .. surname, unit)
                    AddName(first .. "-" .. surname, unit)
                end
            end
        end
    end
    return members, nativeNames
end

function PartyProgress.Roster()
    return (CurrentParty())
end

function PartyProgress.FindMember(members, key)
    if key then
        for _, member in ipairs(members or {}) do
            if member.key == key then return member end
        end
    end
end

local function MemberProgress(questID, members, names, includeDetails)
    if #members == 0 then return nil, 0 end
    local native = NativeProgress(questID, names)
    local sharedCount = 0
    local lines, sharedMembers, unavailable, notOnQuest, offline
    if includeDetails then lines, sharedMembers, unavailable, notOnQuest, offline = {}, {}, {}, {}, {} end
    local function AddShared(member, status)
        sharedCount = sharedCount + 1
        if includeDetails then
            sharedMembers[#sharedMembers + 1] = member
            lines[#lines + 1] = "|cff9bdcd3" .. member.name .. "|r  " .. status
        end
    end
    for _, member in ipairs(members) do
        local objectives = native[member.unit]
        if member.offline then
            if includeDetails then offline[#offline + 1] = member.name end
        elseif objectives then
            AddShared(member, includeDetails and table.concat(objectives, "  ·  "))
        else
            local ok, onQuest
            if C_QuestLog.IsUnitOnQuest then
                ok, onQuest = pcall(C_QuestLog.IsUnitOnQuest, member.unit, questID)
            end
            if ok and IsReadable(onQuest) and onQuest then
                AddShared(member, "On quest (progress unavailable)")
            elseif includeDetails then
                local list = objectives == false and notOnQuest or unavailable
                list[#list + 1] = member.name
            end
        end
    end
    if not includeDetails or sharedCount == 0 then return nil, sharedCount end
    local function AddStatus(namesWithStatus, status)
        if #namesWithStatus > 0 then
            lines[#lines + 1] = "|cffaaaaaa" .. table.concat(namesWithStatus, ", ") .. "  " .. status .. "|r"
        end
    end
    AddStatus(notOnQuest, "Not on quest")
    AddStatus(unavailable, "Progress unavailable")
    AddStatus(offline, "Offline")
    return lines, sharedCount, sharedMembers
end

function PartyProgress.SharedCounts(stops)
    local members, names = CurrentParty()
    local counts = {}
    for _, stop in ipairs(stops) do
        local _, count = MemberProgress(stop.questID, members, names)
        counts[stop.questID] = count
    end
    return counts
end

function PartyProgress.Collect(sort, nearbyOnly, routePositions, priorities, onlyQuests, waypointDistances,
    nearbyRange, dungeonFocus, sharedWith, requireAll, completionist)
    local members, names = CurrentParty()
    local selected = {}
    if sharedWith then
        for _, member in ipairs(members) do
            if sharedWith[member.key] then selected[#selected + 1] = member end
        end
    end
    local function Matches(shared)
        if #selected == 0 then return true end
        local count = 0
        for _, member in ipairs(shared or {}) do
            if sharedWith[member.key] then count = count + 1 end
        end
        return count > 0 and (not requireAll or count == #selected)
    end
    local candidates, known, watched = ActiveQuests(), {}, {}
    for _, quest in ipairs(candidates) do known[quest.id] = true end
    local watchCount = C_QuestLog.GetNumQuestWatches()
    if IsReadable(watchCount) and type(watchCount) == "number" then
        for index = 1, watchCount do
            local id = C_QuestLog.GetQuestIDForQuestWatchIndex(index)
            if IsReadable(id) and type(id) == "number" and id > 0 then
                watched[id] = true
                if not known[id] then
                    local logIndex = C_QuestLog.GetLogIndexForQuestID(id)
                    local info = IsReadable(logIndex) and type(logIndex) == "number" and logIndex > 0
                        and C_QuestLog.GetInfo(logIndex)
                    if info and (not IsReadable(info.questID) or info.questID ~= id) then info = nil end
                    candidates[#candidates + 1] = QuestEntry(id, info, info and logIndex or math.huge)
                    known[id] = true
                end
            end
        end
    end
    -- Both focused views can include unwatched quests in collapsed log categories.
    local extra = onlyQuests
    if (nearbyOnly or dungeonFocus or #selected > 0) and not extra then
        local items = addon.QuestItems
        extra = items and items.GetActiveQuests and items.GetActiveQuests()
    end
    if extra then
        for id, entry in pairs(extra) do
            if not known[id] then
                local info = entry.index and C_QuestLog.GetInfo(entry.index)
                if not info or not IsReadable(info.questID) or info.questID ~= id then info = nil end
                if not info or (IsReadable(info.isHidden) and not info.isHidden) then
                    candidates[#candidates + 1] = QuestEntry(id, info or { title = entry.title },
                        info and entry.index or math.huge, entry.header)
                end
            end
        end
    end
    local rangeSq = (nearbyRange or NEARBY_YARDS) ^ 2

    local inInstance, instanceType = IsInInstance()
    local useDungeonContext = nearbyOnly and inInstance and instanceType == "party"
    local instanceName = useDungeonContext and PlainTooltipText(GetInstanceInfo())
    local quests = {}
    for _, quest in ipairs(candidates) do
        local inScope = not dungeonFocus or routePositions[quest.id]
            or addon.QuestieLocations.MatchesDungeon(dungeonFocus, quest.id, quest.header)
        if inScope and ((onlyQuests and onlyQuests[quest.id])
            or (not onlyQuests and (dungeonFocus or nearbyOnly or watched[quest.id] or #members > 0))) then
            local priority = priorities[quest.id]
            if sort == "xp" then
                quest.estimate = priority and priority.estimate
                    or { xp = QuestLoomRouter.RewardXP(quest.id) }
            end
            if nearbyOnly or sort == "distance" then
                quest.distanceSq = (sort == "distance" and priority and priority.distanceSq)
                    or PartyProgress.QuestDistanceSq(quest.id)
                    or (waypointDistances and waypointDistances[quest.id])
            end
            if useDungeonContext and not quest.distanceSq then
                quest.dungeonContext = DungeonQuestWithoutDistance(quest, instanceName)
            end
            if not nearbyOnly or quest.dungeonContext
                or (quest.distanceSq and quest.distanceSq <= rangeSq) then
                quest.partyLines, quest.sharedCount, quest.sharedMembers = MemberProgress(quest.id, members, names, true)
                if Matches(quest.sharedMembers)
                    and (onlyQuests or dungeonFocus or nearbyOnly or watched[quest.id] or quest.sharedCount > 0) then
                    quests[#quests + 1] = quest
                end
                if sort == "teammates" and priority then quest.sharedCount = priority.sharedCount end
            end
        end
    end

    table.sort(quests, function(a, b)
        if completionist then
            local aStop, bStop = routePositions[a.id] or math.huge, routePositions[b.id] or math.huge
            if aStop ~= bStop then return aStop < bStop end
        end
        if useDungeonContext and sort ~= "xp" then
            local aUnknown = a.distanceSq == nil and routePositions[a.id] == nil
            local bUnknown = b.distanceSq == nil and routePositions[b.id] == nil
            if aUnknown ~= bUnknown then return bUnknown end
        end
        if sort == "route" or sort == "xp" then
            local aStop, bStop = routePositions[a.id] or math.huge, routePositions[b.id] or math.huge
            if aStop ~= bStop then return aStop < bStop end
        end
        return QuestLoomRouter.QuestLess(a, b, sort)
    end)
    return quests, selected
end
