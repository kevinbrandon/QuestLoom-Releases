local _, addon = ...
local Gold = {}
addon.QuestGold = Gold

local nextRequest = {}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    if Readable(value) and type(value) == "number" and math.abs(value) < math.huge then return value end
end

local function ItemRewards(id, countItems, getReward, choice)
    local count = countItems and Number(countItems(id))
    if not count then return 0, true end
    local getItem = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
    local total, partial = 0, false
    for i = 1, count do
        local quantity, itemID
        if getReward then
            local _, _, stackSize, _, _, item = getReward(i, id)
            quantity, itemID = Number(stackSize), Number(item)
        end
        -- GetItemInfo requests uncached records. Leave those prices open for the next pass.
        local price = itemID and itemID > 0 and getItem and Number(select(11, getItem(itemID)))
        if price and price >= 0 and quantity and quantity > 0 then
            local value = quantity * price
            total = choice and math.max(total, value) or total + value
        else
            partial = true
        end
    end
    return total, partial
end

function Gold.RewardsReady(id)
    local hasRewards = C_QuestLog.HaveQuestRewardData or HaveQuestRewardData
    local hasData = hasRewards or C_QuestLog.HaveQuestData or HaveQuestData
    local ready = hasData and hasData(id)
    if hasData and (not Readable(ready) or ready ~= true) then
        local now = GetTime()
        local request = hasRewards and _G.C_TaskQuest and _G.C_TaskQuest.RequestPreloadRewardData
            or C_QuestLog.RequestLoadQuestByID
        if request and now >= (nextRequest[id] or 0) then
            nextRequest[id] = now + 30
            request(id)
        end
        return false
    end
    nextRequest[id] = nil
    return true
end

function Gold.Reward(id)
    if not Gold.RewardsReady(id) then return nil end
    local hasData = C_QuestLog.HaveQuestRewardData or HaveQuestRewardData or C_QuestLog.HaveQuestData or HaveQuestData
    local getMoney = C_QuestLog.GetQuestLogRewardMoney or _G.GetQuestLogRewardMoney
    local cash = getMoney and Number(getMoney(id))
    local getCost = C_QuestLog.GetRequiredMoney
    local cost = getCost and Number(getCost(id))
    if not cash or (getCost and not cost) then return nil end
    local fixed, fixedPending = ItemRewards(id, _G.GetNumQuestLogRewards, _G.GetQuestLogRewardInfo, false)
    local best, choicePending = ItemRewards(id, _G.GetNumQuestLogChoices, _G.GetQuestLogChoiceInfo, true)
    if not hasData and cash == 0 and fixed + best == 0 and (cost or 0) == 0 then return nil end
    return math.max(0, cash) - math.max(cost or 0, -cash) + fixed + best, fixedPending or choicePending
end

function Gold.Coins(copper)
    local value = math.floor(math.abs(copper) + 0.5)
    local gold, silver, coins = math.floor(value / 10000), math.floor(value / 100) % 100, value % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if coins > 0 or value == 0 then parts[#parts + 1] = coins .. "c" end
    return (copper < 0 and value > 0 and "-" or "") .. table.concat(parts, " ")
end

function Gold.CoinIcons(amount)
    local api = _G.C_CurrencyInfo
    local format = _G.GetCoinTextureString or (api and api.GetCoinTextureString)
    if format then
        local ok, value = pcall(format, amount, 12)
        if ok and Readable(value) and type(value) == "string" and value ~= "" then return value end
    end
    -- Keep the same artwork if the client formatter rejects a large total.
    local parts = {}
    local function Add(count, kind)
        parts[#parts + 1] = count .. "|TInterface\\MoneyFrame\\UI-" .. kind .. "Icon:12:12:2:0|t"
    end
    if amount >= 10000 then Add(math.floor(amount / 10000), "Gold") end
    if amount % 10000 >= 100 then Add(math.floor(amount / 100) % 100, "Silver") end
    if amount % 100 > 0 or amount == 0 then Add(amount % 100, "Copper") end
    return table.concat(parts, " ")
end
