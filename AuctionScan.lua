local _, addon = ...
local Market, Scan = addon.AuctionMarket, {}
addon.AuctionScan = Scan
local Read = Market.Read
local api, account, job, open, browsing, openHouse, skip, received, searched, previewed
local COOLDOWN, TIMEOUT = 900, 90
local panel, pendingStart, coordinating
local Clock = GetTimePreciseSec or GetTime or GetServerTime
local lastFull, lastPreview
local BUDGET, BATCH = .005, GetTimePreciseSec and 1800 or 300
local BROWSE_TAIL, EARLY_BROWSE = 4, 20

local function Positive(n)
    return type(Read(n)) == "number" and n > 0 and n < 1e13 and n == math.floor(n)
end

local function Table(t)
    return type(Read(t)) == "table" and not (_G.issecrettable and _G.issecrettable(t))
end

local function LastScan()
    local cvar = _G.C_CVar
    local other = _G.AuctionDB and cvar and cvar.GetCVar and tonumber(Read(cvar.GetCVar("ahdbLastScan")) or "")
    return math.max(other or 0, account.auctionAttempt or 0)
end

function Scan.House()
    return openHouse
end

-- Both the panel and manual requests use the scanner's actual eligibility.
-- Only the listing pass has a known denominator.
local function State()
    if not Market.Enabled() then return "Auction prices disabled" end
    if not Market.Native() then return "AuctionDB active · Select Native to scan with QuestLoom" end
    if not api or not GetServerTime then return "Native scanning unavailable on this client" end
    if not Market.Scope(Market:PlayerHouse()) or (open and not openHouse) then return "Auction market unavailable" end
    if job then
        if job.preview then return "Checking browse minimums…" end
        if job.phase == "wait" then
            local elapsed = math.max(0, GetServerTime() - job.at)
            local s = job.stats
            local progress = s.pages > 0 and (" · Browse pages " .. s.pages) or " · Full list requested"
            if s.queryEnd and not job.reason then progress = " · Browse complete" end
            return s.trigger .. " · Waiting for WoW" .. progress .. " · Keep open", false, nil,
                string.format("%ds elapsed · %ds timeout", elapsed, TIMEOUT)
        end
        if job.phase == "browse" or job.phase == "totals" then return "Checking commodity totals…", false, 1 end
        if job.phase == "links" then
            return "Checking delayed links · " .. job.linkIndex .. "/" .. job.stats.linkCount, false, 1
        end
        if job.phase == "prices" or job.read == job.total then return "Processing prices…", false, 1 end
        local count, total = job.read or 0, job.total
        local format = BreakUpLargeNumbers or tostring
        return string.format("Reading listings · %s/%s · %d%%", format(count), format(total),
            math.floor(100*count/total)), false, count/total
    end

    local last = LastScan()
    local left = last + COOLDOWN - GetServerTime()
    local why = account.auctionAttempt == last and account.auctionFailure
    if left > 0 then
        local house = openHouse or Market:PlayerHouse()
        local saved = Market.Stamp(Market.LocalHouse(house))
        local timer = string.format(pendingStart and "Auto scan in %d:%02d" or "Next full scan in %d:%02d", math.floor(left/60), left%60)
        if why then return why, false, nil, timer end
        if saved >= last then return "Full scan complete", false, 1, timer end
        if account.auctionAttempt ~= last then return "AuctionDB used the scan", false, nil, timer end
        return "No new full scan for " .. house, false, nil, timer
    end
    if not open then
        if account.auctionFailure then return account.auctionFailure .. " · Reopen to retry" end
        return "Visit an auction house to scan"
    end
    if InCombatLockdown and InCombatLockdown() then return "Waiting for combat to end" end
    if coordinating then return coordinating .. " · Scan Now to run your own", true end
    if account.auctionFailure then return account.auctionFailure .. " · Ready to retry", true end
    if skip then return "Automatic scan skipped", true end
    return "Ready to scan", true
end

function Scan.Status()
    local label, _, _, timer = State()
    return timer and label .. " · " .. timer or label
end

-- Retain only counters and timings, never the scan's item map or coroutine.
local function Begin(work, origin)
    local now = Clock()
    work.stats = {start=now, since=now, phase=work.phase, origin=origin, house=work.house,
        slices=0, busy=0, peak=0, requests=0, pages=0, throttles=0, empty=0, trigger=work.trigger}
    if work.preview then lastPreview = work.stats else lastFull = work.stats end
