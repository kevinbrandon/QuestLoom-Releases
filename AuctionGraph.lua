-- Plot local calendar days. Peer requests still use UTC on the wire.
local _, addon = ...
local Market, Graph = addon.AuctionMarket, {}
addon.AuctionGraph = Graph
local Read, DAY = Market.Read, 86400
local W, H = 384, 126
local frame, item, link, pinned, days = nil, nil, nil, false, 30
local allVariants = false

local function Number(value)
    return type(Read(value)) == "number" and value > 0 and value < 1e14
end

local function Prefer(row, previous)
    if not previous then return true end
    -- Two UTC dates can land on one local day. The selected provider wins.
    local peer, wasPeer = row[5] == true, previous[5] == true
    if peer ~= wasPeer then return not peer end
    return row[1] > previous[1]
end

local function History(key, house, first, now)
    local rows, utc = {}, {}
    for _, row in ipairs(Market:DailyHistory(key, house, true) or {}) do
        if type(Read(row)) == "table" and not (_G.issecrettable and _G.issecrettable(row))
            and Number(row[1]) and row[1] >= (first-1)*DAY and row[1] <= now
            and Number(row[2]) and Number(row[3]) and row[3] >= row[2] and Number(row[4]) then
            local day = Market.LocalDay(row[1])
            if day >= first and Prefer(row, rows[day]) then rows[day] = row end
            if row[5] ~= true and not row.localOnly then utc[math.floor(row[1]/DAY)] = row end
        end
    end
    return rows, utc
end

local function Day(day)
    return date("!%b %d", day*DAY)
end

local function Inspect(index)
    local chart = frame.chart
    if chart.index == index then return end
    chart.index = index
    local row = chart.rows[chart.first + index]
    chart.cursor:SetPoint("BOTTOM", chart, "BOTTOMLEFT", index*W/(days-1), 0)
    chart.cursor:Show()
    frame.day:SetText(Day(chart.first + index))
    frame.hint:SetText(row and row[5] == true and ("Peer · "..(row[6] or "Unverified").." · Check current listings before trading.") or chart.hint)
    frame.low:SetText("Min  " .. (row and Market:Money(row[2]) or "—"))
    frame.mid:SetText("Median  " .. (row and Market:Money(row[3]) or "—"))
    frame.units:SetText(row and row[4] .. " listed" or "No listing data")
end

local function Plot(series, field, low, span, r, g, b, size)
    local chart = frame.chart
    local previousX, previousY
    -- Series are sparse. Clear all 30 positions when shrinking the range.
    for i=1,30 do
        local row = i <= days and chart.rows[chart.first+i-1]
        local point = series[i]
        if row then
            if not point then
                point = chart:CreateTexture(nil, "OVERLAY")
                series[i] = point
                point:SetSize(size, size)
                point:SetColorTexture(r,g,b,1)
                point.line = chart:CreateLine(nil, "ARTWORK")
                point.line:SetThickness(2)
                point.line:SetColorTexture(r,g,b,1)
            end
            local x, y = W*(i-1)/(days-1), H*(row[field]-low)/span
            point:SetPoint("CENTER", chart, "BOTTOMLEFT", x, y)
            point:Show()
            if previousX then
                point.line:SetStartPoint("BOTTOMLEFT", chart, previousX, previousY)
                point.line:SetEndPoint("BOTTOMLEFT", chart, x, y)
                point.line:Show()
            else point.line:Hide() end
            previousX, previousY = x, y
        else
            previousX = nil
            if point then point:Hide() point.line:Hide() end
        end
    end
end

