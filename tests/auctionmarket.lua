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
    for _,name in ipairs({"QuestGold","GuildTransport","AuctionMarket","AuctionScan","AuctionGraph","AuctionPeers","AuctionJournal","GearPlanner","GuildCrafting"}) do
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
assert(lines["AH median"]=="50c")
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
    assert(lines["AH browse min (0m ago)"] == "18c" and not lines["AH median"])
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

do
    local original, barPanel, calls = CreateFrame, nil, requests
    local widget, graph = {}
    _G.UIParent = {}
    local function noop() end
    for _, key in ipairs({"SetSize","SetClampedToScreen","SetBackdrop","SetBackdropColor","SetBackdropBorderColor",
        "SetStatusBarTexture","SetStatusBarColor","SetMinMaxValues","SetAllPoints","SetColorTexture","SetHeight",
        "SetFrameStrata","EnableMouse","RegisterEvent","SetTextColor","SetWidth","SetThickness","SetJustifyH",
        "SetWordWrap","SetStartPoint","SetEndPoint","Raise"}) do
        widget[key] = noop
    end
    local function New() return setmetatable({}, {__index=widget}) end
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
            assert(owner == UIParent and not graph)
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
    assert(history:find(date("%b %d %H:%M", GetServerTime()), 1, true) and barPanel.timer.text:find("15:00"))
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
    assert(graph.title.text == "Item 3820" and graph.low.text == "Min  18c" and graph.mid.text == "Median  50c")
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
    assert(graph.low.text == "Min  40c" and graph.units.text == "7 listed")
    chart:OnLeave()
    assert(graph.low.text == "Min  15c")
    Tick(2)
    market.Receive(GetServerTime(), {[3820]="1,1,45"})
    assert(market:LastPrice(3820,"Horde")[2] == 1 and graph.low.text == "Min  15c")
    market.Commit("Neutral", GetServerTime(), {[3820]="23,26,2"})
    _G.UnitFactionGroup = function(unit) if unit == "player" then return "Horde" end end
    _G.IsShiftKeyDown = function() return true end
    Event("AUCTION_HOUSE_SHOW")
    graph:OnEvent()
    Tick(0)
    assert(graph.source.text:find("Neutral") and graph.low.text == "Min  23c")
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
    _G.CreateFrame, AuctionHouseFrame = original, nil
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

-- Two real protocol handlers on the same synthetic channel.
_G.AuctionDB, C_AuctionHouse = nil,nil
_G.IsInGuild=function() return true end
local peers, messages, blocked,activeChannel={}, {}, false, "GUILD"
local function Peer(name,priorSaved)
    local saved,opt=priorSaved or {},{}
    _G.C_ChatInfo={
        RegisterAddonMessagePrefix=function(prefix) return prefix=="QLMarket1" end,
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
    local frame=frames.CHAT_MSG_ADDON
    peers[name]={market=a.AuctionMarket,gear=a.GearPlanner,saved=saved,options=opt,journal=a.AuctionJournal,sync=a.AuctionPeers,scan=a.AuctionScan,
        fire=function(...) frame.callback(frame,"CHAT_MSG_ADDON",...) end}
    return peers[name]
end
local first,second=Peer("A"),Peer("B")
local items={["24:12721"]="51,55,1",["1:10:12345"]="1,1,1",[99999]="1000000000000,1000000000000,100000000"}
for i=1,9000 do items[i]=i..",50000,200" end
first.market.Commit("Horde",GetServerTime(),items)
Tick(7)
assert(not second.market:SavedHouse("Horde"),"Do not publish a partial stream")
Tick(840)
assert(#messages<700,"Bound packet count for a large scan")
local received=assert(second.market:SavedHouse("Horde"))
assert(received.shared and second.gear.AuctionScan().shared)
for k,v in pairs(items) do assert(received.items[k]==v) end
assert(second.market:LastPrice(5,"Horde")[5] and not next(second.saved.auctions))
assert(not second.market:LastPrice(5,"Neutral"))
for _,msg in ipairs(messages) do
    assert(msg[1]=="A" or not msg[2]:match("^[DEO]"), "No peer forwarding")
end
local function Deliver(body,source,channel)
    second.fire("QLMarket1",body,channel or "GUILD",source or "A")
end
local at=GetServerTime()
local header="|us-2-Horde|"..at.."|123456|"
-- Index 1, unit price 10, no optional fields.
local sample = "8A"
Deliver("O"..header,"A","WHISPER")
Deliver("E"..header.."1|"..sample)
for _,bad in ipairs({header:gsub("Horde","Alliance"),header:gsub("us","eu"),header:gsub("us%-2","us-1"),
    (header:gsub(tostring(at),tostring(at+100)))}) do
    Deliver("O"..bad)
    Deliver("R"..bad)
    Deliver("E"..bad.."1|"..sample)
end
assert(second.market:SavedHouse("Horde")==received)
Deliver("O"..header)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample,"C")
Deliver("D"..header.."1|"..sample)
Deliver("E"..header.."3|GA")
assert(second.market:SavedHouse("Horde")==received, "Reject gaps, mismatched senders, scopes and channels")
Deliver("O"..header)
Deliver("R"..header)
Deliver("E"..header.."1|8_")
assert(second.market:SavedHouse("Horde")==received,"Reject malformed prices")
Deliver("O"..header)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample..sample)
assert(second.market:SavedHouse("Horde")==received,"Reject duplicate keys")
Deliver("O"..header)
Deliver("R"..header)
Deliver("E"..header.."1|"..sample)
assert(second.market:LastPrice(1,"Horde")[2]==10,"A later complete peer scan can replace the prior peer scan")
second.market.Commit("Horde",at,{[1]="12,30,1"})
assert(second.market:LastPrice(1,"Horde")[2]==12)
blocked=true
local toggle, modes
local menu={CreateButton=function(self) return self end,CreateTitle=function() end,
    CreateCheckbox=function(_,_,_,set) toggle=set end,
    CreateRadio=function(_,_,_,set) modes=set end}
