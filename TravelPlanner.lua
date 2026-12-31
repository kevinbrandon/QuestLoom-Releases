local _, addon = ...
local Planner = {}
addon.TravelPlanner = Planner

local Context = {}
Context.__index = Context

local BOARD_SECONDS, HEARTH_SECONDS = 8, 18
local MIN_SAVINGS, MAX_LEGS = 20, 8
local MAX_LABELS = 64
local HUB_YARDS = 240
local KEEP_HEARTH_SECONDS = 180
local EMPTY = {}

local function finite(value)
    return type(value) == "number" and value >= 0 and value < math.huge
end

local function weakKeys()
    return setmetatable({}, { __mode = "k" })
end

local function addTo(index, key, entry)
    local list = index[key]
    if not list then list = {} index[key] = list end
    list[#list + 1] = entry
end

local function cheaper(a, b)
    if a.fare ~= b.fare then return a.fare < b.fare end
    return a.seconds < b.seconds
end

-- Sorted by price, with strictly improving travel times. A costlier option
-- with an equal or longer ETA cannot improve any later decision.
local function frontier(list)
    table.sort(list, cheaper)
    local write, fastest = 0, math.huge
    for i = 1, #list do
        local option = list[i]
        if option.seconds < fastest then
            write, fastest = write + 1, option.seconds
            list[write] = option
        end
    end
    for i = #list, write + 1, -1 do list[i] = nil end
    return list
end

-- Each directed edge is one ticket actually offered at the boarding master.
-- The native taxi service may make intermediate stops on that ticket.
function Planner.BuildContext(snapshot, money, groundWalk, inRegion)
    local self = setmetatable({
        walk = groundWalk or addon.Router.TravelSeconds, money = finite(money) and money or 0,
        origins = {}, incoming = {}, landings = {},
        arrivals = weakKeys(), fastest = weakKeys(), exits = weakKeys(), approaches = weakKeys(),
    }, Context)
    local nodes = snapshot and snapshot.nodes or {}
    if inRegion then
        local localNodes = {}
        for id, node in pairs(nodes) do
            if inRegion(node) then localNodes[id] = node end
        end
        nodes = localNodes
    end
    for id, row in pairs(snapshot and snapshot.edges or {}) do
        local station = nodes[id]
        if station and station.known == true and station.continentID then
            local usable = false
            for destID, trip in pairs(row) do
                local dest = nodes[destID]
                if dest and dest ~= station and dest.known == true and dest.continentID == station.continentID
                    and finite(trip.seconds) and trip.seconds > 0 and finite(trip.fare) and trip.fare <= self.money then
                    local ticket = {
                        from = station, to = dest, seconds = BOARD_SECONDS + trip.seconds,
                        fare = trip.fare, estimated = trip.measured ~= true,
                    }
                    if not self.incoming[dest] then addTo(self.landings, dest.continentID, dest) end
                    addTo(self.incoming, dest, ticket)
                    usable = true
                end
            end
            if usable then addTo(self.origins, station.continentID, station) end
        end
    end
    return self
end

-- Reverse search starts with the ground exit at each landing station. For
-- a given station, a slower label only survives if it costs less copper.
-- Each retained tail describes real directed tickets all the way to the exit.
local function precedes(a, b)
    return a.seconds < b.seconds or (a.seconds == b.seconds and a.fare < b.fare)
end

local function push(heap, label)
    local i = #heap + 1
    while i > 1 do
        local parent = math.floor(i / 2)
        if not precedes(label, heap[parent]) then break end
        heap[i], i = heap[parent], parent
    end
    heap[i] = label
end

local function pop(heap)
    local first, last = heap[1], heap[#heap]
    heap[#heap] = nil
    if #heap > 0 then
        local i = 1
        while 2 * i <= #heap do
            local child = 2 * i
            if heap[child + 1] and precedes(heap[child + 1], heap[child]) then child = child + 1 end
            if not precedes(heap[child], last) then break end
            heap[i], i = heap[child], child
        end
        heap[i] = last
    end
    return first
end

local function seedLandings(self, to)
    local ground = self.exits[to]
    if not ground then
        ground = {}
        for _, dest in ipairs(self.landings[to.continentID]) do ground[dest] = self.walk(dest, to) end
        self.exits[to] = ground
    end
    local heap = {}
    for dest, seconds in pairs(ground) do push(heap, {station = dest, fare = 0, seconds = seconds, hops = 0}) end
    return heap, ground
end

-- Most repeated sort comparisons need only a fastest time. A single-label
-- Dijkstra search provides the unconstrained lower bound and its fare. The
-- full fare/time frontier is only needed when that itinerary is too costly.
function Context:Fastest(to)
    local cached = self.fastest[to]
    if cached then return cached end
    local heap, ground = seedLandings(self, to)
    local result, queued = {}, {}
    while #heap > 0 do
        local best = pop(heap)
        local dest = best.station
        if not result[dest] then
            result[dest] = best
            for _, ticket in ipairs(self.incoming[dest] or {}) do
                local station, elapsed = ticket.from, best.seconds + ticket.seconds
                if not result[station] and elapsed < (queued[station] or ground[station] or math.huge) then
                    queued[station] = elapsed
                    push(heap, { station = station, seconds = elapsed, fare = best.fare + ticket.fare, ticket = ticket })
                end
            end
        end
    end
    self.fastest[to] = result
    return result
end

function Context:Arrivals(to)
    local cached = self.arrivals[to]
    if cached then return cached end
    local heap, ground = seedLandings(self, to)
    local result, bestFare, pending = {}, {}, {}
    while #heap > 0 do
        local label = pop(heap)
        local dest, fare = label.station, label.fare
        local tails = result[dest]
        -- Cap an exceptional station frontier to keep a redraw bounded, but
        -- always propagate free paths (including the direct walking exit).
        if fare < (bestFare[dest] or math.huge) and (not tails or #tails < MAX_LABELS or fare == 0) then
            bestFare[dest] = fare
            if label.ticket then addTo(result, dest, label) end
            for _, ticket in ipairs(self.incoming[dest] or {}) do
                local station = ticket.from
                local totalFare, elapsed = fare + ticket.fare, label.seconds + ticket.seconds
                if totalFare <= self.money and totalFare < (bestFare[station] or math.huge)
                    and elapsed < (ground[station] or math.huge) then
                    local queued = pending[station]
                    if not queued then queued = {} pending[station] = queued end
                    if elapsed < (queued[totalFare] or math.huge) then
                        queued[totalFare] = elapsed
                        push(heap, { station = station, fare = totalFare, seconds = elapsed, ticket = ticket,
                            hops = label.hops + 1, last = label.last or ticket.to,
                            walkAfter = label.walkAfter or label.seconds,
                            estimated = ticket.estimated or label.estimated == true })
                    end
                end
            end
        end
    end
    self.arrivals[to] = result
    return result
end

function Context:Approaches(from)
    local cached = self.approaches[from]
    if cached then return cached end
    local result = {}
    for _, origin in ipairs(self.origins[from.continentID]) do
        result[origin] = self.walk(from, origin)
    end
    self.approaches[from] = result
    return result
end

local function hasFlights(self, from, to)
    return from and to and from.continentID == to.continentID and self.origins[from.continentID]
end

-- Even a free, instantaneous flight needs boarding time and a walk between
-- the pickup and a station. Ignore ticket direction beyond the first/last
-- station so this always underestimates the cost of using a taxi.
local function StationBound(stop, stations)
    if not stations then return math.huge end
    local nearest = math.huge
    for _, station in ipairs(stations) do
        if not station.worldX or not station.worldY then return 0 end
        local dx, dy = stop.worldX - station.worldX, stop.worldY - station.worldY
        nearest = math.min(nearest, dx * dx + dy * dy)
    end
    return BOARD_SECONDS + math.sqrt(nearest) / 7
end

function Context:PickupFlightBounds(stop)
    if self.walk ~= addon.Router.TravelSeconds or not stop.worldX or not stop.worldY then return 0, 0 end
    return StationBound(stop, self.landings[stop.continentID]), StationBound(stop, self.origins[stop.continentID])
end

function Context:TravelSeconds(from, to)
    local baseline, source = self.walk(from, to)
    if not baseline or baseline < MIN_SAVINGS + BOARD_SECONDS or not hasFlights(self, from, to) then
        return baseline, source
    end
    local fastest, fare, unaffordable = baseline, 0, math.huge
    local approaches = self:Approaches(from)
    for origin, tail in pairs(self:Fastest(to)) do
        local approach = approaches[origin]
        if approach and tail.ticket then
            local elapsed = approach + tail.seconds
            if tail.fare > self.money then
                unaffordable = math.min(unaffordable, elapsed)
            elseif elapsed < fastest or (elapsed == fastest and tail.fare < fare) then
                fastest, fare = elapsed, tail.fare
            end
        end
    end
    if unaffordable < fastest and baseline - unaffordable >= MIN_SAVINGS then
        for origin, tails in pairs(self:Arrivals(to)) do
            local approach = approaches[origin]
            if approach then
                local tail = tails[1]
                local elapsed = approach + tail.seconds
                if elapsed < fastest or (elapsed == fastest and tail.fare < fare) then
                    fastest, fare = elapsed, tail.fare
                end
            end
        end
    end
    if baseline - fastest >= MIN_SAVINGS then return fastest, "Flight path", fare end
    return baseline, source
end

-- Additional fare/time alternatives are needed for the itinerary: the
-- cheapest ticket may leave enough copper for a more important later flight.
function Context:Choices(from, to, walk)
    local choices = { { seconds = walk, fare = 0 } }
    if walk >= MIN_SAVINGS + BOARD_SECONDS and hasFlights(self, from, to) then
        local approaches = self:Approaches(from)
        for origin, tails in pairs(self:Arrivals(to)) do
            local approach = approaches[origin]
            if approach then
                for _, tail in ipairs(tails) do
                    local elapsed = approach + tail.seconds
                    if walk - elapsed >= MIN_SAVINGS then
                        choices[#choices + 1] = { seconds = elapsed, fare = tail.fare, tail = tail }
                    end
                end
            end
        end
    end
    return frontier(choices)
end

local function appendStates(result, prior, choices, money)
    for _, state in ipairs(prior) do
        for _, choice in ipairs(choices) do
            local fare = state.fare + choice.fare
            if fare > money then break end
            result[#result + 1] = {
                seconds = state.seconds + choice.seconds, fare = fare, prior = state, choice = choice,
            }
        end
    end
end

-- Worst-case fare/time frontiers can grow exponentially. Retain both extremes
-- plus evenly spaced Pareto alternatives if a stage exceeds the UI budget.
local function bounded(states)
    frontier(states)
    if #states <= MAX_LABELS then return states end
    local samples = {}
    for i = 1, MAX_LABELS do
        samples[i] = states[1 + math.floor((i - 1) * (#states - 1) / (MAX_LABELS - 1))]
    end
    return samples
end

-- Compare complete, affordable itineraries. Preserve the cooldown when a
-- flight lands by the inn, without giving up a faster ride on another leg.
local function preferFlight(free, used, home)
    if free.seconds - used.seconds > KEEP_HEARTH_SECONDS then return false end
    while used.choice do
        local ride, alternative = free.choice, used.choice
        if alternative.hearth then
            if alternative.tail or not ride.tail or addon.Router.Distance(ride.tail.last, home) > HUB_YARDS then
                return false
            end
        elseif ride.seconds > alternative.seconds then
            return false
        end
        free, used = free.prior, used.prior
    end
    return true
end

local function planLegs(start, route, context, home, limit)
    local from, legs, free, used = start, {}, { { fare = 0, seconds = 0 } }, {}
    for index = 1, math.min(#route, limit) do
        local to = route[index]
        local walk = context.walk(from, to)
        legs[index] = { from = from, to = to, walk = walk }
        local regular = walk and context:Choices(from, to, walk) or { { fare = 0, seconds = 0 } }
        local nextFree, nextUsed = {}, {}
        appendStates(nextFree, free, regular, context.money)
        appendStates(nextUsed, used, regular, context.money)
        local onward = walk and home and context.walk(home, to)
        if onward then
            local hearth = {}
            for _, choice in ipairs(context:Choices(home, to, onward)) do
                local via = HEARTH_SECONDS + choice.seconds
                if walk - via >= MIN_SAVINGS then
                    hearth[#hearth + 1] = { seconds = via, fare = choice.fare, tail = choice.tail, hearth = home }
                end
            end
            appendStates(nextUsed, free, hearth, context.money)
        end
        free, used = bounded(nextFree), bounded(nextUsed)
        from = addon.Router.Exit(to)
    end
    -- Spend the one currently ready Hearthstone only for a material net gain
    -- over the best affordable plan that preserves it.
    local best = free[#free]
    local viaHome = used[#used]
    if viaHome and best.seconds - viaHome.seconds >= MIN_SAVINGS and not preferFlight(best, viaHome, home) then
        best = viaHome
    end
    for i = #legs, 1, -1 do
        legs[i].choice, best = best.choice, best.prior
    end
    return legs
end

-- Only the advice window needs repricing. The router already compares the
-- changed walking legs, including those beyond this window.
function Planner.FirstStopTransportAdjustment(start, route, context, home)
    if not home and not next(context.origins) then return end
    local function credit(stops)
        local saved = 0
        for _, leg in ipairs(planLegs(start, stops, context, home, MAX_LEGS)) do
            if leg.walk then saved = saved + leg.walk - leg.choice.seconds end
        end
        return saved
    end
    local baseline, moved = nil, {}
    return function(index)
        baseline = baseline or credit(route)
        moved[1] = route[index]
        for i = 2, math.min(#route, MAX_LEGS) do
            moved[i] = route[i <= index and i - 1 or i]
        end
        return credit(moved) - baseline
    end
end

-- Shopping detours on a teleport leg start at the inn. A flight may
-- precede this leg, so the first travel advisory alone is insufficient.
function Planner.HearthLeg(start, route, context, home)
    if not home or not context then return end
    for index, leg in ipairs(planLegs(start, route, context, home, MAX_LEGS)) do
        if leg.choice.hearth then return index end
    end
end

function Planner.Plan(start, route, context, home)
    if not start or not context or #route == 0 then return end
    if not home and not next(context.origins) then return end
    local legs = planLegs(start, route, context, home, MAX_LEGS)
    -- Keep every transport leg from the same fare and cooldown budget.
    local advice
    for i = #legs, 1, -1 do
        local leg = legs[i]
        local choice = leg.choice
        local tail = choice.tail
        local ticket = tail and tail.ticket
        if choice.tail or choice.hearth then
            advice = { kind = choice.hearth and "hearth" or "flight", index = i, nextTravel = advice,
                name = choice.hearth and choice.hearth.name or ticket.to.name,
                from = ticket and ticket.from, to = ticket and ticket.to, fare = choice.fare,
                estimated = tail and tail.estimated, hops = tail and tail.hops, finalTo = tail and tail.last,
                firstFare = ticket and ticket.fare, walkAfter = tail and tail.walkAfter,
                walk = leg.walk, via = choice.seconds,
                savings = leg.walk - choice.seconds }
        end
    end
    return advice
end

-- The vendor planner supplies an explicit comparison window with the same
-- quest visits and onward leg in both itineraries.
function Planner.RouteTime(start, stops, context, home)
    local legs = planLegs(start, stops, context, home, #stops)
    local seconds = 0
    for _, leg in ipairs(legs) do
        if not leg.walk then return end
        seconds = seconds + leg.choice.seconds
    end
    return seconds
end

-- Add a single located visit to the cheapest remaining leg while preserving
-- the pickup, objective, hand-in, and next pickup order of a known chain.
local function PlaceVisit(stops, after, point, travel)
    local slot, cost
    for index = after, #stops do
        local from, to = addon.Router.Exit(stops[index]), stops[index + 1]
        local approach = travel(from, point)
        local onward = not to and 0 or travel(point, to)
        local direct = not to and 0 or travel(from, to)
        if approach and onward and direct then
            local extra = approach + onward - direct
            if not cost or extra < cost then slot, cost = index + 1, extra end
        end
    end
    if slot then table.insert(stops, slot, point) end
    return slot
end

function Planner.AddFollowUpVisits(stops, followUps)
    if not next(followUps) then return true end
    local travel, original = addon.Router.AccessibleJourney, {unpack(stops)}
    for _, stop in ipairs(original) do
        local chain = followUps[stop]
        if chain then
            local at = 1
            while stops[at] ~= stop do at = at + 1 end
            for _, visit in ipairs(chain) do
                at = at + 1
                table.insert(stops, at, visit.start)
                if visit.target then
                    at = PlaceVisit(stops, at, visit.target, travel)
                    if not at then return false end
                end
                at = PlaceVisit(stops, at, visit.finish, travel)
                if not at then return false end
            end
        end
    end
    return true
end

function Planner.InHub(hub, point)
    local router = addon.Router
    return hub and point and hub.continentID and hub.continentID == point.continentID
        and hub.worldX and hub.worldY and point.worldX and point.worldY
        and router.Distance(hub, point) <= HUB_YARDS and router.AccessibleJourney(hub, point)
end

function Planner.AddHubReturn(stops, candidates, hub)
    local after, destination
    for index, stop in ipairs(stops) do
        if Planner.InHub(hub, stop) then after, destination = nil, nil end
        for _, id in ipairs(stop.questIDs or EMPTY) do
            local objective = candidates[id]
            if objective and objective.kind == "objective" and Planner.InHub(hub, objective.xpTurnIn) then
                after, destination = index, objective.xpTurnIn
            end
        end
    end
    -- Batch later turn-ins into an existing visit when its timing allows.
    if after then table.insert(stops, after + 1, destination) end
    return stops
end

function Planner.PromoteChainHandIn(start, route, candidates, context, home, findFollowUps)
    local first = route[1]
    if not first or first.kind ~= "objective" or first.fieldStep or first.xpQuick then return end
    local window, ready = {}, {}
    for index = 1, math.min(#route, MAX_LEGS) do
        local stop = route[index]
        if stop.difficultyTier ~= first.difficultyTier or stop.continentID ~= start.continentID then break end
        window[index] = stop
        if stop.turnInCount > 0 and stop.turnInCount == #stop.questIDs then ready[#ready + 1] = stop end
    end
    if #ready == 0 then return end
    local chains = findFollowUps(ready)
    if not next(chains) then return end
    local baseline = {unpack(window)}
    if not Planner.AddFollowUpVisits(baseline, chains) then return end
    local bestIndex, bestSaving = nil, MIN_SAVINGS
    for index = 2, #window do
        local stop = window[index]
        -- If another stop lies beyond the preview, preserve the connection
        -- to it by keeping the preview's final stop in both orders.
        if chains[stop] and (index < #window or #window == #route) then
            local candidate = {unpack(window)}
            table.insert(candidate, 1, table.remove(candidate, index))
            if Planner.AddFollowUpVisits(candidate, chains) then
                local ordinary = Planner.AddHubReturn({unpack(baseline)}, candidates, stop)
                local bundled = Planner.AddHubReturn(candidate, candidates, stop)
                local original = Planner.RouteTime(start, ordinary, context, home)
                local seconds = Planner.RouteTime(start, bundled, context, home)
                local saving = seconds and original and original - seconds
                if saving and saving > bestSaving then bestIndex, bestSaving = index, saving end
            end
        end
    end
    if bestIndex then
        first.xpRoutePlan = nil
        local promoted = table.remove(route, bestIndex)
        promoted.chainTravelSaved = bestSaving
        table.insert(route, 1, promoted)
    end
end

if addon.Profiler then
    Planner.BuildContext = addon.Profiler.Wrap("Index flight network", Planner.BuildContext)
    Planner.Plan = addon.Profiler.Wrap("Plan flight and hearth travel", Planner.Plan)
    Planner.PromoteChainHandIn = addon.Profiler.Wrap("Compare quest chain travel", Planner.PromoteChainHandIn)
end