local function Draw()
    if not frame or not frame:IsShown() then return end
    local house = addon.AuctionScan.House() or Market:PlayerHouse()
    if not Market.Enabled() or not house then frame:Hide() return end
    local chart, now = frame.chart, GetServerTime()
    local first = Market.LocalDay(now) - days + 1
    local suffix = item and link and Market:SuffixKey(link)
    local key = not allVariants and suffix or item
    local rows, utc = {}, {}
    if key then rows, utc = History(key, house, first, now) end
    local exact = suffix and key == suffix and next(rows)
    if suffix and key == suffix and not exact then rows = History(item, house, first, now) end
    local source = Market.Native() and "Native" or "AuctionDB"
    if pinned and key then addon.AuctionJournal.Focus(key,house,utc) end
    for _, row in pairs(rows) do
        if row[5] == true then source = source .. " + Peer" break end
    end
    local variant = exact and " · Exact variant" or suffix and " · All variants" or ""
    local name = item and C_Item and C_Item.GetItemNameByID and Read(C_Item.GetItemNameByID(item))
    frame.title:SetText(name or (item and "Item " .. item or "Auction price history"))
    frame.source:SetText(house .. " · " .. source .. variant .. " · Unit prices · Local")
    frame.variants:SetShown(not not (exact or (suffix and allVariants)))
    frame.variants:SetText(allVariants and "Exact variant" or "All variants")
    frame.title:SetWidth(frame.variants:IsShown() and 342 or 475)
    frame.pin:SetText(pinned and "Follow hover" or "Pin item")
    frame.pin:SetEnabled(item ~= nil)
    frame.week:SetEnabled(days ~= 7)
    frame.month:SetEnabled(days ~= 30)
    local lo, hi, last, count = math.huge, 0, nil, 0
    for i=0,days-1 do
        local row = rows[first+i]
        if row then
            lo, hi = math.min(lo,row[2]), math.max(hi,row[3])
            last, count = i, count+1
        end
    end
    chart.rows, chart.first, chart.index = rows, first, nil
    chart:SetShown(last ~= nil)
    frame.detail:SetShown(last ~= nil)
    if not last then
        frame.hint:SetText(item and "No daily prices in this range. Try 30 days or scan the auction house."
            or "Hover an item in your bags or the auction house to see its price history.")
        return
    end
    local pad = math.max(1, math.ceil((hi-lo)*.08))
    local low, high = math.max(0, lo-pad), hi+pad
    for i=0,2 do chart.ticks[i]:SetText(addon.QuestGold.Coins(low+(high-low)*i/2)) end
    chart.start:SetText(Day(first))
    chart.finish:SetText(Day(first+days-1))
    Plot(chart.median, 3, low, high-low, 1,.76,.24, 7)
    Plot(chart.minimum, 2, low, high-low, .24,.87,.94, 4)
    chart.hint = count == 1 and exact and "One day for this variant. Choose All variants to compare other rolls."
        or count == 1 and "One day recorded. Scan on another day to see a trend."
        or "Hover the chart for daily prices. Gaps mark days without observations."
    Inspect(last)
end

