-- Guild / home-group auction exchange. Q asks for a newer scan, O offers
-- one and R selects an offer. A single paced stream serves all listeners.
local _, addon = ...
local Peers, Market = {}, addon.AuctionMarket
addon.AuctionPeers = Peers
local PREFIX = "QLMarket1"
local MAX_PAGES, MAX_ITEMS, TTL = 1800, 20000, 86400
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
    if queue and not queue.Allow(#body) then return false end
    local ok, result = pcall(chat.SendAddonMessage, PREFIX, body, state.channel)
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    if ok and (Read(result) == true or Read(result) == success) then
        if queue then queue.sent = queue.sent + #body end
        return true
    end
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

local function Decode(body, pos)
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
    if head%4 >= 2 then delta, pos = Unpack(body, pos) end
    if not delta then return end
    if head%8 >= 4 then count, pos = Unpack(body, pos) end
    if not ValidPrice(low, low+delta, count) then return end
    return key, table.concat({low,low+delta,count}, ","), pos
end

-- Never forward a peer snapshot. Look up only first-hand, current listings
-- in the active provider. The auction house name never comes from the wire.
local function Stream(state, offer)
    local house = Market:PlayerHouse()
    local data = Market.LocalHouse(house)
    if not data or not data.items or Market.Stamp(data) ~= offer.at then return end
    local seq, key, sent, retry = 1, nil, 0, 0
    local packet, last
    local function Pump()
        if not Active(state) or state.stream ~= offer then return end
        if Market.Stamp(Market.LocalHouse(house)) ~= offer.at or seq > MAX_PAGES
            or (key and not data.items[key]) then
            state.stream = nil
            return
        end
        if not packet then
            local body = ""
            for _ = 1, 80 do
                local id = next(data.items, key)
                if not id then last = true break end
                if ValidKey(tostring(id)) then
                    local row = Market.LocalPrice(id, house)
                    if row and row[1] == offer.at and ValidPrice(row[2],row[3],row[4]) then
                        local entry = Encode(id, row)
                        if #body + #entry > 185 then break end
                        body, sent = body .. entry, sent + 1
                    end
                end
                key = id
            end
            if sent > MAX_ITEMS then state.stream = nil return end
            if body == "" and not last then C_Timer.After(.05, Pump) return end
            packet = (last and "E" or "D") .. offer.header .. seq .. "|" .. body
        end
        offer.sent = sent
        if Send(state, packet) then
            if last then state.stream = nil return end
            seq, packet, retry = seq + 1, nil, 0
            C_Timer.After(.6, Pump)
        elseif retry < 6 then
            retry = retry + 1
            C_Timer.After(.8 + math.random(), Pump)
        else state.stream = nil end
    end
    state.stream, state.nextStream = offer, GetServerTime() + 900
    C_Timer.After(.5, Pump)
end

local function Offer(state, since)
    if state.stream or not Active(state) then return end
    local now = GetServerTime()
    if now < state.nextStream then return end
    local at = Market.Stamp(Market.LocalHouse(Market:PlayerHouse()))
    if now < state.nextOffer and state.offer and state.offer.at >= at then return end
    if at <= since or at > now or now - at >= TTL or (state.pending and state.pending >= at) then return end
    state.pending = at
    C_Timer.After(1 + math.random()*3, function()
        if state.pending ~= at or not Active(state) then return end
        state.pending = nil
        local header = "|" .. state.scope .. "|" .. at .. "|" .. math.random(100000,999999) .. "|"
        state.nextOffer = GetServerTime() + 30
        state.offer = {header=header, at=at, expires=GetServerTime()+15}
        Send(state, "O" .. header)
    end)
end

function Peers.Offer()
    for _, state in pairs(channels) do Offer(state, 0) end
end

local function Accept(state, sender, header, at)
    if state.pending and state.pending <= at then state.pending = nil end
    if at <= Latest() or (incoming and incoming.at >= at) then return end
    local job = {state=state, sender=sender, header=header, at=at, next=1, items={}, count=0, seen=GetServerTime()}
    incoming = job
    local function Expire()
        if incoming ~= job then return end
        if GetServerTime() - job.seen >= 20 or not Active(state) then incoming = nil
        else C_Timer.After(20, Expire) end
    end
    C_Timer.After(20, Expire)
    -- Suppress duplicate requests and allow newer offers to arrive first.
    C_Timer.After(1 + math.random()*2, function()
        if incoming == job and not job.requested and at > Latest() then
            job.requested = Send(state, "R" .. header)
        end
    end)
end

local function Page(job, last, tail)
    local index, body = tail:match("^(%d+)|(.*)$")
    if tonumber(index) ~= job.next or job.next > MAX_PAGES or not Active(job.state) then return end
    local pos = 1
    while pos <= #body do
        local key, value, after = Decode(body, pos)
        if not key or job.items[key] then return end
        job.count = job.count + 1
        if job.count > MAX_ITEMS then return end
        job.items[key], pos = value, after
    end
    job.next, job.seen = job.next + 1, GetServerTime()
    if last then
        if job.count > 0 then Market.Receive(job.at, job.items) end
        incoming = nil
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
    local op, scope, stamp, token, tail = message:match("^([QORDE])|([%w%-]+)|(%d+)|(%d+)|(.*)$")
    if scope ~= state.scope or #token > 6 then return end
    local at = tonumber(stamp)
    if at > now then return end
    if op == "Q" then
        if tail == "" then Offer(state, at) end
        return
    end
    if now-at >= TTL then return end
    local header = "|" .. scope .. "|" .. stamp .. "|" .. token .. "|"
    if op == "O" and tail == "" then Accept(state, sender, header, at)
    elseif op == "R" and tail == "" then
        if incoming and incoming.state == state and incoming.header == header then incoming.requested = true end
        local offer = state.offer
        if offer and offer.header == header and now <= offer.expires and now >= state.nextStream and not state.stream then
            Stream(state, offer)
        end
    elseif (op == "D" or op == "E") and incoming and incoming.state == state and incoming.header == header
        and incoming.requested and incoming.sender == sender then
        if not Page(incoming, op == "E", tail) then incoming = nil end
    end
end

local function Join()
    local scope = registered and Market.Sharing()
    for _, channel in ipairs({"GUILD","PARTY","RAID"}) do
        if not scope or not Joined(channel) then channels[channel] = nil
        elseif not channels[channel] then
            local state = {channel=channel, scope=scope, nextOffer=0, nextStream=0}
            channels[channel] = state
            C_Timer.After(3 + math.random()*5, function()
                if not Active(state) then return end
                local at = Latest()
                if GetServerTime() - at >= 900 then Send(state, "Q|" .. scope .. "|" .. at .. "|0|") end
                -- An arriving member can have the group's newest saved scan.
                Offer(state, 0)
            end)
        end
    end
end

function Peers.Status()
    if not registered then return "Auction sharing unavailable" end
    if incoming then return "Receiving peer prices · " .. incoming.count .. " entries" end
    for _, state in pairs(channels) do
        if state.stream then return "Sharing prices · " .. (state.stream.sent or 0) .. " entries" end
    end
end

function Peers.Reset()
    channels, incoming = {}, nil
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
