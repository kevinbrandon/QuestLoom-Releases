local Q = {}
assert(loadfile("Router.lua"))("QuestLoom", Q)
assert(loadfile("TravelPlanner.lua"))("QuestLoom", Q)
local planner = Q.TravelPlanner
local function point(x, mapID)
    return { x = x, y = .5, worldX = x, worldY = 0, continentID = 1, mapID = mapID or 1 }
end
local function station(x, id, known)
    local p = point(x)
    p.id, p.name, p.known = id, "Station " .. id, known
    return p
end
local function walk(a, b)
    if a and b and a.continentID == b.continentID then return math.abs(a.x - b.x), "Test road" end
end
local function ticket(time, fare, measured)
    return { seconds = time, fare = fare, measured = measured }
end
local function makePass(nodes, edges, purse, walker)
    return planner.BuildContext({ nodes = nodes, edges = edges }, purse, walker or walk)
end

local a, b, c, d = station(0, 1, true), station(200, 2, true), station(800, 3, true), station(1100, 4, true)
local nodes = { a, b, c, d }
local start, to = point(2), point(810)
local pass = makePass(nodes, { [1] = { [3] = ticket(101, 7, false), [4] = ticket(42, 40, true) } }, 10)
do
    local goal, solo = point(500), point(-150)
    goal.kind, solo.kind = "objective", "objective"
    solo.turnInCount, solo.difficultyTier = 0, 3
    local route = {goal, solo}
    local function compare(home)
        local adjust = planner.FirstStopTransportAdjustment(a, route, planner.BuildContext(), home)
        Q.Router.LeadWithLocalObjective(route, a, function() return false end, adjust)
        return route[1]
    end
    assert(compare(solo) == goal, "Hearthing back to the solo objective beats doing it first")
    assert(compare(nil) == solo, "Without a ready stone the same detour saves time")
end
local seconds, source, quotedFare = pass:TravelSeconds(start, to)
assert(seconds == 121 and source == "Flight path" and quotedFare == 7, "Quote the fare for the timed trip")
local first = assert(planner.Plan(start, { to }, pass))
assert(first.kind == "flight" and first.from == a and first.to == c and first.fare == 7 and first.estimated)
assert(first.savings == 687 and first.via == seconds and first.walkAfter == 10)
assert(pass:TravelSeconds(to, start) == 808, "A purchased direction does not imply its reverse")
assert(pass:TravelSeconds(start, point(20)) == 18, "A short walk wins")
local noMoney = makePass(nodes, { [1] = { [3] = ticket(70, 1, true) } }, nil)
assert(not planner.Plan(start, { to }, noMoney))
local connecting = { [1] = { [2] = ticket(12, 5, true), [3] = ticket(100, 2, true) },
    [2] = { [3] = ticket(16, 6, false) } }
do
    local scoped = planner.BuildContext({nodes=nodes, edges=connecting}, 11, walk, function(node) return node ~= b end)
    local localFlight = assert(planner.Plan(a, {c}, scoped))
    assert(localFlight.hops == 1 and localFlight.to == c, "Skip a faster connection outside the planning region")
end
local transferPass = makePass(nodes, connecting, 11)
local transfer = assert(planner.Plan(a, {c}, transferPass))
assert(transferPass:TravelSeconds(a, c) == 44 and transfer.via == 44)
assert(transfer.hops == 2 and transfer.from == a and transfer.to == b and transfer.finalTo == c
    and transfer.firstFare == 5 and transfer.fare == 11 and transfer.estimated and transfer.walkAfter == 0,
    "Walk to the correct departure, pay and board for each separate ticket")
local cheaperPass = makePass(nodes, connecting, 9)
local directTicket = assert(planner.Plan(a, {c}, cheaperPass))
assert(select(3, cheaperPass:TravelSeconds(a, c)) == 2)
assert(cheaperPass:TravelSeconds(a, c) == 108 and directTicket.hops == 1 and directTicket.via == 108
    and directTicket.firstFare == 2, "Fall back to the affordable route when two individually affordable tickets exceed the purse")
local missing = makePass(nodes, { [1] = { [3] = ticket(nil, 0, false), [2] = ticket(30, nil, true) } }, 10)
assert(not planner.Plan(start, { to }, missing), "An unpriced or untimed ticket cannot win")
local freePass = makePass(nodes, { [1] = { [3] = ticket(70, 0, true) } }, 0)
assert(planner.Plan(start, { to }, freePass).estimated == false)
local elsewhere = point(10)
elsewhere.continentID = 8
assert(not pass:TravelSeconds(elsewhere, to) and not planner.Plan(elsewhere, {to}, pass))
local calls = 0
local memo = makePass(nodes, { [1] = { [3] = ticket(100, 5, true), [4] = ticket(60, 1, true) },
    [2] = { [3] = ticket(55, 5, true) } }, 10, function(left, right)
    calls = calls + 1
    return walk(left, right)
end)
memo:TravelSeconds(start, to)
assert(calls == 5, "Only one ground approach per origin and one exit per arrival")
memo:TravelSeconds(start, to)
assert(calls == 6, "Repeated quotes reuse both endpoint caches and reprice only the direct walk")

-- Spending six copper now saves 132s but would prevent saving 552s later.
local budgeted = makePass(nodes, { [1] = { [2] = ticket(60, 6, true) },
    [2] = { [3] = ticket(40, 6, true) } }, 6)
