-- An order-independent hierarchy for complete native snapshots. Checksums
-- detect divergence, they are never evidence of a sender's reputation.
local _,addon = ...
local Buckets,Wire = {},addon.AuctionPeers
addon.AuctionBuckets = Buckets
local MOD = 4294967291
local cache = setmetatable({}, {__mode="k"})

local function Hash(text,seed)
    local n = seed or 1
    for i=1,#text do n = (n*257+text:byte(i))%MOD end
    return n
end
local function Bucket(key)
    return (tonumber(key) or tonumber(key:match("^%d+")))%256
end
local function Fingerprint(key,value)
    return Hash(value,Hash(tostring(key).."="))
end

-- The index is cached only for the lifetime of the immutable items map.
-- Record storage remains in the journal. The root also checks record count
-- and an independent aggregate so bucket collisions trigger a full retry.
function Buckets.Index(items,valid,done)
    if cache[items] then return done(cache[items]) end
    local leaves,groups,sample = {},{},{}
    local key,count,total = nil,0,0
    local function Step()
        if not valid() then return end
        local stop = GetTimePreciseSec and GetTimePreciseSec()+.0015
        for i=1,600 do
            key = next(items,key)
            if not key then
                local root = Wire.Pack(count)..Wire.Pack(total)
                for g=0,15 do
                    local block = ""
                    for j=0,15 do block = block..Wire.Pack(leaves[g*16+j] or 0) end
                    groups[g] = Hash(block)
                    root = root..Wire.Pack(groups[g])
                end
                cache[items] = {root=root,groups=groups,leaves=leaves,sample=sample}
                return done(cache[items])
            end
            count = count+1
            if count > 60000 then return end
            local b,h = Bucket(key),Fingerprint(key,items[key])
            leaves[b] = ((leaves[b] or 0)+h)%MOD
            total = (total+Hash(tostring(key),Hash(items[key].."=")))%MOD
            -- Uniform bounded audit sample without sorting the catalog.
            local slot = count <= 32 and count or math.random(count)
            if slot <= 32 then sample[slot] = key end
            if stop and i%32 == 0 and GetTimePreciseSec() >= stop then break end
        end
        C_Timer.After(0,Step)
    end
    Step()
end

function Buckets.Sample(items)
    return cache[items] and cache[items].sample
end

local function Vector(text,n)
    local values,pos = {},1
    for i=0,n-1 do
        local value
        value,pos = Wire.Unpack(text,pos)
        if not value or value >= MOD then return end
        values[i] = value
    end
    if pos == #text+1 then return values end
end

function Buckets.Parse(text)
    local base,root = text:match("^([%d:]*)|([%w_%-]+)$")
    if not root or #base > 20 or base ~= "" and not base:match("^%d+:%d+$") then return end
    local vector = Vector(root,18)
    if vector and vector[0] >= 1 and vector[0] <= 60000 then return root,vector,base end
end

function Buckets.Revision(record)
    return record.revision or record.at..":0"
end

-- Throttle comparison packets under the same budget as price pages.
local function SendList(state,valid,packets)
    local i,tries = 1,0
    local function Pump()
        if not Wire.Active(state) or not valid() then return end
        if Wire.Send(state,packets[i]) then
            i,tries = i+1,0
        else tries = tries+1 end
        if packets[i] and tries < 6 then C_Timer.After(.5,Pump) end
    end
    Pump()
end

-- F selects differing groups. M returns only their leaf checksums.
function Buckets.Start(job,vector,valid)
    local state = job.state
    local revision = Buckets.Revision(job.base)
    local function Full()
        if valid() then
            job.compare = nil
            job.requested = Wire.Send(state,"R"..job.header)
        end
    end
    job.requested = true
    Buckets.Index(job.base.items,valid,function(index)
        if not valid() then return end
        local diff,groups = "",{}
        for g=0,15 do
            if index.groups[g] ~= vector[g+2] then
                diff = diff..Wire.Pack(g)
                groups[g] = true
            end
        end
        if #diff > 12 then return Full() end
        local compare = {index=index,groups=groups,changed={},buckets="",valid=valid,full=Full,revision=revision}
        job.compare = compare
        if not Wire.Send(state,"F"..job.header..revision.."|"..diff) then Full() end
    end)
end