end

local function Phase(work, phase, outcome)
    local s, now = work.stats, Clock()
    s[s.phase] = now - s.since
    s.since, s.phase, work.phase = now, phase, phase
    if outcome then s.outcome, s.elapsed = outcome, now-s.start end
end

function Scan.Report()
    local lines = {"QuestLoom · Auction scan · " .. Market.Mode(), Scan.Status()}
    local function Describe(s)
        if not s then return end
        local now = Clock()
        local function Seconds(phase)
            return s[phase] or (s.phase == phase and now-s.since or 0)
        end
        local function Add(format, ...)
            lines[#lines+1] = string.format(format, ...)
        end
        Add("%s · %s · %s · %.2f s total", s.house, s.origin, s.outcome or s.phase, s.elapsed or now-s.start)
        if s.trigger then
            Add("%s · First listing event %s · Browse pages %d", s.trigger,
                s.firstEvent and string.format("%.2f s", s.firstEvent) or (s.outcome and "unobserved" or "pending"), s.pages)
        end
        Add("Listings %d/%d · Batch cap %d · Empty updates %d · Retries %d · Delayed links %d",
            s.readCount or 0, s.total or 0, BATCH, s.empty, s.retries or 0, s.linkCount or 0)
        Add("Wait for listings %.2f s · Read %.2f s · Links %.2f s · Prices %.2f s",
            Seconds("wait"), Seconds("read"), Seconds("links"), Seconds("prices"))
        Add("Browse %.2f s · Totals %.2f s · Queries %d · Throttle waits %d · %s",
            Seconds("browse"), Seconds("totals"), s.requests, s.throttles, s.browseResult or "No browse result")
        if s.firstPage then Add("First browse page %.2f s", s.firstPage) end
        if s.queryStart then
            Add("Browse including overlap %.2f s · Links recovered %d",
                (s.queryEnd or now)-s.queryStart, s.recovered or 0)
        end
        Add("Processing slices %d · Active %.1f ms · Longest %.1f ms", s.slices, s.busy*1000, s.peak*1000)
    end
    Describe(lastFull)
    if not lastFull then lines[#lines+1] = "No full scan timed since login or reload." end
    if lastPreview and (not lastFull or lastPreview.start > lastFull.start) then Describe(lastPreview) end
    lines[#lines+1] = "Stage times include frame waits. Active time measures work inside processing slices."
    if addon.AuctionPeers and addon.AuctionPeers.Report then lines[#lines+1] = addon.AuctionPeers.Report() end
    return table.concat(lines, "\n")
end

local function Abort(reason)
    if job then Phase(job, "done", reason) end
    if job and not job.preview then
        account.auctionFailure = reason
        addon.AuctionPeers.ScanEnded(false)
    end
    job = nil
end

local function CancelStart()
    pendingStart, coordinating = nil, nil
    addon.AuctionPeers.CancelBid()
end

function Scan.Cancel()
    CancelStart()
    Abort("Price source changed")
    if panel then panel:Hide() end
end

-- Every pass, including sorting prices by item and applying commodity totals,
-- yields between batches. No owner or bidder fields are read or saved.
local function Run(work, task)
    local thread = coroutine.create(task)
    local function Step()
        if job ~= work then return end
        local s, started = work.stats, Clock()
        work.deadline, work.chunk = started+BUDGET, 0
        local ok, err = coroutine.resume(thread)
        local duration = Clock()-started
        s.slices, s.busy, s.peak = s.slices+1, s.busy+duration, math.max(s.peak, duration)
        s.readCount = work.read
        if not ok then
            Abort("Scan processing failed")
            if _G.geterrorhandler then _G.geterrorhandler()(err) end
        elseif coroutine.status(thread) ~= "dead" then C_Timer.After(0, Step) end
    end
    if addon.Profiler then Step = addon.Profiler.Wrap("Auction scan slice", Step) end
    Step()
end

-- Check in small blocks so cheap work can fill the same frame. GetTime is
-- constant within a frame on some clients, hence the independent count cap.
local function CheckBudget(work)
    work.chunk = work.chunk+50
    if work.chunk >= BATCH or Clock() >= work.deadline then coroutine.yield() end
end

local function Finish(work, reason)
    work.stats.browseResult = reason or "Totals checked"
    Phase(work, "done", work.preview and "Preview ended" or "Full scan complete")
    job = nil
    if work.preview then
        Market.Preview(work.house, work.at, work.items)
    else
        account.auctionFailure = nil
        Market.Commit(work.house, work.at, work.items)
        addon.AuctionPeers.ScanEnded(true)
    end
end

-- Browse pages arrive alongside the listing pass. Only merge complete
-- totals after validating and pricing the full replication.
local function Merge(work)
    if work.reason then return Finish(work, work.reason) end
    if work.busy or not open then return Finish(work, "Browse interrupted") end
    Phase(work, "totals")
    local results = api.GetBrowseResults()
    if not Table(results) then return Finish(work, "Browse interrupted") end
    Run(work, function()
        for index, row in ipairs(results) do
            local key = Table(row) and row.itemKey
            local id = Table(key) and key.itemID
            if Positive(id) and Positive(row.totalQuantity) and Positive(row.minPrice) then
                local info = not work.preview and api.GetItemKeyInfo(key)
                if work.preview then
                    work.items[id] = math.min(work.items[id] or row.minPrice, row.minPrice)
                elseif Table(info) and Read(info.isCommodity) then
                    local prior = work.items[id]
                    local low, median, count
                    if prior then low, median, count = prior:match("^(%d+),(%d+),(%d+)$") end
                    if row.totalQuantity > (tonumber(count) or 0) then
                        local price = math.min(tonumber(low) or row.minPrice, row.minPrice)
                        work.items[id] = table.concat({price, median or price, row.totalQuantity}, ",")
                    end
                end
            end
            if index % 50 == 0 then CheckBudget(work) end
        end
        Finish(work)
    end)
end

local function EndBrowse(work, reason)
    work.query, work.reason = nil, reason
    work.stats.queryEnd, work.stats.browseResult = Clock(), reason or "Browse complete"
    if work.phase == "browse" then Merge(work) end
end

local function Browse(work)
    if not open or work.busy or not api.SendBrowseQuery or not api.GetBrowseResults
        or not api.HasFullBrowseResults or not api.RequestMoreBrowseResults or (not work.preview and not api.GetItemKeyInfo)
        or not hooksecurefunc then return EndBrowse(work, work.busy and "Player search" or "Browse unavailable") end
    local function Query()
        if job ~= work or not work.query then return end
        if not open or work.busy then return EndBrowse(work, "Browse interrupted") end
        if api.IsThrottledMessageSystemReady and not api.IsThrottledMessageSystemReady() then
            work.stats.throttles = work.stats.throttles+1
            C_Timer.After(.1, Query)
            return
        end
        work.stats.requests = work.stats.requests+1
        work.awaiting = true
        browsing = true
        local ok, result
        if work.more then ok, result = pcall(api.RequestMoreBrowseResults)
        else ok, result = pcall(api.SendBrowseQuery, {searchString="",sorts={},filters={},itemClassFilters={}}) end
        browsing = false
        if not ok or Read(result) == false then EndBrowse(work, "Browse query rejected") end
    end
    work.query, work.stats.queryStart = Query, Clock()
    C_Timer.After(work.preview and 20 or 60, function()
        if job == work and work.query then EndBrowse(work, "Browse timed out") end
    end)
    Query()
end

local function Results(work)
    local s = work.stats
    s.pages = s.pages+1
    if s.pages == 1 then
        s.firstPage = Clock()-s.start
        -- Bound optional traffic during a long wait. Start this clock only
        -- once WoW answers, so initial throttling cannot use up the budget.
        if work.phase == "wait" then
            C_Timer.After(EARLY_BROWSE, function()
                if job == work and work.query then EndBrowse(work, "Browse timed out") end
            end)
        end
    end
    if api.HasFullBrowseResults() then return EndBrowse(work) end
    work.awaiting, work.more = false, true
    C_Timer.After(.15, work.query)
end

local function Collect(work)
    local total = api.GetNumReplicateItems()
    -- An initial update can arrive before the list is populated.
    if not Positive(total) then work.stats.empty = work.stats.empty+1 return end
    Phase(work, "read")
    work.total, work.stats.total = total, total
    if not work.stats.queryStart and not work.reason then Browse(work) end
    Run(work, function()
        local buckets, missing = {}, {}
        local function Add(key, price, count)
            local entry = buckets[key]
            if not entry then
                buckets[key] = {price, units=count}
                return
            end
            if not entry.weights and price ~= entry[1] then entry.weights = {[entry[1]]=entry.units} end
            if entry.weights then
                if not entry.weights[price] then entry[#entry+1] = price end
                entry.weights[price] = (entry.weights[price] or 0) + count
            end
            entry.units = entry.units + count
        end
        local lastLink, lastKey, lastID
        local function Variant(index, id, price)
            local link = api.GetReplicateItemLink(index)
            if type(Read(link)) ~= "string" then return false end
            if lastLink ~= link then
                lastLink, lastKey = link, Market:SuffixKey(link)
                lastID = lastKey and tonumber(lastKey:match("^%d+"))
            end
            if lastID == id then Add(lastKey, price, 1) end
            return true
        end
        local function Listing(index)
            local _, _, count, _, _, _, _, minBid, _, buyout, _, _, _, _, _, _, id = api.GetReplicateItemInfo(index)
            if not Positive(id) then return false end
            if (not issecretvalue or not issecretvalue(buyout)) and buyout == nil and Positive(minBid) then return true end
            if not Positive(count) or type(Read(buyout)) ~= "number" then return false end
            if Positive(buyout) then
                local price = math.max(1, math.floor(buyout/count))
                Add(id, price, count)
                if count == 1 and api.GetReplicateItemLink and not Variant(index,id,price) then
                    local n = #missing
                    missing[n+1], missing[n+2], missing[n+3] = index, id, price
                end
            end
            return true
        end
        local retry = {}
        for index = 0, total-1 do
            if not Listing(index) then retry[#retry+1] = index end
            if index % 50 == 49 then work.read = index + 1 CheckBudget(work) end
        end
        work.stats.retries = #retry
        work.read = total
        if #retry > 0 then
            coroutine.yield()
            for i, index in ipairs(retry) do
                if not Listing(index) then return Abort("Incomplete auction listings") end
                if i % 50 == 0 then CheckBudget(work) end
            end
        end
        work.stats.linkCount = #missing/3
        if #missing > 0 then
            Phase(work, "links")
            work.linkIndex, work.stats.recovered = 0, 0
            for i=1,#missing,3 do
                if Variant(missing[i], missing[i+1], missing[i+2]) then work.stats.recovered = work.stats.recovered+1 end
                if i%150 == 148 then
                    work.linkIndex = (i+2)/3
                    CheckBudget(work)
                end
            end
        end
        missing = nil
        -- A partial list must never replace a previous complete scan.
        if total ~= api.GetNumReplicateItems() then return Abort("Auction list changed") end
        Phase(work, "prices")
        local processed = 0
        for key, entry in pairs(buckets) do
            local median = entry[1]
            if entry.weights then
                local remaining = entry.units/2
                table.sort(entry)
                for _, price in ipairs(entry) do
                    remaining = remaining - entry.weights[price]
                    if remaining <= 0 then median = price break end
                end
            end
            work.items[key] = table.concat({entry[1], median, entry.units}, ",")
            processed = processed + 1
            if processed % 50 == 0 then CheckBudget(work) end
        end
        if not next(work.items) then return Abort("No buyouts returned") end
        Phase(work, "browse")
        if not work.query then return Merge(work) end
        C_Timer.After(BROWSE_TAIL, function()
            if job == work and work.query then EndBrowse(work, "Browse timed out") end
        end)
    end)
end

local function Start(trigger)
    local house = openHouse
    if not open or not house or skip or job or not Market.Native() or not GetServerTime or not Market:PlayerHouse()
        or not Market.Scope(house) or (InCombatLockdown and InCombatLockdown()) then return end
    local now, last = GetServerTime(), LastScan()
    local work = {house=house, at=now, phase="wait", items={}, busy=searched, trigger=trigger or "Auto scan"}
    -- Reuse only data observed at this auctioneer during this visit. A
    -- retained list from another visit could belong to the neutral market.
    local stored = Market.Stamp(Market.LocalHouse(house))
    local attached = last > 0 and last >= now - 2 and _G.AuctionDB and last ~= account.auctionAttempt
    if received and received > stored and now - received < COOLDOWN and Positive(api.GetNumReplicateItems()) then
        CancelStart()
        Begin(work, "Reused listings")
        work.at, job = received, work
        account.auctionAttempt = math.max(received, last)
        return Collect(work)
    end
    if now - last < COOLDOWN and not attached then
        if stored == 0 and not searched and not previewed and not Market:SavedHouse(house) then
            previewed, work.preview, job, work.trigger = true, true, work, nil
            work.phase = "browse"
            Begin(work, "Browse preview")
            Browse(work)
        end
        return
    end
    if not trigger and not attached then
        local delay, reason = addon.AuctionPeers.ScanDelay(house)
        if delay then coordinating = reason return delay end
    end
    pendingStart, coordinating = nil, nil
    addon.AuctionPeers.ScanStarted(house)
    Begin(work, attached and "Joined AuctionDB" or "Native request")
    job = work
    if not attached then
        local ok, result = pcall(api.ReplicateItems)
        if not ok or Read(result) == false then return Abort("Auction request rejected") end
    end
    account.auctionAttempt = now
    if job == work then account.auctionFailure = "Scan did not finish" end
    -- Give the full request priority. If the server is still preparing it,
    -- use the wait for the same optional browse pass that Collect would run.
    -- Never treat these pages as a completed replication.
    C_Timer.After(.25, function()
        if job == work and work.phase == "wait" and not work.busy then Browse(work) end
    end)
    C_Timer.After(TIMEOUT, function()
        if job == work and work.phase == "wait" then Abort("No auction listings received before timeout") end
    end)
end

function Scan.Request()
    local _, ready = State()
    if ready then
        skip = false
        Start("Manual scan")
    end
    return Scan.Status()
end

local function RefreshPanel()
    local label, ready, fraction, timer = State()
    local at = Market.Stamp(Market.LocalHouse(openHouse))
    local stamp = at > 0 and date("%b %d %H:%M", at) or "None"
    panel.title:SetText("QuestLoom · " .. label)
    panel.history:SetText(openHouse .. " · Last full scan · " .. stamp)
    panel.timer:SetText(timer or "")
    panel.button:SetText(ready and "Scan Now" or job and (job.phase == "wait" and "Requested" or "Scanning")
        or timer and "Cooldown" or "Unavailable")
    panel.button:SetEnabled(ready == true)
    panel.bar:SetValue(fraction or 0)
    if fraction == 1 and not job then panel.bar:SetStatusBarColor(.24, .82, .43)
    else panel.bar:SetStatusBarColor(.15, .76, .92) end
end

local function ShowPanel()
    local owner = _G.AuctionHouseFrame or _G.AuctionFrame
    if not owner or not open or not openHouse or not Market.Native() then return end
    if not panel then
        panel = CreateFrame("Frame", "QuestLoomAuctionScan", owner, "BackdropTemplate")
        panel:SetSize(636, 62)
        -- Leave the Buy, Sell and Auctions tabs clear.
        panel:SetPoint("TOP", owner, "BOTTOM", 0, -38)
        panel:SetClampedToScreen(true)
        local white = "Interface\\Buttons\\WHITE8X8"
        panel:SetBackdrop({bgFile=white, edgeFile=white, edgeSize=1})
        panel:SetBackdropColor(.04, .05, .06, .96)
        panel:SetBackdropBorderColor(.55, .40, .14, 1)
        panel.button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        panel.button:SetSize(104, 26)
        panel.button:SetPoint("RIGHT", -10, 13)
        panel.graph = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        panel.graph:SetSize(104, 24)
        panel.graph:SetPoint("RIGHT", -10, -13)
        panel.graph:SetText("Price graph")
        panel.graph:SetScript("OnClick", function() addon.AuctionGraph.Open() end)
        panel.button:SetScript("OnClick", function()
            Scan.Request()
            RefreshPanel()
        end)
        panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        panel.title:SetPoint("TOPLEFT", 12, -8)
        panel.history = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        panel.history:SetPoint("BOTTOMLEFT", 12, 8)
        panel.timer = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        panel.timer:SetPoint("BOTTOMRIGHT", -126, 8)
        local bar = CreateFrame("StatusBar", nil, panel)
        panel.bar = bar
        bar:SetPoint("LEFT", 12, 0)
        bar:SetPoint("RIGHT", -126, 0)
        bar:SetHeight(7)
        bar:SetStatusBarTexture(white)
        bar:SetMinMaxValues(0, 1)
        local track = bar:CreateTexture(nil, "BACKGROUND")
        track:SetAllPoints()
        track:SetColorTexture(.17, .18, .20, 1)
        local elapsed = 0
        panel:SetScript("OnUpdate", function(_, delta)
            elapsed = elapsed + delta
            if elapsed < (job and .1 or .5) then return end
            elapsed = 0
            RefreshPanel()
        end)
    end
    RefreshPanel()
    panel:Show()
end

function Scan.Resume()
    if not open or not api or not GetServerTime then return end
    -- One automatic attempt per visit. If the house opened too early, keep
    -- the attempt pending until the cooldown, combat or a preview ends.
    local function Try()
        if pendingStart ~= Try or not open or not Market.Native() or skip then return end
        if job and not job.preview then pendingStart = nil return end
        local wait = Start()
        if pendingStart ~= Try then return end
        if wait then C_Timer.After(wait,Try) return end
        local delay = LastScan()+COOLDOWN-GetServerTime()
        if delay > 0 then C_Timer.After(delay, Try)
        elseif job or (InCombatLockdown and InCombatLockdown()) then C_Timer.After(1, Try)
        else pendingStart = nil end
    end
    CancelStart()
    pendingStart = not skip and Market.Native() and Try or nil
    -- AuctionDB records its own automatic request during AUCTION_HOUSE_SHOW.
    -- Let that handler run first when present so we can join its request.
    if _G.AuctionDB then C_Timer.After(0, Try) else Try() end
    -- The Blizzard frame itself can load later in this event.
    C_Timer.After(0, ShowPanel)
end

function Scan.Init(saved)
    api, account = _G.C_AuctionHouse, saved
    if not (api and api.ReplicateItems and api.GetReplicateItemInfo and api.GetNumReplicateItems
        and C_Timer and C_Timer.After) then api = nil return end
    local frame = CreateFrame("Frame")
    for _, name in ipairs({"AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","REPLICATE_ITEM_LIST_UPDATE",
        "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED","AUCTION_HOUSE_BROWSE_RESULTS_ADDED","AUCTION_HOUSE_BROWSE_FAILURE"}) do
        frame:RegisterEvent(name)
    end
    -- A player's search always wins, even during the initial replication.
    local function UserSearch()
        if not browsing and open then searched = true end
        if not browsing and job then
            job.busy = true
            if job.query then EndBrowse(job, "Player search") end
        end
    end
    if hooksecurefunc and api.SendBrowseQuery and api.RequestMoreBrowseResults then
        hooksecurefunc(api, "SendBrowseQuery", UserSearch)
        hooksecurefunc(api, "RequestMoreBrowseResults", UserSearch)
    end
    frame:SetScript("OnEvent", function(_, event)
        if event == "AUCTION_HOUSE_SHOW" then
            open, received, searched, previewed = true, nil, nil, nil
            skip = _G.IsShiftKeyDown and _G.IsShiftKeyDown()
            local house = UnitFactionGroup("npc")
            if issecretvalue and issecretvalue(house) then openHouse = nil return end
            openHouse = house or "Neutral"
            Scan.Resume()
        elseif event == "AUCTION_HOUSE_CLOSED" then
            open, openHouse = false, nil
            CancelStart()
            if panel then panel:Hide() end
            if job and job.query then EndBrowse(job, "Auction house closed") end
            if job and (job.phase == "wait" or job.phase == "read" or job.phase == "links") then
                Abort("Auction house closed before scan finished")
            end
        elseif open and openHouse and not skip and event == "REPLICATE_ITEM_LIST_UPDATE" then
            if not received and GetServerTime and Positive(api.GetNumReplicateItems()) then
                received = job and not job.preview and job.at or GetServerTime()
            end
            if job and job.phase == "wait" then
                local work = job
                work.stats.firstEvent = work.stats.firstEvent or Clock()-work.stats.start
                Collect(work)
                -- An empty update may be the only notification. Only recheck
                -- after that event, since earlier counts can be a stale list.
                if work.phase == "wait" and not work.rechecking then
                    work.rechecking = true
                    local function CheckList()
                        if job ~= work or work.phase ~= "wait" then return end
                        if Positive(api.GetNumReplicateItems()) then
                            received = work.at
                            Collect(work)
                        else C_Timer.After(.25, CheckList) end
                    end
                    C_Timer.After(.25, CheckList)
                end
            elseif job and job.preview and received then
                -- A full listing response takes priority over the cooldown preview.
                Abort("Full listings received")
                Start()
            end
        elseif job and job.query and job.awaiting and event ~= "REPLICATE_ITEM_LIST_UPDATE" then
            if event == "AUCTION_HOUSE_BROWSE_FAILURE" then EndBrowse(job, "Browse failed") else Results(job) end
        end
    end)
end
