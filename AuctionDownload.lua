-- Live auction transfers and historical backfill share one small monitor.
-- The panel only keeps the counters, never a reference to a catalog.
local _, addon = ...
local Download, Peers, Market = {}, addon.AuctionPeers, addon.AuctionMarket
addon.AuctionDownload = Download
local panel, automatic, displayed, ended, dismissed
local white = "Interface\\Buttons\\WHITE8X8"
local channels = { GUILD="Guild", PARTY="Party", RAID="Raid" }

local function Count(job)
    if job.part then return job.part.count + job.part.removed end
    return job.count or 0
end

-- A patch or historical page doesn't advertise its final change count.
local function Fraction(job)
    if job.total and not job.patch and job.total > 0 then
        return math.min(1, Count(job)/job.total)
    end
end

local function Metrics(job)
    if job.paused then
        local status = "Waiting for source"
        if job.online then
            local seconds = job.pollAt and math.ceil(job.pollAt - GetServerTime())
            status = seconds and seconds > 0 and ("Next poll in %ds"):format(seconds) or "Retry on next poll"
        end
        return status, "Next page " .. job.next
    end
    if job.waitingPage then
        return "Waiting for missing page " .. job.waitingPage, ("Request %d · %ds waiting"):format(
            job.requests or 1, math.max(0, GetServerTime() - job.seen))
    end
    local progress = job.progress
    if not progress then return "Waiting for the first page", "" end
    local elapsed = GetTime() - progress.start
    local entries = Count(job) - progress.initial
    local age = math.max(0, GetServerTime() - job.seen)
    local last = ("Last page %ds ago"):format(age)
    if elapsed < 1 or entries <= 0 then return "Measuring speed", last end
    local rate = entries / elapsed
    local speed = ("%.1f entries/s · %.0f B/s"):format(rate, progress.bytes/elapsed)
    if Fraction(job) and elapsed >= 5 and age < 5 and not job.finished then
        local remaining = math.ceil((job.total-Count(job))/rate)
        if remaining > 0 then
            return speed, ("~%d:%02d left"):format(math.floor(remaining/60), remaining%60), last
        end
    end
    return speed, last
end

function Download.Report(job)
    local speed, time, last = Metrics(job)
    return speed .. (last and " · " .. last or "") .. (time ~= "" and " · " .. time or "")
end

local function Refresh()
    local job = Peers.Download()
    if automatic and not Market.ShowDownloads() then return panel:Hide() end
    if not job then
        if displayed then
            ended = ended or GetTime()
            if GetTime()-ended < 4 then
                local done = displayed.complete
                panel.label:SetText(done and "Download complete" or "Download interrupted")
                panel.count:SetText("")
                panel.bar:SetShown(done == true)
                panel.bar:SetStatusBarColor(.24,.82,.43)
                panel.bar:SetValue(done and 1 or 0)
                panel.speed:SetText(done and "Prices saved" or "Waiting for another offer")
                panel.time:SetText("")
                return
            end
            displayed = nil
        end
        if automatic then return panel:Hide() end
        panel.label:SetText(Market.NetworkIssue() or "No active download")
        panel.count:SetText("")
        panel.speed:SetText(addon.AuctionJournal.Status() or "")
        panel.time:SetText("")
        panel.bar:Hide()
        return
    end
    displayed, ended = job.progress, nil
    local fraction = Fraction(job)
    local format = BreakUpLargeNumbers or tostring
    local name = job.total and (job.patch and "Price changes" or "Current prices")
        or ("History · " .. date("!%b %d",job.at))
    local channel = job.channel or job.state.channel
    panel.label:SetText((channels[channel] or "") .. " · " .. (job.paused and "Paused" or name))
    if fraction then
        panel.count:SetText(("%s / %s  ·  %d%%"):format(format(Count(job)),format(job.total),math.floor(100*fraction)))
    else
        panel.count:SetText(format(Count(job)) .. (job.patch and " changes" or " entries"))
    end
    panel.bar:SetShown(fraction ~= nil)
    if job.paused or job.waitingPage then panel.bar:SetStatusBarColor(.95,.65,.18)
    else panel.bar:SetStatusBarColor(.15,.76,.92) end
    panel.bar:SetValue(fraction or 0)
    local speed, time = Metrics(job)
    panel.speed:SetText(job.finished and "Verifying and saving prices" or speed)
    panel.time:SetText(job.finished and "" or time)