-- W/G send item keys and fingerprints only in mismatched leaves. For large
-- differences it is cheaper to send a normal full scan.
local function Describe(job,compare)
    local items,packets,body = job.base.items,{},""
    local key,n = nil,0
    local function Valid() return compare.valid() and job.compare == compare and job.next == 1 end
    local function Add(op)
        local first = #packets == 0 and compare.buckets or ""
        packets[#packets+1] = op..job.header..compare.revision.."|"..(#packets+1).."|"..first.."|"..body
        body = ""
    end
    local function Step()
        if not Valid() then return end
        for _=1,500 do
            key = next(items,key)
            if not key then
                Add("G")
                return SendList(job.state,function()
                    job.seen = GetServerTime()
                    return Valid()
                end,packets)
            end
            if compare.changed[Bucket(key)] then
                n = n+1
                if n > 2400 then return compare.full() end
                local h = Fingerprint(key,items[key])+1
                local entry = Wire.Encode(key,{false,h,h,1})
                if #body+#entry > (#packets == 0 and 125 or 168) then Add("W") end
                body = body..entry
            end
        end
        C_Timer.After(0,Step)
    end
    Step()
end

function Buckets.Message(state,sender,op,header,tail,job,start)
    local revision,body = tail:match("^(%d+:%d+)|(.*)$")
    if not revision or #revision > 20 then return end
    if op == "M" then
        local c = job and job.compare
        if not c or job.state ~= state or sender ~= job.sender or job.header ~= header or revision ~= c.revision then return end
        local values = Vector(body,17)
        if not values or not c.groups[values[0]] then return end
        c.groups[values[0]] = nil
        for j=1,16 do
            local b = values[0]*16+j-1
            if values[j] ~= (c.index.leaves[b] or 0) then
                c.changed[b],c.buckets = true,c.buckets..Wire.Pack(b)
                if #c.buckets > 40 then return c.full() end
            end
        end
        job.seen = GetServerTime()
        if not next(c.groups) then Describe(job,c) end
        return
    end
    local offer,now = state.offer,GetServerTime()
    if not offer or offer.header ~= header or offer.queued or state.stream or now > offer.expires or now < state.nextStream then return end
    if op == "F" then
        if offer.compare or #body > 12 then return end
        local packets,groups = {},{}
        local base = {revision=revision,source=sender,changed={},items={},seq=1,count=0}
        for i=1,#body do
            local g = Wire.Unpack(body,i)
            if not g or g >= 16 or groups[g] then return end
            groups[g] = true
            local line = "M"..header..revision.."|"..Wire.Pack(g)
            for j=0,15 do line = line..Wire.Pack(offer.index.leaves[g*16+j] or 0) end
            packets[i] = line
        end
        offer.compare,offer.expires = base,now+120
        if #body == 0 then return start(state,offer,base) end
        return SendList(state,function() return state.offer == offer and not offer.queued end,packets)
    end
    local base = offer.compare
    if not base or base.source ~= sender or base.revision ~= revision then return end
    local seq,buckets,entries = body:match("^(%d+)|([%w_%-]*)|([%w_%-]*)$")
    if tonumber(seq) ~= base.seq or #buckets > 40 or base.seq > 256 then return end
    local pos = 1
    if base.seq == 1 then
        while pos <= #buckets do
            local b
            b,pos = Wire.Unpack(buckets,pos)
            if not b or b >= 256 then return end
            base.changed[b] = true
        end
    end
    pos = 1
    while pos <= #entries do
        local key,value,after = Wire.Decode(entries,pos)
        if not key or not base.changed[Bucket(key)] or base.items[key] or base.count >= 2400 then return end
        base.items[key] = tonumber(value:match("^%d+"))-1
        base.count,pos = base.count+1,after
    end
    base.seq = base.seq+1
    if op == "G" then start(state,offer,base) end
end

function Buckets.Changed(base,key,value)
    return base.changed[Bucket(key)] and base.items[key] ~= Fingerprint(key,value)
end

-- Two rolling 64-packet windows per open transfer. Four probes in 1,024
-- bits avoid retaining a second message-key index. A positive always needs
-- an exact byte comparison, including the sender for multi-source replies.
local function Probe(bits,h,insert)
    local found,step = true,2*math.floor(h/1024)%1024+1
    for _=1,4 do
        local word,bit = math.floor(h%1024/32),2^(h%32)
        local value = bits[word] or 0
        if math.floor(value/bit)%2 == 0 then
            if not insert then return false end
            bits[word],found = value+bit,false
        end
        h = h+step
    end
    return found
end

local function Contains(window,h,message)
    if window and Probe(window.bits,h,false) then
        for _,value in ipairs(window) do if message == value then return true end end
    end
end

function Buckets.Duplicate(job,message)
    local h = Hash(message)
    if Contains(job.recent,h,message) or Contains(job.previous,h,message) then return true end
    if not job.recent or #job.recent >= 64 then
        job.previous,job.recent = job.recent,{bits={}}
    end
    Probe(job.recent.bits,h,true)
    table.insert(job.recent,message)
    return false
end
