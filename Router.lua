local _, addon = ...
local QuestLoomRouter = {}
addon.Router = QuestLoomRouter

function QuestLoomRouter.NormalizeTrailLegs(value)
    if value == "all" then return value end
    if type(value) == "number" and value >= 0 and value <= 10 and value % 1 == 0 then return value end
    return 2
end

function QuestLoomRouter.QuestLess(a, b, sort)
    if sort == "xp" then
        local aRate = a.estimate and a.estimate.rate or -1
        local bRate = b.estimate and b.estimate.rate or -1
        if aRate ~= bRate then return aRate > bRate end
    elseif sort == "distance" then
        local aDistance, bDistance = a.distanceSq or math.huge, b.distanceSq or math.huge
        if aDistance ~= bDistance then return aDistance < bDistance end
    elseif sort == "name" then
        local aName, bName = a.title:lower(), b.title:lower()
        if aName ~= bName then return aName < bName end
    elseif sort == "teammates" and a.sharedCount ~= b.sharedCount then
        return a.sharedCount > b.sharedCount
    end
    if a.logIndex ~= b.logIndex then return a.logIndex < b.logIndex end
    return (a.id or a.questID) < (b.id or b.questID)
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    if Readable(value) and type(value) == "number" and value >= 0 and value < math.huge then return value end
end

local requestedXP = {}

function QuestLoomRouter.RewardXP(id)
    local getter = C_QuestLog.GetQuestLogRewardXP or GetQuestLogRewardXP
    if not getter then return end
    local ok, xp = pcall(getter, id)
    if ok then xp = Number(xp) else xp = nil end
    if xp and xp > 0 then return xp end
    -- Zero can mean the reward has not loaded on this client.
    local hasData = C_QuestLog.HaveQuestRewardData or HaveQuestRewardData
        or C_QuestLog.HaveQuestData or HaveQuestData
    if xp == 0 and hasData then
        local ready, value = pcall(hasData, id)
        if ready and Readable(value) and value == true then return 0 end
    end
    if not requestedXP[id] and C_QuestLog.RequestLoadQuestByID then
        requestedXP[id] = true
        pcall(C_QuestLog.RequestLoadQuestByID, id)
    end
end

-- Generic solo baselines, not live drop rates or boss timers.
local objectiveSeconds = { monster = 14, killcredit = 14, item = 30,
    object = 18, event = 35, spell = 20, player = 30 }

function QuestLoomRouter.ObjectiveProgress(objective)
    local have, needed = Number(objective.numFulfilled), Number(objective.numRequired)
    local description, kind, done = objective.text, objective.type, objective.finished
    if (not have or not needed) and Readable(description) and type(description) == "string" then
        local first, last = description:match("^%s*(%d+)%s*/%s*(%d+)%f[%D]")
        if not first then first, last = description:match(":%s*(%d+)%s*/%s*(%d+)%s*$") end
        if not first then first, last = description:match("^%s*(%d+)%s*/%s*(%d+)%s*$") end
        have, needed = have or tonumber(first), needed or tonumber(last)
    end
    if not Readable(kind) then kind = nil end
    if not Readable(done) then done = nil end
    return have, needed, kind, done
end

function QuestLoomRouter.ObjectiveWork(id, covered)
    local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    if not Readable(objectives) or type(objectives) ~= "table" or #objectives == 0 then return end
    local seconds, progressed, knownWork = 0, false, true
    for index, objective in ipairs(objectives) do
        local have, needed, kind, done = QuestLoomRouter.ObjectiveProgress(objective)
        if done == true or (have and have > 0) then progressed = true end
        if not (covered and covered[index]) and done ~= true and not (needed and needed > 0 and have == needed) then
            if have and needed and needed > have then
                seconds = seconds + (objectiveSeconds[kind] or 35) * (needed - have)
            elseif kind == "event" and done == false then
                seconds = seconds + 35
            else
                knownWork = false
            end
        end
    end
    if knownWork then return seconds, progressed end
    return nil, progressed and true or nil
end

local terrain

function QuestLoomRouter.SetTerrain(planner)
    terrain = planner
end

local function DirectTravelSeconds(a, b)
    if not (a and b and a.continentID and a.continentID == b.continentID
        and a.worldX and a.worldY and b.worldX and b.worldY) then return nil end
    local x, y = a.worldX - b.worldX, a.worldY - b.worldY
    return 1.25 * math.sqrt(x * x + y * y) / 7
end

local function TravelSeconds(a, b)
    local plan = terrain and terrain.Plan(a, b)
    if plan then return plan.seconds, plan.source end
    return DirectTravelSeconds(a, b)
end

