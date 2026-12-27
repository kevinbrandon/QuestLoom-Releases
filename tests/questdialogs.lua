local addon, tasks, settings = {}, {}, {}
assert(loadfile("QuestDialogs.lua"))("QuestLoom", addon)
local quest, shift, combat, ready, choices, cost = 13, false, false, true, 0, 0
function _G.IsShiftKeyDown() return shift end
function InCombatLockdown() return combat end
function GetQuestID() return quest end
function _G.GetNumQuestChoices() return choices end
function _G.GetQuestMoneyToGet() return cost end
function _G.IsQuestCompletable() return ready end
C_Timer = {After=function(_, f) tasks[#tasks+1] = f end}
local function button()
    return {count=0, visible=true, enabled=true, IsVisible=function(self) return self.visible end,
        IsEnabled=function(self) return self.enabled end, Click=function(self) self.count=self.count+1 end}
end
QuestFrameAcceptButton, QuestFrameCompleteButton, QuestFrameCompleteQuestButton = button(), button(), button()
local accept, advance, reward = QuestFrameAcceptButton, QuestFrameCompleteButton, QuestFrameCompleteQuestButton
local function event(name) addon.QuestDialogs.OnEvent(name, settings) end
local function run()
    local batch = tasks
    tasks = {}
    for _, task in ipairs(batch) do task() end
end
event("QUEST_DETAIL")
event("QUEST_PROGRESS")
event("QUEST_COMPLETE")
assert(#tasks == 0)
settings.autoAcceptQuests = true
event("QUEST_DETAIL")
event("QUEST_DETAIL")
run()
assert(accept.count == 1)
_G.QuestFrameDetailPanel = {fading=true}
accept.enabled = false
event("QUEST_DETAIL")
run()
assert(accept.count == 1 and #tasks == 1)
_G.QuestFrameDetailPanel.fading, accept.enabled = nil, true
run()
assert(accept.count == 2)
event("QUEST_DETAIL")
quest = 14
run()
event("QUEST_DETAIL")
event("QUEST_FINISHED")
run()
event("QUEST_DETAIL")
shift = true
run()
event("QUEST_DETAIL")
shift = false
run()
assert(accept.count == 2)
settings.autoAcceptQuests, settings.autoTurnInQuests = false, true
event("QUEST_DETAIL")
run()
assert(accept.count == 2)
ready = false
event("QUEST_PROGRESS")
run()
assert(advance.count == 0)
ready = true
event("QUEST_PROGRESS")
run()
assert(advance.count == 1)
for _, n in ipairs({0,1,2,4}) do
    choices = n
    event("QUEST_COMPLETE")
    run()
end
assert(reward.count == 2)
cost, choices = 10, 0
event("QUEST_COMPLETE")
run()
cost, reward.enabled = 0, false
event("QUEST_COMPLETE")
run()
reward.enabled, reward.visible = true, false
event("QUEST_COMPLETE")
run()
reward.visible, combat = true, true
event("QUEST_COMPLETE")
run()
assert(reward.count == 2)
print("Verified opt-in quest dialogs, completion gates, manual choices, payments and stale pages")
