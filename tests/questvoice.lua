local addon, active, ready = {}, {}, {}
local handler, events, timers, sent, drafts = nil, {}, {}, {}, {}
local notices = {}
local inside, locked, userAction = false, false, false
local attempts, rejectSend, activeEdit = 0, false, nil
local restricted = {}
issecretvalue = function(value) return value == restricted end
IsInInstance = function() return inside end
CreateFrame = function(kind)
    assert(kind == "Frame" and not handler)
    return {
        RegisterEvent = function(_, event) events[event] = true end,
        UnregisterAllEvents = function() events = {} end,
        SetScript = function(_, key, callback) assert(key == "OnEvent"); handler = callback end,
    }
end
C_Timer = { After = function(delay, callback) assert(delay == 0); timers[#timers + 1] = callback end }

local function Fire(event, ...)
    if events[event] then handler(nil, event, ...) end
end

local function Flush()
    local batch = timers
    timers = {}
    for _, callback in ipairs(batch) do callback() end
    assert(#timers == 0)
end

local function UserAction(action)
    userAction = true
    action()
    userAction = false
end

local function Expect(expected)
    assert(#sent == 1 and sent[1] == expected, sent[1] or "missing Say message")
    sent = {}
end

local function ExpectPreview(expected)
    assert(#notices == 1 and notices[1] == "QuestLoom · Use /ql say to post “" .. expected .. "”",
        notices[1] or "missing local preview")
    notices = {}
end

addon.QuestItems = { GetActiveQuests = function() return active end }
C_QuestLog = {
    GetInfo = function(index) if index == 3 then return { isHidden = true } end end,
    IsComplete = function(id) if ready[id] ~= nil then return ready[id] end return false end,
}
_G.C_ChatInfo = {
    InChatMessagingLockdown = function() return locked end,
    SendChatMessage = function(line, channel)
        attempts = attempts + 1
        assert((inside or userAction) and not locked, "Say requires a player action outdoors")
        assert(channel == "SAY" and #line <= 250 and not line:find("[<>|]"), "Use plain chat text")
        if rejectSend then error("Mocked chat send failure") end
        sent[#sent + 1] = line
    end,
}
_G.ChatFrameUtil = {
    GetActiveWindow = function() return activeEdit end,
    OpenChat = function(line)
        assert(not userAction and #line <= 255 and line:sub(1, 5) == "/say ")
        drafts[#drafts + 1] = line
    end,
}

active[1] = { title = "|cffffff00Field Work|r" }
active[2], ready[2] = { title = "Already ready" }, true
active[3] = { title = "Hidden quest", index = 3 }
active[5441] = { title = "Lazy Peons" }
local voiceEnv = setmetatable({
    print = function(message) notices[#notices + 1] = message end,
}, { __index = _G })
local loadVoice = assert(loadfile("QuestCompletionVoice.lua"))
setfenv(loadVoice, voiceEnv)
loadVoice("QuestLoom", addon)
local voice, saved = addon.QuestCompletionVoice, {}
voice.Init(saved)
voice.SaySample()
assert(voice.GetMode() == "off" and not handler and attempts == 0,
    "Off creates no watcher, chooser or Say message")

local sounds = {}
_G.PlaySound = function(kit, channel)
    assert(channel == "SFX")
    sounds[#sounds+1] = kit
end
assert(not voice.SoundEnabled())
assert(voice.GetSound().id == "work")
_G.PlaySoundFile = function(file, channel)
    assert(channel == "SFX" and file == 558132)
    sounds[#sounds+1] = file
    return true
end
voice.ToggleSound()
assert(saved.questCompletionSound and events.QUEST_LOG_UPDATE and #sounds==0)
active[8], ready[8] = {title="Sound only"}, false
Fire("QUEST_ACCEPTED", 8)
ready[8] = true
Fire("QUEST_LOG_UPDATE")
Fire("QUEST_WATCH_UPDATE", 8)
Flush()
assert(#sounds==1 and sounds[1]==558132 and voice.PendingCount()==0 and #notices==0 and attempts==0)
Fire("QUEST_TURNED_IN", 8)
active[8], ready[8] = nil, nil
Flush()
assert(#sounds==1, "Turn-in must not repeat a readiness alert")
_G.PlaySoundFile = function() return false end
voice.SetSound("work")
assert(sounds[2]==878, "Missing client audio falls back to the completion chime")
voice.SetSound("quest")
assert(saved.questCompletionCue=="quest" and sounds[3]==878)
sounds[2], sounds[3] = nil, nil
_G.SOUNDKIT = {IG_QUEST_LIST_COMPLETE=12345}
active[9] = {title="Instant turn-in"}
Fire("QUEST_ACCEPTED", 9)
active[9] = nil
Fire("QUEST_REMOVED", 9)
Fire("QUEST_TURNED_IN", 9)
Flush()
assert(#sounds==2 and sounds[2]==12345 and voice.PendingCount()==0 and attempts==0)
voice.ToggleSound()
assert(not next(events) and not saved.questCompletionSound)

voice.SetMode("standard")
assert(saved.questCompletionVoice == "standard" and voice.PendingCount() == 0)
ready[1], ready[3] = true, true
Fire("QUEST_WATCH_UPDATE", 1)
Fire("QUEST_LOG_UPDATE")
assert(#timers == 1, "Coalesce the quest events")
Flush()
assert(voice.PendingCount() == 1 and attempts == 0 and #drafts == 0, "Outdoor completions queue without opening chat")
assert(#sounds==2)
voice.ToggleSound()
assert(voice.PendingCount()==1, "Changing the sound preserves queued speech")
ExpectPreview("Field Work is ready to turn in.")
UserAction(voice.SayNext)
Expect("Field Work is ready to turn in.")
assert(voice.PendingCount() == 0)
ready[1] = false
Fire("QUEST_LOG_UPDATE")
Flush()
ready[1] = true
Fire("QUEST_LOG_UPDATE")
Fire("QUEST_TURNED_IN", 1)
Flush()
assert(#sent == 0 and voice.PendingCount() == 0, "Readiness oscillation and turn-in do not replay a line")
inside = true
ready[5441] = true
Fire("QUEST_LOG_UPDATE")
Flush()
Expect("Lazy Peons is ready to turn in.")
voice.ToggleSound()
inside = false
voice.SetMode("standard")
active[1], ready[1] = { title = "A Fresh Start" }, false
Fire("QUEST_ACCEPTED", 1)
active[1] = nil
Fire("QUEST_REMOVED", 1)
Fire("QUEST_TURNED_IN", 1)
Fire("QUEST_TURNED_IN", 1)
Flush()
active[9], ready[9] = { title = "Second Completion" }, true
Fire("QUEST_ACCEPTED", 9)
Flush()
assert(voice.PendingCount() == 2 and #sent == 0)
ExpectPreview("A Fresh Start complete.")
UserAction(voice.SayNext)
Expect("A Fresh Start complete.")
ExpectPreview("Second Completion is ready to turn in.")
UserAction(voice.SayNext)
Expect("Second Completion is ready to turn in.")
assert(#notices == 0)
active[1] = { title = "An Abandoned Quest" }
Fire("QUEST_ACCEPTED", 1)
active[1] = nil
Fire("QUEST_REMOVED", 1)
Flush()
assert(voice.PendingCount() == 0)

-- Old pending callbacks and completed quests stay silent after a settings change or reload.
active[8] = { title = "Ready During Toggle" }
Fire("QUEST_ACCEPTED", 8)
ready[8] = true
voice.SetMode("off")
assert(not next(events))
voice.SetMode("standard")
Flush()
voice.Init(saved)
Fire("PLAYER_ENTERING_WORLD")
Flush()
assert(voice.GetMode() == "standard" and #sent == 0 and voice.PendingCount() == 0)
voice.Init({})
assert(voice.GetMode() == "off" and not next(events), "A different character starts muted")

voice.Init(saved)
inside, locked = true, true
voice.SetMode("standard")
local before = attempts
active[10], ready[10] = { title = "During Lockdown" }, true
Fire("QUEST_ACCEPTED", 10)
Flush()
assert(attempts == before and voice.PendingCount() == 1 and #drafts == 0)
ExpectPreview("During Lockdown is ready to turn in.")
UserAction(voice.SayNext)
assert(#drafts == 0 and voice.PendingCount() == 1, "Wait for the native slash handler to clear its edit box")
Flush()
assert(attempts == before and #drafts == 1 and drafts[1] == "/say During Lockdown is ready to turn in.")
assert(voice.PendingCount() == 0)

locked, rejectSend = false, true
active[12], ready[12] = { title = "A Chat Failure" }, true
Fire("QUEST_ACCEPTED", 12)
Flush()
assert(voice.PendingCount() == 1 and #sent == 0)
ExpectPreview("A Chat Failure is ready to turn in.")
activeEdit = { GetText = function() return "In-progress whisper" end }
UserAction(voice.SayNext)
Flush()
assert(voice.PendingCount() == 1 and #drafts == 1, "Preserve an existing draft and keep the queued line")
notices = {}
activeEdit = nil
UserAction(voice.SayNext)
voice.SetMode("off")
Flush()
assert(voice.PendingCount() == 0 and not next(events) and #drafts == 1)

active, ready = {}, {}
locked, rejectSend = false, false
-- The optional companion finishes loading after the main addon.
saved.questCompletionVoice = "funny"
voice.Init(saved)
assert(saved.questCompletionVoice == "off" and voice.GetMode() == "off")
voice.SetMode("funny")
assert(voice.GetMode() == "off" and #voice.Modes == 2)
local jokes, priorAttempts = {}, attempts
addon.SocialReactions = { VoicePack = function()
    return { PlayCompletionJoke = function(id) jokes[#jokes+1] = id end }
end }
active[855], ready[855] = {title="Centaur Bracers"}, false
voice.RefreshJokes()
assert(voice.JokesEnabled() and #jokes == 0 and events.QUEST_LOG_UPDATE)
ready[855] = true
Fire("QUEST_LOG_UPDATE")
Fire("QUEST_WATCH_UPDATE", 855)
Flush()
Fire("QUEST_TURNED_IN", 855)
Flush()
assert(#jokes == 1 and jokes[1] == 855 and attempts == priorAttempts and voice.PendingCount() == 0)
voice.ToggleJokes()
assert(not voice.JokesEnabled() and not next(events))
voice.ToggleJokes()
assert(#jokes == 1, "Already ready quests must stay silent on reload")
local assigned, completed
addon.PartyJokes = {
    Accept=function(id) assigned=id end,
    Update=function(log) assert(log[855]) end,
    Complete=function(id) assert(assigned == id and not completed) completed=id return true end,
}
active[848], ready[848] = {title="Fungal Spores"}, false
Fire("QUEST_ACCEPTED", 848)
Flush()
assert(assigned == 848 and not completed)
ready[848] = true
Fire("QUEST_LOG_UPDATE")
Flush()
Fire("QUEST_TURNED_IN", 848)
Flush()
assert(completed == 848 and #jokes == 1, "Shared playback suppresses the private duplicate")
voice.ToggleSound()
local beforeCues, deferred = #sounds, nil
local function Complete(id)
    active[id], ready[id] = {title="Cue test"}, false
    Fire("QUEST_ACCEPTED", id)
    Flush()
    ready[id] = true
    Fire("QUEST_LOG_UPDATE")
    Flush()
    Fire("QUEST_TURNED_IN", id)
    Flush()
end
addon.PartyJokes.Complete = function(id, after)
    if id == 701 then return true end
    deferred = after
    return true, true
end
Complete(701)
assert(#sounds == beforeCues+1 and #jokes == 1, "A listener hears their own cue immediately, once")
Complete(702)
assert(#sounds == beforeCues+1 and deferred, "The assigned speaker waits for their take")
deferred()
assert(#sounds == beforeCues+2)
local changes = 0
addon.PartyJokes.SettingsChanged = function() changes = changes+1 end
voice.ToggleJokes()
voice.ToggleJokes()
assert(changes == 2 and voice.JokesEnabled())
addon.PartyJokes = nil
addon.SocialReactions.VoicePack = function()
    return {PlayCompletionJoke = function(id, after)
        if id == 703 then return end
        if id == 704 then return true end -- Older pack without callbacks.
        deferred = after
        return true, true
    end}
end
Complete(703)
Complete(704)
assert(#sounds == beforeCues+4, "Missing recordings and older packs keep the cue")
deferred = nil
Complete(705)
assert(#sounds == beforeCues+4 and deferred)
deferred()
assert(#sounds == beforeCues+5, "Solo jokes defer the sound past turn-in")
Complete(706)
voice.ToggleSound()
deferred()
assert(#sounds == beforeCues+5, "Turning off the sound also silences pending cues")
-- A Recipe For Death. Finishing one stack is enough for a character line.
-- The tumor was already collected and the other stack is still empty.
assert(loadfile("Router.lua"))("QuestLoom", addon)
local objectives = {
    {numFulfilled=5, numRequired=6, finished=false},
    {text="Lake Creeper Moss: 0/6"},
    {finished=true},
}
C_QuestLog.GetQuestObjectives = function(id) if id == 451 then return objectives end end
local progress = {}
addon.PartyJokes = {
    Update=function() end,
    Complete=function(id, after, index)
        assert(id == 451 and not after)
        progress[#progress+1] = index or "final"
        return true
    end,
}
active[451] = {title="A Recipe For Death"}
voice.RefreshJokes()
assert(not progress[1])
local function Update()
    Fire("QUEST_WATCH_UPDATE", 451)
    Fire("QUEST_LOG_UPDATE")
    Flush()
end
objectives[1].numFulfilled = restricted
Update()
objectives[1].numFulfilled = 6
Update()
assert(#progress == 1 and progress[1] == 1 and not voice.Tracked()[451].announced)
objectives[1].numFulfilled = 5
Update()
objectives[1].numFulfilled = 6
Update()
assert(#progress == 1, "Reacquiring a stack cannot replay it")
objectives[2].text = "Lake Creeper Moss: 6/6"
Update()
assert(progress[2] == "final")
ready[451] = true
Update()
Fire("QUEST_TURNED_IN", 451)
Flush()
assert(#progress == 2 and voice.Tracked()[451].announced, "Delayed readiness cannot replay the last objective")

addon.PartyJokes = nil
local solo = 0
addon.SocialReactions.VoicePack = function()
    return {PlayCompletionJoke = function(id) assert(id == 451) solo=solo+1 return true end}
end
ready[451] = false
objectives = {{finished=false}, {finished=false}, {finished=false}}
Fire("QUEST_ACCEPTED", 451)
Flush()
objectives[1].finished, objectives[2].finished = true, true
Update()
assert(solo == 1, "Simultaneous completions share one private line")
voice.ToggleSound()
local priorCues = #sounds
objectives[3].finished, ready[451] = true, true
Update()
assert(solo == 1, "The final objective cannot repeat the earlier quest script")
assert(#sounds == priorCues+1, "Suppressing the repeat must preserve the quest completion cue")
voice.ToggleSound()

local roads, lines = {}, {}
C_QuestLog.GetQuestObjectives = function(id) if id == 95981 then return roads end end
addon.SocialReactions.VoicePack = function()
    return {PlayCompletionJoke = function(key)
        lines[#lines+1] = key
        return true
    end}
end
active[95981] = {title="Watching the Roads"}
local function Roads(first, second, delayed, missing)
    lines, ready[95981] = {}, false
    roads = {{text=first, finished=false}, {text=second, finished=false}}
    Fire("QUEST_ACCEPTED", 95981)
    Flush()
    roads[1].finished = true
    Update()
    Update()
    assert(#lines == 1)
    roads[2].finished = true
    if missing then roads = nil end
    if delayed then Update() end
    ready[95981] = true
    Update()
    Fire("QUEST_TURNED_IN", 95981)
    Flush()
    assert(#lines == 2)
end
local wizard, watcher = "Dalaran Wizards slain", "Dalaran Watcher slain"
Roads(wizard, watcher, true)
assert(lines[1] == "95981_o1" and lines[2] == 95981)
Roads(watcher, wizard)
assert(lines[1] == 95981 and lines[2] == "95981_o1")
Roads(watcher, wizard, false, true)
assert(lines[1] == 95981 and lines[2] == "95981_o1")
Roads(restricted, nil)
assert(lines[1] == "95981_o1" and lines[2] == 95981)

-- A bank pickup can finish one stack, the last stack, or a whole quest
-- without intermediate objective data. Never send the joke to the party.
local bankStatus, offered = "closed", 0
addon.BankWindow = {Status=function() return bankStatus end}
addon.PartyJokes = {
    Accept=function() end, Update=function() end,
    Complete=function() offered = offered + 1 end,
}
local function StartPickup()
    lines, ready[451] = {}, false
    objectives = {{type="item", finished=false}, {type="item", finished=false}}
    C_QuestLog.GetQuestObjectives = function(id) if id == 451 then return objectives end end
    Fire("QUEST_ACCEPTED", 451)
    Flush()
    bankStatus = "ready"
end
StartPickup()
objectives[1].finished = true
Fire("QUEST_LOG_UPDATE")
bankStatus = "closed"
Flush()
Update()
assert(voice.Tracked()[451].objectives[1] and offered == 0 and #lines == 0)
objectives[2].finished, ready[451] = true, true
Update()
assert(offered == 1 and lines[1] == 451, "A later field completion still gets its joke")

StartPickup()
objectives[1].finished, objectives[2].finished = true, true
Update()
bankStatus, ready[451] = "closed", true
Update()
assert(offered == 1 and #lines == 0, "Delayed readiness cannot replay a bank pickup")

inside = false
voice.ToggleSound()
voice.SetMode("standard")
StartPickup()
local cuesBeforePickup, promptsBeforePickup = #sounds, voice.PendingCount()
objectives, ready[451], bankStatus = nil, true, "closed"
Fire("BANKFRAME_CLOSED")
Update()
Fire("QUEST_TURNED_IN", 451)
Flush()
assert(offered == 1 and #lines == 0, "Closing the bank before the log refresh must stay quiet")
assert(#sounds == cuesBeforePickup+1 and voice.PendingCount() == promptsBeforePickup+1,
    "Keep the normal completion cue and Say prompt")
StartPickup()
objectives, ready[451] = {{type="item", finished=true}}, true
Update()
assert(offered == 1 and #lines == 0 and voice.Tracked()[451].announced,
    "Single-objective bank completions keep announcements without jokes")
StartPickup()
objectives = {{type="item", numFulfilled=6, numRequired=6}}
Update()
bankStatus, ready[451] = "closed", true
Update()
assert(offered == 1 and #lines == 0, "A single stack can also precede readiness")
print("Verified Standard Say, retired picker migration, private jokes and completion cues")