function QuestLoomRouter.EstimateXP(id, start, target, turnIn, complete, groupQuest)
    local questXP = QuestLoomRouter.RewardXP(id)
    local plan = target.spawnPlan
    local estimate = { xp = questXP, questXP = questXP }
    if target.fieldStep then return estimate end
    local travel, approach = TravelSeconds(start, target)
    if not travel then return estimate end
    local seconds = 15 + travel
    if not complete then
        if groupQuest then return estimate end
        local work = QuestLoomRouter.ObjectiveWork(id, plan and plan.covered)
        local nextLeg, departure = TravelSeconds(plan and plan.exit or target, turnIn)
        if not work or not nextLeg then return estimate end
        estimate.terrain = approach and departure and "Terrain-aware travel"
            or (approach or departure) and "Partly terrain-aware travel"
        estimate.workSeconds = 15 + work + (plan and plan.seconds or 0)
        seconds = seconds + estimate.workSeconds + nextLeg
        if plan then
            estimate.killXP = plan.killXP
            if questXP and plan.killXP then estimate.xp = questXP + plan.killXP end
        end
    elseif approach then estimate.terrain = "Terrain-aware travel" end
    estimate.seconds = math.max(30, seconds)
    if estimate.xp then estimate.rate = estimate.xp * 60 / estimate.seconds end
    return estimate
end

function QuestLoomRouter.EstimateLabel(estimate)
    local xp = estimate and estimate.xp
    local seconds = estimate and estimate.seconds
    local rate = estimate and estimate.rate
    local format = BreakUpLargeNumbers or tostring
    local text = xp and ((estimate.killXP and estimate.killXP > 0 and "~" or "") .. format(xp) .. " XP")
        or "XP unknown"
    if seconds then
        text = text .. (seconds < 60 and string.format(" · ~%d sec", math.floor(seconds + 0.5))
            or string.format(" · ~%.1f min", seconds / 60))
    else
        text = text .. " · Time unknown"
    end
    return rate and (text .. " · ~" .. format(math.floor(rate + 0.5)) .. " XP/min") or text
end

local function Distance(a, b)
    if a.continentID and b.continentID and a.continentID == b.continentID
        and a.worldX and a.worldY and b.worldX and b.worldY then
        local dx, dy = a.worldX - b.worldX, a.worldY - b.worldY
        return math.sqrt(dx * dx + dy * dy)
    end
    if a.mapID == b.mapID then
        local dx, dy = (a.x - b.x) * 10000, (a.y - b.y) * 10000
        return math.sqrt(dx * dx + dy * dy)
    end
    if a.continentID and b.continentID and a.continentID ~= b.continentID then
        return 1000000
    end
    return 100000
end

QuestLoomRouter.Distance = Distance

function QuestLoomRouter.RouteDistance(a, b)
    local plan = terrain and terrain.Plan(a, b)
    return plan and plan.seconds * 7 / 1.25 or Distance(a, b)
end

local SITE_SIZE, POCKET_SIZE, POCKET_REACH = 22, 100, 270
local AVAILABILITY, REVISIT_SECONDS = 0.80, 110
local MAX_PASSES, MAX_ANCHORS = 10, 10

local function SpawnCell(position, size)
    return math.floor(position.worldX / size) .. ":" .. math.floor(position.worldY / size)
end

local function EncounterSite(at, siteCenters)
    local x, y = math.floor(at.worldX / SITE_SIZE), math.floor(at.worldY / SITE_SIZE)
    local cell = x .. ":" .. y
    if siteCenters[cell] then return cell end
    for i = x - 1, x + 1 do
        for j = y - 1, y + 1 do
            local nearby = i .. ":" .. j
            local representative = siteCenters[nearby]
            if representative and Distance(at, representative) <= 14 then return nearby end
        end
    end
    siteCenters[cell] = at
    return cell
end

-- Use a rough normal-mob baseline. Never count rested XP, party bonuses, or
-- incidental kills off the quest's path.
function QuestLoomRouter.MobXP(mobLevel, level)
    local gray = level <= 5 and 0 or level <= 39 and level - 5 - math.floor(level / 10)
        or level <= 59 and level - 1 - math.floor(level / 5) or level - 9
    if mobLevel <= gray then return 0 end
    local base = 45 + 5 * mobLevel
    local delta = mobLevel - level
    if delta >= 0 then return base * (1 + 0.05 * math.min(delta, 4)) end
    return base * math.max(0, 1 + delta / math.max(6, level - gray + 1))
end

