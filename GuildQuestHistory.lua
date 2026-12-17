local _, addon = ...
local History = {}
addon.GuildQuestHistory = History

local seeded, active = false, {}
local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end
local function ID(id)
    return Plain(id, "number") and id > 0 and id < 2 ^ 31 and id % 1 == 0
end
local function Store()
    local character = addon.CharacterStorage.Current()
    if not character then return end
    if type(character.questHistory) ~= "table" then
        character.questHistory = { version = 1, quests = {} }
    end
    local history = character.questHistory
    if history.version == 1 and type(history.quests) == "table" then return history end
end
local function Quest(id)
    if not ID(id) then return end
    local history = Store()
    if not history then return end
    local quests = history.quests
    if type(quests[id]) ~= "table" then quests[id] = {} end
    return quests[id]
end

function History.Records()
    local history = Store()
    return history and history.quests or {}
end

function History.Accepted(id)
    local quest = Quest(id)
    if quest then quest.acceptedAt = addon.GuildProfile.ServerTime() end
end

function History.TurnedIn(id)
    local quest = Quest(id)
    if quest then
        quest.completed, quest.turnedInAt = true, addon.GuildProfile.ServerTime()
        active[id] = nil
    end
end

function History.Abandoned(id)
    local quest = Quest(id)
    if quest then
        quest.abandonedAt = addon.GuildProfile.ServerTime()
        quest.abandoned = true
        active[id] = nil
    end
end

function History.Seed()
    if seeded then return end
    local getter = C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs
    if not getter and addon.GuildBuildReader then getter=addon.GuildBuildReader.Quests end
    if not getter then return end
    local ok, list = pcall(getter)
    if not ok or not Plain(list, "table") or (_G.issecrettable and _G.issecrettable(list)) then return end
    local readable = true
    for _, id in ipairs(list) do
        if ID(id) then
            local quest = Quest(id)
            if quest then quest.completed = true end
        else readable = false end
    end
    seeded = readable and #list > 0
end

function History.Observe(quests)
    if not (C_QuestLog and quests) then return end
    local now = addon.GuildProfile.ServerTime()
    active = {}
    for id, info in pairs(quests) do
        local quest = Quest(id)
        if quest then
            active[id] = true
            quest.activeAt, quest.title = now, info.title or quest.title
            local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
            if Plain(complete, "boolean") then quest.ready = complete end
            local repeatable = C_QuestLog.IsRepeatableQuest and C_QuestLog.IsRepeatableQuest(id)
            if Plain(repeatable, "boolean") then quest.repeatable = repeatable end
            local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
            if Plain(objectives, "table") and (not _G.issecrettable or not _G.issecrettable(objectives)) then
                local counts = {}
                for index, objective in ipairs(objectives) do
                    if Plain(objective, "table") and (not _G.issecrettable or not _G.issecrettable(objective)) then
                        local have, need, _, done = addon.Router.ObjectiveProgress(objective)
                        counts[index] = { have = have, need = need, done = done }
                    end
                end
                quest.objectives = counts
            end
            local classification = C_QuestLog.GetQuestType and C_QuestLog.GetQuestType(id)
            if Plain(classification, "number") then quest.questType = classification end
        end
    end
end

function History.Completion(id)
    local history = Store()
    local quest = history and history.quests[id]
    if quest and quest.completed == true then return true end
    local getter = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
    if getter then
        local value = getter(id)
        if Plain(value, "boolean") then return value end
    end
end

function History.IsActive(id) return active[id] == true end

function History.Pin(settings, id, intent)
    if not settings or not ID(id) then return end
    if type(settings.questPins) ~= "table" then settings.questPins = {} end
    if intent then settings.questPins[id] = intent
    elseif settings.questPins[id] then settings.questPins[id] = nil
    else settings.questPins[id] = { flags = 2 } end
    if addon.GuildExchange then addon.GuildExchange.Mark("settings") end
    return settings.questPins[id] ~= nil
end
