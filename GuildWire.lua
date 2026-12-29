local _, addon = ...
local W = { schema = 2, dictionary = "g1t794a4aad", day = 86400 }
addon.GuildWire = W
-- Only summaries marked low can be used as unverified hints.
W.sections = {
    basic = { "Level and class", low = true }, zone = { "Last zone", low = true },
    gear = { "Both equipment scores", low = true, dictionary = true },
    talents = { "Talent totals", low = true }, professions = { "Profession ranks", low = true },
    roles = { "Roles and interests", low = true }, ranks = { "Individual talents", dictionary = true },
    exact = { "Exact equipped items", direct = true }, active = { "Active quest goals", direct = true, short = true },
    pins = { "Recovery interests", direct = true }, history = { "Completed quests" },
    recipes = { "Learned recipes" }, reputation = { "Faction standings and targets" },
    outfit = { "Dressing Room set", direct = true },
    training = { "Pet and demon training", direct = true, short = true },
    progress = { "Character progress", direct = true },
    supplies = { "Consumables and skill-up materials", direct = true, short = true },
    materials = { "Material requests", short = true }, compare = { "Answer live item checks", direct = true },
}
W.order = { "basic","gear","talents","professions","zone","roles","ranks","exact","compare","active","pins","history","recipes","reputation","materials","outfit","training","progress","supplies" }
for i, name in ipairs(W.order) do W.sections[name].priority = i end

function W.Hash(s)
    -- Integrity and reconciliation only. This is never an authenticator.
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return ("%08x"):format(h)
end

