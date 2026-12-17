local _, addon = ...
local Gear = {}
addon.GearPlanner = Gear

Gear.slots = {
    {1,"Head"}, {2,"Neck"}, {3,"Shoulders"}, {5,"Chest"}, {6,"Waist"}, {7,"Legs"}, {8,"Feet"},
    {9,"Wrists"}, {10,"Hands"}, {11,"Ring 1"}, {12,"Ring 2"}, {13,"Trinket 1"}, {14,"Trinket 2"},
    {15,"Back"}, {16,"Main hand"}, {17,"Off hand"}, {18,"Ranged"},
}
Gear.metrics = { "Item level", "Strength", "Agility", "Intellect", "Stamina", "Spirit" }
local positions = {
    HEAD={1}, NECK={2}, SHOULDER={3}, CHEST={5}, ROBE={5}, WAIST={6}, LEGS={7}, FEET={8}, WRIST={9},
    HAND={10}, FINGER={11,12}, TRINKET={13,14}, CLOAK={15}, WEAPON={16}, WEAPONMAINHAND={16},
    ["2HWEAPON"]={16}, SHIELD={17}, HOLDABLE={17}, WEAPONOFFHAND={17}, RANGED={18}, RANGEDRIGHT={18},
    THROWN={18}, RELIC={18},
}
Gear.ItemPositions = positions
local kinds = { reward=1, choice=2, possible=3, drop=4 }

