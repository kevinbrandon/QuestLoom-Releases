local _, addon = ...
local Requests, profiler, share = {}, addon.Profiler, addon.ProfilerShare
addon.ProfilerRequests = Requests

local DURATION, COOLDOWN = 10, 60
local errors = {
    busy = "Already recording.",
    cooldown = "Cooling down. Try again in a minute.",
    disabled = "Automatic replies disabled.",
    unavailable = "Capture unavailable.",
    cancelled = "Capture interrupted.",
    failed = "Transfer failed.",
}

-- Only established, online peers can exchange these private messages. Tell
-- checks both sessions and guild permissions again when each packet leaves.
local function Available(e, id)
    local peer = e.peers[id]
    return id ~= e.origin and peer and peer.started and peer.caps:find("P", 1, true) and e.Valid(id)
end

local function Live(e, job)
    return e.peers[job.id] == job.peer and Available(e, job.id) and e.clock() < job.deadline
end

local function Feedback(e, message)
    e.profileRequest = nil
    e.profileNotice = { text = message, untilAt = e.clock() + 20 }
end

local function CancelAnswer(e)
    local job = e.profileAnswer
    if job then profiler.EndRequested(job.session, false) end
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
        Feedback(e, e.clock() >= request.deadline and "Profile request timed out." or "Guildmate unavailable.")
    end
end

local function Request(e, id, memory)
    if e ~= addon.GuildExchange.Current() or e.profileRequest or not Available(e, id) then return end
    local token = addon.GuildTransport.Random()
    local request = { id = id, peer = e.peers[id], token = token, deadline = e.clock() + 30, status = "Requesting" }
    e.profileRequest = request
    if not e.Tell(id, "P|" .. token .. (memory and "|M" or "|T"), 1, function()
        return e.profileRequest == request and Live(e, request)
    end) then Feedback(e, "Guild queue full. Try again.") end
end

function Requests.Menu(owner, memory)
    local e = addon.GuildExchange.Current()
    if not e then return end
    addon.CreateContextMenu(owner, function(_, menu)
        menu:CreateTitle(memory and "10s · Timing and memory" or "10s · Timing")
        local ids = {}
        for id in pairs(e.peers) do
            if Available(e, id) then ids[#ids + 1] = id end
        end
        table.sort(ids, function(a, b) return e.members[a].name < e.members[b].name end)
        if #ids == 0 then menu:CreateTitle("No compatible guildmates online") end
        if #ids > 12 then menu:SetScrollMode(320) end
        for _, id in ipairs(ids) do
            menu:CreateButton(e.members[id].name, function() Request(e, id, memory) end)
        end
    end)
end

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
    return available, enabled, notice and notice.untilAt > e.clock() and notice.text or "10s · Private reply"
end

local function Answer(e, id, token, memory)
    local peer, t = e.peers[id], e.clock()
    if peer.profileReplyAt and t < peer.profileReplyAt then return end
    peer.profileReplyAt = t + 5
    local function Reply(status)
        e.Tell(id, "P|" .. token .. "|" .. status, 1)
    end
    if e.settings.autoProfilerReplies == false then return Reply("disabled") end
    if e.profileAnswer then return Reply("busy") end
    if e.nextProfileAt and t < e.nextProfileAt then return Reply("cooldown") end
    if not (C_Timer and C_Timer.After) then return Reply("unavailable") end
    local session, reason = profiler.StartRequested(memory)
    if not session then return Reply(reason) end

    local job = { id = id, peer = peer, token = token, session = session, deadline = t + DURATION + 120 }
    e.profileAnswer, e.nextProfileAt = job, t + COOLDOWN
    local function Allowed()
        return e.profileAnswer == job and e.settings.autoProfilerReplies ~= false and Live(e, job)
    end
    C_Timer.After(DURATION, function()
        if e.profileAnswer ~= job then return end
        local now = e.now()
        if not now or not Allowed() then return CancelAnswer(e) end
        local text = profiler.EndRequested(job.session, true)
        job.session = nil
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
    end)
    Reply("started")
    print(("QuestLoom · %s requested 10s of %s. Private reply. Disable in Config → Profiler."):format(
        e.members[id].name, memory and "QuestLoom timing and memory stats" or "QuestLoom timing stats"))
end

function Requests.Receive(e, id, fields)
    if not Available(e, id) then return end
    local token, kind = fields[2], fields[3]
    if #fields == 3 and (kind == "T" or kind == "M") then
        return Answer(e, id, token, kind == "M")
    end
    local r = e.profileRequest
    if not r or id ~= r.id or token ~= r.token or not Live(e, r) then return end
    if #fields == 3 and errors[kind] then
        Feedback(e, errors[kind])
    elseif #fields == 3 and kind == "started" and r.status == "Requesting" then
        r.status, r.deadline = "Recording", e.clock() + DURATION + 120
    elseif #fields == 7 then
        r.status = "Receiving"
        if share.Receive(e.members[id], "P|" .. table.concat(fields, "|", 3), true) then
            Feedback(e, "Ready in Guild reports")
            print("QuestLoom · Private report from " .. e.members[id].name .. " ready in Config → Profiler → Guild reports.")
        end
    end
end
