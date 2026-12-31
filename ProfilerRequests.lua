local _, addon = ...
local Requests, profiler, share = {}, addon.Profiler, addon.ProfilerShare
addon.ProfilerRequests = Requests

local DURATION, COOLDOWN = 10, 60
local errors = {
    busy = "Already recording.",
    occupied = "Another private reply is in progress.",
    cooldown = "Cooling down. Try again in a minute.",
    disabled = "Automatic replies disabled.",
    unavailable = "Report unavailable.",
    cancelled = "Reply interrupted.",
    failed = "Transfer failed.",
}

-- Only established, online peers can exchange these private messages. Tell
-- checks both sessions and guild permissions again when each packet leaves.
local function Available(e, id, scan)
    local peer = e.peers[id]
    return id ~= e.origin and peer and peer.started and peer.caps:find(scan and "^P" or "P") and e.Valid(id)
end

local function Live(e, job)
    return e.peers[job.id] == job.peer and Available(e, job.id, job.scan) and e.clock() < job.deadline
end

local function Feedback(e, message)
    e.profileRequest = nil
    e.profileNotice = { text = message, untilAt = e.clock() + 20 }
end

local function CancelAnswer(e)
    local job = e.profileAnswer
    if job and job.session then profiler.EndRequested(job.session, false) end
    e.profileAnswer = nil
end

function Requests.Clear(e)
    CancelAnswer(e)
    e.profileRequest, e.profileNotice = nil, nil
end

function Requests.SetAllowed(enabled)
    local e = addon.GuildExchange.Current()
    if not e then return end
    e.settings.autoProfilerReplies = enabled
    local job = e.profileAnswer
    if not enabled and job then
        CancelAnswer(e)
        if Live(e, job) then e.Tell(job.id, "P|" .. job.token .. "|cancelled", 1) end
    end
end

function Requests.Tick(e)
    local job = e.profileAnswer
    if job and (e.settings.autoProfilerReplies == false or not Live(e, job)) then CancelAnswer(e) end
    local request = e.profileRequest
    if request and not Live(e, request) then
        local timeout = request.scan and "Scan debug request timed out." or "Profile request timed out."
        Feedback(e, e.clock() >= request.deadline and timeout or "Guildmate unavailable.")
    end
end

local function Request(e, id, scan)
    if e ~= addon.GuildExchange.Current() or e.profileRequest or not Available(e, id, scan) then return end
    local token = addon.GuildTransport.Random()
    local request = { id = id, peer = e.peers[id], token = token, scan = scan, deadline = e.clock() + 30,
        status = scan and "Requesting scan debug" or "Requesting" }
    e.profileRequest = request
    if not e.Tell(id, "P|" .. token .. (scan and "|S" or "|M"), 1, function()
        return e.profileRequest == request and Live(e, request)
    end) then Feedback(e, "Guild queue full. Try again.") end
end