local function Clear(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

local function Item(id, ref, metric)
    local name, link, quality, level, required, _, _, _, loc, icon, sellPrice, _, _, bind, _, setID = C_Item.GetItemInfo(ref)
    if type(Clear(name)) ~= "string" or type(Clear(loc)) ~= "string" then return end
    link = type(ref) == "string" and ref or Clear(link)
    local score, stats = Clear(level), nil
    if metric ~= "Item level" then
        stats = link and C_Item.GetItemStats and Clear(C_Item.GetItemStats(link))
        score = stats and (Clear(stats["ITEM_MOD_" .. metric:upper() .. "_SHORT"]) or 0)
    end
    setID = Clear(setID)
    local item = {id=id, name=name, link=link, stats=stats, score=score, required=Clear(required),
        loc=loc:match("^INVTYPE_(.+)$"), bind=Clear(bind), vendorPrice=Clear(sellPrice),
        quality=Clear(quality), icon=Clear(icon),
        setID=type(setID) == "number" and setID > 0 and setID or nil}
    if C_Item.GetItemUniquenessByID then
        local unique, _, count, category = C_Item.GetItemUniquenessByID(ref)
        item.category, item.limit = Clear(category), Clear(count)
        item.unique = Clear(unique)
    end
    return item
end
Gear.ReadItem = Item

local function Auction(item, house, money)
    if not house or (item.bind ~= 0 and item.bind ~= 2 and item.bind ~= 3) then return end
    local price = _G.AuctionDB:LastPrice(item.id, house)
    if not price or type(price[2]) ~= "number" or price[2] <= 0 or type(price[1]) ~= "number" then return end
    local age = GetServerTime() - price[1]
    if age < 0 then return end
    return { cost=price[2], hours=math.floor(age / 3600), affordable=money and price[2] <= money }
end

local function NativeItems(id, countItems, getItem, kind, add)
    local count = countItems and Clear(countItems(id))
    if not count or not getItem then return false end
    local complete = true
    for i = 1, count do
        local _, _, _, _, usable, itemID = getItem(i, id)
        if type(Clear(itemID)) ~= "number" or itemID <= 0 then
            complete = false
        elseif Clear(usable) ~= false then
            add(itemID, kind)
        end
    end
    return complete
end

function Gear.VisitNativeQuestRewards(id, add)
    if not addon.QuestGold.RewardsReady(id) then return false end
    local fixed = NativeItems(id, _G.GetNumQuestLogRewards, _G.GetQuestLogRewardInfo, "reward", add)
    local choices = NativeItems(id, _G.GetNumQuestLogChoices, _G.GetQuestLogChoiceInfo, "choice", add)
    return fixed and choices
end

local function Sources(quests, level)
    local byItem = {}
    for _, quest in ipairs(quests) do
        local verifiedRewards
        local function Add(id, kind, mob)
            if kind == "possible" and verifiedRewards then return end
            local list = byItem[id] or {}
            byItem[id] = list
            list[#list + 1] = { quest=quest, kind=kind, mob=mob }
        end
        if quest.active then verifiedRewards = Gear.VisitNativeQuestRewards(quest.id, Add) end
        addon.QuestieLocations.VisitQuestGear(quest.id, quest.active, level, Add)
    end
    for _, list in pairs(byItem) do
        table.sort(list, function(a, b)
            if kinds[a.kind] ~= kinds[b.kind] then return kinds[a.kind] < kinds[b.kind] end
            local ar, br = a.quest.order or math.huge, b.quest.order or math.huge
            if ar ~= br then return ar < br end
            if a.quest.id ~= b.quest.id then return a.quest.id < b.quest.id end
            return (a.mob or "") < (b.mob or "")
        end)
    end
    return byItem
end

local function Equipped(metric, pending)
    local slots = {}
    for _, entry in ipairs(Gear.slots) do
        local slot = entry[1]
        local raw = GetInventoryItemID("player", slot)
        local id = Clear(raw)
        if type(id) == "number" then
            local link = _G.GetInventoryItemLink and Clear(_G.GetInventoryItemLink("player", slot))
            slots[slot] = Item(id, link or id, metric)
            if not slots[slot] then pending[id] = true end
        end
        if (id or (issecretvalue and issecretvalue(raw))) and not slots[slot] then slots[slot] = {id=id, name="Equipment data pending"} end
    end
    return slots
end

local function SetCounts(items)
    local counts = {}
    for _, item in pairs(items) do
        local id = item.setID
        if id then counts[id] = (counts[id] or 0) + 1 end
    end
    return counts
end

local function WornSets(equipped)
    local sets = SetCounts(equipped)
    for id, count in pairs(sets) do if count < 2 then sets[id] = nil end end
    return sets
end

function Gear.SetLabel(id)
    local label = C_Item and C_Item.GetItemSetInfo and Clear(C_Item.GetItemSetInfo(id))
    return type(label) == "string" and label ~= "" and label or ("Item set " .. id)
end

-- Keep the worn pieces of every multi-piece set together. The client exposes
-- membership, but an item-level or primary-stat score can't value set effects.
local function ProtectedSet(item, slot, equipped, sets)
    local old, added = equipped[slot], item and item.setID
    local mainSet = old and old.setID
    local off = item and item.loc == "2HWEAPON" and equipped[17]
    local offSet = off and off.setID
    if mainSet and sets[mainSet] and (added ~= mainSet or offSet == mainSet) then return mainSet end
    if offSet and sets[offSet] and added ~= offSet then return offSet end
end

local function Gain(item, slot, equipped, metric)
    local current = equipped[slot]
    if current and (not current.score or current.id == item.id) then return end
    local off = equipped[17]
    local baseline = current and current.score or 0
    if item.loc == "2HWEAPON" and off then
        if not off.score then return end
        if metric == "Item level" then baseline = math.max(baseline, off.score)
        else baseline = baseline + off.score end
    end
    return item.score - baseline
end

local function Fits(candidate, projected)
    local item, count = candidate.item, 0
    for slot, other in pairs(projected) do
        if slot ~= candidate.slot and not (item.loc == "2HWEAPON" and slot == 17) then
            if other.id == item.id then return false end
            if item.category and item.category == other.category then count = count + 1 end
        end
    end
    return not item.category or not item.limit or count < item.limit
end

local function AffordableBuyout(item)
    local price = item.auction
    return price and price.affordable and price.hours < 48 and price.cost or math.huge
end

local function Wearable(item, level)
    return positions[item.loc] and item.score and item.required and item.required <= level
        and (item.loc ~= "WEAPONOFFHAND" or (_G.CanDualWield and _G.CanDualWield()))
        and _G.C_PlayerInfo and _G.C_PlayerInfo.CanUseItem and Clear(_G.C_PlayerInfo.CanUseItem(item.id))
end

-- One equipment snapshot per discovery pass. Only request rewards on reachable branches.
function Gear.RewardUpgradeCheck(level, request)
    local checked, pending = {}, {}
    if not (level and GetInventoryItemID and C_Item and C_Item.GetItemInfo) then return function() end end
    local equipped = Equipped("Item level", pending)
    local sets = WornSets(equipped)
    for id in pairs(pending) do request(id) end
    return function(id)
        if checked[id] ~= nil then return checked[id] end
        checked[id] = false
        if C_Item.IsItemDataCachedByID and Clear(C_Item.IsItemDataCachedByID(id)) == false then
            request(id)
            return
        end
        local item = Item(id, id, "Item level")
        if not item then
            request(id)
            return
        end
        if not Wearable(item, level) then return end
        local count = C_Item.GetItemCount or GetItemCount
        if count and (Clear(count(id, true)) or 0) > 0 then return end
        for _, slot in ipairs(positions[item.loc]) do
            local gain = Gain(item, slot, equipped, "Item level")
            if gain and gain > 0 and not ProtectedSet(item, slot, equipped, sets) and Fits({item=item,slot=slot}, equipped)
                and (slot ~= 17 or not equipped[16] or (equipped[16].loc and equipped[16].loc ~= "2HWEAPON")) then
                checked[id] = item.name
                return item.name
            end
        end
    end
end

function Gear.Build(quests, metric, requests, overrides, suggest, previewSetSwaps)
    requests = requests or {}
    local requested = 0
    local pending = {}
    local equipped = Equipped(metric, pending)
    local sets = WornSets(equipped)
    local options, bySlot = {}, {}
    local level = Clear(UnitLevel("player")) or 0
    local db = _G.AuctionDB
    local selfFound = _G.C_PlayerInfo and _G.C_PlayerInfo.IsSelfFoundActive and _G.C_PlayerInfo.IsSelfFoundActive()
    local house = not selfFound and db and db.sv and db.PlayerHouse and db.LastPrice and db:PlayerHouse()
    local money = GetMoney and Clear(GetMoney())
    for id, sources in pairs(Sources(quests, level)) do
        local item
        if not C_Item.IsItemDataCachedByID or C_Item.IsItemDataCachedByID(id) then
            item = Item(id, id, metric)
        elseif not requests[id] and requested < 24 then
            requested, requests[id] = requested + 1, true
            C_Item.RequestLoadItemDataByID(id)
        end
        if not item then
            pending[id] = true
        elseif Wearable(item, level) then
            for _, slot in ipairs(positions[item.loc]) do
                local gain = Gain(item, slot, equipped, metric)
                if gain and gain > 0 and (previewSetSwaps or not ProtectedSet(item, slot, equipped, sets)) then
                    if item.owned == nil then
                        local count = C_Item.GetItemCount or GetItemCount
                        local owned = count and Clear(count(id, false))
                        item.owned = type(owned) == "number" and owned > 0
                        item.auction = not item.owned and Auction(item, house, money)
                    end
                    options[#options + 1] = {item=item, slot=slot, gain=gain, sources=sources}
                end
            end
        end
    end
    table.sort(options, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.item.owned ~= b.item.owned then return a.item.owned end
        local ak, bk = kinds[a.sources[1].kind], kinds[b.sources[1].kind]
        if ak ~= bk then return ak < bk end
        local ap, bp = AffordableBuyout(a.item), AffordableBuyout(b.item)
        if ap ~= bp then return ap < bp end
        if a.item.id ~= b.item.id then return a.item.id < b.item.id end
        return a.slot < b.slot
    end)
    for _, option in ipairs(options) do
        local slot = option.slot
        bySlot[slot] = bySlot[slot] or {}
        table.insert(bySlot[slot], option)
    end
    local plan = { equipped=equipped, options=options, bySlot=bySlot, pending=pending, house=house, selfFound=selfFound,
        sets=sets, previewSetSwaps=previewSetSwaps }
    Gear.ApplyLoadout(plan, overrides or {}, suggest ~= false)
    return plan
end

-- A positive override is an item ID, zero keeps the equipped item, and -1 leaves the slot empty.
function Gear.ApplyLoadout(plan, overrides, suggest)
    local projected, chosen, locked, choices, blocked = {}, {}, {}, {}, {}
    for slot, item in pairs(plan.equipped) do projected[slot] = item end
    for slot, id in pairs(overrides) do
        if id < 0 then
            local set = not plan.previewSetSwaps and ProtectedSet(nil, slot, plan.equipped, plan.sets)
            if set then blocked[slot] = "Keeps " .. Gear.SetLabel(set) .. " intact"
            else projected[slot] = nil end
        end
        locked[slot] = true
    end

    local function Assign(option)
        local slot, item = option.slot, option.item
        if slot == 17 and projected[16] and (not projected[16].loc or projected[16].loc == "2HWEAPON") then return false end
        if item.loc == "2HWEAPON" and locked[17] and (projected[17] or (overrides[17] or 0) > 0) then return false end
        if not Fits(option, projected) then return false end
        for _, source in ipairs(option.sources) do
            local choice = not item.owned and (source.kind == "choice" or source.kind == "possible")
            if not choice or not choices[source.quest.id] then
                if choice then choices[source.quest.id] = true end
                projected[slot], locked[slot] = item, true
                chosen[slot] = { item=item, gain=option.gain, source=source }
                if item.loc == "2HWEAPON" then locked[17], projected[17] = true, nil end
                return true
            end
        end
        return false
    end

    for _, entry in ipairs(Gear.slots) do
        local slot = entry[1]
        local id = overrides[slot]
        if id and id > 0 and not (projected[slot] and projected[slot].id == id) then
            blocked[slot] = "Item unavailable for this slot"
            for _, option in ipairs(plan.bySlot[slot] or {}) do
                if option.item.id == id then
                    if Assign(option) then blocked[slot] = nil
                    else blocked[slot] = "Conflicts with another item or quest reward choice" end
                    break
                end
            end
        end
    end
    if suggest then
        for _, option in ipairs(plan.options) do
            if not locked[option.slot] then Assign(option) end
        end
    end
    local projectedSets, losses = SetCounts(projected), {}
    for id, count in pairs(plan.sets) do
        local remaining = projectedSets[id] or 0
        if remaining < count then losses[id] = remaining end
    end
    plan.projected, plan.chosen, plan.blocked, plan.setLosses = projected, chosen, blocked, losses
    return blocked
end

function Gear.ItemLink(item)
    if not item then return "Empty" end
    if type(item.link) == "string" and item.link:find("|Hitem:", 1, true) then return item.link end
    if not item.id then return item.name end
    local payload = type(item.link) == "string" and item.link:match("^(item:[^|]+)$") or ("item:" .. item.id)
    return "|cffffd580|H" .. payload .. "|h[" .. item.name .. "]|h|r"
end

-- Only sum properties returned for the actual item links. Weapon DPS and socket counts
-- aren't additive character stats, and conditional set bonuses aren't in the item table.
function Gear.LoadoutStats(items)
    local totals, complete = {}, true
    for _, item in pairs(items) do
        if not item.stats and item.link and C_Item.GetItemStats then
            item.stats = Clear(C_Item.GetItemStats(item.link))
        end
        if not item.stats then complete = false end
        for key, value in pairs(item.stats or {}) do
            if type(key) == "string" and type(Clear(value)) == "number" and key ~= "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"
                and (key:match("^ITEM_MOD_") or key:match("^RESISTANCE%d+_NAME$")) then
                totals[key] = (totals[key] or 0) + value
            end
        end
    end
    return totals, complete
end
