local addon, active, ready = {}, {}, {}
local handler, events, timers, sent, drafts = nil, {}, {}, {}, {}
local notices = {}
local inside, locked, userAction = false, false, false
local attempts, rejectSend, activeEdit = 0, false, nil
local restricted = {}
issecretvalue = function(value) return value == restricted end
IsInInstance = function() return inside end
local database, loadCount, installed, inCombat = nil, 0, true, false
local catalogues = {
    [5441] = {
        "The first peon woke up before I said good morning.",
        "The second peon thought I came to borrow his axe.",
        "The third peon asked if the club was coming back tomorrow.",
        "The fourth peon had already finished his nap when I found him.",
        "The fifth peon took his pillow back to work with him.",
    },
    [94487] = {
        "The first heirloom was wrapped in a clean cloth.",
        "The second heirloom came with a very old label.",
        "The third heirloom took up half the bag.",
        "The fourth heirloom belonged to someone with my initials.",
        "The fifth heirloom was heavier than I expected.",
    },
    [93317] = {
        "The first crab claw went straight into the stew.",
        "The second crab claw would barely fit in the pot.",
        "The third crab claw needed a bigger spoon.",
        "The fourth crab claw came with a recipe.",
        "The fifth crab claw was still holding a pebble.",
    },
}
_G.GetLocale = function() return "deDE" end
InCombatLockdown = function() return inCombat end
_G.C_AddOns = {
    IsAddOnLoaded = function(name)
        assert(name == "LoreAndDisorder")
        return database ~= nil, database ~= nil
    end,
    LoadAddOn = function(name)
        assert(name == "LoreAndDisorder" and not inCombat and not database)
        loadCount = loadCount + 1
        if not installed then return nil, "DISABLED" end
        database = { apiVersion = 1, GetSayings = function(client, locale, id)
            local sayings = client == "Forever" and locale == "enUS" and catalogues[id]
            if sayings then return { unpack(sayings) } end
        end }
        return true
    end,
    GetAddOnLocalTable = function(name)
        assert(name == "LoreAndDisorder" and database)
        return database
    end,
}
local panel, playerLeft
local rootWidth, rootHeight = 1000, 700
local widget = {}
for _, method in ipairs({ "EnableMouse", "SetMovable", "RegisterForDrag", "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor",
    "SetClampedToScreen", "SetFrameStrata", "SetJustifyH", "SetSpacing", "SetShadowColor",
    "SetResizable", "SetResizeBounds", "SetNormalTexture", "SetPushedTexture",
    "SetTextColor", "SetWordWrap", "RegisterForClicks", "SetScrollChild" }) do widget[method] = function() end end
function widget:SetScript(key, callback) self[key] = callback end
function widget:SetPoint(...)
    self.point = {...}
    self.points = self.points or {}
    self.points[self.point[1]] = self.point
