local _, addon = ...
local Sources = {}
addon.TransitSources = Sources

-- DockWatch API v1 places are stable across languages. Match both ends
-- because a tower can serve several zeppelins. The three-port circuit
-- exposes each leg separately, with arrivals via the previous leg.
local places = {
    Undercity="tirisfal-glades", Orgrimmar="durotar", ["Grom'gol"]="gromgol-base-camp",
    Ratchet="ratchet", ["Booty Bay"]="booty-bay", Menethil="baradin-bay", Southshore="western-strand",
    Auberdine="the-long-wash", Theramore="theramore-isle", ["Rut'Theran"]="ruttheran-village",
    Feathermoon="feathermoon-stronghold", ["Forgotten Coast"]="forgotten-coast", Stormwind="stormwind-harbor",
    ["Windshapers Dock"]="valanaar", ["Skywatch Plateau"]="skywatcher-plateau",
    ["High Order Dock"]="valanaar", Dalaran="dalaran", ["Powderfuse Port"]="powderfuse-port",
    ["Steamwheedle Port"]="steamwheedle-port",
}

local function Place(dock, name)
    if name == "Auberdine" and dock.route.id ~= 5 then return "mists-edge" end
    return places[name]
end

local function Number(v)
    return (not issecretvalue or not issecretvalue(v)) and type(v) == "number" and math.abs(v) < math.huge
end

local api, index, refreshAt, restartAt
local cache = {}

function Sources.Invalidate()
    index, cache = nil, {}
end

local function Changed(event, data)
    if event == "RESTART_UPDATED" and type(data) == "table" then
        restartAt = Number(data.at) and data.at or nil
    end
    Sources.Invalidate()
end

-- Only refresh predictions for visible or explicitly requested docks.
-- GetRoutes can be expensive. Discover IDs once and invalidate on events.
local function Connect(provider)
    if provider.GetAPIVersion() ~= 1 or not provider.IsReady() then return end
    if api ~= provider then
        Sources.Invalidate()
        api = provider
        if api.RegisterCallback then
            for _, event in ipairs({"ROUTE_UPDATED", "RESTART_UPDATED"}) do
                pcall(api.RegisterCallback, Sources, event, Changed)
            end
        end
    end
    return true
end

function Sources.Restart(now)
    if restartAt and restartAt <= now then
        local at = restartAt
        restartAt = nil
        Sources.Invalidate()
        return at
    end
end

local function Discover(now)
    local directions = {}
    for _, route in ipairs(api.GetRoutes() or {}) do
        if route.stable then
            local endpoints = {}
            for _, ep in ipairs(route.endpoints) do endpoints[ep.id] = ep.place end
            for _, dir in ipairs(route.directions) do
                local from, to = endpoints[dir.from], endpoints[dir.to]
                if from and to and dir.departs and dir.lanes == 1 and Number(dir.period) then
                    directions[from .. "/" .. to] = dir
                end
            end
        end
    end
    index, refreshAt = directions, now + 120
end

local function Delay(info, seconds, period)
    if info and info.state == "scheduled" and Number(seconds) and seconds >= 0 and seconds <= period + 2 then
        return seconds
    end
end

local function Read(dock, now, reset)
    if not Connect(_G.DockWatchAPI) then return end
    if not index or now >= refreshAt then Discover(now) end
    local dir = index[Place(dock,dock.name) .. "/" .. Place(dock,dock.destination)]
    local period = dock.route.period
    if not dir or math.abs(dir.period-period) > 1 then return end
    local dep = api.GetNextDeparture(dir.id)
    local arr = api.GetNextArrival(dir.from)
    local leaves = Delay(dep,dep and dep.departsIn,period)
    local arrives = Delay(arr,arr and arr.arrivesIn,period)
    if leaves and (dep.directionId ~= dir.id or dep.endpointId ~= dir.from) then return end
    if arrives and arr.endpointId ~= dir.from then return end
    local info, phase
    -- While alongside the next *arrival* can be nearly a loop away.
    if leaves and (not arrives or leaves <= arrives) then
        info, phase = dep, dock.arrival + dock.dwell - leaves
    elseif arrives then
        info, phase = arr, dock.arrival - arrives
    else
        return
    end
    local seen = info.confirmedAt
    if seen == nil and info.source == "built_in" and not reset then
        return {phase=phase, time=now, label="DockWatch baseline", approximate=true}
    end
    local at = api.Now()
    if not Number(at) or math.abs(at-now) > 2 or not Number(seen) or seen <= 0 or seen > at then return end
    return {phase=phase, time=now, at=now-(at-seen), label="DockWatch",
        approximate=info.approximate or not info.ownConfirmed}
