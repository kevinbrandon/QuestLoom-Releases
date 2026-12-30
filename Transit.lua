local _, addon = ...
local Transit = {}
local Sources, Ride = addon.TransitSources, addon.TransitRide
addon.Transit = Transit

-- Rounded dock measurements and periods adapted from NauticusClassicResurrected 1.5.6
-- https://github.com/sam-k-taylor/NauticusClassicResurrected/blob/master/data.lua
--[[
MIT License

Copyright (c) 2020 psynct

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
]]

-- UnitPosition order. Arrival is seconds into the loop, followed by time
-- alongside. Offsets in yards mark the departure path and two points on
-- approach, roughly 14 and 8 seconds before docking (rounded from data.lua).
local function Dock(name, space, x, y, arrival, dwell, dx, dy, ax, ay, bx, by)
    return { name=name, space=space, x=x, y=y, arrival=arrival, dwell=dwell, dx=dx, dy=dy,
        ax=ax, ay=ay, bx=bx, by=by }
end

local function Duration(seconds)
    if seconds < 60 then return seconds .. "s" end
    return ("%dm %02ds"):format(math.floor(seconds/60), seconds%60)
end

local routes, byID = {}, {}
local function Route(id, kind, period, ...)
    local route = {id=id, kind=kind, period=period, stops={...}}
    route.interval = Duration(math.floor(period + .5))
    for i, dock in ipairs(route.stops) do
        dock.route = route
        dock.nextDock = route.stops[i % #route.stops + 1]
        dock.destination = dock.nextDock.name
        dock.origin = route.stops[(i-2) % #route.stops + 1].name
        dock.label = kind .. " to " .. dock.destination
        dock.interval = route.interval
    end
    routes[#routes+1] = route
    byID[id] = route
end

Route(1, "Zeppelin", 356.28836,
    Dock("Orgrimmar", 1, 1310, -4649, 0, 60, -24, 93, -14, -87, -2, -29),
    Dock("Undercity", 0, 2074, 298, 191.14, 60, 100, -5, -70, 37, -26, 7))
Route(2, "Zeppelin", 303.46714,
    Dock("Orgrimmar", 1, 1373, -4635, 0, 60, 72, -71, -42, 85, -16, 25),
    Dock("Grom'gol", 0, -12461, 220, 138.31, 60, -65, -69, 30, 80, 12, 23))
Route(3, "Zeppelin", 335.29827,
    Dock("Undercity", 0, 2052, 230, 0, 60, -80, -53, 78, -39, 27, -6),
    Dock("Grom'gol", 0, -12399, 203, 155.98, 60, 19, -101, 3, 76, -1, 24))
Route(4, "Boat", 350.82333,
    Dock("Ratchet", 1, -1008, -3840, 0, 60, 72, -72, -83, 23, -25, 13),
    Dock("Booty Bay", 0, -14281, 584, 166.81, 60, 95, -8, -67, 67, -30, 16))
Route(5, "Boat", 486.226,
    Dock("Menethil", 0, -3711, -572, 0, 60, -30, 90, 77, -71, 20, -39),
    Dock("Southshore", 0, -1103, -552, 202.27, 60, -16, 99, -9, -91, 2, -37),
    Dock("Auberdine", 1, 6408, 826, 345.80, 59.2, 9, 94, -55, -91, -13, -39))
Route(6, "Boat", 329.31630,
    Dock("Menethil", 0, -3908, -587, 0, 60, 76, 56, -92, -24, -28, -12),
    Dock("Theramore", 1, -4019, -4739, 164, 60, 62, -68, -77, 46, -22, 17))
Route(7, "Boat", 316.25420,
    Dock("Rut'Theran", 1, 8534, 1028, 0, 60, -14, -92, -12, 89, -1, 26),
    Dock("Auberdine", 1, 6594, 757, 164.47, 60, 48, 87, 2, -93, -6, -30))
Route(8, "Boat", 317.04520,
    Dock("Feathermoon", 1, -4197, 3290, 0, 60, 0, -92, 1, 84, 0, 29),
    Dock("Forgotten Coast", 1, -4345, 2445, 119.88, 60, -99, 29, 79, 41, 27, 5))
Route(11, "Boat", 246.5,
    Dock("Stormwind", 0, -8651, 1346, 17.47, 59.64, 66, 67, -62, -19, -20, -9),
    Dock("Auberdine", 1, 6547, 943, 135.09, 60, -77, 53, 74, -10, 22, -7))
Route(12, "Zeppelin", 347,
    Dock("Windshapers Dock", 2991, 1954, 1011, 0, 29.6, 18, 92, -44, -83, -3, -29),
    Dock("Skywatch Plateau", 1, -795, 363, 182.43, 60, -65, 73, 48, -69, 16, -21))
Route(13, "Zeppelin", 353,
    Dock("High Order Dock", 2991, 1851, 566, 0, 59.2, -34, 86, 42, -80, 12, -23),
    Dock("Dalaran", 0, 546, 421, 183.95, 60, -33, 87, 49, -99, 13, -29))
Route(14, "Boat", 271.4125,
    Dock("Powderfuse Port", 0, -8236, -5799, 0, 60, -89, 18, 70, -67, 26, -15),
    Dock("Steamwheedle Port", 1, -6937, -4950, 133.44, 60, -93, -11, 103, -24, 33, -3))

-- Six hours limits what we exchange. An older observation can still anchor
-- the local estimate while we look for a newer one.
local RANGE, FRESH_FOR = 200, 6 * 3600
local options, account, clocks, realmKey, display
local visible, riders = {}, {}
local count, layerChanged = 0, 0

local function Plain(v, kind)
    return (not issecretvalue or not issecretvalue(v)) and type(v) == kind
end

local function Number(v)
    return Plain(v, "number") and v > -math.huge and v < math.huge
end

local function Now()
    local now = GetServerTime and GetServerTime()
    if Number(now) and now > 0 then return now end
end

local function Blocked(fn, ...)
    if not fn then return false end
    local ok, value = pcall(fn,...)
    return not ok or (issecretvalue and issecretvalue(value)) or value
end

local function Position(unit)
    unit = unit or "player"
    if not UnitPosition or Blocked(UnitOnTaxi,unit) then return end
    local ok, x, y, _, space = pcall(UnitPosition, unit)
    if ok and Number(x) and Number(y) and Number(space) and (x ~= 0 or y ~= 0) then return x, y, space end
end

-- While docked, the deck is stationary and indistinguishable from the
-- adjoining pier. Defer automatic speech until clear of the boarding area.
local lastX, lastY, lastSpace, lastTick, carriedUntil, samplingUntil
function Transit.OnTransport(selectedOffer)
    if Ride.InTransit() or Blocked(_G.UnitOnTransport, "player") then return true end
    local x, y, space = Position()
    -- Proximity can wait for a position sample. A selected NPC offer
    -- gets one playback attempt, even if the map has no coordinates.
    if not x then return not selectedOffer and UnitPosition ~= nil end
    -- Even with transit timers disabled (or login mid-crossing), being
    -- carried changes world coordinates faster than our own movement.
    local now = GetTime()
    local elapsed = lastTick and now - lastTick
    if not elapsed or elapsed > 3 or space ~= lastSpace then
        samplingUntil, carriedUntil = now + 1, now
    elseif elapsed >= .5 and GetUnitSpeed then
        local ok, speed = pcall(GetUnitSpeed, "player")
        if not ok or not Number(speed) or (x-lastX)^2 + (y-lastY)^2 > ((speed+2.25)*elapsed)^2 then
            carriedUntil = now + 3
        end
    end
    if not elapsed or elapsed >= .5 or space ~= lastSpace then
        lastX, lastY, lastSpace, lastTick = x, y, space, now
    end
    if now < carriedUntil or (not selectedOffer and now < samplingUntil) then return true end
    for _, route in ipairs(routes) do
        for _, dock in ipairs(route.stops) do
            if dock.space == space and (x-dock.x)^2 + (y-dock.y)^2 <= 32^2 then return true end
        end
    end
    return false
end

-- Never use another realm's calibration. Keep readings in memory if the
-- client has not made the realm available yet.
local function Clocks()
    if clocks then return clocks end
    local realm = _G.GetRealmID and _G.GetRealmID()
    if not Number(realm) or realm <= 0 then
        realm = _G.GetRealmName and _G.GetRealmName()
        if not Plain(realm,"string") or realm == "" then return end
    end
    if type(account.transit) ~= "table" then account.transit = {} end
    if type(account.transit[realm]) ~= "table" then account.transit[realm] = {} end
    clocks = account.transit[realm]
    realmKey = tostring(realm)
    for _, route in ipairs(routes) do
        if route.sample then clocks[route.id], route.sample = route.sample, nil end
    end
    return clocks
end

local function ResetTime()
    local saved = Clocks()
    return saved and Number(saved.restartAt) and saved.restartAt or nil
end

local function ValidSample(sample, route, now)
    return type(sample) == "table" and Number(sample.at) and sample.at > (ResetTime() or 0) and sample.at <= now
        and Number(sample.phase) and sample.phase >= 0 and sample.phase < route.period
end

local function LocalSample(route, now)
    local saved = Clocks()
    local sample = route.sample or saved and saved[route.id]
    if ValidSample(sample, route, now) then return sample end
end

local sources = { GUILD="QuestLoom guild", PARTY="QuestLoom party", RAID="QuestLoom raid" }

local function SharedSample(route, now)
    if not options.transitTimers or not options.transitSharing then return end
    local saved = Clocks()
    local peer = saved and type(saved.shared) == "table" and saved.shared[route.id]
    if ValidSample(peer, route, now) and peer.at >= layerChanged and sources[peer.channel] then return peer end
end

-- Read only known cycles with a matching Forever period and a sync timestamp.
local function External(route)
    local n = _G.NauticusClassic
    if not n or not n.rtts or not Number(n.rtts[route.id]) or math.abs(n.rtts[route.id]-route.period) > .05 then return end
    local synced = n:GetLastSync(route.id)
    local cycle = n:GetKnownCycle(route.id)
    if Number(synced) and synced > 0 and Number(cycle) and cycle >= 0 then return cycle, time() - synced end
end

local function Diverges(route, a, b)
    local delta = (a-b) % route.period
    return math.min(delta,route.period-delta) > 12
end

-- Compare estimates at the same instant, including across cycle zero.
-- A local observation wins for six hours. Do not guess between incompatible
-- fresh remote clocks. Third-party data never enters the outbound queue.
local function Phase(dock, now)
    local route = dock.route
    local sample, peer = LocalSample(route,now), SharedSample(route,now)
    local age = sample and now-sample.at
    local source = sample and sample.source
    if sample and source ~= "Manual" and source ~= "Ride" and source ~= "Group ride" and source ~= "Dock announcement" then
        source = "Observation"
    end
    local reset = ResetTime()
    if layerChanged > (reset or 0) then reset = layerChanged end
    local dw = options.transitTimers and Sources.Provider(dock,now,reset)
    if sample and age < FRESH_FOR then return sample.phase+age, source, age end
    local phase = sample and sample.phase+age
    local shared, approximate
    local other = options.transitPeers and route.other
    if other and (now-other.at >= 7200 or other.at <= (reset or 0)) then other = nil end
    local conflict = options.transitSharing and peer and Number(peer.conflictUntil) and peer.conflictUntil > now
        or other and other.conflictUntil and other.conflictUntil > now
    if peer and (not age or peer.at > sample.at) then
        age, source, shared = now-peer.at, sources[peer.channel], true
        phase = peer.phase+age
    end
    local function Consider(value, label, since, uncertain)
        if not Number(value) or not Number(since) or since < 0 or since >= FRESH_FOR
            or now-since <= (reset or 0) then return end
        if phase and age < FRESH_FOR and Diverges(route,phase,value) then conflict = true end
        if not age or since < age then
            phase, source, age, shared, approximate = value, label, since, true, uncertain
        end
    end
    if other then Consider(other.phase+now-other.time,other.label,now-other.at,true) end
    if _G.NauticusClassic then
        local ok, cycle, since = pcall(External,route)
        if ok then Consider(cycle,"Nauticus",since,true) end
    end
    if dw and dw.at then Consider(dw.phase+now-dw.time,dw.label,now-dw.at,dw.approximate) end
    if conflict then return nil,nil,nil,nil,nil,true end
    if not phase and dw and not dw.at and not reset then return dw.phase+now-dw.time,dw.label,nil,true,true end
    return phase, source, age, shared, approximate
end

-- The prefix versions the route IDs and cycle measurements. Share only
-- first-hand samples, always with the original server timestamp.
local PREFIX = "QuestLoomTime1"
local registered, pending, cooldown = false, {}, {}

local function Sharing()
    return options.transitTimers and options.transitSharing and registered and Clocks() and realmKey
end

local function Joined(channel)
    if channel == "GUILD" then
        local guild = _G.IsInGuild and _G.IsInGuild()
        return Plain(guild,"boolean") and guild
    end
    local home = _G.LE_PARTY_CATEGORY_HOME
    local group = IsInGroup and IsInGroup(home)
    local raid = IsInRaid and IsInRaid(home)
    return Plain(group,"boolean") and group and Plain(raid,"boolean") and channel == (raid and "RAID" or "PARTY")
end

local function Send(channel, body)
    local chat = _G.C_ChatInfo
    if not chat or Blocked(chat.InChatMessagingLockdown) then return end
    local ok, result = pcall(chat.SendAddonMessage,PREFIX,body,channel)
    return ok and (Plain(result,"boolean") and result or Plain(result,"number") and result == 0)
end

-- Stagger replies so other clients can cancel theirs after hearing an
-- equally fresh answer. Queues and cooldowns are bounded by routes x channels.
local function Offer(route, channel, now, requested)
    local sample = LocalSample(route,now)
    if not sample or now-sample.at >= FRESH_FOR or sample.at <= requested then return end
    local key = channel .. route.id
    if pending[key] then return end
    local delay = math.max(0,(cooldown[key] or 0)-now)
    local token = {}
    pending[key] = token
    C_Timer.After(delay + .25 + math.random()*2, function()
        if pending[key] ~= token then return end
        pending[key] = nil
        local at = Now()
        if not at or not Sharing() or not Joined(channel) then return end
        local current = LocalSample(route,at)
        if not current or at-current.at >= FRESH_FOR or current.at <= requested then return end
        local body = ("T|%s|%d|%d|%d"):format(realmKey,route.id,current.at,math.floor(current.phase*1000))
        cooldown[key] = at + (Send(channel,body) and 15 or 5)
    end)
end

local function Record(dock, now, source, elapsed)
    local route = dock.route
    local sample = { at=now, phase=(dock.arrival + elapsed) % route.period, source=source }
    local saved = Clocks()
    if saved then saved[route.id] = sample else route.sample = sample end
    if Sharing() then
        for channel in pairs(sources) do
            if Joined(channel) then Offer(route,channel,now,0) end
        end
    end
end

local function Ask(route, now, age)
    if not registered or (age and age < 1800) or (route.nextAsk or 0) > now or not Sharing() then return end
    local body = ("Q|%s|%d|%d"):format(realmKey,route.id,age and now-age or 0)
    local sent = false
    for channel in pairs(sources) do
        if Joined(channel) and Send(channel,body) then sent = true end
    end
    route.nextAsk = now + (sent and (age and 600 or 120) or 10)
end

local function Disagreement(route, old, new, lifetime)
    if not old then return end
    if Diverges(route,old.phase+new.at-(old.time or old.at),new.phase+new.at-(new.time or new.at)) then
        new.conflictUntil = old.at + lifetime
    end
end

local function Receive(prefix, body, channel, sender)
    if not Plain(prefix,"string") or not Plain(channel,"string") or not Plain(sender,"string")
        or sender == "" or not Plain(body,"string") then return end
    if prefix ~= PREFIX then
        if not options.transitTimers or not options.transitPeers or not Clocks()
            or not (channel == "YELL" or sources[channel] and Joined(channel)) then return end
        local now = Now()
        if not now then return end
        local route, sample = Sources.Packet(prefix,body,sender,byID,now)
        if not route or sample.at < layerChanged or sample.at <= (ResetTime() or 0) then return end
        local old = route.other
        if old and old.at > sample.at then return end
        Disagreement(route,old,sample,7200)
        route.other = sample
        return
    end
    if not Sharing() or not sources[channel] or not Joined(channel) or #body > 128 then return end
    local kind, realm, id, stamp, tail = body:match("^([QT])|([^|]+)|(%d%d?)|(%d+)(.*)$")
    if realm ~= realmKey then return end
    local route, at, now = byID[tonumber(id)], tonumber(stamp), Now()
    if not route or not now or not Number(at) or at > now then return end
    if kind == "Q" then
        if tail == "" then Offer(route,channel,now,at) end
        return
    end
    local ms = tonumber(tail:match("^|(%d+)$"))
    if not Number(ms) or at < layerChanged or ms >= route.period*1000 or at <= (ResetTime() or 0) or now-at >= FRESH_FOR then return end
    local sample = LocalSample(route,now)
    if not sample or sample.at <= at then pending[channel .. route.id] = nil end
    local peer = SharedSample(route,now)
    if (sample and sample.at >= at) or (peer and peer.at >= at) then return end
    if type(clocks.shared) ~= "table" then clocks.shared = {} end
    local report = { at=at, phase=ms/1000, channel=channel }
    Disagreement(route,peer,report,FRESH_FOR)
    clocks.shared[route.id] = report
end

local function AgeLabel(age)
    if not age then return "unconfirmed" end
    if age >= 86400 then return math.floor(age / 86400) .. "d ago" end
    if age >= 3600 then return math.floor(age / 3600) .. "h ago" end
    if age >= 60 then return math.floor(age / 60) .. "m ago" end
    return "just now"
end

local function Status(dock, phase)
    if not phase then return "Watching for arrival" end
    local since = (phase - dock.arrival) % dock.route.period
    local docked = since < dock.dwell
    local seconds = math.max(1,math.ceil((docked and dock.dwell or dock.route.period) - since - .00001))
    return (docked and "Leaves in ~" or "Arrives in ~") .. Duration(seconds), docked
end

local function Near(dock, x, y, space)
    return x and dock.space == space and (x-dock.x)^2 + (y-dock.y)^2 <= RANGE^2
end

-- A rider crosses both approach points while slowing toward the berth.
-- Require the displacement between them too, so a road beside a port,
-- another route at the same tower or a single loading jump won't suffice.
local function Approach(dock, state, dx, dy, vx, vy, tick)
    local speed2 = vx*vx + vy*vy
    if speed2 < 3^2 or speed2 >= 25^2 or vx*dx + vy*dy >= 0 then
        state.start = nil
        return
    end
    local ax, ay = dx - dock.ax, dy - dock.ay
    local distance = ax*ax + ay*ay
    if distance < 20^2 and speed2 > 7.5^2 then
        if not state.start or tick-state.start > 8 or distance < state.distance then
            state.start, state.distance, state.speed = tick, distance, speed2
            state.ax, state.ay = ax, ay
        end
    end
    if not state.start then return end
    local dt = tick - state.start
    if dt > 7.5 then state.start = nil return end
    if dt < 5.5 or speed2 > state.speed * .8 then return end
    local bx, by = dx - dock.bx, dy - dock.by
    if bx*bx + by*by > 20^2 or (bx-state.ax)^2 + (by-state.ay)^2 > 16^2 then return end
    state.start = nil
    return dt - 14
end

local function Departure(dock, state, dx, dy, vx, vy, previous, tick)
    if not state.visit or tick-state.visit > 22 then return end
    local forward = (vx*dock.dx + vy*dock.dy) / math.sqrt(dock.dx^2 + dock.dy^2)
    local moving = forward > 9 and forward < 24 and forward^2 > .65*(vx*vx + vy*vy)
    local outbound = moving and state.moving == previous
    state.moving = moving and tick or nil
    if not outbound or (dx-dock.dx)^2 + (dy-dock.dy)^2 > 24^2 then return end
    state.visit = nil
    local correction = ((dx-dock.dx)*vx + (dy-dock.dy)*vy)/(vx*vx + vy*vy)
    return dock.dwell + 14 + correction
end

local function ObserveRide(unit, id, x, y, space, now, tick)
    if not x or Blocked(UnitIsDeadOrGhost,unit)
        or (unit == "player" and (Blocked(_G.IsMounted) or Blocked(IsSwimming))) then
        riders[unit] = nil
        return
    end
    local last = riders[unit]
    if not last or last.id ~= id or last.space ~= space then
        last = {id=id, space=space}
        riders[unit] = last
    end
    local dt = last.at and tick-last.at
    if dt and dt < .5 then return end
    for _, dock in ipairs(visible) do
        if Near(dock,x,y,space) then
            local state = last[dock]
            if not state then state = {} last[dock] = state end
            local dx, dy = x-dock.x, y-dock.y
            if dx*dx + dy*dy < 35^2 then state.visit = tick end
            if dt and dt <= 2 then
                local vx, vy = (x-last.x)/dt, (y-last.y)/dt
                local elapsed = Approach(dock,state,dx,dy,vx,vy,tick)
                    or Departure(dock,state,dx,dy,vx,vy,last.at,tick)
                if elapsed then
                    local _, _, age, shared = Phase(dock,now)
                    if not age or age >= FRESH_FOR or (unit == "player" and (age > 90 or shared)) then
                        Record(dock,now,unit == "player" and "Ride" or "Group ride",elapsed)
                    end
                end
            else
                state.start = nil
            end
        else
            last[dock] = nil
        end
    end
    last.x, last.y, last.at = x, y, tick
end

-- Group observations can refresh old schedules or fill missing ones.
local function ObserveGroup(now, tick)
    local size = GetNumGroupMembers and GetNumGroupMembers()
    if not Number(size) or size < 2 or not UnitGUID then return end
    local raid = IsInRaid and IsInRaid()
    if issecretvalue and issecretvalue(raid) then return end
    local prefix = raid and "raid" or "party"
    for i=1,math.min(raid and 40 or 4, raid and size or size-1) do
        local unit = prefix .. i
        local id = UnitGUID(unit)
        if Plain(id,"string") and not Blocked(_G.UnitIsUnit,unit,"player") then
            local x,y,space = Position(unit)
            ObserveRide(unit,id,x,y,space,now,tick)
        else
            riders[unit] = nil
        end
    end
end

local function WatchPlayer(x,y,space,now,tick)
    if Blocked(UnitIsDeadOrGhost,"player") or Blocked(_G.IsMounted) or Blocked(IsSwimming)
        or Blocked(IsFalling) or Blocked(IsFlying) or Blocked(UnitInVehicle,"player") or Blocked(UnitOnTaxi,"player") then
        Ride.Clear()
        riders.player = nil
        return
    end
    local ok, speed
    if GetUnitSpeed then ok, speed = pcall(GetUnitSpeed,"player") end
    local dock, elapsed = Ride.Sample(visible,x,y,space,tick,ok and Number(speed) and speed >= 0 and speed)
    if dock then Record(dock,now,"Ride",elapsed) end
    if x and #visible > 0 and (not ok or not Number(speed) or speed < 1) then
        ObserveRide("player","player",x,y,space,now,tick)
    else riders.player = nil end
end

function Transit.Tick()
    if not options.transitTimers and count == 0 then return end
    local now, tick = Now(), GetTime()
    local x, y, space
    if options.transitTimers and now then
        x, y, space = Position()
    end
    if now and count > 0 and Sources.LayerChanged(space) then
        layerChanged = now
        Sources.Invalidate()
        for _, route in ipairs(routes) do route.other, route.nextAsk = nil,nil end
    end
    local restart = now and Sources.Restart(now)
    if restart and Clocks() and restart > (ResetTime() or 0) then
        Ride.Clear()
        clocks.restartAt = restart
        for _, route in ipairs(routes) do route.other, route.nextAsk = nil,nil end
        riders, pending = {}, {}
    end
    local n = 0
    if x then
        for _, route in ipairs(routes) do
            for _, dock in ipairs(route.stops) do
                if Near(dock,x,y,space) then
                    n = n + 1
                    visible[n] = dock
                end
            end
        end
    end
    for i=n+1,count do visible[i] = nil end
    if now and options.transitTimers then WatchPlayer(x,y,space,now,tick) else Ride.Clear() end
    if n > 0 then
        for _, dock in ipairs(visible) do
            if not dock.source or dock.stale then
                ObserveGroup(now,tick)
                break
            end
        end
        for _, dock in ipairs(visible) do
            local phase, source, age, _, approximate, conflict = Phase(dock,now)
            Ask(dock.route,now,age)
            dock.status, dock.docked = Status(dock,phase)
            dock.source, dock.approximate, dock.conflict = source, approximate, conflict
            dock.observed = age and AgeLabel(age)
            dock.stale = age and age >= FRESH_FOR
            if dock.stale then dock.status = dock.status .. " · older estimate" end
        end
    elseif count > 0 then
        riders = {}
    end
    if (n > 0 or count > 0) and display then display(visible) end
    count = n
end

function Transit.SettingsChanged()
    pending = {}
    if not options.transitTimers then Ride.Clear() end
    if options.transitTimers and options.transitPeers then Sources.Register(Transit.Register) end
    for _,route in ipairs(routes) do
        if not options.transitTimers or not options.transitPeers then route.other = nil end
        route.nextAsk = nil
    end
    Transit.Tick()
end

function Transit.Mark(dock)
    local now = Now()
    if not dock or not now or not options.transitTimers or not Near(dock,Position()) then return end
    Record(dock,now,"Manual",0)
    Transit.Tick()
end

local aliases = {
    Undercity = "tirisfal glades", Orgrimmar = "durotar", ["Grom'gol"] = "stranglethorn",
    ["High Order Dock"] = "zephras isle", ["Windshapers Dock"] = "zephras isle",
    ["Skywatch Plateau"] = "mulgore", ["Steamwheedle Port"] = "steamwheedle",
    ["Powderfuse Port"] = "powderfuse", ["Rut'Theran"] = "teldrassil",
}

local function Mentions(text, name)
    return text:find(name:lower(),1,true) or aliases[name] and text:find(aliases[name],1,true)
end

-- Announcements can reach the player before the tracker is in range.
-- Match a single local route, including the previous port on a three-stop loop.
local function Announcement(_, _, message, sender)
    if not options.transitTimers or not Plain(message,"string") then return end
    local text = message:lower():gsub("’","'"):gsub("%s+"," ")
    local kind
    if text:find("zeppelin",1,true) or text:find("skycutter",1,true) then kind = "Zeppelin"
    elseif text:find("%f[%a]boat%f[%A]") or text:find("%f[%a]ship%f[%A]") or text:find("%f[%a]ferry%f[%A]") then kind = "Boat"
    else return end
    local left = text:find("has departed",1,true) or text:find("has left",1,true) or text:find("now departing",1,true)
    local skycutter = Plain(sender,"string") and sender == "Windshapers Dockmaster" and text:find("skycutter bound for mulgore",1,true)
    if not left and not skycutter and not (text:find("just arrived",1,true) or text:find("has arrived",1,true)
        or text:find("has docked",1,true) or text:find("just docked",1,true) or text:find("now docked",1,true)) then return end
    local now = Now()
    local x,y,space = Position()
    if not now or not x then return end
    local from = not left and text:match(" from (.+)")
    local match
    for _,route in ipairs(routes) do
        if route.kind == kind then
            for _,dock in ipairs(route.stops) do
                if space == dock.space and (x-dock.x)^2 + (y-dock.y)^2 <= 1200^2
                    and (from and Mentions(from,dock.origin) or not from and Mentions(text,dock.destination)) then
                    if match then return end
                    match = dock
                end
            end
        end
    end
    if not match then return end
    local _, source, age = Phase(match,now)
    if age and age < 5 and (source == "Manual" or source == "Dock announcement") then return end
    Record(match,now,"Dock announcement",left and match.dwell or 0)
    Transit.Tick()
end

function Transit.Report(kind)
    local now = Now()
    if not now then print("QuestLoom · Waiting for server time.") return end
    print("QuestLoom · Estimated dock times")
    if options.transitTimers then
        local sharing = Sharing() and "Guild and group timer sharing on." or "QuestLoom timer sharing inactive."
        print(sharing .. " Timers learn from dock calls and rides. Shift-click on arrival to correct a timer.")
    else
        print("Enable boat and zeppelin timers under Travel in QuestLoom Config to record arrivals.")
    end
    for _, route in ipairs(routes) do
        if not kind or kind == route.kind then
            local phase, source, age, _, approximate, conflict = Phase(route.stops[1],now)
            local stops = {}
            for _, dock in ipairs(route.stops) do
                stops[#stops+1] = dock.name .. (phase and " (" .. Status(dock,phase) .. ")" or "")
            end
            local detail = source and (source .. " · " .. AgeLabel(age)) or ("Every ~" .. route.interval .. " · Next arrival unknown")
            if approximate then detail = detail .. " · approximate" end
            if conflict then detail = "Conflicting observations · Watching for arrival" end
            print(route.kind .. " · " .. table.concat(stops," to ") .. " · " .. detail)
        end
    end
end

function Transit.Init(saved, settings, callback)
    account, options, display = saved, settings, callback
    if options.transitTimers == nil then options.transitTimers = true end
    if options.transitSharing == nil then options.transitSharing = true end
    local frame = CreateFrame("Frame")
    local chat = _G.C_ChatInfo
    local function Register(prefix)
        if not chat or not chat.RegisterAddonMessagePrefix then return false end
        local ok, result = pcall(chat.RegisterAddonMessagePrefix,prefix)
        local success = ok and (Plain(result,"boolean") and result or Plain(result,"number") and (result == 0 or result == 1))
        if not success and chat.IsAddonMessagePrefixRegistered then
            ok, result = pcall(chat.IsAddonMessagePrefixRegistered,prefix)
            success = ok and Plain(result,"boolean") and result
        end
        if success then frame:RegisterEvent("CHAT_MSG_ADDON") end
        return success
    end
    Transit.Register = Register
    registered = Register(PREFIX) and chat.SendAddonMessage ~= nil
    if options.transitTimers and options.transitPeers then Sources.Register(Register) end
    for _, event in ipairs({"CHAT_MSG_MONSTER_YELL","CHAT_MSG_MONSTER_SAY","CHAT_MSG_MONSTER_EMOTE",
        "CHAT_MSG_RAID_BOSS_EMOTE","RAID_BOSS_EMOTE"}) do
        frame:RegisterEvent(event)
    end
    frame:RegisterEvent("PLAYER_LEAVING_WORLD")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(self,event,...)
        if event == "CHAT_MSG_ADDON" then Receive(...)
        elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then
            riders = {}
            Ride.Transfer(event == "PLAYER_ENTERING_WORLD")
        else Announcement(self,event,...) end
    end)
    C_Timer.NewTicker(1, Transit.Tick)
end
