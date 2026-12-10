local _, addon = ...
local Highlights = {}
addon.BagAuctionHighlights = Highlights

local options, auction, events, queued
local effects, active, waiting, requested = {}, {}, {}, {}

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

local function SetShown(effect, shown)
    for _, animation in ipairs(effect) do
        if shown then
            animation:GetParent():Show()
            animation:Play()
        else
            animation:Stop()
            animation:GetParent():Hide()
        end
    end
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

local function WorthAuctioning(info, cache, house)
    if not PublicTable(info) or not Number(info.itemID, 1) or not Readable(info.isBound) or info.isBound ~= false then
        return false
    end
    local id, link = info.itemID, info.hyperlink
    local row
    if Readable(link) and type(link) == "string" then
        local suffix = cache.suffixes[link]
        if suffix == nil then
            suffix = Call(auction.SuffixKey, auction, link)
            suffix = type(suffix) == "string" and suffix or false
            cache.suffixes[link] = suffix
        end
        if suffix then row = CachedPrice(cache.auction, suffix, house) end
    end
    -- Match AuctionDB's AH tooltip. Only fall back to the base item if this
    -- exact variant wasn't seen. A bid-only sample is not a buyout price.
    if not row then row = CachedPrice(cache.auction, id, house) end
    local median = row and row[3]
    if not Number(median, 1) then return false end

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
    return median > vendor
end

local function Collect(container, seen, cache, house, lastBag)
    if not container or (container.IsForbidden and container:IsForbidden()) or not container:IsVisible()
        or not container.EnumerateValidItems then return end
    for _, button in container:EnumerateValidItems() do
        if button and button:IsVisible() then
            local bag, slot = button:GetBagID(), button:GetID()
            if Number(bag, 0) and bag <= lastBag and Number(slot, 1)
                and WorthAuctioning(C_Container.GetContainerItemInfo(bag, slot), cache, house) then
                if not active[button] then
                    local effect = effects[button] or MakeEffect(button, bag, slot)
                    SetShown(effect, true)
                    active[button] = effect
                end
                seen[button] = true
            end
        end
    end
end

local function Refresh()
    waiting = {}
    local house = Enabled() and not (InCombatLockdown and InCombatLockdown()) and Call(auction.PlayerHouse, auction)
    if type(house) ~= "string" or house == "" then ClearUnseen() return end
    local lastBag = _G.NUM_TOTAL_BAG_FRAMES or (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or NUM_BAG_SLOTS or 4
    local seen, cache = {}, { auction = {}, suffixes = {}, vendor = {} }
    local enumerate = _G.ContainerFrameUtil_EnumerateContainerFrames
    if enumerate then
        for _, container in enumerate() do Collect(container, seen, cache, house, lastBag) end
    else
        Collect(_G.ContainerFrameCombinedBags, seen, cache, house, lastBag)
        for i = 1, _G.NUM_CONTAINER_FRAMES or lastBag + 1 do
            Collect(_G["ContainerFrame" .. i], seen, cache, house, lastBag)
        end
    end
    ClearUnseen(seen)
end

if addon.Profiler then Refresh = addon.Profiler.Wrap("Refresh bag auction highlights", Refresh) end

local function RunRefresh()
    queued = nil
    Refresh()
end

local function Queue()
    if queued or not Enabled() then return end
    queued = true
    C_Timer.After(0, RunRefresh)
end

local function Listen()
    if events then return end
    events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "USE_COMBINED_BAGS_CHANGED",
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
