local _, addon = ...
local Voice = {}
addon.QuestCompletionVoice = Voice

Voice.Modes = {
    { id = "off", label = "Off" },
    { id = "standard", label = "Standard" },
    { id = "funny", label = "Funny" },
}

local options, frame, scanQueued, draftQueued, sample
local tracked, pending = {}, {}
local SAY_LIMIT = 250 -- Leave space for the /say prefix in the native chat edit box.
local SAYINGS_ADDON = "LoreAndDisorder"
local SAYINGS_PER_QUEST = 5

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

local function SayingsDatabase()
    local addons = _G.C_AddOns
    if not (addons and addons.IsAddOnLoaded and addons.GetAddOnLocalTable) then return end
    if not addons.IsAddOnLoaded(SAYINGS_ADDON) then
        local locked = InCombatLockdown and InCombatLockdown()
        if not Readable(locked) or locked or not addons.LoadAddOn then return end
        local ok, loaded = pcall(addons.LoadAddOn, SAYINGS_ADDON)
        if not ok or not Readable(loaded) or not loaded then return end
    end
    local ok, database = pcall(addons.GetAddOnLocalTable, SAYINGS_ADDON)
    if ok and PublicTable(database) and Readable(database.apiVersion) and database.apiVersion == 1
        and Readable(database.GetSayings) and type(database.GetSayings) == "function" then
        return database
    end
end

local function QuestSayings(id)
    local database = SayingsDatabase()
    if not database then return end
    local locale = _G.GetLocale and _G.GetLocale() or "enUS"
    local ok, sayings = pcall(database.GetSayings, "Forever", locale, id)
    if ok and Readable(sayings) and sayings == nil and locale ~= "enUS" then
        ok, sayings = pcall(database.GetSayings, "Forever", "enUS", id)
    end
    if ok and PublicTable(sayings) and #sayings == SAYINGS_PER_QUEST then return sayings end
end

local function FunnyCompletion(id, title)
    local sayings = QuestSayings(id)
    if not sayings then return end
    local prefix = title .. (title:match("[.!?]$") and " " or ". ")
    local limit = SAY_LIMIT - #prefix
    local choices, seen = {}, {}
    for index = 1, SAYINGS_PER_QUEST do
        local saying = sayings[index]
        if not Readable(saying) or type(saying) ~= "string" or saying:find("[<>|%c]") or not saying:find("%S") then return end
        local text = Fit(saying, limit)
        if seen[text] then return end
        seen[text] = true
        choices[index] = { text = text, line = prefix .. text }
    end
    return { title = title, choices = choices }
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

local function CurrentPrompt()
    return sample or pending[1]
end

local ShowPrompt
local function FinishPrompt(entry)
    if sample == entry then
        sample = nil
        ShowPrompt()
    elseif pending[1] == entry then
        table.remove(pending, 1)
        ShowPrompt(true)
    end
end

local function Choose(entry, index)
    if CurrentPrompt() ~= entry then return end
    local choice = entry.choices[index]
    if choice then SayFromUserAction(choice.line, function() FinishPrompt(entry) end) end
end

local function Dismiss(entry)
    if not draftQueued and CurrentPrompt() == entry then FinishPrompt(entry) end
end

