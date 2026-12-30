-- Derive prices from source records, never from another derived price.
local _,addon = ...
local Network = addon.AuctionNetwork
local WINDOW = 1800
Network.Window = WINDOW

local function Median(values)
    table.sort(values)
    local n = #values
    return (values[math.floor((n+1)/2)] + values[math.ceil((n+1)/2)])/2
end

local function Band(rows,field)
    local values = {}
    for i,row in ipairs(rows) do values[i] = row[field] end
    local center = Median(values)
    for i,value in ipairs(values) do values[i] = math.abs(value-center) end
    local mad = Median(values)
    -- A relative floor tolerates normal price steps when MAD is zero.
    -- A ceiling prevents two widely separated samples validating each other.
    return center,math.max(1,math.min(center*.25, math.max(center*.05,4.5*mad)))
end

local function Close(a,b)
    return math.abs(a-b) <= math.max(1,math.min(a,b)*.25)
end

local function Matches(row,other)
    return Close(row[2],other[2]) and Close(row[3],other[3])
end

function Network.Observation(list,record,value)
    if not value or not record.source or not Network.Allowed(record.source) then return end
    local low,mid,count = value:match("^(%d+),(%d+),(%d+)$")
    if low then
        list[#list+1] = {record.at,tonumber(low),tonumber(mid),tonumber(count),true,source=record.source,record=record}
    end
end

-- One vote per game sender, even when two channels or a pinned reply
-- duplicate the same observation. Linked outlier groups lose voting rights.
function Network.Consensus(key,list,own,score)
    if #list == 0 then return end
    table.sort(list,function(a,b)
        if a[1] ~= b[1] then return a[1] > b[1] end
        return a.source < b.source
    end)
    local latest,rows,seen = list[1][1],{},{}
    if not own or math.abs(own[1]-latest) > WINDOW then own = nil end
    for _,row in ipairs(list) do
        local p = Network.Peer(row.source)
        if #rows < 9 and latest-row[1] <= WINDOW and not seen[row.source] and p and (p.linked or 0) <= GetServerTime() then
            seen[row.source] = true
            rows[#rows+1] = row
        end
    end
    if #rows == 0 then return nil,"Suspicious" end
    local low,dl = Band(rows,2)
    local mid,dm = Band(rows,3)
    local valid,trusted = {},{}
    for _,row in ipairs(rows) do
        local consistent = math.abs(row[2]-low) <= dl and math.abs(row[3]-mid) <= dm
        if #rows == 2 then consistent = Matches(rows[1],rows[2]) end
        if own then consistent = Matches(row,own) end
        local record = row.record
        if not consistent then
            record.quarantine = record.quarantine or {}
            -- A local contradiction survives removal of unrelated senders.
            -- Peer-only conflicts are reevaluated when a voter is revoked.
            if own then record.quarantine[key] = "local"
            elseif not record.quarantine[key] then record.quarantine[key] = "peer" end
            if score and (own or #rows >= 3) and not (record.penalized and record.penalized[key]) then
                record.penalized = record.penalized or {}
                record.penalized[key] = true
                local identical
                for _,other in ipairs(rows) do
                    if other ~= row and row[2] == other[2] and row[3] == other[3] then identical = other.source break end
                end
                Network.Outlier(row.source,key,row[1],identical)
            end
        else
            local confirmed,agreements = own ~= nil,0
            for _,other in ipairs(rows) do
                if other ~= row and Matches(row,other) then
                    agreements = agreements+1
                    if Network.Trusted(other.source) then confirmed = true end
                end
            end
            if record.quarantine and (own or record.quarantine[key] ~= "local" and (confirmed or agreements >= 2)) then
                record.quarantine[key] = nil
            end
            if not (record.quarantine and record.quarantine[key]) then
                if score and (own or agreements >= 1) then Network.Reward(row.source,row[1],own ~= nil) end
                valid[#valid+1] = row
                if Network.Trusted(row.source) then trusted[#trusted+1] = row end
            end
        end
    end
    -- No majority in a split market. Never average two conflicting prices.
    if #valid == 0 or not own and #valid <= #rows/2 then return nil,"Suspicious" end
    local best = trusted[1] or valid[1]
    local confidence = #trusted >= 2 and "High" or #trusted == 1 and "Moderate" or "Unverified"
    if #trusted >= 2 then
        local x,y = Band(trusted,2)
        local m,d = Band(trusted,3)
        for _,row in ipairs(trusted) do
            if math.abs(row[2]-x) > y or math.abs(row[3]-m) > d then return nil,"Suspicious" end
        end
        best[2],best[3] = math.floor(x+.5),math.floor(m+.5)
    end
    best[6],best.record = confidence,nil
    return best,confidence
end
