-- Synthetic Forever auction house. No live chat, items or saved records.
local now, timers, frames, tool = 1800000000, {}, {}
_G.GetTime=function() return now end
GetServerTime = function() return math.floor(now) end
_G.GetCurrentRegionName = function() return "US" end
Enum = { GameRule={PvPRuleset=1}, TooltipDataType={Item=1} }
_G.C_GameRules = { IsGameRuleActive=function(rule) return rule==1 end }
UnitFactionGroup = function() return "Horde" end
C_Timer = {After=function(delay, fn) timers[#timers+1] = {now+delay,fn} end}
local function Tick(seconds)
    local finish, steps = now+seconds, 0
    while true do
        local best
        for i,t in ipairs(timers) do if t[1]<=finish and (not best or t[1]<timers[best][1]) then best=i end end
        if not best then break end
        local event = table.remove(timers,best)
        now,steps=event[1],steps+1
        assert(steps<10000)
        event[2]()
    end
    now = finish
end
_G.CreateFrame=function()
    local frame = {}
    function frame:RegisterEvent(name) frames[name]=self end
    function frame:SetScript(_,fn) self.callback=fn end
    return frame
end
local function Event(event,...)
    local frame = frames[event]
    frame.callback(frame,event,...)
end
local function Load(account,options)
    frames={}
    local addon = {GuildProfile={ServerTime=GetServerTime}}
    for _,name in ipairs({"QuestGold","GuildTransport","ProfessionKnowledge","AuctionMarket","AuctionScan","AuctionGraph","AuctionPeers","AuctionDownload","AuctionJournal","AuctionNetwork","AuctionConsensus","AuctionBuckets","GearPlanner","GuildCrafting"}) do
        assert(loadfile(name .. ".lua"))("QuestLoom",addon)
    end
    addon.AuctionMarket.Init(account,options)
    return addon
end

local secret={}
_G.issecretvalue=function(s) return s==secret end
local requests, reads, pages, canBrowse, more = 0,0,0,false,0
local link="item:24" .. string.rep(":",12) .. "2:3524:12721"
local count=605
C_AuctionHouse={
    ReplicateItems=function() requests=requests+1 end,
    GetNumReplicateItems=function() return count end,
    GetReplicateItemInfo=function(i)
        reads=reads+1
        local item,qty,buy=24,1,900
        if i==0 then item,qty,buy=3820,10,500
        elseif i==1 then item,qty,buy=3820,2,50
        elseif i==2 then item,qty,buy=31,1,0 end
        return nil,nil,qty,nil,nil,nil,nil,0,0,buy,nil,nil,nil,secret,secret,nil,item,false
    end,
    GetReplicateItemLink=function(i) if i>2 then return link end end,
    SendBrowseQuery=function() pages=pages+1 end,
    HasFullBrowseResults=function() return more>0 end,
    RequestMoreBrowseResults=function() more=more+1 end,
    GetBrowseResults=function() return {
        {itemKey={itemID=3820},minPrice=18,totalQuantity=35},
        {itemKey={itemID=24},minPrice=1,totalQuantity=900},
        {itemKey={itemID=999},minPrice=44,totalQuantity=41},
    } end,
    GetItemKeyInfo=function(key) return {isCommodity=key.itemID~=24} end,
    IsThrottledMessageSystemReady=function() return canBrowse end,
}
_G.hooksecurefunc=function(api,name,fn)
    local old=api[name]
    api[name]=function(...) old(...) fn() end
end
_G.TooltipDataProcessor={AddTooltipPostCall=function(_,fn) tool=fn end}
local function CopperIcon(amount)
    return amount .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"
end
local lines={}
GameTooltip={AddDoubleLine=function(_,left,right) lines[left]=right end}
local account,settings={},{}
local addon=Load(account,settings)
local m=addon.AuctionMarket
assert(m.Mode()=="Automatic" and m.Native() and m:PlayerHouse()=="Horde" and m.Scope("Horde")=="us-2-Horde")
Event("AUCTION_HOUSE_SHOW")
Tick(0)
assert(requests==1)
Tick(4)
assert(addon.AuctionScan.Report():find("Wait for listings 4.00 s",1,true) and requests == 1)
Event("REPLICATE_ITEM_LIST_UPDATE")
Event("REPLICATE_ITEM_LIST_UPDATE")
assert(reads==300 and not m:SavedHouse("Horde"))
Tick(.5)
assert(reads==count and pages==0 and not m:SavedHouse("Horde"))
canBrowse=true
Tick(.5)
assert(pages==1)
Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
Tick(.5)
assert(more==1)
Event("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
local timing = addon.AuctionScan.Report()
assert(timing:find("Auction Network off · Enable in QuestLoom Config → Auction",1,true))
settings.auctionNetwork=true
assert(addon.AuctionScan.Report():find("Addon messaging unavailable",1,true))
settings.auctionNetwork=nil
assert(timing:find("Listings 605/605") and timing:find("Full scan complete · 5.50 s total",1,true))
assert(timing:find("Browse 1.50 s",1,true) and timing:find("Queries 2") and timing:find("Totals checked"))
assert(not timing:find("item:") and not timing:find("3820"))
local row=m:LastPrice(3820,"Horde")
assert(row[2]==18 and row[3]==50 and row[4]==35, "Commodity totals and weighted median")
assert(m:LastPrice(999,"Horde")[2]==44 and m:LastPrice(24,"Horde")[2]==900)
assert(not m:LastPrice(31,"Horde") and not m:LastPrice(3820,"Alliance"))
assert(m:LastPrice("24:12721","Horde")[4]==602)
assert(addon.GearPlanner.AuctionScan().variants[24][1]=="24:12721")
assert(addon.GuildCrafting.Price(3820)==18)
_G.C_Item={GetItemInfo=function() return nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,0 end}
local recipe={outputID=24,yieldMin=1,materials={{quantity=5,items={3820}}}}
assert(addon.GuildCrafting.SaleEstimate(recipe,addon.GuildCrafting.SaleContext()).profit==765)
tool(GameTooltip,{id=3820})
assert(lines["AH median"]==CopperIcon(50))
tool(GameTooltip,{id=secret,hyperlink=secret})
Event("AUCTION_HOUSE_CLOSED")
Event("AUCTION_HOUSE_SHOW")
Tick(100)
assert(requests==1, "Respect the replication cooldown")
local stamp=row[1]
Tick(810)
Event("AUCTION_HOUSE_SHOW")
Tick(0)
Event("REPLICATE_ITEM_LIST_UPDATE")
Event("AUCTION_HOUSE_CLOSED")
Tick(1)
assert(requests==2 and m:LastPrice(3820,"Horde")[1]==stamp, "Canceled replication keeps prior scan")
Tick(901)
Event("AUCTION_HOUSE_SHOW")
Tick(0)
Event("REPLICATE_ITEM_LIST_UPDATE")
Tick(0)
C_AuctionHouse.SendBrowseQuery({searchString="manual"})
Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(m:LastPrice(3820,"Horde")[2]==25 and m:LastPrice(3820,"Horde")[4]==12, "User search cannot overwrite scan")
assert(#m:DailyHistory(3820,"Horde")==1)
for _=1,35 do
    Tick(86400)
    m.Commit("Horde",GetServerTime(),{[3820]="15,18,10"})
end
assert(#m:DailyHistory(3820,"Horde")==30 and not m:LastPrice(24,"Horde"))
tool(GameTooltip,{id=3820})
assert(lines["AH 30 days"])
local events={}
_G.AuctionDB={sv={}, PlayerHouse=function() return "Horde" end,
    SavedHouse=function() return {items={[3820]=true},scans={{GetServerTime()}}} end,
    LastPrice=function() return {GetServerTime(),777,800,5} end,
    Listen=function(_,name,fn) assert(not events[name]) events[name]=fn end}
m.ProviderLoaded()
assert(not m.Native() and m:LastPrice(3820,"Horde")[2]==777)
Event("AUCTION_HOUSE_SHOW")
Tick(1)
assert(requests==3,"Automatic does not run two scanners")
m.Configure("Native")
assert(m:LastPrice(3820,"Horde")[2]==15)
m.Configure("Disabled")
assert(not m:PlayerHouse() and not m:LastPrice(3820,"Horde") and not addon.GearPlanner.AuctionScan())
Event("AUCTION_HOUSE_SHOW")
Tick(1)
assert(requests==3)
m.Configure("Automatic")
assert(events.SCAN_DATA)
m.Configure("Native")
_G.IsShiftKeyDown=function() return true end
Event("AUCTION_HOUSE_SHOW")
Tick(1)
assert(requests==3)
_G.IsShiftKeyDown=nil
_G.UnitFactionGroup=function(unit) if unit=="player" then return "Horde" end end
Event("AUCTION_HOUSE_SHOW")
Tick(0)
Event("REPLICATE_ITEM_LIST_UPDATE")
Tick(1)
Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
assert(m:LastPrice(3820,"Neutral")[2]==18 and m:LastPrice(3820,"Horde")[2]==15)
Event("AUCTION_HOUSE_CLOSED")
local reloaded=Load(account,settings)
Event("AUCTION_HOUSE_SHOW")
Tick(1)
assert(requests==4 and reloaded.AuctionMarket:LastPrice(3820,"Neutral")[2]==18)
Event("AUCTION_HOUSE_CLOSED")
_G.UnitFactionGroup=function() return "Horde" end
print("Verified native scanning, pricing consumers, interruption, cooldown, history and provider selection")

do
    -- A recent request is not a saved price. Reopening during cooldown can
    -- preview the browser without fabricating a median or sharing a scan.
    local saved, calls = {auctionAttempt=GetServerTime()-60}, requests
    local native = Load(saved, {auctionMode="Native"})
    local market, scan = native.AuctionMarket, native.AuctionScan
    Event("AUCTION_HOUSE_SHOW")
    Tick(0)
    assert(requests == calls and scan.Status():find("browse"))
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    lines = {}
    tool(GameTooltip,{id=3820})
    assert(lines["AH browse min (0m ago)"] == CopperIcon(18) and not lines["AH median"])
    assert(not market:SavedHouse("Horde") and not market:LastPrice(3820, "Horde"))
    Event("AUCTION_HOUSE_CLOSED")
    Tick(901)
    Event("AUCTION_HOUSE_SHOW")
    Tick(0)
    market.Configure("Native")
    count=0
    Event("REPLICATE_ITEM_LIST_UPDATE")
    assert(scan.Status():find("Waiting") and requests == calls+1)
    count=605
    local get, cold = C_AuctionHouse.GetReplicateItemInfo, true
    C_AuctionHouse.GetReplicateItemInfo = function(i)
        if i == 1 and cold then cold = false return end
        if i == 2 then return nil,nil,1,nil,nil,nil,nil,500,0,nil,nil,nil,nil,nil,nil,nil,31 end
        return get(i)
    end
    Event("REPLICATE_ITEM_LIST_UPDATE")
    assert(scan.Status():find("300/605"))
    assert(scan.Report():find("Empty updates 1") and scan.Report():find("Listings 300/605"))
    Tick(1)
    Event("AUCTION_HOUSE_CLOSED")
    assert(market:LastPrice(3820, "Horde")[4] == 12 and not saved.auctionFailure)
    C_AuctionHouse.GetReplicateItemInfo = get

    -- A scan begun by another addon can finish before Native is selected.
    Tick(901)
    events = {}
    market.Configure("Automatic")
    Event("AUCTION_HOUSE_SHOW")
    Tick(1)
    Event("REPLICATE_ITEM_LIST_UPDATE")
    market.Configure("Native")
    Tick(1)
    Event("AUCTION_HOUSE_CLOSED")
    assert(requests == calls+1 and market:LastPrice(3820, "Horde")[1] == GetServerTime()-1)
    Tick(901)
    Event("AUCTION_HOUSE_SHOW")
    Tick(0)
    Event("AUCTION_HOUSE_CLOSED")
    assert(scan.Status():find("closed") and scan.Status():find("Next full scan"))
    assert(Load(saved, {auctionMode="Native"}).AuctionScan.Status():find("closed"))
end
print("Verified native scan recovery, mode changes, browser-only minimums and interruption feedback")

local NewWidget
do
    local original, barPanel, calls = _G.CreateFrame, nil, requests
    local widget, graph = {}
    _G.UIParent = {}
    local function noop() end
    for _, key in ipairs({"SetSize","SetClampedToScreen","SetBackdrop","SetBackdropColor","SetBackdropBorderColor",
        "SetStatusBarTexture","SetStatusBarColor","SetMinMaxValues","SetAllPoints","SetColorTexture","SetHeight",
        "SetFrameStrata","EnableMouse","RegisterEvent","SetTextColor","SetWidth","SetThickness","SetJustifyH",
        "SetWordWrap","SetStartPoint","SetEndPoint","Raise","SetMouseMotionEnabled","SetPassThroughButtons",
        "RegisterForClicks","ClearAllPoints","SetFrameLevel"}) do
        widget[key] = noop
    end
    local function New() return setmetatable({}, {__index=widget}) end
    NewWidget = New
    function widget:SetPoint(...) self.point = {...} end
    function widget:SetScript(key, fn) self[key] = fn end
    function widget:SetText(text) self.text = text end
    function widget:SetEnabled(enabled) self.enabled = enabled end
    function widget:SetValue(value) self.value = value end
    function widget:Show() self.visible = true end
    function widget:Hide() self.visible = false end
    function widget:IsShown() return self.visible end
    function widget:SetShown(value) self.visible = value end
    widget.CreateFontString, widget.CreateTexture, widget.CreateLine = New, New, New
    _G.CreateFrame = function(kind, name, owner)
        if not owner then return original() end
        if name == "QuestLoomAuctionGraph" then
            assert(owner == _G.UIParent and not graph)
            graph = New()
            return graph
        end
        if name == "QuestLoomAuctionScan" then
            assert(kind == "Frame" and owner == AuctionHouseFrame and not barPanel)
            barPanel = New()
            return barPanel
        end
        return New()
    end
    _G.date = os.date
    _G.IsShiftKeyDown = function() return true end
    local native = Load({}, {auctionMode="Native"})
    local scan = native.AuctionScan
    assert(scan.Request():find("Visit") and requests == calls)
    Event("AUCTION_HOUSE_SHOW")
    AuctionHouseFrame = {}
    Tick(0)
    assert(barPanel.visible and barPanel.point[2] == AuctionHouseFrame and barPanel.point[3] == "BOTTOM")
    assert(barPanel.title.text:find("skipped") and barPanel.button.enabled and requests == calls)
    assert(barPanel.history.text:find("None") and barPanel.button.text == "Scan Now")
    _G.IsShiftKeyDown = nil
    local replicate = C_AuctionHouse.ReplicateItems
    C_AuctionHouse.ReplicateItems = function() return false end
    barPanel.button:OnClick()
    assert(barPanel.title.text:find("rejected") and barPanel.button.enabled)
    C_AuctionHouse.ReplicateItems = replicate
    barPanel.button:OnClick()
    assert(scan.Request():find("Waiting") and not barPanel.button.enabled and requests == calls+1)
    Event("REPLICATE_ITEM_LIST_UPDATE")
    barPanel:OnUpdate(.2)
    assert(barPanel.button.text == "Scanning")
    assert(barPanel.title.text:find("300/605 · 49%%") and barPanel.bar.value == 300/605)
    Tick(0)
    barPanel:OnUpdate(.2)
    assert(barPanel.title.text:find("commodity") and not barPanel.button.enabled)
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    barPanel:OnUpdate(1)
    assert(barPanel.bar.value == 1 and barPanel.title.text:find("complete"))
    local history = barPanel.history.text
    assert(history:find(_G.date("%b %d %H:%M", GetServerTime()), 1, true) and barPanel.timer.text:find("15:00"))
    Tick(61)
    barPanel:OnUpdate(1)
    assert(barPanel.button.text == "Cooldown")
    assert(barPanel.timer.text:find("13:59") and not barPanel.button.enabled)
    assert(scan.Request():find("13:59") and requests == calls+1)
    Tick(839)
    barPanel:OnUpdate(1)
    assert(barPanel.button.enabled and barPanel.timer.text == "" and requests == calls+1)
    assert(scan.Request():find("Waiting") and requests == calls+2)
    Tick(17)
    barPanel:OnUpdate(1)
    assert(barPanel.button.text == "Requested" and barPanel.title.text:find("Manual scan"))
    assert(barPanel.timer.text:find("17s elapsed") and barPanel.title.text:find("Waiting for WoW"))
    Tick(73)
    barPanel:OnUpdate(1)
    assert(barPanel.title.text:find("No auction listings") and barPanel.history.text == history)
    assert(scan.Report():find("Wait for listings 90.00 s",1,true) and scan.Report():find("before timeout"))
    assert(not barPanel.button.enabled and barPanel.timer.text:find("13:30"))
    native.DragWindow = noop
    barPanel.graph:OnClick()
    assert(graph.visible and graph.hint.text:find("Hover an item"))
    tool(GameTooltip, {id=24, hyperlink=link})
    assert(graph.source.text:find("Exact variant") and graph.units.text == "602 listed")
    graph.pin:OnClick()
    tool(GameTooltip, {id=3820})
    assert(graph.title.text == "Item 24")
    graph.pin:OnClick()
    tool(GameTooltip, {id=3820})
    assert(graph.title.text == "Item 3820" and graph.low.text == "Min  " .. CopperIcon(18) and graph.mid.text == "Median  " .. CopperIcon(50))
    assert(graph.hint.text:find("One day") and graph.units.text == "35 listed")
    local market, day = native.AuctionMarket, 86400
    local t = GetServerTime()
    market.Commit("Horde", t, {[3820]="20,50,31"})
    Tick(day)
    market.Commit("Horde", t+day, {[3820]="40,80,7"})
    assert(graph.chart.minimum[30].line.visible and graph.chart.median[30].line.visible)
    Tick(2*day)
    market.Commit("Horde", t+3*day, {[3820]="15,25,4"})
    assert(not graph.chart.minimum[30].line.visible and not graph.chart.minimum[29].visible)
    graph.week:OnClick()
    assert(not graph.chart.median[30].visible and graph.chart.median[7].visible)
    local chart = graph.chart
    chart.GetEffectiveScale = function() return 1 end
    chart.GetLeft = function() return 0 end
    _G.GetCursorPosition = function() return 256 end
    chart:OnEnter()
    chart:OnUpdate()
    assert(graph.low.text == "Min  " .. CopperIcon(40) and graph.units.text == "7 listed")
    chart:OnLeave()
    assert(graph.low.text == "Min  " .. CopperIcon(15))
    Tick(2)
    market.Receive(GetServerTime(), {[3820]="1,1,45"})
    assert(market:LastPrice(3820,"Horde")[2] == 15 and graph.low.text == "Min  " .. CopperIcon(15), "Unsolicited observation ignored")
    market.Commit("Neutral", GetServerTime(), {[3820]="23,26,2"})
    _G.UnitFactionGroup = function(unit) if unit == "player" then return "Horde" end end
    _G.IsShiftKeyDown = function() return true end
    Event("AUCTION_HOUSE_SHOW")
    graph:OnEvent()
    Tick(0)
    assert(graph.source.text:find("Neutral") and graph.low.text == "Min  " .. CopperIcon(23))
    _G.IsShiftKeyDown = nil
    _G.UnitFactionGroup = function() return "Horde" end
    native.AuctionGraph.Open("99999")
    assert(not graph.chart.visible and graph.hint.text:find("No daily"))
    native.AuctionMarket.Configure("Disabled")
    assert(not graph.visible)
    assert(not barPanel.visible and scan.Request():find("disabled"))
    native.AuctionMarket.Configure("Native")
    Tick(0)
    assert(barPanel.visible)
    Event("AUCTION_HOUSE_CLOSED")
    assert(not barPanel.visible)

    -- Arizona: yesterday evening and this morning are both Dec 30 UTC.
    local saved, current, evening = {}, 1798655400, 1798609133
    local clock, oldTip = GetServerTime, GameTooltip
    _G.GetServerTime = function() return current end
    _G.date = function(format, at)
        if format:sub(1,1)=="!" then return os.date(format, at) end
        return os.date("!"..format, at-7*3600)
    end
    local prior=Load(saved,{auctionMode="Native"})
    prior.AuctionMarket.Commit("Horde", evening, {[15289]="191800,208500,10",["15289:12751"]="195500,195500,1"})
    local second = evening + 600
    prior.AuctionMarket.Commit("Horde", second, {[15289]="191800,208500,10",["15289:12751"]="195500,195500,1"})
    prior.AuctionMarket.Commit("Horde", current, {[15289]="152462,152462,2",["15289:12724"]="152462,152462,2"})
    local data=saved.auctions["us-2-Horde"]
    assert(#data.history==0 and #data.localHistory==1 and data.localHistory[1].at==second)
    local alt, held, combat, catcher, owner = false, false, false, nil, New()
    local bow = "item:15289"..string.rep(":",12).."1:12724"
    local ref = bow
    owner.GetFrameStrata = function() return "MEDIUM" end
    owner.GetFrameLevel = function() return 4 end
    owner.GetHeight = function() return 36 end
    owner.IsMouseOver, owner.IsVisible = function() return true end, function() return true end
    _G.GameTooltip = New()
    GameTooltip.HookScript = widget.SetScript
    GameTooltip.GetItem = function() return "Bow", ref end
    GameTooltip.GetOwner = function() return owner end
    _G.IsAltKeyDown = function() return alt end
    _G.InCombatLockdown = function() return combat end
    _G.GetCursorInfo = function() if held then return "item" end end
    local make = _G.CreateFrame
    local registered = {}
    _G.CreateFrame = function(kind, name, parent, ...)
        if kind == "Button" and parent == _G.UIParent then
            catcher = New()
            function catcher.RegisterEvent(_, event)
                if event == "CURSOR_UPDATE" then error("Attempt to register unknown event CURSOR_UPDATE") end
                registered[event] = true
            end
            return catcher
        end
        return make(kind,name,parent,...)
    end
    graph = nil
    local loaded = Load(saved,{auctionMode="Native"})
    assert(registered.MODIFIER_STATE_CHANGED and registered.PLAYER_REGEN_DISABLED and registered.PLAYER_REGEN_ENABLED)
    loaded.DragWindow = noop
    local focus, utc
    loaded.AuctionJournal.Focus = function(key, _, rows) focus, utc = key, rows end
    GameTooltip:Show()
    GameTooltip:OnShow()
    assert(not catcher.visible)
    alt, held = true, true
    catcher:OnEvent()
    assert(not catcher.visible)
    held, combat = false, true
    catcher:OnEvent()
    assert(not catcher.visible)
    combat = false
    catcher:OnEvent()
    assert(catcher.visible)
    held = true
    catcher:OnClick()
    assert(not graph, "A drag begun without CURSOR_UPDATE must still block Alt-click")
    held = false
    catcher:OnClick()
    assert(graph.visible and graph.variants.visible and focus=="15289:12724" and graph.units.text=="2 listed")
    assert(graph.chart.minimum[30].visible and not graph.chart.minimum[29])
    loaded.AuctionGraph.Observe(3820)
    assert(graph.title.text=="Item 15289" and graph.pin.text=="Follow hover")
    graph.variants:OnClick()
    assert(focus==15289 and graph.source.text:find("All variants") and graph.source.text:find("Local"))
    assert(graph.chart.minimum[29].visible and graph.chart.minimum[30].line.visible)
    local today=math.floor(current/86400)
    assert(utc[today][1]==current and not utc[today-1] and loaded.AuctionMarket.NativeDays()[today].at==current)
    assert(#loaded.AuctionMarket:DailyHistory(15289,"Horde")==1,"Graph-only history never alters trading prices")
    graph.variants:OnClick()
    assert(not graph.chart.minimum[29].visible and graph.chart.minimum[30].visible)
    ref = "item:3820"
    catcher:OnClick()
    assert(graph.title.text=="Item 3820" and not graph.variants.visible)
    GameTooltip:OnHide()
    assert(not catcher.visible)
    current=current+30*86400
    loaded.AuctionMarket.Commit("Horde",current,{[15289]="120000,130000,4"})
    assert(not saved.auctions["us-2-Horde"].localHistory)
    _G.IsAltKeyDown, _G.InCombatLockdown, _G.GetCursorInfo = nil,nil,nil
    _G.GetServerTime, _G.GameTooltip, _G.date = clock,oldTip,os.date
    _G.CreateFrame, AuctionHouseFrame, _G.UIParent = original, nil, nil
end
print("Verified scan panel, Shift and manual starts, progress, failure feedback, countdown and cleanup")

-- Read and browse can finish in either order. Simulate a 10 microsecond
-- listing operation to hit the time budget before the hard count cap.
do
    local prior, clock = C_AuctionHouse.GetReplicateItemInfo, 0
    _G.GetTimePreciseSec = function() return now + clock end
    C_AuctionHouse.GetReplicateItemInfo = function(i)
        clock = clock + .00001
        return prior(i)
    end
    local native = Load({}, {auctionMode="Native"})
    local market, scan = native.AuctionMarket, native.AuctionScan
    count, reads = 4800, 0
    Event("AUCTION_HOUSE_SHOW")
    Tick(0)
    Event("REPLICATE_ITEM_LIST_UPDATE")
    assert(reads >= 450 and reads <= 550, "Bound expensive slices by elapsed time")
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(not market:SavedHouse("Horde"), "An early browse result cannot publish partial prices")
    Tick(0)
    assert(market:LastPrice(3820,"Horde")[4] == 35 and market:LastPrice("24:12721","Horde")[4] == 4797)
    Tick(901)
    Event("AUCTION_HOUSE_SHOW")
    Tick(0)
    Event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(4.1)
    assert(scan.Report():find("Browse timed out") and market:LastPrice(3820,"Horde")[4] == 12)
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    assert(market:LastPrice(3820,"Horde")[4] == 12, "Ignore late browse replies")
    Event("AUCTION_HOUSE_CLOSED")
    count, C_AuctionHouse.GetReplicateItemInfo, _G.GetTimePreciseSec = 605, prior, nil
end
print("Verified timed auction batches, earlier browse results and bounded extra wait")

do
    _G.AuctionDB = nil
    local calls, before, beforeRead = requests, pages, reads
    local native = Load({}, {auctionMode="Native"})
    local scan = native.AuctionScan
    Event("AUCTION_HOUSE_SHOW")
    assert(requests==calls+1 and scan.Status():find("Auto scan"), "Request immediately on open")
    Tick(.3)
    assert(pages==before+1 and reads==beforeRead, "Browse while waiting without reading stale listings")
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    Tick(15)
    assert(scan.Status():find("Browse complete") and scan.Status():find("Waiting for WoW"))
    assert(not native.AuctionMarket:SavedHouse("Horde") and reads==beforeRead)
    count=0
    Event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(.3)
    count=605
    Tick(.3)
    assert(scan.Report():find("First listing event 15.30 s · Browse pages 1",1,true))
    assert(scan.Report():find("First browse page 0.30 s",1,true))
    assert(native.AuctionMarket:LastPrice(3820,"Horde")[4]==35 and pages==before+1)
    assert(requests==calls+1 and reads==beforeRead+605, "Recover one empty notification without another scan")
    Event("AUCTION_HOUSE_CLOSED")

    -- A visit during the last few seconds of cooldown gets one automatic
    -- attempt. A player search prevents the background browse pass.
    Tick(880)
    Event("AUCTION_HOUSE_SHOW")
    assert(scan.Status():find("Auto scan in"))
    C_AuctionHouse.SendBrowseQuery({searchString="my search"})
    before=pages
    Tick(7)
    assert(requests==calls+2 and pages==before and scan.Status():find("Auto scan"))
    Event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(901)
    assert(requests==calls+2 and pages==before and scan.Status():find("Ready"))
    Event("AUCTION_HOUSE_CLOSED")

    _G.InCombatLockdown=function() return true end
    Event("AUCTION_HOUSE_SHOW")
    Tick(2)
    assert(requests==calls+2 and scan.Status():find("combat"))
    _G.InCombatLockdown=nil
    Tick(1)
    assert(requests==calls+3)
    Event("AUCTION_HOUSE_CLOSED")
    Event("AUCTION_HOUSE_SHOW")
    Tick(1)
    Event("AUCTION_HOUSE_CLOSED")
    Tick(901)
    assert(requests==calls+3, "Closing the auction house cancels a queued scan")

    more=0
    Event("AUCTION_HOUSE_SHOW")
    Tick(.3)
    Event("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    Tick(21)
    assert(scan.Report():find("Browse timed out") and scan.Status():find("Waiting for WoW"))
    before=pages
    Event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(0)
    assert(scan.Status():find("Full scan complete") and pages==before)
    assert(native.AuctionMarket:LastPrice(3820,"Horde")[4]==12)
    Event("AUCTION_HOUSE_CLOSED")
end
print("Verified automatic eligibility, early browsing and recovery from an empty first update")

-- A recycled profession row can represent a different recipe from the selected craft.
do
    _G.AuctionDB, C_AuctionHouse = nil, nil
    local enter, shown, followed, button = nil, 0, nil, {}
    _G.EventRegistry = {RegisterCallback=function(_, event, fn, owner)
        assert(event == "Professions.RecipeListOnEnter")
        enter = function(info) fn(owner, button, {recipeInfo=info}) end
    end}
    local original = GameTooltip
    GameTooltip = {
        SetOwner=function(_, anchor, side) assert(anchor == button and side == "ANCHOR_RIGHT") end,
        SetText=function(_, name) lines = {title=name} end,
        AddDoubleLine=original.AddDoubleLine,
        Show=function() shown=shown+1 end,
    }
    local client = Load({}, {})
    local market = client.AuctionMarket
    client.AuctionGraph.Observe = function(id) followed=id end
    _G.C_TradeSkillUI = {
        GetRecipeOutputItemData=function(spell)
            if spell == 2666 then return {itemID=2857} end
            if spell == 123 then return {hyperlink=link} end
            return {itemID=secret, hyperlink=secret}
        end,
        GetRecipeSchematic=function(spell)
            if spell == 456 then return {outputItemID=12345} end
            if spell == 2666 or spell == 123 then
                return {quantityMin=spell==123 and 2 or 1, reagentSlotSchematics={
                    {quantityRequired=10, reagents={{itemID=2840}}}}}
            end
        end,
    }
    market.Commit("Horde", GetServerTime()-86400, {[2857]="20,25,1"})
    market.Commit("Horde", GetServerTime(), {[2857]="30,45,8", [2840]="4,5,30", [2666]="1,2,3", ["24:12721"]="50,60,1"})
    local belt = {recipeID=2666, name="Runed Copper Belt"}
    enter(belt)
    assert(followed==2857 and lines.title==belt.name and lines["AH min (0m ago, 8 listed)"]==CopperIcon(30))
    assert(lines["AH median"]==CopperIcon(45) and lines["AH 30 days"] and lines["AH confidence"]:find("Verified"))
    assert(lines["Materials per craft"]==CopperIcon(40) and lines["AH cut (5%)"]==CopperIcon(1))
    assert(lines["Est. profit per craft"]=="|cffff8585-" .. CopperIcon(11) .. "|r")
    assert(lines["AH 30 days"]==CopperIcon(20) .. " - " .. CopperIcon(25))
    _G.C_CurrencyInfo = {GetCoinTextureString=function(value, size)
        assert(size==12)
        return value .. "|Tcoin|t"
    end}
    enter({recipeID=123, name="Rolled gear"})
    assert(followed==24 and lines["AH median"]=="60|Tcoin|t")
    assert(lines["Est. profit per craft"]=="|cff8fe3a1+55|Tcoin|t|r","Price both units using the exact variant")
    _G.C_CurrencyInfo = nil
    enter({recipeID=456, name="Unlisted craft"})
    assert(followed==12345 and not lines["AH median"] and lines["Auction House"]=="No buyout recorded")
    enter({recipeID=789, name="Spell only"})
    enter({recipeID=secret, name="Restricted"})
    enter(secret)
    market.Configure("Disabled")
    enter(belt)
    assert(shown==3, "Skipped recipes leave the stock tooltip alone")
    _G.AuctionDB={sv={}, PlayerHouse=function() return "Horde" end, SavedHouse=function() return {} end,
        LastPrice=function(_, id) if id==2857 then return {GetServerTime(),77,23456,4} end end}
    market.Configure("Automatic")
    enter(belt)
    assert(lines["Est. profit per craft"]=="No recent reagent buyout")
    assert(shown==4 and lines["AH median"]=="2|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t "
        .. "34|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t " .. CopperIcon(56),
        "AuctionDB recipe prices include gold, silver and copper icons")
    lines={}
    tool(GameTooltip,{id=2857})
    assert(not lines["AH median"], "Ordinary item tooltips still defer to AuctionDB")
    GameTooltip, _G.EventRegistry, _G.C_TradeSkillUI = original, nil, nil
end
print("Verified profession recipe hover, output variants, history and price providers")

-- Two real protocol handlers on the same synthetic channel.
_G.AuctionDB, C_AuctionHouse = nil,nil
_G.IsInGuild=function() return true end
local peers, messages, blocked,activeChannel={}, {}, false, "GUILD"
local function Peer(name,priorSaved,options)
    local saved,opt=priorSaved or {},options or {auctionNetwork=true}
    _G.C_ChatInfo={
        RegisterAddonMessagePrefix=function(prefix) return prefix=="QLMarket2" end,
        SendAddonMessage=function(prefix,body,channel)
            assert(#body<=240 and channel==activeChannel)
            messages[#messages+1]={name,body}
            for target,peer in pairs(peers) do
                if not blocked and target~=name then peer.fire(prefix,body,channel,name) end
            end
            return 0
        end,
    }
    local a=Load(saved,opt)
    a.DragWindow = function() end
    function a.AuctionMarket:Display(key,house) return self:Quote(key,house,true) end
    local frame, handlers=frames.CHAT_MSG_ADDON, frames
    peers[name]={download=a.AuctionDownload,buckets=a.AuctionBuckets,network=a.AuctionNetwork,craft=a.GuildCrafting,market=a.AuctionMarket,gear=a.GearPlanner,saved=saved,options=opt,journal=a.AuctionJournal,sync=a.AuctionPeers,scan=a.AuctionScan,
        event=function(event) handlers[event].callback(handlers[event],event) end,
        fire=function(...) frame.callback(frame,"CHAT_MSG_ADDON",...) end}
    return peers[name]
end
local first,second=Peer("A"),Peer("B")
local items={["24:12721"]="51,55,1",["1:10:12345"]="1,1,1",[99999]="1000000000000,1000000000000,100000000"}
for i=1,9000 do items[i]=i..",50000,200" end
first.market.Commit("Horde",GetServerTime(),items)
Tick(7)
assert(not second.market:SavedHouse("Horde"),"Do not publish a partial stream")
Tick(73)
do
    local status = second.scan.Report()
    assert(status:find("/9003 entries",1,true) and status:find("entries/s") and status:find("B/s"))
    assert(status:match("~%d+:%d%d left") and status:find("Next page") and status:find("0/30 days saved"))
    assert(status:find("New requests paused") and tonumber(status:match("Last beacon (%d+)s")) < 61)
    assert(not second.market:SavedHouse("Horde"),"No publication before the final checksum")
end
Tick(200)
assert(second.market:SavedHouse("Horde"),"9,003 prices should finish within 280 simulated seconds")
Tick(567)
assert(#messages<700,"Bound packet count for a large scan")
local received=assert(second.market:SavedHouse("Horde"))
assert(received.shared and second.gear.AuctionScan().shared)
for k,v in pairs(items) do assert(received.items[k]==v) end
assert(second.market:Display(5,"Horde")[5] and not next(second.saved.auctions))
assert(not second.market:Display(5,"Neutral"))
for _,msg in ipairs(messages) do
    assert(msg[1]=="A" or not msg[2]:match("^[DEO]"), "No peer forwarding")
end
local function Deliver(body,source,channel)
    second.fire("QLMarket2",body,channel or "GUILD",source or "A")
end
local at=GetServerTime()
local header="|us-2-Horde|"..at.."|123456|"
-- Index 1, unit price 10, no optional fields.
local sample = "8A"
local function Signature(peer,data,base)
    local signature
    peer.buckets.Index(data,function() return true end,function(index) signature=(base or "").."|"..index.root end)
    return assert(signature)
end
local summary = Signature(second,{[1]="10,10,1"})
Deliver("O"..header,"A","WHISPER")
Deliver("E"..header.."1|"..sample)
for _,bad in ipairs({header:gsub("Horde","Alliance"),header:gsub("us","eu"),header:gsub("us%-2","us-1"),
    (header:gsub(tostring(at),tostring(at+100)))}) do
    Deliver("O"..bad)
    Deliver("R"..bad)
    Deliver("E"..bad.."1|"..sample)
end
assert(second.market:SavedHouse("Horde")==received)
Deliver("O"..header..summary)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample,"C")
Deliver("D"..header.."1|"..sample)
Deliver("E"..header.."3|GA")
assert(second.market:SavedHouse("Horde")==received, "Reject gaps, mismatched senders, scopes and channels")
Deliver("O"..header..summary)
Deliver("R"..header)
Deliver("E"..header.."1|8_")
assert(second.market:SavedHouse("Horde")==received,"Reject malformed prices")
Deliver("O"..header..summary)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample..sample)
assert(second.market:SavedHouse("Horde")==received,"Reject duplicate keys")
Deliver("O"..header..summary)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample)
assert(second.market:Display(1,"Horde")[2]==10,"A later complete peer scan can replace the prior peer scan")
second.market.Commit("Horde",at,{[1]="12,30,1"})
assert(second.market:Display(1,"Horde")[2]==12)
blocked=true
local toggle, modes
local menu={CreateButton=function(self) return self end,CreateTitle=function() end,
    CreateCheckbox=function(_,label,_,set) if label=="QuestLoom Auction Network" then toggle=set end end,
    CreateRadio=function(_,_,_,set) modes=set end}
second.market.Menu(menu)
toggle()
assert(not second.options.auctionNetwork)
modes("Disabled")
assert(not second.market:PlayerHouse())
modes("Automatic")
assert(not second.market:Display(5,"Horde"))
Deliver("O"..header..summary)
Deliver("R"..header)
assert(not second.market.Sharing())
Tick(86401)
assert(not second.market:Display(5,"Horde"))
-- A scanner joining a party can supply an existing local AHDB scan to
-- a native client even if the party's initial query went unanswered.
blocked,peers,activeChannel=false,{},"PARTY"
_G.IsInGuild=function() return false end
_G.IsInGroup=function() return true end
_G.IsInRaid=function() return false end
local native=Peer("Reader")
Tick(15)
local stampDB=GetServerTime()-600
local database={items={[42]=true,[43]=true},scans={{stampDB}}}
_G.AuctionDB={sv={}, PlayerHouse=function() return "Horde" end,
    SavedHouse=function() return database end,
    LastPrice=function(_,id) return {id==42 and stampDB or stampDB-3600,70,82,20} end}
local provider=Peer("Supplier")
Tick(30)
assert(not provider.market.Native() and native.market.Native())
assert(not native.market:Display(42,"Horde") and not native.market:Display(43,"Horde"), "Imported data cannot vouch for its own provenance")
Tick(86401)
assert(not native.market:SavedHouse("Horde"),"Expire peer data based on original scan time")
print("Verified bounded auction exchange, exact variants, scope, atomicity, freshness and opt-out")

-- Lose the initial offer, then recover via the periodic poll. Use more than
-- 20,000 rows so the previous cap would leave the second client empty.
native.market.Configure("Disabled")
provider.market.Configure("Disabled")
peers, messages, blocked, _G.AuctionDB = {}, {}, true, nil
local sender, reader = Peer("Writer"), Peer("Reader")
local all = {["24:12721"]="88,99,17"}
for i=1,29000 do all[i]="30,40,2" end
sender.market.Commit("Horde",GetServerTime(),all)
Tick(15)
assert(not reader.market:SavedHouse("Horde"))
blocked, messages = false, {}
Tick(60)
assert(reader.sync.Status():find("Receiving"))
Tick(750)
local original = assert(reader.market:SavedHouse("Horde"))
assert(original.items[29000] and original.items["24:12721"] and original.shared)
local function CountPackets(who, ops)
    local packets = 0
    for _, msg in ipairs(messages) do
        if msg[1]==who and ops:find(msg[2]:sub(1,1),1,true) then packets=packets+1 end
    end
    return packets
end
messages = {}
Tick(120)
assert(CountPackets("Reader","Q")==2 and CountPackets("Writer","Q")==2)
assert(CountPackets("Writer","DEOUZ")==0, "No prices when current")
local changed = {}
for k,v in pairs(all) do changed[k]=v end
changed[2], changed[3], changed[4], changed[5] = "30,40,5","30,43,2","29,40,2",nil
changed["24:12721"], changed["24:12722"] = nil, "88,99,2"
sender.market.Commit("Horde",GetServerTime(),changed)
Tick(15)
local patched = assert(reader.market:SavedHouse("Horde"))
assert(patched ~= original and patched.shared and original.items[5] and not patched.items[5])
assert(not patched.items["24:12721"] and patched.items["24:12722"] == "88,99,2")
for k,v in pairs(changed) do assert(patched.items[k]==v) end
assert(CountPackets("Writer","DE")==0 and CountPackets("Writer","UZ")==1 and CountPackets("Reader","P")==1)
assert(reader.sync.Status():find("6 changes") and reader.sync.Status():find("2 removed"))
assert(not next(reader.saved.auctions))
local peerReport = reader.scan.Report()
assert(peerReport:find("\nPeer patch · 6 changes",1,true) and peerReport:find("PARTY · Last poll"))
assert(not peerReport:find("Writer") and sender.scan.Report():find("Last sent · Patch · 6 changes"))
-- Ignore the wrong base and a gap, without altering the published table.
local function BadPatch(revision, seq)
    local h="|us-2-Horde|"..GetServerTime().."|123455|"
    local function Give(body) reader.fire("QLMarket2",body,"PARTY","Writer") end
    Give("O"..h..Signature(reader,{[1]="10,10,1"},patched.revision))
    Give("P"..h..patched.revision)
    Give("U"..h..revision.."|1|80")
    Give("Z"..h..revision.."|"..seq.."|GA")
    assert(reader.market:SavedHouse("Horde")==patched and patched.items[1])
end
BadPatch("1:2",2)
BadPatch(patched.revision,3)
Tick(65)
messages = {}
sender.market.Commit("Horde",GetServerTime(),changed)
Tick(12)
local fresh = assert(reader.market:SavedHouse("Horde"))
assert(fresh.at > patched.at and fresh.items[1] and reader.sync.Status():find("0 changes"))
assert(CountPackets("Writer","Z")==1)
-- A fresh listener and a patch-capable listener get one shared full stream.
Tick(60)
messages = {}
local newcomer=Peer("Third")
sender.market.Commit("Horde",GetServerTime(),all)
Tick(750)
assert(CountPackets("Writer","Z")==0 and CountPackets("Writer","E")==1)
assert(newcomer.market:Display(5,"Horde")[2]==30 and reader.market:Display(5,"Horde")[2]==30)
assert(reader.sync.Status():find("Full peer scan"))
messages = {}
reader.market.Configure("Disabled")
Tick(130)
assert(CountPackets("Reader","QPR")==0)
print("Verified minute polling, large scans, variant and quantity patches, removals, invalid patches and mixed listeners")

-- Simulate a fresh UI process by discarding all timers and recreating peers
-- from the account data alone. No live addon state crosses this boundary.
do
    local day, scope = 86400, "us-2-Horde"
    local writer, client
    local function Restart()
        messages, peers, timers = {}, {}, {}
        writer, client = Peer("Archive",writer and writer.saved), Peer("Client",client and client.saved)
    end
    Restart()
    local today = math.floor(now/day)
    local function At(age) return (today-age)*day+60 end
    local prior, recent = {}, {}
    for i=1,29000 do prior[i],recent[i]="50,200,10","50,200,10" end
    prior[2], prior[3], prior["24:12721"] = nil, "80,90,40", "88,98,1"
    recent[4], recent["24:12345"] = nil, "5,6,100"
    writer.market.Commit("Horde",At(30),{[1]="7,9,1"})
    writer.market.Commit("Horde",At(3),prior)
    writer.market.Commit("Horde",At(2),recent)
    writer.market.Commit("Horde",GetServerTime(),{[1]="15,25,4",[3]="30,40,10"})
    Tick(10)
    assert(client.market:Display(1,"Horde")[2]==15)
    Restart()
    assert(client.market:Display(1,"Horde")[2]==15, "Restore the live price immediately")
    assert(not client.market:Display(1,"Alliance") and not client.market:Display(1,"Neutral"))
    Tick(510)
    local journal = client.saved.auctionJournal[scope]
    local page = assert(journal.partial).next
    local progress = client.scan.Report()
    assert(progress:find("entries/s") and not progress:find(" left"),"Historical pages have no total for an ETA")
    assert(page > 2 and not journal.days[today-2] and #client.market:DailyHistory(1,"Horde")==1)
    Restart()
    Tick(553)
    local resumed
    for _, msg in ipairs(messages) do
        if msg[1]=="Client" and msg[2]:sub(1,1)=="B" then resumed=msg[2]:match("|0:"..page.."$") break end
    end
    assert(resumed, "Request the next missing page after reload")
    for _, msg in ipairs(messages) do
        if msg[2]:sub(1,1)=="J" then
            assert(msg[2]:find("|0:"..page.."|",1,true),"Sender must skip the saved pages")
            break
        end
    end
    assert(journal.days[today-2] and journal.days[today-2].blocks and not journal.partial)
    Tick(120)
    assert(journal.days[today-3] and not journal.days[today-30])
    local patches = 0
    for _, msg in ipairs(messages) do
        if msg[1]=="Archive" and msg[2]:find("|"..At(3).."|",1,true) and msg[2]:match("^[JK]") then
            patches = patches+1
            assert(msg[2]:find("|"..At(2)..":1|",1,true))
        end
    end
    assert(patches==1, "Sparse reverse patch fits one page")
    for key,value in pairs(prior) do
        local point = client.market:DailyHistory(key,"Horde")[1]
        assert(point[1]==At(3) and table.concat(point,",",2,4)==value)
    end
    local history=client.market:DailyHistory(3,"Horde")
    assert(#history==3 and history[1][2]==80 and history[2][2]==50 and history[3][2]==30 and history[1][5])
    assert(#client.market:DailyHistory(2,"Horde")==1 and #client.market:DailyHistory(4,"Horde")==1)
    assert(client.market:DailyHistory("24:12721","Horde")[1][2]==88)
    assert(client.market:DailyHistory("24:12345","Horde")[1][4]==100)
    assert(not client.market:Display(2,"Horde"), "Do not trade on a historical price")
    assert(not next(client.saved.auctions) and CountPackets("Client","AJK")==0)
    messages={}
    Tick(125)
    assert(CountPackets("Archive","AJK")==0, "No replay of covered days")
    client.market.Commit("Horde",At(2),{[3]="90,99,1"})
    assert(client.market:DailyHistory(3,"Horde")[2][2]==90, "Prefer own observation")
    Restart()
    assert(#client.market:DailyHistory(3,"Horde")==3 and client.scan.Report():find("Peer history"))
    timers, peers = {}, {}
    now = now + 86401
    client = Peer("Client",client.saved)
    assert(not client.market:Display(1,"Horde") and #client.market:DailyHistory(1,"Horde")==3)
    now = now + day*28
    Restart()
    assert(#client.market:DailyHistory(1,"Horde")==1)
    local disable
    client.market.Menu({CreateButton=function(self) return self end,CreateTitle=function() end,
        CreateCheckbox=function(_,label,_,set) if label=="QuestLoom Auction Network" then disable=set end end,
        CreateRadio=function() end})
    disable()
    assert(not next(client.saved.auctionJournal) and not client.market.Sharing())
end
print("Verified durable peer prices, resumable history, reverse deltas, UTC expiry and opt-out")

do
    messages, peers, timers = {}, {}, {}
    local writer, client = Peer("Writer"), Peer("Client")
    local day = 86400
    local utc = math.floor(now/day)
    local earlier = (utc-5)*day+37
    local catalog = {}
    for i=1,1200 do catalog[i]="24,69,2" end
    writer.market.Commit("Horde",earlier,{["24:12721"]="2,4,6",[24]="1,2,3"})
    writer.market.Commit("Horde",GetServerTime(),catalog)
    Tick(11)
    local partial = assert(client.journal.Pending())
    assert(partial.next>1 and not client.market:SavedHouse("Horde"))
    client.market.Configure("Disabled")
    Tick(46)
    local total = CountPackets("Writer","DE")
    messages = {}
    client = Peer("Client",client.saved)
    Tick(45)
    assert(CountPackets("Client","L")==1 and CountPackets("Writer","DE")==total-partial.next+1)
    assert(not client.journal.Pending() and client.market:Display(1200,"Horde")[2]==24)
    -- Simulate pinning an exact variant without sending the entire day.
    writer.market.Commit("Horde",GetServerTime(),catalog)
    client.journal.Focus("24:12721","Horde",{})
    Tick(4)
    local result = client.market:DailyHistory("24:12721","Horde")
    assert(#result==1 and result[1][1]==earlier and result[1][2]==2 and result[1][4]==6 and result[1][5])
    assert(CountPackets("Client","I")==1 and CountPackets("Writer","V")==1)
    assert(#client.market:DailyHistory("24:12721","Alliance")==0)
    assert(not client.market:Display("24:12721","Horde"))
end
print("Verified interrupted live scan recovery and priority variant history")

-- Two clients use their own AH API and the actual guild / party protocol.
do
    local calls = {}
    local function Scanner(name, disabled)
        calls[name] = 0
        C_AuctionHouse = {
            ReplicateItems=function() calls[name]=calls[name]+1 end,
            GetNumReplicateItems=function() return 1 end,
            GetReplicateItemInfo=function() return nil,nil,1,nil,nil,nil,nil,5,0,42,nil,nil,nil,nil,nil,nil,42 end,
        }
        local saved={auctionNetwork={["us-2-Horde"]={}}}
        for _,source in ipairs({"First","Second","Joining","Visitor"}) do
            saved.auctionNetwork["us-2-Horde"][source]={score=60,seen=GetServerTime(),updated=GetServerTime(),confirmed=GetServerTime()-1000}
        end
        local client=Peer(name,saved,{auctionNetwork=not disabled})
        if not disabled then
            local priorTime = GetServerTime()-1800
            saved.auctions["us-2-Horde"] = {at=priorTime,scans={{priorTime}},history={},items={[99]="1,1,1"}}
        end
        return client
    end
    local function Pair()
        messages, peers, timers, blocked = {}, {}, {}, false
        local a,b=Scanner("First"),Scanner("Second")
        a.event("AUCTION_HOUSE_SHOW")
        b.event("AUCTION_HOUSE_SHOW")
        Tick(3)
        assert(calls.First+calls.Second==1, "One automatic full request per market")
        if calls.First==1 then return a,b end
        return b,a
    end
    local leader, other = Pair()
    Tick(19)
    assert(calls.First+calls.Second==1 and other.scan.Status():find("Another player"))
    assert(other.scan.Report():find("Peer scanning") and leader.scan.Report():find("Scanning locally"))
    local joining=Scanner("Joining")
    joining.event("AUCTION_HOUSE_SHOW")
    Tick(3)
    assert(calls.Joining==0 and joining.scan.Status():find("Another player"))
    leader.event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(35)
    assert(other.market:Display(42,"Horde")[2]==42 and joining.market:Display(42,"Horde")[5])
    assert(other.scan.Status():find("Using peer scan") and not other.saved.auctionAttempt)
    assert(calls.First+calls.Second+calls.Joining==1)
    other.scan.Request()
    assert(other.scan.Status():find("Manual scan") and calls.First+calls.Second==2)
    Tick(8)
    assert(calls.First+calls.Second==2, "No second request from a pending automatic attempt")

    leader,other = Pair()
    leader.event("AUCTION_HOUSE_CLOSED")
    Tick(6)
    assert(calls.First+calls.Second==2 and other.scan.Status():find("Auto scan"), "Take over on abort")
    leader,other = Pair()
    assert(leader.scan.Report():find("Scanning locally"))
    blocked=true
    Tick(23)
    assert(calls.First+calls.Second==2 and other.scan.Status():find("Auto scan"), "Take over after missed heartbeats")

    messages, peers, timers, blocked = {}, {}, {}, false
    local solo = Scanner("Local",true)
    solo.event("AUCTION_HOUSE_SHOW")
    assert(calls.Local==1 and #messages==0, "Sharing opt-out keeps immediate local scans")
    local neutral=Scanner("Neutral")
    _G.UnitFactionGroup=function(unit) if unit=="player" then return "Horde" end end
    neutral.event("AUCTION_HOUSE_SHOW")
    assert(calls.Neutral==1 and #messages==0, "Neutral auctioneers never coordinate")
    _G.UnitFactionGroup=function() return "Horde" end

    activeChannel="GUILD"
    _G.IsInGuild=function() return true end
    _G.IsInGroup=function() return false end
    leader,other=Pair()
    leader.event("REPLICATE_ITEM_LIST_UPDATE")
    Tick(18)
    assert(other.market:Display(42,"Horde")[5])
    other.event("AUCTION_HOUSE_CLOSED")
    local visitor=Scanner("Visitor")
    visitor.event("AUCTION_HOUSE_SHOW")
    Tick(80) -- Respect the channel cooldown after the first broadcast.
    assert(calls.Visitor==0 and visitor.market:Display(42,"Horde")[5], "Use a recent guild scan")
    Tick(810)
    assert(calls.Visitor==1, "An older peer snapshot cannot suppress the next scan")

    messages, peers, timers = {}, {}, {}
    solo=Scanner("Test")
    solo.fire("QLMarket2","S|us-2-Alliance|"..GetServerTime().."|123456|","GUILD","Invalid")
    solo.fire("QLMarket2","S|us-2-Horde|"..(GetServerTime()-30).."|123456|","GUILD","Invalid")
    solo.event("AUCTION_HOUSE_SHOW")
    Tick(2)
    assert(calls.Test==1, "Ignore wrong markets and stale scanner announcements")
end
print("Verified automatic scanner election, heartbeat, handoff, manual override and isolation")

-- Fresh consent and provenance survive reload without turning a remembered
-- contact into a current subscriber.
do
    messages,peers,timers = {},{},{}
    local scope = "us-2-Horde"
    local client = Peer("Client",nil,{auctionSharing=true})
    Tick(65)
    assert(#messages == 0 and not client.market.Sharing())
    client.options.auctionNetwork = true
    client.market.Configure("Disabled")
    assert(client.scan.Report():find("Auction prices disabled",1,true))
    client.market.Configure("Native")
    _G.C_ChatInfo.InChatMessagingLockdown = function() return true end
    assert(client.scan.Report():find("WoW chat restrictions",1,true))
    _G.C_ChatInfo.InChatMessagingLockdown = nil
    client.sync.Reset()
    local function Hello(name,i)
        client.fire("QLMarket2","N|"..scope.."|"..GetServerTime().."|"..(10000000+i).."|0|0","GUILD",name)
    end
    local sources = {"A","B","C","D","E"}
    local prices = {150,155,148,7500,152}
    local ore = 2770
    local start = GetServerTime()
    for i,name in ipairs(sources) do
        Hello(name,i)
        assert(client.network.Peer(name).score == 50)
        Tick(1)
        local price = prices[i]
        local value = price..","..price..",12"
        assert(client.market.Receive(GetServerTime(),{[ore]=value},name))
        if i == 1 then
            assert(not client.market:LastPrice(ore,"Horde") and not client.craft.Price(ore))
            assert(client.market:Display(ore,"Horde")[6]=="Unverified")
            tool(GameTooltip,{id=ore})
            assert(lines["AH confidence"]:find("Unverified"))
        end
    end
    assert(client.market:Display(ore,"Horde")[2]==152)
    local journal=client.saved.auctionJournal[scope]
    assert(journal.witnesses[1].source=="D" and journal.witnesses[1].quarantine[ore])
    client.market.Commit("Horde",start,{[ore]="150,150,1"})
    assert(client.network.Peer("A").score==56 and client.network.Peer("D").score==50)
    local quote=client.market:LastPrice(ore,"Horde")
    assert(quote[6]=="High" and quote[2]==151 and client.craft.Price(ore)==151)
    for _=1,10 do client.journal.Audit() end
    assert(client.network.Peer("A").score==56)
    client.network.Command("peers revoke e")
    assert(journal.current.source=="D" and client.market:LastPrice(ore,"Horde")[2]==150)
    client.network.Command("peers revoke d")
    client.network.Command("peers revoke c")
    client.network.Command("peers revoke b")
    assert(client.market:LastPrice(ore,"Horde")[6]=="Moderate")
    timers,peers = {},{}
    client=Peer("Client",client.saved)
    assert(client.network.Report():find("0 active") and client.network.Peer("A").score==56)
    Hello("A",1)
    client.network.Invalid("A")
    assert(client.network.Peer("A").score==31 and not client.network.Trusted("A"))
    client.network.Invalid("A")
    client.network.Invalid("A")
    assert(not client.network.Allowed("A") and not journal.current)
    now=now+86400
    assert(client.network.Allowed("A") and client.network.Peer("A").score==1)
    for i=1,300 do now=now+1 Hello("Player"..i,i+10) end
    assert(client.network.Report():find("16 active") and client.network.Report():find("256 remembered"))
    assert(not client.network.Peer("A"))
    client.network.Leave()
    assert(not next(client.saved.auctionJournal) and not next(client.saved.auctionNetwork))
    assert(client.saved.auctions[scope].items[ore])
end
print("Verified explicit consent, median and MAD quarantine, local confirmation, revocation, recovery and peer limits")

do
    messages,peers,timers = {},{},{}
    local writer,client = Peer("NewWriter"),Peer("Client")
    client.market.Commit("Horde",GetServerTime()-60,all)
    writer.market.Commit("Horde",GetServerTime(),changed)
    Tick(115)
    local data = client.market:SavedHouse("Horde")
    assert(data.source=="NewWriter" and not data.items[5] and not data.items["24:12721"],client.sync.Report())
    for key,value in pairs(changed) do assert(data.items[key]==value) end
    assert(CountPackets("NewWriter","M")>0 and CountPackets("Client","W")>0)
    assert(CountPackets("NewWriter","DE")==0 and CountPackets("NewWriter","Z")==1)
    assert(client.sync.Status():find("6 changes") and #messages<120)
    print("Verified 29,000-item reconciliation from different baselines with six changes in "..#messages.." messages")
end

do
    messages,peers,timers = {},{},{}
    local client = Peer("Client")
    local filters = {}
    assert(not client.buckets.Duplicate(filters,"first"))
    for i=0,31 do filters.recent.bits[i]=4294967295 end
    assert(not client.buckets.Duplicate(filters,"second"),"Bloom false positive cannot discard a record")
    assert(client.buckets.Duplicate(filters,"first"))
    for i=1,130 do assert(not client.buckets.Duplicate(filters,tostring(i))) end
    assert(not client.buckets.Duplicate(filters,"first"),"Rotate out old pages")
    local scope = "us-2-Horde"
    local function Give(body) client.fire("QLMarket2",body,"GUILD","Sender") end
    local snapshotAt = GetServerTime()
    Give("N|"..scope.."|"..snapshotAt.."|12341234|"..snapshotAt.."|0|0")
    local initial={[1]="10,10,1",[2]="10,10,1"}
    assert(client.market.Receive(snapshotAt-20,initial,"Sender","100000:123456"))
    local h = "|"..scope.."|"..snapshotAt.."|100001|"
    Give("O"..h..Signature(client,{[1]="12,12,1",[2]="10,10,1"},"100000:123456"))
    Give("P"..h.."100000:123456")
    Give("U"..h.."100000:123456|1|8B")
    Give("U"..h.."100000:123456|1|8B")
    assert(client.journal.Pending().next==2 and client.network.Peer("Sender").score==50)
    Give("Z"..h.."100000:123456|2|")
    assert(client.journal.Current().items==initial and not client.journal.Pending())
    assert(client.sync.Channels().GUILD.forceFull,"Reject a structurally valid patch with the wrong root")
    assert(not client.sync.ScanDelay("Horde"),"No local baseline forces verification")
    client.market.Commit("Horde",snapshotAt-1000,{[3]="20,20,1"})
    client.network.Peer("Sender").confirmed=snapshotAt
    client.network.Peer("Sender").score=55
    assert(client.sync.ScanDelay("Horde")==5)
    client.saved.auctions[scope].scans[1][1]=snapshotAt-21600
    assert(not client.sync.ScanDelay("Horde"),"Periodically scan despite a trusted price")
end

do
    -- Only a responder with the original observer's permission can fill a
    -- pinned graph gap. It cannot become a second source or another relay.
    messages,peers,timers = {},{},{}
    local function Join(name)
        return Peer(name,nil,{auctionNetwork=true,auctionRelay=true})
    end
    local origin,bridge=Join("Origin"),Join("Bridge")
    local snapshotAt = GetServerTime()
    local past = snapshotAt-2*86400
    origin.market.Commit("Horde",past,{[2770]="111,112,1"})
    origin.market.Commit("Horde",snapshotAt,{[2770]="155,155,1"})
    Tick(96)
    assert(bridge.market:DailyHistory(2770,"Horde")[1][2]==111)
    bridge.market.Commit("Horde",GetServerTime(),{[2770]="155,155,1"})
    assert(bridge.network.Trusted("Origin"))
    peers.Origin = nil
    origin.market.Configure("Disabled")
    local recipient = Join("Recipient")
    Tick(10)
    recipient.journal.Focus(2770,"Horde",{})
    Tick(6)
    local history = recipient.market:DailyHistory(2770,"Horde",true)
    assert(history[1][1]==past and history[1][6]=="Relayed")
    assert(CountPackets("Bridge","v")==1 and #recipient.market:DailyHistory(2770,"Horde")==1)
    assert(not recipient.market:LastPrice(2770,"Horde"))
    assert(recipient.network.Peer("Bridge").score==50)
    bridge.network.Leave()
    assert(not recipient.network.Peer("Bridge") and #recipient.market:DailyHistory(2770,"Horde",true)==0)
end

do
    messages,peers,timers = {},{},{}
    local early,rich,client = Peer("Early"),Peer("Rich"),Peer("Client")
    local snapshotAt = GetServerTime()
    early.market.Commit("Horde",snapshotAt-86401,{[1]="100,100,1"})
    rich.market.Commit("Horde",snapshotAt-3*86400,{[1]="100,100,1"})
    rich.market.Commit("Horde",snapshotAt-86402,{[1]="100,100,1"})
    -- Issue the client's request before competing history polls can occupy
    -- either provider with a different listener's missing day.
    client.journal.Poll(client.sync.Channels().GUILD)
    Tick(36)
    local previousDay = math.floor((snapshotAt-86401)/86400)
    local recovered=client.saved.auctionJournal["us-2-Horde"].days[previousDay]
    assert(recovered and recovered.source=="Rich","Select coverage over first response")
end
print("Verified rolling duplicate checks, checksum rejection, periodic verification, one-hop isolation and history selection")

do
    messages,peers,timers = {},{},{}
    local client = Peer("Consumer")
    local when = GetServerTime()
    local function Introduce(name,id)
        client.fire("QLMarket2","N|us-2-Horde|"..when.."|"..id.."|"..when.."|0|0","GUILD",name)
    end
    Introduce("One",11000001)
    Introduce("Two",11000002)
    client.market.Receive(when-2,{[1]="150,150,1"},"One")
    client.market.Receive(when-1,{[1]="7500,7500,1"},"Two")
    local disputed,confidence=client.market:Display(1,"Horde")
    assert(not disputed and confidence=="Suspicious" and not client.craft.Price(1))
    tool(GameTooltip,{id=1})
    assert(lines["AH confidence"]:find("Suspicious"))
    client.network.Command("peers revoke two")
    assert(client.market:Display(1,"Horde")[2]==150 and #client.market:DailyHistory(1,"Horde")==1)
    client.network.Command("peers restore two")
    Introduce("Two",11000002)
    local function DuplicateOutliers(key)
        local list={}
        for _,name in ipairs({"One","Two"}) do
            client.network.Observation(list,{at=when,source=name},"7500,7500,1")
        end
        client.network.Consensus(key,list,{when,150,150,1},true)
    end
    DuplicateOutliers(1)
    DuplicateOutliers(2)
    for _,name in ipairs({"One","Two"}) do
        local p=client.network.Peer(name)
        assert(p.linked>when and p.score==40)
    end
    assert(not client.scan.Report():find("Two"))
end
print("Verified conflict labels, retraction, correlated outliers and private reputation")

-- Simulate competing guild traffic, then a client refusing an upload.
do
    messages, peers, timers = {}, {}, {}
    local source = Peer("Source")
    local channel = source.sync.Channels()[activeChannel]
    local wire, transfer = source.sync, {}
    local packet = ("x"):rep(240)
    for _=1,3 do assert(wire.Send(channel,packet)) end
    local delay
    local function Pump()
        delay = wire.SendPage(channel,packet,transfer,Pump)
    end
    Pump()
    assert(delay==false and source.sync.Report():find("Upload budget waits 1"))
    Tick(.41)
    assert(#messages==3)
    Tick(.02)
    assert(#messages==4 and delay==.48, "Resume once the 210 missing bytes refill")
    Tick(.5)
    local send = _G.C_ChatInfo.SendAddonMessage
    _G.C_ChatInfo.SendAddonMessage = function() return false end
    Pump()
    assert(delay==false and source.sync.Report():find("Failed sends 1"))
    _G.C_ChatInfo.SendAddonMessage = send
    Tick(.75)
    assert(#messages==4,"Preserve backoff after a failed client send")
    Tick(1.1)
    assert(#messages==5 and delay==.48)
end
print("Verified byte pacing, shared budget refill and client send backoff")

do
    messages, peers, timers = {}, {}, {}
    local writer, client = Peer("Writer"), Peer("Client")
    local checked, change, view
    client.market.Menu({
        CreateCheckbox=function(_,label,get,set)
            if label=="Show peer download progress automatically" then checked,change=get,set end
        end,
        CreateButton=function(self,label,action)
            if label=="View peer download" then view=action end
            return self
        end,
        CreateTitle=function() end, CreateRadio=function() end,
    })
    assert(not checked() and client.options.showAuctionDownloads==nil)
    local savedCreateFrame, panel, close = _G.CreateFrame
    _G.UIParent = {}
    _G.CreateFrame = function(_,name,parent,template)
        local widget = NewWidget()
        if name == "QuestLoomAuctionDownload" then
            assert(not panel and parent==_G.UIParent)
            panel = widget
        elseif template=="UIPanelCloseButton" then close=widget end
        return widget
    end
    local data = {}
    for i=1,1500 do data[i]="3,10,1" end
    writer.market.Commit("Horde",GetServerTime(),data)
    Tick(18)
    assert(not panel and client.sync.Download().count>0, "Peer prices download silently by default")
    change()
    assert(checked() and client.options.showAuctionDownloads and panel.visible)
    change()
    assert(not checked() and not panel.visible and client.market.Sharing())
    change()
    assert(panel.visible and panel.label.text=="Guild · Current prices")
    panel:OnUpdate(.5)
    assert(panel.bar.visible and panel.bar.value>0 and panel.bar.value<1)
    assert(panel.speed.text:find("entries/s") and panel.time.text:find("left"))
    assert(panel.count.text:find("/ 1500") and not client.market:SavedHouse("Horde"))
    local fraction = panel.bar.value
    close:OnClick()
    Tick(3)
    assert(not panel.visible)
    view()
    change()
    assert(not checked() and client.options.showAuctionDownloads==false)
    assert(panel.visible and panel.bar.value > fraction, "Hiding the panel must not interrupt a download")
    Tick(30)
    panel:OnUpdate(1)
    assert(panel.label.text=="Download complete" and panel.bar.value==1)
    assert(client.market:SavedHouse("Horde").items[1500]=="3,10,1")
    close:OnClick()
    change()
    assert(checked() and not panel.visible, "Enabling progress should not open an idle panel")
    local updates = {}
    for i=1,1500 do updates[i]="4,10,1" end
    writer.market.Commit("Horde",GetServerTime(),updates)
    Tick(17)
    assert(panel.visible, "Opting in should show the next long transfer automatically")
    panel:OnUpdate(.5)
    assert(panel.label.text=="Guild · Price changes" and not panel.bar.visible)
    assert(panel.count.text:find("changes") and not panel.time.text:find("left"))
    client.market.Configure("Disabled")
    panel:OnUpdate(.6)
    assert(panel.label.text=="Download interrupted")
    _G.CreateFrame, _G.UIParent = savedCreateFrame, nil
end
print("Verified live download UI, dismissal, progress, manual reopening and patch display")

do
    messages, peers, timers = {}, {}, {}
    local writer, client, other = Peer("Writer"), Peer("Reader"), Peer("Other")
    local deliver, missed, missedEnd = client.fire
    client.fire = function(prefix,body,...)
        if not missed and body:match("^D|[^|]+|%d+|%d+|138|") then
            missed = true
            assert(client.journal.Pending().next == 138)
            return
        end
        if not missedEnd and body:match("^E|") then
            missedEnd = true
            return
        end
        deliver(prefix,body,...)
    end
    writer.market.Commit("Horde",GetServerTime(),items)
    Tick(100)
    assert(missed and client.journal.Pending().next > 139 and writer.sync.Busy())
    assert(CountPackets("Reader","L")==1 and CountPackets("Other","L")==0)
    assert(not client.journal.Current() and not other.journal.Current())
    Tick(180)
    assert(missedEnd and CountPackets("Reader","L")==2 and CountPackets("Writer","E")==2)
    assert(client.journal.Current().items[9000] == items[9000] and other.journal.Current().items[9000]==items[9000])
    assert(not client.journal.Pending() and client.network.Peer("Writer").score==50)
end
print("Verified live gap repair, duplicate pages for other listeners and lost final page recovery")

do
    messages, peers, timers = {}, {}, {}
    local writer, client = Peer("Writer"), Peer("Reader")
    writer.market.Commit("Horde",GetServerTime(),items)
    Tick(24)
    local saved = assert(client.journal.Pending())
    client.market.Configure("Disabled")
    Tick(260)
    local state = writer.sync.Channels().GUILD
    assert(state.replay.complete)
    -- Reload with a saved cursor but no source online.
    peers, timers, messages = {}, {}, {}
    client = Peer("Reader",client.saved)
    local savedCreateFrame, panel, close = _G.CreateFrame
    _G.UIParent = {}
    _G.CreateFrame = function(_,name,_,template)
        local widget = NewWidget()
        if name=="QuestLoomAuctionDownload" then panel=widget
        elseif template=="UIPanelCloseButton" then close=widget end
        return widget
    end
    Tick(9)
    local report = client.scan.Report()
    assert(report:find("Peer download paused") and report:find("Next page "..saved.next))
    assert(not report:find("Checking peers every minute") and not report:find("Writer"))
    assert(not panel, "Reloading saved pages must respect the default hidden preference")
    client.options.showAuctionDownloads=true
    client.download.Restore()
    assert(panel.visible and panel.label.text=="Guild · Paused" and panel.bar.visible)
    assert(panel.bar.value==saved.count/9003 and panel.time.text=="Next page "..saved.next and panel.speed.text=="Waiting for source")
    assert(not client.sync.Busy() and not client.market:SavedHouse("Horde"))
    close:OnClick()
    Tick(62)
    assert(not panel.visible and CountPackets("Reader","L")==0)
    client.download.Open()
    assert(panel.visible and panel.bar.value==saved.count/9003)
    -- The original peer returns just after a poll. Its beacon triggers a
    -- request immediately without discarding the verified page sequence.
    peers.Writer = writer
    writer.network.Beacon(state,true)
    Tick(3)
    panel:OnUpdate(.5)
    assert(CountPackets("Reader","L")==1 and panel.bar.value>saved.count/9003)
    assert(panel.label.text=="Guild · Current prices" and not client.journal.Current())
    _G.CreateFrame, _G.UIParent = savedCreateFrame, nil
end
print("Verified paused download UI after reload, preserved fraction, dismissal and resume on discovery")

-- A lost request can put a listener outside the old 16-page
-- replay window. Simulate a client missing a longer stretch as well as
-- a lost request. The sender must keep the other listener moving.
do
    messages, peers, timers = {}, {}, {}
    local writer, client, other = Peer("Writer"), Peer("Reader"), Peer("Other")
    local deliver, missedRequest = writer.fire
    writer.fire = function(prefix, body, channel, sourceName)
        if sourceName == "Reader" and body:match("^L|.*|147$") and not missedRequest then
            missedRequest = true
            return
        end
        deliver(prefix, body, channel, sourceName)
    end
    local receive, missed, blockedUntil, otherCount = client.fire
    client.fire = function(prefix, body, ...)
        if body:match("^D|[^|]+|%d+|%d+|147|") and not missed then
            assert(client.journal.Pending().next == 147)
            missed, blockedUntil, otherCount = true, now + 10, other.journal.Pending().count
        end
        if missed and now < blockedUntil and body:match("^[DE]|") then return end
        receive(prefix, body, ...)
    end
    writer.market.Commit("Horde", GetServerTime(), items)
    Tick(115)
    assert(missed and missedRequest)
    assert(client.journal.Pending().next > 147, "Resume a large gap before the next poll")
    assert(other.journal.Pending().count > otherCount and not other.journal.Current())
    assert(CountPackets("Other","L") == 0 and CountPackets("Reader","L") <= 4)
    assert(not client.journal.Current())
    Tick(220)
    for _, peer in ipairs({client, other}) do
        assert(peer.journal.Current().items[9000] == items[9000] and not peer.journal.Pending())
        assert(peer.network.Peer("Writer").score == 50)
    end
end
print("Verified live recovery past page 147 with lost requests and a second listener")


do
    messages, peers, timers = {}, {}, {}
    local writer, client = Peer("Writer"), Peer("Reader")
    local receive, droppedAt = client.fire
    client.fire = function(prefix, body, ...)
        if body:match("^D|[^|]+|%d+|%d+|147|") and not droppedAt then droppedAt = now end
        if droppedAt and body:match("^[DE]|") then return end
        receive(prefix, body, ...)
    end
    writer.market.Commit("Horde", GetServerTime(), items)
    Tick(100)
    local saved = assert(client.journal.Pending())
    assert(droppedAt and saved.next == 147 and not client.journal.Current())
    local report = client.scan.Report()
    assert(report:find("Peer download paused") and report:match("Next poll in %d+s") and report:find("Next page 147"), report)
    client.fire = receive
    Tick(36)
    assert(client.journal.Pending().next > saved.next and writer.sync.Report():find("Replayed"))
    assert(client.sync.Download().header == saved.header, "Keep the original upload and saved entries")
    Tick(260)
    assert(client.journal.Current().items[9000] == items[9000] and not client.journal.Pending())
end
print("Verified paused progress at page 147 and resumption on the next scheduled poll")
