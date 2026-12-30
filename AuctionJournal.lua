-- Peer observations live outside the first-hand price database. Only today's
-- trading snapshot needs a full item index. Older days use immutable strings
-- in small buckets, so a graph can read a single key without unpacking a day.
local _, addon = ...
local Journal, Market, Wire = {}, addon.AuctionMarket, addon.AuctionPeers
addon.AuctionJournal = Journal
local DAY, WINDOW, LIMIT = 86400, 30, 60000
local store, receiving, sending, focus, last, sample
local function Day(at) return math.floor(at / DAY) end
local function Today() return Day(GetServerTime()) end
local function Bucket(key)
    local id = tonumber(key) or tonumber(key:match("^%d+"))
    return id % 1024 + 1
end

local function Prune(data, today)
    for day in pairs(data.days) do
        if day <= today-WINDOW or day > today then data.days[day] = nil end
    end
    for day in pairs(data.hints) do
        if day <= today-WINDOW or day > today then data.hints[day] = nil end
    end
    if data.partial and Day(data.partial.at) <= today-WINDOW then data.partial = nil end
    if data.live and GetServerTime()-data.live.at >= DAY then data.live = nil end
    if data.current and Day(data.current.at) <= today-WINDOW then data.current = nil end
    if data.witnesses then
        for i=#data.witnesses,1,-1 do
            if GetServerTime()-data.witnesses[i].at >= DAY then table.remove(data.witnesses,i) end
        end
    end
    data.today = today
end

local function Cache()
    local scope = Market.Sharing()
    if not scope then return end
    local data = store[scope]
    if not data then
        data = {days={}, hints={}}
        store[scope] = data
    end
    if data.today ~= Today() then Prune(data, Today()) end
    return data
end

-- The bucket already contains the low ten bits of the ID. The remaining
-- digits and any variant IDs are self-delimiting. Delimiters do not occur in
-- the printable integer alphabet, including inside a large price.
local function Index(key)
    local id = tonumber(key) or tonumber(key:match("^%d+"))
    local result = Wire.Pack(math.floor(id/1024))
    if type(key) == "string" then
        for bonus in key:gmatch(":(%d+)") do result = result .. Wire.Pack(tonumber(bonus)) end
    end
    return result
end

local function Read(day, key, index)
    if day.items then return day.items[key] end
    local block = day.blocks[Bucket(key)]
    if block then
        local _, pos = block:find(";" .. (index or Index(key)) .. "=", 1, true)
        if not pos then return end
        local low, delta, count
        low, pos = Wire.Unpack(block,pos+1)
        delta, pos = Wire.Unpack(block,pos)
        count = Wire.Unpack(block,pos)
        return table.concat({low,low+delta,count},",")
    end
end

local function PackPrice(value)
    local low, mid, units = value:match("^(%d+),(%d+),(%d+)$")
    return Wire.Pack(tonumber(low))..Wire.Pack(tonumber(mid)-tonumber(low))..Wire.Pack(tonumber(units))
end

