local Q = {}
assert(loadfile("Router.lua"))("QuestLoom", Q)
assert(loadfile("TravelPlanner.lua"))("QuestLoom", Q)
local router = Q.Router

local function point(id, yards)
    return { id = id, label = tostring(id), mapID = 1, continentID = 1,
        x = yards / 10000, y = .5, worldX = yards, worldY = 0, turnInCount = 0 }
end

local start = point(0, 0)
local function directed(from, to)
    return 10 + (from.id * 47 + to.id * 31 + from.id * to.id * 13) % 113
end

local stops = {}
for i = 1, 6 do stops[i] = point(i, i * 100) end
stops[3].turnInCount = 1
stops[4].spawnPlan = { seconds = 12, exit = point(7, 450) }
router.SetTravelContext({ TravelSeconds = function(_, from, to) return directed(from, to) end })

-- Independent exhaustive reference in seconds. A single ready hand-in has
-- weight .18, with its arrival delay capped at 1,500 walking yards.
local function score(order)
    local previous, elapsed, delay = start, 0, 0
    for _, stop in ipairs(order) do
        elapsed = elapsed + directed(previous, stop) + (stop.spawnPlan and stop.spawnPlan.seconds or 0)
        if stop.turnInCount == 1 then delay = .18 * math.min(elapsed, 1500 * 1.25 / 7) end
        previous = stop.spawnPlan and stop.spawnPlan.exit or stop
    end
    return elapsed + delay
end
local best = math.huge
local function permute(index)
    if index > #stops then
        best = math.min(best, score(stops))
        return
    end
    for i = index, #stops do
        stops[i], stops[index] = stops[index], stops[i]
        permute(index + 1)
        stops[i], stops[index] = stops[index], stops[i]
    end
end
permute(1)
assert(math.abs(score(router.Optimize(stops, start)) - best) < .000001,
    "Small routes match exhaustive search with directed legs and an objective whose exit differs from its entry")

