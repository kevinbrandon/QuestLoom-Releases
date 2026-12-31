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

local function ActiveQuests(snapshot)
    if snapshot and snapshot.candidates then return snapshot.candidates end
    local count = C_QuestLog.GetNumQuestLogEntries()
    if not IsReadable(count) then return {} end
    if type(count) == "table" then count = count.numShownEntries or count.numQuests end
    if not IsReadable(count) then return {} end
    local quests, header = {}, nil
    for index = 1, tonumber(count) or 0 do
        local info = addon.QuestItems.LogInfo(index, snapshot)
        if info and IsReadable(info.isHeader) and info.isHeader then
            header = IsReadable(info.title) and info.title or nil
        elseif info and IsReadable(info.isHeader) and IsReadable(info.isHidden) and not info.isHidden
            and IsReadable(info.questID) and type(info.questID) == "number" and info.questID > 0 then
            quests[#quests + 1] = QuestEntry(info.questID, info, index, header)
        end
    end
    if snapshot then snapshot.candidates = quests end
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

local function SurfaceTooltip(data)
    if not IsReadable(data) or type(data) ~= "table" then return false end
    if _G.TooltipUtil and _G.TooltipUtil.SurfaceArgs and IsReadable(data.args) and type(data.args) == "table" then
        return pcall(_G.TooltipUtil.SurfaceArgs, data)
    end
    return true
end

local function CountObjective(entry, have, need, completed)
    entry.total = entry.total + 1
    if have and need and need > 0 then
        entry.fraction = have .. "/" .. need
        if have >= need or completed == true then entry.done = entry.done + 1 end
    elseif completed == true then entry.done = entry.done + 1
    elseif completed == nil then entry.partial = true end
end

local function ObjectiveStatus(entry)
    if entry.total > 0 and entry.done == entry.total then return "done", "Objectives done" end
    if entry.total == 1 and entry.fraction then return "working", entry.fraction end
    if entry.total > 1 and not entry.partial then return "working", entry.done .. "/" .. entry.total .. " objectives" end
    return "working", "In progress"
end

function PartyProgress.PlayerStatus(id)
    local ready = C_QuestLog.IsComplete(id)
    if IsReadable(ready) and ready then return "Ready to turn in" end
    local objectives = C_QuestLog.GetQuestObjectives(id)
    local entry = { total = 0, done = 0 }
    if IsReadable(objectives) and type(objectives) == "table" then
        for _, objective in ipairs(objectives) do
            local have, need, _, finished = QuestLoomRouter.ObjectiveProgress(objective)
            CountObjective(entry, have, need, finished)
        end
    end
    local _, summary = ObjectiveStatus(entry)
    return summary
end

local function RecordProgressLine(entry, text, line)
    local completed, status = line.completed, text:lower():gsub("[%.!]+$", "")
    if not IsReadable(completed) or type(completed) ~= "boolean" then completed = nil end
    local have, need = QuestLoomRouter.ObjectiveProgress({ text = text,
        numFulfilled = line.numFulfilled, numRequired = line.numRequired })
    local counted = have and need and need > 0
    local detail = text
    if counted and not text:find("%d+%s*/%s*%d+") then detail = text .. " · " .. have .. "/" .. need end
    entry.lines[#entry.lines + 1] = completed and ("|cff85dc98" .. detail .. "|r") or detail
    if status == "ready to turn in" or status == "quest complete" or status == "complete"
        or status == "completed" or status == "quest completed" or text == _G.QUEST_COMPLETE
        or (completed and not counted and (status == "on quest" or text == _G.QUEST_PROGRESS_TOOLTIP_QUEST_ON_QUEST)) then
        entry.ready = true
    elseif status == "in progress" then
        entry.working = true
    elseif status ~= "on quest" and text ~= _G.QUEST_PROGRESS_TOOLTIP_QUEST_ON_QUEST then
        CountObjective(entry, have, need, completed)
    end
end

local function NativeProgress(questID, names, includeDetails)
    local getter = C_TooltipInfo and C_TooltipInfo.GetQuestPartyProgress
    local types = Enum and Enum.TooltipDataLineType
    local progress = {}
    if not getter or not types then return progress end
    local ok, tooltip = pcall(getter, questID, true, true)
    if not ok or not SurfaceTooltip(tooltip) then return progress end
    local lines = tooltip.lines
    if not IsReadable(lines) or type(lines) ~= "table" then return progress end

    local member
    for _, line in ipairs(lines) do
        if not SurfaceTooltip(line) then return {} end
        local kind = line.type
        local value = PlainTooltipText(line.leftText)
        if IsReadable(kind) then
            kind = kind or types.None
            local name = value and value:lower()
            local match = name and (names[name] or names[name:match("^[^%s-]+") or ""])
            if kind == types.QuestPlayer or (kind == types.None and match and names[name]) then
                local guid = line.guid
                if IsReadable(guid) and type(guid) == "string" and names.byGUID[guid] then
                    member = names.byGUID[guid]
                elseif IsReadable(guid) and type(guid) == "string" and match and names.unitGUID[match] then
                    member = nil
                else member = match end
            elseif member and (kind == types.QuestObjective or kind == types.None) then
                local text = value and value:gsub("^%-%s*", "")
                local status = text and text:lower()
                if status == "not on quest" or (text and text == _G.QUEST_PROGRESS_TOOLTIP_QUEST_NOT_ON_QUEST) then
                    progress[member] = false
                elseif status and status ~= "" and status ~= "progress unavailable" then
                    if includeDetails then
                        local entry = progress[member] or { lines = {}, total = 0, done = 0 }
                        progress[member] = entry
                        RecordProgressLine(entry, text, line)
                    else progress[member] = true end
                end
            end
        else member = nil end
    end
    return progress
end

local function CurrentParty()
    local members, nativeNames = {}, { byGUID = {}, unitGUID = {} }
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
                local guid = UnitGUID and UnitGUID(unit)
                if IsReadable(guid) and type(guid) == "string" then
                    nativeNames.byGUID[guid], nativeNames.unitGUID[unit] = unit, guid
                end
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

function PartyProgress.DrawPortrait(portrait, unit)
    portrait:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    local exists = unit and (not UnitExists or UnitExists(unit))
    if SetPortraitTexture and IsReadable(exists) and exists then
        pcall(SetPortraitTexture, portrait, unit)
    end
end

-- Capture the roster once for a batch, but check native membership per quest.
function PartyProgress.MissingQuestCheck()
    local members, names = CurrentParty()
    return function(id)
        local native = NativeProgress(id, names, false)
        for _, member in ipairs(members) do
            if not member.offline then
                local onQuest = native[member.unit]
                if onQuest == false then return true end
                if onQuest == nil and C_QuestLog.IsUnitOnQuest then
                    local ok, result = pcall(C_QuestLog.IsUnitOnQuest, member.unit, id)
                    if ok and IsReadable(result) and (result == false or result == 0) then return true end
                end
            end
        end
        return false
    end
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
    local native = NativeProgress(questID, names, includeDetails)
    local sharedCount = 0
    local lines, shared, statuses
    if includeDetails then lines, shared, statuses = {}, {}, {} end
    for _, member in ipairs(members) do
        local entry = native[member.unit]
        local onQuest = not member.offline and entry
        if not member.offline and entry == nil and C_QuestLog.IsUnitOnQuest then
            local ok, result = pcall(C_QuestLog.IsUnitOnQuest, member.unit, questID)
            onQuest = ok and IsReadable(result) and (result == true or result == 1)
        end
        if onQuest then sharedCount = sharedCount + 1 end
        if includeDetails then
            local state, summary
            if member.offline then state, summary = "offline", "Offline"
            elseif entry == false then state, summary = "absent", "Not on quest"
            elseif not onQuest then state, summary = "unknown", "Progress unavailable"
            elseif entry and entry.ready then state, summary = "ready", "Ready to turn in"
            elseif entry and (entry.total > 0 or entry.working) then state, summary = ObjectiveStatus(entry)
            else state, summary = "shared", "On quest" end
            local status = { name = member.name, key = member.key, unit = member.unit, classFile = member.classFile,
                state = state, summary = summary }
            statuses[#statuses + 1] = status
            if onQuest then shared[#shared + 1] = status end
            local detail = onQuest and entry and #entry.lines > 0 and table.concat(entry.lines, "  ·  ") or summary
            if state == "shared" then detail = "On quest (progress unavailable)" end
            status.detail = detail
            lines[#lines + 1] = "|cff9bdcd3" .. member.name .. "|r  " .. detail
        end
    end
    return lines, sharedCount, shared and #shared > 0 and shared or nil, statuses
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
    nearbyRange, dungeonFocus, sharedWith, requireAll, completionist, currentQuestID, ceiling, regional, snapshot)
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
    local candidates, known, watched = ActiveQuests(snapshot), {}, {}
    for _, quest in ipairs(candidates) do known[quest.id] = quest end
    local watchCount = C_QuestLog.GetNumQuestWatches()
    if IsReadable(watchCount) and type(watchCount) == "number" then
        for index = 1, watchCount do
            local id = C_QuestLog.GetQuestIDForQuestWatchIndex(index)
            if IsReadable(id) and type(id) == "number" and id > 0 then
                watched[id] = true
                if not known[id] then
                    local logIndex = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
                    local info = IsReadable(logIndex) and type(logIndex) == "number" and logIndex > 0
                        and addon.QuestItems.LogInfo(logIndex, snapshot)
                    if info and (not IsReadable(info.questID) or info.questID ~= id) then info = nil end
                    candidates[#candidates + 1] = QuestEntry(id, info, info and logIndex or math.huge)
                    known[id] = candidates[#candidates]
                end
            end
        end
    end
    -- Include unwatched quests in collapsed log categories for location and party filters.
    local extra = onlyQuests
    if (regional or nearbyOnly or dungeonFocus or #selected > 0) and not extra then
        local items = addon.QuestItems
        extra = items and items.GetActiveQuests and items.GetActiveQuests(snapshot)
    end
    if extra then
        for id, entry in pairs(extra) do
            if known[id] then
                -- A watch can supply the ID of a quest under a collapsed heading.
                -- Restore the saved heading so the area filter can still locate it.
                known[id].header = known[id].header or entry.header
            else
                local info = entry.index and addon.QuestItems.LogInfo(entry.index, snapshot)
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
    local quests, currentParty = {}, nil
    local difficultyContext
    for _, quest in ipairs(candidates) do
        local inScope = not dungeonFocus or routePositions[quest.id]
            or addon.QuestieLocations.MatchesDungeon(dungeonFocus, quest.id, quest.header)
        if inScope and ((onlyQuests and onlyQuests[quest.id])
            or (not onlyQuests and (regional or dungeonFocus or nearbyOnly or watched[quest.id] or #members > 0))) then
            local priority = priorities[quest.id]
            if priority and priority.difficultyTier then
                quest.difficulty, quest.level, quest.difficultyTier = priority.difficulty, priority.level, priority.difficultyTier
            else
                difficultyContext = difficultyContext or QuestLoomRouter.DifficultyContext()
                quest.difficulty, quest.level = QuestLoomRouter.QuestDifficulty(quest.id, quest.level, difficultyContext)
            end
            if QuestLoomRouter.WithinDifficulty(quest.difficulty, ceiling) then
                if sort == "xp" then
                    quest.estimate = priority and priority.estimate or { xp = QuestLoomRouter.RewardXP(quest.id) }
                elseif sort == "gold" then
                    quest.estimate = priority and priority.estimate or QuestLoomRouter.EstimateGold(quest.id)
                end
                if nearbyOnly or sort == "distance" then
                    quest.distanceSq = (sort == "distance" and priority and priority.distanceSq)
                        or PartyProgress.QuestDistanceSq(quest.id)
                        or (waypointDistances and waypointDistances[quest.id])
                end
                if useDungeonContext and not quest.distanceSq then
                    quest.dungeonContext = DungeonQuestWithoutDistance(quest, instanceName)
                end
                if regional or not nearbyOnly or quest.dungeonContext
                    or (quest.distanceSq and quest.distanceSq <= rangeSq) then
                    local statuses
                    quest.partyLines, quest.sharedCount, quest.sharedMembers, statuses =
                        MemberProgress(quest.id, members, names, true)
                    if quest.id == currentQuestID then currentParty = statuses end
                    if Matches(quest.sharedMembers)
                        and (onlyQuests or regional or dungeonFocus or nearbyOnly or watched[quest.id] or quest.sharedCount > 0) then
                        quests[#quests + 1] = quest
                    end
                    if sort == "teammates" and priority then quest.sharedCount = priority.sharedCount end
                end
            end
        end
    end

    table.sort(quests, function(a, b)
        if completionist then
            local aStop, bStop = routePositions[a.id] or math.huge, routePositions[b.id] or math.huge
            if aStop ~= bStop then return aStop < bStop end
        end
        if useDungeonContext and sort ~= "xp" and sort ~= "gold" then
            local aUnknown = a.distanceSq == nil and routePositions[a.id] == nil
            local bUnknown = b.distanceSq == nil and routePositions[b.id] == nil
            if aUnknown ~= bUnknown then return bUnknown end
        end
        if sort == "route" or sort == "items" or sort == "travel" or sort == "areas" or sort == "region" or sort == "difficulty" or sort == "xp" or sort == "gold" then
            local aStop, bStop = routePositions[a.id] or math.huge, routePositions[b.id] or math.huge
            if aStop ~= bStop then return aStop < bStop end
        end
        local normal = QuestLoomRouter.DifficultyTiers.normal
        local aTier, bTier = a.difficultyTier or normal, b.difficultyTier or normal
        if aTier ~= bTier then return aTier < bTier end
        if sort == "difficulty" then
            local first = QuestLoomRouter.SortDifficultyRank(a.difficulty)
            local second = QuestLoomRouter.SortDifficultyRank(b.difficulty)
            if first ~= second then return first < second end
        end
        return QuestLoomRouter.QuestLess(a, b, sort)
    end)
    if currentQuestID and not currentParty and #members > 0 then
        -- Keep progress available in the route tooltip when a list filter excludes the row.
        local _, _, _, statuses = MemberProgress(currentQuestID, members, names, true)
        currentParty = statuses
    end
    return quests, selected, currentParty
end

if addon.Profiler then
    PartyProgress.Collect = addon.Profiler.Wrap("Collect tracker quest data", PartyProgress.Collect)
end
