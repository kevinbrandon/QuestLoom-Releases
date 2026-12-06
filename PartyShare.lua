local _, addon = ...
local Share = {}
addon.PartyShare = Share

-- This queue only prepares Blizzard's share UI. Addon code never presses
-- Share, calls the protected push function, or sends a chat/addon message.
local pending = {}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function IsID(value)
    return Readable(value) and type(value) == "number" and value > 0 and value % 1 == 0
end

local function InParty()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return not IsInRaid(LE_PARTY_CATEGORY_INSTANCE)
    end
    return IsInGroup() and not IsInRaid()
end

local function CanShare(id)
    if not IsID(id) or not C_QuestLog.IsPushableQuest then return false end
    local ok, value = pcall(C_QuestLog.IsPushableQuest, id)
    return ok and Readable(value) and value == true
end

local function Enqueue(id)
    for _, queued in ipairs(pending) do if queued == id then return false end end
    if not CanShare(id) then return false end
    pending[#pending + 1] = id
    return true
end

local function Remove(id)
    for index, queued in ipairs(pending) do
        if queued == id then table.remove(pending, index) return end
    end
end

function Share.Clear()
    pending = {}
end

function Share.OnEvent(event, id, autoQueue)
    if event == "QUEST_ACCEPTED" then
        if autoQueue == true and InParty() then Enqueue(id) end
    elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        if IsID(id) then Remove(id) end
    elseif event == "GROUP_ROSTER_UPDATE" and not InParty() then
        Share.Clear()
    end
end

function Share.Count()
    return #pending
end

function Share.QueueActive()
    if not InParty() then
        print("QuestLoom: Join a party to queue quests to share.")
        return 0
    end
    local inventory = addon.QuestItems
    local active = inventory and inventory.GetActiveQuests and inventory.GetActiveQuests()
    local ordered = {}
    if active then
        for id, quest in pairs(active) do ordered[#ordered + 1] = { id = id, logIndex = quest.index } end
    else
        ordered = addon.PartyProgress.ActiveQuests()
    end
    table.sort(ordered, function(a, b)
        local first, second = a.logIndex or math.huge, b.logIndex or math.huge
        if first ~= second then return first < second end
        return a.id < b.id
    end)
    local count = 0
    for _, quest in ipairs(ordered) do
        if Enqueue(quest.id) then count = count + 1 end
    end
    print("QuestLoom: " .. #pending .. " quests in the share queue. Use /ql share for the next one.")
    return count
end

function Share.OpenNext()
    if not InParty() then
        Share.Clear()
        print("QuestLoom: Join a party to share quests.")
        return
    end
    for index = #pending, 1, -1 do
        if not CanShare(pending[index]) then table.remove(pending, index) end
    end
    local id = pending[1]
    if not id then
        print("QuestLoom: Nothing queued. Use /ql share all to queue active quests.")
        return
    end
    if InCombatLockdown() then
        print("QuestLoom: Try /ql share again after combat.")
        return
    end

    local gotTitle, title
    if C_QuestLog.GetTitleForQuestID then gotTitle, title = pcall(C_QuestLog.GetTitleForQuestID, id) end
    if not gotTitle or not Readable(title) or type(title) ~= "string" then title = "Quest " .. id end
    local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
    local opened
    -- Prefer the native map API to invoking quest-log FrameXML from addon code.
    if not gamepad and C_QuestLog.SetSelectedQuest and C_Map and C_Map.OpenWorldMap then
        if pcall(C_QuestLog.SetSelectedQuest, id) then
            local gotMap, map
            if C_QuestLog.GetQuestUiMapID then gotMap, map = pcall(C_QuestLog.GetQuestUiMapID, id) end
            if gotMap and IsID(map) then opened = pcall(C_Map.OpenWorldMap, map)
            else opened = pcall(C_Map.OpenWorldMap) end
        end
    end
    table.remove(pending, 1)
    if opened then
        print("QuestLoom: " .. title .. " is next. Click Share in Blizzard's quest log.")
    else
        print("QuestLoom: Open Blizzard's quest log, select " .. title .. ", then click Share.")
    end
    return id
end