local later = assert(planner.Plan(a, {b, c}, budgeted))
local adjust = planner.FirstStopTransportAdjustment(a, {b, c}, budgeted)
assert(adjust(2) == 0, "Both orders can walk to B and spend the same purse on B to C")
assert(later.index == 2 and later.from == b and later.savings == 552)
-- A slightly longer first ride preserves the fare for the following leg.
local alternate = station(170, 5, true)
nodes[5] = alternate
local enough = makePass(nodes, {
    [1] = { [2] = ticket(35, 6, true), [5] = ticket(42, 2, true) },
    [2] = { [3] = ticket(40, 6, true) },
}, 8)
local alternateRide = assert(planner.Plan(a, {b, c}, enough))
assert(alternateRide.index == 1 and alternateRide.to == alternate and alternateRide.fare == 2)
-- A ready stone can reach the departure master. Its use must compete against
-- the same flights on the other route legs, not just the walking baseline.
local home = point(0)
home.name = "Home"
local combo = assert(planner.Plan(point(400), {c}, freePass, home))
assert(combo.kind == "hearth" and combo.from == a and combo.to == c and combo.via == 96)
local returnHome = assert(planner.Plan(a, {c, a}, freePass, home))
assert(returnHome.kind == "flight" and returnHome.index == 1)
do
    assert(returnHome.nextTravel.kind == "hearth" and Q.Router.HearthDeparture(returnHome) == 1,
        "Keep the return Hearthstone when the reverse ticket is unknown")
    local edges = { [1] = { [3] = ticket(111, 99, true) }, [3] = { [1] = ticket(106, 99, true) } }
    local function trip(coins)
        return planner.Plan(a, {to, point(-200)}, makePass(nodes, edges, coins), home)
    end
    local both = trip(198)
    local back = assert(both.nextTravel)
    assert(both.to == c and back.index == 2 and back.kind == "flight" and back.from == c and back.to == a
        and back.fare == 99 and back.walkAfter == 200 and not Q.Router.HearthDeparture(both),
        "Fly back to the bind town and save the stone for later")
    assert(trip(197).nextTravel.kind == "hearth", "Budget both fares before preserving the stone")
    edges[3][1].seconds = 500
    assert(trip(198).nextTravel.kind == "hearth", "Keep the stone available for a much slower flight")
end
local walking = planner.BuildContext(nil, 0, walk)
local reserve = assert(planner.Plan(point(300), {point(200), point(800), point(10)}, walking, home))
assert(reserve.kind == "hearth" and reserve.index == 3)
local sweep = point(200)
sweep.spawnPlan = { exit = c }
assert(not planner.Plan(sweep, {sweep, point(820)}, walking, home))

-- Undiscovered native markers and database-only markers cannot redirect
-- ground advice, even with a stale cached ticket touching a locked station.
local unknown = station(45, 6, false)
local possible = station(75, 7, nil)
local lockedOrigin = makePass({ [6] = unknown, [7] = possible, [3] = c },
    { [6] = { [3] = ticket(7, 0, true) }, [7] = { [3] = ticket(7, 0, true) } }, 100)
assert(not planner.Plan(a, {point(120)}, lockedOrigin) and lockedOrigin:TravelSeconds(a, c) == 800)
local byTaxi = makePass({ a, b, c, d, [6] = unknown },
    { [1] = { [3] = ticket(50, 0, true) } }, 0)
local onApproach = assert(planner.Plan(point(60), {c}, byTaxi))
assert(onApproach.kind == "flight" and onApproach.from == a and onApproach.to == c,
    "An undiscovered master on the way must not replace the actual departure")

-- A recorded offer to a learned station in a neighboring zone can save
-- time even when the closest taxi station to the quest is still locked.
local locked = station(1050, 8, false)
local remoteQuest = point(1060, 2)
locked.mapID = remoteQuest.mapID
local remotePass = makePass({ a, b, c, [8] = locked },
    { [1] = { [3] = ticket(60, 5, true), [8] = ticket(30, 5, true) } }, 5)
local remote = assert(planner.Plan(a, {remoteQuest}, remotePass))
assert(remote.to == c and remote.finalTo == c and remote.walkAfter == 260 and remote.via == 328)
local noOffer = makePass({ a, b, c, [8] = locked }, { [1] = { [8] = ticket(30, 5, true) } }, 5)
assert(noOffer:TravelSeconds(a, remoteQuest) == 1060 and not planner.Plan(a, {remoteQuest}, noOffer),
    "Without a confirmed ticket between learned stations, use the ground trip")

do
    local startTown, field, hub, onward = point(400), point(600), point(0), point(1200)
    field.kind, field.turnInCount, field.questIDs = "objective", 0, {1}
    hub.kind, hub.turnInCount, hub.questIDs = "turnIn", 1, {2}
    onward.kind, onward.turnInCount, onward.questIDs = "objective", 0, {3}
    local meeting, encounter, report = point(10), point(700), point(5)
    local route = {field, hub, onward}
    planner.PromoteChainHandIn(startTown, route, {}, walking, nil, function() return {} end)
    assert(route[1] == field, "Don't promote a hand-in just because an unverified follow-up might exist")

    local projected = { [hub] = {{start = meeting, target = encounter, finish = report}} }
    local quote = {field, hub, onward}
    assert(planner.AddFollowUpVisits(quote, projected))
    local pickupIndex, objectiveIndex, finishIndex
    for index, visit in ipairs(quote) do
        if visit == meeting then pickupIndex = index end
        if visit == encounter then objectiveIndex = index end
        if visit == report then finishIndex = index end
    end
    assert(#quote == 6 and pickupIndex > 2 and objectiveIndex > pickupIndex and finishIndex > objectiveIndex)
    planner.PromoteChainHandIn(startTown, route, {}, walking, nil, function() return projected end)
    assert(route[1] == hub and route[2] == field and route[3] == onward and #route == 3)
    assert(hub.chainTravelSaved >= 20, "Only real quest stops appear in the chosen route")
end
print("Verified directed tickets, shared fare budgeting, one Hearthstone, and ordered follow-up travel")
