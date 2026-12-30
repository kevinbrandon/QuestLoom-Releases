local _, addon = ...
local BankWindow = addon.BankWindow
local Highlights = {}
addon.BagAuctionHighlights = Highlights

Highlights.ListingHours = { 2, 8, 24 }
Highlights.SparkleIntensities = { 25, 50, 75, 100, 125, 150 }
-- Forever faction deposit rates as a share of the vendor value of the stack.
-- Blackwater charges five times these rates.
local DEPOSIT_PERCENT = { [2] = 5, [8] = 20, [24] = 60 }
local DEFAULT_LISTING_HOURS = 24
local DEFAULT_MINIMUM_PERCENT = 50
local DEFAULT_SPARKLE_INTENSITY = 100
local SECONDS_PER_DAY = 86400
local HISTORY_DAYS, MIN_PRICED_DAYS = 30, 3
local THIN_SCAN_UNITS, SPIKE_MULTIPLE = 20, 10
local COPPER_PER_SILVER, COPPER_PER_GOLD = 100, 10000

local options, auction, events, queued, Queue, lootSuggestion
local effects, active, waiting, requested = {}, {}, {}, {}
local questBorders = {}
local merchantOpen

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value, minimum)
    return Readable(value) and type(value) == "number" and value >= minimum and value < math.huge
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok and Readable(value) then return value end
end

local function Enabled()
    return auction and options and options.bagAuctionHighlights ~= false
        and (not addon.AuctionMarket or addon.AuctionMarket.Enabled())
end

local function VendorEnabled()
    return options and options.bagVendorHighlights == true and C_Container and C_Container.GetContainerItemInfo
        and C_Item and C_Item.GetItemInfo ~= nil
end

local function MinimumPercent(value)
    return Number(value, 0) and math.floor(value) or DEFAULT_MINIMUM_PERCENT
end

function Highlights.GetMinimumPercent()
    return MinimumPercent(options.bagAuctionMinPercent)
end

function Highlights.GetListingHours()
    local hours = options.bagAuctionListingHours
    return Number(hours, 1) and DEPOSIT_PERCENT[hours] and hours or DEFAULT_LISTING_HOURS
end

local function SparkleIntensity(value)
    if not Number(value, 1) then return end
    for _, percent in ipairs(Highlights.SparkleIntensities) do
        if percent == value then return percent end
    end
end

function Highlights.GetSparkleIntensity()
    return SparkleIntensity(options.bagAuctionSparkleIntensity) or DEFAULT_SPARKLE_INTENSITY
end

local function Alpha(group, order, from, to, duration)
    local fade = group:CreateAnimation("Alpha")
    fade:SetOrder(order)
    fade:SetFromAlpha(from)
    fade:SetToAlpha(to)
    fade:SetDuration(duration)
    fade:SetSmoothing("IN_OUT")
    return fade
end

local glints = {
    { anchor = "TOPLEFT", x = 1, y = -1, size = 11, delay = 0, dx = 5, dy = 3 },
    { anchor = "TOPRIGHT", x = -2, y = -3, size = 8, delay = .40, dx = 3, dy = -4 },
    { anchor = "BOTTOMLEFT", x = 3, y = 1, size = 9, delay = .81, dx = -4, dy = 4 },
    { anchor = "RIGHT", x = -1, y = 2, size = 7, delay = .25, dx = 4, dy = 3 },
    { anchor = "TOP", x = 2, y = -1, size = 7, delay = .62, dx = -3, dy = 4 },
    { anchor = "LEFT", x = 1, y = 0, size = 6, delay = 1.08, dx = -4, dy = -2 },
    { anchor = "BOTTOM", x = -3, y = 2, size = 7, delay = .14, dx = 3, dy = -4 },
    { anchor = "RIGHT", x = -5, y = -7, size = 6, delay = .94, dx = 3, dy = 2 },
    { anchor = "TOPLEFT", x = 10, y = -7, size = 6, delay = 1.24, dx = 3, dy = -3 },
}
Highlights.MaxSparkles = #glints
local PROFIT_SPARKLE_OPTIONS = {
    silver = { setting = "bagAuctionSilverSparkles", default = 4 },
    gold = { setting = "bagAuctionGoldSparkles", default = #glints },
}

local function ValidSparkleCount(value)
    return Number(value, 0) and value <= #glints and value == math.floor(value)
end

function Highlights.GetProfitSparkles(tier)
    local choice = PROFIT_SPARKLE_OPTIONS[tier]
    local value = options[choice.setting]
    return ValidSparkleCount(value) and value or choice.default
end

local function MakeEffect(button, bag, slot)
    local icon = button.icon or button
    local glow = button:CreateTexture(nil, "OVERLAY", nil, 5)
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetPoint("TOPLEFT", icon, "TOPLEFT", -12, 12)
    glow:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 12, -12)
    glow:SetBlendMode("ADD")
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    Alpha(pulse, 1, .46, .90, .78 + (bag + slot) % 5 * .07)
    return { pulse = pulse, phase = ((bag + slot) % 7) * .075, glintCount = 0 }