local function Text(parent, anchor, x, y, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetPoint(anchor, x, y)
    return text
end

local function Button(label, x, width, action, y)
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(width, 23)
    b:SetPoint("TOPRIGHT", x, y or -33)
    b:SetText(label)
    b:SetScript("OnClick", action)
    return b
end

local function Build()
    frame = CreateFrame("Frame", "QuestLoomAuctionGraph", UIParent, "BackdropTemplate")
    frame:SetSize(528, 298)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    local white = "Interface\\Buttons\\WHITE8X8"
    frame:SetBackdrop({bgFile=white,edgeFile=white,edgeSize=1})
    frame:SetBackdropColor(.04,.05,.06,.98)
    frame:SetBackdropBorderColor(.55,.4,.14,1)
    addon.DragWindow(frame, "AuctionGraph", 30, 34)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT")
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.title = Text(frame,"TOPLEFT",15,-11,"GameFontNormal")
    frame.title:SetWidth(475)
    frame.title:SetJustifyH("LEFT")
    frame.title:SetWordWrap(false)
    frame.source = Text(frame,"TOPLEFT",15,-39)
    frame.variants = Button("All variants",-35,118,function() allVariants = not allVariants Draw() end,-5)
    frame.pin = Button("Pin item",-112,104,function() pinned = not pinned Draw() end)
    frame.week = Button("7d",-63,46,function() days = 7 Draw() end)
    frame.month = Button("30d",-14,46,function() days = 30 Draw() end)
    frame.hint = Text(frame,"BOTTOM",0,13)
    frame.hint:SetTextColor(.7,.8,.84)
    local chart = CreateFrame("Frame",nil,frame)
    frame.chart = chart
    chart:SetSize(W,H)
    chart:SetPoint("TOPRIGHT",-30,-78)
    chart.ticks, chart.minimum, chart.median = {}, {}, {}
    for i=0,2 do
        local grid = chart:CreateTexture(nil,"BACKGROUND")
        grid:SetSize(W,1)
        grid:SetPoint("BOTTOMLEFT",0,H*i/2)
        grid:SetColorTexture(.47,.65,.76,.32)
        local tick = chart:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        tick:SetPoint("RIGHT",chart,"BOTTOMLEFT",-10,H*i/2)
        chart.ticks[i] = tick
    end
    chart.cursor = chart:CreateTexture(nil,"BORDER")
    chart.cursor:SetSize(1,H)
    chart.cursor:SetColorTexture(1,1,1,.45)
    chart.start = Text(chart,"BOTTOMLEFT",-5,-20)
    chart.finish = Text(chart,"BOTTOMRIGHT",5,-20)
    frame.detail = CreateFrame("Frame",nil,frame)
    frame.detail:SetPoint("BOTTOMLEFT",15,40)
    frame.detail:SetSize(498,18)
    frame.day = Text(frame.detail,"LEFT",0,0)
    frame.low = Text(frame.detail,"LEFT",65,0)
    frame.low:SetTextColor(.24,.87,.94)
    frame.mid = Text(frame.detail,"LEFT",221,0)
    frame.mid:SetTextColor(1,.76,.24)
    frame.units = Text(frame.detail,"RIGHT",0,0)
    local function Hover()
        local x = GetCursorPosition()/chart:GetEffectiveScale() - chart:GetLeft()
        Inspect(math.min(days-1,math.max(0,math.floor(x/W*(days-1)+.5))))
    end
    chart:EnableMouse(true)
    chart:SetScript("OnEnter",function() chart:SetScript("OnUpdate", Hover) end)
    chart:SetScript("OnLeave",function()
        chart:SetScript("OnUpdate", nil)
        Draw()
    end)
    chart:SetScript("OnHide",function() chart:SetScript("OnUpdate", nil) end)
    Market:Listen("SCAN_DATA", Draw)
    frame:RegisterEvent("AUCTION_HOUSE_SHOW")
    frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
    frame:SetScript("OnEvent",function() C_Timer.After(0,Draw) end)
end

function Graph.Observe(id, hyperlink)
    if not Number(id) or (frame and frame:IsShown() and pinned) then return end
    if type(Read(hyperlink)) ~= "string" then hyperlink = nil end
    if item == id and link == hyperlink then return end
    item, link, allVariants = id, hyperlink, false
    Draw()
end

function Graph.Open(arg)
    if not Market:PlayerHouse() then return print("QuestLoom · Auction prices unavailable") end
    if arg and arg ~= "" then
        local id = tonumber(arg:match("item:(%d+)") or arg:match("^%d+$"))
        if not id or id < 1 or id > 10000000 then return print("Use /ql graph with an item link or item ID.") end
        item, link, allVariants = id, arg, false
        pinned = true
    else pinned = false end
    if not frame then Build() end
    frame:Show()
    frame:Raise()
    Draw()
end

-- Capture only plain Alt-left-click over the current item. Hooking a bag
-- button after its click would also pick up the stack or start a sale.
local function ClickTarget(tip)
    if not Read(_G.IsAltKeyDown()) or (IsControlKeyDown and Read(IsControlKeyDown()) ~= false)
        or (_G.IsShiftKeyDown and Read(_G.IsShiftKeyDown()) ~= false) or (InCombatLockdown and InCombatLockdown())
        or (_G.GetCursorInfo and _G.GetCursorInfo()) or not Market:PlayerHouse()
        or (tip.IsForbidden and tip:IsForbidden()) or not tip:IsShown() then return end
    local owner = Read(tip:GetOwner())
    if not owner or owner == UIParent or owner == _G.WorldFrame or (owner.IsForbidden and owner:IsForbidden())
        or not owner:IsVisible() or not owner:IsMouseOver() or (Read(owner:GetHeight()) or 999) > 128 then return end
    local _, ref, id = tip:GetItem()
    if type(Read(ref)) == "string" and ref:find("item:%d+") then return owner, ref end
    if Number(id) then return owner, tostring(id) end
end

function Graph.Init()
    local tip = GameTooltip
    if not (_G.IsAltKeyDown and tip and tip.GetItem and tip.GetOwner and tip.HookScript) then return end
    local button = CreateFrame("Button", nil, UIParent)
    button:Hide()
    button:RegisterForClicks("LeftButtonUp")
    button:SetMouseMotionEnabled(false)
    if button.SetPassThroughButtons then
        button:SetPassThroughButtons("RightButton", "MiddleButton", "Button4", "Button5")
    end
    local function Clear()
        if not button.owner then return end
        button:Hide()
        button:ClearAllPoints()
        button.owner = nil
    end
    local function Refresh()
        local owner = ClickTarget(tip)
        if not owner then return Clear() end
        if owner ~= button.owner then
            button:ClearAllPoints()
            button:SetAllPoints(owner)
            button:SetFrameStrata(owner:GetFrameStrata())
            button:SetFrameLevel(owner:GetFrameLevel()+2)
            button.owner = owner
        end
        button:Show()
    end
    button:SetScript("OnClick",function()
        local owner, ref = ClickTarget(tip)
        if owner and owner == button.owner then Graph.Open(ref) end
    end)
    for _, event in ipairs({"MODIFIER_STATE_CHANGED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED"}) do
        button:RegisterEvent(event)
    end
    -- Forever can reject CURSOR_UPDATE. ClickTarget also checks the cursor on every click.
    pcall(button.RegisterEvent, button, "CURSOR_UPDATE")
    button:SetScript("OnEvent",Refresh)
    tip:HookScript("OnShow",Refresh)
    tip:HookScript("OnHide",Clear)
    Market:Listen("SCAN_DATA",Refresh)
    Graph.RefreshClick = Refresh
end
