local _, addon = ...
local Dialogs = {}
addon.QuestDialogs = Dialogs

local steps = {
    QUEST_DETAIL = { option = "autoAcceptQuests", button = "QuestFrameAcceptButton" },
    QUEST_PROGRESS = { option = "autoTurnInQuests", button = "QuestFrameCompleteButton" },
    QUEST_COMPLETE = { option = "autoTurnInQuests", button = "QuestFrameCompleteQuestButton" },
}

local pending, offer, detail, greeting
local GREETING_SECONDS = 2.5
local lastQuest, status, lastEvent

function Dialogs.Report(options)
    local lines = {
        "QuestLoom · Quest narration",
        "Offer narration " .. (options.narrateQuestOffers and "on" or "off")
            .. " · Proximity " .. (options.autoNarrateQuests and "on" or "off"),
        "Voice pack " .. (addon.SocialReactions.VoicePack() and "loaded" or "unavailable"),
        "Last event · " .. (lastEvent or "None"),
        "Last offer · " .. (lastQuest or "No quest ID") .. " · " .. (status or "No detail page since reload"),
    }
    local sounds = addon.QuestOfferSounds
    lines[#lines + 1] = "Farewells · " .. (sounds and sounds.Report and sounds.Report() or "Sound module unavailable")
    local get = _G.C_CVar and _G.C_CVar.GetCVar or _G.GetCVar
    if get then
        for _, key in ipairs({"Sound_EnableAllSound", "Sound_EnableDialog", "Sound_DialogVolume", "Sound_MasterVolume"}) do
            local ok, value = pcall(get, key)
            if ok and not (issecretvalue and issecretvalue(value)) and value then
                lines[#lines + 1] = key .. " = " .. tostring(value)
            end
        end
    end
    return table.concat(lines, "\n")
end

function Dialogs.WaitingForGreeting()
    return offer ~= nil
end

local function Giver()
    local giver = UnitGUID("npc")
    if not (issecretvalue and issecretvalue(giver)) then return giver end
end

local function CloseDetail()
    detail = nil
    if addon.QuestOfferSounds then addon.QuestOfferSounds.Finish() end
end

local function SelectOffer(id, options)
    local giver = Giver() or (greeting and greeting.giver)
    if detail and detail.id == id and detail.giver == giver then return end
    -- Only the latest detail page can start playback, even if the previous
    -- quest was accepted during the greeting. Never read the quest list.
    offer = nil
    if detail then CloseDetail() end
    lastQuest = id
    if not giver and not greeting then status = "No NPC identified" return end
    if not addon.SocialReactions.NarrationPack(id) then status = "Voice pack or recording unavailable" return end
    status = "Waiting for greeting"
    if addon.QuestOfferSounds then addon.QuestOfferSounds.Begin(giver) end
    local request = {id=id, giver=giver}
    detail, offer = request, request
    local delay = GREETING_SECONDS
    if greeting and greeting.giver == giver then delay = math.max(0, greeting.untilTime - GetTime()) end
    C_Timer.After(delay, function()
        if offer ~= request then return end
        offer = nil
        if not options.narrateQuestOffers then status = "Disabled during greeting" return end
        if detail ~= request then
            -- Accepting (including auto-accept) also closes the detail page.
            local accepted = C_QuestLog.IsOnQuest(id)
            if (issecretvalue and issecretvalue(accepted)) or not accepted then status = "Closed without accepting" return end
        else
            local current = GetQuestID()
            if (issecretvalue and issecretvalue(current)) or current ~= id then status = "Quest page changed" return end
        end
        status = addon.SocialReactions.NarrateOffer(id)
    end)
end

function Dialogs.LeavingWorld()
    pending, offer, detail, greeting = nil, nil, nil, nil
    if addon.QuestOfferSounds then addon.QuestOfferSounds.Restore() end
end

local function Paused()
    return InCombatLockdown() or (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
end

function Dialogs.OnEvent(event, options)
    pending, lastEvent = nil, event
    if event ~= "GOSSIP_OPTIONS_REFRESHED" and event ~= "QUEST_DETAIL" then
        if detail then CloseDetail() end
        greeting = nil
        if options.narrateQuestOffers and (event == "QUEST_GREETING" or event == "GOSSIP_SHOW") then
            greeting = {giver=Giver(), untilTime=GetTime() + GREETING_SECONDS}
        end
    end
    local step = steps[event]
    local narrate = event == "QUEST_DETAIL" and options.narrateQuestOffers
    if not step or not (narrate or options[step.option]) then return end
    local id = GetQuestID and GetQuestID()
    if (issecretvalue and issecretvalue(id)) or type(id) ~= "number" or id <= 0 then
        if narrate then
            offer, lastQuest, status = nil, nil, "Quest ID unavailable"
            if detail then CloseDetail() end
        end
        return
    end

    if narrate then SelectOffer(id, options) end
    if not options[step.option] or Paused() then return end

    -- Let Blizzard and other observers finish handling the page. Use the
    -- native button so confirmations and auto-accepted offers work as usual.
    local request = {}
    pending = request
    local function Advance()
        if pending ~= request or not options[step.option] or Paused() then return end
        pending = nil
        local current, button = GetQuestID(), _G[step.button]
        if (issecretvalue and issecretvalue(current)) or current ~= id
            or not button or not button:IsVisible() then return end
        if not button:IsEnabled() then
            -- Even instant quest text can finish fading one frame later.
            if event == "QUEST_DETAIL" and _G.QuestFrameDetailPanel and _G.QuestFrameDetailPanel.fading then
                pending = request
                C_Timer.After(.1, Advance)
            end
            return
        end
        if event == "QUEST_PROGRESS" and not _G.IsQuestCompletable() then return end
        if event == "QUEST_COMPLETE" then
            local choices = _G.GetNumQuestChoices()
            if (issecretvalue and issecretvalue(choices)) or (choices ~= 0 and choices ~= 1) then return end
        end
        if event ~= "QUEST_DETAIL" and _G.GetQuestMoneyToGet() > 0 then return end
        button:Click()
    end
    C_Timer.After(0, Advance)
end