end

local function MakeGlint(button, spec, phase)
    local star = button:CreateTexture(nil, "OVERLAY", nil, 6)
    star:SetTexture("Interface\\Cooldown\\star4")
    star:SetBlendMode("ADD")
    star:SetAlpha(0)
    local twinkle = star:CreateAnimationGroup()
    twinkle:SetLooping("REPEAT")
    Alpha(twinkle, 1, 0, 1, .16):SetStartDelay(spec.delay + phase)
    Alpha(twinkle, 2, 1, 0, .40):SetEndDelay(1.28 - spec.delay)
    local drift = twinkle:CreateAnimation("Translation")
    drift:SetOrder(2)
    drift:SetDuration(.40)
    drift:SetOffset(spec.dx, spec.dy)
    return twinkle
end

local function ShowAnimation(animation, shown)
    if shown then
        animation:GetParent():Show()
        animation:Play()
    else
        animation:Stop()
        animation:GetParent():Hide()
    end
end

local function UpdateEffect(button, effect, strength, count, intensity, hasQuestBorder, vendor)
    if vendor and not effect.dollar then
        local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        label:SetPoint("TOPRIGHT", button.icon or button, "TOPRIGHT", -2, -1)
        label:SetTextColor(1, .86, .2)
        label:SetShadowColor(0, 0, 0, 1)
        label:SetShadowOffset(1, -1)
        label:SetText("$")
        effect.dollar = label
    end
    if effect.dollar then effect.dollar:SetShown(vendor == true) end
    local borderShown = strength ~= nil and not hasQuestBorder and not vendor
    if effect.borderShown ~= borderShown then
        effect.borderShown = borderShown
        ShowAnimation(effect.pulse, borderShown)
    end
    count = count or 0
    local previous = effect.glintCount
    if effect.strength == strength and previous == count and effect.intensity == intensity and effect.vendor == vendor then return end
    effect.vendor = vendor

    if strength ~= nil then
        local scale = intensity / 100
        local glowAlpha = math.min(1, (.45 + .55 * strength) * scale)
        local starAlpha = math.min(1, (.40 + .60 * strength) * scale)
        local starScale = (.85 + .65 * strength) * (.70 + .30 * scale)
        effect.pulse:GetParent():SetVertexColor(1, .68, .20, glowAlpha)
        for index = 1, count do
            local spec = glints[index]
            local twinkle = effect[index]
            if not twinkle then
                twinkle = MakeGlint(button, spec, effect.phase)
                effect[index] = twinkle
            end
            local star = twinkle:GetParent()
            -- Cluster vendor sparkles around the sign, leaving stack counts clear.
            star:ClearAllPoints()
            if vendor then
                star:SetPoint("CENTER", button.icon or button, "TOPRIGHT", index == 1 and -13 or -2, index == 1 and -3 or -14)
            else
                star:SetPoint("CENTER", button.icon or button, spec.anchor, spec.x, spec.y)
            end
            local size = spec.size * starScale
            star:SetSize(size, size)
            star:SetVertexColor(1, .77, .32, starAlpha)
            if index > previous then ShowAnimation(twinkle, true) end
        end
    end
    for index = count + 1, previous do ShowAnimation(effect[index], false) end
    effect.strength, effect.intensity, effect.glintCount = strength, intensity, count
end

-- Keep the sparkles visible while the tracker's own pickup border is shown.
function Highlights.SetBankQuestBorder(button, shown)
    shown = shown and true or nil
    if questBorders[button] == shown then return end
    questBorders[button] = shown
    local effect = active[button]
    if effect then UpdateEffect(button, effect, effect.strength, effect.glintCount, effect.intensity, shown, effect.vendor) end
end

