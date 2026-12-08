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
local walking = planner.BuildContext(nil, 0, walk)
local reserve = assert(planner.Plan(point(300), {point(200), point(800), point(10)}, walking, home))
assert(reserve.kind == "hearth" and reserve.index == 3)
local sweep = point(200)
sweep.spawnPlan = { exit = c }
assert(not planner.Plan(sweep, {sweep, point(820)}, walking, home))

-- Discovery is priced as added effort. No database master can become a
-- usable flight without a directed, game-confirmed ticket and known endpoints.
local unknown = station(45, 6, false)
local possible = station(75, 7, nil)
local scouting = makePass({ [6] = unknown, [7] = possible, [3] = c },
    { [6] = { [3] = ticket(7, 0, true) } }, 100)
local scout = assert(planner.Plan(a, {point(120)}, scouting))
assert(scout.kind == "discover" and scout.station == unknown and scout.detour == 4 and scout.savings == 0)
assert(scouting:TravelSeconds(a, c) == 800)
local detour = makePass({ [6] = station(-9, 6, false) }, {}, 100)
assert(not planner.Plan(a, {point(120)}, detour))
local reported = makePass({ [7] = possible }, {}, 100)
assert(planner.Plan(a, {point(120)}, reported).possible)
-- The same journey is cheaper and faster by taxi, so a master beyond the
-- walking departure point must not replace the instantaneous advice.
local withDiscovery = makePass({ a, b, c, d, [6] = unknown },
    { [1] = { [3] = ticket(50, 0, true) } }, 0)
assert(planner.Plan(a, {c}, withDiscovery).kind == "flight")
local onApproach = assert(planner.Plan(point(60), {c}, withDiscovery))
assert(onApproach.kind == "discover" and onApproach.station == unknown and onApproach.detour == 4
    and onApproach.from == a and onApproach.finalTo == c,
    "An unknown master on the walk to the departure is useful before boarding")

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
local unlock = assert(planner.Plan(a, {remoteQuest}, noOffer))
assert(noOffer:TravelSeconds(a, remoteQuest) == 1060 and unlock.kind == "discover"
    and unlock.station == locked and not unlock.from,
    "Without a confirmed ticket between learned stations, use the ground trip")

print("Verified directed flight quotes, endpoint cache reuse, itinerary fare allocation, one ready Hearthstone and on-route discovery")