end
function widget:ClearAllPoints() self.point, self.points = nil, nil end
function widget:SetSize(w,h) self.width,self.height = w,h end
function widget:SetWidth(w) self.width = w end
function widget:SetHeight(h) self.height = h end
function widget:GetWidth() return self.width end
function widget:GetHeight() return self.height end
function widget:GetSize() return self.width,self.height end
function widget:SetText(text) self.value = text end
function widget:GetStringHeight() return math.ceil(#self.value * 6 / self.width) * 14 end
function widget.CreateFontString() return setmetatable({}, {__index=widget}) end
function widget:CreateTexture()
    self.texture = setmetatable({}, {__index=widget})
    return self.texture
end
function widget:SetAtlas(atlas) self.atlas = atlas end
function widget:SetHighlightTexture(path, blend) self.highlight = {path, blend} end
function widget:Show() self.visible = true end
function widget:Hide() self.visible = false end
function widget:IsShown() return self.visible == true end
function widget:IsMouseOver() return self.mouseOver == true end
function widget:SetAlpha(alpha) self.alpha = alpha end
function widget:GetAlpha() return self.alpha or 1 end
function widget:StartMoving() self.moving = true end
function widget:StopMovingOrSizing() self.moving = false end
function widget:SetUserPlaced(value) self.placed = value end
function widget.GetEffectiveScale() return 1 end
function widget.GetLeft() return 180 end
function widget.GetTop() return 640 end
function widget:SetVerticalScroll(offset) self.offset = offset end

UIParent = {
    GetSize=function() return rootWidth,rootHeight end, GetWidth=function() return rootWidth end,
    GetHeight=function() return rootHeight end, GetEffectiveScale=function() return 1 end,
    GetLeft=function() return 0 end, GetBottom=function() return 0 end, GetTop=function() return rootHeight end,
}
_G.C_Texture = {GetAtlasInfo=function(atlas) if atlas == "QuestBG-Parchment" then return {} end end}
playerLeft = 120
_G.PlayerFrame = {
    GetRect=function() return playerLeft,420,175,47 end, GetEffectiveScale=function() return 1 end,
    IsVisible=function() return true end,
    SetPoint=function() error("Leave the native player frame alone") end,
}
CreateFrame = function(kind, name, parent)
    if parent then
        assert(parent ~= _G.PlayerFrame, "The chooser should own its frame")
        local control = setmetatable({parent=parent}, {__index=widget})
        if name == "QuestLoomSayPicker" then panel = control end
        return control
    end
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
    GetQuestObjectives = function() error("Funny mode uses written sayings by quest ID") end,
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
    math = setmetatable({ random = function() error("Funny mode uses explicit choices") end }, { __index = math }),
}, { __index = _G })
assert(loadfile("WindowMover.lua"))("QuestLoom", addon)
addon.WindowMover.Init({})
assert(loadfile("QuestSayPicker.lua"))("QuestLoom", addon)
local loadVoice = assert(loadfile("QuestCompletionVoice.lua"))
setfenv(loadVoice, voiceEnv)
loadVoice("QuestLoom", addon)
local voice, saved = addon.QuestCompletionVoice, {}
voice.Init(saved)
voice.SaySample()
assert(voice.GetMode() == "off" and not handler and not panel and attempts == 0,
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
assert(loadCount == 0, "Off and Standard leave the catalogue unloaded")
inside = true
voice.SetMode("funny")
assert(loadCount == 1 and database.apiVersion == 1)
ready[5441] = true
Fire("QUEST_LOG_UPDATE")
Flush()
assert(panel.visible and panel.title.value=="Lazy Peons" and #panel.entry.choices==5)
assert(#sounds==3, "Sound and Funny mode can run together")
voice.ToggleSound()
assert(panel.visible and voice.PendingCount()==1)
assert(panel.texture.atlas=="QuestBG-Parchment" and panel.skip.point[1]=="BOTTOMRIGHT" and panel.skip.value=="Skip")
assert(panel.rows[1].highlight[1]=="Interface\\QuestFrame\\UI-QuestTitleHighlight" and panel.rows[1].highlight[2]=="ADD")
assert(voice.HasChoices() and #sent==0 and attempts==1 and #notices==0)
assert(panel.point[2]==UIParent and panel.point[4]==305, "Display beside the player frame")
local picker = addon.QuestSayPicker
assert(picker.GetFadeDelay()==15)
panel:OnUpdate(15.25)
assert(panel.visible and panel:GetAlpha()==.5, "Fade gradually once the idle delay expires")
panel.mouseOver = true
panel:OnUpdate(90)
assert(panel.visible and panel:GetAlpha()==1, "Hover restores full opacity and keeps the picker open")
panel.mouseOver = nil
panel:OnUpdate(14.75)
assert(panel:GetAlpha()==1, "Leaving the picker gets the full delay")
active[94487], ready[94487] = { title = "Unwanted and Unworthy" }, true
Fire("QUEST_ACCEPTED", 94487)
Flush()
assert(panel.visible and panel.title.value=="Lazy Peons" and panel.hint.value:find("1 waiting",1,true))
panel.scroll:SetVerticalScroll(12)
panel:OnUpdate(.75)
assert(not panel.visible and voice.PendingCount()==2 and #sent==0, "A queued completion does not restart the timer")
UserAction(voice.SayNext)
assert(panel.visible and panel:GetAlpha()==1 and #sent==0 and panel.scroll.offset==12,
    "/ql say reopens the choices without sending or resetting scroll")
picker.SetFadeDelay(5)
panel:OnUpdate(5.25)
assert(saved.sayPickerFadeDelay==5 and panel:GetAlpha()==.5)
UserAction(voice.SayNext)
assert(panel.visible and panel:GetAlpha()==1, "A manual reopen during the fade refreshes the timer")
picker.SetFadeDelay(0)
panel:OnUpdate(90)
assert(panel.visible and panel:GetAlpha()==1, "Never keeps the picker open")
picker.SetFadeDelay(15)
playerLeft = 805
panel:OnUpdate(.2)
assert(panel.point[4]==427, "Move to the left when the player frame is near the right edge")
panel.dragHeader:OnDragStart()
panel:OnUpdate(20)
assert(panel.moving and panel.visible and panel:GetAlpha()==1, "Keep the chooser visible during a drag")
panel.dragHeader:OnDragStop()
playerLeft = 120
panel:OnUpdate(.2)
assert(panel.point[4]==180 and panel.point[5]==-60, "Portrait movement leaves the detached chooser alone")
addon.WindowMover.ResetPositions()
Flush()
assert(panel.point[4]==305 and not panel.moving, "Reset restores the portrait anchor")
local function Click(choice)
    UserAction(function() panel.rows[choice]:OnClick() end)
end
Click(2)
Expect("Lazy Peons. " .. catalogues[5441][2])
assert(panel.title.value=="Unwanted and Unworthy" and #panel.entry.choices==5 and panel.scroll.offset==0)
assert(panel.rows[3].text.value==catalogues[94487][3])
Click(3)
Expect("Unwanted and Unworthy. " .. catalogues[94487][3])
assert(not panel.visible and voice.PendingCount()==0)

do
    local previousAttempts = attempts
    active[7], ready[7] = { title = "An Unwritten Quest" }, true
    Fire("QUEST_ACCEPTED", 7)
    Flush()
    assert(voice.PendingCount()==1 and not panel.visible and attempts==previousAttempts,
        "An uncatalogued quest queues a plain announcement for manual Say, even indoors")
    ExpectPreview("An Unwritten Quest is ready to turn in.")
    UserAction(voice.SayNext)
    Expect("An Unwritten Quest is ready to turn in.")
end

local longTitle = string.rep("é", 60)
active[93317], ready[93317] = { title = longTitle }, true
Fire("QUEST_ACCEPTED", 93317)
Flush()
Click(2)
Expect(string.rep("é", 48) .. "... " .. catalogues[93317][2])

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
rootWidth, rootHeight = 270, 340
UserAction(voice.SaySample)
assert(panel.visible and panel.title.value=="Lazy Peons" and voice.PendingCount()==0 and #sent==0)
local listHeight = panel:GetHeight() + panel.scroll.points.TOPLEFT[3] - panel.scroll.points.BOTTOMRIGHT[3]
assert(panel.skip.value=="Close" and panel:GetWidth()==250 and panel:GetHeight() < rootHeight)
assert(listHeight > 0 and listHeight < panel.content:GetHeight(), "Wrapped sayings scroll within the parchment")
Click(1)
Expect("Lazy Peons. " .. catalogues[5441][1])
rootWidth, rootHeight = 1000, 700
UserAction(voice.SaySample)
panel:OnUpdate(16)
assert(not panel.visible and voice.PendingCount()==0 and #sent==0, "The sample fades without posting")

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
voice.SetMode("funny")

local function VerifyChoices(id, sayings, seen)
    local title = "Testing Quest " .. id
    active[id], ready[id] = { title = title }, true
    Fire("QUEST_ACCEPTED", id)
    Flush()
    assert(panel.visible and panel.entry.title==title and #panel.entry.choices==5 and #sent==0)
    for index, choice in ipairs(panel.entry.choices) do
        assert(choice.text==sayings[index] and choice.text==panel.rows[index].text.value)
        assert(choice.line==title .. ". " .. choice.text and not seen[choice.text])
        assert(not choice.text:find("%%s") and #choice.line<=250)
        seen[choice.text] = true
    end
    UserAction(function() panel.skip:OnClick() end)
    assert(voice.PendingCount()==0 and not panel.visible and #sent==0)
    active[id], ready[id] = nil, nil
    Fire("QUEST_REMOVED", id)
    Flush()
end

local seen = {}
for id, sayings in pairs(catalogues) do
    assert(#sayings==5)
    VerifyChoices(id, sayings, seen)
end

active[100001], ready[100001] = { title = restricted }, true
Fire("QUEST_ACCEPTED", 100001)
Flush()
assert(not panel.visible and voice.PendingCount()==1)
ExpectPreview("Quest is ready to turn in.")
UserAction(voice.SayNext)
Expect("Quest is ready to turn in.")

inside, locked = false, true
active[5441], ready[5441] = { title = "Lazy Peons" }, false
Fire("QUEST_ACCEPTED", 5441)
active[5441] = nil
Fire("QUEST_REMOVED", 5441)
Fire("QUEST_TURNED_IN", 5441)
Flush()
assert(panel.visible and voice.PendingCount()==1, "A turn-in between log scans still opens the chooser")
local chosen = panel.entry.choices[5].line
activeEdit = { GetText=function() return "Existing message" end }
Click(5)
Flush()
assert(voice.PendingCount()==1 and panel.visible and #drafts==1 and #sent==0)
activeEdit = nil
Click(5)
Flush()
assert(#drafts==2 and drafts[2]=="/say " .. chosen and voice.PendingCount()==0 and not panel.visible)
voice.SetMode("off")
assert(not next(events) and not panel.visible)

-- An unavailable or incompatible pack leaves manual completion Say usable.
database, installed, locked = nil, false, false
notices = {}
voice.SetMode("funny")
UserAction(voice.SaySample)
assert(not panel.visible and #notices == 1 and notices[1]:find("Lore & Disorder", 1, true))
notices = {}
active[94487], ready[94487] = { title = "Unwanted and Unworthy" }, true
Fire("QUEST_ACCEPTED", 94487)
Flush()
assert(not panel.visible and voice.PendingCount() == 1)
ExpectPreview("Unwanted and Unworthy is ready to turn in.")
UserAction(voice.SayNext)
Expect("Unwanted and Unworthy is ready to turn in.")

local failedLoads = loadCount
installed, inCombat = true, true
UserAction(voice.SaySample)
assert(loadCount == failedLoads and not panel.visible)
notices = {}
inCombat = false
Fire("PLAYER_ENTERING_WORLD")
Flush()
assert(loadCount == failedLoads + 1)
UserAction(voice.SaySample)
assert(panel.visible and #panel.entry.choices == 5 and loadCount == failedLoads + 1)
UserAction(function() panel.skip:OnClick() end)

database.apiVersion = 2
UserAction(voice.SaySample)
assert(not panel.visible and #notices == 1 and notices[1]:find("Lore & Disorder", 1, true))

-- The optional companion finishes loading after the main addon.
voice.SetMode("off")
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
print("Verified Lore & Disorder loads on demand, displays five lines, and falls back to manual Say")