local function ClearUnseen(seen)
    for button, effect in pairs(active) do
        if not (seen and seen[button]) then
            UpdateEffect(button, effect, nil)
            active[button] = nil
        end
    end
    for id in pairs(requested) do
        if not waiting[id] then requested[id] = nil end
    end
end

local function CachedPrice(cache, key, house)
    local row = cache[key]
    if row == nil then
        row = Call(auction.LastPrice, auction, key, house)
        row = PublicTable(row) and row or false
        cache[key] = row
    end
    return row
end

local function PriceSpiked(key, house, row, now)
    -- AHDB's quantity counts units, so even a stack of 20 can be one listing.
    local timestamp, minimum, quantity = row[1], row[2], row[4]
    if not Number(now, 1) or not Number(timestamp, 1) or timestamp > now
        or not Number(quantity, 1) or quantity > THIN_SCAN_UNITS or not Number(minimum, 1) then return false end
    local history = Call(auction.DailyHistory, auction, key, house)
    if not PublicTable(history) then return false end

    -- Daily rollups can contain the quote being checked. Use earlier days only.
    local earliest = now - HISTORY_DAYS * SECONDS_PER_DAY
    local quoteDay = timestamp - timestamp % SECONDS_PER_DAY
    local minimums, medians, seenDays = {}, {}, {}
    for _, point in ipairs(history) do
        if PublicTable(point) and point[6] ~= "Unverified" and Number(point[1], earliest) and point[1] < quoteDay
            and Number(point[2], 1) and Number(point[3], point[2]) then
            local day = math.floor(point[1] / SECONDS_PER_DAY)
            if not seenDays[day] then
                seenDays[day] = true
                minimums[#minimums + 1], medians[#medians + 1] = point[2], point[3]
            end
        end
    end
    if #medians < MIN_PRICED_DAYS then return false end

    table.sort(minimums)
    table.sort(medians)
    -- Use the higher middle value when there are an even number of priced days.
    local middle = math.floor(#medians / 2) + 1
    return minimum > minimums[middle] * SPIKE_MULTIPLE and row[3] > medians[middle] * SPIKE_MULTIPLE
end

local function QuotePassesHistory(cache, key, house, row)
    local passes = cache.historyChecks[key]
    if passes == nil then
        passes = not PriceSpiked(key, house, row, cache.now)
        cache.historyChecks[key] = passes
    end
    return passes
end

local function NetProfit(gross, fixedCosts, cutPercent)
    return gross - math.floor(gross * cutPercent / 100) - fixedCosts
end

local function VendorPrice(cache, id)
    local vendor = cache.vendor[id]
    if vendor == nil then
        local _, _, quality, _, _, _, _, _, equip, _, value, class, _, _, _, _, reagent = C_Item.GetItemInfo(id)
        if cache.merchant and Number(quality, 0) and Number(class, 0) and Readable(equip) and Readable(reagent) then
            cache.merchant[id] = {quality=quality, class=class, equip=equip, reagent=reagent}
        end
        vendor = Number(value, 0) and value or false
        cache.vendor[id] = vendor
    end
    if vendor == false then
        waiting[id] = true
        if not requested[id] then
            requested[id] = true
            Call(C_Item.RequestLoadItemDataByID, id)
        end
        return
    end
    return vendor
end

local function HighlightStyle(info, cache, house)
    if not PublicTable(info) or not Number(info.itemID, 1) or not Readable(info.isBound) or info.isBound ~= false then
        return
    end
    local id, link, count = info.itemID, info.hyperlink, info.stackCount
    if not Number(count, 1) then return end
    local variant, suffix
    if Readable(link) and type(link) == "string" then
        suffix = cache.suffixes[link]
        if suffix == nil then
            suffix = Call(auction.SuffixKey, auction, link)
            suffix = type(suffix) == "string" and suffix or false
            cache.suffixes[link] = suffix
        end
        if suffix then variant = CachedPrice(cache.auction, suffix, house) end
    end
    -- A variant with bids only has no usable buyout quote.
    local key = variant and suffix or id
    local row = variant or CachedPrice(cache.auction, key, house)
    local median, minimum = row and row[3], row and row[2]
    if not Number(median, 1) then return nil, nil, "unknown" end
    local market
    if variant and not Number(variant[4], 2) then
        -- A single asking price can overstate what this suffix will sell for.
        market = CachedPrice(cache.auction, id, house)
        local marketMedian, marketMinimum = market and market[3], market and market[2]
        if not Number(marketMedian, 1) then return end
        median = math.min(median, marketMedian)
        minimum = Number(minimum, 1) and Number(marketMinimum, 1) and math.min(minimum, marketMinimum) or nil
    end

    local vendor = VendorPrice(cache, id)
    if not vendor then return end
    -- Compare the same quantity on both sides. Reserve one lost deposit so
    -- an auction is worth highlighting even if the first listing expires.
    -- A successful sale pays the cut and returns that listing's deposit.
    local vendorTotal = vendor * count
    -- Missing the auction sparkle threshold alone is not a reason to sell.
    -- Require the vendor to match even a successful first listing.
    if cache.merchant and vendorTotal > 0 and Number(minimum, 1) and minimum <= median
        and NetProfit(median * count, vendorTotal, cache.cutPercent) <= 0 then
        if Number(row[1], 1) and Number(cache.now, row[1]) and cache.now - row[1] <= 7 * SECONDS_PER_DAY then
            return nil, nil, "vendor"
        end
        return nil, nil, "unknown"
    end
    local deposit = math.max(1, math.floor(vendorTotal * cache.depositPercent / 100))
    local fixedCosts = deposit + vendorTotal
    local gain = NetProfit(median * count, fixedCosts, cache.cutPercent)
    if not (gain > 0 and gain * 100 >= vendorTotal * cache.minPercent
        and QuotePassesHistory(cache, key, house, row)
        and (not market or QuotePassesHistory(cache, id, house, market))) then return end

    -- Style the eligible stack using the profit at the lowest observed buyout.
    if not Number(minimum, 1) then return 0, 1 end
    minimum = math.min(minimum, median)
    if minimum <= vendor then return 0, 1 end
    local premium = (minimum - vendor) / (vendor > 0 and vendor or COPPER_PER_SILVER)
    local strength = premium / (premium + 3)
    local profit = NetProfit(minimum * count, fixedCosts, cache.cutPercent)
    if profit >= COPPER_PER_GOLD then return strength, cache.goldSparkles end
    if profit >= COPPER_PER_SILVER then return strength, cache.silverSparkles end
    return .35 * strength, 1
end

local function VendorCandidate(info, cache, bag, slot, advice)
    if not PublicTable(info) or not Number(info.itemID, 1) or not Number(info.stackCount, 1)
        or not Readable(info.hasNoValue) or info.hasNoValue ~= false or not Readable(info.isLocked) or info.isLocked
        or not Readable(info.hasLoot) or info.hasLoot or not Readable(info.isReadable) or info.isReadable
        or not Readable(info.isBound) or info.isBound ~= false then return end
    local id = info.itemID
    if cache.quest[id] or not C_Container.GetContainerItemQuestInfo then return end
    local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
    if not Readable(quest) or (quest and (not PublicTable(quest) or not Readable(quest.isQuestItem) or quest.isQuestItem
        or not Readable(quest.questID) or (quest.questID and quest.questID ~= 0))) then return end
    local minimum = options.gatheringMinimums and options.gatheringMinimums[id]
    if minimum then
        local carried, stored = addon.Gathering.Counts(id)
        if carried + stored - info.stackCount < minimum then return end
    end
    local price = VendorPrice(cache, id)
    local item = cache.merchant[id]
    if not price or price == 0 or not item or item.class == 1 or item.class == 9 or item.class == 12
        or item.class == 13 or item.reagent then return end
    if item.quality == 0 then return advice == "unknown" or advice == "vendor" end
    return advice == "vendor" and item.quality == 1 and item.equip == "" and item.class ~= 2 and item.class ~= 4
end

local function MarkSlot(button, info, seen, cache, house, bag, slot, carried)
    local strength, count, advice
    if house then strength, count, advice = HighlightStyle(info, cache, house)
    else advice = "unknown" end
    local vendor = carried and cache.merchant and advice and VendorCandidate(info, cache, bag, slot, advice)
    if vendor then strength, count = .65, 2
    elseif not cache.auctionEnabled then return end
    if strength == nil then return end
    local effect = effects[button] or MakeEffect(button, bag, slot)
    effects[button] = effect
    UpdateEffect(button, effect, strength, count, cache.sparkleIntensity, questBorders[button], vendor)
    active[button] = effect
    seen[button] = true
end

local function CollectBags(container, seen, cache, house, lastBag)
    if (container.IsForbidden and container:IsForbidden()) or not container:IsVisible() then return end
    local items, count = BankWindow.BagSlots(container)
    if not items then return end
    for index = 1, count do
        local button = items[index]
        if button and button ~= lootSuggestion and button:IsVisible() then
            local bag, slot = button:GetBagID(), button:GetID()
            if Number(bag, 0) and bag <= lastBag and Number(slot, 1)
                and not (addon.InventoryFavorites and addon.InventoryFavorites.IsFavorite(bag, slot)) then
                MarkSlot(button, C_Container.GetContainerItemInfo(bag, slot), seen, cache, house, bag, slot, true)
            end
        end
    end
end

local function CollectBank(seen, cache, house)
    local bank = BankWindow.GetPersonalPanel()
    if not bank or not bank.EnumerateValidItems then return end
    -- The native bank refresh stores the same container item info on each
    -- pooled slot. Read the visible page, not the tracker's bank snapshot.
    for button in bank:EnumerateValidItems() do
        if button:IsVisible() then
            local bag = button:GetBankTabID()
            local slot = button:GetContainerSlotID()
            MarkSlot(button, button.itemInfo, seen, cache, house,
                Number(bag, 0) and bag or 0, Number(slot, 1) and slot or 1)
        end
    end
end

local function PriceContext(house, merchant)
    if (not Enabled() and not merchant) or (InCombatLockdown and InCombatLockdown()) then return end
    house = house or (auction and Call(auction.PlayerHouse, auction))
    if type(house) ~= "string" or house == "" then
        if not merchant then return end
        house = nil
    end
    local neutral = house == "Neutral"
    return {
        auctionEnabled = Enabled(), merchant = merchant and {} or nil,
        quest = merchant and addon.QuestItems and addon.QuestItems.Get().questTitlesByItem or {},
        house = house, auction = {}, suffixes = {}, vendor = {}, historyChecks = {}, now = Call(GetServerTime),
        minPercent = Highlights.GetMinimumPercent(),
        sparkleIntensity = Highlights.GetSparkleIntensity(),
        silverSparkles = Highlights.GetProfitSparkles("silver"),
        goldSparkles = Highlights.GetProfitSparkles("gold"),
        depositPercent = DEPOSIT_PERCENT[Highlights.GetListingHours()] * (neutral and 5 or 1),
        cutPercent = neutral and 15 or 5,
    }
end

function Highlights.PriceContext(house)
    return PriceContext(house)
end

function Highlights.ShowSnapshot(button, item, cache)
    local strength, count
    if cache and item and not item.favorite then
        strength, count = HighlightStyle({ itemID = item.id, stackCount = item.count, hyperlink = item.link, isBound = item.bound },
            cache, cache.house)
    end
    local effect = button.auctionEffect
    if strength ~= nil and not effect then
        effect = MakeEffect(button, 0, button.slot or 0)
        button.auctionEffect = effect
    end
    if effect then UpdateEffect(button, effect, strength, count, strength and cache.sparkleIntensity) end
end

local function Money(value)
    return Call(auction.Money, auction, value) or Call(_G.GetCoinTextureString, value) or (value .. " copper")
end

-- Buyouts are per item. Selling fees and bag highlight thresholds do not
-- apply when shopping for reagents. A slot may accept alternative items.
function Highlights.MaterialBuyout(items, house)
    if not auction then return end
    if not house or house == "" then house = Call(auction.PlayerHouse, auction) end
    if not house or house == "" then return end
    local best
    for _, id in ipairs(items) do
        local row = Call(auction.LastPrice, auction, id, house)
        if PublicTable(row) and Number(row[2], 1) and (not best or row[2] < best[2]) then best = row end
    end
    if not best then return nil, nil, house end
    local age = Number(best[1], 1) and Call(auction.Age, auction, best[1])
    return (#items > 1 and "from " or "") .. Money(best[2]), age, house
end

function Highlights.AddSnapshotPrices(tooltip, item, house)
    -- The normal item tooltip already gets prices for the current faction.
    if not (auction and house and house ~= Call(auction.PlayerHouse, auction)) then return end
    local suffix = item.link and Call(auction.SuffixKey, auction, item.link)
    local row = suffix and Call(auction.LastPrice, auction, suffix, house)
        or Call(auction.LastPrice, auction, item.id, house)
    if not (PublicTable(row) and Number(row[2], 0) and Number(row[3], 0)) then return end
    local age = Number(row[1], 1) and Call(auction.Age, auction, row[1])
    tooltip:AddDoubleLine(house .. " AH min" .. (age and " · " .. age .. " ago" or ""), Money(row[2]), .6, .9, 1)
    if row[3] ~= row[2] then tooltip:AddDoubleLine(house .. " AH median", Money(row[3]), .6, .9, 1) end
end

local function Refresh()
    if BankWindow.IsOpening() then return end
    waiting = {}
    local cache = PriceContext(nil, merchantOpen and VendorEnabled())
    if not cache then
        ClearUnseen()
        if addon.CharacterInventoryView then addon.CharacterInventoryView.RefreshAuction() end
        return
    end
    local lastBag = _G.NUM_TOTAL_BAG_FRAMES or (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or NUM_BAG_SLOTS or 4
    local seen, house = {}, cache.house
    BankWindow.ForEachBag(CollectBags, seen, cache, house, lastBag)
    if cache.auctionEnabled and house then CollectBank(seen, cache, house) end
    if addon.CharacterInventoryView then addon.CharacterInventoryView.RefreshAuction() end
    ClearUnseen(seen)
end

if addon.Profiler then Refresh = addon.Profiler.Wrap("Refresh auction highlights", Refresh) end

local function RunRefresh()
    queued = nil
    Refresh()
end

Queue = function()
    if queued or not (Enabled() or (merchantOpen and VendorEnabled()) or next(active)) then return end
    queued = true
    C_Timer.After(0, RunRefresh)
end

Highlights.FavoritesChanged = Queue

function Highlights.SetLootSuggestion(button)
    if lootSuggestion == button then return end
    lootSuggestion = button
    Queue()
end

function Highlights.SetMinimumPercent(value)
    local percent = MinimumPercent(value)
    if Highlights.GetMinimumPercent() == percent then return end
    options.bagAuctionMinPercent = percent
    Queue()
end

function Highlights.SetSparkleIntensity(value)
    local percent = SparkleIntensity(value)
    if not percent or Highlights.GetSparkleIntensity() == percent then return end
    options.bagAuctionSparkleIntensity = percent
    Queue()
end

function Highlights.SetProfitSparkles(tier, count)
    local choice = PROFIT_SPARKLE_OPTIONS[tier]
    if not choice or not ValidSparkleCount(count) or Highlights.GetProfitSparkles(tier) == count then return end
    options[choice.setting] = count
    Queue()
end

function Highlights.SetListingHours(hours)
    if not Number(hours, 1) or not DEPOSIT_PERCENT[hours] or Highlights.GetListingHours() == hours then return end
    options.bagAuctionListingHours = hours
    Queue()
end

local function Listen()
    if events then return end
    events = CreateFrame("Frame")
    for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "USE_COMBINED_BAGS_CHANGED",
        "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED",
        "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, id, success)
        if event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED" then
            merchantOpen = event == "MERCHANT_SHOW"
            if VendorEnabled() then Queue() end
        elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
            if Number(id, 1) and waiting[id] and Readable(success) and success == true then Queue() end
        else
            Queue()
        end
    end)
    BankWindow.Listen(Queue)
    BankWindow.ListenBagLayout(Queue)
end

local function MarketChanged()
    if Enabled() or VendorEnabled() then Listen() end
    Queue()
end

function Highlights.ProviderLoaded()
    local db = addon.AuctionMarket or _G.AuctionDB
    if not (db and db.LastPrice and db.PlayerHouse and C_Container and C_Container.GetContainerItemInfo
        and C_Item and C_Item.GetItemInfo) then return end
    if auction ~= db then
        auction = db
        for _, event in ipairs({ "LOGIN", "SCAN_DATA", "SCAN_LINKS", "SCAN_TOTALS", "HISTORY_MERGED" }) do
            Call(db.Listen, db, event, MarketChanged)
        end
    end
    if Enabled() or VendorEnabled() then Listen() Queue() end
end

function Highlights.VendorChanged()
    if VendorEnabled() then
        Listen()
        if _G.MerchantFrame then merchantOpen = _G.MerchantFrame:IsVisible() end
    end
    Queue()
end

function Highlights.SetEnabled(value)
    options.bagAuctionHighlights = not not value
    if value then Highlights.ProviderLoaded()
    elseif merchantOpen and VendorEnabled() then Queue()
    else
        waiting = {}
        ClearUnseen()
        if addon.CharacterInventoryView then addon.CharacterInventoryView.RefreshAuction() end
    end
end

function Highlights.Init(saved)
    options = saved
    Highlights.ProviderLoaded()
    if VendorEnabled() then Highlights.VendorChanged() end
end
