local _, addon = ...
local Planner = {}
addon.TravelPlanner = Planner

local Context = {}
Context.__index = Context

local BOARD_SECONDS, HEARTH_SECONDS = 8, 18
local MIN_SAVINGS, MAX_LEGS = 20, 8
local MAX_LABELS = 64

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
function Planner.BuildContext(snapshot, money, groundWalk)
    local self = setmetatable({
        walk = groundWalk or addon.Router.TravelSeconds, money = finite(money) and money or 0,
        origins = {}, incoming = {}, landings = {}, unknownByMap = {},
        arrivals = weakKeys(), fastest = weakKeys(), exits = weakKeys(), approaches = weakKeys(),
    }, Context)
    local nodes = snapshot and snapshot.nodes or {}
    for _, node in pairs(nodes) do
        if node.known ~= true and node.mapID then addTo(self.unknownByMap, node.mapID, node) end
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

local function planLegs(start, route, context, home)
    local from, legs, free, used = start, {}, { { fare = 0, seconds = 0 } }, {}
    for index = 1, math.min(#route, MAX_LEGS) do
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
    if #used > 0 and best.seconds - used[#used].seconds >= MIN_SAVINGS then best = used[#used] end
    for i = #legs, 1, -1 do
        legs[i].choice, best = best.choice, best.prior
    end
    return legs
end

local function discovery(context, legs, index, from, to, walk)
    if not walk then return end
    local best
    local function check(mapID)
        for _, station in ipairs(context.unknownByMap[mapID] or {}) do
            local approach = context.walk(from, station)
            local onward = approach and context.walk(station, to)
            if onward then
                -- Price the actual extra walk and time to talk to the master.
                local detour = math.max(0, approach + onward - walk) + 4
                local possible = station.known == nil
                local future
                if detour <= 16 then
                    for j = index + 1, #legs do
                        local later = legs[j].to
                        if later.mapID == station.mapID then
                            local nearby = context.walk(station, later)
                            if nearby and nearby <= 28 then future = j break end
                        end
                    end
                end
                local limit = (possible and 6 or 9) + (future and 7 or 0)
                if detour <= limit then
                    local score = detour + approach * .005 + (possible and 4 or 0) - (future and 3 or 0)
                    if not best or score < best.score then
                        best = { kind = "discover", station = station, index = index, name = station.name,
                            possible = possible, detour = detour, futureIndex = future, savings = 0,
                            walk = walk, via = walk + detour, score = score }
                    end
                end
            end
        end
    end
    check(from.mapID)
    if to.mapID ~= from.mapID then check(to.mapID) end
    return best
end

function Planner.Plan(start, route, context, home)
    if not start or not context or #route == 0 then return end
    if not home and not next(context.origins) and not next(context.unknownByMap) then return end
    local legs = planLegs(start, route, context, home)
    for i, leg in ipairs(legs) do
        local choice = leg.choice
        local tail = choice.tail
        local ticket = tail and tail.ticket
        if not choice.hearth and next(context.unknownByMap) then
            local walkTo = ticket and ticket.from or leg.to
            local walk = ticket and context:Approaches(leg.from)[walkTo] or leg.walk
            local suggestion = discovery(context, legs, i, leg.from, walkTo, walk)
            if suggestion then
                if ticket then
                    suggestion.from, suggestion.to, suggestion.finalTo = ticket.from, ticket.to, tail.last
                    suggestion.hops, suggestion.walkAfter = tail.hops, tail.walkAfter
                    suggestion.fare = tail.fare
                end
                return suggestion
            end
        end
        if choice.tail or choice.hearth then
            return { kind = choice.hearth and "hearth" or "flight", index = i,
                name = choice.hearth and choice.hearth.name or ticket.to.name,
                from = ticket and ticket.from, to = ticket and ticket.to, fare = choice.fare,
                estimated = tail and tail.estimated, hops = tail and tail.hops, finalTo = tail and tail.last,
                firstFare = ticket and ticket.fare, walkAfter = tail and tail.walkAfter,
                walk = leg.walk, via = choice.seconds,
                savings = leg.walk - choice.seconds }
        end
    end
end
