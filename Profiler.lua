local addonName, addon = ...
local Profiler = {}
addon.Profiler = Profiler

local clock = GetTimePreciseSec
local active, latest
local memoryAvailable = type(collectgarbage) == "function"
local SLOW_MS = 1000 / 60
Profiler.HistorySeconds = 60

local function Bucket(ms)
    if ms <= 4 then return math.max(1, math.ceil(ms * 8)) end
    if ms <= 16 then return 32 + math.ceil((ms - 4) * 2) end
    if ms <= 64 then return 56 + math.ceil((ms - 16) / 2) end
    return math.min(105, 80 + math.ceil((ms - 64) / 8))
end

local function UpperBound(index, peak)
    if index <= 32 then return math.min(peak, index / 8) end
    if index <= 56 then return math.min(peak, 4 + (index - 32) / 2) end
    if index <= 80 then return math.min(peak, 16 + (index - 56) * 2) end
    if index <= 104 then return math.min(peak, 64 + (index - 80) * 8) end
    return peak
end

local function Percentiles(stats)
    local rank90, rank95 = math.ceil(stats.calls * .90), math.ceil(stats.calls * .95)
    local count, p90 = 0, nil
    for index = 1, 105 do
        count = count + (stats.histogram[index] or 0)
        if not p90 and count >= rank90 then p90 = UpperBound(index, stats.peak) end
        if count >= rank95 then return p90, UpperBound(index, stats.peak) end
    end
end

local function Heap()
    return collectgarbage("count")
end

local function AddonMemory()
    if not UpdateAddOnMemoryUsage or not GetAddOnMemoryUsage then return end
    if not pcall(UpdateAddOnMemoryUsage) then return end
    local ok, kib = pcall(GetAddOnMemoryUsage, addonName)
    if ok and type(kib) == "number" and (not issecretvalue or not issecretvalue(kib)) then return kib end
end

local function Finish(session, label, started, depth, heapStart, ...)
    local ended = clock()
    local ownHeap = heapStart and Heap() - heapStart - session.childHeap[depth]
    local elapsed = (ended - started) * 1000
    local children = session.children
    local own = math.max(0, elapsed - children[depth])
    if depth > 1 then children[depth - 1] = children[depth - 1] + elapsed end
    session.depth = depth - 1
    local stats = session.rows[label]
    if not stats then
        stats = { label = label, calls = 0, total = 0, own = 0, peak = 0, slow = 0, histogram = {}, history = {} }
        session.rows[label] = stats
    end
    stats.calls = stats.calls + 1
    stats.total, stats.own = stats.total + elapsed, stats.own + own
    stats.peak = math.max(stats.peak, elapsed)
    if elapsed >= SLOW_MS then stats.slow = stats.slow + 1 end
    local bucket = Bucket(elapsed)
    stats.histogram[bucket] = (stats.histogram[bucket] or 0) + 1
    local second = math.floor(ended - session.started)
    local slot = second % Profiler.HistorySeconds + 1
    local bin = stats.history[slot]
    if not bin then bin = {} stats.history[slot] = bin end
    if bin.second ~= second then bin.second, bin.total, bin.count, bin.peak = second, 0, 0, 0 end
    bin.total, bin.count, bin.peak = bin.total + elapsed, bin.count + 1, math.max(bin.peak, elapsed)
    if ownHeap then
        local growth = math.max(0, ownHeap)
        local drops = math.max(0, -ownHeap)
        stats.heapUp, stats.heapDown = (stats.heapUp or 0) + growth, (stats.heapDown or 0) + drops
        stats.heapPeak = math.max(stats.heapPeak or 0, growth)
        stats.heapDropCalls = (stats.heapDropCalls or 0) + (drops > 0 and 1 or 0)
        if bin.heapSecond ~= second then bin.heapSecond, bin.heapUp, bin.heapPeak = second, 0, 0 end
        bin.heapUp = bin.heapUp + growth
        bin.heapPeak = math.max(bin.heapPeak, growth)
        -- Exclude both child work and child instrumentation from the parent's self delta.
        if depth > 1 then session.childHeap[depth - 1] = session.childHeap[depth - 1] + Heap() - heapStart end
    end
    return ...
end

local function RootResult(session, label, started, heapStart, ok, ...)
    if ok then return Finish(session, label, started, 1, heapStart, ...) end
    session.depth = 0
    session.errors = session.errors + 1
    error((...), 0)
end

-- Register fixed, descriptive labels when the addon loads. No timing, stats
-- allocation, or protected calls take place on the disabled path.
function Profiler.Wrap(label, run)
    return function(...)
        local session = active
        if not session then return run(...) end
        local heapStart = session.memory and Heap()
        local depth = session.depth + 1
        session.depth, session.children[depth] = depth, 0
        if heapStart then session.childHeap[depth] = 0 end
        local started = clock()
        if depth == 1 then return RootResult(session, label, started, heapStart, pcall(run, ...)) end
        return Finish(session, label, started, depth, heapStart, run(...))
    end
