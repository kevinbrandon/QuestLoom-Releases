local _,addon = ...
local Relay,W,X = {},addon.GuildWire,addon.GuildExchange
addon.GuildRelay = Relay

-- Journal entries reference cache keys only. Rebuild after restart, since a
-- transport cursor is meaningful only in the session which issued it.
local LIMIT = 4096
local function Has(peer,flag) return peer and peer.started and peer.caps:find(flag,1,true) end
local function Bucket(key) return tonumber(W.Hash(key),16)%64+1 end
local function Inventory(list)
    local hashes,groups = {},{}
    for _,v in ipairs(list) do
        local b = v.bucket
        groups[b] = groups[b] or {}
        table.insert(groups[b],v.token)
    end
    for b=1,64 do
        local group = groups[b] or {}
        table.sort(group)
        hashes[b] = W.Hash(table.concat(group))
    end
    return { hashes=hashes,digest=W.Hash(table.concat(hashes)),list=list }
end

function Relay.Attach(e,jitter)
    local s,cache,store = e.settings,e.cache,e.cache.store
    local self = { sequence=0,cursors={},journal={},repairs=0 }
    e.relay = self
    local ring,rotation,due = {},0,0
    local function Running() return s.remember ~= false and not s.paused and not s.pauseRelay end
    function self.Capabilities()
        if not Running() then return "0" end
        return "2"..(s.forward and "F" or "")..(s.accept and s.hints and "U" or "")
            ..(s.accept and cache.verified and "V" or "")
    end
    local function CanSend(id)
        local p = e.peers[id]
        return Running() and s.forward and e.Valid(id) and (Has(p,"U") or Has(p,"V"))
    end
    function self.Allowed(r,id)
        if not CanSend(id) or r.origin==id or r.subject==id or not cache.CanForward(r) then return end
        local p = e.peers[id]
        if r.dictionary~="ids" and p.dictionary~=r.dictionary then return end
        if r.signature=="" then return r.audience=="U" and W.sections[r.section].low and Has(p,"U") end
        return Has(p,"V") and cache.verify(r)
    end
    function self.Accept(id,r)
        if not Running() or not s.accept or not Has(e.peers[id],"F") or r.origin==id then return end
        if r.signature=="" then return r.audience=="U" and s.hints and W.sections[r.section].low end
        return cache.verified and (r.audience=="G" or r.audience=="U")
    end
    local function Withdraw(id,key,f)
        local function Allowed()
            return CanSend(id) and Has(e.peers[id],"U") and f.relay and f.untilAt>e.now()
                and f.origin~=id and e.members[f.origin] and e.members[f.subject]
                and not s.ignore[f.origin] and not s.ignore[f.subject] and store.floors[key]==f
        end
        if Allowed() then e.Tell(id,"Z|"..X.Floor(f),0,Allowed) end
    end
    local function Changed(k,r)
        if self.journal[k] and not r then self.sequence = self.sequence+1 end
        self.journal[k] = nil
        if not r or not (r.relay or r.audience=="U" or r.audience=="G") then return end
        self.sequence = self.sequence+1
        local slot = self.sequence%LIMIT
        local old = ring[slot]
        if old and self.journal[old]==self.sequence-LIMIT then self.journal[old]=nil end
        ring[slot],self.journal[k] = k,self.sequence
        if r.relay then for id in pairs(e.peers) do Withdraw(id,k:sub(2),r) end end
    end
    cache.changed = Changed
    for k,r in pairs(store.records) do Changed(k,r) end
    for k,f in pairs(store.floors) do Changed("!"..k,f) end
    function self.Reset()
        self.cursors,due = {},e.clock()+3+jitter()*5
    end
    self.Reset()

    local function Collect(id,sending)
        local list = {}
        for k,r in pairs(store.records) do
            if sending and self.Allowed(r,id) or not sending and cache.CanForward(r) and self.Accept(id,r) then
                list[#list+1] = { bucket=Bucket(W.Key(r)),token=W.Hash(W.Header(r)),record=r,seq=self.journal[k] or 0 }
            end
        end
        return Inventory(list)
    end
    local function Offer(id)
        local peer = e.peers[id]
        if not CanSend(id) or peer.offeredAt and e.clock()-peer.offeredAt<300 then return end
        peer.offeredAt=e.clock()
        for k,f in pairs(store.floors) do Withdraw(id,k,f) end
        local offer = Collect(id,true)
        peer.outbound = offer
        local function Valid() return CanSend(id) and peer.outbound==offer and offer.version==self.sequence end
        offer.version = self.sequence
        e.Tell(id,"Y|"..offer.digest.."|"..#offer.list,25,Valid)
        peer.guard = Valid
    end
    local function Finish(id)
        e.lastRepair,self.repairs = e.now(),self.repairs+1
        e.peers[id].batch = nil
    end
    local function Pump(id)
        local peer = e.peers[id]
        local batch = peer.batch
        if not batch or not CanSend(id) then return end
        while batch.sent < #batch and batch.sent-batch.done < 32 and e.queue.depth<256 do
            batch.sent = batch.sent+1
            local nextItem = batch[batch.sent]
            e.Advertise(id,nextItem.record,nextItem.seq)
        end
    end
    function self.Ack(id,token,seq)
        local batch = e.peers[id] and e.peers[id].batch
        if not batch or seq==0 then return end
        for i=batch.done+1,batch.sent do
            local v = batch[i]
            if v.token==token and seq==v.seq then v.acked=true break end
        end
        while batch[batch.done+1] and batch[batch.done+1].acked do
            batch.done=batch.done+1
            self.cursors[id]=math.max(self.cursors[id] or 0,batch[batch.done].seq)
        end
        if batch.done==#batch then Finish(id) else Pump(id) end
    end
    local function Repair(id,offer,mask)
        local p = e.peers[id]
        if offer.started then return end
        offer.started = true
        local batch = { sent=0,done=0 }
        local cursor = self.cursors[id] or 0
        for _,v in ipairs(offer.list) do
            -- A divergent bucket repairs earlier gaps including evicted journal entries.
            if mask=="*" or mask:sub(v.bucket,v.bucket)=="1" or v.seq>cursor and not offer.equal then
                if v.seq==0 then v.seq=math.max(1,self.sequence-LIMIT) end
                batch[#batch+1]=v
            end
        end
        table.sort(batch,function(a,b)
            if a.seq==b.seq then return a.token<b.token end
            return a.seq<b.seq
        end)
        p.batch=batch
        if #batch==0 then Finish(id) else Pump(id) end
    end
    function self.Receive(id,f)
        if not Running() then return end
        local p,kind = e.peers[id],f[1]
        if not p.started then return end
        local function Receiving() return Running() and s.accept and Has(p,"F") end
        if kind=="Z" and Receiving() and s.hints then
            local floor = X.ReadFloor(f[2])
            assert(W.sections[floor.section].low and floor.origin~=id)
            floor.relay=true
            if cache.Withdraw(floor,id,true) and addon.GuildWorkspace then addon.GuildWorkspace.Refresh() end
        elseif kind=="Y" and Receiving() then
            if p.invited and e.clock()-p.invited<295 then return end
            assert(#f[2]==8 and f[2]:match("^%x+$"))
            local size = W.Number(f[3],65535)
            p.invited = e.clock()
            Offer(id)
            local have = Collect(id,false)
            have.remote=f[2]
            p.inbound=have
            if have.digest==f[2] then
                p.audit=(p.audit or 0)%64+1
                e.Tell(id,"J|"..f[2].."|="..p.audit,25,Receiving)
            elseif #have.list==0 or size<5 then e.Tell(id,"J|"..f[2].."|*",25,Receiving)
            else e.Tell(id,"J|"..f[2].."|?",25,Receiving) end
        elseif kind=="J" and CanSend(id) then
            local offer = p.outbound
            if not offer or offer.digest~=f[2] or offer.started then return end
            local mask=f[3]
            if mask=="?" and not offer.buckets then
                offer.buckets=true
                for i=1,64,16 do
                    e.Tell(id,"B|"..f[2].."|"..i.."|"..table.concat(offer.hashes,"",i,i+15),25,p.guard)
                end
            elseif mask:sub(1,1)=="=" then
                local audit = W.Number(mask:sub(2),64,1)
                offer.equal=true
                Repair(id,offer,("0"):rep(audit-1).."1"..("0"):rep(64-audit))
            elseif mask=="*" or #mask==64 and not mask:find("[^01]") then Repair(id,offer,mask) end
        elseif kind=="B" and Receiving() then
            local have=p.inbound
            if not have or have.remote~=f[2] then return end
            local start=W.Number(f[3],49,1)
            assert(start%16==1 and #f[4]==128 and f[4]:match("^%x+$"))
            have.mask=have.mask or {}
            for i=0,15 do
                have.mask[start+i]=have.hashes[start+i]==f[4]:sub(i*8+1,i*8+8) and "0" or "1"
            end
            if addon.GuildCache.Count(have.mask)==64 then
                e.Tell(id,"J|"..f[2].."|"..table.concat(have.mask),25,Receiving)
                p.inbound=nil
            end
        end
    end
    function self.Tick()
        if not Running() or not s.forward then return end
        local ids = {}
        for id,p in pairs(e.peers) do
            if p.batch then Pump(id) end
            if CanSend(id) and (not Has(p,"F") or not s.accept or not (s.hints or cache.verified) or e.origin<id) then ids[#ids+1]=id end
        end
        if #ids==0 or due>e.clock() then return end
        table.sort(ids)
        rotation=rotation%#ids+1
        due=e.clock()+300+jitter()*15
        Offer(ids[rotation])
    end
end
