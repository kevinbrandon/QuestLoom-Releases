local _, addon = ...
local BankWindow = {}
addon.BankWindow = BankWindow

local CHECK_INTERVAL, OPEN_WAIT = .15, 2
local events, watching, remaining
local elapsed = 0
local frame, panel, bankType, page, tab, slots
local listeners, bagListeners = {}, {}
local bagLayouts, bagPass, bagLayoutChanged = {}, 0

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Visible(widget)
    return widget and not (widget.IsForbidden and widget:IsForbidden()) and widget:IsVisible()
end

local function Controls(window)
    if not Visible(window) then return end
    local view, types = window.BankPanel, Enum and Enum.BankType
    if not types or not Visible(view) then return end
    local kind = view.bankType
    if not Readable(kind) or type(kind) ~= "number" then return end
    local pool = view.itemButtonPool
    local count = pool and pool:GetNumActive()
    if not Readable(count) or type(count) ~= "number" then count = 0 end
    -- The stock Forever UI provisions the first character tab during opening.
    -- An empty item grid is still populated with slot buttons once that finishes.
    if kind == types.Character then
        if count < 1 then return end
    elseif kind ~= types.Account then
        return
    end
    return view, kind, count
end

function BankWindow.IsOpening()
    return watching and frame == nil
end

function BankWindow.Status()
    return frame and "ready" or watching and "opening" or "closed"
end

function BankWindow.GetFrame()
    if not frame or frame ~= _G.BankFrame then return end
    local view, kind = Controls(frame)
    if view == panel and kind == bankType then return frame end
end

function BankWindow.GetPersonalPanel()
    if BankWindow.GetFrame() and bankType == Enum.BankType.Character then return panel end
end

function BankWindow.Listen(callback)
    listeners[#listeners + 1] = callback
end

function BankWindow.ForEachBag(visit, ...)
    -- The native bag iterator can initialize Blizzard's shared container cache.
    -- OpenAllBags reads that cache on the secure path to the first bank tab.
    local combined = _G.ContainerFrameCombinedBags
    if combined then visit(combined, ...) end
    local holder = _G.ContainerFrameContainer
    local containers = holder and holder.ContainerFrames
    local limit = _G.NUM_CONTAINER_FRAMES or 16
    if PublicTable(containers) then
        for index = 1, limit do
            local bag = containers[index]
            if bag and bag ~= combined then visit(bag, ...) end
        end
    else
        for index = 1, limit do
            local bag = _G["ContainerFrame" .. index]
            if bag and bag ~= combined then visit(bag, ...) end
        end
    end
end

function BankWindow.BagSlots(bag)
    -- The native slot iterator calls GetBagSize, which can write bag.size.
    local items, count = bag.Items, bag.size
    if PublicTable(items) and Readable(count) and type(count) == "number" then return items, count end
end

local function ReadBagLayout(bag)
    if not Visible(bag) then return end
    local id = bag:GetID()
    local items, count = BankWindow.BagSlots(bag)
    if not Readable(id) then id = nil end
    local point, relative, anchor, x, y = bag:GetPoint(1)
    local prior = bagLayouts[bag]
    if not (Readable(point) and Readable(relative) and Readable(anchor) and Readable(x) and Readable(y)) then
        if prior then prior.pass = bagPass end
        return
    end
    local layout = prior or {}
    layout.pass = bagPass
    if prior and id == prior.id and items == prior.items and count == prior.count and point == prior.point
        and relative == prior.relative and anchor == prior.anchor and x == prior.x and y == prior.y then return end
    layout.id, layout.items, layout.count = id, items, count
    layout.point, layout.relative, layout.anchor, layout.x, layout.y = point, relative, anchor, x, y
    bagLayouts[bag] = layout
    bagLayoutChanged = true
end

local function CheckBagLayout()
    -- The stock bank opens bags before selecting the first tab. Sample the
    -- resulting windows from our own updater, outside the native show path.
    bagPass = bagPass + 1
    bagLayoutChanged = false
    BankWindow.ForEachBag(ReadBagLayout)
    for bag, layout in pairs(bagLayouts) do
        if layout.pass ~= bagPass then bagLayouts[bag], bagLayoutChanged = nil, true end
    end
    if bagLayoutChanged then
        for _, callback in ipairs(bagListeners) do callback() end
    end
end

local function ObserveBankType(phase)
    if addon.ActionLog then addon.ActionLog.ObserveBankType(phase) end
end

local function Notify()
    ObserveBankType(frame and "stock bank slots became ready" or "bank closed")
    for _, callback in ipairs(listeners) do callback(frame ~= nil) end
end

local function Close()
    if not watching then return end
    watching, frame, panel, bankType, page, tab, slots = false, nil, nil, nil, nil, nil, nil
    if #bagListeners == 0 then events:SetScript("OnUpdate", nil) end
    Notify()
end

local function CheckBank(passed)
    local window = _G.BankFrame
    if not Visible(window) then
        remaining = remaining - passed
        if frame or remaining <= 0 then Close() end
        return
    end
    local view, kind, count = Controls(window)
    if not view then return end
    local selectedPage, selectedTab = view.currentPage, view.selectedTabID
    if not Readable(selectedPage) then selectedPage = nil end
    if not Readable(selectedTab) then selectedTab = nil end
    if window ~= frame or view ~= panel or kind ~= bankType or selectedPage ~= page or selectedTab ~= tab or count ~= slots then
        frame, panel, bankType, page, tab, slots = window, view, kind, selectedPage, selectedTab, count
        Notify()
    end
end

local function Check(_, delta)
    elapsed = elapsed + delta
    if elapsed < CHECK_INTERVAL then return end
    local passed = elapsed
    elapsed = 0
    if watching then CheckBank(passed) end
    if #bagListeners > 0 and not BankWindow.IsOpening() then CheckBagLayout() end
end

function BankWindow.ListenBagLayout(callback)
    bagListeners[#bagListeners + 1] = callback
    if events and #bagListeners == 1 then events:SetScript("OnUpdate", Check) end
end

local function Open()
    if watching then return end
    watching, elapsed, remaining = true, 0, OPEN_WAIT
    events:SetScript("OnUpdate", Check)
end

local function IsBankInteraction(kind)
    local types = Enum and Enum.PlayerInteractionType
    return types and Readable(kind) and kind ~= nil
        and (kind == types.Banker or kind == types.CharacterBanker or kind == types.AccountBanker)
end

function BankWindow.Init()
    if events then return end
    ObserveBankType("QuestLoom initialization")
    events = CreateFrame("Frame")
    for _, event in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_LEAVING_WORLD",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "PLAYER_ENTERING_WORLD" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, kind)
        if event == "BANKFRAME_OPENED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and IsBankInteraction(kind)) then
            Open()
        elseif event == "BANKFRAME_CLOSED" or event == "PLAYER_LEAVING_WORLD"
            or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and IsBankInteraction(kind)) then
            Close()
        elseif event == "PLAYER_ENTERING_WORLD" then
            ObserveBankType("entering the world")
        end
    end)
    if Visible(_G.BankFrame) then Open() end
    if #bagListeners > 0 then events:SetScript("OnUpdate", Check) end
end