ShowPrompt = function(preview, restart)
    local entry, picker = CurrentPrompt(), addon.QuestSayPicker
    if entry and entry.choices then
        picker.Show(entry, #pending, Choose, Dismiss, restart)
    else
        picker.Hide()
        if preview and entry then print("QuestLoom · Use /ql say to post “" .. entry.line .. "”") end
    end
end

function Voice.GetMode()
    local mode = options and options.questCompletionVoice
    if mode == "standard" or mode == "funny" then return mode end
    return "off"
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

local function QueueJoke(id, after)
    local pack = Voice.JokesEnabled() and JokePack()
    if not pack then return end
    if addon.PartyJokes then
        local handled, ownsCue = addon.PartyJokes.Complete(id, after)
        if handled then return ownsCue end
    end
    -- Older packs return only a playback flag and cannot run the cue.
    local ok, queued, ownsCue = pcall(pack.PlayCompletionJoke, id, after)
    return ok and queued and ownsCue
end

local function Announce(id, quest, turnedIn)
    quest.announced = true
    local after = Voice.SoundEnabled() and CompletionCue or nil
    if not QueueJoke(id, after) and after then after() end
    local mode = Voice.GetMode()
    if mode == "off" then return end
    local title = PlainText(quest.title) or "Quest"
    local entry = mode == "funny" and FunnyCompletion(id, title)
    if not entry then
        local line = StandardLine(title, turnedIn)
        if mode == "standard" then
            local inside = IsInInstance and IsInInstance()
            -- Outdoor /say requires a hardware event. Quest log events never send it there.
            if Readable(inside) and inside == true and Say(line) then return end
        end
        entry = { line = line }
    end
    pending[#pending + 1] = entry
    if #pending == 1 then sample = nil end
    ShowPrompt(#pending == 1)
end

function Voice.PendingCount()
    return #pending
end

function Voice.HasChoices()
    return pending[1] and pending[1].choices ~= nil
end

function Voice.SayNext()
    local entry = pending[1]
    if not entry then
        print("QuestLoom · No messages waiting for /say.")
    elseif entry.choices then
        sample = nil
        ShowPrompt(false, true)
    else
        SayFromUserAction(entry.line, function()
            sample = nil
            FinishPrompt(entry)
        end)
    end
end

function Voice.SaySample()
    local mode = Voice.GetMode()
    if mode == "funny" then
        sample = FunnyCompletion(5441, "Lazy Peons")
        if sample then sample.example = true
        else print("QuestLoom · Install or enable Lore & Disorder for the Funny sayings picker.") end
        ShowPrompt()
    elseif mode == "standard" then
        SayFromUserAction(StandardLine("Lazy Peons"))
    end
end

function Voice.Tracked()
    return tracked
end

local function Scan(acceptedID)
    local active = addon.QuestItems.GetActiveQuests()
    if not active then return end
    local nextLog = {}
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
                    if quest.ready == false then Announce(id, quest) end
                    quest.announced = true -- An already ready quest is a silent baseline.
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

local function QueueScan()
    if scanQueued then return end
    local function Refresh()
        if scanQueued ~= Refresh then return end
        scanQueued = nil
        Scan()
    end
    scanQueued = Refresh
    C_Timer.After(0, Refresh)
end

local function OnEvent(_, event, id)
    id = Number(id)
    if event == "PLAYER_ENTERING_WORLD" and Voice.GetMode() == "funny" then
        SayingsDatabase()
    elseif event == "QUEST_ACCEPTED" and id then
        if addon.PartyJokes then addon.PartyJokes.Accept(id) end
        Scan(id)
    elseif event == "QUEST_TURNED_IN" and id then
        local quest = tracked[id]
        if quest and quest.seen and quest.ready == false and not quest.announced then Announce(id, quest, true) end
    end
    -- Defer removal so a same-frame turn-in can still find the quest's title and ready state.
    QueueScan()
end

local function Configure()
    tracked, scanQueued, draftQueued, sample = {}, nil, nil, nil
    pending = {}
    ShowPrompt()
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
    Scan()
end

-- QuestLoom loads before its optional voice pack. Start watching only once
-- the companion is available, preserving any existing chat prompts.
function Voice.RefreshJokes()
    if Voice.GetMode() == "off" and not Voice.SoundEnabled() then Configure() end
end

function Voice.ToggleJokes()
    options.questCompletionJokes = not Voice.JokesEnabled()
    Voice.RefreshJokes()
end

function Voice.ToggleSound()
    options.questCompletionSound = not Voice.SoundEnabled()
    -- Keep existing Say prompts and the picker intact when voice is already watching.
    if Voice.GetMode() == "off" then Configure() end
end

function Voice.SetMode(mode)
    if mode ~= "standard" and mode ~= "funny" and mode ~= "off" then return end
    local wasOff = Voice.GetMode() == "off"
    options.questCompletionVoice = mode
    if mode == "funny" then SayingsDatabase() end
    if wasOff ~= (mode == "off") then Configure()
    elseif sample and mode ~= "funny" then
        sample = nil
        ShowPrompt()
    end
end

function Voice.Init(saved)
    options = saved
    addon.QuestSayPicker.Init(saved, function(entry)
        if sample == entry then sample = nil end
    end)
    Configure()
end