local function ModelSweep(seed, points, requirements, level, partySize, atMax)
    local remaining, covered, nearby = {}, {}, {}
    for index, amount in pairs(requirements) do
        remaining[index], covered[index] = amount, true
    end
    for _, point in ipairs(points) do
        if Distance(seed.at, point.at) <= POCKET_REACH
            and not (terrain and terrain.Blocks(seed.at, point.at)) then nearby[#nearby + 1] = point end
    end
    if #nearby > 52 then
        table.sort(nearby, function(a, b) return Distance(seed.at, a.at) < Distance(seed.at, b.at) end)
        for index = #nearby, 53, -1 do nearby[index] = nil end
    end
    local current = seed.at
    local seconds, kills, killXP, firstPass, firstDrops, passes = 0, 0, 0, {}, 0, 0
    local assumedDrops
    local function Gain(point)
        local benefit, fraction = 0, 0
        for task, credit in pairs(point.credits) do
            local gain = math.min(remaining[task], credit * AVAILABILITY)
            benefit = benefit + gain
            fraction = math.max(fraction, gain / (credit * AVAILABILITY))
        end
        return benefit, fraction
    end
    while next(covered) and passes < MAX_PASSES do
        passes = passes + 1
        local seen, actions, nextVisit = {}, 0, seconds + REVISIT_SECONDS
        while actions < 38 do
            local best, value, part, leg
            if passes == 1 and actions == 0 then
                value, part = Gain(seed)
                if value > 0 then best, leg = seed, 0 end
            else
                for _, point in ipairs(nearby) do
                    if not seen[point.cell] then
                        local credit, portion = Gain(point)
                        if credit > 0 and not (terrain and terrain.Blocks(current, point.at)) then
                            local travel = DirectTravelSeconds(current, point.at)
                            local score = (travel + point.combat * portion) / credit
                            if not value or score < value then best, value, part, leg = point, score, portion, travel end
                        end
                    end
                end
            end
            if not best then break end
            actions = actions + 1
            seen[best.cell], current = true, best.at
            seconds = seconds + leg + best.combat * part
            local expectedKills = part * AVAILABILITY
            kills = kills + expectedKills
            killXP = killXP + (atMax and 0 or QuestLoomRouter.MobXP(best.level, level) * expectedKills / partySize)
            if passes == 1 then firstPass[#firstPass + 1] = best.at end
            for task, credit in pairs(best.credits) do
                local gain = math.min(remaining[task], credit * expectedKills)
                if passes == 1 and best.items[task] then firstDrops = firstDrops + gain end
                if best.assumed[task] and gain > 0 then assumedDrops = true end
                remaining[task] = remaining[task] - gain
                if remaining[task] < 0.0001 then remaining[task], covered[task] = 0, nil end
            end
            if not next(covered) then break end
        end
        if actions == 0 then return end
        if next(covered) then
            -- A lone recorded location is not an endless queue of mobs.
            seconds = math.max(seconds, nextVisit)
        end
    end
    if next(covered) or #firstPass == 0 then return end
    local bends = {}
    if #firstPass > 2 then bends[#bends + 1] = firstPass[math.ceil(#firstPass / 2)] end
    if #firstPass > 1 then bends[#bends + 1] = firstPass[#firstPass] end
    if current ~= firstPass[#firstPass] then bends[#bends + 1] = current end
    for index in pairs(requirements) do covered[index] = true end
    return { entry = seed.at, exit = current, path = bends, label = seed.label,
        locations = #firstPass, passes = passes, kills = kills, firstDrops = firstDrops, assumedDrops = assumedDrops,
        killXP = math.floor(killXP + 0.5), seconds = seconds, covered = covered }
end

function QuestLoomRouter.PlanSpawnSweep(raw, start, native, level, partySize, atMax, turnIn, reward)
    if not start.continentID or not start.worldX or not start.worldY
        or (native and start.mapID ~= native.mapID) or not level or level < 1 then return end
    local points, locations, requirements, siteCenters = {}, {}, {}, {}
    for _, source in ipairs(raw) do
        local at = source.at
        if at and at.continentID == start.continentID and at.worldX and at.worldY
            and source.level <= level + 5 and source.amount > 0 and source.credit > 0 then
            local cell = EncounterSite(at, siteCenters)
            local key = cell .. ":" .. source.npcID
            local point = locations[key]
            if not point then
                local delta = source.level - level
                point = { at = at, cell = cell, label = source.label, level = source.level,
                    combat = math.max(8, 16 + math.max(-5, delta) + 4 * math.max(0, delta)),
                    credits = {}, items = {}, assumed = {}, distance = Distance(start, at) }
                locations[key], points[#points + 1] = point, point
            end
            requirements[source.index] = source.amount
            point.credits[source.index], point.items[source.index] = source.credit, source.item
            point.assumed[source.index] = source.assumed
        end
    end
    table.sort(points, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        if a.level ~= b.level then return a.level < b.level end
        return a.label < b.label
    end)
    if not points[1] then return end
    local nativeDistance = native and DirectTravelSeconds(start, native)
    local limit = math.min(points[1].distance + 320, nativeDistance and nativeDistance * 7 / 1.25 + 320 or math.huge)
    local visited, anchors, best, bestScore = {}, 0
    for _, point in ipairs(points) do
        if anchors == MAX_ANCHORS or point.distance > limit then break end
        local cell = SpawnCell(point.at, POCKET_SIZE)
        if not visited[cell] then
            visited[cell], anchors = true, anchors + 1
            local plan = ModelSweep(point, points, requirements, level, partySize, atMax)
            if plan then
                local total = 30 + plan.seconds + TravelSeconds(start, plan.entry)
                    + (turnIn and TravelSeconds(plan.exit, turnIn) or 0)
                local score = reward and (reward + plan.killXP) > 0 and total / (reward + plan.killXP) or total
                if not bestScore or score < bestScore then best, bestScore = plan, score end
            end
        end
    end
    return best
end

function QuestLoomRouter.Exit(stop)
    return stop.spawnPlan and stop.spawnPlan.exit or stop
end

local NEARBY_TURN_IN_YARDS = 30

function QuestLoomRouter.StopReason(stop, sort, completionist)
    if stop.manualNext then return "Chosen as next stop" end
    if stop.fieldStep then return stop.fieldStep.collect and "Required quest item" or "Use the quest item" end
    if stop.profession then return "Gathering detour" end
    if stop.xpQuick then return "Quick follow-up near this turn-in" end
    if stop.xpBatch and stop.kind == "objective" then return "Finish these before returning to town" end
    if (stop.pickupCount or 0) > 0 and stop.pickupCount == #(stop.questIDs or {}) then
        if stop.possiblePickupCount == stop.pickupCount then return "Possible pickup · QuestieDB" end
        return stop.sharedPickupTargets and "Pickup shares your quest targets" or "Confirmed quest pickup"
    end
    if completionist and stop.completionBeforeHub then
        return (stop.turnInCount or 0) > 0 and "Finish this before the pickup hub" or "Clear this objective before leaving"
    end
    if (stop.turnInCount or 0) > 1 then return "Turn in " .. stop.turnInCount .. " quests here" end
    if completionist then
        if (stop.turnInCount or 0) > 0 then return "Completionist · Ready to turn in" end
        if stop.completionStarted then return "Completionist · Finish a started quest" end
        return "Completionist · Work on an active quest"
    end
    if stop.nearbyTurnIn then return "Ready to turn in nearby" end
    if sort == "xp" and stop.estimate and stop.estimate.rate then
        return string.format("Estimated %.0f XP/min", stop.estimate.rate)
    end
    if sort == "route" then return "Optimized travel order" end
    if sort == "distance" then return "Distance sort" end
    if sort == "teammates" then return "Shared quest order" end
    if sort == "name" then return "Quest name order" end
    return "Quest log order"
end

function QuestLoomRouter.FindNearbyTurnIn(stops, start)
    local nearest, nearestIndex, bestDistance
    for index, stop in ipairs(stops) do
        if stop.turnInCount > 0 then
            local distance = Distance(start, stop)
            if distance <= NEARBY_TURN_IN_YARDS and (not terrain or not terrain.Blocks(start, stop))
                and (not bestDistance or distance < bestDistance) then
                nearest, nearestIndex, bestDistance = stop, index, distance
            end
        end
    end
    return nearest, nearestIndex
end

-- Compare the same small set of quests in both orders. Future hand-ins are
-- costed here, but don't become real waypoints until the quest log confirms them.
function QuestLoomRouter.PlanXPHub(stops, start, quickPickups)
    local hub = stops[1]
    if not hub or hub.kind ~= "turnIn" or not (hub.estimate and hub.estimate.rate and hub.estimate.rate > 0)
        or hub.mapID ~= start.mapID or not DirectTravelSeconds(start, hub) then return stops end
    local function Local(a, b, yards)
        return a.mapID == b.mapID and DirectTravelSeconds(a, b) and Distance(a, b) <= yards
    end
    if not Local(start, hub, 600) then return stops end

    local ready, readySet, nearby = { hub }, { [hub] = true }, {}
    for index = 2, #stops do
        local stop = stops[index]
        if stop.kind == "turnIn" and stop.estimate and stop.estimate.rate and stop.estimate.rate > 0 and Local(stop, hub, 125) then
            if Local(start, stop, NEARBY_TURN_IN_YARDS)
                and (not terrain or not terrain.Blocks(start, stop)) then return stops end
            if #ready < 3 then ready[#ready + 1], readySet[stop] = stop, true end
        elseif stop.kind == "objective" and not stop.xpGroup and stop.estimate and stop.estimate.rate and stop.estimate.rate > 0
            and stop.estimate.workSeconds and stop.xpTurnIn and Local(stop.xpTurnIn, hub, 125)
            and Local(start, stop, 260) and Local(start, QuestLoomRouter.Exit(stop), 340) then
            nearby[#nearby + 1] = stop
        end
    end
    if #nearby == 0 or QuestLoomRouter.FindNearbyTurnIn(ready, start) then return stops end
    table.sort(nearby, function(a, b) return Distance(start, a) < Distance(start, b) end)

    local cache = {}
    local function Travel(from, to)
        local row = cache[from]
        if not row then row = {} cache[from] = row end
        if row[to] == nil then row[to] = TravelSeconds(from, to) or math.huge end
        return row[to]
    end

    -- Each tour visits at most five hand-ins, so the small permutation search
    -- can price cross-town NPC legs without treating a whole town as one point.
    local function BestVisit(origin, visits, tail)
        local used, order, bestOrder, best = {}, {}, nil, math.huge
        local function Walk(from, depth, travel)
            if travel >= best then return end
            if depth > #visits then
                travel = travel + (tail and tail(from) or 0)
                if travel < best then
                    best, bestOrder = travel, { unpack(order) }
                end
                return
            end
            for index, point in ipairs(visits) do
                if not used[index] then
                    used[index], order[depth] = true, point
                    Walk(point, depth + 1, travel + Travel(from, point))
                    used[index], order[depth] = nil, nil
                end
            end
        end
        Walk(origin, 1, 0)
        return best, bestOrder
    end

    local bestPair, bestSingle
    local function Compare(a, b)
        local future, together = { a.xpTurnIn }, { unpack(ready) }
        if b then future[2] = b.xpTurnIn end
        for _, point in ipairs(future) do together[#together + 1] = point end
        local function Objectives(origin, first, second)
            local length = Travel(origin, first)
            local exit = QuestLoomRouter.Exit(first)
            if second then length, exit = length + Travel(exit, second), QuestLoomRouter.Exit(second) end
            return length, exit
        end
        local function WorkFirst(first, second)
            local length, exit = Objectives(start, first, second)
            local onward, order = BestVisit(exit, together)
            return length + onward, order
        end
        local readyFirst = BestVisit(start, ready, function(from)
            local length, exit = Objectives(from, a, b)
            local travel = length + BestVisit(exit, future)
            if b then
                length, exit = Objectives(from, b, a)
                travel = math.min(travel, length + BestVisit(exit, future))
            end
            return travel
        end)
        local workFirst, handIns = WorkFirst(a, b)
        local first, second = a, b
        if b then
            local reverse, reverseHandIns = WorkFirst(b, a)
            if reverse < workFirst then first, second, workFirst, handIns = b, a, reverse, reverseHandIns end
        end
        local saving = readyFirst - workFirst
        local best = b and bestPair or (not b and bestSingle)
        if saving < 8 or saving ~= saving or (best and saving <= best.saving) then return end
        if b then
            local function Split(early, late)
                local visits = { unpack(ready) }
                visits[#visits + 1] = early.xpTurnIn
                return Travel(start, early) + BestVisit(QuestLoomRouter.Exit(early), visits, function(from)
                    return Travel(from, late) + Travel(QuestLoomRouter.Exit(late), late.xpTurnIn)
                end)
            end
            if math.min(Split(a, b), Split(b, a)) + 8 < workFirst then return end
        end
        local objectiveWork = a.estimate.workSeconds + (b and b.estimate.workSeconds or 0)
        local work = objectiveWork + 15 * #together
        local xp = a.estimate.xp + (b and b.estimate.xp or 0)
        local promoted, selected, members = { first }, { [a] = true }, { [a.questID] = true }
        if b then promoted[2], selected[b], members[b.questID] = second, true, true end
        for _, point in ipairs(handIns) do
            if readySet[point] then
                promoted[#promoted + 1], selected[point], members[point.questID] = point, true, true
                xp = xp + point.estimate.xp
            end
        end
        local opening, exit = Objectives(start, first, second)
        local firstPayout = opening + objectiveWork + Travel(exit, handIns[1]) + 15
        best = { saving = saving, workFirst = workFirst + work, readyFirst = readyFirst + work, firstPayout = firstPayout,
            xp = xp, count = #together, promoted = promoted, selected = selected, members = members }
        if b then bestPair = best else bestSingle = best end
    end

    local limit = math.min(#nearby, 6)
    for i = 1, limit do
        Compare(nearby[i])
        for j = i + 1, limit do Compare(nearby[i], nearby[j]) end
    end
    -- If two tasks can share a visit, compare the full pair in both orders.
    -- A single-task tour can appear to save more only because it omits the other return trip.
    local best = bestPair or bestSingle
    if not best then return stops end
    local quick
    local fieldEntry, fieldRate = best.promoted[1], best.xp * 60 / best.workFirst
    for _, opportunity in ipairs(quickPickups and quickPickups(ready) or {}) do
        local anchor = opportunity.anchor
        if readySet[anchor] then
            local handInTime = Travel(anchor, opportunity.start) + Travel(opportunity.start, opportunity.finish) + 30
            local seconds = Travel(start, anchor) + 15 + handInTime
            local rate = (anchor.estimate.xp + opportunity.xp) * 60 / seconds
            local detour = math.max(30, handInTime + Travel(opportunity.finish, fieldEntry) - Travel(anchor, fieldEntry))
            if handInTime <= 110 and seconds + 15 <= best.firstPayout
                and opportunity.xp * 60 / detour > fieldRate and rate > fieldRate and (not quick or rate > quick.rate) then
                quick = { anchor = anchor, title = opportunity.title, xp = opportunity.xp, seconds = seconds,
                    rate = rate, unlock = opportunity.unlock, firstPayout = best.firstPayout }
            end
        end
    end
    if quick then
        local ordered = { quick.anchor }
        for _, stop in ipairs(stops) do if stop ~= quick.anchor then ordered[#ordered + 1] = stop end end
        return ordered, nil, quick
    end
    local ordered = best.promoted
    for _, stop in ipairs(stops) do if not best.selected[stop] then ordered[#ordered + 1] = stop end end
    best.promoted, best.selected = nil, nil
    return ordered, best
end

local function RouteCost(route, start, turnInWeights)
    local total, delay, previous = 0, 0, start
    for _, stop in ipairs(route) do
        total = total + QuestLoomRouter.RouteDistance(previous, stop)
            + (stop.spawnPlan and stop.spawnPlan.seconds * 7 / 1.25 or 0)
        delay = delay + (turnInWeights[stop] or 0) * math.min(total, 1500)
        previous = QuestLoomRouter.Exit(stop)
    end
    return total + delay
end

local function Reverse(route, first, last)
    while first < last do
        route[first], route[last] = route[last], route[first]
        first, last = first + 1, last - 1
    end
end

function QuestLoomRouter.Optimize(stops, start)
    local remaining, route, turnInWeights = {}, {}, {}
    local totalWeight = 0
    for _, stop in ipairs(stops) do
        remaining[#remaining + 1] = stop
        if stop.turnInCount > 0 then
            local weight = math.min(0.12 + 0.06 * stop.turnInCount, 0.36)
            turnInWeights[stop] = weight
            totalWeight = totalWeight + weight
        end
    end
    -- Keep the benefit of early turn-ins bounded even with many ready quests.
    if totalWeight > 0.65 then
        for stop, weight in pairs(turnInWeights) do turnInWeights[stop] = weight * 0.65 / totalWeight end
    end

    local current = start
    local nearby, nearbyIndex = QuestLoomRouter.FindNearbyTurnIn(remaining, start)
    if nearby then
        route[1] = table.remove(remaining, nearbyIndex)
        nearby.nearbyTurnIn = true
        current = nearby
    end
    while #remaining > 0 do
        local bestIndex, bestScore
        for i, stop in ipairs(remaining) do
            local distance = QuestLoomRouter.RouteDistance(current, stop)
            local score = distance - (turnInWeights[stop] or 0) * math.min(distance, 1500)
            if not bestScore or score < bestScore
                or (score == bestScore and stop.label < remaining[bestIndex].label) then
                bestIndex, bestScore = i, score
            end
        end
        local nextStop = table.remove(remaining, bestIndex)
        route[#route + 1] = nextStop
        current = QuestLoomRouter.Exit(nextStop)
    end

    -- Refine both travel distance and time to ready turn-ins.
    local changed, passes = true, 0
    local firstMutable = nearby and 2 or 1
    while changed and passes < 8 and #route > firstMutable do
        changed, passes = false, passes + 1
        local oldCost = RouteCost(route, start, turnInWeights)
        for i = firstMutable, #route - 1 do
            for j = i + 1, #route do
                Reverse(route, i, j)
                local newCost = RouteCost(route, start, turnInWeights)
                if newCost + 0.01 < oldCost then
                    oldCost, changed = newCost, true
                else
                    Reverse(route, i, j)
                end
            end
        end
    end
    return route
end

local MAX_HUB_APPROACH_EXTRA = 220
local LOCAL_OBJECTIVE_REACH, MAX_HUB_DETOUR = 1100, 750

local function FinishBeforePickupHubs(handIns, start)
    local current = start
    for index = 1, #handIns - 1 do
        local hub = handIns[index]
        if hub.completionHub and DirectTravelSeconds(current, hub)
            and (Distance(current, hub) > NEARBY_TURN_IN_YARDS or (terrain and terrain.Blocks(current, hub))) then
            local budget = QuestLoomRouter.RouteDistance(current, hub) + MAX_HUB_APPROACH_EXTRA
            for later = index + 1, #handIns do
                local other = handIns[later]
                if not other.completionHub and DirectTravelSeconds(current, other)
                    and QuestLoomRouter.RouteDistance(current, other) <= budget then
                    table.insert(handIns, index, table.remove(handIns, later))
                    other.completionBeforeHub = hub.completionHub
                    break
                end
            end
        end
        current = handIns[index]
    end
end

local function ClearLocalObjectiveBeforeHub(ordered, start)
    local current, index = start, 1
    while index < #ordered do
        local hub = ordered[index]
        -- Don't cross into a new quest hub and immediately backtrack for a
        -- nearby solo objective. Price the detour from the preceding stop.
        if hub.completionHub and current.mapID ~= hub.mapID and DirectTravelSeconds(current, hub)
            and Distance(current, hub) > NEARBY_TURN_IN_YARDS then
            local direct = QuestLoomRouter.RouteDistance(current, hub)
            for later = index + 1, #ordered do
                local other = ordered[later]
                local exit = QuestLoomRouter.Exit(other)
                if other.kind == "objective" and other.turnInCount == 0 and not other.xpGroup and not other.fieldStep
                    and other.mapID == current.mapID and exit.mapID == current.mapID
                    and DirectTravelSeconds(current, other) and DirectTravelSeconds(exit, hub) then
                    local approach = QuestLoomRouter.RouteDistance(current, other)
                    local detour = approach + QuestLoomRouter.RouteDistance(exit, hub) - direct
                    local returnCost = QuestLoomRouter.RouteDistance(hub, other)
                    local budget = math.min(MAX_HUB_DETOUR, direct * .45, returnCost * .6)
                    if approach <= LOCAL_OBJECTIVE_REACH and detour <= budget then
                        table.insert(ordered, index, table.remove(ordered, later))
                        other.completionBeforeHub = hub.completionHub
                        index = index + 1 -- Consider at most one local stop before each hub.
                        break
                    end
                end
            end
        end
        current = QuestLoomRouter.Exit(ordered[index])
        index = index + 1
    end
end

function QuestLoomRouter.OrderForCompletion(stops, start, sort)
    -- Rank quest states before the selected sort. Route order optimizes each
    -- tier from the end of the previous one so it can't cross the priority boundary.
    local tiers, ordered = { {}, {}, {} }, {}
    for _, stop in ipairs(stops) do
        stop.completionBeforeHub = nil
        local rank = stop.turnInCount > 0 and 1 or stop.completionStarted and 2 or 3
        local tier = tiers[rank]
        tier[#tier + 1] = stop
    end
    local current = start
    for rank, tier in ipairs(tiers) do
        if #tier > 0 then
            if sort == "route" then tier = QuestLoomRouter.Optimize(tier, current)
            else table.sort(tier, function(a, b) return QuestLoomRouter.QuestLess(a, b, sort) end) end
            if rank == 1 then FinishBeforePickupHubs(tier, current) end
            for _, stop in ipairs(tier) do ordered[#ordered + 1] = stop end
            current = QuestLoomRouter.Exit(ordered[#ordered])
        end
    end
    ClearLocalObjectiveBeforeHub(ordered, start)
    return ordered
end

function QuestLoomRouter.AddPickups(route, pickups, start)
    local pickupsOnly = #route == 0
    local first = route[1]
    local keepTurnInFirst = first and first.turnInCount > 0 and Distance(start, first) <= NEARBY_TURN_IN_YARDS
    local detourBudget = pickupsOnly and 500 or 150
    for _ = 1, 6 do
        local pickupIndex, routeIndex, bestDetour, bestScore
        local maxDetour = #route == 0 and 400 or pickupsOnly and 120 or 75
        local limit = math.min(maxDetour, detourBudget)
        for index, stop in ipairs(pickups) do
            local confirmed = stop.pickupCount - stop.possiblePickupCount
            local penalty = confirmed == 0 and maxDetour + 31 or 0
            -- Prefer hubs that offer several quests when the extra travel is comparable.
            local benefit = math.min(3, confirmed > 0 and confirmed or stop.pickupCount)
            local previous = start
            for nextIndex, nextStop in ipairs(route) do
                local toPickup = QuestLoomRouter.RouteDistance(previous, stop)
                local fromPickup = QuestLoomRouter.RouteDistance(stop, nextStop)
                local direct = QuestLoomRouter.RouteDistance(previous, nextStop)
                local keepConfirmedFirst = pickupsOnly and nextIndex == 1 and confirmed == 0
                    and nextStop.pickupCount > nextStop.possiblePickupCount
                local preserveFirst = nextIndex == 1 and (keepTurnInFirst or keepConfirmedFirst)
                -- Large placeholder distances mean there is no shared coordinate space.
                if not preserveFirst and math.max(toPickup, fromPickup, direct) < 100000 then
                    local detour = math.max(0, toPickup + fromPickup - direct)
                    local score = (detour + 30) / benefit + penalty
                    if detour <= limit and (not bestScore or score < bestScore) then
                        pickupIndex, routeIndex, bestDetour, bestScore = index, nextIndex, detour, score
                    end
                end
                previous = QuestLoomRouter.Exit(nextStop)
            end
            local distance = QuestLoomRouter.RouteDistance(previous, stop)
            local score = (distance + 30) / benefit + penalty
            if distance <= limit and (not bestScore or score < bestScore) then
                pickupIndex, routeIndex, bestDetour, bestScore = index, #route + 1, distance, score
            end
        end
        if not pickupIndex then break end
        table.insert(route, routeIndex, table.remove(pickups, pickupIndex))
        detourBudget = detourBudget - bestDetour
    end
end

local function CopyXPPickup(source, slots, shared)
    local stop = {}
    for key, value in pairs(source) do stop[key] = value end
    stop.questIDs, stop.questNames = {}, {}
    stop.pickupCount = math.min(slots, source.pickupCount)
    stop.possiblePickupCount = math.max(0, stop.pickupCount - (source.pickupCount - source.possiblePickupCount))
    if source.pickups then stop.pickups = {} end
    for index = 1, stop.pickupCount do
        stop.questIDs[index], stop.questNames[index] = source.questIDs[index], source.questNames[index]
        if stop.pickups then stop.pickups[index] = source.pickups[index] end
    end
    stop.sharedPickupTargets = shared
    return stop
end

-- These are cheap preparatory stops, not XP estimates for unaccepted quests.
-- Keep the accepted quests in XP order and revisit the decision on acceptance.
function QuestLoomRouter.AddXPPickup(route, pickups, start, slots, sharesTargets)
    if #pickups == 0 then return end
    local first = route[1]
    local best, bestScore, bestShared
    if slots > 0 then
        local siteCounts = {}
        for _, stop in ipairs(pickups) do
            if stop.pickupSite then siteCounts[stop.pickupSite] = (siteCounts[stop.pickupSite] or 0) + 1 end
        end
        for _, stop in ipairs(pickups) do
            local approach = QuestLoomRouter.RouteDistance(start, stop)
            local confirmed = math.min(slots, stop.pickupCount - stop.possiblePickupCount)
            local count = math.min(slots, stop.pickupCount)
            local maxApproach = first and (confirmed > 0 and 150 or 120)
                or (confirmed > 0 and 260 or 170)
            if count > 0 and approach <= maxApproach then
                local extra = approach
                if first then
                    local onward = QuestLoomRouter.RouteDistance(stop, first)
                    local direct = QuestLoomRouter.RouteDistance(start, first)
                    if math.max(onward, direct) < 100000 then extra = math.max(0, approach + onward - direct) end
                end
                local shared = sharesTargets and sharesTargets(stop, count)
                local atHand = approach <= (confirmed > 0 and 95 or 70)
                local detourLimit = (confirmed > 0 and 75 or 48) + (shared and 35 or 0)
                if not first or atHand or extra <= detourLimit then
                    local useful = math.min(3, confirmed + (count - confirmed) * .65)
                    local score = (approach * .35 + extra + 24) / useful
                        + (confirmed == 0 and 75 or 0) - (shared and 25 or 0)
                    if count < slots and (siteCounts[stop.pickupSite] or 0) > 1 then score = score - 25 end
                    if not bestScore or score < bestScore then best, bestScore, bestShared = stop, score, shared end
                end
            end
        end
    end
    if best or slots == 0 then
        local turnIn, index = QuestLoomRouter.FindNearbyTurnIn(route, start)
        if turnIn then
            if index > 1 then table.insert(route, 1, table.remove(route, index)) end
            turnIn.nearbyTurnIn = true
            return
        end
    end
    if not best then return end
    local stop = CopyXPPickup(best, slots, bestShared)
    table.insert(route, 1, stop)
    local remaining = slots - stop.pickupCount
    if remaining <= 0 then return end

    -- A second giver in the same cluster is worth visiting before leaving.
    -- A known building can include separate floors, even on the same zone map.
    local follow, followScore, followShared
    local direct = first and QuestLoomRouter.RouteDistance(stop, first)
    for _, candidate in ipairs(pickups) do
        if candidate ~= best and candidate.mapID == stop.mapID then
            local sameSite = stop.pickupSite and stop.pickupSite == candidate.pickupSite
            local leg = QuestLoomRouter.RouteDistance(stop, candidate)
            if leg <= (sameSite and 65 or 45) then
                local extra = leg
                if direct and direct < 100000 then
                    local onward = QuestLoomRouter.RouteDistance(candidate, first)
                    if onward < 100000 then extra = math.max(0, leg + onward - direct) end
                end
                if extra <= (sameSite and 110 or 70) then
                    local count = math.min(remaining, candidate.pickupCount)
                    local confirmed = math.min(count, candidate.pickupCount - candidate.possiblePickupCount)
                    local shared = sharesTargets and sharesTargets(candidate, count)
                    local score = (leg + extra + 20) / math.min(3, confirmed + (count - confirmed) * .65)
                        + (confirmed == 0 and 40 or 0) - (sameSite and 60 or 0) - (shared and 20 or 0)
                    if not followScore or score < followScore then follow, followScore, followShared = candidate, score, shared end
                end
            end
        end
    end
    if follow then table.insert(route, 2, CopyXPPickup(follow, remaining, followShared)) end
end
