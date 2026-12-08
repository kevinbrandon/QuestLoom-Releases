local addon = {}
assert(loadfile("QuestGold.lua"))("QuestLoom", addon)
assert(loadfile("Router.lua"))("QuestLoom", addon)
local gold, router = addon.QuestGold, addon.Router

local ready, requests, cash, now = false, 0, 350, 0
GetTime = function() return now end
local prices = { [2] = 25, [3] = 100, [4] = 0 }
C_QuestLog = {
    HaveQuestRewardData = function(id) assert(id == 17); return ready end,
    RequestLoadQuestByID = function(id) assert(id == 17); requests = requests + 1 end,
    GetRequiredMoney = function(id) assert(id == 17); return 50 end,
    GetQuestObjectives = function() return {{ type = "item", numFulfilled = 2, numRequired = 4 }} end,
}
_G.GetQuestLogRewardMoney = function(id) assert(id == 17); return cash end
_G.GetNumQuestLogRewards = function(id) assert(id == 17); return 2 end
_G.GetNumQuestLogChoices = function(id) assert(id == 17); return 2 end
_G.GetQuestLogRewardInfo = function(index, id)
    assert(id == 17)
    return "fixed", nil, 3, nil, true, index
end
_G.GetQuestLogChoiceInfo = function(index, id)
    assert(id == 17)
    return "choice", nil, index == 1 and 5 or 1, nil, false, index + 1
end
C_Item = { GetItemInfo = function(id)
    if prices[id] ~= nil then return "item", nil, nil, nil, nil, nil, nil, nil, nil, nil, prices[id] end
end }
assert(gold.Reward(17) == nil and gold.Reward(17) == nil and requests == 1)
local preloads = 0
_G.C_TaskQuest = {RequestPreloadRewardData = function(id) assert(id == 17); preloads = preloads + 1 end}
now = 31
assert(gold.Reward(17) == nil and preloads == 1 and requests == 1)
ready = true
local value, partial = gold.Reward(17)
assert(value == 500 and partial, "Only the best choice counts, and missing prices leave a lower bound")

local origin, target = {}, { kind = "objective", xpTurnIn = {} }
router.SetTravelContext({ TravelSeconds = function(_, from, to)
    if from == origin and to == target then return 30, "Flight path", 15 end
    assert(from == target and to == target.xpTurnIn)
    return 60, "Flight path", 35
end })
local estimate = router.EstimateGold(17, origin, target)
assert(estimate.partial and estimate.copper == 450 and not target.goldReward)
prices[1] = 20
estimate = router.EstimateGold(17, origin, target)
assert(estimate.copper == 510 and estimate.fare == 50 and target.goldReward == 560)
assert(estimate.seconds == 180 and estimate.rate == 10200)
assert(router.EstimateLabel(estimate) == "5s 10c · ~3.0 min · ~1g 2s/hr")
assert(router.StopReason({estimate=estimate}, "gold") == "Estimated 1g 2s/hr")
target.kind = "turnIn"
estimate = router.EstimateGold(17, origin, target)
assert(estimate.seconds == 45 and estimate.copper == 545)
assert(router.EstimateGold(17).rate == nil, "Quests without a timed location have no hourly rate")
_G.GetNumQuestLogChoices = function() return 0 end
_G.GetNumQuestLogRewards = function() return 1 end
_G.GetQuestLogRewardInfo = function() return "unsellable", nil, 1, nil, true, 4 end
cash = 50
value, partial = gold.Reward(17)
assert(value == 0 and not partial, "A loaded zero vendor price and a break-even quest are real values")
cash = -50
assert(gold.Reward(17) == -50, "A signed cost is deducted only once")
local ordered = {}
for i, rate in ipairs({false, -8000, 0, 1500}) do
    ordered[i] = {id=i, logIndex=i, estimate={rate=rate or nil}}
end
table.sort(ordered, function(a, b) return router.QuestLess(a, b, "gold") end)
for i = 1, 4 do assert(ordered[i].id == 5 - i) end
print("Verified reward stacks, best single choice, price loading, net fares, time, and gold ranking")
