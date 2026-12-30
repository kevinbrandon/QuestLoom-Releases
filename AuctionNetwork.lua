-- Local consent, discovery and reputation. Only first-hand scan metadata
-- travels in a beacon. Names always come from the game's sender field.
local _, addon = ...
local Network, Market, Wire = {}, addon.AuctionMarket, addon.AuctionPeers
addon.AuctionNetwork = Network
local DAY, LIMIT, ACTIVE = 86400, 256, 16
local markets, session

function Network.Init(account)
    if not account.auctionNetwork then
        -- Old snapshots predate explicit consent and scoped provenance.
        account.auctionJournal = {}
        account.auctionNetwork = {}
    end
    markets = account.auctionNetwork
    session = math.random(10000000,99999999)
    for _, peers in pairs(markets) do
        for name,p in pairs(peers) do
            if not p.revoked and GetServerTime()-p.seen >= 30*DAY then peers[name] = nil end
        end
    end
end

local function Directory()
    local scope = Market.Sharing()
    if not scope then return end
    markets[scope] = markets[scope] or {}
    return markets[scope]
end

function Network.Peer(name)
    local peers = Directory()
    local p = peers and peers[name]
    if not p then return end
    local days = math.floor((GetServerTime()-p.updated)/DAY)
    if days > 0 then
        local step = math.min(math.abs(p.score-50),days)
        p.score = p.score + (p.score < 50 and step or -step)
        p.updated = p.updated + days*DAY
    end
    return p
end

function Network.Allowed(name)
    local p = Network.Peer(name)
    return p and not p.revoked and (p.blocked or 0) <= GetServerTime()
end

function Network.Trusted(name)
    local p = Network.Peer(name)
    return p and p.score >= 55 and p.confirmed and GetServerTime()-p.confirmed < 30*DAY
        and Network.Allowed(name) and (p.linked or 0) <= GetServerTime()
end

local function Adjust(p, delta)
    p.score = math.max(0,math.min(100,p.score+delta))
    p.updated = GetServerTime()
end

-- One reward per scan window. A large catalog or repeated graph reads
-- must not manufacture a high reputation. Peer votes alone cannot establish it.
function Network.Reward(name, at, own)
    local p = Network.Peer(name)
    if not p then return end
    local field = own and "confirmed" or "consistent"
    if at <= (p[field] or 0)+899 then return end
    p[field] = at
    if own or p.score < 54 or p.confirmed then Adjust(p,own and 5 or 1) end
end

function Network.Outlier(name, key, at, identical)
    local p = Network.Peer(name)
    if not p then return end
    local now = GetServerTime()
    if identical and p.matchKey ~= key then
        if now-(p.matchTime or 0) < DAY and p.partner == identical then p.linked = now+DAY end
        p.matchKey,p.matchTime,p.partner = key,now,identical
    end
    if p.badKey == key and at <= p.badAt then return end
    if p.badAt and math.abs(at-p.badAt) < DAY and now >= (p.penaltyUntil or 0) then
        Adjust(p,-10)
        p.penaltyUntil = now+900
    end
    p.badKey,p.badAt = key,at
end

function Network.Invalid(name)
    local p = Network.Peer(name)
    if not p or not Network.Allowed(name) then return end
    local now = GetServerTime()
    Adjust(p,-25)
    if now >= (p.reset or 0) then p.reset,p.strikes = now+600,0 end
    p.strikes = p.strikes+1
    if p.strikes >= 3 then
        p.blocked = now+1800
        Wire.Forget(name)
    end
    Market.Changed()
end

function Network.Active(state,name)
    return state.contacts and (state.contacts[name] or 0) > GetServerTime() and Network.Allowed(name)
end

local function Mask()
    local today,mask = math.floor(GetServerTime()/DAY),0
    for day in pairs(Market.NativeDays()) do
        local age = today-day
        if age >= 1 and age < 30 then mask = mask+2^(age-1) end
    end
    return mask
end

function Network.Beacon(state, force)
    local now = GetServerTime()
    if not force and state.hello and now-state.hello < 5 then return end
    state.hello = now
    local at = Market.Native() and Market.Stamp(Market.LocalHouse(Market:PlayerHouse())) or 0
    if not Wire.Send(state,table.concat({"N",state.scope,now,session,at,Mask(),Market.Relay() and 1 or 0},"|")) then state.hello = nil end
end

