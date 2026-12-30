local _,addon = ...
local X,W,T,C = {},addon.GuildWire,addon.GuildTransport,addon.GuildConsent
addon.GuildExchange = X
local Count = addon.GuildCache.Count
local function Token(r) return W.Hash(W.Header(r)) end
local function Hex(s) return type(s) == "string" and #s == 8 and s:match("^%x+$") end
local function Floor(f)
    return table.concat({f.publisher,f.generation,W.Encode(f.origin),W.Encode(f.subject),f.section,f.epoch},",")
end
local function ReadFloor(s)
    local fields = W.Split(s,",")
    assert(#fields == 6 and #fields[1] == 16 and fields[1]:match("^%x+$") and W.sections[fields[5]])
    return { publisher=fields[1],generation=W.Number(fields[2],4294967295,1),origin=W.Decode(fields[3]),
        subject=W.Decode(fields[4]),section=fields[5],epoch=W.Number(fields[6],4294967295,1) }
end
X.Floor,X.ReadFloor = Floor,ReadFloor

function X.New(api)
    local now,clock,settings,scope,origin = api.now,api.clock,api.settings,api.scope,api.origin
    C.Init(settings,now())
    if api.account then C.Bind(settings,api.account,scope,origin,now()) end
    local cache = api.cache
    cache.Scope(scope,settings)
    local queue = T.New(api.send,clock,api.jitter)
    local peers,members,inventory,waiting,pending,retired = {},{},{},{},{},{}
    local nonce,lastHello,revision = T.Random(),nil,0
    local self = { queue=queue,cache=cache,settings=settings,peers=peers,origin=origin,scope=scope,now=now,clock=clock }
    local function Valid(id)
        return not settings.paused and not queue.blocked and members[origin] and members[origin].current
            and members[id] and members[id].online ~= false and not members[id].ambiguous and not settings.ignore[id]
    end
    local function Tell(id,body,priority,guard,delay,done)
        local peer = peers[id]
        if not peer or not Valid(id) then return end
        local wire = nonce.."|"..peer.nonce.."|"..body
        return queue.Queue(priority,id,wire,function()
            return Valid(id) and peer == peers[id] and (not guard or guard())
        end,delay,done)
    end
    self.Tell,self.Valid = Tell,Valid

    -- Older clients advertise OT in that order. TO carries the same two
    -- flags plus supplies support when there is no spare byte for B.
    local function SupportsSupplies(caps)
        return caps:find("B",1,true) or caps:find("TO",1,true)
    end
    local function Allowed(r,id)
        if not r or not Valid(id) or not members[r.subject] or not members[r.origin] or r.expiresAt <= now() then return end
        local peer = peers[id]
        if not peer or not peer.started or r.dictionary ~= "ids" and peer.dictionary ~= r.dictionary then return end
        if r.section == "supplies" and not SupportsSupplies(peer.caps) then return end
        if r.section == "outfit" and not peer.caps:find("O",1,true) then return end
        if r.section == "training" and not peer.caps:find("T",1,true) then return end
        if r.section == "progress" and not peer.caps:find("G",1,true) then return end
        if r.origin == origin then
            return inventory[W.Key(r)] == r and C.Audience(settings,r.subject,r.section) == r.audience
                and settings.grants[r.subject][r.section].epoch == r.epoch
        end
        return self.relay and self.relay.Allowed(r,id)
    end
    local function Advertise(id,r,sequence)
        if not Allowed(r,id) then return end
        local peer,header = peers[id],W.Header(r)
        local token = W.Hash(header)
        local priority = sequence and 24 or 3+W.sections[r.section].priority
        local function Guard() return Allowed(r,id) end
        if peer.offers[token] and W.Header(peer.offers[token]) ~= header then return end
        peer.offers[token] = r
        -- Split long name fallbacks and signed headers without exceeding 255 bytes.
        for i=1,#header,175 do
            local part = header:sub(i,i+174)
            Tell(id,table.concat({"M",token,sequence or 0,i,#header,part},"|"),priority,Guard)
        end
        return token
    end
    self.Advertise = Advertise
    local function Withdraw(id,f)
        if f.section == "supplies" and not SupportsSupplies(peers[id].caps) then return end
        if f.section == "outfit" and not peers[id].caps:find("O",1,true) then return end
        if f.section == "training" and not peers[id].caps:find("T",1,true) then return end
        if f.section == "progress" and not peers[id].caps:find("G",1,true) then return end
        if f.origin == origin and f.untilAt > now() then Tell(id,"W|"..Floor(f)..(f.relay and "|1" or ""),0) end
    end
    local function Summary(tokens)
        local list = {}
        for token in pairs(tokens) do list[#list+1]=token end
        table.sort(list)
        return #list.."|"..W.Hash(table.concat(list))
    end
    local function Baseline(id)
        for _,f in pairs(settings.revoked) do Withdraw(id,f) end
        peers[id].stream={version=inventory,tokens={}}
    end
    local function Stream(id,peer)
        local job=peer.stream
        for _=1,12 do
            if queue.depth>=24 then return end
            local key,r=next(job.version,job.key)
            job.key=key
            if not key then
                peer.stream=nil
                Tell(id,"E|"..Summary(job.tokens),22,function() return job.version==inventory end)
                return
            end
            local token=Advertise(id,r)
            if token then job.tokens[token]=true end
        end
    end
    function self.Publish(scans)
        local previous = inventory
        inventory = C.Inventory(scope,settings,origin,members,scans,now())
        self.inventory = inventory
        for key,r in pairs(inventory) do
            local old = previous[key]
            if old and Token(old) == Token(r) then inventory[key] = old
            else
                for id in pairs(peers) do Advertise(id,r) end
            end
        end
        for key,old in pairs(previous) do
            if inventory[key] ~= old then
                for id,peer in pairs(peers) do
                    peer.offers[Token(old)] = nil
                    Tell(id,"I|"..Token(old),1)
                end
            end
        end
        for key,f in pairs(settings.revoked) do
            if f.untilAt <= now() then settings.revoked[key] = nil
            elseif not f.sent then
                for id in pairs(peers) do Withdraw(id,f) end
                f.sent = true
            end
        end
    end
    local function Cancel(id)
        local peer = peers[id]
        if peer then retired[id] = peer.nonce end
        peers[id] = nil
        for k,v in pairs(pending) do if v.peer == id then pending[k] = nil end end
        for k,v in pairs(waiting) do if v.peer == id then waiting[k] = nil end end
    end
    function self.Roster(map,complete)
        members,self.members,self.complete = map,map,complete
        cache.Roster(map,complete)
        for id in pairs(peers) do if not Valid(id) then Cancel(id) end end
    end
    function self.Reset()
        if addon.ProfilerRequests then addon.ProfilerRequests.Clear(self) end
        nonce,lastHello = T.Random(),nil
        queue.Reset()
        for id in pairs(peers) do Cancel(id) end
        retired = {}
        if self.relay then self.relay.Reset() end
    end
    local function Capabilities()
        -- Keep the six-byte hello limit. Relay peers read F/U/V individually.
        local caps = (self.relay and self.relay.Capabilities() or "0"):sub(2).."OT"
        -- A leading P also supports auction diagnostics. Older profiler
        -- clients append P after OT/TO and check only for its presence.
        if addon.ProfilerRequests then
            if addon.AuctionScan and addon.AuctionScan.Report then caps = "P"..caps
            else caps = caps.."P" end
        end
        if #caps < 6 then caps = caps.."G" end
        if #caps < 6 then caps = caps.."B" else caps = caps:gsub("OT","TO") end
        return table.concat({ "2",nonce,W.dictionary,caps,settings.publisher,settings.generation },"|")
    end
    function self.Discover()
        if settings.paused or queue.blocked or not members[origin] then return end
        lastHello = clock()
        queue.Queue(2,nil,"H|"..Capabilities():match("^(.-)|%x+|%d+$"),function() return not settings.paused and members[origin] end,api.jitter())
    end
    function self.Leave()
        for id in pairs(peers) do Tell(id,"L",0) end
        queue.Pump()
        self.Reset()
    end
    local function Request(job)
        local id = job.peer
        if not Valid(id) or not cache.Eligible(job.record,id) then return end
        if job.seq>0 and not (self.relay and self.relay.Accept(id,job.record)) then return end
        local request = T.Random()
        job.request,job.at,job.parts,job.have,job.size = request,clock(),{},0,nil
        pending[request] = job
        Tell(id,"G|"..request.."|"..job.token,job.priority,function()
            return pending[request] == job and cache.Eligible(job.record,id) and
                (job.seq==0 or self.relay and self.relay.Accept(id,job.record))
        end,nil,function() job.at = clock() end)
    end
    local function Drain()
        local counts,total = {},0
        for _,p in pairs(pending) do counts[p.peer],total = (counts[p.peer] or 0)+1,total+1 end
        while total < 16 do
            local best,index
            for k,v in pairs(waiting) do
                if (counts[v.peer] or 0) < 2 and (not best or best.priority > v.priority) then best,index = v,k end
            end
            if not best then break end
            waiting[index] = nil
            Request(best)
            counts[best.peer],total = (counts[best.peer] or 0)+1,total+1
        end
        queue.peakParts = math.max(queue.peakParts,total)
    end
    local function Accept(id,r,seq)
        local peer = peers[id]
        if seq == 0 then
            assert(r.origin == id and r.publisher == peer.publisher and r.generation == peer.generation)
            if peer.seen and not peer.seen[Token(r)] then
                peer.seenCount=(peer.seenCount or 0)+1
                if peer.seenCount<=4096 then peer.seen[Token(r)]=true else peer.seen=nil end
            end
        else
            assert(self.relay and self.relay.Accept(id,r))
        end
        if not cache.Eligible(r,id) then return end
        local token = Token(r)
        for _,old in pairs(cache.index[r.subject] or {}) do
            if W.Key(old) == W.Key(r) and old.origin == r.origin and old.generation == r.generation then
                if not old.invalid and Token(old) == token and (seq > 0 or old.trust == "Direct") then
                    if seq > 0 then Tell(id,"A|"..token.."|"..seq,3) end
                    return
                end
                if old.revision > r.revision and old.trust == "Direct" then return end
            end
        end
        for _,job in pairs(pending) do if job.token == token then return end end
        if Count(waiting) < 4096 then
            waiting[token] = { peer=id,token=token,record=r,seq=seq,priority=seq > 0 and 23 or 2+W.sections[r.section].priority }
        end
    end
    local function Message(id,body)
        if body:sub(1,2) == "H|" or body:sub(1,2) == "K|" then
            local f = W.Split(body,"|")
            local hello = f[1] == "H"
            assert(f[2] == "2" and Hex(f[3]) and #f[4] <= 32 and #f[5] <= 6)
            assert(hello and #f == 5 or not hello and #f == 8 and f[8] == nonce)
            if retired[id] == f[3] then return end
            local peer = peers[id]
            if not peer or peer.nonce ~= f[3] then
                Cancel(id)
                peer = { nonce=f[3],dictionary=f[4],offers={},headers={} }
                peers[id] = peer
            end
            peer.at,peer.caps = clock(),f[5]
            if not peer.answered or hello and not peer.started then
                peer.answered = true
                queue.Queue(1,id,"K|"..Capabilities().."|"..peer.nonce,function() return peers[id] == peer and Valid(id) end,api.jitter())
            end
            if not hello then
                assert(#f[6] == 16 and f[6]:match("^%x+$"))
                local gen = W.Number(f[7],4294967295,1)
                if not peer.started then
                    peer.publisher,peer.generation,peer.seen = f[6],gen,{}
                    peer.started,peer.baseline = true,clock()+2
                else assert(peer.publisher == f[6] and peer.generation == gen) end
            end
            return
        end
        local peer = peers[id]
        assert(peer and body:sub(1,18) == peer.nonce.."|"..nonce.."|")
        local f = W.Split(body:sub(19),"|")
        local kind = f[1]
        if kind == "L" then Cancel(id)
        elseif kind == "E" and peer.seen then
            if f[2].."|"..f[3]==Summary(peer.seen) and members[origin] and self.complete then
                cache.Reconcile(id,peer.publisher,peer.generation,peer.seen)
                api.changed()
            end
            peer.seen=nil
        elseif kind == "W" then
            local floor = ReadFloor(f[2])
            assert(floor.publisher == peer.publisher and floor.generation == peer.generation)
            floor.relay = f[3]=="1" and W.sections[floor.section].low or nil
            cache.Withdraw(floor,id,false)
            api.changed()
        elseif kind == "I" then
            if waiting[f[2]] and waiting[f[2]].peer == id then waiting[f[2]] = nil end
            cache.Invalidate(id,f[2])
            for key,job in pairs(pending) do if job.peer == id and job.token == f[2] then pending[key] = nil end end
            api.changed()
        elseif kind == "M" then
            assert(Hex(f[2]) and #f == 6)
            local seq,pos,size = W.Number(f[3],4294967295),W.Number(f[4],480,1),W.Number(f[5],480,1)
            local header = peer.headers[f[2]]
            assert(header or Count(peer.headers)<8)
            header = header or {parts={},size=size,seq=seq,at=clock(),have=0}
            assert(header.size==size and header.seq==seq and (pos-1)%175==0 and pos<=size and #f[6]==math.min(175,size-pos+1))
            local i=(pos-1)/175+1
            if header.parts[i] then assert(header.parts[i]==f[6]) return end
            header.parts[i],header.have,header.at=f[6],header.have+#f[6],clock()
            if header.have == size then
                header.text=table.concat(header.parts)
                peer.headers[f[2]] = nil
                assert(W.Hash(header.text) == f[2])
                Accept(id,W.ReadHeader(header.text,now()),seq)
            else peer.headers[f[2]] = header end
        elseif kind == "G" then
            assert(Hex(f[2]) and Hex(f[3]))
            local r = peer.offers[f[3]]
            if not Allowed(r,id) or queue.depth > 1024 then return end
            for _,part in ipairs(T.Fragments(f[2],f[3],r)) do
                Tell(id,part,r.origin == origin and 3 or 23,function() return Allowed(r,id) end)
            end
        elseif kind == "D" then
            local job = pending[f[2]]
            assert(job and job.peer == id)
            local ok,value = pcall(T.Part,job,f,clock())
            if not ok then pending[f[2]] = nil error("fragment") end
            if value then
                pending[f[2]] = nil
                local r = job.record
                if job.seq>0 and not (self.relay and self.relay.Accept(id,r)) then return end
                r.payload = value
                if cache.Put(r,id) then
                    Tell(id,"A|"..job.token.."|"..job.seq,3)
                    api.changed()
                else queue.invalid = queue.invalid+1 end
            end
        elseif kind == "A" then
            if self.relay then self.relay.Ack(id,f[2],W.Number(f[3],4294967295)) end
        elseif kind == "P" and addon.ProfilerRequests and peer.started and Hex(f[2]) then
            addon.ProfilerRequests.Receive(self,id,f)
        elseif self.interactive and (kind == "Q" or kind == "R") then self.interactive(id,f)
        elseif self.relay then self.relay.Receive(id,f) end
    end

    function self.Receive(id,body,channel)
        if type(body) ~= "string" or #body > 255 or not Valid(id) or id == origin then return end
        if channel ~= (body:sub(1,2) == "H|" and "GUILD" or "WHISPER") then return end
        queue.received = queue.received+#body
        if not pcall(Message,id,body) then queue.invalid = queue.invalid+1 end
    end

    function self.Tick()
        local t = clock()
        if addon.ProfilerRequests then addon.ProfilerRequests.Tick(self) end
        if not lastHello or t-lastHello >= 55 then self.Discover() end
        for id,peer in pairs(peers) do
            if t-peer.at >= 120 or not Valid(id) then Cancel(id) retired[id] = nil
            else
                if peer.baseline and t >= peer.baseline then peer.baseline = nil Baseline(id) end
                if peer.stream then Stream(id,peer) end
                for key,v in pairs(peer.headers) do if t-v.at >= 15 then peer.headers[key] = nil end end
            end
        end
        local retries={}
        for request,p in pairs(pending) do
            if t-p.at >= 15 then
                pending[request] = nil
                if not p.retry then
                    p.retry,queue.retries = true,queue.retries+1
                    retries[#retries+1]=p
                else queue.invalid = queue.invalid+1 end
            end
        end
        for _,p in ipairs(retries) do Request(p) end
        Drain()
        cache.Maintain(5)
        if self.relay and t >= revision then self.relay.Tick() revision = t+5 end
        queue.Pump()
    end
    function self.Pending()
        local pendingStreams=0
        for _,peer in pairs(peers) do if peer.stream or peer.baseline then pendingStreams=pendingStreams+1 end end
        return Count(pending)+Count(waiting)+queue.depth+pendingStreams
    end
    return self
end

-- Live adapter. All event subscriptions are owned by GuildFinder.
local engine,cache,refresh,ticker,dirty,scans,retryAt,waitReason
local function Time() return addon.GuildProfile.ServerTime() end
function X.Current() return engine end
function X.WaitReason()
    if not Time() then return "WoW has not supplied server time yet." end
    return waitReason
end
function X.Stop()
    waitReason = nil
    if ticker then ticker:Cancel() ticker = nil end
    if engine then engine.Reset() end
    engine,dirty,scans,retryAt = nil,{ all=true },{},nil
end
function X.Init(callback)
    refresh = callback
    X.Stop()
end
function X.Mark(kind)
    if kind == "inventory" then
        local grants = engine and engine.settings.grants[engine.origin]
        if grants and grants.supplies then engine.bagsPending = true end
    elseif kind == "progress" and engine then
        -- Batch frequent loot and XP events without delaying withdrawals.
        engine.progressPending = true
    elseif dirty then dirty[kind] = true end
end
function X.Scan()
    local current = engine
    if not current or not Time() then return end
    local member = current.members[current.origin]
    if not member then return end
    if dirty.all or dirty.progress or dirty.professions then
        current.progressPending, current.nextProgress = nil, GetTime()+60
    end
    local ok,scan = pcall(addon.GuildCapture.Update,current.scope,member,current.settings,Time(),dirty)
    dirty = {}
    if ok and scan then scans[current.origin],current.scanError = scan,nil
    elseif not ok then current.scanError = true return end
    current.Publish(scans)
end
function X.Scans() return scans end

local function StoredClub(key)
    return key and tonumber(key:match("\031[^\031]*\031([1-9]%d*)$") or "")
end

function X.Scope(key,club)
    if not key then return end
    club = club or StoredClub(key)
    local name,home = key:match("^([^\031]+)\031([^\031]*)")
    local realm = home and home ~= "" and home or _G.GetRealmName and _G.GetRealmName()
    local project = _G.WOW_PROJECT_ID or "Forever"
    local guild = (name or key):lower()
    if issecretvalue and issecretvalue(realm) or type(realm) ~= "string" or realm == "" then
        -- Forever can return a complete club roster without either realm name.
        -- Reserve the empty realm field for a specific club, never a name alone.
        if not club then return end
        return table.concat({project,"","club"..club,guild},"\031")
    end
    return table.concat({project,realm:lower(),club and "club"..club or guild},"\031")
end

function X.Roster(key,members,complete)
    local now = Time()
    local settings = addon.GuildFinder.GuildSettings()
    local account = addon.CharacterStorage.Account()
    -- Keep the active cache and scans if the local realm name loads late.
    -- The finder key already includes the guild home realm and known club ID.
    local club = addon.GuildRoster.ClubID() or StoredClub(key)
    local sameClub = engine and club and engine.guildKey == key and engine.clubID == club
    local scope = sameClub and engine.scope or X.Scope(key,club)
    if engine and engine.scope ~= scope then X.Stop() end
    waitReason = not settings and "Guild settings are still loading." or
        not scope and "WoW has not supplied a realm name or guild club ID yet." or
        not account and "Local character storage is still loading." or nil
    if not now or waitReason then return end
    local map,origin = {},nil
    for _,m in pairs(members) do
        if m.identity and not m.ambiguous then
            map[m.identity] = m
            if m.current then origin = m.identity end
        end
    end
    if not origin then
        if engine then engine.Roster(map,false) end
        return
    end
    local fresh = not engine or engine.scope ~= scope or engine.origin ~= origin
    if fresh then
        X.Stop()
        cache = cache or addon.GuildCache.New(account,Time)
        engine = X.New({ scope=scope,origin=origin,cache=cache,account=account,settings=settings,clock=GetTime,now=Time,
            jitter=function() return math.random()*1.5 end,changed=refresh,send=function(body,id)
                if not engine or engine.scope ~= scope then return end
                local member = id and engine.members[id]
                if id and not member then return end
                return addon.GuildSync.Send(body,id and "WHISPER" or "GUILD",member and member.name)
            end })
        engine.guildKey,engine.clubID = key,club
        if addon.GuildRelay then addon.GuildRelay.Attach(engine,math.random) end
        if addon.GuildCompare then addon.GuildCompare.Attach(engine,refresh) end
    end
    engine.Roster(map,complete)
    scans = {}
    for _,entry in ipairs(addon.CharacterStorage.Characters()) do
        if map[entry.key] then scans[entry.key] = addon.GuildCapture.Saved(entry.record,now) end
    end
    if fresh then
        X.Scan()
        if C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(.3,function()
                if engine and Time() then engine.Tick() end
            end)
        end
    end
end

function X.Tick()
    local key,members = addon.GuildFinder.GuildRoster()
    -- A cached roster may have arrived before server time or account storage.
    if not engine and key and members and (not retryAt or GetTime() >= retryAt) then
        retryAt = GetTime()+5
        X.Roster(key,members,false)
    end
    if engine and engine.bagsPending and GetTime() >= (engine.nextBags or 0) then
        local scan, record, now = scans[engine.origin], addon.CharacterStorage.Current(), Time()
        engine.bagsPending, engine.nextBags = nil, GetTime()+10
        local member = engine.members[engine.origin]
        if member and scan and record and now and scan.scope == engine.scope
            and addon.GuildCapture.Supplies(scan,record,now,addon.GuildProfile.Identity(member).level,true) then
            engine.Publish(scans)
        end
    end
    if engine and engine.progressPending and GetTime() >= (engine.nextProgress or 0) then dirty.progress = true end
    if engine and next(dirty) then X.Scan() end
    if engine and not ticker then engine.Tick() end
end
function X.Receive(member,body,channel)
    if engine and member.identity and Time() then engine.Receive(member.identity,body,channel) end
end

function X.Snapshot(member)
    if not engine or not member or not member.identity or not Time() then return end
    local id,now = member.identity,Time()
    if member.alt or member.current then
        local scan = scans[id]
        if not scan or scan.scope ~= engine.scope or scan.dictionary ~= W.dictionary then return end
        local sections = {}
        for name,pages in pairs(scan.sections) do
            for i,page in pairs(pages) do
                local payload = W.Encode(page.raw)
                local r = {section=name,payload=payload,digest=W.Hash(payload),page=i,pages=page.pages,observedAt=page.at}
                if pcall(W.Validate,r) then
                    sections[name] = sections[name] or {}
                    sections[name][i] = r
                end
            end
        end
        return addon.GuildCapture.View(sections,{trust="Your scan"},now)
    end
    local sections,source = cache.Get(id)
    if not sections then return end
    local view = addon.GuildCapture.View(sections,source,now,engine.settings.days or 30)
    if not view.unverified and engine.members[source.origin] then
        view.ownerName = engine.members[source.origin].name
        view.online = engine.peers[source.origin] ~= nil
    end
    return view
end
