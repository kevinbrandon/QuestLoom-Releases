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
local kinds = { reward=1, choice=2, possible=3, drop=4, craft=5 }

local function Clear(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

local function Item(id, ref, metric)
    local name, link, quality, level, required, _, _, _, loc, icon, sellPrice, classID, subclassID, bind, _, setID = C_Item.GetItemInfo(ref)
    if type(Clear(name)) ~= "string" or type(Clear(loc)) ~= "string" then return end
    link = type(ref) == "string" and ref or Clear(link)
    local score, stats = Clear(level), nil
    if metric ~= "Item level" then
        stats = link and C_Item.GetItemStats and Clear(C_Item.GetItemStats(link))
        local value = stats and stats["ITEM_MOD_" .. metric:upper() .. "_SHORT"]
        score = nil
        if stats and not (issecretvalue and issecretvalue(value)) then score = value or 0 end
    end
    setID = Clear(setID)
    local item = {id=id, name=name, link=link, stats=stats, score=score, required=Clear(required),
        loc=loc:match("^INVTYPE_(.+)$"), bind=Clear(bind), vendorPrice=Clear(sellPrice),
        quality=Clear(quality), icon=Clear(icon), classID=Clear(classID), subclassID=Clear(subclassID),
        setID=type(setID) == "number" and setID > 0 and setID or nil}
    if C_Item.GetItemUniquenessByID then
        local unique, _, count, category = C_Item.GetItemUniquenessByID(ref)
        category, count = Clear(category), Clear(count)
        if type(category) == "number" and category > 0 and type(count) == "number" and count > 0 then
            item.category, item.limit = category, count
        end
        item.unique = Clear(unique)
    end
    return item
end
Gear.ReadItem = Item

local function Auction(item, house, money)
    if not house or (item.bind ~= 0 and item.bind ~= 2 and item.bind ~= 3) then return end
    local price = (addon.AuctionMarket or _G.AuctionDB):LastPrice(item.id, house)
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
        local function Add(id, kind, mob, npcID)
            if kind == "possible" and verifiedRewards then return end
            local list = byItem[id] or {}
            byItem[id] = list
            list[#list + 1] = { quest=quest, kind=kind, mob=mob, npcID=npcID }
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
    return addon.LootAvailability.GearItem(item.id) and positions[item.loc] and item.score and item.required and item.required <= level
        and (item.loc ~= "WEAPONOFFHAND" or (_G.CanDualWield and _G.CanDualWield()))
        and _G.C_PlayerInfo and _G.C_PlayerInfo.CanUseItem and Clear(_G.C_PlayerInfo.CanUseItem(item.id))
end

-- Use the same set, uniqueness and hand restrictions as the suggested loadout.
-- Compare actual links so random enchants count toward the selected stat.
local function WithNewLoot(equipped, metric, pending, acquired)
    if not next(acquired) then return end
    local level = UnitLevel and Clear(UnitLevel("player"))
    if not level then return end
    local sets, options = WornSets(equipped), {}
    for ref, id in pairs(acquired) do
        local item = Item(id, ref, metric)
        if not item then
            pending[id] = true
        elseif Wearable(item, level) then
            for _, slot in ipairs(positions[item.loc]) do
                local gain = Gain(item, slot, equipped, metric)
                if gain and gain > 0 and not ProtectedSet(item, slot, equipped, sets) then
                    options[#options+1] = {item=item, slot=slot, gain=gain, sources={{kind="drop"}}}
                end
            end
        end
    end
    if #options == 0 then return end
    table.sort(options, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.item.id ~= b.item.id then return a.item.id < b.item.id end
        return a.slot < b.slot
    end)
    local plan = {equipped=equipped, sets=sets, options=options}
    Gear.ApplyLoadout(plan, {}, true)
    return plan.projected
end

-- A ring or trinket remains useful if it improves either slot. Keep a
-- selection when a comparison is unknown or a bag alternative merely ties.
local function Superseded(target, slots, equipment, carried)
    for _, slot in ipairs(slots) do
        local gain = Gain(target, slot, equipment, target.metric)
        if not gain or gain > 0 or (carried and gain == 0) then return false end
    end
    return true
end

function Gear.WaypointCheck(metric, pending, acquired)
    local equipped = Equipped(metric, pending)
    local projected = WithNewLoot(equipped, metric, pending, acquired)
    return function(target)
        local slots = positions[target.loc]
        if not slots or not target.score then return false end
        for _, slot in ipairs(slots) do
            if equipped[slot] and equipped[slot].id == target.id then return true end
        end
        return Superseded(target, slots, equipped) or (projected and Superseded(target, slots, projected, true))
    end
end

-- Compare one potential acquisition with the current equipment, including
-- both possible slots for rings and trinkets. Keep the better replacement.
local function SingleUpgrade(item, equipped, sets, metric)
    local bestSlot, bestGain
    for _, slot in ipairs(positions[item.loc]) do
        local gain = Gain(item, slot, equipped, metric)
        if gain and gain > (bestGain or 0) and not ProtectedSet(item, slot, equipped, sets)
            and Fits({item=item,slot=slot}, equipped)
            and (slot ~= 17 or not equipped[16] or (equipped[16].loc and equipped[16].loc ~= "2HWEAPON")) then
            bestSlot, bestGain = slot, gain
        end
    end
    return bestSlot, bestGain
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
        if SingleUpgrade(item, equipped, sets, "Item level") then
            checked[id] = item.name
            return item.name
        end
    end
end

-- AuctionDB keeps recent scan history by base ID and, on Forever, by
-- "itemID:bonusID:..." for individually priced random variants.
function Gear.AuctionScan()
    if _G.C_PlayerInfo and _G.C_PlayerInfo.IsSelfFoundActive and _G.C_PlayerInfo.IsSelfFoundActive() then
        return nil, "Auction House upgrades are unavailable in Self-Found mode."
    end
    local db = addon.AuctionMarket or _G.AuctionDB
    if not (db and db.sv and db.PlayerHouse and db.SavedHouse and db.LastPrice)
        or (addon.AuctionMarket and not addon.AuctionMarket.Enabled()) then
        return nil, "Enable auction prices in QuestLoom Config → Auction House."
    end
    local house = db:PlayerHouse()
    local data = house and db:SavedHouse(house)
    local scans = data and data.scans
    local latest = scans and scans[#scans]
    local ts = latest and latest[1]
    if type(ts) ~= "number" or ts <= 0 or ts > GetServerTime() or not data.items then
        return nil, "Visit your faction’s auction house or wait for a shared scan."
    end
    local ids, variants = {}, {}
    for key in pairs(data.items) do
        if type(key) == "number" then
            ids[#ids+1] = key
        elseif type(key) == "string" then
            local id = tonumber(key:match("^(%d+):%d[%d:]*$"))
            if id then
                variants[id] = variants[id] or {}
                table.insert(variants[id], key)
            end
        end
    end
    return {db=db, house=house, timestamp=ts, shared=data.shared, ids=ids, variants=variants, items={}, pending={}}
end

-- Called in batches by the drawer. LastPrice alone can return a listing
-- from a much older scan. Never pair the pooled minimum with a better roll.
function Gear.ReadAuction(scan, id, metric)
    local function Price(key)
        local p = scan.db:LastPrice(key, scan.house)
        if p and p[1] == scan.timestamp and type(p[2]) == "number" and p[2] > 0 then return p[2] end
    end
    local cost = Price(id)
    if not cost or not addon.LootAvailability.GearItem(id) then return end
    if C_Item.GetItemInfoInstant then
        local loc = Clear(select(4, C_Item.GetItemInfoInstant(id)))
        if loc and not positions[loc:match("^INVTYPE_(.+)$")] then return end
    end
    if C_Item.IsItemDataCachedByID and not Clear(C_Item.IsItemDataCachedByID(id)) then
        scan.pending[id] = true
        return
    end
    local function Add(ref, buyout)
        local item = Item(id, ref, metric)
        if not item or item.score == nil then scan.incomplete = true return end
        if item.bind == 0 or item.bind == 2 or item.bind == 3 then
            item.buyout = buyout
            scan.items[#scan.items+1] = item
        end
    end
    local pricedVariant = false
    for _, key in ipairs(scan.variants[id] or {}) do
        local price = Price(key)
        if price then
            local bonus = key:match("^%d+:(.+)$")
            local _, separators = bonus:gsub(":", "")
            Add("item:" .. id .. string.rep(":", 12) .. (separators + 1) .. ":" .. bonus, price)
            pricedVariant = true
        end
    end
    if not pricedVariant then Add(id, cost) end
end

function Gear.AuctionUpgrades(scan, metric)
    local pending, picks, labels = {}, {}, {}
    local equipped = Equipped(metric, pending)
    local sets, level = WornSets(equipped), Clear(UnitLevel("player")) or 0
    local count = C_Item.GetItemCount or GetItemCount
    local market = {equipped=equipped, sets=sets, metric=metric, items={}, labels=labels}
    for _, entry in ipairs(Gear.slots) do labels[entry[1]] = entry[2] end
    for _, item in ipairs(scan.items) do
        if Wearable(item, level) and (not count or (Clear(count(item.id, true)) or 0) == 0) then
            -- Keep alternatives that only work together, such as a sword
            -- and shield replacing a two-handed weapon.
            market.items[#market.items+1] = item
            local slot, gain = SingleUpgrade(item, equipped, sets, metric)
            if slot then
                picks[#picks+1] = {item=item, slot=labels[slot], gain=gain, previous=equipped[slot],
                    bothHands=item.loc == "2HWEAPON" and equipped[17] ~= nil}
            end
        end
    end
    table.sort(picks, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.item.buyout ~= b.item.buyout then return a.item.buyout < b.item.buyout end
        if a.item.id ~= b.item.id then return a.item.id < b.item.id end
        return tostring(a.item.link) < tostring(b.item.link)
    end)
    return picks, pending, market
end

-- For equal gains and restrictions keep the cheapest item, plus a different
-- base item in case the other ring, trinket or weapon slot needs the first.
local function SlotChoices(options)
    table.sort(options, function(a, b)
        if a.cost ~= b.cost then return a.cost < b.cost end
        if a.gain ~= b.gain then return a.gain > b.gain end
        return tostring(a.item.link) < tostring(b.item.link)
    end)
    local kept, seen = {options[1]}, {}
    for i = 2, #options do
        local option = options[i]
        local item = option.item
        local key = (item.category or 0) .. (item.loc == "2HWEAPON" and ":two:" or ":") .. option.gain
        local first = seen[key]
        if not first or first ~= true and first ~= item.id then
            kept[#kept+1] = option
            seen[key] = first and true or item.id
        end
    end
    return kept
end

-- Items in a pair of slots or a shared unique-equipped category must be
-- evaluated together. Other groups interact only through the gold budget.
local function PurchaseGroups(market, budget, match)
    local options, root, categories = {}, {}, {}
    local function Group(slot)
        while root[slot] ~= slot do slot = root[slot] end
        return slot
    end
    local function Add(slot, item, gain, cost)
        local list = options[slot]
        list[#list+1] = {slot=slot, item=item, gain=gain, cost=cost}
        local category = item and item.category
        if category and category > 0 then
            local other = categories[category]
            if other then root[Group(slot)] = Group(other) end
            categories[category] = slot
        end
    end
    for _, entry in ipairs(Gear.slots) do
        local slot = entry[1]
        root[slot], options[slot] = slot, {}
    end
    root[12], root[14], root[17] = 11, 13, 16
    for _, entry in ipairs(Gear.slots) do
        local slot = entry[1]
        Add(slot, market.equipped[slot], 0, 0)
    end
    local weaponSlots = _G.CanDualWield and _G.CanDualWield() and {16, 17} or positions.WEAPON
    for _, item in ipairs(market.items) do
        if item.buyout <= budget then
            for _, slot in ipairs(item.loc == "WEAPON" and weaponSlots or positions[item.loc]) do
                local old = market.equipped[slot]
                local gain = Gain(item, slot, market.equipped, market.metric)
                if gain and not (slot == 17 and market.equipped[16] and not market.equipped[16].loc)
                    and not ProtectedSet(item, slot, market.equipped, market.sets)
                    and (not match or match(item, market.labels[slot])) then
                    -- A two-hander fills both item-level slots. Attributes
                    -- count once, and Gain already subtracts the off hand.
                    if market.metric == "Item level" and slot == 16 then
                        local off = market.equipped[17]
                        if item.loc == "2HWEAPON" then
                            gain = 2 * item.score - (old and old.score or 0) - (off and off.score or 0)
                        end
                        if old and old.loc == "2HWEAPON" then gain = gain - old.score end
                    end
                    if gain > 0 or (old and (old.loc == "2HWEAPON" or (old.category or 0) > 0)) then
                        Add(slot, item, gain, item.buyout)
                    end
                end
            end
        end
    end
    local groups, byRoot = {}, {}
    for _, entry in ipairs(Gear.slots) do
        local slot = entry[1]
        local key = Group(slot)
        if not byRoot[key] then
            byRoot[key] = {}
            groups[#groups+1] = byRoot[key]
        end
        table.insert(byRoot[key], SlotChoices(options[slot]))
    end
    return groups
end

-- A more expensive plan with no extra gain cannot improve a later choice.
-- Track reachable gains instead of allocating one entry per copper.
local function Frontier(best)
    local list = {}
    for _, option in pairs(best) do list[#list+1] = option end
    table.sort(list, function(a,b) return a.gain > b.gain end)
    local cheapest, kept = math.huge, {}
    for _, option in ipairs(list) do
        if option.cost < cheapest then
            kept[#kept+1], cheapest = option, option.cost
        end
    end
    return kept
end

local function GroupChoices(group, budget)
    local best, projected, purchases = {[0]={gain=0, cost=0, items={}}}, {}, {}
    local function Visit(index, gain, cost)
        local options = group[index]
        if not options then
            if gain > 0 and (not best[gain] or cost < best[gain].cost) then
                best[gain] = {gain=gain, cost=cost, items={unpack(purchases)}}
            end
            return
        end
        local slot = options[1].slot
        if slot == 17 and projected[16] and projected[16].loc == "2HWEAPON" then
            return Visit(index+1, gain, cost)
        end
        for _, option in ipairs(options) do
            if cost + option.cost > budget then break end
            if not option.item or Fits(option, projected) then
                projected[slot] = option.item
                if option.cost > 0 then purchases[#purchases+1] = option end
                Visit(index+1, gain+option.gain, cost+option.cost)
                if option.cost > 0 then purchases[#purchases] = nil end
                projected[slot] = nil
            end
        end
    end
    Visit(1, 0, 0)
    return Frontier(best)
end

function Gear.BestPurchase(market, budget, match)
    local plans = {{cost=0, gain=0}}
    for _, group in ipairs(PurchaseGroups(market, budget, match)) do
        local choices = GroupChoices(group, budget)
        if #choices > 1 then
            local best = {}
            for _, plan in ipairs(plans) do
                for _, choice in ipairs(choices) do
                    local gain, cost = plan.gain + choice.gain, plan.cost + choice.cost
                    if cost <= budget and (not best[gain] or cost < best[gain].cost) then
                        best[gain] = {gain=gain, cost=cost, before=plan, choice=choice}
                    end
                end
            end
            plans = Frontier(best)
        end
    end
    local winner, projected, picks = plans[1], {}, {}
    for slot, item in pairs(market.equipped) do projected[slot] = item end
    local step = winner
    while step.choice do
        for _, option in ipairs(step.choice.items) do
            local slot, item = option.slot, option.item
            local both = item.loc == "2HWEAPON" and market.equipped[17] ~= nil
            if both then projected[17] = nil end
            projected[slot] = item
            picks[#picks+1] = {item=item, gain=option.gain, slot=market.labels[slot], slotID=slot,
                previous=market.equipped[slot], bothHands=both}
        end
        step = step.before
    end
    table.sort(picks, function(a,b) return a.slotID < b.slotID end)
    return {picks=picks, gain=winner.gain, cost=winner.cost, budget=budget,
        equipped=market.equipped, projected=projected}
end

-- The quest gear and drop views share one loadout model. Area drops use
-- preloaded item details so the drawer can limit work per frame.
local function BuildPlan(byItem, metric, level, settings)
    local previewSetSwaps = settings.previewSetSwaps
    local pending = {}
    local equipped = Equipped(metric, pending)
    local sets = WornSets(equipped)
    local options, bySlot = {}, {}
    local db = addon.AuctionMarket or _G.AuctionDB
    local selfFound = _G.C_PlayerInfo and _G.C_PlayerInfo.IsSelfFoundActive and _G.C_PlayerInfo.IsSelfFoundActive()
    local house = not selfFound and db and db.sv and db.PlayerHouse and db.LastPrice and db:PlayerHouse()
    local money = GetMoney and Clear(GetMoney())
    for id, sources in pairs(byItem) do
        local item = settings.read(id)
        if not item then
            pending[id] = true
        elseif Wearable(item, level) then
            local owned
            for _, slot in ipairs(positions[item.loc]) do
                local gain = Gain(item, slot, equipped, metric)
                if gain and gain > 0 and (previewSetSwaps or not ProtectedSet(item, slot, equipped, sets)) then
                    if owned == nil then
                        local count = C_Item.GetItemCount or GetItemCount
                        local quantity = count and Clear(count(id, true))
                        owned = type(quantity) == "number" and quantity > 0
                        if settings.skipOwned and owned then break end
                        item.owned = owned
                        item.auction = not owned and Auction(item, house, money)
                    end
                    options[#options + 1] = {item=item, slot=slot, gain=gain, sources=sources}
                end
            end
        end
    end
    table.sort(options, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.item.owned ~= b.item.owned then return a.item.owned end
        if settings.drops then
            local ac, bc = a.sources[1].drop.chance or -1, b.sources[1].drop.chance or -1
            if ac ~= bc then return ac > bc end
        end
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
    Gear.ApplyLoadout(plan, settings.overrides or {}, settings.suggest ~= false)
    return plan
end

function Gear.Build(quests, metric, requests, overrides, suggest, previewSetSwaps)
    requests = requests or {}
    local level = Clear(UnitLevel("player")) or 0
    local requested = 0
    local function Read(id)
        if not C_Item.IsItemDataCachedByID or C_Item.IsItemDataCachedByID(id) then
            return Item(id, id, metric)
        elseif not requests[id] and requested < 24 then
            requested, requests[id] = requested + 1, true
            C_Item.RequestLoadItemDataByID(id)
        end
    end
    return BuildPlan(Sources(quests, level), metric, level, { read=Read, overrides=overrides,
        suggest=suggest, previewSetSwaps=previewSetSwaps })
end

-- Collect known recipes once per scan. Native output and gear lookups
-- run later in the drawer's batches, once per spell and once per item.
function Gear.KnownCrafts(scope)
    local storage, knowledge = addon.CharacterStorage, addon.ProfessionKnowledge
    local player = storage.Current()
    local selfOnly = scope == "player" or (_G.C_PlayerInfo and _G.C_PlayerInfo.IsSelfFoundActive
        and _G.C_PlayerInfo.IsSelfFoundActive())
    local recipes, bySpell, labels = {}, {}, {}
    local function Add(spell, profession, name, recipe, current, alt)
        local entry = bySpell[spell]
        if not entry then
            labels[profession] = labels[profession] or knowledge.SkillLabel(profession) or "Crafting"
            entry = {spell=spell, profession=labels[profession], names={}, addresses={}, current=current, recipe=recipe}
            bySpell[spell], recipes[#recipes+1] = entry, entry
        elseif recipe and recipe.crafting and recipe.crafting.outputID then
            entry.recipe = recipe
        end
        entry.names[#entry.names+1] = alt and (name .. " (alt)") or name
        entry.addresses[#entry.addresses+1] = name
    end
    for _, row in ipairs(storage.Characters()) do
        local record = row.record
        if row.current or (not selfOnly and player and storage.SameRealm(row.key, record.realm)
            and (not player.faction or not record.faction or player.faction == record.faction)) then
            local name = row.current and "You" or storage.CharacterName(record)
            for profession, skill in pairs(record.professions or {}) do
                for spell, recipe in pairs(skill.recipes or {}) do
                    if recipe.learned then Add(spell, profession, name, recipe, row.current, not row.current) end
                end
            end
        end
    end
    if not selfOnly and scope == "all" then
        for _, row in ipairs(addon.GuildFinder.Profiles("")) do
            local note = row.snapshot
            if note and not note.unverified and not row.alt and not row.ambiguous then
                for spell, profession in pairs(note.recipes or {}) do
                    if profession and addon.GuildCrafting.Status(row, spell, profession) == "Confirmed recipe" then
                        Add(spell, profession, row.name)
                    end
                end
            end
        end
    end
    return recipes
end

-- Prefer a recorded rate to an unknown one, then nearby and ordinary targets.
local function BetterSource(a, b)
    local ac, bc = a.drop.chance or -1, b.drop.chance or -1
    if ac ~= bc then return ac > bc end
    if a.nearby ~= b.nearby then return a.nearby end
    local ar, br = a.unit.rank or 0, b.unit.rank or 0
    if (ar == 0) ~= (br == 0) then return ar == 0 end
    local al, bl = a.unit.maxLevel or math.huge, b.unit.maxLevel or math.huge
    if al ~= bl then return al < bl end
    return a.unit.key < b.unit.key
end

local function ComparisonLevel()
    local level = UnitLevel and Clear(UnitLevel("player"))
    if level and level > 0 and GetInventoryItemID and C_Item and C_Item.GetItemInfo
        and _G.C_PlayerInfo and _G.C_PlayerInfo.CanUseItem then return level end
end

function Gear.BuildCrafts(byItem, items, metric)
    local level = ComparisonLevel()
    if not level then return end
    return BuildPlan(byItem, metric, level, {skipOwned=true, read=function(id) return items[id] end})
end

function Gear.BuildDrops(byItem, items, metric)
    local level = ComparisonLevel()
    if not level then return end
    local function Read(id)
        if items[id] and #byItem[id] > 1 then table.sort(byItem[id], BetterSource) end
        return items[id]
    end
    local plan = BuildPlan(byItem, metric, level, { drops=true, skipOwned=true, read=Read })
    -- Keep drops from one target together, with the largest improvement first.
    local groups, targets = {}, {}
    for _, slot in ipairs(Gear.slots) do
        local pick = plan.chosen[slot[1]]
        if pick then
            local source = pick.source
            local group = groups[source.unit.key]
            if not group then
                group = {unit=source.unit, nearby=source.nearby, picks={}}
                groups[source.unit.key] = group
                targets[#targets+1] = group
            end
            pick.slot, pick.previous = slot[2], plan.equipped[slot[1]]
            pick.sources = byItem[pick.item.id]
            group.picks[#group.picks+1] = pick
        end
    end
    local function HigherGain(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return a.item.id < b.item.id
    end
    for _, group in ipairs(targets) do table.sort(group.picks, HigherGain) end
    table.sort(targets, function(a, b)
        local bestA, bestB = a.picks[1], b.picks[1]
        if bestA.gain ~= bestB.gain then return bestA.gain > bestB.gain end
        if #a.picks ~= #b.picks then return #a.picks > #b.picks end
        return BetterSource(bestA.source, bestB.source)
    end)
    plan.targets = targets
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
