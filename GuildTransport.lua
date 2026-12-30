local _, addon = ...
local T,W = {},addon.GuildWire
addon.GuildTransport = T
T.BytesPerSecond = 500
local function Random()
    return ("%04x%04x"):format(math.random(0,65535),math.random(0,65535))
end
T.Random = Random

-- All profile senders use the same token bucket. Queue entries contain a late permission check.
function T.New(send,clock,jitter)
    local queue,tokens,last,backoff,delay = {},750,clock(),0,1
    local self = { sent=0,received=0,throttles=0,invalid=0,retries=0,peak=0,depth=0,peakParts=0 }
    function self.Allow(bytes,urgent)
        local t = clock()
        tokens,last = math.min(750,tokens+math.max(0,t-last)*T.BytesPerSecond),t
        if not urgent and (t < backoff or tokens < bytes) then
            return nil, math.max(backoff-t, (bytes-tokens)/T.BytesPerSecond)
        end
        tokens = math.max(-500,tokens-bytes)
        return true
    end
    function self.Queue(priority,peer,body,valid,wait,done)
        if #body > 255 or self.depth >= 4608 or self.depth >= 4096 and priority > 1 then return end
        local list = queue[priority] or { first=1,last=0 }
        queue[priority] = list
        list.last = list.last+1
        list[list.last] = { peer=peer,body=body,valid=valid,ready=clock()+(wait or 0),done=done }
        self.depth = self.depth+1
        self.peak = math.max(self.depth,self.peak)
        return true
    end
    function self.Reset() queue,self.depth = {},0 end
    function self.Pump()
        for _=1,12 do
            local list
            for i=0,30 do
                local q = queue[i]
                if q and q.first <= q.last and q[q.first].ready <= clock() then list = q break end
            end
            if not list then return end
            local job = list[list.first]
            if job.valid() then
                if not self.Allow(#job.body) then return end
                local ok,reason = send(job.body,job.peer)
                if not ok then
                    self.throttles = self.throttles+1
                    backoff,delay = clock()+delay+jitter(),math.min(60,delay*2)
                    job.failures = (job.failures or 0)+1
                    if reason ~= "unsupported" and job.failures <= 3 then return end
                    if job.peer then self.blocked = true end
                else
                    self.sent,delay = self.sent+#job.body,1
                    if job.done then job.done() end
                end
            end
            list[list.first],list.first,self.depth = nil,list.first+1,self.depth-1
        end
    end
    return self
end

function T.Fragments(request,token,r)
    local chunks = {}
    local count = math.ceil(#r.payload/180)
    assert(count >= 1 and count <= 32)
    for i = 1,count do
        chunks[i] = table.concat({ "D",request,token,i,count,#r.payload,r.payload:sub((i-1)*180+1,i*180) },"|")
    end
    return chunks
end
function T.Part(p,f,now)
    assert(#f == 7 and p.token == f[3])
    local n,total,size = W.Number(f[4],32,1),W.Number(f[5],32,1),W.Number(f[6],4268,1)
    assert(n <= total and total == math.ceil(size/180) and #f[7] == math.min(180,size-(n-1)*180))
    assert(not p.size or p.size == size)
    local prior = p.parts[n]
    assert(not prior or prior == f[7])
    if not prior then
        p.at,p.size,p.parts[n],p.have = now,size,f[7],p.have+1
        if p.have == total then
            local s = table.concat(p.parts)
            assert(#s == size and W.Hash(s) == p.record.digest)
            return s
        end
    end
end