end

local function Place(frame)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -90)
end

local function Build()
    panel = CreateFrame("Frame", "QuestLoomAuctionDownload", UIParent, "BackdropTemplate")
    panel:SetSize(380, 88)
    Place(panel)
    panel:SetBackdrop({bgFile=white, edgeFile=white, edgeSize=1})
    panel:SetBackdropColor(.04,.05,.06,.96)
    panel:SetBackdropBorderColor(.55,.4,.14,1)
    addon.DragWindow(panel,"AuctionDownload",26,32,Place)
    local close = CreateFrame("Button",nil,panel,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT")
    close:SetScript("OnClick",function()
        local job = Peers.Download()
        if job then
            job.dismissed = true
            dismissed = job.header
        end
        panel:Hide()
    end)
    local function Text(point,x,y,font)
        local label = panel:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
        label:SetPoint(point,x,y)
        return label
    end
    Text("TOPLEFT",12,-9,"GameFontNormal"):SetText("QuestLoom · Auction download")
    panel.label = Text("TOPLEFT",12,-31)
    panel.count = Text("TOPRIGHT",-12,-31)
    panel.speed = Text("BOTTOMLEFT",12,9)
    panel.time = Text("BOTTOMRIGHT",-12,9)
    panel.time:SetTextColor(.65,.9,1)
    local bar = CreateFrame("StatusBar",nil,panel)
    panel.bar = bar
    bar:SetPoint("TOPLEFT",12,-49)
    bar:SetPoint("TOPRIGHT",-12,-49)
    bar:SetHeight(8)
    bar:SetStatusBarTexture(white)
    bar:SetMinMaxValues(0,1)
    local track = bar:CreateTexture(nil,"BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(.17,.18,.2,1)
    local elapsed = 0
    panel:SetScript("OnUpdate",function(_, delta)
        elapsed = elapsed + delta
        if elapsed < .5 then return end
        elapsed = 0
        Refresh()
    end)
end

function Download.Open()
    if not panel then Build() end
    automatic, displayed = false, nil
    panel:Show()
    Refresh()
end

-- Apply a change mid-transfer without taking over a manually opened panel.
function Download.PreferenceChanged()
    if not Market.ShowDownloads() then
        if automatic then panel:Hide() end
        return
    end
    if not UIParent or not Market.Sharing() or (panel and panel:IsShown()) then return end
    local job = Peers.Download()
    if not job or job.finished then return end
    Download.Open()
    automatic = true
end

-- Saved pages survive a reload, but per-session speed counters do not.
-- Show the saved fraction even if the source has not answered yet.
function Download.Restore()
    if not UIParent or not Market.ShowDownloads() or (panel and panel:IsShown()) then return end
    local job = Peers.Download()
    if not job or not (job.paused or job.waitingPage) or job.header == dismissed then return end
    Download.Open()
    automatic = true
end

function Download.Page(job, size)
    if job.progress then
        job.progress.bytes = job.progress.bytes + size
        return
    end
    -- Only time accepted pages in this session, excluding pre-reload entries.
    local progress = {start=GetTime(), initial=Count(job), bytes=0}
    job.progress = progress
    if job.finished or not UIParent or not Market.ShowDownloads() then return end
    -- Small patches finish without flashing a window. Closing it suppresses
    -- automatic reopening for the rest of this download.
    C_Timer.After(2,function()
        local active = Peers.Download()
        if not active or active.progress ~= progress or active.dismissed or (active.header and active.header == dismissed)
            or not Market.ShowDownloads() or (panel and panel:IsShown()) then return end
        Download.Open()
        automatic = true
    end)
end

function Download.Complete(job)
    if job.progress then job.progress.complete = true end
end
