local _, addon = ...
local Transit = {}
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
-- alongside and a point about 90 yards along the outbound path (delta yards).
local function Dock(name, space, x, y, arrival, dwell, dx, dy)
    return { name=name, space=space, x=x, y=y, arrival=arrival, dwell=dwell, dx=dx, dy=dy }
end

local function Duration(seconds)
    if seconds < 60 then return seconds .. "s" end
    return ("%dm %02ds"):format(math.floor(seconds/60), seconds%60)
end

local routes = {}
local function Route(id, kind, period, ...)
    local route = {id=id, kind=kind, period=period, stops={...}}
    route.interval = Duration(math.floor(period + .5))
    for i, dock in ipairs(route.stops) do
        dock.route = route
        dock.destination = route.stops[i % #route.stops + 1].name
        dock.label = kind .. " to " .. dock.destination
        dock.interval = route.interval
    end
    routes[#routes+1] = route
end

Route(1, "Zeppelin", 356.28836,
    Dock("Orgrimmar", 1, 1310, -4649, 0, 60, -24, 93),
    Dock("Undercity", 0, 2074, 298, 191.14, 60, 100, -5))
Route(2, "Zeppelin", 303.46714,
    Dock("Orgrimmar", 1, 1373, -4635, 0, 60, 72, -71),
    Dock("Grom'gol", 0, -12461, 220, 138.31, 60, -65, -69))
Route(3, "Zeppelin", 335.29827,
    Dock("Undercity", 0, 2052, 230, 0, 60, -80, -53),
    Dock("Grom'gol", 0, -12399, 203, 155.98, 60, 19, -101))
Route(4, "Boat", 350.82333,
    Dock("Ratchet", 1, -1008, -3840, 0, 60, 72, -72),
    Dock("Booty Bay", 0, -14281, 584, 166.81, 60, 95, -8))
Route(5, "Boat", 486.226,
    Dock("Menethil", 0, -3711, -572, 0, 60, -30, 90),
    Dock("Southshore", 0, -1103, -552, 202.27, 60, -16, 99),
    Dock("Auberdine", 1, 6408, 826, 345.80, 59.2, 9, 94))
Route(6, "Boat", 329.31630,
    Dock("Menethil", 0, -3908, -587, 0, 60, 76, 56),
    Dock("Theramore", 1, -4019, -4739, 164, 60, 62, -68))
Route(7, "Boat", 316.25420,
    Dock("Rut'Theran", 1, 8534, 1028, 0, 60, -14, -92),
    Dock("Auberdine", 1, 6594, 757, 164.47, 60, 48, 87))
Route(8, "Boat", 317.04520,
    Dock("Feathermoon", 1, -4197, 3290, 0, 60, 0, -92),
    Dock("Forgotten Coast", 1, -4345, 2445, 119.88, 60, -99, 29))
Route(11, "Boat", 246.5,
    Dock("Stormwind", 0, -8651, 1346, 17.47, 59.64, 66, 67),
    Dock("Auberdine", 1, 6547, 943, 135.09, 60, -77, 53))
Route(12, "Zeppelin", 347,
    Dock("Windshapers Dock", 2991, 1954, 1011, 0, 29.6, 18, 92),
    Dock("Skywatch Plateau", 1, -795, 363, 182.43, 60, -65, 73))
Route(13, "Zeppelin", 353,
    Dock("High Order Dock", 2991, 1851, 566, 0, 59.2, -34, 86),
    Dock("Dalaran", 0, 546, 421, 183.95, 60, -33, 87))
Route(14, "Boat", 271.4125,
    Dock("Powderfuse Port", 0, -8236, -5799, 0, 60, -89, 18),
    Dock("Steamwheedle Port", 1, -6937, -4950, 133.44, 60, -93, -11))

local RANGE, MAX_AGE = 200, 6 * 3600
local options, account, clocks, display
local visible, previous = {}, {}
local count = 0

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
    local value = fn(...)
    return (issecretvalue and issecretvalue(value)) or value
end

local function Position()
    if not UnitPosition or Blocked(UnitOnTaxi,"player") then return end
    local ok, x, y, _, space = pcall(UnitPosition, "player")
    if ok and Number(x) and Number(y) and Number(space) and (x ~= 0 or y ~= 0) then return x, y, space end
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
    return clocks
end

local function Record(dock, now, source, elapsed)
    local route = dock.route
    local sample = { at=now, phase=dock.arrival + elapsed, source=source }
    route.sample = sample
    local saved = Clocks()
    if saved then saved[route.id] = sample end
end

-- Read only known cycles with a matching Forever period and a recent timestamp.
local function External(route)
    local n = _G.NauticusClassic
    if not n or not n.rtts or not Number(n.rtts[route.id]) or math.abs(n.rtts[route.id]-route.period) > .05 then return end
    local synced = n:GetLastSync(route.id)
    local cycle = n:GetKnownCycle(route.id)
    if Number(synced) and Number(cycle) and cycle >= 0 then return cycle, time() - synced end
end

local function Phase(route, now)
    local saved = Clocks()
    local sample = route.sample or saved and saved[route.id]
    local age = type(sample) == "table" and Number(sample.at) and now - sample.at
    local valid = age and age >= 0 and age < MAX_AGE and Number(sample.phase)
        and sample.phase >= 0 and sample.phase < route.period
    if _G.NauticusClassic then
        local ok, cycle, since = pcall(External, route)
        if ok and Number(cycle) and Number(since) and since >= 0 and since < MAX_AGE and (not valid or since < age) then
            return cycle, "Nauticus"
        end
    end
    if valid then
        local source = sample.source
        if source ~= "Manual" and source ~= "Ride" and source ~= "Dock announcement" then source = "Observation" end
        return sample.phase + age, source
    end
end

local function Status(dock, phase)
    if not phase then return "ETA unknown" end
    local since = (phase - dock.arrival) % dock.route.period
    local docked = since < dock.dwell
    local seconds = math.ceil((docked and dock.dwell or dock.route.period) - since)
    return (docked and "Leaves in ~" or "Arrives in ~") .. Duration(seconds), docked
end

local function Near(dock, x, y, space)
    return x and dock.space == space and (x-dock.x)^2 + (y-dock.y)^2 <= RANGE^2
end

-- Require a recent visit to the berth and sustained outbound movement
-- through the measured departure point, roughly 14 seconds after departure.
local function ObserveRide(dock, x, y, now, tick)
    local dx, dy = x-dock.x, y-dock.y
    if dx*dx + dy*dy < 35^2 then dock.visit = now end
    if not dock.visit or now-dock.visit > 22 or not previous.x or previous.space ~= dock.space then return end
    local dt = tick - previous.at
    if dt < .5 or dt > 2 then return end
    local vx, vy = (x-previous.x)/dt, (y-previous.y)/dt
    local forward = (vx*dock.dx + vy*dock.dy) / math.sqrt(dock.dx^2 + dock.dy^2)
    local moving = forward > 9 and forward < 24 and forward^2 > .65*(vx*vx + vy*vy)
    local outbound = moving and dock.moving == previous.at
    dock.moving = moving and tick or nil
    if not outbound or (dx-dock.dx)^2 + (dy-dock.dy)^2 > 24^2 then return end
    if Blocked(_G.IsMounted) or Blocked(IsSwimming) or Blocked(UnitIsDeadOrGhost,"player") then return end
    local sample = dock.route.sample
    if not sample or now-sample.at > 90 then
        local correction = ((dx-dock.dx)*vx + (dy-dock.dy)*vy)/(vx*vx + vy*vy)
        Record(dock, now, "Ride", dock.dwell + 14 + correction)
    end
    dock.visit = nil
end

function Transit.Tick()
    if not options.transitTimers and count == 0 then return end
    local now, tick = Now(), GetTime()
    local x, y, space
    if options.transitTimers and now then
        x, y, space = Position()
    end
    local n = 0
    if x then
        for _, route in ipairs(routes) do
            for _, dock in ipairs(route.stops) do
                if Near(dock,x,y,space) then
                    ObserveRide(dock,x,y,now,tick)
                    n = n + 1
                    local phase, source = Phase(route,now)
                    dock.status, dock.docked = Status(dock,phase)
                    dock.source = source
                    visible[n] = dock
                end
            end
        end
    end
    previous.x, previous.y, previous.space, previous.at = x, y, space, tick
    for i=n+1,count do visible[i] = nil end
    if (n > 0 or count > 0) and display then display(visible) end
    count = n
end

function Transit.Mark(dock)
    local now = Now()
    if not dock or not now or not options.transitTimers or not Near(dock,Position()) then return end
    Record(dock,now,"Manual",0)
    Transit.Tick()
end

local function Announcement(_, _, message)
    if not options.transitTimers or not Plain(message,"string") then return end
    local text = message:lower()
    if not text:find("just arrived",1,true) then return end
    if not text:find("zeppelin",1,true) and not text:find("skycutter",1,true) then return end
    local now = Now()
    local x,y,space = Position()
    if not now or not x then return end
    for _,route in ipairs(routes) do
        if route.kind == "Zeppelin" then
            for _,dock in ipairs(route.stops) do
                local destination = dock.destination
                if destination == "High Order Dock" or destination == "Windshapers Dock" then destination = "Zephras Isle"
                elseif destination == "Skywatch Plateau" then destination = "Mulgore" end
                if Near(dock,x,y,space) and text:find(destination:lower(),1,true) then
                    Record(dock,now,"Dock announcement",0)
                    Transit.Tick()
                    return
                end
            end
        end
    end
end

function Transit.Report(kind)
    local now = Now()
    if not now then print("QuestLoom · Waiting for server time.") return end
    print("QuestLoom · Estimated dock times")
    if options.transitTimers then
        print("Click the destination in the tracker as the vessel docks to start its timer. Shift-click on arrival to correct it.")
    else
        print("Enable boat and zeppelin timers under Travel in QuestLoom Config to record arrivals.")
    end
    for _, route in ipairs(routes) do
        if not kind or kind == route.kind then
            local phase = Phase(route,now)
            local stops = {}
            for _, dock in ipairs(route.stops) do
                stops[#stops+1] = dock.name .. (phase and " (" .. Status(dock,phase) .. ")" or "")
            end
            print(route.kind .. " · " .. table.concat(stops," to ") .. (phase and "" or " · Every ~" .. route.interval .. " · Next arrival unknown"))
        end
    end
end

function Transit.Init(saved, settings, callback)
    account, options, display = saved, settings, callback
    if options.transitTimers == nil then options.transitTimers = true end
    local frame = CreateFrame("Frame")
    for _, event in ipairs({"CHAT_MSG_MONSTER_YELL","CHAT_MSG_MONSTER_SAY","CHAT_MSG_MONSTER_EMOTE"}) do
        frame:RegisterEvent(event)
    end
    frame:SetScript("OnEvent", Announcement)
    C_Timer.NewTicker(1, Transit.Tick)
end