function W.Split(text, separator)
    local fields = {}
    for s in (text .. separator):gmatch("([^" .. separator .. "]*)" .. separator) do fields[#fields+1] = s end
    return fields
end

local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local inverse = {}
for i = 1, 64 do inverse[alphabet:sub(i,i)] = i-1 end
local function Pack(values, width, outWidth, count)
    local result, bits, value = {}, 0, 0
    for _, n in ipairs(values) do
        assert(n >= 0 and n < 2^width and n%1 == 0)
        value, bits = value * 2^width + n, bits + width
        while bits >= outWidth do
            bits = bits - outWidth
            result[#result+1], value = math.floor(value / 2^bits), value % 2^bits
        end
    end
    if count then assert(#result == count and value == 0)
    elseif bits > 0 then result[#result+1] = value * 2^(outWidth-bits) end
    return result
end

function W.Encode(raw)
    local bytes = {}
    for i = 1, #raw do bytes[i] = raw:byte(i) end
    local codes = Pack(bytes,8,6)
    for i,n in ipairs(codes) do codes[i] = alphabet:sub(n+1,n+1) end
    return table.concat(codes)
end
function W.Decode(text)
    assert(#text <= 4608 and #text%4 ~= 1)
    local codes = {}
    for i = 1,#text do codes[i] = assert(inverse[text:sub(i,i)]) end
    local bytes = Pack(codes,6,8,math.floor(#text*6/8))
    for i,n in ipairs(bytes) do bytes[i] = string.char(n) end
    return table.concat(bytes)
end

function W.Gear(codes) assert(#codes == 34) return string.char(unpack(Pack(codes,6,8))) end
function W.Scores(bytes) assert(#bytes == 26) return Pack({bytes:byte(1,26)},8,6,34) end

local function Var(n)
    if n < 128 then return string.char(n) end
    return string.char(128 + n%128) .. Var(math.floor(n/128))
end
function W.IDs(ids)
    local deltas, last = {"d"}, 0
    for _,id in ipairs(ids) do
        assert(id > last and id < 2147483648 and id%1 == 0)
        deltas[#deltas+1], last = Var(id-last), id
    end
    local raw = table.concat(deltas)
    if #ids == 0 or 1 + #Var(ids[1]) + math.ceil((last-ids[1]+1)/8) >= #raw then return raw end
    local bytes = {}
    for i = 1, math.ceil((last-ids[1]+1)/8) do bytes[i] = 0 end
    for _,id in ipairs(ids) do
        local pos = id-ids[1]
        local i = math.floor(pos/8)+1
        bytes[i] = bytes[i] + 2^(pos%8)
    end
    for i,value in ipairs(bytes) do bytes[i]=string.char(value) end
    return "b" .. Var(ids[1]) .. table.concat(bytes)
end
function W.ReadIDs(raw)
    local ids, pos, last = {}, 2, 0
    local function Next()
        local n = 0
        for shift = 0,28,7 do
            local b = raw:byte(pos)
            pos, n = pos+1, n + b%128 * 2^shift
            if b < 128 then return n end
        end
        error("invalid varint")
    end
    if raw:sub(1,1) == "d" then
        while pos <= #raw do
            last = last + Next()
            ids[#ids+1] = last
            assert(#ids <= 512)
        end
    else
        assert(raw:sub(1,1) == "b")
        local first = Next()
        for i = pos,#raw do
            for j = 0,7 do
                if math.floor(raw:byte(i)/2^j)%2 == 1 then ids[#ids+1] = first + (i-pos)*8+j end
            end
            assert(#ids <= 512)
        end
    end
    assert(W.IDs(ids) == raw)
    return ids
end

local function Number(n,max,min)
    local value = tonumber(n)
    assert(value and value >= (min or 0) and value <= max and value%1 == 0 and tostring(value) == tostring(n))
    return value
end
W.Number = Number

function W.Ranks(class, trees)
    local ranks, totals = {}, {}
    for t,tree in ipairs(addon.GuildTalentCatalog[class]) do
        local lookup, spent = {}, 0
        for _,v in ipairs(trees[t]) do
            local key = v[1]*100+v[2]
            assert(not lookup[key])
            lookup[key] = v
        end
        assert(#trees[t] == #tree)
        local localRanks = {}
        for i,node in ipairs(tree) do
            local v = lookup[node.row*100+node.col]
            assert(v[4] == node.max)
            local rank = Number(v[3],node.max)
            if rank > 0 then
                assert(spent >= (node.row-1)*5)
                assert(node.parent == 0 or localRanks[node.parent] == tree[node.parent].max)
            end
            ranks[#ranks+1], localRanks[i], spent = rank, rank, spent+rank
        end
        totals[t] = spent
    end
    assert(totals[1]+totals[2]+totals[3] <= 51)
    return string.char(unpack(Pack(ranks,3,8))), totals
end

-- Forever /customset v1 uses appearance identifiers, including empty and
-- hidden slots. Preserve positions and duplicates, never transport a command.
function W.Outfit(raw)
    if type(raw) ~= "string" or #raw > 197 or raw:find("[^0-9,%-]") then return end
    local fields = W.Split(raw,",")
    if #fields ~= 18 then return end
    for _, value in ipairs(fields) do
        if value ~= "-1" and value ~= "0" and
            (not value:match("^[1-9]%d*$") or #value > 10 or tonumber(value) > 2147483647) then return end
    end
    return raw
end

-- One bounded page. Skill line IDs use their game values. 0 and 1 are
-- reserved for the wallet and XP. Keep the endpoints of each time series.
local samplesPerSeries = 12
function W.Progress(record, now)
    local history = record.progressHistory
    if not history then return end
    local encoded, latest = {}, 0
    local function Put(n, max)
        assert(type(n) == "number" and n >= 0 and n <= max and n%1 == 0)
        encoded[#encoded+1] = Var(n)
    end
    local function Series(key, id)
        local points = history[key]
        if not points or #points == 0 then return end
        local count = math.min(samplesPerSeries, #points)
        Put(id, 65535)
        Put(count, samplesPerSeries)
        local previous = 0
        for i=1,count do
            local index = count == 1 and 1 or 1 + math.floor((i-1)*(#points-1)/(count-1))
            local point = points[index]
            assert(point.at > previous and point.at <= now)
            Put(point.at - previous, 4294967295)
            previous = point.at
            if id == 1 then
                Put(point.level, 60)
                Put(point.xp, 2147483647)
                Put(point.maximum, 2147483647)
            else
                Put(point.value, id == 0 and 2^48-1 or 65535)
            end
        end
        latest = math.max(latest,previous)
    end
    Series("gold", 0)
    Series("xp", 1)
    for _, id in ipairs(addon.GuildManifest.latest.professions) do
        if record.professions and record.professions[id] then Series(id,id) end
    end
    if latest > 0 then return table.concat(encoded),latest end
end

local function ReadProgress(raw, at)
    local history, pos, latest = {}, 1, 0
    local function Read(max, min)
        local n = 0
        for shift=0,42,7 do
            local byte = assert(raw:byte(pos))
            pos, n = pos+1, n + byte%128 * 2^shift
            if byte < 128 then
                assert((shift == 0 or byte > 0) and n >= (min or 0) and n <= max)
                return n
            end
        end
        error("invalid progress number")
    end
    while pos <= #raw do
        local id = Read(65535)
        assert(id <= 1 or addon.GuildManifest.latest.professionIndex[id])
        local key = id == 0 and "gold" or id == 1 and "xp" or id
        assert(not history[key])
        local points, when = {}, 0
        for i=1,Read(samplesPerSeries,1) do
            when = when + Read(at-when,1)
            local p = {at=when}
            if id == 1 then
                p.level,p.xp,p.maximum = Read(60,1),Read(2147483647),Read(2147483647)
                assert(p.xp <= p.maximum)
                p.value = p.level + (p.maximum > 0 and p.xp/p.maximum or 0)
            else
                p.value = Read(id == 0 and 2^48-1 or 65535)
            end
            points[i] = p
        end
        history[key],latest = points,math.max(latest,when)
    end
    assert(latest > 0 and latest == at)
    return history
end

function W.Parse(section, raw, at)
    if section == "progress" then return ReadProgress(raw,at) end
    if section == "outfit" then return assert(W.Outfit(raw)) end
    local data, manifest = {}, addon.GuildManifest.latest
    if section == "supplies" then
        local fields = W.Split(raw, ",")
        assert(#fields % 2 == 1 and #fields <= 441 and #fields[1] == manifest.supplyCount and not fields[1]:find("[^0-3]"))
        local materials, previous = {}, 0
        for i = 2, #fields, 2 do
            local id = Number(fields[i], 2147483647, previous + 1)
            materials[id] = assert(manifest.professions[Number(fields[i+1], #manifest.professions, 1)])
            previous = id
        end
        return { needs = fields[1], materials = materials }
    end
    if section == "gear" then
        assert(#raw == 40)
        data.combo, data.active = raw:byte(1,2)
        assert(manifest.combos[data.combo] and data.active <= 2)
        local codes = W.Scores(raw:sub(15))
        data.builds = {}
        for i = 1,2 do
            local level,tree,a,b,c,d = raw:byte(3+6*(i-1),8+6*(i-1))
            local when = ((a*256+b)*256+c)*256+d
            if level ~= 0 then
                assert(level <= 60 and tree <= 3 and when > 0 and when <= at)
                local build = { combo = data.combo, revision = manifest.revision, level = level, tree = tree, observedAt = when, gear = {} }
                for j = 1,17 do
                    local code = codes[(i-1)*17+j]
                    assert(code == 0 or code == 63 or manifest.GearBucket(build,j,code))
                    build.gear[j] = code
                end
                data.builds[i] = build
            else
                assert(when == 0 and tree == 0)
                for j = 1,17 do assert(codes[(i-1)*17+j] == 63) end
            end
        end
        assert(data.builds[data.active == 0 and 1 or data.active])
        return data
    elseif section == "training" then
        local f = W.Split(raw,",")
        assert(#f >= 7 and #f <= 103 and (f[1]=="3" or f[1]=="9"))
        data.hunter = f[1]=="3"
        data.family, data.level = Number(f[2],65535), Number(f[3],60,1)
        if f[4]~="-10000" then
            assert(data.hunter)
            data.points = Number(f[4],1000,-1000)
        end
        data.pending, data.cost = Number(f[5],1000,-1), Number(f[6],2147483647,-1)
        local count = Number(f[7],64)
        assert(#f >= 7+count and #f-7-count <= math.min(32,math.max(0,data.pending)))
        data.spells, data.offers = {}, {}
        for i=8,#f do
            local list = i <= 7+count and data.spells or data.offers
            list[#list+1] = Number(f[i],16777215,1)
        end
        return data
    elseif section == "history" or section == "pins" then return W.ReadIDs(raw)
    elseif section == "recipes" then
        data.skill = Number(raw:match("^(%d+):"),100000,1)
        data.ids = W.ReadIDs(raw:match("^%d+:(.*)$"))
        return data
    elseif section == "ranks" then
        local class,group = raw:byte(1,2)
        local catalog = addon.GuildTalentCatalog[class]
        local count = #catalog[1]+#catalog[2]+#catalog[3]
        assert(#raw==2+math.ceil(count*3/8))
        local values = Pack({raw:byte(3,-1)},8,3,math.floor((#raw-2)*8/3))
        local trees, k = {}, 0
        for t,tree in ipairs(catalog) do
            trees[t] = {}
            for j,n in ipairs(tree) do
                k = k+1
                trees[t][j] = { n.row,n.col,values[k],n.max }
            end
        end
        assert(k == count and (group == 1 or group == 2) and W.Ranks(class,trees) == raw:sub(3))
        return { class = class, group = group, trees = trees }
    elseif section == "exact" then
        local fields = W.Split(raw,",")
        assert(#fields == 18)
        data.group = Number(fields[1],2,1)
        for i=1,17 do
            local link = fields[1+i]
            assert(link == "-" or link == "?" or (#link <= 180 and link:match("^item:%d+[:%d%-]*$")))
            if link == "-" then data[i] = false else data[i] = link end
        end
        return data
    end
    local values = W.Split(raw,",")
    for i,v in ipairs(values) do values[i] = Number(v,2147483647) end
    if section == "basic" then assert(#values == 2 and manifest.combos[values[1]] and Number(values[2],60,1))
    elseif section == "zone" then assert(#values == 1 and values[1] > 0)
    elseif section == "roles" then assert(#values == 2 and values[1] <= 63 and values[2] <= 127)
    elseif section == "talents" then
        assert(#values == 5 and Number(values[1],2,1) and Number(values[2],2))
        local total = 0
        for i=3,5 do total = total + values[i] end
        assert(total <= 51)
    elseif section == "professions" then
        assert(#values%2 == 0 and #values <= 32)
        for i=1,#values,2 do assert(manifest.professions[values[i]] and Number(values[i+1],510,1)) end
    elseif section == "reputation" then
        assert(#values == 9 and values[1] <= 255)
        for i=2,9 do assert(values[i] <= 7) end
    elseif section == "materials" then
        assert(#values%2 == 1 and #values <= 41 and values[1] <= 3)
        for i=2,#values,2 do assert(values[i]>0 and Number(values[i+1],1000,1)) end
    elseif section == "active" then
        assert(#values%3 == 0 and #values <= 300)
        for i=1,#values,3 do assert(values[i] > 0 and values[i+1] <= 1 and values[i+2]<=65535) end
    else error("unsupported section") end
    return values
end

-- Canonical metadata is also the manifest entry. The payload stays printable in saved records.
function W.Key(r) return table.concat({r.publisher,r.subject,r.section,r.page},":") end
function W.Header(r)
    return table.concat({W.schema,r.dictionary,r.publisher,r.generation,W.Encode(r.origin),W.Encode(r.subject),
        r.section,r.page,r.pages,r.epoch,r.revision,r.observedAt,r.issuedAt,r.expiresAt,r.audience,r.digest,r.signature or ""},",")
end
function W.Canonical(scope,r)
    local unsigned = W.Header(r):gsub("[^,]*$","")
    return scope .. "\000" .. unsigned .. r.payload
end
function W.ReadHeader(text, now)
    assert(#text <= 480)
    local f = W.Split(text,",")
    local spec = W.sections[f[7]]
    assert(#f == 17 and f[1] == "2" and spec and f[7] ~= "compare")
    assert(f[2] == (spec.dictionary and W.dictionary or "ids"))
    assert(#f[3] == 16 and f[3]:match("^%x+$") and #f[16] == 8 and f[16]:match("^%x+$"))
    assert(#f[17] <= 128 and not f[17]:find("[^%w_%-]"))
    local function N(i,max) return Number(f[i],max or 4294967295,1) end
    local r = { dictionary=f[2], publisher=f[3], generation=N(4), origin=W.Decode(f[5]), subject=W.Decode(f[6]),
        section=f[7], page=N(8,65535), pages=N(9,65535), epoch=N(10), revision=N(11), observedAt=N(12),
        issuedAt=N(13), expiresAt=N(14), audience=f[15], digest=f[16], signature=f[17] }
    for _,id in ipairs({r.origin,r.subject}) do assert(#id > 0 and #id <= 96 and not id:find("[%c|]")) end
    assert(r.page <= r.pages and (r.pages == 1 or r.section == "history" or r.section == "recipes" or r.section=="pins" or
        ((r.section == "talents" or r.section == "ranks" or r.section == "exact") and r.pages == 2)))
    assert(r.observedAt <= r.issuedAt and r.issuedAt <= now+120 and r.expiresAt > now and
        r.expiresAt <= r.observedAt + W.day*(spec.short and 1 or 90))
    assert(r.audience == "S" or r.audience == "D" or (not spec.direct and
        (r.audience == "G" or (spec.low and r.audience == "U"))))
    assert(W.Header(r) == text)
    return r
end

function W.Validate(r)
    assert(#r.payload <= 4268 and W.Hash(r.payload) == r.digest)
    local value = W.Parse(r.section,W.Decode(r.payload),r.observedAt)
    if r.section == "outfit" or r.section == "training" or r.section == "progress" or r.section == "supplies" then assert(r.page == 1 and (not r.pages or r.pages == 1)) end
    if r.section == "ranks" or r.section == "exact" then assert(value.group == r.page) end
    if r.section == "talents" then assert(value[1] == r.page) end
    return value
end
