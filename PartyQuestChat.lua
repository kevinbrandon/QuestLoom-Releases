local _, addon = ...
local Chat = {}
addon.PartyQuestChat = Chat

local frame, channel, queued
local tracked = {}
local chatEvents = {
    CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY",
    CHAT_MSG_INSTANCE_CHAT = "INSTANCE_CHAT", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE_CHAT",
}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function PartyChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInRaid(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    local home = _G.LE_PARTY_CATEGORY_HOME
    if IsInGroup(home) and not IsInRaid(home) then return "PARTY" end
end

Chat.PartyChannel = PartyChannel

local function Uncolor(text)
    return text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
end

local function Plain(text)
    if not Readable(text) or type(text) ~= "string" then return end
    text = Uncolor(text):gsub("|H[^|]+|h(.-)|h", "%1"):gsub("|", ""):gsub("[%c%s]+", " "):match("^%s*(.-)%s*$")
    if text ~= "" then return text end
end

-- The chat limit is in bytes. Keep the suffix intact and cut between UTF-8 characters.
local function Fit(text, limit)
    if #text <= limit then return text end
    local nextByte = limit - 2
    while text:byte(nextByte) >= 128 and text:byte(nextByte) < 192 do nextByte = nextByte - 1 end
    return text:sub(1, nextByte - 1) .. "..."
end

local function LinkID(token)
    local data = Uncolor(token):match("^|Hquest:([^|]+)|h%[.-%]|h$")
    if data then return tonumber(data:match("^(%d+):") or data:match("^(%d+)$")) end
end

local function Prefix(id, title)
    local getLink = C_QuestLog.GetQuestLink or _G.GetQuestLink
    local link = getLink and getLink(id)
    if Readable(link) and type(link) == "string" and #link <= 155 and LinkID(link) == id then
        return "QL: " .. link
    end
    return "QL: [" .. Fit(title, 150) .. "]"
end

local function Send(message, destination)
    local send = _G.C_ChatInfo and _G.C_ChatInfo.SendChatMessage or _G.SendChatMessage
    if send then pcall(send, message, destination) end
end

local function Announce(id, quest)
    if quest.title then Send(Prefix(id, quest.title) .. "<COMPLETED>", channel) end
end

local function CheckReady(id, quest)
    local ready = C_QuestLog.IsComplete(id)
    if not Readable(ready) or type(ready) ~= "boolean" then return end
    if ready and not quest.wasReady then
        if quest.ready == false then Announce(id, quest) end
        quest.wasReady = true
    end
    quest.ready = ready
end

local function Scan(acceptedID)
    local active = addon.QuestItems.GetActiveQuests()
    if not active then return end
    local nextLog = {}
    for id, entry in pairs(active) do
        local info = entry.index and C_QuestLog.GetInfo(entry.index)
        if not info or (Readable(info.isHidden) and not info.isHidden) then
            local quest = tracked[id] or {}
            quest.title = Plain(entry.title) or quest.title
            if id == acceptedID and quest.ready == nil then quest.ready = false end
            CheckReady(id, quest)
            nextLog[id] = quest
        end
    end
    tracked = nextLog
end

local function SetChannel(value)
    channel, tracked = value, {}
    if channel then Scan() end -- First observation establishes a silent baseline.
end

local function ObjectiveList(id)
    local objectives = C_QuestLog.GetQuestObjectives(id)
    if not Readable(objectives) or type(objectives) ~= "table" then return end
    local remaining = {}
    for _, objective in ipairs(objectives) do
        local have, need, _, done = addon.Router.ObjectiveProgress(objective)
        local label = Plain(objective.text)
        if label and done ~= true and not (have and need and need > 0 and have >= need) then
            if have and need and need > 0 then
                label = label:gsub("^%d+%s*/%s*%d+%s*", ""):gsub("%s*:%s*%d+%s*/%s*%d+$", "")
                label = have .. "/" .. need .. (label ~= "" and (" " .. label) or "")
            end
            remaining[#remaining + 1] = label
        end
    end
    return remaining
end

local function Respond(destination, message, author, guid)
    if not Readable(message) or type(message) ~= "string" then return end
    local token = message:match("^QL: (.-)%s*<COMPLETED>$")
    if not token then return end
    local playerGUID = UnitGUID("player")
    if Readable(guid) and type(guid) == "string" and guid ~= "" and Readable(playerGUID) and playerGUID then
        if guid == playerGUID then return end
    else
        if not Readable(author) or type(author) ~= "string" then return end
        local name, realm = UnitFullName("player")
        if not Readable(name) or not name or author == name then return end
        if not Readable(realm) then return end
        if realm and realm ~= "" then
            if author == name .. "-" .. realm then return end
        elseif author:match("^[^-]+") == name then return end
    end
    local id = LinkID(token)
    local title = not id and token:match("^%[(.+)%]$")
    if not id and not title then return end
    Scan() -- Accepts, removals and objective updates can precede the next log refresh.
    if title then
        for key, quest in pairs(tracked) do
            if quest.title and (quest.title == title or Fit(quest.title, 150) == title) then
                if id then return end -- A plain title can match two active quests.
                id = key
            end
        end
    end
    local quest = tracked[id]
    if not quest or not quest.title or quest.ready ~= false then return end
    local remaining = ObjectiveList(id)
    if not remaining or #remaining == 0 then return end
    local detail = table.concat(remaining, ", ")
    local now = GetTime()
    if destination == quest.lastChannel and detail == quest.lastReply and now - quest.lastReplyAt < 5 then return end
    quest.lastReply, quest.lastReplyAt, quest.lastChannel = detail, now, destination
    local prefix = Prefix(id, quest.title) .. " "
    local line = ""
    for _, label in ipairs(remaining) do
        label = Fit(label, 255 - #prefix - #" needed.")
        if line ~= "" and #prefix + #line + 2 + #label + #" needed." > 255 then
            Send(prefix .. line .. " needed.", destination)
            line = ""
        end
        line = line == "" and label or (line .. ", " .. label)
    end
    Send(prefix .. line .. " needed.", destination)
end

local function OnEvent(_, event, eventValue, author, ...)
    local current = PartyChannel()
    if current ~= channel or event == "PLAYER_ENTERING_WORLD" then SetChannel(current) end
    if not channel then return end
    local destination = chatEvents[event]
    if destination then
        -- A premade party can coexist with a matchmade group. Answer in the
        -- channel where the teammate spoke. Chat payload field 12 is the GUID.
        local home = _G.LE_PARTY_CATEGORY_HOME
        if destination == channel or (destination == "PARTY" and home and IsInGroup(home) and not IsInRaid(home)) then
            Respond(destination, eventValue, author, select(10, ...))
        end
    elseif event == "QUEST_WATCH_UPDATE" then
        if Readable(eventValue) and tracked[eventValue] then CheckReady(eventValue, tracked[eventValue]) end
    elseif event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
        if not Readable(eventValue) or type(eventValue) ~= "number" then return end
        local quest = tracked[eventValue]
        if event == "QUEST_TURNED_IN" and quest and quest.ready == false and not quest.wasReady then Announce(eventValue, quest) end
        tracked[eventValue] = nil
    elseif event == "QUEST_ACCEPTED" then
        if Readable(eventValue) and type(eventValue) == "number" then Scan(eventValue) end
    elseif event == "QUEST_LOG_UPDATE" and not queued then
        queued = true
        C_Timer.After(0, function()
            queued = false
            if channel and PartyChannel() == channel then Scan() end
        end)
    end
end

function Chat.SetEnabled(enabled)
    if enabled ~= true then
        if frame then frame:UnregisterAllEvents() end
        SetChannel(nil)
        return
    end
    if not frame then
        frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", OnEvent)
    end
    for event in pairs(chatEvents) do frame:RegisterEvent(event) end
    for _, event in ipairs({"PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "QUEST_LOG_UPDATE", "QUEST_WATCH_UPDATE", "QUEST_ACCEPTED",
        "QUEST_TURNED_IN", "QUEST_REMOVED"}) do frame:RegisterEvent(event) end
    SetChannel(PartyChannel())
end