end

local function NewSession(memory)
    if not clock then return false end
    local addonBefore
    if memory then
        local ok, value = pcall(Heap)
        memoryAvailable = ok and (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
        if memoryAvailable then addonBefore = AddonMemory() end
    end
    local sampleHeap = memory and memoryAvailable
    return { started = clock(), rows = {}, depth = 0, children = {}, errors = 0, memory = sampleHeap,
        memoryUnavailable = memory and not memoryAvailable, childHeap = sampleHeap and {} or nil, addonBefore = addonBefore }
end

function Profiler.Start()
    local session = NewSession(true)
    if not session then return false end
    active, latest = session, session
    return true
end

-- A private sample uses the same instrumentation but never becomes the local report.
-- Starting a local session takes ownership back immediately.
function Profiler.StartRequested(memory)
    if active then return nil, "busy" end
    -- Older clients can still explicitly request just timings.
    local session = NewSession(memory ~= false)
    if not session then return nil, "unavailable" end
    active = session
    return session
end

function Profiler.EndRequested(session, export)
    if not session or active ~= session or session == latest then return end
    if not export then active = nil return end
    Profiler.Stop()
    return Profiler.Report(session)
end

function Profiler.Stop()
    if not active then return false end
    local s = active
    s.stopped = clock()
    active = nil
    if s.memory then s.addonAfter = AddonMemory() end
    return true
end

function Profiler.Reset()
    if active and active == latest then Profiler.Start() else active, latest = nil, nil end
end

function Profiler.Snapshot(session)
    local s = session or latest
    local rows = {}
    if not s then
        return { running = false, elapsed = 0, rows = rows, available = clock ~= nil,
            memoryAvailable = memoryAvailable, errors = 0 }
    end
    for _, stats in pairs(s.rows) do
        local p90, p95 = Percentiles(stats)
        rows[#rows + 1] = { label = stats.label, calls = stats.calls, total = stats.total, own = stats.own,
            peak = stats.peak, slow = stats.slow, mean = stats.total / stats.calls, p90 = p90, p95 = p95,
            heapUp = stats.heapUp, heapDown = stats.heapDown, heapPeak = stats.heapPeak, heapDropCalls = stats.heapDropCalls }
    end
    table.sort(rows, function(a, b)
        if a.own == b.own then return a.label < b.label end
        return a.own > b.own
    end)
    return { running = active == s, elapsed = (s.stopped or clock()) - s.started,
        rows = rows, available = true, errors = s.errors, hasSession = true, memory = s.memory,
        memoryAvailable = not s.memoryUnavailable, addonBefore = s.addonBefore, addonAfter = s.addonAfter }
end

function Profiler.Series(label, elapsed, memory)
    local stats = latest and latest.rows[label]
    if not stats then return {} end
    local out, last = {}, math.floor(elapsed)
    for second = math.max(0, last - Profiler.HistorySeconds + 1), last do
        local bin = stats.history[second % Profiler.HistorySeconds + 1]
        if bin and bin.second == second then
            local total, peak = bin.total, bin.peak
            if memory then total, peak = bin.heapUp or 0, bin.heapPeak or 0 end
            out[#out + 1] = { second = second, mean = total / bin.count, peak = peak }
        else
            out[#out + 1] = { second = second, mean = 0, peak = 0 }
        end
    end
    return out
end

function Profiler.Report(session)
    local snapshot = Profiler.Snapshot(session)
    if not snapshot.hasSession then return "QuestLoom profiler is off. Use /ql profile start to capture." end
    local lines = {
        string.format("QuestLoom profiler · %s · %.1f s", snapshot.running and "recording" or "stopped", snapshot.elapsed),
        "Times in ms. Self excludes measured child calls. Slow = calls taking at least 16.67 ms.",
        "p90 and p95 are estimates. Max is exact (p100).",
        "",
    }
    if snapshot.errors > 0 then lines[#lines + 1] = string.format("Interrupted calls: %d", snapshot.errors) end
    for _, stats in ipairs(snapshot.rows) do
        lines[#lines + 1] = string.format("%s  x%d  self %.2f  total %.2f  avg %.2f  max %.2f%s  p90 %.2f  p95 %.2f",
            stats.label, stats.calls, stats.own, stats.total, stats.mean, stats.peak,
            stats.slow > 0 and string.format("  slow %d", stats.slow) or "", stats.p90, stats.p95)
    end
    if #snapshot.rows == 0 then
        lines[#lines + 1] = "No measured work yet. Try /ql rebuild, moving, or opening the world map."
    end
    if snapshot.memory then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Memory · shared Lua heap changes in KiB, excluding measured child calls"
        lines[#lines + 1] = "Heap drops can reflect garbage collection. Growth is not an exact allocation count."
        if snapshot.addonBefore and snapshot.addonAfter then
            lines[#lines + 1] = string.format("QuestLoom memory · %.2f → %.2f KiB (%+.2f KiB)",
                snapshot.addonBefore, snapshot.addonAfter, snapshot.addonAfter - snapshot.addonBefore)
        elseif snapshot.addonBefore then
            lines[#lines + 1] = string.format("QuestLoom memory at start · %.2f KiB", snapshot.addonBefore)
        end
        table.sort(snapshot.rows, Profiler.MemoryOrder)
        for _, stats in ipairs(snapshot.rows) do
            lines[#lines + 1] = string.format("%s  x%d  up %.2f  down %.2f  net %+.2f  peak %.2f  drops x%d",
                stats.label, stats.calls, stats.heapUp, stats.heapDown, stats.heapUp - stats.heapDown,
                stats.heapPeak, stats.heapDropCalls)
        end
    elseif not snapshot.memoryAvailable then
        lines[#lines + 1] = "Memory · Lua heap sampling was unavailable for this capture."
    end
    return table.concat(lines, "\n")
end

function Profiler.MemoryOrder(a, b)
    if a.heapUp == b.heapUp then return a.label < b.label end
    return a.heapUp > b.heapUp
end

local panel, box, title, clear, scroll, reportOwner
local function LayoutReport()
    local width = addon.WindowLayout.Fit(panel, 760, 460)
    box:SetWidth(width - 48)
end

function addon.CloseCopyableReport(owner)
    if owner and reportOwner == owner then
        panel:Hide()
        box:SetText("")
        title:SetText("")
        reportOwner = nil
    end
end

function addon.ShowCopyableReport(heading, text, onClear, fromConfig, owner)
    if not panel then
        panel = CreateFrame("Frame", nil, UIParent)
        panel:SetPoint("CENTER")
        addon.DragWindow(panel, "Report", 36, 120)
        addon.WindowLayout.Resizable(panel, 410, 190, LayoutReport)
        panel:EnableMouse(true)
        local bg = panel:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(.035, .05, .09, .97)
        title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        addon.WindowLayout.Font(title, "GameFontNormal")
        title:SetPoint("TOPLEFT", 16, -10)
        title:SetPoint("TOPRIGHT", -120, -10)
        title:SetWordWrap(false)
        title:SetJustifyH("LEFT")
        local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        addon.WindowLayout.Font(hint, "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -34)
        hint:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -34)
        hint:SetText("Ctrl+A, Ctrl+C to copy. Press Esc or click × to close.")
        local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT")
        close:SetScript("OnClick", function() panel:Hide() end)
        clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        clear:SetPoint("TOPRIGHT", -38, -8)
        clear:SetSize(76, 22)
        clear:SetText("Clear")
        scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -8)
        scroll:SetPoint("BOTTOMRIGHT", -32, 16)
        box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(GameFontHighlightSmall)
        addon.WindowLayout.Font(box, "GameFontHighlightSmall")
        box:SetScript("OnEscapePressed", function() panel:Hide() end)
        panel:SetScript("OnHide", function() box:ClearFocus() end)
        scroll:SetScrollChild(box)
    end
    reportOwner = owner
    LayoutReport()
    panel:SetFrameStrata(fromConfig and "FULLSCREEN_DIALOG" or "DIALOG")
    title:SetText(heading)
    clear:SetScript("OnClick", onClear)
    clear:SetShown(onClear ~= nil)
    panel:Show()
    box:SetText(text)
    box:SetCursorPosition(0)
    scroll:SetVerticalScroll(0)
    box:SetFocus()
    box:HighlightText()
end

function Profiler.ShowReport(fromConfig)
    addon.ShowCopyableReport("QuestLoom profiler report", Profiler.Report(), nil, fromConfig == true)
end

function Profiler.Command(action)
    if action == "start" or action == "memory" then
        print(Profiler.Start() and "QuestLoom profiler recording. Use /ql profile stop to copy the report."
            or "The QuestLoom profiler needs a precise timer.")
    elseif action == "stop" then
        Profiler.Stop()
        Profiler.ShowReport()
    elseif action == "report" then
        Profiler.ShowReport()
    elseif action == "reset" then
        Profiler.Reset()
        print("QuestLoom profiler cleared" .. (active and " and still recording." or "."))
    else
        print("QuestLoom profiler " .. (active and "recording" or "off") .. ". /ql profile start|memory|stop|report|reset")
    end
end