second.market.Menu(menu)
toggle()
assert(not second.options.auctionSharing)
modes("Disabled")
assert(not second.market:PlayerHouse())
modes("Automatic")
assert(not second.market:LastPrice(5,"Horde"))
Deliver("O"..header)
Deliver("R"..header)
assert(not second.market.Sharing())
Tick(86401)
assert(not second.market:LastPrice(5,"Horde"))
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
assert(native.market:LastPrice(42,"Horde")[2]==70 and not native.market:LastPrice(43,"Horde"))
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
    local function Give(body) reader.fire("QLMarket1",body,"PARTY","Writer") end
    Give("O"..h)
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
assert(newcomer.market:LastPrice(5,"Horde")[2]==30 and reader.market:LastPrice(5,"Horde")[2]==30)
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
    assert(client.market:LastPrice(1,"Horde")[2]==15)
    Restart()
    assert(client.market:LastPrice(1,"Horde")[2]==15, "Restore the live price immediately")
    assert(not client.market:LastPrice(1,"Alliance") and not client.market:LastPrice(1,"Neutral"))
    Tick(510)
    local journal = client.saved.auctionJournal[scope]
    local page = assert(journal.partial).next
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
    assert(not client.market:LastPrice(2,"Horde"), "Do not trade on a historical price")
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
    assert(not client.market:LastPrice(1,"Horde") and #client.market:DailyHistory(1,"Horde")==3)
    now = now + day*28
    Restart()
    assert(#client.market:DailyHistory(1,"Horde")==1)
    local disable
    client.market.Menu({CreateButton=function(self) return self end,CreateTitle=function() end,
        CreateCheckbox=function(_,_,_,set) disable=set end, CreateRadio=function() end})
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
    assert(not client.journal.Pending() and client.market:LastPrice(1200,"Horde")[2]==24)
    -- Simulate pinning an exact variant without sending the entire day.
    writer.market.Commit("Horde",GetServerTime(),catalog)
    client.journal.Focus("24:12721","Horde",{})
    Tick(4)
    local result = client.market:DailyHistory("24:12721","Horde")
    assert(#result==1 and result[1][1]==earlier and result[1][2]==2 and result[1][4]==6 and result[1][5])
    assert(CountPackets("Client","I")==1 and CountPackets("Writer","V")==1)
    assert(#client.market:DailyHistory("24:12721","Alliance")==0)
    assert(not client.market:LastPrice("24:12721","Horde"))
end
print("Verified interrupted live scan recovery and priority variant history")
