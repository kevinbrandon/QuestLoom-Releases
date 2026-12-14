local _, addon = ...
local BankWindow = {}
addon.BankWindow = BankWindow

local CHECK_INTERVAL, OPEN_WAIT = .15, 2
local events, watching, elapsed, remaining
local frame, panel, bankType, page, tab, slots
local listeners, bagListeners = {}, {}
local watchingBagLayout

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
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

local function WatchBagLayout()
    if #bagListeners > 0 and not watchingBagLayout and hooksecurefunc
        and type(_G.UpdateContainerFrameAnchors) == "function" then
        -- Bank OnShow opens the bags before it selects the bank type. Leave
        -- that native sequence alone and only queue work after bag layout.
        watchingBagLayout = pcall(hooksecurefunc, "UpdateContainerFrameAnchors", function()
            for _, callback in ipairs(bagListeners) do callback() end
        end)
    end
end

function BankWindow.ListenBagLayout(callback)
    bagListeners[#bagListeners + 1] = callback
    WatchBagLayout()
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
    events:SetScript("OnUpdate", nil)
    Notify()
end

local function Check(_, delta)
    elapsed = elapsed + delta
    if elapsed < CHECK_INTERVAL then return end
    local window = _G.BankFrame
    if not Visible(window) then
        remaining = remaining - elapsed
        elapsed = 0
        if frame or remaining <= 0 then Close() end
        return
    end
    elapsed = 0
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

local function Open()
    if watching then return end
    ObserveBankType("bank opening")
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
            WatchBagLayout()
            ObserveBankType("entering the world")
        end
    end)
    if Visible(_G.BankFrame) then Open() end
end
