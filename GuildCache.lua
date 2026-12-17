local _, addon = ...
local Cache, W = {}, addon.GuildWire
addon.GuildCache = Cache
local DAY = W.day
local function Table(v) return type(v) == "table" and v or {} end
local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n+1 end
    return n
end
Cache.Count = Count

local function Deadline(r,prefs)
    local days = prefs.days == 7 and 7 or prefs.days == 90 and 90 or 30
    return math.min(r.expiresAt, r.observedAt+days*DAY, r.trust ~= "Direct" and r.issuedAt+7*DAY or math.huge)
end
local function Visible(r,prefs,now)
    return not r.invalid and not prefs.ignore[r.subject] and not prefs.ignore[r.origin] and not prefs.ignore[r.peer]
        and (r.trust == "Direct" or (prefs.accept and (r.trust == "Verified relay" or prefs.hints)))
        and Deadline(r,prefs) > now
end
local function Key(r)
    return (r.trust == "Hint" and "?" or "") .. W.Key(r)
end
Cache.Key = Key

function Cache.New(account, now, verifier)
    local root = Table(account.guildProfileCache)
    if root.version ~= 2 then root = { version=2 } end
    root.guilds = Table(root.guilds)
    account.guildProfileCache = root
    local self = { root=root, bytes=0, invalid=0, limit=5*1024*1024, maxSubjects=1000 }
    local scope, store, prefs, members, session, indexed, cursor

    local tokens = {}
    function self.Invalidate(origin,token)
        local r=tokens[token]
        if r and r.origin==origin then r.invalid=true end
    end
    local function Index(r,k)
        tokens[W.Hash(W.Header(r))]=r
        indexed[r.subject] = indexed[r.subject] or {}
        indexed[r.subject][k] = r
    end
    local function Remove(g,k)
        local r = g.records[k]
        if r then self.bytes = self.bytes-r.cost end
        g.records[k] = nil
        if g == store then
            r = r or session[k]
            session[k] = nil
            if r then tokens[W.Hash(W.Header(r))]=nil end
            if r and indexed[r.subject] then
                indexed[r.subject][k] = nil
                if not next(indexed[r.subject]) then indexed[r.subject] = nil end
            end
            if self.changed then self.changed(k) end
        end
    end

    function self.Trim()
        local victims = {}
        for _,g in pairs(root.guilds) do
            for k,r in pairs(g.records) do
                victims[#victims+1] = { guild=g, key=k, age=r.lastUsed or r.receivedAt,
                    rank=Deadline(r,g.settings) <= now() and 0 or W.sections[r.section].low and 2 or 1 }
            end
        end
        table.sort(victims,function(a,b)
            if a.rank == b.rank then return a.age < b.age end
            return a.rank < b.rank
        end)
        for _,v in ipairs(victims) do
            if v.rank > 0 and self.bytes <= self.limit then break end
            Remove(v.guild,v.key)
        end
    end

    local function Verify(r)
        return verifier and verifier.verify(scope,r.publisher,W.Canonical(scope,r),r.signature) == true
    end
    self.verify,self.verified = Verify,verifier ~= nil
    local function Reload(g,k,saved)
        local r = W.ReadHeader(W.Header(saved),now())
        r.payload,r.peer,r.trust,r.receivedAt = saved.payload,saved.peer,saved.trust,saved.receivedAt
        assert(type(r.peer) == "string" and #r.peer <= 96 and r.receivedAt > 0 and r.receivedAt <= now()+120)
        assert(r.audience ~= "S" and Key(r) == k and (r.trust == "Direct" and r.peer == r.origin
            or r.trust == "Verified relay" and (r.audience == "G" or r.audience == "U") and Verify(r)
            or r.trust == "Hint" and r.audience == "U"))
        W.Validate(r)
        r.invalid = saved.invalid == true or nil
        r.cost = 620 + #k + #W.Header(r) + #r.payload
        assert(Deadline(r,g.settings) > now())
        local floorKey=r.publisher..":"..r.subject..":"..r.section
        for _,prefix in ipairs({"","?"}) do
            local floor=g.floors[prefix..floorKey]
            if floor and (prefix=="" or r.trust=="Hint") and floor.origin==r.origin then
                assert(floor.generation==r.generation and floor.epoch<r.epoch)
            end
        end
        self.bytes = self.bytes+r.cost
        g.records[k] = r
    end
    for id,value in pairs(root.guilds) do
        scope = id
        local g = Table(value)
        root.guilds[id] = g
        g.records,g.floors,g.settings,g.links = Table(g.records),Table(g.floors),Table(g.settings),{}
        for k,f in pairs(g.floors) do
            if type(f) ~= "table" or type(f.untilAt) ~= "number" or f.untilAt <= now() or type(f.epoch) ~= "number"
                or type(f.origin) ~= "string" or type(f.generation) ~= "number" or type(f.subject) ~= "string"
                or type(f.publisher) ~= "string" or not W.sections[f.section] or type(k)~="string"
                or f.untilAt>now()+91*DAY+120 then g.floors[k] = nil end
        end
        for k,r in pairs(g.records) do
            if not pcall(Reload,g,k,r) then g.records[k] = nil self.invalid = self.invalid+1 end
        end
    end
    self.Trim()

    function self.Scope(id,settings)
        self.changed,tokens=nil,{}
        scope,session,indexed,cursor,members = id,{},{},nil,{}
        store = root.guilds[id] or { records={}, floors={}, links={} }
        root.guilds[id] = store
        prefs = settings
        prefs.ignore = Table(prefs.ignore)
        store.settings = { days=prefs.days }
        self.store,self.settings,self.index,self.scope = store,prefs,indexed,id
        for k,r in pairs(store.records) do
            if prefs.remember == false or Deadline(r,prefs) <= now() then Remove(store,k)
            else Index(r,k) end
        end
    end
    function self.Roster(map,complete)
        members = map
        if complete then
            local own={}
            for id,m in pairs(map) do if m.current or m.alt then own[id]=true end end
            if next(own) then
                store.localMembers=own
                for id,g in pairs(root.guilds) do
                    if g~=store and type(g.localMembers)=="table" then
                        for subject in pairs(own) do g.localMembers[subject]=nil end
                        if not next(g.localMembers) then
                            for k in pairs(g.records) do Remove(g,k) end
                            root.guilds[id]=nil
                        end
                    end
                end
            end
            for subject,set in pairs(indexed) do
                for k,r in pairs(set) do
                    if not map[subject] or not map[r.origin] or own[subject] then Remove(store,k) end
                end
            end
        end
    end
    function self.Reconcile(origin,publisher,generation,seen)
        for token,r in pairs(tokens) do
            if r.origin==origin and r.publisher==publisher and r.generation==generation
                and not seen[token] then Remove(store,Key(r)) end
        end
    end
    function self.Forget(subject,owner)
        for id,set in pairs(indexed) do
            for k,r in pairs(set) do
                if not subject or id == subject or (owner and r.publisher == owner) then Remove(store,k) end
            end
        end
        store.links = {}
    end
    function self.Maintain(limit)
        for _ = 1,limit do
            local id,set = next(indexed,cursor and indexed[cursor] and cursor or nil)
            cursor = id
            if not set then break end
            for k,r in pairs(set) do if Deadline(r,prefs) <= now() then Remove(store,k) end end
        end
    end
    function self.Withdraw(f,peer,indirect)
        if prefs.ignore[peer] or prefs.ignore[f.origin] or prefs.ignore[f.subject] then return end
        if not members[peer] or not members[f.origin] or not members[f.subject] then return end
        if not indirect and peer ~= f.origin then return end
        local hint = indirect and not (verifier and verifier.withdraw and verifier.withdraw(scope,f))
        if indirect and not hint and not f.signature then return end
        local key = (hint and "?" or "") .. f.publisher .. ":" .. f.subject .. ":" .. f.section
        local prev = store.floors[key]
        if prev and (prev.origin ~= f.origin or prev.generation ~= f.generation or prev.epoch >= f.epoch) then return end
        for k,r in pairs(indexed[f.subject] or {}) do
            if r.publisher == f.publisher and f.origin == r.origin and r.generation == f.generation and r.section == f.section
                and r.epoch <= f.epoch and (not hint or r.trust == "Hint") then Remove(store,k) end
        end
        f.untilAt = now()+91*DAY
        store.floors[key] = f
        if self.changed then self.changed("!"..key,f) end
        return true
    end

    function self.CanForward(r)
        return store.records[Key(r)] == r and Visible(r,prefs,now()) and members[r.origin] and members[r.subject]
            and r.issuedAt+7*DAY > now() and (r.audience=="U" or r.audience=="G")
    end
    function self.Eligible(r,peer)
        if prefs.paused or not members[r.subject] or not members[r.origin] or not members[peer]
            or members[r.subject].alt or members[r.subject].current or prefs.ignore[peer] or prefs.ignore[r.origin]
            or prefs.ignore[r.subject] or r.expiresAt <= now() then return end
        if peer ~= r.origin and (not prefs.accept or prefs.remember == false or r.issuedAt+7*DAY <= now()
            or not (r.audience == "U" and prefs.hints or (r.audience == "G" or r.audience == "U") and verifier)) then return end
        local key = r.publisher..":"..r.subject..":"..r.section
        for _,prefix in ipairs({"","?"}) do
            local floor = store.floors[prefix..key]
            if floor and (prefix == "" or peer ~= r.origin and r.audience == "U") and floor.origin == r.origin and
                (floor.generation ~= r.generation or floor.epoch >= r.epoch) then return end
        end
        return true
    end
    function self.Put(r,peer)
        if not self.Eligible(r,peer) then return end
        local ok, clean = pcall(function()
            local v = W.ReadHeader(W.Header(r),now())
            v.payload = r.payload
            W.Validate(v)
            return v
        end)
        if not ok then self.invalid = self.invalid+1 return end
        r = clean
        if peer == r.origin then r.trust = "Direct"
        elseif Verify(r) then r.trust = "Verified relay"
        elseif r.audience == "U" and r.signature == "" and prefs.hints then r.trust = "Hint"
        else return end
        r.peer, r.receivedAt = peer, now()
        if not Visible(r,prefs,now()) then return end
        local k = Key(r)
        local prior = store.records[k] or session[k]
        if prior then
            if prior.origin ~= r.origin then return nil,"origin conflict" end
            if prior.generation ~= r.generation then prior.invalid = true return nil,"generation conflict" end
            if r.epoch < prior.epoch or r.revision < prior.revision then return end
            if r.revision == prior.revision then
                if W.Header(prior) ~= W.Header(r) then prior.invalid = true return nil,"revision conflict" end
                if not prior.invalid and (prior.trust == "Direct" or peer ~= r.origin) then return true end
                if prior.invalid and peer ~= r.origin then return end
            end
            Remove(store,k)
        end
        if not indexed[r.subject] and Count(indexed) >= self.maxSubjects then
            local oldest,stamp
            for id,set in pairs(indexed) do
                local _,v = next(set)
                local used = v.lastUsed or v.receivedAt
                if not stamp or used < stamp then oldest,stamp = id,used end
            end
            self.Forget(oldest)
        end
        if r.audience ~= "S" and prefs.remember ~= false then
            r.cost = 620 + #k + #W.Header(r) + #r.payload
            self.bytes = self.bytes+r.cost
            store.records[k] = r
        else session[k] = r end
        Index(r,k)
        if self.bytes > self.limit then self.Trim() end
        if self.changed then self.changed(k,r) end
        return true
    end
    function self.Get(subject)
        local selected,source,conflict = {},nil,nil
        for _,r in pairs(indexed[subject] or {}) do
            if members[subject] and members[r.origin] and Visible(r,prefs,now()) then
                local rank = r.trust == "Hint" and 0 or (r.trust == "Direct" and 2 or 1) + (r.origin == subject and 4 or 0)
                if not source or rank > source.rank then
                    source,selected,conflict = { publisher=r.publisher, origin=r.origin, rank=rank, trust=r.trust },{},false
                end
                if rank == source.rank then
                    if r.publisher ~= source.publisher or r.origin ~= source.origin then conflict = true end
                    r.lastUsed = now()
                    local pages = selected[r.section] or {}
                    selected[r.section] = pages
                    pages[r.page] = r
                end
            end
        end
        if not conflict and source then return selected,source end
    end
    return self
end
