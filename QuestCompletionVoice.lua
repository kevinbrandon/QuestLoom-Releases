local _, addon = ...
local Voice = {}
addon.QuestCompletionVoice = Voice

Voice.Modes = {
    { id = "off", label = "Off" },
    { id = "standard", label = "Standard" },
}

local options, frame, scanQueued, bankQueued, draftQueued
local tracked, pending = {}, {}
local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Number(value)
    if Readable(value) and type(value) == "number" and value > -math.huge and value < math.huge then return value end
end

local function Fit(text, limit)
    if #text <= limit then return text end
    local nextByte = limit - 2
    while nextByte > 1 and text:byte(nextByte) >= 128 and text:byte(nextByte) < 192 do nextByte = nextByte - 1 end
    return text:sub(1, nextByte - 1) .. "..."
end

local function PlainText(value)
    if not Readable(value) or type(value) ~= "string" then return end
    local text = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
        :gsub("|H.-|h%[?(.-)%]?|h", "%1"):gsub("|T.-|t", " "):gsub("|A.-|a", " ")
        :gsub("[<>|]", " "):gsub("&", " and "):gsub("[%c%s]+", " "):match("^%s*(.-)%s*$")
    if text ~= "" then return Fit(text, 100) end
end

local function Say(line)
    local chat = _G.C_ChatInfo
    local locked = chat and chat.InChatMessagingLockdown and chat.InChatMessagingLockdown()
    if not Readable(locked) or locked then return false end
    local send = chat and chat.SendChatMessage or _G.SendChatMessage
    if not send then return false end
    local ok, result = pcall(send, line, "SAY")
    return ok and result ~= false
end

local function OpenSayDraft(line)
    local chat = _G.ChatFrameUtil
    local editBox = chat and chat.GetActiveWindow and chat.GetActiveWindow()
    local current = editBox and editBox:GetText()
    if not Readable(current) or (current and current ~= "") then return false end
    local open = chat and chat.OpenChat or _G.ChatFrame_OpenChat
    if not open then return false end
    local ok, result = pcall(open, (_G.SLASH_SAY1 or "/say") .. " " .. line)
    return ok and result ~= false
end

local function SayFromUserAction(line, complete)
    if draftQueued then return end
    if Say(line) then
        if complete then complete() end
        return
    end
    local function Draft()
        if draftQueued ~= Draft then return end
        draftQueued = nil
        if OpenSayDraft(line) then
            if complete then complete() end
        else
            print("QuestLoom · Could not open /say. Finish any open chat message and try again.")
        end
    end
    -- The edit box clears the submitted /ql command when the slash handler returns.
    draftQueued = Draft
    C_Timer.After(0, Draft)
end

function Voice.GetMode()
    return options and options.questCompletionVoice == "standard" and "standard" or "off"
end

function Voice.SoundEnabled()
    return options and options.questCompletionSound == true
end

Voice.Sounds = {
    {id="work", label="Work complete", file=558132},
    {id="quest", label="Quest complete", kit="IG_QUEST_LIST_COMPLETE", fallback=878},
    {id="page", label="Page turn", kit="IG_ABILITY_PAGE_TURN", fallback=836},
    {id="lock", label="Lockpick", file=567613},
}

function Voice.GetSound()
    for _, sound in ipairs(Voice.Sounds) do
        if options and sound.id == options.questCompletionCue then return sound end
    end
    return Voice.Sounds[1]
end

local function PlayCue(sound)
    if sound.file and _G.PlaySoundFile then
        local ok, played = pcall(_G.PlaySoundFile, sound.file, "SFX")
        if ok and played ~= false then return end
    end
    if _G.PlaySound then
        local kit = _G.SOUNDKIT and _G.SOUNDKIT[sound.kit or "IG_QUEST_LIST_COMPLETE"]
        _G.PlaySound(kit or sound.fallback or 878, "SFX")
    end
end

function Voice.SetSound(id)
    for _, sound in ipairs(Voice.Sounds) do
        if sound.id == id then
            options.questCompletionCue = id
            PlayCue(sound)
            return
        end
    end
end

local function StandardLine(title, turnedIn)
    return title .. (turnedIn and " complete." or " is ready to turn in.")
end

local function JokePack()
    local pack = addon.SocialReactions and addon.SocialReactions.VoicePack()
    if pack and type(pack.PlayCompletionJoke) == "function" then return pack end
end

function Voice.JokesEnabled()
    return options and options.questCompletionJokes ~= false
end

local function CompletionCue()
    if not Voice.SoundEnabled() then return end
    PlayCue(Voice.GetSound())
    return true
