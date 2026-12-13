local addon, active, ready, objectives = {}, {}, {}, {}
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
    GetQuestObjectives = function(id) return objectives[id] end,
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
local randomIndex, randomCalls, playerGUID = 1, 0, nil
local voiceEnv = setmetatable({
    print = function(message) notices[#notices + 1] = message end,
    math = setmetatable({ random = function(size)
        assert(size >= 5 and randomIndex <= size, "Every roll needs at least five sayings")
        randomCalls = randomCalls + 1
        return randomIndex
    end }, { __index = math }),
    UnitGUID = function(unit) assert(unit == "player"); return playerGUID end,
}, { __index = _G })
local loadVoice = assert(loadfile("QuestCompletionVoice.lua"))
setfenv(loadVoice, voiceEnv)
loadVoice("QuestLoom", addon)
local voice, saved = addon.QuestCompletionVoice, {}
voice.Init(saved)
voice.SaySample()
assert(voice.GetMode() == "off" and not handler and attempts == 0, "Off creates no watcher and no Say message")

voice.SetMode("standard")
assert(saved.questCompletionVoice == "standard" and voice.PendingCount() == 0)
ready[1], ready[3] = true, true
Fire("QUEST_WATCH_UPDATE", 1)
Fire("QUEST_LOG_UPDATE")
assert(#timers == 1, "Coalesce the quest events")
Flush()
assert(voice.PendingCount() == 1 and attempts == 0 and #drafts == 0, "Outdoor completions queue without opening chat")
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
assert(randomCalls == 0, "Standard completion has no random saying")

inside = true
voice.SetMode("funny")
ready[5441] = true
Fire("QUEST_LOG_UPDATE")
Flush()
Expect("Lazy Peons. The peons are awake. Productivity is still on cooldown.")
active[5], ready[5] = { title = "A Midnight Collection" }, true
objectives[5] = {{ type = "item", text = "|Hitem:21|h[Moonstones]|h: 4/4" }}
Fire("QUEST_ACCEPTED", 5)
Flush()
Expect("A Midnight Collection. Moonstones, secured. The backpack would like a word.")

active[7], ready[7] = { title = "Nothing to Read" }, false
objectives[7] = {{ type = "item", text = restricted }}
Fire("QUEST_ACCEPTED", 7)
randomIndex = 2
ready[7] = true
Flush()
Expect("Nothing to Read. Another checkbox defeated. Your pen gains one weapon skill.")

local longTitle = string.rep("é", 60)
active[11], ready[11] = { title = longTitle }, true
objectives[11] = {{ type = "monster", text = string.rep("é", 60) .. " slain" }}
Fire("QUEST_ACCEPTED", 11)
Flush()
assert(#sent == 1 and #sent[1] <= 250 and sent[1]:match("an identical hat%.$"), "Keep the punch line within chat limits")
sent = {}
randomIndex = 1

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
voice.SetMode("funny")
Flush()
voice.Init(saved)
Fire("PLAYER_ENTERING_WORLD")
Flush()
assert(voice.GetMode() == "funny" and #sent == 0 and voice.PendingCount() == 0)
voice.Init({})
assert(voice.GetMode() == "off" and not next(events), "A different character starts muted")

voice.Init(saved)
UserAction(voice.SaySample)
Expect("Lazy Peons. The peons are awake. Productivity is still on cooldown.")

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

active, ready, objectives = {}, {}, {}
locked, rejectSend = false, false
voice.SetMode("funny")

local function Roll(id, title, objective)
    local previousCalls = randomCalls
    active[id], ready[id], objectives[id] = { title = title }, true, objective and { objective }
    Fire("QUEST_ACCEPTED", id)
    Flush()
    assert(randomCalls == previousCalls + 1 and #sent == 1, "Roll exactly once per completion")
    local line = sent[1]
    assert(line:sub(1, #title) == title, "Use the completed quest's title")
    active[id], ready[id], objectives[id], sent = nil, nil, nil, {}
    Fire("QUEST_REMOVED", id)
    Flush()
    return line
end

local function VerifyFive(id, title, objective)
    local lines = {}
    for choice = 1, 5 do
        randomIndex = choice
        local line = Roll(id, title, objective)
        assert(not lines[line], "Duplicate saying for quest " .. id)
        lines[line] = true
    end
end

for _, id in ipairs({ 364, 444, 447, 451, 479, 491, 544, 552, 553, 555, 556, 788,
    789, 790, 792, 794, 804, 817, 818, 4402, 5441, 6394, 7321, 92465 }) do
    VerifyFive(id, "Quest with custom sayings")
end
for _, kind in ipairs({ "item", "monster", "killcredit", "player", "object", "event", "spell", "unknown" }) do
    VerifyFive(100001, "Quest with objectives", { type = kind, text = "2/2 Test target" })
end
VerifyFive(100002, "Quest without objectives")
VerifyFive(100003, "Quest with restricted objectives", { type = "item", text = restricted })

randomIndex, playerGUID = 1, "Test-0001"
local firstCharacter = Roll(5441, "Lazy Peons")
playerGUID = "Test-0002"
assert(Roll(5441, "Lazy Peons") ~= firstCharacter, "Different characters can vary even with the same roll")
playerGUID = restricted
assert(Roll(5441, "Lazy Peons") == "Lazy Peons. The peons are awake. Productivity is still on cooldown.")

inside, randomIndex, playerGUID = false, 2, nil
active[5441], ready[5441] = { title = "Lazy Peons" }, true
Fire("QUEST_ACCEPTED", 5441)
Flush()
local preview = "Lazy Peons. Everyone's up. The nap schedule has been moved to an undisclosed location."
ExpectPreview(preview)
assert(#sent == 0 and voice.PendingCount() == 1, "Preview funny lines locally")
local rolls = randomCalls
randomIndex = 3
UserAction(voice.SayNext)
Expect(preview)
assert(randomCalls == rolls and #notices == 0, "Post the previewed line without another roll")

print("Verified local Say previews, exact posting and drafting, and at least five randomized completion lines")
