local _, addon = ...
local Ride = {}
addon.TransitRide = Ride

-- Sample at the normal transit tick. Keep a single short-lived journey
-- across zone transfers, never a trail of player coordinates.
local previous, underway, run, still, loading
function Ride.Clear()
    previous, underway, run, still, loading = nil,nil,nil,nil,nil
end

function Ride.InTransit()
    return loading or underway ~= nil or run ~= nil
end

function Ride.Transfer(entering)
    previous, run, still = nil,nil,nil
    loading = not entering
end

local function Distance(dock, x, y)
    return (x-dock.x)^2 + (y-dock.y)^2
end

local function Outbound(docks, start, x, y)
    local dx, dy = x-start.x, y-start.y
    local distance = dx*dx + dy*dy
    if distance < 18^2 then return end
    local match
    for _,dock in ipairs(docks) do
        local dot = dx*dock.dx + dy*dock.dy
        if Distance(dock,start.x,start.y) <= 32^2 and dot > 0
            and dot^2 >= .72*distance*(dock.dx^2 + dock.dy^2) then
            if match then return end
            match = dock
        end
    end
    return match
end

local function Finish(trip, p, carried, speed)
    local dock = trip.dock
    local remaining = trip.expected-p.tick
    if remaining < -18 then underway = nil return end
    if remaining > 18 or p.space ~= dock.space or Distance(dock,p.x,p.y) > 60^2 then return end
    if carried then
        trip.incoming = (trip.incoming or 0)+1
        trip.stop = nil
    elseif speed < 1 and trip.incoming and trip.incoming >= 2 and Distance(dock,p.x,p.y) < 32^2 then
        trip.stop = trip.stop or p.tick
        if p.tick-trip.stop >= 2 then
            underway = nil
            return dock, p.tick-trip.stop
        end
    else
        trip.stop = nil
    end
end

function Ride.Sample(docks, x, y, space, tick, own)
    if loading then return end
    if not x or not own then Ride.Transfer(true) return end
    if underway and (tick > underway.expected+18 or (space ~= underway.dock.space and space ~= underway.origin)) then
        Ride.Clear()
    end
    if not underway and #docks == 0 then previous, run, still = nil,nil,nil return end
    local last = previous
    if last and tick-last.tick < .5 then return end
    local p = {x=x,y=y,space=space,tick=tick}
    previous = p
    if not last or space ~= last.space or tick-last.tick > 2 then
        if underway and #docks > 0 and space == underway.dock.space and Distance(underway.dock,x,y) > 400^2 then
            underway = nil
        end
        still, run = nil,nil
        if underway then underway.incoming, underway.stop = nil,nil end
        return
    end
    local speed = math.sqrt((x-last.x)^2+(y-last.y)^2)/(tick-last.tick)
    if speed > 45 then Ride.Clear() return end
    local carried = speed >= own + 2.25
    if underway then return Finish(underway,p,carried,speed) end
    if not carried then
        run = nil
        still = speed < 1 and own < 1 and (still or last.tick) or nil
        return
    end
    if not run then
        run = last
        run.stationary = still and last.tick-still >= 2
        run.samples = 0
        still = nil
    end
    run.samples = run.samples+1
    if run.samples < 3 then return end
    local dock = Outbound(docks,run,x,y)
    if not dock then return end
    local elapsed = tick-run.tick
    local duration = (dock.nextDock.arrival-dock.arrival-dock.dwell) % dock.route.period
    underway = {origin=space, dock=dock.nextDock, expected=run.tick+duration}
    local known = run.stationary
    run = nil
    -- Boarding late can identify a journey, but only settling at the
    -- expected destination can time it without a stationary start.
    if known then return dock,dock.dwell+elapsed end
end