end

local function QueueJoke(id, quest, after, objective, variant)
    local pack = Voice.JokesEnabled() and JokePack()
    if not pack then return end
    if addon.PartyJokes then
        local handled, ownsCue = addon.PartyJokes.Complete(id, after, objective, variant)
        if handled then return ownsCue end
    end
    -- Both delivery styles use the same script. Deduplicate before rolling a take.
    local key = variant and (id .. "_o" .. variant) or id
    if quest.played and quest.played[key] then return end
    -- Older packs return only a playback flag and cannot run the cue.
    local ok, queued, ownsCue = pcall(pack.PlayCompletionJoke, key, after)
    if ok and queued then
        quest.played = quest.played or {}
        quest.played[key] = true
    end
    return ok and queued and ownsCue
end

local function Preview()
    if pending[1] then print("QuestLoom · Use /ql say to post “" .. pending[1] .. "”") end
end

local function Announce(id, quest, turnedIn, variant)
    quest.announced = true
    local after = Voice.SoundEnabled() and CompletionCue or nil
    if (quest.jokeFinished or not QueueJoke(id, quest, after, nil, variant)) and after then after() end
    if Voice.GetMode() == "off" then return end
    local line = StandardLine(PlainText(quest.title) or "Quest", turnedIn)
    local inside = IsInInstance and IsInInstance()
    -- Outdoor /say requires a hardware event.
    if Readable(inside) and inside == true and Say(line) then return end
    pending[#pending + 1] = line
    if #pending == 1 then Preview() end
end

function Voice.PendingCount()
    return #pending
end

function Voice.SayNext()
    if not pending[1] then
        print("QuestLoom · No messages waiting for /say.")
        return
    end
    SayFromUserAction(pending[1], function()
        table.remove(pending, 1)
        Preview()
    end)
end

function Voice.SaySample()
    if Voice.GetMode() == "standard" then SayFromUserAction(StandardLine("Lazy Peons")) end
end

function Voice.Tracked()
    return tracked
end

-- Watching the Roads. The original recording is about Watchers. Prefer the
-- live target label over the quest's listed order when the client exposes it.
local function Variant(id, index, objective)
    if id ~= 95981 then return end
    local text = objective and objective.text
    if Readable(text) and type(text) == "string" then
        text = text:lower()
        if text:find("dalaran wizard", 1, true) then return 1 end
        if text:find("dalaran watcher", 1, true) then return end
    end
    if index == 1 then return 1 end
end

-- Each slot starts with a silent baseline. A completed slot stays latched
-- through inventory changes, temporary missing counts and repeated log events.
local function CheckObjectives(id, quest, ready, banking)
    if quest.jokeFinished or not C_QuestLog.GetQuestObjectives then return end
    local objectives = C_QuestLog.GetQuestObjectives(id)
    if not PublicTable(objectives) or #objectives == 0 or #objectives > 16 then
        return quest.remainingVariant
    end
    if #objectives == 1 then
        local row = objectives[1]
        if not banking or not PublicTable(row) or not Readable(row.type) or row.type ~= "item" then
            return quest.remainingVariant
        end
    end
    local seen = quest.objectives or {}
    quest.objectives = seen
    local newlyDone, allDone, remaining = nil, true, nil
    for index, objective in ipairs(objectives) do
        local complete
        if PublicTable(objective) then
            local have, need, _, finished = addon.Router.ObjectiveProgress(objective)
            if finished == true or (have and need and need > 0 and have >= need) then
                complete = true
            elseif finished == false or (have and need and need > 0) then
                complete = false
            end
        end
        if not complete then
            allDone = false
            if complete == false then remaining = Variant(id, index, objective) end
        end
        if complete and seen[index] == false then newlyDone = newlyDone or index end
        if seen[index] ~= true and complete ~= nil then seen[index] = complete end
    end
    -- One recording covers all objectives finished together. The ready flag
    -- can arrive a frame after the final item. Leave chat and cues to Announce.
    if ready and not newlyDone then return quest.remainingVariant end
    quest.remainingVariant = remaining
    -- Record the stack even when it came from storage. The ready flag may
    -- follow the last item after the bank has already closed.
    if banking then
        if allDone and (newlyDone or #objectives == 1) then quest.jokeFinished = true end
        return
    end
    if not newlyDone then return end
    local variant = Variant(id, newlyDone, objectives[newlyDone])
    if ready then return variant end
    if allDone then
        quest.jokeFinished = true
        QueueJoke(id, quest, nil, nil, variant)
    else
        QueueJoke(id, quest, nil, newlyDone, variant)
    end
end

local function Banking()
    local bank = addon.BankWindow
    return bank and bank.Status and bank.Status() ~= "closed"
end

local function Scan(acceptedID, banking)
    banking = banking or Banking()
    local active = addon.QuestItems.GetActiveQuests()
    if not active then return end
    local nextLog = {}
    local watchObjectives = Voice.JokesEnabled() and JokePack()
    for id, entry in pairs(active) do
        local info = entry.index and C_QuestLog.GetInfo(entry.index)
        if not info or (PublicTable(info) and Readable(info.isHidden) and not info.isHidden) then
            local quest = tracked[id] or {}
            if id == acceptedID then quest = { ready = false } end
            if Readable(entry.title) and type(entry.title) == "string" then quest.title = entry.title end
            quest.seen = true
            local ready = C_QuestLog.IsComplete(id)
            if Readable(ready) and type(ready) == "boolean" then
                if ready and not quest.announced then
                    if quest.ready == false then
                        local variant
                        if banking then
                            quest.jokeFinished = true
                        elseif watchObjectives then
                            variant = CheckObjectives(id, quest, true)
                        end
                        Announce(id, quest, false, variant)
                    end
                    quest.announced = true -- An already ready quest is a silent baseline.
                elseif not ready and not quest.announced and watchObjectives then
                    CheckObjectives(id, quest, false, banking)
                end
                quest.ready = ready
            end
            nextLog[id] = quest
        end
    end
    if acceptedID and not active[acceptedID] then nextLog[acceptedID] = { ready = false } end
    tracked = nextLog
    if addon.PartyJokes then addon.PartyJokes.Update(tracked) end
end

local function QueueScan(bankClosed)
    -- Coalesced updates can run a frame after the last withdrawal.
    bankQueued = bankQueued or bankClosed or Banking()
    if scanQueued then return end
    local function Refresh()
        if scanQueued ~= Refresh then return end
        local banking = bankQueued
        scanQueued, bankQueued = nil, nil
        Scan(nil, banking)
    end
    scanQueued = Refresh
    C_Timer.After(0, Refresh)
end

local function OnEvent(_, event, id)
    id = Number(id)
    if event == "QUEST_ACCEPTED" and id then
        if addon.PartyJokes then addon.PartyJokes.Accept(id) end
        Scan(id, bankQueued)
    elseif event == "QUEST_TURNED_IN" and id then
        local quest = tracked[id]
        if quest and quest.seen and quest.ready == false and not quest.announced then
            Announce(id, quest, true, quest.remainingVariant)
        end
    end
    -- Defer removal so a same-frame turn-in can still find the quest's title and ready state.
    QueueScan(event == "BANKFRAME_CLOSED")
end

local function Configure()
    local previous = tracked
    tracked, pending, scanQueued, bankQueued, draftQueued = {}, {}, nil, nil, nil
    if Voice.GetMode() == "off" and not Voice.SoundEnabled() and not (Voice.JokesEnabled() and JokePack()) then
        if frame then frame:UnregisterAllEvents() end
        return
    end
    if not frame then
        frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", OnEvent)
    end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_WATCH_UPDATE",
        "QUEST_TURNED_IN", "QUEST_REMOVED" }) do frame:RegisterEvent(event) end
    pcall(frame.RegisterEvent, frame, "BANKFRAME_CLOSED")
    Scan()
    -- Sound and chat settings can rebuild the baseline midway through a quest.
    for id, quest in pairs(tracked) do
        if previous[id] then quest.played = previous[id].played end
    end
end

-- QuestLoom loads before its optional voice pack. Start watching only once
-- the companion is available, preserving any existing chat prompts.
function Voice.RefreshJokes()
    if Voice.GetMode() == "off" and not Voice.SoundEnabled() then Configure() end
end

function Voice.ToggleJokes()
    options.questCompletionJokes = not Voice.JokesEnabled()
    Voice.RefreshJokes()
    if addon.PartyJokes then addon.PartyJokes.SettingsChanged() end
end

function Voice.ToggleSound()
    options.questCompletionSound = not Voice.SoundEnabled()
    -- Keep existing Say prompts intact when voice is already watching.
    if Voice.GetMode() == "off" then Configure() end
end

function Voice.SetMode(mode)
    if (mode ~= "standard" and mode ~= "off") or mode == Voice.GetMode() then return end
    options.questCompletionVoice = mode
    Configure()
end

function Voice.Init(saved)
    options = saved
    -- Never convert a retired picker into automatic public announcements.
    if saved.questCompletionVoice == "funny" then saved.questCompletionVoice = "off" end
    Configure()
end
