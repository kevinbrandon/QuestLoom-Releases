local _, addon = ...
local Highlights = {}
addon.BagAuctionHighlights = Highlights

Highlights.ListingHours = { 2, 8, 24 }
-- Forever faction deposit rates as a share of the vendor value of the stack.
-- Blackwater charges five times these rates.
local DEPOSIT_PERCENT = { [2] = 5, [8] = 20, [24] = 60 }
local DEFAULT_LISTING_HOURS = 24
local DEFAULT_MINIMUM_PERCENT = 50
local SECONDS_PER_DAY = 86400
local HISTORY_DAYS, MIN_PRICED_DAYS = 30, 3
local THIN_SCAN_UNITS, SPIKE_MULTIPLE = 20, 10

local options, auction, events, queued, Queue
local effects, active, waiting, requested = {}, {}, {}, {}
local questBorders = {}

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
    return auction and options.bagAuctionHighlights ~= false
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
}

local function MakeEffect(button, bag, slot)
    local icon = button.icon or button
    local glow = button:CreateTexture(nil, "OVERLAY", nil, 5)
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetPoint("TOPLEFT", icon, "TOPLEFT", -12, 12)
    glow:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 12, -12)
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, .68, .20)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    Alpha(pulse, 1, .46, .90, .78 + (bag + slot) % 5 * .07)
    local effect = { pulse }
    local phase = ((bag + slot) % 7) * .075
    for _, spec in ipairs(glints) do
        local star = button:CreateTexture(nil, "OVERLAY", nil, 6)
        star:SetTexture("Interface\\Cooldown\\star4")
        star:SetPoint("CENTER", icon, spec.anchor, spec.x, spec.y)
        star:SetSize(spec.size, spec.size)
        star:SetBlendMode("ADD")
        star:SetVertexColor(1, .77, .32)
        star:SetAlpha(0)
        local twinkle = star:CreateAnimationGroup()
        twinkle:SetLooping("REPEAT")
        Alpha(twinkle, 1, 0, 1, .16):SetStartDelay(spec.delay + phase)
        Alpha(twinkle, 2, 1, 0, .40):SetEndDelay(1.28 - spec.delay)
        local drift = twinkle:CreateAnimation("Translation")
        drift:SetOrder(2)
        drift:SetDuration(.40)
        drift:SetOffset(spec.dx, spec.dy)
        effect[#effect + 1] = twinkle
    end
    effects[button] = effect
    return effect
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

local function SetShown(effect, shown, hasQuestBorder)
    for index, animation in ipairs(effect) do
        ShowAnimation(animation, shown and (index ~= 1 or not hasQuestBorder))
    end
end

-- Keep the sparkles visible while the tracker's own pickup border is shown.
function Highlights.SetBankQuestBorder(button, shown)
    shown = shown and true or nil
    if questBorders[button] == shown then return end
    questBorders[button] = shown
    local effect = active[button]
    if effect then ShowAnimation(effect[1], not shown) end
end

local function ClearUnseen(seen)
    for button, effect in pairs(active) do
        if not (seen and seen[button]) then
            SetShown(effect, false)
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
        if PublicTable(point) and Number(point[1], earliest) and point[1] < quoteDay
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

local function WorthAuctioning(info, cache, house)
    if not PublicTable(info) or not Number(info.itemID, 1) or not Readable(info.isBound) or info.isBound ~= false then
        return false
    end
    local id, link, count = info.itemID, info.hyperlink, info.stackCount
    if not Number(count, 1) then return false end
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
    local median = row and row[3]
    if not Number(median, 1) then return false end
    local market
    if variant and not Number(variant[4], 2) then
        -- A single asking price can overstate what this suffix will sell for.
        market = CachedPrice(cache.auction, id, house)
        local marketMedian = market and market[3]
        if not Number(marketMedian, 1) then return false end
        median = math.min(median, marketMedian)
    end

    local vendor = cache.vendor[id]
    if vendor == nil then
        local value = select(11, C_Item.GetItemInfo(id))
        vendor = Number(value, 0) and value or false
        cache.vendor[id] = vendor
    end
    if vendor == false then
        waiting[id] = true
        if not requested[id] then
            requested[id] = true
            Call(C_Item.RequestLoadItemDataByID, id)
        end
        return false
    end
    -- Compare the same quantity on both sides. Reserve one lost deposit so
    -- an auction is worth highlighting even if the first listing expires.
    -- A successful sale pays the cut and returns that listing's deposit.
    local gross, vendorTotal = median * count, vendor * count
    local deposit = math.max(1, math.floor(vendorTotal * cache.depositPercent / 100))
    local afterCosts = gross - math.floor(gross * cache.cutPercent / 100) - deposit
    local gain = afterCosts - vendorTotal
    return gain > 0 and gain * 100 >= vendorTotal * cache.minPercent
        and QuotePassesHistory(cache, key, house, row)
        and (not market or QuotePassesHistory(cache, id, house, market))
end

local function MarkSlot(button, info, seen, cache, house, bag, slot)
    if not WorthAuctioning(info, cache, house) then return end
    if not active[button] then
        local effect = effects[button] or MakeEffect(button, bag, slot)
        SetShown(effect, true, questBorders[button])
        active[button] = effect
    end
    seen[button] = true
end

local function CollectBags(container, seen, cache, house, lastBag)
    if not container or (container.IsForbidden and container:IsForbidden()) or not container:IsVisible()
        or not container.EnumerateValidItems then return end
    for _, button in container:EnumerateValidItems() do
        if button and button:IsVisible() then
            local bag, slot = button:GetBagID(), button:GetID()
            if Number(bag, 0) and bag <= lastBag and Number(slot, 1)
                and not (addon.InventoryFavorites and addon.InventoryFavorites.IsFavorite(bag, slot)) then
                MarkSlot(button, C_Container.GetContainerItemInfo(bag, slot), seen, cache, house, bag, slot)
            end
        end
    end
end

local function CollectBank(seen, cache, house)
    local bank = _G.BankFrame and _G.BankFrame.BankPanel
    if not bank or (bank.IsForbidden and bank:IsForbidden())
        or not (bank.EnumerateValidItems and bank.GetActiveBankType) or not bank:IsVisible() then return end
    local personal = Enum and Enum.BankType and Enum.BankType.Character
    local bankType = bank:GetActiveBankType()
    if personal == nil or not Readable(bankType) or bankType ~= personal then return end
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

local function Refresh()
    waiting = {}
    local house = Enabled() and not (InCombatLockdown and InCombatLockdown()) and Call(auction.PlayerHouse, auction)
    if type(house) ~= "string" or house == "" then ClearUnseen() return end
    local lastBag = _G.NUM_TOTAL_BAG_FRAMES or (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or NUM_BAG_SLOTS or 4
    local neutral = house == "Neutral"
    local seen, cache = {}, {
        auction = {}, suffixes = {}, vendor = {}, historyChecks = {}, now = Call(GetServerTime),
        minPercent = Highlights.GetMinimumPercent(),
        depositPercent = DEPOSIT_PERCENT[Highlights.GetListingHours()] * (neutral and 5 or 1),
        cutPercent = neutral and 15 or 5,
    }
    local enumerate = _G.ContainerFrameUtil_EnumerateContainerFrames
    if enumerate then
        for _, container in enumerate() do CollectBags(container, seen, cache, house, lastBag) end
    else
        CollectBags(_G.ContainerFrameCombinedBags, seen, cache, house, lastBag)
        for i = 1, _G.NUM_CONTAINER_FRAMES or lastBag + 1 do
            CollectBags(_G["ContainerFrame" .. i], seen, cache, house, lastBag)
        end
    end
    CollectBank(seen, cache, house)
    ClearUnseen(seen)
end

if addon.Profiler then Refresh = addon.Profiler.Wrap("Refresh auction highlights", Refresh) end

local function RunRefresh()
    queued = nil
    Refresh()
end

Queue = function()
    if queued or not Enabled() then return end
    queued = true
    C_Timer.After(0, RunRefresh)
end

Highlights.FavoritesChanged = Queue

function Highlights.SetMinimumPercent(value)
    local percent = MinimumPercent(value)
    if Highlights.GetMinimumPercent() == percent then return end
    options.bagAuctionMinPercent = percent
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
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "USE_COMBINED_BAGS_CHANGED",
        "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED",
        "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, id, success)
        if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
            if Number(id, 1) and waiting[id] and Readable(success) and success == true then Queue() end
        else
            Queue()
        end
    end)
    local registry = _G.EventRegistry
    if registry and registry.RegisterCallback then
        registry:RegisterCallback("ContainerFrame.OpenBag", Queue, events)
        registry:RegisterCallback("ContainerFrame.CloseBag", Queue, events)
        -- Defer until Blizzard has populated the recycled bank slots.
        registry:RegisterCallback("BankPanelMixin.PageInfoChanged", Queue, events)
        registry:RegisterCallback("BankPanelMixin.TriggerSetTabEffects", Queue, events)
    elseif hooksecurefunc and _G.UpdateContainerFrameAnchors then
        hooksecurefunc("UpdateContainerFrameAnchors", Queue)
    end
end

function Highlights.ProviderLoaded()
    local db = _G.AuctionDB
    if not (db and db.LastPrice and db.PlayerHouse and C_Container and C_Container.GetContainerItemInfo
        and C_Item and C_Item.GetItemInfo) then return end
    if auction ~= db then
        auction = db
        for _, event in ipairs({ "LOGIN", "SCAN_DATA", "SCAN_LINKS", "SCAN_TOTALS", "HISTORY_MERGED" }) do
            Call(db.Listen, db, event, Queue)
        end
    end
    if Enabled() then Listen() Queue() end
end

function Highlights.SetEnabled(value)
    options.bagAuctionHighlights = not not value
    if value then Highlights.ProviderLoaded()
    else
        waiting = {}
        ClearUnseen()
    end
end

function Highlights.Init(saved)
    options = saved
    Highlights.ProviderLoaded()
end