local function Menu(owner, scan)
    local e = addon.GuildExchange.Current()
    if not e then return end
    addon.CreateContextMenu(owner, function(_, menu)
        menu:CreateTitle(scan and "Auction scan debug · Private snapshot" or "10s · Timing and memory")
        local ids = {}
        for id in pairs(e.peers) do
            if Available(e, id, scan) then ids[#ids + 1] = id end
        end
        table.sort(ids, function(a, b) return e.members[a].name < e.members[b].name end)
        if #ids == 0 then menu:CreateTitle("No compatible guildmates online") end
        if #ids > 12 then menu:SetScrollMode(320) end
        for _, id in ipairs(ids) do
            menu:CreateButton(e.members[id].name, function() Request(e, id, scan) end)
        end
    end)
end

function Requests.Menu(owner) Menu(owner, false) end
function Requests.ScanMenu(owner) Menu(owner, true) end

function Requests.Status()
    local e = addon.GuildExchange.Current()
    if not e then return false, nil, "" end
    local enabled = e.settings.autoProfilerReplies ~= false
    local available = not e.settings.paused and not e.queue.blocked
    local request = e.profileRequest
    if request and e.members[request.id] then
        return false, enabled, request.status .. " · " .. e.members[request.id].name
    end
    local notice = e.profileNotice
    return available, enabled, notice and notice.untilAt > e.clock() and notice.text or "10s profile or current scan debug"
end

local function Answer(e, id, token, kind)
    local peer, t = e.peers[id], e.clock()
    local scan = kind == "S"
    local throttle = scan and "scanReplyAt" or "profileReplyAt"
    if peer[throttle] and t < peer[throttle] then return end
    local function Reply(status)
        peer[throttle] = e.clock() + 5
        e.Tell(id, "P|" .. token .. "|" .. status, 1)
    end
    if e.settings.autoProfilerReplies == false then return Reply("disabled") end
    if e.profileAnswer then return Reply("occupied") end
    local cooldown = scan and "nextScanReportAt" or "nextProfileAt"
    if e[cooldown] and t < e[cooldown] then return Reply("cooldown") end
    local job = { id = id, peer = peer, token = token, scan = scan, deadline = t + 120 }
    local function Allowed()
        return e.profileAnswer == job and e.settings.autoProfilerReplies ~= false and Live(e, job)
    end
    local function Send(text)
        local now = e.now()
        if not now or not Allowed() then return CancelAnswer(e) end
        if not text then CancelAnswer(e) return Reply("cancelled") end
        local packets = share.Packets(text, now, token)
        if not packets then CancelAnswer(e) return Reply("failed") end
        local left = #packets
        local function Sent()
            left = left - 1
            if left == 0 and e.profileAnswer == job then e.profileAnswer = nil end
        end
        for _, packet in ipairs(packets) do
            if not e.Tell(id, packet, 3, Allowed, nil, Sent) then
                CancelAnswer(e)
                return Reply("failed")
            end
        end
    end

    if scan then
        -- Read the same aggregate counters as /ql scan debug. Never start a
        -- scan, sample the profiler, or include the detailed peer directory.
        local api = addon.AuctionScan
        if not api or not api.Report then return Reply("unavailable") end
        local ok, text = pcall(api.Report)
        if not ok or not share.ValidReport(text, true) then return Reply("unavailable") end
        e.profileAnswer, e[cooldown] = job, t + COOLDOWN
        print(("QuestLoom · %s requested auction scan debug. Private reply. Disable in Config → Advanced → Profiler."):format(
            e.members[id].name))
        return Send(text)
    end

    if not (C_Timer and C_Timer.After) then return Reply("unavailable") end
    local session, reason = profiler.StartRequested(kind == "M")
    if not session then return Reply(reason) end
    job.session, job.deadline = session, job.deadline + DURATION
    e.profileAnswer, e[cooldown] = job, t + COOLDOWN
    C_Timer.After(DURATION, function()
        if e.profileAnswer ~= job then return end
        if not Allowed() then return CancelAnswer(e) end
        local text = profiler.EndRequested(job.session, true)
        job.session = nil
        Send(text)
    end)
    Reply("started")
    print(("QuestLoom · %s requested 10s of %s. Private reply. Disable in Config → Advanced → Profiler."):format(
        e.members[id].name, session.memory and "QuestLoom timing and memory stats" or "QuestLoom timing stats"))
end

function Requests.Receive(e, id, fields)
    if not Available(e, id) then return end
    local token, kind = fields[2], fields[3]
    if #fields == 3 and (kind == "T" or kind == "M" or kind == "S") then
        if kind == "S" and not Available(e, id, true) then return end
        return Answer(e, id, token, kind)
    end
    local r = e.profileRequest
    if not r or id ~= r.id or token ~= r.token or not Live(e, r) then return end
    if #fields == 3 and errors[kind] then
        Feedback(e, errors[kind])
    elseif #fields == 3 and kind == "started" and not r.scan and r.status == "Requesting" then
        r.status, r.deadline = "Recording", e.clock() + DURATION + 120
    elseif #fields == 7 then
        if r.scan and r.status ~= "Receiving scan debug" then
            r.status, r.deadline = "Receiving scan debug", e.clock() + 120
        elseif not r.scan then r.status = "Receiving" end
        if share.Receive(e.members[id], "P|" .. table.concat(fields, "|", 3), true, r.scan) then
            Feedback(e, r.scan and "Scan debug ready in Guild reports" or "Ready in Guild reports")
            local label = r.scan and "scan debug" or "report"
            print(("QuestLoom · Private %s from %s ready in Config → Advanced → Profiler → Guild reports."):format(
                label, e.members[id].name))
        end
    end
end