-- Expensive ground/taxi quotes have a deterministic evaluation budget.
local calls = 0
router.SetTravelContext({ TravelSeconds = function(_, from, to)
    calls = calls + 1
    return directed(from, to)
end })
local medium = {}
for i = 1, 32 do medium[i] = point(i, i * 100) end
assert(#router.Optimize(medium, start) == #medium)
assert(calls >= #medium and calls <= #medium * #medium,
    "A source/destination leg is priced at most once during route refinement")

local destination, midway = point(1, 6000), point(2, 3000)
local board, land = point(10, 0), point(11, 6000)
board.known, land.known = true, true
midway.questID, midway.questIDs, midway.questNames = 23, {23}, {"Roadside quest"}
midway.pickupCount, midway.possiblePickupCount = 1, 1
local snapshot = { nodes = { [10] = board, [11] = land },
    edges = { [10] = { [11] = { seconds = 60, fare = 5, measured = true } } } }
local function withRoadsidePickup(copper)
    router.SetTravelContext(Q.TravelPlanner.BuildContext(snapshot, copper))
    local route = { destination }
    router.AddRoutePickups(route, { midway }, start, 1, function() return false end)
    return route
end
assert(#withRoadsidePickup(5) == 1, "An NPC under an affordable express flight is a costly ground detour")
assert(withRoadsidePickup(4)[1].questID == midway.questID, "The same roadside offer is on the way when walking")
midway.worldX = 5995
assert(withRoadsidePickup(5)[1].questID == midway.questID, "Keep a pickup a short walk from the landing")
midway.worldX = 10
assert(withRoadsidePickup(5)[1].questID == midway.questID, "Keep a pickup beside the boarding master")
midway.worldX = 3000
router.SetTravelContext(nil)
-- Two nearby givers behind the player before leaving for a different map.
-- Account for the whole walk even when each individual leg fits.
do
    local away, one, two = point(20, 6000), point(21, -200), point(22, -225)
    away.mapID = 2
    for _, giver in ipairs({one,two}) do
        giver.questID, giver.questIDs, giver.questNames = giver.id, {giver.id}, {"Local"}
        giver.pickupCount, giver.possiblePickupCount = 1, 1
    end
    local function departure(enabled)
        local route = {away}
        router.AddRoutePickups(route, {one,two}, start, 2, function() return false end, enabled)
        return route
    end
    assert(#departure(false) == 1 and #departure(true) == 3)
    two.worldX = -300
    assert(#departure(true) == 2, "Only nearby givers qualify for the local visit")
    two.worldX = -225
    router.SetTerrain({Plan=function(from, to)
        if to == one or to == two then return {seconds=from == start and 55 or 18, source="Walking path"} end
    end, Blocks=function() return false end})
    assert(#departure(true) == 2, "The second walk would exceed the remaining visit budget")
    router.SetTerrain(nil)
end
local checks, shortRoute, distant = 0, {}, {}
for i = 1, 24 do
    shortRoute[i] = point(i, i * 50)
    local giver = point(i + 24, 5000 + i * 100)
    giver.questIDs, giver.questNames, giver.pickupCount, giver.possiblePickupCount = {giver.id}, {"Distant"}, 1, 1
    distant[i] = giver
end
router.SetTerrain({ Plan = function() checks = checks + 1 end, Blocks = function() return false end })
router.AddRoutePickups(shortRoute, distant, start, 6, function() return false end)
router.SetTerrain(nil)
assert(#shortRoute == 24 and checks <= 24, "Reject impossible detours before pricing paths to each giver")
print("Verified exact small-route priorities, quadratic quote budget and express-flight pickup detours")

local player = { level = 15, greenRange = 5 }
C_QuestLog = { HaveQuestData = function() return false end, GetQuestLogRewardXP = function() return 600 end }
C_PlayerInfo = { GetContentDifficultyQuestForPlayer = function() return 2 end }
for level, color in pairs({ [9]="grey", [10]="green", [12]="green", [13]="yellow",
    [17]="yellow", [18]="orange", [19]="orange", [20]="red" }) do
    assert(router.QuestDifficulty(77, level, player) == color)
end
C_QuestLog.HaveQuestData = function() return true end
assert(router.QuestDifficulty(77, 20, player) == "yellow", "Cached native band overrides the level estimate")
C_PlayerInfo.GetContentDifficultyQuestForPlayer = function() error("data unavailable") end
Q.QuestieLocations = { QuestLevel = function() return 18 end }
assert(router.QuestDifficulty(77, nil, player) == "orange", "Use the optional database's suggested level")
C_QuestLog.GetQuestDifficultyLevel = function() return 12 end
assert(router.QuestDifficulty(77, nil, player) == "green", "The client's suggested level takes precedence over the database")
C_QuestLog.GetQuestDifficultyLevel = nil
Q.QuestieLocations = nil
assert(router.QuestDifficulty(77, nil, player) == nil)
assert(router.QuestDifficulty(77, -1, player) == "yellow")
do
    local function Goal(id, band, remaining, group)
        local stop = point(id, id * 20)
        stop.kind, stop.questID, stop.difficulty, stop.xpGroup = "objective", id, band, group
        router.AssessDifficulty(stop, player, {rows={{type="monster", text="0/" .. remaining .. " targets"}}})
        return stop
    end
    local order = router.PriorityOrder({partyQuestSort="difficulty"})
    local grey, green = Goal(1, "grey", 20), Goal(2, "green", 10)
    local few, many = Goal(3, "yellow", 1), Goal(4, "yellow", 8)
    local group, unknown = Goal(5, "yellow", 1, true), Goal(6, nil, 1)
    local orange, red = Goal(7, "orange", 1), Goal(8, "red", 1)
    local ready = {kind="turnIn", turnInCount=1, difficulty="red"}
    router.AssessDifficulty(ready, player)
    many.completionStarted = true
    local sorted = router.OrderByPriority({red,orange,many,group,unknown,green,grey,few,ready}, start, order, nil, true)
    for i, stop in ipairs({ready,grey,green,few,many,group,unknown,orange,red}) do
        assert(sorted[i] == stop, "Difficulty priority at " .. i)
    end
    local twin = Goal(9, "yellow", 1)
    assert(router.OrderByPriority({twin, few}, start, order)[1] == twin, "Keep stable ties")
    assert(router.OrderByPriority({twin, few}, start, {"difficulty","distance"})[1] == few)
    assert(router.OrderByPriority({grey, ready}, start, {"difficulty"})[1] == ready)
    assert(router.StopReason(many, "difficulty"):find("8 kills left"))
    C_QuestLog.GetQuestTagInfo = function() return {tagName="Elite"} end
    local tagged = Goal(10, "yellow", 1)
    router.AssessDifficulty(tagged, player, router.DifficultyProfile(10))
    assert(tagged.difficultyKey > group.difficultyKey and tagged.difficultyReason:find("Elite"))
    C_QuestLog.GetQuestTagInfo = nil
    assert(Goal(11, "yellow", 2).difficultyKey < many.difficultyKey)
    print("Verified easiest-first color bands, group and elite quests, progress, priority ties and unknown data")
end
local tier = router.DifficultyTiers
local delivery = { questID = 77, level = 10, difficulty = "green", kind = "turnIn" }
assert(router.DifficultyTier(delivery, player) == tier.lastGreen)
delivery.level = 11
assert(router.DifficultyTier(delivery, player) == tier.nearGrey)
delivery.level = 12
assert(router.DifficultyTier(delivery, player) == tier.normal)
delivery.level, player.atCap = 10, true
assert(router.DifficultyTier(delivery, player) == tier.normal)
player.atCap = false
C_QuestLog.GetQuestLogRewardXP = function() return 0 end
assert(router.DifficultyTier(delivery, player) == tier.normal, "Confirmed zero XP carries no deadline")
delivery.difficulty = "red"
assert(router.DifficultyTier(delivery, player) == tier.normal, "An already finished quest has no difficult work left")
delivery.kind = "objective"
assert(router.DifficultyTier(delivery, player) == tier.red)
router.SetTravelContext(nil)
local deadline = point(78, 650)
deadline.kind, deadline.turnInCount, deadline.difficultyTier = "turnIn", 1, tier.lastGreen
local offer = point(79, 30)
offer.questID, offer.questIDs, offer.questNames = 79, {79}, {"Nearby quest"}
offer.pickupCount, offer.possiblePickupCount = 1, 0
local itinerary = {deadline, destination}
router.AddXPPickup(itinerary, {offer}, start, 1)
router.AddRoutePickups(itinerary, {offer}, start, 1, function() return false end)
assert(itinerary[1] == deadline, "A nearby quest offer cannot take the urgent turn-in's place")
print("Verified native and fallback colors, scaling levels, inclusive green cutoff, zero rewards and capped characters")

do
    local near, far, follow = point(81, 350), point(82, 4460), point(83, 980)
    local handIn = point(84, 390)
    near.mapID, far.mapID, follow.mapID, handIn.mapID = 2, 3, 2, 2
    near.kind, near.questID, near.logIndex, near.completionWork = "objective", 81, 1, 60
    far.kind, far.questID, far.logIndex, far.turnInCount = "turnIn", 82, 2, 1
    follow.kind, follow.questID, follow.logIndex, follow.turnInCount = "turnIn", 83, 3, 1
    local reward = {[81]=1400, [82]=3000, [83]=1300}
    C_QuestLog.GetQuestLogRewardXP = function(id) return reward[id] end
    local express = false
    local quotes = {[0]={[81]=60,[82]=480,[83]=525}, [81]={[84]=6,[82]=400,[83]=14},
        [82]={[81]=400,[83]=425}, [83]={[82]=425,[81]=14}}
    router.SetTravelContext({TravelSeconds=function(_, from, to)
        if express and from == start and to == far then return 38, "Flight path", 5 end
        return quotes[from.id] and quotes[from.id][to.id]
    end})
    local function Rate()
        near.estimate = router.EstimateXP(near.id, start, near, handIn, false)
        far.estimate = router.EstimateXP(far.id, start, far, nil, true)
        follow.estimate = router.EstimateXP(follow.id, start, follow, nil, true)
    end
    Rate()
    assert(near.estimate.travelSeconds == 66 and near.estimate.seconds == 141 and far.estimate.travelSeconds == 480)
    assert(far.estimate.rate > follow.estimate.rate, "The starting position alone would draw a detour past the next zone")
    for _, completing in ipairs({false, true}) do
        local route = router.OrderForXP({far, near, follow}, start, completing, start)
        assert(route[1] == near and route[2] == follow and route[3] == far,
            "Use faster local XP first and reprice the next stop from the preceding quest")
    end
    express = true
    Rate()
    assert(far.estimate.terrain == "Includes flight travel" and far.estimate.travelSeconds == 38)
    assert(router.OrderForXP({far, near, follow}, start, false, start)[1] == far,
        "Allow the distant hand-in when the actual flight quote makes it the faster payout")
    router.SetTravelContext(nil)
end
print("Verified travel-aware XP pacing, intermediate legs, and the effect of an available flight")