-- Reuse unchanged blocks. Construct a replacement privately, in bounded
-- slices, and only publish after every addition and removal is accounted for.
local function Compact(data, record, base, valid, done)
    local blocks, updates, key = {}, {}, nil
    local count = base and base.count or 0
    local function Finish()
        if not valid() then return end
        for _=1,12 do
            local index, changes = next(updates)
            if not index then
                if count > 0 and count <= LIMIT then
                    local day, at = Day(record.at), record.at
                    local previous = data.days[day]
                    if day > Today()-WINDOW and (not previous or previous == record or at > previous.at) then
                        data.days[day] = {at=at, source=record.source, blocks=blocks, count=count, quarantine=record.quarantine, session=record.session}
                    end
                end
                return done(count)
            end
            local rows = {}
            for id, value in (blocks[index] or ""):gmatch(";([^=;]+)=([^;]+)") do
                if changes[id] == nil then rows[#rows+1] = ";"..id.."="..value
                else count = count-1 end
            end
            for id, value in pairs(changes) do
                if value then
                    rows[#rows+1] = ";"..id.."="..PackPrice(value)
                    count = count+1
                end
            end
            blocks[index], updates[index] = table.concat(rows), nil
        end
        C_Timer.After(0, Finish)
    end
    local function Step()
        if not valid() then return end
        for _=1,200 do
            key = next(record.items, key)
            if not key then return Finish() end
            local index = Bucket(key)
            updates[index] = updates[index] or {}
            updates[index][Index(key)] = record.items[key]
        end
        C_Timer.After(0, Step)
    end
    if base then for index, block in pairs(base.blocks) do blocks[index] = block end end
    Step()
end

local function Archive(data, record)
    local day = Day(record.at)
    if day <= Today()-WINDOW then return end
    data.days[day] = record
    Compact(data, record, nil, function() return data.days[day] == record end, function() end)
end

local function Expire(data, record)
    local remaining = record.at + DAY - GetServerTime()
    if remaining > 0 then
        local at = record.at
        C_Timer.After(remaining+1, function()
            if data.current and data.current.at == at then Expire(data, data.current) end
        end)
    elseif data.current == record then
        data.current = nil
        Archive(data, record)
        Market.Changed()
    end
end

-- A single unpublished partial scan per market. The wire handler stores only
-- completed pages here. A live patch also requires its original base revision.
function Journal.Checkpoint(record)
    local data = Cache()
    if data then data.live = record end
end

function Journal.Pending()
    local data = Cache()
    if data then
        if data.live and GetServerTime()-data.live.at >= DAY then data.live = nil end
        return data.live
    end
end

function Journal.Current()
    local scope = Market.Sharing()
    local data = scope and store[scope]
    local record = data and data.current
    if record and record.at <= GetServerTime() and GetServerTime() - record.at < DAY then return record end
end

function Journal.Save(record)
    local data = Cache()
    record.session = addon.AuctionNetwork.Peer(record.source).session
    local old = data.current
    if old and Day(record.at) ~= Day(old.at) then Archive(data, old) end
    -- Retain at most four independent baselines for the current comparison
    -- window. Patches still use the exact, untouched current record.
    local witnesses = {}
    local function Keep(prior)
        if prior and record.at-prior.at <= addon.AuctionNetwork.Window and prior.source ~= record.source and #witnesses < 4 then
            witnesses[#witnesses+1] = prior
        end
    end
    Keep(old)
    for _,prior in ipairs(data.witnesses or {}) do Keep(prior) end
    data.current,data.live,data.witnesses = record,nil,witnesses
    Journal.Audit()
    Expire(data, record)
end

function Journal.Init(account)
    account.auctionJournal = account.auctionJournal or {}
    store = account.auctionJournal
    for _, data in pairs(store) do
        Prune(data, Today())
        for _, record in pairs(data.days) do
            if record.items then Archive(data, record) end
        end
        if data.current then Expire(data, data.current) end
    end
end

function Journal.Clear()
    for scope in pairs(store) do store[scope] = nil end
end

function Journal.Reset()
    receiving, sending, focus, last, sample = nil, nil, nil, nil, nil
end

local function Reconsider(record)
    if record and record.quarantine then
        for key,reason in pairs(record.quarantine) do
            if reason == "peer" then record.quarantine[key] = nil end
        end
    end
end

function Journal.Forget(name)
    local data = Cache()
    if not data then return end
    if receiving and receiving.source == name then receiving = nil end
    if focus then
        for day,row in pairs(focus.relay or {}) do
            if row.via == name or row.origin == name then focus.relay[day] = nil end
        end
    end
    if data.live and data.live.sender == name then data.live = nil end
    if data.partial and data.partial.source == name then data.partial = nil end
    for day,record in pairs(data.days) do
        if record.source == name then data.days[day] = nil end
    end
    for _,hints in pairs(data.hints) do
        for key,list in pairs(hints) do
            if key ~= "size" then
                if list[name] then
                    list[name] = nil
                    for _,hint in pairs(list) do Reconsider(hint) end
                end
                if not next(list) then hints[key],hints.size = nil,hints.size-1 end
            end
        end
    end
    local witnesses = data.witnesses or {}
    for i=#witnesses,1,-1 do
        if witnesses[i].source == name then table.remove(witnesses,i) end
    end
    Reconsider(data.current)
    for _,prior in ipairs(witnesses) do Reconsider(prior) end
    if data.current and data.current.source == name then
        data.current = table.remove(witnesses,1)
        if data.current then Expire(data,data.current) end
    end
end

local function Evaluate(data,day,key,record,own,score,index,live)
    local network,list = addon.AuctionNetwork,{}
    if record then network.Observation(list,record,Read(record,key,index)) end
    if live or record and record == data.current then
        for _,prior in ipairs(data.witnesses or {}) do
            -- A removal in a later complete scan supersedes the old price.
            if record and record.items[key] and (live or Day(prior.at) == day) then
                network.Observation(list,prior,prior.items[key])
            end
        end
    end
    local hints = data.hints[day] and data.hints[day][key]
    if hints then
        for _,hint in pairs(hints) do
            if not live or GetServerTime()-hint.at < DAY and (not record or record.items[key] or hint.at > record.at) then
                network.Observation(list,hint,hint.value)
            end
        end
    end
    return network.Consensus(key,list,own,score)
end

function Journal.Price(key,own,score)
    local data = Cache()
    local record = Journal.Current()
    if not data then return end
    local today = Today()
    if data.hints[today] and data.hints[today][key] then return Evaluate(data,today,key,record,own,score,nil,true) end
    if record then return Evaluate(data,Day(record.at),key,record,own,score,nil,true) end
end

-- Audit a bounded sample on publication, never on repeated tooltip reads.
function Journal.Audit()
    local record = Journal.Current()
    if not record then return end
    local keys = addon.AuctionBuckets.Sample(record.items)
    local n = 0
    for id,value in pairs(keys or record.items) do
        local key = keys and value or id
        local own = Market.Native() and Market.LocalPrice(key,Market:PlayerHouse())
        Journal.Price(key,own,true)
        n = n+1
        if n == 32 then break end
    end
end

-- Random audit keys come exclusively from the public scan reservoir.
-- No inventory, tooltip or character activity enters the sample.
function Journal.CheckSample(state)
    if Wire.Busy() or sample and GetServerTime()-sample.at < 55 then return end
    local record = Journal.Current()
    local keys = record and addon.AuctionBuckets.Sample(record.items)
    if not keys or #keys == 0 or GetServerTime()-record.at > addon.AuctionNetwork.Window then return end
    for name in pairs(state.contacts or {}) do
        local p = addon.AuctionNetwork.Peer(name)
        if name ~= record.source and addon.AuctionNetwork.Active(state,name) and p.at
            and math.abs(p.at-record.at) <= addon.AuctionNetwork.Window then
            local key = keys[math.random(#keys)]
            local token = math.random(100000,499999)
            sample = {key=key,at=GetServerTime(),mask=2^29,token=token}
            Wire.Send(state,table.concat({"I",state.scope,Today(),token,key,2^29},"|"))
            return
        end
    end
end

function Journal.Merge(key, localRows, graph)
    local data, today = Cache(), Today()
    local relay = graph and Market.Relay() and focus and focus.key == key and focus.relay
    if not data or not (data.current or next(data.days) or next(data.hints) or relay) then return localRows end
    if not Wire.ValidKey(tostring(key)) then return localRows end
    local rows, result, index = {}, {}, Index(key)
    for _, row in ipairs(localRows) do
        if type(Market.Read(row)) == "table" and not (_G.issecrettable and _G.issecrettable(row))
            and type(Market.Read(row[1])) == "number" and row[1] > 0 and row[1] <= GetServerTime() then
            local day = Day(row[1])
            if not rows[day] or rows[day][1] < row[1] then rows[day] = row end
        end
    end
    for day=today-WINDOW+1,today do
        local row = rows[day]
        if not row then
            local record = data.current and Day(data.current.at) == day and data.current or data.days[day]
            local status
            if record or data.hints[day] then row,status = Evaluate(data,day,key,record,nil,false,index) end
            if not row and not status and relay then row = relay[day] end
        end
        if row then result[#result+1] = row end
    end
    return result
end

-- A history poll carries 29 bits for yesterday through today minus 29.
-- Today's prices use the existing live exchange. Only completed native scans
-- have immutable, reproducible day records suitable for resuming by page.
local function Missing(data, today)
    local mask, native = 0, Market.NativeDays()
    for age=1,WINDOW-1 do
        local day = today-age
        if not (native[day] or data.days[day] or data.current and Day(data.current.at) == day) then
            mask = mask + 2^(age-1)
        end
    end
    return mask
end

local function Has(mask, age)
    return age >= 0 and age < WINDOW and math.floor(mask / 2^(age == 0 and 29 or age-1)) % 2 == 1
end

local function Header(state, at, token)
    return "|" .. state.scope .. "|" .. at .. "|" .. token .. "|"
end

function Journal.Poll(state)
    C_Timer.After(9, function()
        if not Wire.Active(state) or Wire.Busy() or receiving or sending then return end
        local today = Today()
        local mask = Missing(Cache(), today)
        if mask == 0 then return end
        if Wire.Send(state, "H" .. Header(state, today, mask)) then state.asked = GetServerTime() end
    end)
end

local function Offer(state, today, mask, now)
    if sending or state.advertising or Wire.Busy() or now < (state.nextHistory or 0) then return end
    local days = Market.NativeDays()
    for age=1,WINDOW-1 do
        local record = days[today-age]
        if record and Has(mask,age) then
            state.advertising = record.at
            C_Timer.After(1+math.random()*2, function()
                if state.advertising ~= record.at or not Wire.Active(state) then return end
                state.advertising = nil
                if sending or Wire.Busy() then return end
                local header = Header(state,record.at,math.random(100000,999999))
                state.history = {header=header, at=record.at, expires=GetServerTime()+12}
                state.nextHistory = GetServerTime()+20
                Wire.Send(state,"A"..header)
            end)
            return
        end
    end
end

-- Deterministic bucket order gives a stable page boundary after a reload,
-- without sorting all 60,000 prices in a single frame. When both sides have
-- the same newer observation, transmit only the differences going backwards.
local function Stream(state, offer, requested, offset)
    local days = Market.NativeDays()
    local day, base = days[Day(offer.at)], days[Day(requested)]
    if sending or not day or day.at ~= offer.at or Wire.Busy() then return end
    if requested == 0 then base = nil
    elseif not base or base.at ~= requested or requested <= offer.at then base, offset = nil, 1 end
    local prefix = offer.header .. (base and base.at or 0) .. ":"
    local buckets, count, key, deleting = {}, 0
    local index, pos, seq, body = 0, 1, 1, ""
    local list, packet, final
    sending = offer
    local function Active()
        if sending ~= offer then return end
        if not Wire.Active(state) or Wire.Busy() or Day(offer.at) <= Today()-WINDOW then
            sending = nil
            return
        end
        return true
    end
    local function Pump()
        if not Active() then return end
        if not packet then
            local full = false
            for _=1,160 do
                if not list or pos > #list then
                    repeat index = index+1 until buckets[index] or index > 1024
                    if index > 1024 then final = true break end
                    list, pos = buckets[index], 1
                    table.sort(list)
                end
                local entry = list[pos]
                if #body + #entry > 170 then
                    if seq >= offset then full = true break end
                    seq, body = seq+1, ""
                end
                body, pos = body .. entry, pos+1
            end
            if seq > 8192 then sending = nil return end
            if not final and not full then C_Timer.After(0,Pump) return end
            packet = (final and "K" or "J") .. prefix .. seq .. "|" .. body
        end
        local delay = Wire.SendPage(state,packet,offer,Pump)
        if delay then
            if final then sending = nil return end
            seq, body, packet = seq+1, "", nil
            C_Timer.After(delay,Pump)
        elseif delay == nil then sending = nil end
    end
    local function Prepare()
        if not Active() then return end
        for _=1,160 do
            local source = deleting and base.items or day.items
            key = next(source,key)
            if not key then
                if deleting or not base then return Pump() end
                deleting = true
            else
                local value, prior = day.items[key], base and base.items[key]
                if not deleting then
                    count = count+1
                    if count > LIMIT then sending = nil return end
                end
                if (deleting and not value) or (not deleting and value ~= prior) then
                    local low, mid, units
                    if value then
                        low, mid, units = value:match("^(%d+),(%d+),(%d+)$")
                        low, mid, units = tonumber(low), tonumber(mid), tonumber(units)
                        if not Wire.ValidPrice(low,mid,units) then sending = nil return end
                    end
                    if not Wire.ValidKey(tostring(key)) then sending = nil return end
                    local indexKey = Bucket(key)
                    local entries = buckets[indexKey] or {}
                    entries[#entries+1] = Wire.Encode(key,{false,low or 0,mid or 0,units or 1})
                    buckets[indexKey] = entries
                end
            end
        end
        C_Timer.After(0,Prepare)
    end
    Prepare()
end

local function Accept(state, sender, header, at, now)
    if Wire.Busy() or sending or not state.asked or now-state.asked > 12 then return end
    local data, today = Cache(), Today()
    local mask = Missing(data,today)
    if not Has(mask,today-Day(at)) then return end
    local partial = data.partial
    local resume = partial and partial.at == at and partial.source == sender
    if receiving and (receiving.started or not addon.AuctionNetwork.Better(sender,at,resume,receiving,mask)) then return end
    local job = {state=state,at=at,header=header,source=sender,seen=now,resume=resume}
    receiving = job
    C_Timer.After(2+math.random(), function()
        if receiving ~= job then return end
        if not Wire.Active(state) or Wire.Busy() then receiving = nil return end
        local base, offset = 0, 1
        if resume then base, offset = partial.base, partial.next
        else
            for day=Day(at)+1,today-1 do
                local record = data.days[day]
                if record and record.blocks and record.source == sender then base = record.at break end
            end
        end
        job.started, job.base = true, base
        if not Wire.Send(state, "B"..header..base..":"..offset) then receiving = nil end
    end)
    local function ExpireJob()
        if receiving ~= job then return end
        if not Wire.Active(state) or GetServerTime()-job.seen >= (job.part and 30 or 90) then
            addon.AuctionNetwork.Timeout(sender)
            receiving = nil
        else C_Timer.After(15,ExpireJob) end
    end
    C_Timer.After(45,ExpireJob)
end

local function Page(job, data, tail, final, now)
    local stamp, seq, body = tail:match("^(%d+):(%d+)|([%w_%-]*)$")
    stamp, seq = tonumber(stamp), tonumber(seq)
    if not seq or seq > 8192 or #body > 170 or (not final and #body == 0) then return end
    local base = data.days[Day(stamp)]
    if stamp ~= 0 then
        if stamp ~= job.base or not base or base.at ~= stamp or not base.blocks or base.source ~= job.source then return end
    else base = nil end
    local part = data.partial
    if job.resume and not job.part and part and stamp == part.base and seq < part.next then
        -- A listener further behind can share this stream. Keep the pages
        -- already verified for this sender and checkpoint.
        job.seen = now
        return true
    end
    if not job.part and seq == 1 then
        part = {source=job.source, session=addon.AuctionNetwork.Peer(job.source).session, at=job.at, base=stamp, next=1, items={}, count=0, removed=0}
    end
    if not part or part.at ~= job.at or part.source ~= job.source or part.base ~= stamp or seq ~= part.next then return false,"gap" end
    -- Decode the entire page before advancing the durable cursor. Retrying a
    -- malformed page must never see half of its keys as already received.
    local changes, pos, count, removed = {}, 1, part.count, part.removed
    while pos <= #body do
        local key, value, after = Wire.Decode(body,pos,base ~= nil)
        if not key or changes[key] ~= nil or part.items[key] ~= nil then return end
        if value == false then
            if not Read(base,key) then return end
            removed = removed+1
        else count = count+1 end
        if count > LIMIT or removed > LIMIT then return end
        changes[key], pos = value, after
    end
    for key,value in pairs(changes) do part.items[key] = value end
    part.count, part.removed, job.seen = count, removed, now
    data.partial, job.part = part, part
    if not final then part.next = seq+1 return true end
    job.finished, data.partial = true, nil
    Compact(data, part, base, function() return receiving == job and Wire.Active(job.state) end, function(total)
        receiving = nil
        last = total > 0 and total <= LIMIT and ("Recovered "..total.." prices · "..count+removed.." changes") or nil
        if last then
            addon.AuctionDownload.Complete(job)
            Market.Changed()
        end
    end)
    return true
end

-- Pinning an item can fill its graph ahead of the background day stream.
-- A request reveals only its item key and the missing dates. Ordinary mouse
-- movement and tooltip reads never send item queries.
function Journal.Focus(key, house, rows)
    if not key or not Market.Sharing() or house ~= Market:PlayerHouse() or not Wire.ValidKey(tostring(key)) then return end
    local today, now = Today(), GetServerTime()
    if focus and focus.key == key and now-focus.at < 60 then return end
    local mask = 2^29
    for age=1,WINDOW-1 do
        if not rows[today-age] or rows[today-age][5] == true then mask = mask + 2^(age-1) end
    end
    local query = {key=key,at=now,mask=mask,token=math.random(500000,999999),relay=Market.Relay() and {}}
    focus = query
    C_Timer.After(1,function()
        if focus ~= query then return end
        for _,state in pairs(Wire.Channels()) do
            if Wire.Active(state) then
                Wire.Send(state,"I"..Header(state,today,query.token)..key.."|"..mask..(query.relay and "|1" or ""))
            end
        end
    end)
end

-- One hop only, requested historical gaps only. The original source,
-- responder and requester must all opt in. No relay ever enters the journal.
local function Relay(state,header,today,key,mask,native)
    local data = Cache()
    local sent = 0
    for age=1,WINDOW-1 do
        local record = data.days[today-age]
        if record and Has(mask,age) and not native[today-age] then
            local p = addon.AuctionNetwork.Peer(record.source)
            local packed = Read(record,key)
            if packed and p and p.relay and p.session == record.session and addon.AuctionNetwork.Trusted(record.source)
                and not (record.quarantine and record.quarantine[key]) then
                local body = "v"..header..p.session.."|"..Wire.Pack((today+1)*DAY-record.at)..PackPrice(packed)
                if Wire.Send(state,body) then sent = sent+1 end
                if sent == 3 then return end
            end
        end
    end
end

local function Answer(state, header, today, tail, now)
    if now < (state.nextItem or 0) then return end
    local relay = tail:sub(-2) == "|1"
    if relay then tail = tail:sub(1,-3) end
    local key, mask = tail:match("^([%d:]+)|(%d+)$")
    key, mask = key and Wire.ValidKey(key), tonumber(mask)
    if not key or mask < 1 or mask >= 2^30 then return end
    state.nextItem = now+3
    -- The requester needs independent first-hand answers, including today.
    local pending = {header=header}
    state.answer = pending
    C_Timer.After(.25+math.random()*1.5,function()
        if state.answer ~= pending or not Wire.Active(state) then return end
        state.answer = nil
        local days = Market.NativeDays()
        local replies, body = {}, ""
        for age=0,WINDOW-1 do
            local day = days[today-age]
            local packed = day and day.items[key]
            if packed and Has(mask,age) then
                local entry = Wire.Pack((today+1)*DAY-day.at)..PackPrice(packed)
                if #body + #entry > 175 then replies[#replies+1], body = body, "" end
                body = body..entry
            end
        end
        if relay and Market.Relay() then Relay(state,header,today,key,mask,days) end
        if body == "" then return end
        replies[#replies+1] = body
        for i,reply in ipairs(replies) do
            C_Timer.After((i-1)*.7,function()
                if Wire.Active(state) then Wire.Send(state,"V"..header..reply) end
            end)
        end
    end)
end

local function Item(sender, token, today, tail, now, relayed)
    local query = token < 500000 and sample or focus
    if not query or query.token ~= token or now-query.at > 15 then return end
    local origin
    if relayed then
        if not query.relay or not Market.Relay() then return end
        local id,body = tail:match("^(%d+)|(.+)$")
        if not id or #id ~= 8 then return end
        origin,tail = addon.AuctionNetwork.Origin(id),body
        if origin and not addon.AuctionNetwork.Allowed(origin) then return end
    end
    if addon.AuctionBuckets.Duplicate(query,sender.."|"..tail) then return end
    local function Invalid() addon.AuctionNetwork.Invalid(sender) end
    if #tail > 175 or #tail == 0 then return Invalid() end
    local updates, pos = {}, 1
    while pos <= #tail do
        local age, low, delta, units
        age, pos = Wire.Unpack(tail,pos)
        if not age or age < 1 or age > WINDOW*DAY then return Invalid() end
        low, pos = Wire.Unpack(tail,pos)
        if not low then return Invalid() end
        delta, pos = Wire.Unpack(tail,pos)
        if not delta then return Invalid() end
        units, pos = Wire.Unpack(tail,pos)
        if not Wire.ValidPrice(low,low+delta,units) then return Invalid() end
        local at = (today+1)*DAY-age
        if at > now or updates[Day(at)] or not Has(query.mask,today-Day(at)) then return Invalid() end
        if relayed then
            if Day(at) < today and pos > #tail and not query.relay[Day(at)] then
                query.relay[Day(at)] = {at,low,low+delta,units,true,"Relayed",via=sender,origin=origin}
                Market.Changed()
            end
            return
        end
        updates[Day(at)] = {at=at,source=sender,value=table.concat({low,low+delta,units},",")}
    end
    local data,changed,key = Cache(),false,query.key
    for day,row in pairs(updates) do
        local stored = data.current and Day(data.current.at) == day and data.current or data.days[day]
        local prior = data.hints[day] and data.hints[day][key] and data.hints[day][key][sender]
        if (prior and prior.at == row.at and prior.value ~= row.value)
            or (stored and stored.source == sender and stored.at == row.at and Read(stored,key) ~= row.value) then
            return Invalid()
        end
    end
    for day,row in pairs(updates) do
        local hints = data.hints[day] or {size=0}
        if not hints[key] then
            if hints.size >= 128 then
                local first = next(hints)
                if first == "size" then first = next(hints,first) end
                hints[first] = nil
            else hints.size = hints.size+1 end
            hints[key] = {}
        end
        local list,count = hints[key],0
        for _ in pairs(list) do count = count+1 end
        if (not list[sender] and count < 8) or list[sender] and row.at > list[sender].at then
            list[sender],data.hints[day],changed = row,hints,true
        end
    end
    if changed and updates[today] then
        -- Score only after the staggered replies have settled.
        local request = query
        if not request.scheduled then
            request.scheduled = true
            C_Timer.After(4,function()
                if (focus ~= request and sample ~= request) or Cache() ~= data then return end
                local own = Market.Native() and Market.LocalPrice(key,Market:PlayerHouse())
                local current = Journal.Current()
                Evaluate(data,today,key,current,own,true,nil,true)
                Market.Changed()
            end)
        end
    end
    if changed then Market.Changed() end
end

function Journal.Message(state, sender, message, now)
    local op, scope, stamp, token, tail = message:match("^(%a)|([%w%-]+)|(%d+)|(%d+)|(.*)$")
    if scope ~= state.scope or #stamp > 12 or #token > 9 then return end
    local header = Header(state,stamp,token)
    local at, id, today = tonumber(stamp), tonumber(token), Day(now)
    if op == "H" then
        if at == today and id > 0 and id < 2^29 and tail == "" then Offer(state,today,id,now) end
        return
    end
    if #token ~= 6 then return end
    if op == "I" and at == today then return Answer(state,header,today,tail,now) end
    if (op == "V" or op == "v") and at == today then return Item(sender,id,today,tail,now,op == "v") end
    if Day(at) >= today or Day(at) <= today-WINDOW then return end
    if op == "A" and tail == "" then
        Accept(state,sender,header,at,now)
    elseif op == "B" then
        local offer = state.history
        if not offer or offer.header ~= header or offer.expires < now then return end
        local base, offset = tail:match("^(%d+):(%d+)$")
        base, offset = tonumber(base), tonumber(offset)
        if not base or base > now or offset < 1 or offset > 8192 then return end
        if offer.base then
            if offer.base ~= base then offer.base, offer.offset = 0, 1 end
            offer.offset = math.min(offset,offer.offset)
        else
            offer.base, offer.offset = base, offset
            C_Timer.After(1.5,function()
                if not Wire.Active(state) or state.history ~= offer then return end
                state.history = nil
                Stream(state,offer,offer.base,offer.offset)
            end)
        end
    elseif (op == "J" or op == "K") and receiving and receiving.state == state and receiving.started
        and receiving.source == sender and receiving.header == header and not receiving.finished then
        if addon.AuctionBuckets.Duplicate(receiving,message) then return end
        local ok,reason = Page(receiving,Cache(),tail,op=="K",now)
        if not ok then
            receiving = nil
            if reason ~= "gap" then addon.AuctionNetwork.Invalid(sender) end
        elseif receiving and receiving.part then
            addon.AuctionDownload.Page(receiving,#message)
        end
    end
end

function Journal.Download()
    if receiving and receiving.started then return receiving end
end

function Journal.Status()
    local data = Cache()
    if not data then return end
    local n = 0
    for _ in pairs(data.days) do n = n+1 end
    if data.current and not data.days[Day(data.current.at)] then n = n+1 end
    local status = "Peer history · "..n.."/30 days saved"
    if data.live then return status.." · Current scan · Next page "..data.live.next end
    if data.partial then return status.." · "..(receiving and "Receiving" or "Paused").." · Page "..data.partial.next end
    if sending then return status.." · Sharing history" end
    return last and status.." · "..last or status
end