function Network.Discover(state,name,message,now)
    local op,scope,time,id,at,mask,relay = message:match("^([NY])|([%w%-]+)|(%d+)|(%d+)|(%d+)|(%d+)|?([01]?)$")
    if scope ~= state.scope or #id ~= 8 or tonumber(id) == session or math.abs(now-tonumber(time)) > 10 then return end
    at,mask = tonumber(at),tonumber(mask)
    if at > now or mask >= 2^29 or #name > 100 then return end
    local peers,p = Directory(),Network.Peer(name)
    if op == "Y" then
        if p and not p.revoked and p.session == id then
            peers[name] = nil
            Wire.Forget(name)
            Market.Changed()
        end
        return
    end
    if not p then
        local count,cold = 0,nil
        for candidate,item in pairs(peers) do
            count = count+1
            if not item.revoked and now-item.seen >= 135 and (item.blocked or 0) <= now
                and (not cold or item.seen < peers[cold].seen) then cold = candidate end
        end
        if count >= LIMIT then
            if not cold then return end
            peers[cold] = nil
            Wire.Forget(cold)
        end
        p = {score=50,updated=now}
        peers[name] = p
    elseif not Network.Allowed(name) then return end
    local new = not Network.Active(state,name) or p.session ~= id
    p.seen,p.at,p.mask,p.session,p.relay = now,at,mask,id,relay == "1"
    local active,n = {},0
    for _,channel in pairs(Wire.Channels()) do
        for candidate,untilTime in pairs(channel.contacts or {}) do
            if untilTime <= now then channel.contacts[candidate] = nil
            elseif not active[candidate] then active[candidate],n = true,n+1 end
        end
    end
    if n >= ACTIVE and not active[name] then return end
    state.contacts = state.contacts or {}
    state.contacts[name] = now+135
    if new and now >= (state.reply or 0) and n < ACTIVE then
        state.reply = now+2
        Network.Beacon(state,true)
    end
end

-- Prefer a working source and a resumable cursor. Rank other offers by
-- local reputation, coverage of missing dates, freshness and stable identity.
function Network.Better(name,at,resume,other,mask)
    if not other then return true end
    local function Rank(source,continuing)
        local p = Network.Peer(source)
        if not p then return -1 end
        local coverage = 0
        if mask then
            for i=0,28 do
                if math.floor(mask/2^i)%2 == 1 and math.floor(p.mask/2^i)%2 == 1 then coverage = coverage+1 end
            end
        end
        return ((p.retry or 0) > GetServerTime() and -10000 or 0) + (continuing and 5000 or 0)
            + p.score*32 + coverage
    end
    local old = other.sender or other.source
    local a,b = Rank(name,resume),Rank(old,other.resume)
    if a ~= b then return a > b end
    if at ~= other.at then return at > other.at end
    return name < old
end

function Network.Timeout(name)
    local p = Network.Peer(name)
    if p then p.retry = GetServerTime()+120 end
end

function Network.Origin(id)
    for name,p in pairs(Directory() or {}) do
        if p.session == id then return name end
    end
end

function Network.Leave()
    for _,state in pairs(Wire.Channels()) do
        Wire.Send(state,table.concat({"Y",state.scope,GetServerTime(),session,0,0},"|"))
    end
    for scope in pairs(markets) do markets[scope] = nil end
    addon.AuctionJournal.Clear()
end

function Network.Report(detail)
    local peers = Directory()
    if not peers then return Market.NetworkIssue() end
    local total,active,lines = 0,0,{}
    for name in pairs(peers) do
        local p = Network.Peer(name)
        total = total+1
        for _,state in pairs(Wire.Channels()) do
            if Network.Active(state,name) then active = active+1 break end
        end
        if detail then
            local status = p.revoked and "revoked" or not Network.Allowed(name) and "blocked"
                or Network.Trusted(name) and "established" or "unverified"
            lines[#lines+1] = name.." · "..p.score.." · "..status
        end
    end
    table.sort(lines)
    table.insert(lines,1,"Auction Network · "..active.." active · "..total.." remembered")
    return table.concat(lines,"\n")
end

function Network.Command(command)
    local action,target = command:match("^peers%s+(%a+)%s+(.-)%s*$")
    if action == "revoke" or action == "restore" then
        for name,p in pairs(Directory() or {}) do
            if name:lower() == target then
                if action == "revoke" then
                    p.revoked = true
                    Wire.Forget(name)
                elseif p.revoked then
                    Directory()[name] = nil
                else return print("QuestLoom · Peer is already eligible")
                end
                Market.Changed()
                return print("QuestLoom · "..name..(p.revoked and action == "revoke" and " revoked" or " eligible for rediscovery"))
            end
        end
        return print("QuestLoom · Unknown auction peer")
    end
    addon.ShowCopyableReport("QuestLoom · Local auction trust", Network.Report(true).."\n/ql peers revoke Name-Realm\n/ql peers restore Name-Realm")
end
