local _, addon = ...
local Share, wire = {}, addon.GuildWire
addon.ProfilerShare = Share

-- Keep profiler text out of profile storage and relays. Direct replies need
-- space for the exchange's two session IDs and the matching request ID.
local TTL, CHUNK, MAX_PARTS, MAX_SENDERS = 600, 153, 96, 12
local DIRECT_CHUNK = 144
local inbox, outgoing, failure = {}, nil, nil

local function Forget(id)
    addon.CloseCopyableReport(inbox[id])
    inbox[id] = nil
end

function Share.Clear()
    for id in pairs(inbox) do Forget(id) end
    outgoing, failure = nil, nil
end

local function Context()
    local engine = addon.GuildExchange.Current()
    local now = engine and engine.now()
    if not now or not engine.members[engine.origin] or not engine.members[engine.origin].current then
        return nil, nil, "Guild connection unavailable."
    end
    if engine.settings.paused then return nil, nil, "Guild sync paused." end
    return engine, now
end

function Share.Prune()
    if not outgoing and not next(inbox) then return end
    local engine, now = Context()
    if not engine then return Share.Clear() end
    for id, entry in pairs(inbox) do
        if entry.scope ~= engine.scope or entry.expires <= now or not engine.members[entry.sender]
            or engine.settings.ignore[entry.sender] or not entry.text and now >= entry.timeout then
            Forget(id)
        end
    end
    if outgoing then
        if outgoing.scope ~= engine.scope or now >= outgoing.expires then
            outgoing = nil
        elseif outgoing.sent < outgoing.total and (engine.queue.depth == 0 or now >= outgoing.timeout) then
            outgoing, failure = nil, "Transfer interrupted. Try again."
        end
    end
end

function Share.Packets(text, now, request)
    local chunk = request and DIRECT_CHUNK or CHUNK
    local total = math.ceil(#text / chunk)
    if total > MAX_PARTS then return end
    local prefix = request and ("P|" .. request .. "|") or "P|"
    local header = prefix .. ("%d|%s|%d|"):format(now + TTL, wire.Hash(text), total)
    local packets = {}
    for i = 1, total do
        packets[i] = header .. i .. "|" .. wire.Encode(text:sub((i - 1) * chunk + 1, i * chunk))
    end
    return packets
end

function Share.Send()
    Share.Prune()
    local engine, now = Context()
    if not engine or outgoing and outgoing.sent < outgoing.total then return end
    local session = addon.Profiler.Snapshot()
    if session.running or #session.rows == 0 then return end
    local packets = Share.Packets(addon.Profiler.Report(), now)
    if not packets then failure = "Report too large to share." return end
    local job = { scope = engine.scope, expires = now + TTL, timeout = now + 120, sent = 0, total = #packets }
    outgoing, failure = job, nil
    local function Valid()
        local current, t = Context()
        return job == outgoing and engine == current and t < job.timeout
    end
    local function Sent() job.sent = job.sent + 1 end
    for _, body in ipairs(packets) do
        if not engine.queue.Queue(3, nil, body, Valid, nil, Sent) then
            outgoing, failure = nil, "Guild queue full. Try again."
            return
        end
    end
end

function Share.ValidReport(text, scan)
    local header = scan and "^QuestLoom · Auction scan · " or "^QuestLoom profiler · stopped · "
    return type(text) == "string" and text:match(header) and not text:gsub("\n", ""):find("[%c|]")
end

function Share.Receive(member, body, direct, scan)
    if scan and not direct then return end
    local engine, now = Context()
    local sender = member.identity
    if not engine or not sender or not engine.members[sender] or engine.settings.ignore[sender] then return end
    local id = scan and ("scan:" .. sender) or direct and ("private:" .. sender) or sender
    local chunk = direct and DIRECT_CHUNK or CHUNK
    local expires, digest, total, index, encoded = body:match("^P|(%d+)|(%x+)|(%d+)|(%d+)|([%w_-]+)$")
    expires, total, index = tonumber(expires), tonumber(total), tonumber(index)
    if not expires or expires <= now or expires > now + TTL or #digest ~= 8
        or total < 1 or total > MAX_PARTS or index < 1 or index > total or #encoded > 204 then return end
    local entry = inbox[id]
    if entry and (entry.expires > expires or entry.expires == expires and
        (entry.text or entry.digest ~= digest or entry.total ~= total or entry.parts[index])) then return end
    local ok, part = pcall(wire.Decode, encoded)
    if not ok or #part == 0 or #part > chunk or index < total and #part ~= chunk then return end
    if not entry or entry.expires < expires then
        Share.Prune()
        local count = 0
        for _ in pairs(inbox) do count = count + 1 end
        if not inbox[id] and count >= MAX_SENDERS then return end
        Forget(id)
        entry = { name = member.name, sender = sender, direct = direct, scan = scan, scope = engine.scope,
            expires = expires, timeout = now + 120, digest = digest, total = total, have = 0, parts = {} }
        inbox[id] = entry
    end
    entry.parts[index], entry.have = part, entry.have + 1
    if entry.have == total then
        local text = table.concat(entry.parts)
        -- Never put links, textures or other UI escapes from another client in the edit box.
        if wire.Hash(text) ~= digest or not Share.ValidReport(text, scan) then return Forget(id) end
        entry.parts, entry.text = nil, text
        return true
    end
end

function Share.Status()
    Share.Prune()
    local engine, now, reason = Context()
    local count, receiving = 0, false
    for _, entry in pairs(inbox) do
        if entry.text then count = count + 1 elseif not entry.direct then receiving = true end
    end
    if not engine then return count, false, reason end
    if outgoing and outgoing.sent < outgoing.total then
        return count, false, ("Sending to guild · %d/%d"):format(outgoing.sent, outgoing.total)
    end
    if failure then return count, true, failure end
    if receiving then return count, true, "Receiving a guild report…" end
    if outgoing then
        local left = outgoing.expires - now
        return count, true, ("Shared · expires in %d:%02d"):format(math.floor(left / 60), left % 60)
    end
    return count, true, "Online guildmates can copy for 10 min."
end

function Share.Menu(_, menu)
    Share.Prune()
    local _, now = Context()
    menu:CreateTitle("Guild reports · Open to copy")
    for id, entry in pairs(inbox) do
        if entry.text then
            local expires = entry.expires
            local left = expires - now
            local kind = entry.scan and " · Scan debug · Private" or entry.direct and " · Private" or ""
            local label = ("%s%s · %d:%02d left"):format(entry.name, kind, math.floor(left / 60), left % 60)
            menu:CreateButton(label, function()
                Share.Prune()
                local report = inbox[id]
                if report and report.expires == expires and report.text then
                    local title = report.scan and "QuestLoom scan debug · " or "QuestLoom profiler · "
                    addon.ShowCopyableReport(title .. report.name, report.text, nil, true, report)
                end
            end)
        end
    end
end
