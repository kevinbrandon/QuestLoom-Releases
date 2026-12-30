-- Guild / home-group auction exchange. Q asks for a newer scan, O offers
-- one and R selects an offer. P requests a delta against a prior transfer.
-- D/E carry full pages, U/Z carry patch pages. One stream serves all listeners.
local _, addon = ...
local Peers, Market = {}, addon.AuctionMarket
addon.AuctionPeers = Peers
local PREFIX = "QLMarket2"
local MAX_PAGES, MAX_ITEMS, TTL = 4096, 60000, 86400
local POLL, FRESH = 60, 900
local REPAIR_BURST, REPAIR_INTERVAL = 8, 8
local lastTransfer, bid, running, waitingSince
local chat, registered, channels, incoming, budget
local Read = Market.Read

local function Joined(channel)
    if channel == "GUILD" then return _G.IsInGuild and Read(_G.IsInGuild()) end
    local home = _G.LE_PARTY_CATEGORY_HOME
    if IsInGroup and Read(IsInGroup(home)) then
        return channel == (IsInRaid and Read(IsInRaid(home)) and "RAID" or "PARTY")
    end
end

local function Active(state)
    return registered and channels[state.channel] == state and Joined(state.channel) and Market.Sharing() == state.scope
end

local function Send(state, body)
    if not Active(state) or #body > 240 then return false end
    if chat.InChatMessagingLockdown and Read(chat.InChatMessagingLockdown()) ~= false then return false end
    -- Share the regular token bucket with guild profiles when available.
    local engine = addon.GuildExchange and addon.GuildExchange.Current()
    local queue = engine and engine.queue or budget
    if queue then
        local allowed, wait = queue.Allow(#body)
        if not allowed then return false, wait end
    end
    local ok, result = pcall(chat.SendAddonMessage, PREFIX, body, state.channel)
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    if ok and (Read(result) == true or Read(result) == success) then
        if queue then queue.sent = queue.sent + #body end
        return true
    end
    return false
end

-- Pace successful pages by their wire size. A temporarily empty guild
-- budget has a known refill time. Reserve longer retries for client errors.
-- Return a delay on success, false while retrying, nil on abandonment.
function Peers.SendPage(state, packet, transfer, pump)
    local sent, wait = Send(state, packet)
    if sent then
        transfer.retries, transfer.blockedAt = 0, nil
        return math.max(.1, #packet / addon.GuildTransport.BytesPerSecond)
    end
    local now = GetTime()
    transfer.blockedAt = transfer.blockedAt or now
    if wait then
        state.budgetWaits = (state.budgetWaits or 0) + 1
        wait = math.max(.05, wait)
    else
        state.sendFailures = (state.sendFailures or 0) + 1
        transfer.retries = (transfer.retries or 0) + 1
        if transfer.retries > 6 then return end
        wait = .8 + math.random()
    end
    if now - transfer.blockedAt + wait > 12 then return end
    C_Timer.After(wait, pump)
    return false
end

local function Latest()
    return Market.Stamp(Market:SavedHouse(Market:PlayerHouse()))
end

-- Five payload bits per printable character. The sixth bit means that
-- another digit follows. Bound decoding before allocating a price record.
local alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
local codes, chars = {}, {}
for i = 0,63 do
    chars[i] = alphabet:sub(i+1,i+1)
    codes[alphabet:byte(i+1)] = i
end

local function Pack(value)
    local result = ""
    while value >= 32 do
        result, value = result .. chars[32 + value%32], math.floor(value/32)
    end
    return result .. chars[value]
end

local function Unpack(body, pos)
    local value, scale = 0, 1
    for _ = 1,9 do
        local digit = codes[body:byte(pos)]
        if not digit then return end
        value, pos = value + (digit%32)*scale, pos+1
        if digit < 32 then return value, pos end
        scale = scale*32
    end
end

local function ValidKey(key)
    if #key > 48 or not key:match("^%d[%d:]*$") then return end
    if key:find("::") or key:sub(-1) == ":" then return end
    for part in key:gmatch("%d+") do
        if part:sub(1,1) == "0" or tonumber(part) > 10000000 then return end
    end
    return tonumber(key) or key
end

local function ValidPrice(low, mid, count)
    return low and low >= 1 and mid and mid >= low and mid <= 1e12 and count and count >= 1 and count <= 100000000
        and low%1 == 0 and mid%1 == 0 and count%1 == 0
end

-- Common cases (no bonus, a single unit, minimum equals median) need
-- only the item ID and price. Three flags describe the optional fields.
local function Encode(key, row)
    local id = tonumber(key)
    local extra = ""
    if not id then
        id = tonumber(key:match("^%d+"))
        for bonus in key:gmatch(":(%d+)") do extra = extra .. Pack(tonumber(bonus)) end
        extra = extra .. Pack(0)
    end
    local flags = extra == "" and 0 or 1
    local low, mid, count = row[2], row[3], row[4]
    local result = extra .. Pack(low)
    if mid > low then flags, result = flags + 2, result .. Pack(mid-low) end
    if count > 1 then flags, result = flags + 4, result .. Pack(count) end
    return Pack(id*8 + flags) .. result
end

local function Decode(body, pos, patch)
    local head
    head, pos = Unpack(body, pos)
    if not head or head < 8 or head >= 80000008 then return end
    local key = math.floor(head/8)
    if head%2 == 1 then
        local bonus
        repeat
            bonus, pos = Unpack(body, pos)
            if not bonus or bonus > 10000000 then return end
            if bonus > 0 then key = key .. ":" .. bonus end
            if #tostring(key) > 48 then return end
        until bonus == 0
        if type(key) ~= "string" then return end
    end
    local low
    local delta, count = 0, 1
    low, pos = Unpack(body, pos)
    if not low then return end
    -- A zero minimum is reserved for deletions in patch pages only.
    if patch and low == 0 and head%8 <= 1 then return key, false, pos end
    if head%4 >= 2 then delta, pos = Unpack(body, pos) end
    if not delta then return end
    if head%8 >= 4 then count, pos = Unpack(body, pos) end
    if not ValidPrice(low, low+delta, count) then return end
    return key, table.concat({low,low+delta,count}, ","), pos
end

-- The journal uses the same record encoding, channel checks and byte budget.
Peers.Encode, Peers.Decode = Encode, Decode
Peers.ValidKey, Peers.ValidPrice = ValidKey, ValidPrice
Peers.Send, Peers.Active = Send, Active
Peers.Pack, Peers.Unpack = Pack, Unpack

function Peers.Busy()
    if incoming then return true end
    for _, state in pairs(channels) do if state.stream then return true end end
end

function Peers.Channels()
    return channels
end

-- Replay from the saved wire bytes even when a listener is far behind.
-- Yield to the live stream after eight pages (under four seconds at the
-- normal rate). Cap total replay traffic at one extra copy plus a burst.
local function Repair(state, stream, pump)
    local first = stream.repair
    if not first then return end
    if stream.burst >= REPAIR_BURST then
        stream.burst = 0
        return
    end
    if stream.repaired >= stream.nextPage + REPAIR_BURST then
        stream.repair = nil
        return
    end
    local delay = Peers.SendPage(state, state.replay.pages[first], stream, pump)
    if delay == false then return true end
    stream.repair = delay and first+1 < stream.nextPage and first+1 or nil
    if delay then
        stream.burst, stream.repaired = stream.burst+1, stream.repaired+1
        C_Timer.After(delay, pump)
        return true
    end
end

-- Never forward a peer snapshot. Look up only first-hand, current listings
-- in the active provider. The auction house name never comes from the wire.
local function Stream(state, offer)
    local house = Market:PlayerHouse()
    local data = Market.LocalHouse(house)
    if not Market.Native() or not data or not data.items or Market.Stamp(data) ~= offer.at then return end
    -- Compare the wire values actually sent, including the exact variant and
    -- quantity. Do not use daily history as a baseline: it can skip scans.
    local base = offer.compared or state.base
    if not offer.compared and (not base or base.revision ~= offer.request) then base = nil end
    local snapshot = {items={}, revision=offer.revision, at=offer.at}
    -- Keep the exact bytes for one stream. The provider can change iteration
    -- order, so regenerating the tail by page number could produce gaps.
    state.replay = {header=offer.header, at=offer.at, pages={}}
    local seq, key, sent, count = 1, nil, 0, 0
    local packet, last, removing
    local removed = 0
    local body, lastPage = "", GetServerTime()
    local header = offer.header .. (base and base.revision .. "|" or "")
    local limit = 240-#header-6 -- operation, up to four sequence digits and separator
    local function Pump()
        if not Active(state) or state.stream ~= offer then return end
        local source = removing and base.items or data.items
        if GetServerTime()-offer.at >= TTL or Market.Stamp(Market.LocalHouse(house)) ~= offer.at or seq > MAX_PAGES
            or (key and not source[key]) then
            state.stream = nil
            return
        end
        if Repair(state, offer, Pump) then return end
        if not packet then
            local full = false
            for _ = 1, 120 do
                local id = next(source, key)
                if not id then
                    if base and not removing then
                        removing, source, key = true, base.items, nil
                    else last = true break end
                else
                    local entry, encoded
                    if removing then
                        if not snapshot.items[id] then entry = Encode(id, {false,0,0,1}) end
                    elseif ValidKey(tostring(id)) then
                        local row = Market.LocalPrice(id, house)
                        if row and row[1] == offer.at and ValidPrice(row[2],row[3],row[4]) then
                            encoded = Encode(id, row)
                            if not base or base.changed and addon.AuctionBuckets.Changed(base,id,data.items[id])
                                or not base.changed and base.items[id] ~= encoded then entry = encoded end
                        end
                    end
                    if entry and #body + #entry > limit then full = true break end
                    if encoded then
                        snapshot.items[id], count = encoded, count+1
                        if count > MAX_ITEMS then state.stream = nil return end
                    end
                    if entry then
                        body, sent = body .. entry, sent+1
                        if removing then removed = removed+1 end
                    end
                    key = id
                end
            end
            -- Sparse changes can span many slices. Fill the page across
            -- frames, but keep the listener alive during a long comparison.
            if not full and not last and GetServerTime()-lastPage < 5 then C_Timer.After(0, Pump) return end
            local op = base and (last and "Z" or "U") or (last and "E" or "D")
            packet = op .. header .. seq .. "|" .. body
        end
        offer.sent = sent
        local delay = Peers.SendPage(state, packet, offer, Pump)
        if delay then
            state.replay.pages[seq] = packet
            offer.nextPage = seq+1
            if last then
                state.replay.complete = true
                state.base, state.stream = snapshot, nil
                state.lastSent = base and ("Patch · " .. sent .. " changes · " .. removed .. " removed")
                    or ("Full scan · " .. sent .. " entries")
                return
            end
            seq, packet, body, lastPage = seq+1, nil, "", GetServerTime()
            C_Timer.After(delay, Pump)
        elseif delay == nil then state.stream = nil end
    end
    offer.patch = base ~= nil
    state.stream, state.nextStream = offer, GetServerTime()+POLL
    Pump()
end

-- Collect requests for the same offer before choosing the format. A new
-- listener or two different starting revisions require one ordinary stream.
local function Request(state, header, revision, now)
    if incoming and incoming.state == state and incoming.header == header
        and (not revision or (incoming.base and incoming.base.revision == revision)) then
        incoming.requested = true
    end
    local offer = state.offer
    if not offer or offer.header ~= header or now > offer.expires or state.stream or now < state.nextStream then return end
    if offer.queued then
        if revision ~= offer.request then offer.request = nil end
        return
    end
    offer.queued, offer.request = true, revision
    C_Timer.After(2.2, function()
        if Active(state) and state.offer == offer and not state.stream then Stream(state, offer) end
    end)
end

local function Offer(state, since)
    if state.stream or not Market.Native() or not Active(state) then return end
    if state.offer and state.offer.compare and state.offer.expires > GetServerTime() and not state.offer.queued then return end
    local now = GetServerTime()
    local at = Market.Stamp(Market.LocalHouse(Market:PlayerHouse()))
    if now < state.nextStream and state.offer and at <= state.offer.at then return end
    if now < state.nextOffer and state.offer and state.offer.at >= at then return end
    if at <= since or at > now or now - at >= TTL or (state.pending and state.pending >= at) then return end
    state.pending = at
    C_Timer.After(1 + math.random()*3, function()
        if state.pending ~= at or not Active(state) then return end
        state.pending = nil
        local token = math.random(100000,999999)
        local header = "|" .. state.scope .. "|" .. at .. "|" .. token .. "|"
        if state.offer and at > state.offer.at then state.nextStream = 0 end
        state.nextOffer = GetServerTime() + 30
        local data = Market.LocalHouse(Market:PlayerHouse())
        local function Valid()
            return Active(state) and data and data.at == at and Market.LocalHouse(Market:PlayerHouse()) == data
        end
        if not Valid() then return end
        addon.AuctionBuckets.Index(data.items,Valid,function(index)
            state.offer = {header=header, at=at, revision=at..":"..token, expires=GetServerTime()+20,index=index}
            addon.AuctionNetwork.Beacon(state)
            Send(state, "O" .. header .. (state.base and state.base.revision or "") .. "|" .. index.root)
        end)
    end)
end

function Peers.Offer()
    for _, state in pairs(channels) do Offer(state, 0) end
end

local function Replay(state, header, first, now)
    local saved = state.replay
    if not saved or saved.header ~= header or not saved.pages[first]
        or Market.Stamp(Market.LocalHouse(Market:PlayerHouse())) ~= saved.at then return end
    local stream = state.stream
    if stream then
        if stream.nextPage and first < stream.nextPage and not stream.repair and now >= (stream.nextRepair or 0) then
            stream.burst, stream.repaired = 0, stream.repaired or 0
            stream.repair, stream.nextRepair = first, now+REPAIR_INTERVAL
        end
        return
    end
    if not saved.complete or now < (state.nextReplay or 0) then return end
    state.nextReplay = now+60
    local replay = {sent=0,replaying=true}
    state.stream = replay
    local function Pump()
        if not Active(state) or state.stream ~= replay then return end
        local packet = saved.pages[first]
        if not packet or state.replay ~= saved or GetServerTime()-saved.at >= TTL
            or Market.Stamp(Market.LocalHouse(Market:PlayerHouse())) ~= saved.at then
            state.stream = nil
            return
        end
        if Repair(state, replay, Pump) then return end
        local delay = Peers.SendPage(state,packet,replay,Pump)
        if delay then
            first, replay.sent = first+1, replay.sent+1
            replay.nextPage = first
            if saved.pages[first] then return C_Timer.After(delay,Pump) end
            state.lastSent = "Resumed · "..replay.sent.." pages"
            state.stream = nil
        elseif delay == nil then state.stream = nil end
    end
    C_Timer.After(.5,Pump)
end

local function Pending()
    local saved = addon.AuctionJournal.Pending()
    if not saved then return end
    local current = Market:SavedHouse(Market:PlayerHouse())
    if saved.at <= Market.Stamp(current) or (saved.patch and (not current
        or addon.AuctionBuckets.Revision(current) ~= saved.base or current.source ~= saved.baseSource)) then
        addon.AuctionJournal.Checkpoint(nil)
        return
    end
    return saved, current
end

-- A saved cursor is displayable even while the source is offline. Never
-- treat it as an active job for polling, scan suppression or price lookups.
function Peers.Download()
    if incoming then return incoming end
    local history = addon.AuctionJournal.Download()
    if history then return history end
    local saved = Pending()
    if saved then
        local state = channels[saved.channel]
        return {paused=true, header=saved.header, channel=saved.channel, next=saved.next,
            online=state and addon.AuctionNetwork.Active(state,saved.sender), pollAt=state and state.pollAt,
            total=Unpack(saved.root,1), count=saved.count, patch=saved.patch}
    end
end

local function RetryPage(job)
    local now = GetServerTime()
    if now < (job.retryAt or 0) then return end
    if not addon.AuctionNetwork.Active(job.state,job.sender) then return end
    if Send(job.state, "L"..job.header..job.next) then
        job.waitingPage, job.retryAt = job.next, now+REPAIR_INTERVAL
        job.requests = (job.requests or 0)+1
    else
        job.retryAt = now+2
    end
end

local function Watch(job)
    job.total = Unpack(job.root,1)
    incoming = job
    local function Expire()
        if incoming ~= job then return end
        local idle = GetServerTime() - job.seen
        if idle >= 20 or not Active(job.state) then
            addon.AuctionNetwork.Timeout(job.sender)
            incoming = nil
            addon.AuctionDownload.Restore()
            return
        end
        -- No later sequence will reveal a missing final page.
        -- A lost request must not force a minute-long pause. Only a
        -- valid next page resets the idle timeout, never a request.
        if idle >= REPAIR_INTERVAL and (job.next > 1 or job.waitingPage) and not job.finished then RetryPage(job) end
        C_Timer.After(4, Expire)
    end
    C_Timer.After(REPAIR_INTERVAL, Expire)
end

local function Resume(state)
    local saved, current = Pending()
    if not saved or saved.channel ~= state.channel or not addon.AuctionNetwork.Active(state,saved.sender) then return end
    if Send(state,"L"..saved.header..saved.next) then
        Watch({state=state, sender=saved.sender, header=saved.header, revision=saved.revision, at=saved.at,
            root=saved.root, items=saved.items, count=saved.count, removed=saved.removed, next=saved.next, patch=saved.patch,
            base=saved.patch and current, seen=GetServerTime(), requested=true,
            retryAt=GetServerTime()+REPAIR_INTERVAL, waitingPage=saved.next, requests=1})
    end
end

-- Automatic scanner election. Sharing a channel does not imply that anyone
-- else is at an auctioneer. Only an eligible client bids, then the lowest
-- ticket starts. A short lease covers late arrivals and disappears on logout.
local function Signal(state, op, ticket)
    addon.AuctionNetwork.Beacon(state)
    return Send(state, op.."|"..state.scope.."|"..GetServerTime().."|"..ticket.."|")
end

local function Announce(op, ticket)
    local sent = false
    for _, state in pairs(channels) do
        if Signal(state, op, ticket) then sent = true end
    end
    return sent
end

function Peers.CancelBid()
    bid, waitingSince = nil, nil
end

function Peers.ScanStarted(house)
    local ticket = bid or math.random(100000,999999)
    Peers.CancelBid()
    if not registered or not Market.Sharing() or house ~= Market:PlayerHouse() then return end
    local scan = {ticket=ticket}
    running = scan
    local function Heartbeat()
        if running ~= scan then return end
        Announce("S", ticket)
        C_Timer.After(6, Heartbeat)
    end
    Heartbeat()
end

function Peers.ScanEnded(success)
    if running then
        Announce(success and "T" or "X", running.ticket)
        running = nil
    end
end

local function Coordinate(state, op, sender, ticket, now)
    if not Market.Native() then return end
    if op == "C" then
        if running then
            if now >= (state.nextReply or 0) then
                state.nextReply = now+2
                Signal(state,"S",running.ticket)
            end
            return
        end
        if addon.AuctionNetwork.Trusted(sender) and (not state.bidUntil or state.bidUntil <= now or ticket < state.bid) then
            state.bid, state.bidUntil, state.bidder = ticket, now+4, sender
        end
        -- A new visitor may have missed the offer after the last scan.
        local at = Market.Stamp(Market.LocalHouse(Market:PlayerHouse()))
        if at <= now and now-at < FRESH and now >= (state.nextReply or 0) then
            state.nextReply = now+4
            Signal(state,"T",ticket)
            Offer(state,now-FRESH)
        end
    elseif (op == "S" or op == "T") and addon.AuctionNetwork.Trusted(sender) then
        state.scanner = {sender=sender,ticket=ticket,expires=now+16,ready=op=="T"}
        state.bidUntil = nil
    elseif op == "X" and state.scanner and state.scanner.sender == sender and state.scanner.ticket == ticket then
        state.scanner = nil
    end
end

-- No local cooldown is spent while waiting. A manual scan bypasses this
-- decision. Never rely indefinitely on a peer's unverified announcement.
function Peers.ScanDelay(house)
    if not registered or not Market.Sharing() or house ~= Market:PlayerHouse() then return end
    local now = GetServerTime()
    local data = Market:SavedHouse(house)
    -- Always bootstrap and periodically verify locally at an eligible
    -- auctioneer, even if other players continuously announce fresh scans.
    if now-Market.Stamp(Market.LocalHouse(house)) >= 21600 then return end
    if data and data.shared and addon.AuctionNetwork.Trusted(data.source) and not next(data.quarantine or {}) and now-data.at < FRESH then
        Peers.CancelBid()
        return math.min(5,FRESH-(now-data.at)), "Using peer scan from "..Market:Age(data.at).." ago"
    end
    if not next(channels) then return end
    waitingSince = waitingSince or now
    local expired = now-waitingSince >= 150
    if incoming and not incoming.waitingPage and Active(incoming.state) and addon.AuctionNetwork.Trusted(incoming.sender)
        and now-incoming.at < FRESH and (not expired or incoming.next > 1) then
        bid = nil
        return 1, incoming.next > 1 and "Receiving peer prices" or "Waiting for peer prices"
    end
    if expired then return end
    for _, state in pairs(channels) do
        local other = state.scanner
        if Active(state) and other and addon.AuctionNetwork.Trusted(other.sender) and now < other.expires then
            bid = nil
            return 1, other.ready and "Waiting for peer prices" or "Another player is scanning"
        end
    end
    if not bid then
        bid = math.random(100000,999999)
        if Announce("C",bid) then return 1.25, "Checking for another scanner" end
        return
    end
    for _, state in pairs(channels) do
        if Active(state) and state.bidUntil and addon.AuctionNetwork.Trusted(state.bidder) and now < state.bidUntil and state.bid < bid then
            bid = nil
            return 2, "Waiting for elected scanner"
        end
    end
end

local function Compared(state,offer,base)
    offer.queued,offer.compared = true,base
    Stream(state,offer)
end

local function Accept(state, sender, header, at, revision, summary)
    local buckets = addon.AuctionBuckets
    local root,vector,advertised = buckets.Parse(summary)
    if not root then return end
    if at <= Latest() then return end
    if incoming then
        if incoming.waitingPage then
            if at < incoming.at then return end
        elseif incoming.requested or not addon.AuctionNetwork.Better(sender,at,false,incoming) then return end
    end
    local job = {state=state, sender=sender, header=header, at=at, next=1, items={}, count=0, seen=GetServerTime()}
    local old = Market:SavedHouse(Market:PlayerHouse())
    if old and old.items and (old.shared or Market.Native()) and not state.forceFull then job.base = old end
    job.revision,job.root = revision,root
    Watch(job)
    C_Timer.After(3, function()
        if incoming ~= job or job.requested or at <= Latest() then return end
        if job.base and (old.source ~= sender or old.revision ~= advertised) then
            if vector[0] < 128 then job.base = nil
            else return buckets.Start(job,vector,function() return incoming == job and Active(state) and job.next == 1 end) end
        end
        local request = job.base and ("P" .. header .. job.base.revision) or ("R" .. header)
        job.requested = Send(state, request)
    end)
    local function Fallback()
        if incoming ~= job or job.next ~= 1 or at <= Latest() then return end
        if job.compare and GetServerTime()-job.seen < 10 then return C_Timer.After(5,Fallback) end
        job.compare = nil
        job.requested = Send(state,"R"..header) or job.requested
    end
    if job.base then C_Timer.After(10,Fallback) end
end

local function Publish(job)
    local function Verified(items,index)
        if incoming ~= job then return end
        if index.root ~= job.root then
            job.state.forceFull,incoming = true,nil
            addon.AuctionJournal.Checkpoint(nil)
            if not job.patch then addon.AuctionNetwork.Invalid(job.sender) end
            return
        end
        job.state.forceFull = nil
        if Active(job.state) and next(items) and Market.Receive(job.at, items, job.sender, job.revision) then
            addon.AuctionDownload.Complete(job)
            lastTransfer = (job.patch and "Peer patch" or "Full peer scan") .. " · " .. job.count
                .. (job.patch and (" changes · " .. job.removed .. " removed") or " entries")
        end
        incoming = nil
    end
    local function Commit(items)
        addon.AuctionBuckets.Index(items,function() return incoming == job end,function(index) Verified(items,index) end)
    end
    if not job.patch then return Commit(job.items) end
    -- Apply updates to a new map. A stale or interrupted patch must never
    -- modify the readable baseline, even when the final merge spans frames.
    local items, count, key = job.items, job.count-job.removed, nil
    local function Copy()
        if incoming ~= job then return end
        if not Active(job.state) or Market:SavedHouse(Market:PlayerHouse()) ~= job.base then incoming = nil return end
        for _=1,300 do
            key = next(job.base.items,key)
            if not key then return Commit(items) end
            if items[key] == false then
                items[key] = nil
            elseif items[key] == nil then
                count = count+1
                if count > MAX_ITEMS then incoming = nil return end
                items[key] = job.base.items[key]
            end
        end
        C_Timer.After(0, Copy)
    end
    Copy()
end

local function Page(job, last, tail, patch)
    if job.next > 1 and patch ~= job.patch then return end
    if patch then
        local revision, rest = tail:match("^(%d+:%d+)|(.*)$")
        if not job.base or not revision or revision ~= addon.AuctionBuckets.Revision(job.base) then return end
        tail = rest
    end
    local index, body = tail:match("^(%d+)|(.*)$")
    if not index or job.next > MAX_PAGES or not Active(job.state) then return end
    index = tonumber(index)
    if index ~= job.next then return false,"gap",index end
    job.patch, job.removed = patch, job.removed or 0
    local pos, page, count, removed = 1, {}, job.count, job.removed
    while pos <= #body do
        local key, value, after = Decode(body, pos, patch)
        if not key or page[key] ~= nil or job.items[key] ~= nil then return end
        if value == false then
            if not job.base.items[key] then return end
            removed = removed+1
        end
        count = count+1
        if count-removed > MAX_ITEMS then return end
        page[key], pos = value, after
    end
    for key,value in pairs(page) do job.items[key] = value end
    job.next, job.seen, job.count, job.removed = job.next+1, GetServerTime(), count, removed
    job.waitingPage, job.requests = nil, nil
    if last then
        addon.AuctionJournal.Checkpoint(nil)
        job.finished = true
        Publish(job)
    else
        addon.AuctionJournal.Checkpoint({channel=job.state.channel, sender=job.sender, header=job.header,
            revision=job.revision, at=job.at, items=job.items, count=count, removed=removed, next=job.next,
            patch=patch, root=job.root, base=job.base and addon.AuctionBuckets.Revision(job.base), baseSource=job.base and job.base.source})
    end
    return true
end

local function Receive(prefix, message, channel, sender)
    if Read(prefix) ~= PREFIX or type(Read(message)) ~= "string" or #message > 240
        or type(Read(sender)) ~= "string" or sender == "" or not Read(channel) then return end
    local state = channels[channel]
    if not state or not Active(state) then return end
    local now = GetServerTime()
    if state.second ~= now then state.second, state.packets = now, 0 end
    state.packets = state.packets + 1
    if state.packets > 64 then return end
    if message:match("^[NY]|") then
        local known = addon.AuctionNetwork.Active(state,sender)
        addon.AuctionNetwork.Discover(state,sender,message,now)
        -- On login the first poll often precedes the original sender's
        -- beacon. Resume as soon as both clients have exchanged beacons.
        if not known and not incoming and addon.AuctionNetwork.Active(state,sender) then
            local saved = Pending()
            if saved and saved.sender == sender and saved.channel == channel then
                C_Timer.After(.5,function()
                    if not incoming and not state.stream and Active(state) then
                        Resume(state)
                        addon.AuctionDownload.Restore()
                    end
                end)
            end
        end
        return
    end
    if not addon.AuctionNetwork.Active(state,sender) then return end
    if message:match("^[HABJKIVv]|") then
        return addon.AuctionJournal.Message(state, sender, message, now)
    end
    local op, scope, stamp, token, tail = message:match("^([QORDEPUZLCSTXFMWG])|([%w%-]+)|(%d+)|(%d+)|(.*)$")
    if scope ~= state.scope or #token > 6 or #stamp > 12 then return end
    local at = tonumber(stamp)
    if at > now then return end
    if op == "C" or op == "S" or op == "T" or op == "X" then
        if now-at <= 5 and #token == 6 and tail == "" then Coordinate(state,op,sender,tonumber(token),now) end
        return
    end
    if op == "Q" then
        if tail == "" then Offer(state, at) end
        return
    end
    if now-at >= TTL or #token ~= 6 then return end
    local header = "|" .. scope .. "|" .. stamp .. "|" .. token .. "|"
    if op == "O" then Accept(state, sender, header, at, stamp..":"..token,tail)
    elseif op == "F" or op == "M" or op == "W" or op == "G" then
        addon.AuctionBuckets.Message(state,sender,op,header,tail,incoming,Compared)
    elseif op == "L" and tail:match("^%d%d?%d?%d?$") then Replay(state,header,tonumber(tail),now)
    elseif op == "R" and tail == "" then Request(state,header,nil,now)
    elseif op == "P" and #tail <= 20 and tail:match("^%d+:%d+$") then Request(state,header,tail,now)
    elseif (op == "D" or op == "E" or op == "U" or op == "Z") and incoming and incoming.state == state
        and incoming.header == header and incoming.requested and incoming.sender == sender then
        if incoming.finished then return end
        local ok,reason,index = Page(incoming, op == "E" or op == "Z", tail, op == "U" or op == "Z")
        if reason == "gap" then
            -- Never mark a future page as received. Its replay must be
            -- accepted after the missing sequence arrives.
            if index > incoming.next and index <= MAX_PAGES then RetryPage(incoming) end
        elseif not ok then
            incoming = nil
            addon.AuctionNetwork.Invalid(sender)
        elseif incoming then
            addon.AuctionDownload.Page(incoming,#message)
        end
    end
end

local function Poll(state)
    if channels[state.channel] ~= state then return end
    if state.base and GetServerTime()-state.base.at >= TTL then state.base = nil end
    if state.replay and GetServerTime()-state.replay.at >= TTL then state.replay = nil end
    if Active(state) then
        addon.AuctionNetwork.Beacon(state,true)
        addon.AuctionJournal.CheckSample(state)
    end
    if Active(state) and not incoming and not state.stream then
        Resume(state)
        addon.AuctionDownload.Restore()
        if Send(state, "Q|" .. state.scope .. "|" .. Latest() .. "|0|") then
            state.lastPoll = GetServerTime()
            addon.AuctionJournal.Poll(state)
        end
    end
    local delay = POLL + math.random()*2 - 1
    state.pollAt = GetServerTime() + math.ceil(delay)
    C_Timer.After(delay, function() Poll(state) end)
end

local function Join()
    local scope = registered and Market.Sharing()
    for _, channel in ipairs({"GUILD","PARTY","RAID"}) do
        if not scope or not Joined(channel) then channels[channel] = nil
        elseif not channels[channel] then
            local state = {channel=channel, scope=scope, nextOffer=0, nextStream=0}
            channels[channel] = state
            C_Timer.After(3 + math.random()*5, function()
                if channels[channel] ~= state then return end
                Poll(state)
                -- An arriving member can have the group's newest saved scan.
                Offer(state, 0)
            end)
        end
    end
end

function Peers.Status()
    if not registered then return "Auction sharing unavailable" end
    if not Market.Sharing() then return end
    if incoming then
        if incoming.finished then return "Verifying peer prices · " .. incoming.count .. " entries" end
        if incoming.waitingPage then return "Requesting missing page " .. incoming.waitingPage end
        if incoming.patch then return "Receiving peer patch · " .. incoming.count .. " changes" end
        if not incoming.progress then return "Waiting for peer prices" end
        return ("Receiving peer prices · %d/%d entries (%d%%)"):format(incoming.count, incoming.total,
            math.floor(100*incoming.count/incoming.total))
    end
    for _, state in pairs(channels) do
        if state.stream and state.stream.replaying then return "Resuming peer scan" end
        if state.stream then return (state.stream.patch and "Sharing patch · " or "Sharing prices · ")
            .. (state.stream.sent or 0) .. " entries" end
    end
    local saved = Pending()
    if saved then return "Peer download paused · " .. saved.count .. " entries saved" end
    if next(channels) then
        local data = Market:SavedHouse(Market:PlayerHouse())
        if data and data.shared and lastTransfer then return lastTransfer end
        return "Checking peers every minute"
    end
end

function Peers.Report()
    local issue = Market.NetworkIssue()
    if issue then return issue end
    if not registered then return "Auction Network unavailable · Addon messaging unavailable" end
    if not next(channels) then return "Auction Network on · No guild or home group channel" end
    if chat.InChatMessagingLockdown and Read(chat.InChatMessagingLockdown()) ~= false then
        return "Auction Network paused · WoW chat restrictions"
    end
    local lines = {Peers.Status(), addon.AuctionJournal.Status(), addon.AuctionNetwork.Report()}
    local download = Peers.Download()
    if download then lines[#lines+1] = addon.AuctionDownload.Report(download) end
    if running then lines[#lines+1] = "Coordinating · Scanning locally"
    elseif bid then lines[#lines+1] = "Coordinating · Choosing scanner" end
    for name, state in pairs(channels) do
        local other = state.scanner
        if not running and other and other.expires > GetServerTime() then
            lines[#lines+1] = name .. (other.ready and " · Peer prices announced" or " · Peer scanning")
        end
        local poll = state.lastPoll and (GetServerTime()-state.lastPoll .. "s ago") or "pending"
        local status = "Last poll " .. poll
        if incoming or state.stream then
            local beacon = state.hello and (GetServerTime()-state.hello .. "s ago") or "pending"
            status = "Last beacon " .. beacon .. " · New requests paused during transfer"
        end
        lines[#lines+1] = name .. " · " .. status .. " · Last sent · " .. (state.lastSent or "No completed uploads")
        if state.stream and state.stream.repaired then
            lines[#lines+1] = name .. " · Replayed " .. state.stream.repaired .. " missing pages"
        end
        if state.budgetWaits or state.sendFailures then
            lines[#lines+1] = ("%s · Upload budget waits %d · Failed sends %d"):format(name,
                state.budgetWaits or 0, state.sendFailures or 0)
        end
    end
    return table.concat(lines, "\n")
end

function Peers.Forget(name)
    if incoming and incoming.sender == name then incoming = nil end
    for _,state in pairs(channels) do
        if state.contacts then state.contacts[name] = nil end
        if state.scanner and state.scanner.sender == name then state.scanner = nil end
        if state.bidder == name then state.bidUntil = nil end
    end
    addon.AuctionJournal.Forget(name)
end

function Peers.Reset()
    Peers.CancelBid()
    if not Market.Sharing() then running = nil end
    channels, incoming, lastTransfer = {}, nil, nil
    addon.AuctionJournal.Reset()
    Join()
end

function Peers.Init()
    channels = {}
    chat = _G.C_ChatInfo
    if not (chat and chat.RegisterAddonMessagePrefix and chat.SendAddonMessage and C_Timer and C_Timer.After) then return end
    if addon.GuildTransport then budget = addon.GuildTransport.New(nil, GetTime) end
    local ok, code = pcall(chat.RegisterAddonMessagePrefix, PREFIX)
    registered = ok and (Read(code) == true or Read(code) == 0 or Read(code) == 1)
    if not registered then return end
    local frame = CreateFrame("Frame")
    for _, name in ipairs({"CHAT_MSG_ADDON","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","PLAYER_GUILD_UPDATE"}) do
        frame:RegisterEvent(name)
    end
    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then Receive(...) else Join() end
    end)
end