end

function Sources.Provider(dock, now, reset)
    if not _G.DockWatchAPI then return end
    local entry = cache[dock]
    if not entry or entry.provider ~= _G.DockWatchAPI or now >= entry.untilAt or now < entry.time then
        local ok, result = pcall(Read,dock,now,reset)
        entry = {provider=_G.DockWatchAPI, time=now, untilAt=now+(ok and result and 15 or 5), sample=ok and result}
        cache[dock] = entry
    end
    return entry.sample
end

local function Decimal(s)
    if s and #s <= 18 and s:match("^%-?%d+%.?%d*$") then return tonumber(s) end
end

-- FTrans2 reports a dock arrival and the original observation time, both in
-- server seconds. Only use the known Forever route and berth numbering.
local function Forever(body, routes)
    local id, stop, arrival, stamp, quality = body:match("^A|(%d%d?)|(%d)|([%d.]+)|([%d.]+)|(%d%d?)$")
    local route = routes[tonumber(id)]
    local dock = route and route.stops[tonumber(stop)]
    local at, seen = Decimal(arrival), Decimal(stamp)
    if not dock or not at or not seen or tonumber(quality) < 1 or tonumber(quality) > 10
        or at > seen or seen-at > route.period then return end
    return dock, seen, dock.arrival + seen-at, "ForeverTransport peer"
end

local function Match(dock, space, x, y)
    return dock.space == space and (dock.x-x)^2 + (dock.y-y)^2 < 35^2
end

-- DockWatch2 D packets describe a departure. Ignore localized names and
-- reject ambiguous or reversed legs even when the ports share a zone.
local function Departure(body, routes)
    if body:sub(1,2) ~= "D;" then return end
    local f = {}
    for field in (body:sub(3) .. ";"):gmatch("([^;]*);") do
        local value = Decimal(field)
        if not value then return end
        f[#f+1] = value
        if #f == 9 then break end
    end
    if #f < 9 then return end
    local match
    for _, route in pairs(routes) do
        if math.abs(route.period-f[9]) <= 1 then
            for _, dock in ipairs(route.stops) do
                local dest = dock.nextDock
                local trip = (dest.arrival-dock.arrival-dock.dwell) % route.period
                if Match(dock,f[1],f[2],f[3]) and Match(dest,f[4],f[5],f[6]) and math.abs(trip-f[8]) <= 6 then
                    if match then return end
                    match = dock
                end
            end
        end
    end
    if match then return match, f[7], match.arrival + match.dwell, "DockWatch peer" end
end

local readers = { DockWatch2=Departure, FTrans2=Forever }
function Sources.Register(register)
    for prefix in pairs(readers) do register(prefix) end
end

function Sources.Packet(prefix, body, sender, routes, now)
    local read = readers[prefix]
    if not read or #body > 255 then return end
    local realm = sender:match("^[^-]+%-(.+)$")
    if realm then
        local ours = _G.GetNormalizedRealmName and _G.GetNormalizedRealmName()
        if (issecretvalue and issecretvalue(ours)) or type(ours) ~= "string" or realm:lower() ~= ours:lower() then return end
    end
    local dock, stamp, phase, label = read(body,routes)
    if not dock or stamp <= 0 or stamp > now+1 or now-stamp >= 7200 then return end
    return dock.route, {at=math.min(now,stamp), time=stamp, phase=phase, label=label, approximate=true}
end

-- These protocols have no layer field. While waiting, two different local
-- NPCs with a new zone UID in the same zone are evidence of a layer switch.
-- Never persist or send any unit identifiers.
local zone, current, candidate, first
function Sources.LayerChanged(space)
    if not space or not UnitGUID or not _G.GetRealZoneText then return end
    local name = _G.GetRealZoneText()
    if (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then return end
    if zone ~= name then zone, current, candidate, first = name,nil,nil,nil end
    for _,unit in ipairs({"target","mouseover","nameplate1","nameplate2"}) do
        local guid = UnitGUID(unit)
        if not (issecretvalue and issecretvalue(guid)) and type(guid) == "string" then
            local instance, uid = guid:match("^Creature%-%d+%-%d+%-(%d+)%-(%d+)%-")
            if tonumber(instance) == space then
                if candidate ~= uid then
                    candidate, first = uid,guid
                elseif first ~= guid and current ~= uid then
                    local changed = current ~= nil
                    current = uid
                    return changed
                end
            end
        end
    end
end
