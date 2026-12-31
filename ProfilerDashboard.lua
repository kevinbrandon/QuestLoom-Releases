local _, addon = ...
local P = addon.Profiler
local GRAPH_WIDTH, GRAPH_HEIGHT = 548, 98
local WIDTHS = { 260, 321, 380, 440, 500, 565 }

local function Text(parent, font, x, y, text)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetPoint("TOPLEFT", x, y)
    if text then label:SetText(text) end
    return label
end

local function Button(parent, label, x, width, action)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetPoint("TOPLEFT", x, -6)
    button:SetText(label)
    button:SetScript("OnClick", action)
    return button
end

local colors = { mean = { .30, .87, .80 }, peak = { 1, .72, .32 } }
local function Line(graph, kind)
    local line = graph:CreateLine(nil, "ARTWORK")
    local rgb = colors[kind]
    line:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
    line:SetThickness(2)
    return line
end

local function Draw(graph, values, unit)
    local ceiling = 1
    for _, bin in ipairs(values) do ceiling = math.max(ceiling, bin.peak) end
    ceiling = math.ceil(ceiling)
    graph.high:SetText(ceiling .. " " .. unit)
    graph.left:SetText(#values > 0 and (values[1].second .. "s") or "")
    graph.right:SetText(#values > 0 and (values[#values].second .. "s") or "")
    for kind, lines in pairs(graph.lines) do
        for i = 1, #values - 1 do
            local line = lines[i] or Line(graph, kind)
            lines[i] = line
            local step = GRAPH_WIDTH / math.max(1, #values - 1)
            line:SetStartPoint("BOTTOMLEFT", graph, (i - 1) * step, values[i][kind] / ceiling * GRAPH_HEIGHT)
            line:SetEndPoint("BOTTOMLEFT", graph, i * step, values[i + 1][kind] / ceiling * GRAPH_HEIGHT)
            line:Show()
        end
        for i = math.max(#values, 1), #lines do lines[i]:Hide() end
    end
end

local function MakeGraph(parent)
    local graph = CreateFrame("Frame", nil, parent)
    graph:SetSize(GRAPH_WIDTH, GRAPH_HEIGHT)
    graph:SetPoint("TOPLEFT", 40, -98)
    graph.lines = { peak = {}, mean = {} }
    local shade = graph:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(.05, .10, .15, .92)
    for i = 0, 4 do
        local stripe = graph:CreateTexture(nil, "BORDER")
        stripe:SetSize(GRAPH_WIDTH, 1)
        stripe:SetPoint("BOTTOMLEFT", 0, GRAPH_HEIGHT * i / 4)
        stripe:SetColorTexture(.37, .48, .60, .30)
    end
    graph.high = graph:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    graph.high:SetPoint("RIGHT", graph, "TOPLEFT", -4, 0)
    local low = graph:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    low:SetPoint("RIGHT", graph, "BOTTOMLEFT", -4, 0)
    low:SetText("0")
    graph.left = Text(graph, "GameFontHighlightSmall", 0, -GRAPH_HEIGHT - 4)
    graph.right = graph:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    graph.right:SetPoint("TOPRIGHT", graph, "BOTTOMRIGHT", 0, -4)
    return graph
end

local function MakeRow(frame, index, selectScope)
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(588, 23)
    row:SetPoint("TOPLEFT", 3, -260 - (index - 1) * 24)
    row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
    row.wash = row:CreateTexture(nil, "BACKGROUND")
    row.wash:SetAllPoints()
    row.wash:SetColorTexture(.16, .25, .32, .78)
    row.bar = row:CreateTexture(nil, "BORDER")
    row.bar:SetHeight(2)
    row.bar:SetPoint("BOTTOMLEFT", 5, 2)
    row.bar:SetColorTexture(.30, .69, .76, .82)
    row.name = Text(row, "GameFontHighlightSmall", 5, -4)
    row.name:SetWidth(222)
    row.name:SetWordWrap(false)
    row.name:SetJustifyH("LEFT")
    row.values = {}
    for i, x in ipairs(WIDTHS) do
        local field = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        field:SetPoint("TOPRIGHT", row, "TOPLEFT", x, -4)
        row.values[i] = field
    end
    row:SetScript("OnClick", function(self) selectScope(self.scope) end)
    return row
end

function P.CreateDashboard(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT")
    frame:SetPoint("RIGHT", parent, "RIGHT")
    frame:Hide()
    local rows, scope, sinceUpdate = {}, nil, 0
    local memoryView = false
    local Refresh
    local start = Button(frame, "Start capture", 3, 105, function() P.Start() Refresh() end)
    local stop = Button(frame, "Stop", 114, 58, function() P.Stop() Refresh() end)
    Button(frame, "Reset", 178, 65, function() P.Reset() Refresh() end)
    local copy = Button(frame, "Copy report", 249, 96, function() P.ShowReport(true) end)
    local status = Text(frame, "GameFontHighlightSmall", 365, -13)
    local mode = Button(frame, "Memory view", 493, 104, function()
        memoryView = not memoryView
        Refresh()
    end)
    local sharing = CreateFrame("Frame", nil, frame)
    sharing:SetPoint("TOPLEFT", 0, -29)
    sharing:SetSize(597, 30)
    local share = addon.ProfilerShare
    local send = Button(sharing, "Share with guild", 3, 132, function() share.Send() Refresh() end)
    local received = Button(sharing, "", 141, 151, function(owner)
        addon.CreateContextMenu(owner, share.Menu)
    end)
    local hint = Text(sharing, "GameFontHighlightSmall", 302, -13)
    local requests = addon.ProfilerRequests
    local private = CreateFrame("Frame", nil, frame)
    private:SetPoint("TOPLEFT", 0, -58)
    private:SetSize(597, 59)
    local request = Button(private, "Request profile", 3, 132, requests.Menu)
    local scan = Button(private, "Request scan debug", 141, 151, requests.ScanMenu)
    local auto = CreateFrame("CheckButton", nil, private, "UICheckButtonTemplate")
    auto:SetPoint("TOPLEFT", 3, -34)
    auto:SetSize(26, 26)
    auto.Text:SetText("Auto-reply to guild requests")
    auto:SetScript("OnClick", function(self) requests.SetAllowed(not not self:GetChecked()) end)
    Text(private, "GameFontHighlightSmall", 302, -42, "Profiles and scan debug · Private replies")
    local progress = Text(private, "GameFontHighlightSmall", 302, -13)
    progress:SetWidth(295)
    progress:SetWordWrap(false)
    progress:SetJustifyH("LEFT")
    local canSend, elapsedShare = false, 0
    local function RefreshSharing()
        local count, ready, message = share.Status()
        send:SetEnabled(ready and canSend)
        received:SetText(("Guild reports (%d)"):format(count))
        received:SetEnabled(count > 0)
        hint:SetText(message)
        local available, allowed, notice = requests.Status()
        request:SetEnabled(available)
        scan:SetEnabled(available)
        auto:SetEnabled(allowed ~= nil)
        auto:SetChecked(allowed == true)
        progress:SetText(notice)
    end
    sharing:SetScript("OnUpdate", function(_, elapsed)
        elapsedShare = elapsedShare + elapsed
        if elapsedShare >= 1 then
            elapsedShare = 0
            RefreshSharing()
        end
    end)
    local chart = CreateFrame("Frame", nil, frame)
    chart:SetPoint("TOPLEFT", 0, -90)
    chart:SetPoint("BOTTOMRIGHT")
    local graphTitle = Text(chart, "GameFontNormal", 3, -48)
    local memoryTotal = Text(chart, "GameFontHighlightSmall", 3, -34)
    local legend = Text(chart, "GameFontHighlightSmall", 3, -71)
    local graph = MakeGraph(chart)
    local help = Text(chart, "GameFontHighlightSmall", 3, -219)
    local headings, memoryHeadings, columns = { "Calls", "Self", "Avg", "~p90", "~p95", "p100" },
        { "Calls", "Growth", "Drops", "Net", "Peak", "Drop calls" }, {}
    Text(chart, "GameFontNormalSmall", 8, -244, "Scope")
    for i, x in ipairs(WIDTHS) do
        local label = chart:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("TOPRIGHT", chart, "TOPLEFT", x + 3, -244)
        columns[i] = label
    end
    local empty = Text(chart, "GameFontHighlightSmall", 8, -269, "No samples yet. Start a capture and play as usual.")
    local function Tick(_, elapsed)
        sinceUpdate = sinceUpdate + elapsed
        if sinceUpdate < .5 then return end
        sinceUpdate = 0
        Refresh()
    end
    local function Select(label) scope = label Refresh() end
    Refresh = function()
        local session = P.Snapshot()
        local stats, chosen = session.rows
        if memoryView then
            if session.memory then table.sort(stats, P.MemoryOrder) else stats = {} end
        end
        for _, row in ipairs(stats) do if row.label == scope then chosen = row break end end
        chosen = chosen or stats[1]
        local title = "No scope sampled"
        if chosen then
            local count = memoryView and string.format(" · %d calls with heap drops", chosen.heapDropCalls)
                or string.format(" · %d calls ≥ 16.67 ms", chosen.slow)
            title = chosen.label .. count
        end
        graphTitle:SetText(title)
        mode:SetText(memoryView and "Timing view" or "Memory view")
        local total = session.memoryAvailable and "One capture records timing and memory."
            or "Timing only · Lua heap sampling unavailable."
        if memoryView and session.addonBefore then
            total = session.addonAfter and string.format("QuestLoom addon memory  %.1f → %.1f KiB",
                session.addonBefore, session.addonAfter) or string.format("QuestLoom at start  %.1f KiB", session.addonBefore)
        end
        memoryTotal:SetText(total)
        legend:SetText(memoryView and "Last 60 seconds · |cff4de0ccAvg heap growth|r  |cffffb852Peak growth|r per call"
            or "Last 60 seconds · 1s buckets · |cff4de0ccAverage|r  |cffffb852Peak|r")
        help:SetText(memoryView and "Shared heap changes in KiB, excluding subcalls. Drops can be garbage collection."
            or "Click a scope to chart it. Times in ms. Self excludes timed subcalls. ~p90/~p95 are estimates.")
        for i, label in ipairs(columns) do label:SetText((memoryView and memoryHeadings or headings)[i]) end
        Draw(graph, chosen and P.Series(chosen.label, session.elapsed, memoryView) or {}, memoryView and "KiB" or "ms")
        status:SetText(not session.available and "Precise timer unavailable"
            or session.running and string.format("|cff72e6aaRecording|r  %.1fs", session.elapsed)
            or session.hasSession and string.format("Stopped  %.1fs", session.elapsed) or "Off")
        start:SetEnabled(session.available and not session.running)
        stop:SetEnabled(session.running)
        copy:SetEnabled(session.hasSession)
        canSend = not session.running and #session.rows > 0
        RefreshSharing()
        for i, entry in ipairs(stats) do
            local row = rows[i] or MakeRow(chart, i, Select)
            rows[i] = row
            row.scope = entry.label
            row.name:SetText(entry.label)
            row.wash:SetShown(chosen == entry)
            local key = memoryView and "heapUp" or "own"
            row.bar:SetWidth(math.max(1, 220 * entry[key] / math.max(stats[1][key], .001)))
            row.values[1]:SetText(entry.calls)
            if memoryView then
                row.values[2]:SetFormattedText("%.2f", entry.heapUp)
                row.values[3]:SetFormattedText("%.2f", entry.heapDown)
                row.values[4]:SetFormattedText("%+.2f", entry.heapUp - entry.heapDown)
                row.values[5]:SetFormattedText("%.2f", entry.heapPeak)
                row.values[6]:SetText(entry.heapDropCalls)
            else
                row.values[2]:SetFormattedText("%.2f", entry.own)
                row.values[3]:SetFormattedText("%.2f", entry.mean)
                row.values[4]:SetFormattedText("%.2f", entry.p90)
                row.values[5]:SetFormattedText("%.2f", entry.p95)
                row.values[6]:SetFormattedText("%.2f", entry.peak)
            end
            row:Show()
        end
        for i = #stats + 1, #rows do rows[i]:Hide() end
        empty:SetText(memoryView and not session.memoryAvailable and "Lua heap sampling is unavailable in this client."
            or session.running and "No samples yet. Play as usual to capture activity."
            or "No samples yet. Start a capture and play as usual.")
        empty:SetShown(#stats == 0)
        frame:SetHeight(math.max(385, 361 + #stats * 24))
        parent:SetHeight((frame.settingsOffset or 0) + frame:GetHeight())
        frame:SetScript("OnUpdate", session.running and Tick or nil)
    end
    frame:SetHeight(385)
    frame:SetScript("OnShow", Refresh)
    frame:SetScript("OnHide", function() frame:SetScript("OnUpdate", nil) end)
    return frame
end
