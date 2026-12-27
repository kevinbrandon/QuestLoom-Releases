local _, addon = ...
local Dialogs = {}
addon.QuestDialogs = Dialogs

local steps = {
    QUEST_DETAIL = { option = "autoAcceptQuests", button = "QuestFrameAcceptButton" },
    QUEST_PROGRESS = { option = "autoTurnInQuests", button = "QuestFrameCompleteButton" },
    QUEST_COMPLETE = { option = "autoTurnInQuests", button = "QuestFrameCompleteQuestButton" },
}

local pending
local function Paused()
    return InCombatLockdown() or (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
end

function Dialogs.OnEvent(event, options)
    pending = nil
    local step = steps[event]
    if not step or not options[step.option] or Paused() then return end
    local id = GetQuestID()
    if (issecretvalue and issecretvalue(id)) or type(id) ~= "number" or id <= 0 then return end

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
