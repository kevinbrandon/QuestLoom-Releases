local _, addon = ...
local QuestLoomRouter = {}
addon.Router = QuestLoomRouter

-- A travel instruction is indexed by the leg it starts, so its departure
-- belongs to the preceding waypoint. Leg one departs from the player.
function QuestLoomRouter.HearthDeparture(plan)
    while plan and plan.kind == "flight" do plan = plan.nextTravel end
    if plan and plan.kind == "hearth" and plan.index > 1 then return plan.index - 1, plan.name end
end

function QuestLoomRouter.TravelAfter(plan)
    if not plan or plan.index <= 1 then return end
    local action = plan.kind == "flight" and ("fly to " .. plan.to.name:match("^[^,]+")) or ("hearth to " .. plan.name)
    return "After #" .. (plan.index - 1) .. ", " .. action
end

function QuestLoomRouter.NormalizeTrailLegs(value)
    if value == "all" then return value end
    if type(value) == "number" and value >= 0 and value % 1 == 0 then return value end
    return 2
end

local validSort = { route=true, travel=true, areas=true, region=true, difficulty=true, distance=true, xp=true, gold=true, name=true, teammates=true, log=true, items=true }

-- The primary field remains readable by older clients and single-sort saves.
function QuestLoomRouter.Strategies(options)
    local first = validSort[options.partyQuestSort] and options.partyQuestSort or "route"
    local order, seen = {first}, {[first]=true}
    if type(options.sortThen) == "table" then
        for _, id in ipairs(options.sortThen) do
            if validSort[id] and not seen[id] then
                order[#order+1], seen[id] = id, true
            end
        end
    end
    return order
end

-- A standalone item strategy still plans efficient travel inside each tier.
function QuestLoomRouter.PriorityOrder(options)
    if options.sortThen or options.partyQuestSort == "region" or options.partyQuestSort == "difficulty" then
        return QuestLoomRouter.Strategies(options)
    end
    if options.partyQuestSort == "items" then return {"items", "route"} end
end

function QuestLoomRouter.SetStrategies(options, order)
    options.partyQuestSort = order[1] or "route"
    options.sortThen = #order > 1 and {unpack(order, 2)} or nil
end

function QuestLoomRouter.UsesSort(options, id)
    if options.partyQuestSort == id then return true end
    if type(options.sortThen) == "table" then
        for _, other in ipairs(options.sortThen) do
            if other == id then return true end
        end
    end
    return false
end

function QuestLoomRouter.QuestLess(a, b, sort)
    if sort == "xp" or sort == "gold" then
        local aRate = a.estimate and a.estimate.rate or -math.huge
        local bRate = b.estimate and b.estimate.rate or -math.huge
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
    if a.questID and a.questID == b.questID then return (a.objectiveIndex or 0) < (b.objectiveIndex or 0) end
    return (a.id or a.questID) < (b.id or b.questID)
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    if Readable(value) and type(value) == "number" and value >= 0 and value < math.huge then return value end
end

local function ReadDifficultyValue(getter, ...)
    if getter then
        local ok, value = pcall(getter, ...)
        if ok and Readable(value) then return value end
    end
end

function QuestLoomRouter.DifficultyContext()
    return {
        level = Number(ReadDifficultyValue(UnitLevel, "player")),
        greenRange = Number(ReadDifficultyValue(C_QuestLog and C_QuestLog.GetTrivialRange))
            or Number(ReadDifficultyValue(_G.GetQuestGreenRange)),
        atCap = ReadDifficultyValue(IsPlayerAtEffectiveMaxLevel) == true or ReadDifficultyValue(UnitXPMax, "player") == 0,
    }
end

local difficultyBands = { "grey", "green", "yellow", "orange", "red" }
local difficultyRanks = {}
for rank, band in ipairs(difficultyBands) do difficultyRanks[band] = rank end
QuestLoomRouter.DifficultyBands = difficultyBands

function QuestLoomRouter.DifficultyRank(band)
    return difficultyRanks[band] or 0
end

function QuestLoomRouter.SortDifficultyRank(band)
    return difficultyRanks[band] or 3.5 -- Unknown falls between yellow and orange.
end

function QuestLoomRouter.WithinDifficulty(band, ceiling)
    local limit, rank = difficultyRanks[ceiling], difficultyRanks[band]
    return not limit or (rank ~= nil and rank <= limit)
end

local function SuggestedLevel(value)
    if Readable(value) and type(value) == "number" and (value == -1 or value > 0 and value < math.huge) then return value end
end

function QuestLoomRouter.QuestDifficulty(id, suggested, player)
    if not Number(id) or id == 0 then return end
    local level = SuggestedLevel(suggested)
        or SuggestedLevel(ReadDifficultyValue(C_QuestLog and C_QuestLog.GetQuestDifficultyLevel, id))
        or SuggestedLevel(ReadDifficultyValue(addon.QuestieLocations and addon.QuestieLocations.QuestLevel, id))
    if level == -1 then level = player.level end -- Scaling quests follow the character.
    local native = _G.C_PlayerInfo and _G.C_PlayerInfo.GetContentDifficultyQuestForPlayer
    local hasData = C_QuestLog and C_QuestLog.HaveQuestData or HaveQuestData
    -- Uncached IDs can report Fair for any level. Prefer the log/DB estimate until data arrives.
    if native and (not hasData or ReadDifficultyValue(hasData, id) == true) then
        local relative = Number(ReadDifficultyValue(native, id)) -- Enum.RelativeContentDifficulty starts at zero.
        local band = relative and difficultyBands[relative + 1]
        if band then return band, level end
    end
    return QuestLoomRouter.LevelDifficulty(level, player)
end

function QuestLoomRouter.LevelDifficulty(level, player)
    if not level or not player.level or player.level == 0 then return nil, level end
    local delta = level - player.level
    if delta >= 5 then return "red", level end
    if delta >= 3 then return "orange", level end
    if delta >= -2 then return "yellow", level end
    if player.greenRange then return -delta <= player.greenRange and "green" or "grey", level end
    return nil, level
end

local difficultyTiers = { lastGreen = 1, nearGrey = 2, normal = 3, orange = 4, red = 5 }
QuestLoomRouter.DifficultyTiers = difficultyTiers

function QuestLoomRouter.DifficultyTier(stop, player, prioritizeGreen)
    if stop.kind == "objective" then return difficultyTiers[stop.difficulty] or difficultyTiers.normal end
    if stop.kind == "turnIn" and stop.difficulty == "green" and not player.atCap
        and player.level and stop.level and player.greenRange then
        -- Measure against today's inclusive cutoff. The client can widen its range on level-up.
        local margin = stop.level + player.greenRange - player.level
        if (margin == 0 or margin == 1) and QuestLoomRouter.RewardXP(stop.questID) ~= 0 then
            local tier = margin == 0 and difficultyTiers.lastGreen or difficultyTiers.nearGrey
            return prioritizeGreen == false and difficultyTiers.normal or tier, true
        end
    end
    return difficultyTiers.normal
end

function QuestLoomRouter.UrgentTurnIn(stop)
    return stop and stop.difficultyTier and stop.difficultyTier < difficultyTiers.normal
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

-- Build once per quest, only when difficulty is an active priority.
-- Keep the native counts even when there is no objective database.
function QuestLoomRouter.DifficultyProfile(id)
    local rows = ReadDifficultyValue(C_QuestLog and C_QuestLog.GetQuestObjectives, id)
    local function Usable(value)
        return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
    end
    local tag = ReadDifficultyValue(C_QuestLog and C_QuestLog.GetQuestTagInfo, id)
    local elite = Enum and Enum.QuestTag and Enum.QuestTag.Elite
    local profile = {}
    if Usable(tag) then
        profile.elite = (elite and Number(tag.tagID) == elite) or (Readable(tag.tagName) and tag.tagName == "Elite")
    elseif elite and tag == elite then profile.elite = true end
    if not Usable(rows) then return profile end
    for _, row in ipairs(rows) do if not Usable(row) then return profile end end
    profile.rows = rows
    local locations = addon.QuestieLocations
    if #rows > 0 and locations and locations.DifficultyTargets then
        profile.targets = locations.DifficultyTargets(id, rows)
    end
    return profile
end

-- Order by quest color, encounter type, then estimated remaining work.
-- Keep these comparisons independent so a long normal quest never becomes
-- an elite encounter. Unknown colors follow yellow and precede orange.
local function DifficultyKey(stop, threat, work)
    if stop.kind == "turnIn" then return "0" end
    -- Fixed widths let OrderByPriority reuse its scalar comparison and tie handling.
    local color = 2 * QuestLoomRouter.SortDifficultyRank(stop.difficulty)
    return string.format("%02d%d%09d", color, threat or 0, math.min(999999999, math.ceil(work or 35)))
end

function QuestLoomRouter.AssessDifficulty(stop, player, profile)
    if stop.kind == "turnIn" then
        stop.difficultyKey, stop.difficultyReason = DifficultyKey(stop), "Ready to turn in"
        return
    end
    local threat = profile.elite and 2 or stop.xpGroup and 1 or 0
    local work, count, unit, highest = 0, 0
    local completeCounts = true
    local locations = addon.QuestieLocations
    for index, row in ipairs(profile.rows or {}) do
        local have, need, kind, done = QuestLoomRouter.ObjectiveProgress(row)
        if (not stop.objectiveIndex or index == stop.objectiveIndex) and done ~= true
            and not (have and need and need > 0 and have >= need) then
            -- An uncounted event still requires work. Don't invent a kill or item count.
            if not have or not need or need == 0 then completeCounts = false end
            local amount = need and need > 0 and need - (have or 0) or 1
            local action = locations and locations.ObjectiveAction and locations.ObjectiveAction(kind, row.text)
            local kill = not action and (kind == "monster" or kind == "killcredit")
            local group = profile.targets and profile.targets[index]
            local rank, level, chance
            if group and not action then
                rank, level, chance = locations.DifficultyEnemy(group, stop.npcID, kind == "item")
            end
            -- Rank 4 denotes a rare, not a rare elite.
            if rank == 3 then threat = 3
            elseif rank == 1 or rank == 2 then threat = math.max(threat, 2) end
            local seconds = action and 8 or objectiveSeconds[kind] or 35
            if kill or level or chance then
                level = Number(level)
                if level and level > 0 then highest = math.max(highest or 0, level) end
                local delta = level and level > 0 and player.level and level - player.level or 0
                if chance and chance > 0 then seconds = objectiveSeconds.monster / chance end
                seconds = seconds * (1 + math.max(-5, delta) * (delta > 0 and .25 or .08))
            end
            work = work + amount * seconds
            local label = kill and "kill" or kind == "item" and "item" or "step"
            unit = unit and unit ~= label and "step" or label
            count = count + amount
        end
    end
    stop.difficultyKey = DifficultyKey(stop, threat, count > 0 and work or nil)
    local label = stop.difficulty and stop.difficulty:gsub("^%l", string.upper) or "Unknown difficulty"
    if threat > 0 then label = label .. (threat == 3 and " · Boss" or threat == 2 and " · Elite" or " · Group") end
    if highest then label = label .. " · Enemy Lv " .. highest end
    if count > 0 and (completeCounts or unit == "step") then
        label = label .. " · " .. count .. " " .. unit .. (count == 1 and "" or "s") .. " left"
    end
    stop.difficultyReason = label
end

local terrain, travelContext

function QuestLoomRouter.SetTravelContext(context)
    travelContext = context
end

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

QuestLoomRouter.TravelSeconds = TravelSeconds

-- Raw walking costs stay available for station approaches, local detours and
-- the Hearthstone comparison. Long-distance scoring uses the same taxi quote
-- as the tracker, including the cost to reach and leave each station.
local function JourneySeconds(from, to)
    if not from or not to then return end
    if travelContext then return travelContext:TravelSeconds(from, to) end
    return TravelSeconds(from, to)
end

local HAND_IN_SECONDS = 15

local function EstimateTime(estimate, id, start, target, turnIn, complete, groupQuest)
    local plan = target.spawnPlan
    if target.fieldStep then return end
    local travel, approach, approachFare = JourneySeconds(start, target)
    if not travel then return end
    local seconds, travelTotal = HAND_IN_SECONDS + travel, travel
    local fare = approachFare or 0
    if not complete then
        if groupQuest then return end
        local work = target.completionWork
        if not work then
            local remaining = QuestLoomRouter.ObjectiveWork(id, plan and plan.covered)
            if remaining then work = 15 + remaining + (plan and plan.seconds or 0) end
        end
        local nextLeg, departure, departureFare = JourneySeconds(plan and plan.exit or target, turnIn)
        if not work or not nextLeg then return end
        travelTotal = travel + nextLeg
        fare = fare + (departureFare or 0)
        estimate.terrain = approach and departure and "Terrain-aware travel"
            or (approach or departure) and "Partly terrain-aware travel"
        if approach == "Flight path" or departure == "Flight path" then estimate.terrain = "Includes flight travel" end
        estimate.workSeconds = work
        seconds = seconds + estimate.workSeconds + nextLeg
        if plan and not estimate.gold then
            estimate.killXP = plan.killXP
            if estimate.questXP and plan.killXP then estimate.xp = estimate.questXP + plan.killXP end
        end
    elseif approach then estimate.terrain = approach == "Flight path" and "Includes flight travel" or "Terrain-aware travel" end
    estimate.approachSeconds, estimate.afterApproachSeconds = travel, seconds - travel
    estimate.travelSeconds = travelTotal
    estimate.seconds = math.max(30, seconds)
    return fare
end

function QuestLoomRouter.EstimateXP(id, start, target, turnIn, complete, groupQuest)
    local xp = QuestLoomRouter.RewardXP(id)
    local estimate = { xp = xp, questXP = xp }
    EstimateTime(estimate, id, start, target, turnIn, complete, groupQuest)
    if estimate.xp and estimate.seconds then estimate.rate = estimate.xp * 60 / estimate.seconds end
    return estimate
end

function QuestLoomRouter.EstimateGold(id, start, target)
    local reward = target and target.goldReward
    local partial
    if reward == nil then
        reward, partial = addon.QuestGold.Reward(id)
        if target and not partial then target.goldReward = reward end
    end
    local estimate = { gold = true, copper = reward, partial = partial }
    if target then
        local fare = EstimateTime(estimate, id, start, target, target.xpTurnIn, target.kind == "turnIn", target.xpGroup)
        if fare and reward then
            estimate.fare = fare
            estimate.copper = reward - fare
            estimate.rate = estimate.copper * 3600 / estimate.seconds
        end
    end
    return estimate
end

function QuestLoomRouter.EstimateLabel(estimate, compact)
    local xp = estimate and estimate.xp
    local seconds = estimate and estimate.seconds
    local rate = estimate and estimate.rate
    local format = BreakUpLargeNumbers or tostring
    local text = xp and ((estimate.killXP and estimate.killXP > 0 and "~" or "") .. format(xp) .. " XP")
        or "XP unknown"
    if estimate and estimate.gold then
        text = estimate.copper and ((estimate.partial and "At least " or "") .. addon.QuestGold.Coins(estimate.copper))
            or "Gold unknown"
    end
    if seconds then
        text = text .. (seconds < 60 and string.format(" · ~%d sec", math.floor(seconds + 0.5))
            or string.format(" · ~%.1f min", seconds / 60))
    else
        text = text .. " · Time unknown"
    end
    if compact then return seconds and (text .. " total") or text end
    if rate and estimate.gold then return text .. " · ~" .. addon.QuestGold.Coins(rate) .. "/hr" end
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

-- Express detour budgets in walking-equivalent yards, comparing the actual
-- travel options before inserting a pickup into a leg.
function QuestLoomRouter.JourneyDistance(from, to)
    local seconds = travelContext and JourneySeconds(from, to)
    return seconds and seconds * 7 / 1.25 or QuestLoomRouter.RouteDistance(from, to)
end

local SITE_SIZE, POCKET_SIZE, POCKET_REACH = 22, 100, 270
local AVAILABILITY, REVISIT_SECONDS = 0.80, 110
local MAX_PASSES, MAX_ANCHORS = 10, 10

local function SpawnCell(position, size)
    return math.floor(position.worldX / size) .. ":" .. math.floor(position.worldY / size)
end

local function EncounterSite(at, siteCenters)
    local x, y = math.floor(at.worldX / SITE_SIZE), math.floor(at.worldY / SITE_SIZE)
    local column = siteCenters[x]
    if column and column[y] then return column[y] end
    for i = x - 1, x + 1 do
        local neighbors = siteCenters[i]
        if neighbors then
            for j = y - 1, y + 1 do
                local site = neighbors[j]
                if site and Distance(at, site.at) <= 14 then return site end
            end
        end
    end
    if not column then column = {} siteCenters[x] = column end
    local site = { at = at }
    column[y] = site
    return site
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

local function SweepLegsFrom(legs, from)
    local row = legs[from]
    if not row then row = {} legs[from] = row end
    return row
end

local function SweepLeg(row, from, to, direct)
    local seconds = not (terrain and terrain.Blocks(from, to)) and (direct or DirectTravelSeconds(from, to)) or false
    row[to] = seconds
    return seconds
end

-- Compact in place after the first search of each pass. Preserve tie
-- order and leave the original list intact for revisits and map shading.
local function NearestUnvisited(input, pool, current, visited)
    local x, y, nearest, best = current.worldX, current.worldY, math.huge
    local count = 0
    for i = 1, #input do
        local point = input[i]
        if point.cell ~= visited then
            count = count + 1
            pool[count] = point
            local dx, dy = x - point.at.worldX, y - point.at.worldY
            local squared = dx*dx + dy*dy
            if squared < nearest then best, nearest = point, squared end
        end
    end
    for i = #pool, count + 1, -1 do pool[i] = nil end
    if best then return best, 1.25 * math.sqrt(nearest) / 7 end
end

local function NearerSeed(a, b)
    return a.seedDistance < b.seedDistance
end

local function ModelSweep(seed, points, requirements, level, partySize, atMax, legs)
    local remaining, covered, nearby = {}, {}, {}
    for index, amount in pairs(requirements) do
        remaining[index], covered[index] = amount, true
    end
    local seedLegs = legs and SweepLegsFrom(legs, seed.at)
    local uniform = not legs and seed.singleCredit
    for _, point in ipairs(points) do
        -- Sorted by distance from the same player. Later sites cannot be in reach.
        if point.distance > seed.distance + POCKET_REACH then break end
        local dx, dy = seed.at.worldX - point.at.worldX, seed.at.worldY - point.at.worldY
        local squared = dx*dx + dy*dy
        if squared <= POCKET_REACH * POCKET_REACH then
            local travel = true
            if seedLegs then
                travel = seedLegs[point.at]
                if travel == nil or (travel and travel < 0) then
                    travel = SweepLeg(seedLegs, seed.at, point.at, travel and -travel)
                end
            end
            if travel then
                if uniform and (point.source.index ~= seed.source.index or point.singleCredit ~= uniform
                    or point.combat ~= seed.combat) then uniform = nil end
                point.seedDistance = squared
                nearby[#nearby + 1] = point
            end
        end
    end
    if #nearby > 52 then
        table.sort(nearby, NearerSeed)
        for index = #nearby, 53, -1 do nearby[index] = nil end
    end
    -- A partial sweep can never satisfy a quest. Reject split objectives
    -- before simulating revisits to a pocket missing one of the tasks.
    for task in pairs(requirements) do
        if not seed.credits[task] then
            local found = false
            for _, point in ipairs(nearby) do
                if point.credits[task] then found = true break end
            end
            if not found then return end
        end
    end
    local current = seed.at
    local seconds, kills, killXP, firstPass, firstDrops, passes = 0, 0, 0, {}, 0, 0
    local assumedDrops, firstPassKills
    local function Gain(point)
        if point.singleCredit then
            local gain = math.min(remaining[point.source.index], point.singleCredit)
            return gain, gain / point.singleCredit
        end
        local benefit, fraction = 0, 0
        for task, source in pairs(point.credits) do
            local credit = source.credit * AVAILABILITY
            local gain = math.min(remaining[task], credit)
            benefit = benefit + gain
            fraction = math.max(fraction, gain / credit)
        end
        return benefit, fraction
    end
    local pool, seen = uniform and {}, not uniform and {}
    while next(covered) and passes < MAX_PASSES do
        passes = passes + 1
        local actions, nextVisit = 0, seconds + REVISIT_SECONDS
        local candidates, visited = nearby, nil
        while actions < 38 do
            local best, value, part, leg
            if passes == 1 and actions == 0 then
                value, part = Gain(seed)
                if value > 0 then best, leg = seed, 0 end
            elseif uniform then
                -- When every encounter gives identical credit for the same
                -- combat time, only the distance can change the winner.
                local credit, portion = Gain(seed)
                if credit <= 0 then break end
                best, leg = NearestUnvisited(candidates, pool, current, visited)
                candidates, part = pool, portion
            else
                local costs = legs and SweepLegsFrom(legs, current)
                for _, point in ipairs(nearby) do
                    if seen[point.cell] ~= passes then
                        local credit, portion = Gain(point)
                        if credit > 0 then
                            local cost = costs and costs[point.at]
                            if not costs then
                                local dx, dy = current.worldX - point.at.worldX, current.worldY - point.at.worldY
                                cost = 1.25 * math.sqrt(dx*dx + dy*dy) / 7
                            elseif cost == nil then
                                local direct = DirectTravelSeconds(current, point.at)
                                -- A negative cost is an unchecked direct leg. Don't run
                                -- the barrier test unless the leg could beat the best.
                                cost = direct > 0 and -direct or SweepLeg(costs, current, point.at, direct)
                                costs[point.at] = cost
                            end
                            if cost then
                                local travel = cost < 0 and -cost or cost
                                local score = (travel + point.combat * portion) / credit
                                if (not value or score < value)
                                    and (cost >= 0 or SweepLeg(costs, current, point.at, travel)) then
                                    best, value, part, leg = point, score, portion, travel
                                end
                            end
                        end
                    end
                end
            end
            if not best then break end
            actions = actions + 1
            if uniform then visited = best.cell else seen[best.cell] = passes end
            current = best.at
            seconds = seconds + leg + best.combat * part
            local expectedKills = part * AVAILABILITY
            kills = kills + expectedKills
            killXP = killXP + (atMax and 0 or QuestLoomRouter.MobXP(best.source.level, level) * expectedKills / partySize)
            if passes == 1 then firstPass[#firstPass + 1] = best.at end
            for task, source in pairs(best.credits) do
                local gain = math.min(remaining[task], source.credit * expectedKills)
                if passes == 1 and source.item then firstDrops = firstDrops + gain end
                if source.assumed and gain > 0 then assumedDrops = true end
                remaining[task] = remaining[task] - gain
                if remaining[task] < 0.0001 then remaining[task], covered[task] = 0, nil end
            end
            if not next(covered) then break end
        end
        if actions == 0 then return end
        if passes == 1 then firstPassKills = kills end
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
    return { entry = seed.at, exit = current, path = bends, label = seed.source.label, npcID = seed.source.npcID,
        locations = #firstPass, passes = passes, kills = kills, firstPassKills = firstPassKills,
        firstDrops = firstDrops, assumedDrops = assumedDrops,
        killXP = math.floor(killXP + 0.5), seconds = seconds, covered = covered }, nearby
end

-- A cluster of interchangeable sightings is a search area. Keep the actual
-- sites so empty ground between separate groups never counts as arrival.
local function SearchArea(seed, nearby)
    local sites, seen = {}, {}
    for _, point in ipairs(nearby) do
        if not seen[point.cell] then
            for task in pairs(seed.credits) do
                if point.credits[task] then
                    sites[#sites + 1], seen[point.cell] = point.at, true
                    break
                end
            end
        end
    end
    if #sites >= 3 then return sites end
end

function QuestLoomRouter.PlanSpawnSweep(raw, start, native, level, partySize, atMax, turnIn, reward)
    if not start.continentID or not start.worldX or not start.worldY
        or (native and start.mapID ~= native.mapID) or not level or level < 1 then return end
    local points, requirements, siteCenters = {}, {}, {}
    local barriers = terrain and not terrain.HasBarriers
    for _, source in ipairs(raw) do
        local at = source.at
        if at and at.continentID == start.continentID and at.worldX and at.worldY
            and source.level <= level + 5 and source.amount > 0 and source.credit > 0 then
            local cell = EncounterSite(at, siteCenters)
            local point = cell[source.npcID]
            if not point then
                local delta = source.level - level
                point = { at = at, cell = cell, source = source,
                    combat = math.max(8, 16 + math.max(-5, delta) + 4 * math.max(0, delta)),
                    distance = Distance(start, at) }
                cell[source.npcID], points[#points + 1] = point, point
                if terrain and not barriers then barriers = terrain.HasBarriers(at.mapID) end
            else
                -- Only overlapping sightings need their own credit map.
                if not point.credits then point.credits = { [point.source.index] = point.source } end
                point.credits[source.index] = source
            end
            requirements[source.index] = source.amount
        end
    end
    table.sort(points, function(a, b)
        if a.distance ~= b.distance then return a.distance < b.distance end
        if a.source.level ~= b.source.level then return a.source.level < b.source.level end
        return a.source.label < b.source.label
    end)
    if not points[1] then return end
    local nativeDistance = native and DirectTravelSeconds(start, native)
    local limit = math.min(points[1].distance + 320, nativeDistance and nativeDistance * 7 / 1.25 + 320 or math.huge)
    if points[1].distance > limit then return end
    -- Consecutive sightings often share exactly the same drop or kill
    -- credit. Share the read-only task mapping, never the position.
    local shared
    for _, point in ipairs(points) do
        if point.distance > limit + POCKET_REACH then break end
        if not point.credits then
            local source = point.source
            local prior = shared and shared[source.index]
            if not prior or prior.credit ~= source.credit or prior.item ~= source.item or prior.assumed ~= source.assumed then
                shared = { [source.index] = source }
            end
            point.credits = shared
            point.singleCredit = source.credit * AVAILABILITY
        else
            local task, source = next(point.credits)
            if not next(point.credits, task) then point.singleCredit = source.credit * AVAILABILITY end
        end
    end
    local visited, anchors, best, bestScore, bestSeed, bestNearby = {}, 0
    -- Memoize directed barrier checks only where needed. In open terrain,
    -- direct distances cost less than storing every pair across all anchors.
    local legs = barriers and {}
    for _, point in ipairs(points) do
        if anchors == MAX_ANCHORS or point.distance > limit then break end
        local cell = SpawnCell(point.at, POCKET_SIZE)
        if not visited[cell] then
            visited[cell], anchors = true, anchors + 1
            local plan, nearby = ModelSweep(point, points, requirements, level, partySize, atMax, legs)
            if plan then
                local total = 30 + plan.seconds + TravelSeconds(start, plan.entry)
                    + (turnIn and TravelSeconds(plan.exit, turnIn) or 0)
                local score = reward and (reward + plan.killXP) > 0 and total / (reward + plan.killXP) or total
                if not bestScore or score < bestScore then
                    best, bestScore, bestSeed, bestNearby = plan, score, point, nearby
                end
            end
        end
    end
    if best then best.searchArea = SearchArea(bestSeed, bestNearby) end
    return best
end

function QuestLoomRouter.Exit(stop)
    return stop.spawnPlan and stop.spawnPlan.exit or stop
end

local NEARBY_TURN_IN_YARDS = 30
local XP_LOOKAHEAD_QUESTS, XP_DELAY_WEIGHT, MIN_XP_ROUTE_GAIN = 5, 0.5, 5

-- Use quest IDs across moves and zone changes. A hub is one waypoint even
-- when it has several rows. Each quest keeps its place if the hub splits.
local function WaypointKeys(stop, priorities)
    if stop.mapKey then return {stop.mapKey} end
    if stop.kind == "bank" then return {"bank:personal"} end
    local keys = {}
    if stop.owners then
        -- A shared step retains its rank for each remaining owner when someone disconnects.
        local bit = 1
        while bit <= stop.owners do
            if math.floor(stop.owners / bit) % 2 == 1 then
                local key = table.concat({"party", stop.questID, stop.kind, bit}, ":")
                keys[#keys + 1] = stop.objectives and key .. ":" .. stop.objectives or key
            end
            bit = bit * 2
        end
        return keys
    end
    for i, id in ipairs(stop.questIDs) do
        local key = "quest:" .. id
        -- A merged hub may contain both hand-ins and pickups. Use each quest's
        -- own stage so a new objective never inherits a finished pickup's rank.
        if priorities then
            local candidate = priorities[id]
            key = key .. ":" .. (candidate and candidate.kind or "pickup")
        end
        keys[i] = stop.objectiveIndex and id == stop.questID and key .. ":" .. stop.objectiveIndex or key
    end
    if #keys == 0 then
        local key = stop.nodeKey or stop.bookID or stop.vendorGiver
            or (stop.gearItems and stop.gearItems[1] and stop.gearItems[1].key) or stop.label
        keys[1] = (stop.kind or "task") .. ":" .. key
    end
    return keys
end

function QuestLoomRouter.SameWaypoint(a, b)
    if a == b then return true end
    if not a or not b or a.kind ~= b.kind then return false end
    local left, right = WaypointKeys(a), WaypointKeys(b)
    if #left ~= #right then return false end
    for i, key in ipairs(left) do if right[i] ~= key then return false end end
    return true
end

-- Rows can still reference the preceding route until the next UI frame.
-- Accept an equivalent replacement only when it identifies a single stop.
function QuestLoomRouter.CurrentWaypoint(stops, previous)
    if not previous then return end
    for _, stop in ipairs(stops) do
        if stop == previous then return stop end
    end
    local match
    for _, stop in ipairs(stops) do
        if QuestLoomRouter.SameWaypoint(previous, stop) then
            if match then return end
            match = stop
        end
    end
    return match
end

function QuestLoomRouter.MoveWaypoint(stops, source, target, after, priorities)
    source = QuestLoomRouter.CurrentWaypoint(stops, source)
    target = QuestLoomRouter.CurrentWaypoint(stops, target)
    if not source or not target or source == target then return end
    local order, from, to = {}
    for _, stop in ipairs(stops) do
        if stop == source then
            from = #order + 1
        else
            order[#order + 1] = stop
            if stop == target then to = #order + (after and 1 or 0) end
        end
    end
    if not from or not to or from == to then return end
    table.insert(order, to, source)
    return QuestLoomRouter.WaypointOrder(order, priorities)
end

function QuestLoomRouter.WaypointOrder(order, priorities)
    local ranks = {}
    for i, stop in ipairs(order) do
        for _, key in ipairs(WaypointKeys(stop, priorities)) do ranks[key] = i end
    end
    return ranks
end

-- Keep ranks through temporary quest-log and map gaps. Append any new
-- stages that did not get an explicit place in the locked route.
function QuestLoomRouter.ExtendLockedOrder(order, ranks, priorities)
    local last = 0
    for _, rank in pairs(ranks) do last = math.max(last, rank) end
    for _, stop in ipairs(order) do
        local keys, rank = WaypointKeys(stop, priorities)
        for _, key in ipairs(keys) do
            if ranks[key] then rank = math.min(rank or math.huge, ranks[key]) end
        end
        if not rank then
            last = last + 1
            rank = last
        end
        for _, key in ipairs(keys) do ranks[key] = ranks[key] or rank end
    end
end

-- Only the original steps keep Custom active. Do this once for the entire
-- itinerary, before a party plan is split into prerequisite waves.
function QuestLoomRouter.RemainingCustomOrder(stops, ranks, priorities, skipped, skippedPickups)
    local remaining = {}
    for _, stop in ipairs(stops) do
        for _, key in ipairs(WaypointKeys(stop, priorities)) do
            local rank = ranks[key]
            if not rank and priorities then
                -- Migrate older per-character orders that stored only the quest ID.
                local legacy = key:match("^(quest:%d+):")
                local stage = key:match("^(quest:%d+:objective):%d+$")
                rank = stage and ranks[stage] or legacy and ranks[legacy]
            end
            if type(rank) == "number" then remaining[key] = rank end
        end
    end
    if not next(remaining) then return end
    -- Restore a temporarily hidden quest in its original place on Recalculate.
    if skipped and (next(skipped) or next(skippedPickups)) then
        for key, rank in pairs(ranks) do
            local id = type(key) == "string" and tonumber(key:match("^quest:(%d+)"))
            if id and (skipped[id] or skippedPickups[id]) then remaining[key] = rank end
        end
    end
    return remaining
end

function QuestLoomRouter.ApplyCustomOrder(stops, ranks, priorities, locked)
    local rank, previous = {}, {}
    for i, stop in ipairs(stops) do
        local best = math.huge
        for _, key in ipairs(WaypointKeys(stop, priorities)) do
            if type(ranks[key]) == "number" then best = math.min(best, ranks[key]) end
        end
        rank[stop], previous[stop] = stop.manualNext and 0 or best, i
        if not locked then stop.customOrder = best < math.huge or nil end
    end
    -- Unseen waypoints follow the user's list in their automatic order.
    table.sort(stops, function(a, b)
        if rank[a] ~= rank[b] then return rank[a] < rank[b] end
        return previous[a] < previous[b]
    end)
    return rank
end

-- A dragged shop keeps its place among the steps present at drop time.
-- Leave newly inserted shops in their live slots, especially a full-bag sale.
function QuestLoomRouter.RestoreDraggedShops(stops, ranks, priorities)
    local slots, known = {}, {}
    for index, stop in ipairs(stops) do
        for _, key in ipairs(WaypointKeys(stop, priorities)) do
            if ranks[key] then
                slots[#slots + 1], known[#known + 1] = index, stop
                break
            end
        end
    end
    QuestLoomRouter.ApplyCustomOrder(known, ranks, priorities, true)
    for i, stop in ipairs(known) do stops[slots[i]] = stop end
end

-- Move an unranked preparation step ahead of the visit it benefits.
-- At the staging hub, do the errand before leaving for the field.
function QuestLoomRouter.PrepareVisit(stops, anchor, start, targets, hub)
    if not anchor or anchor.customOrder then return end
    local from, visit
    for index, stop in ipairs(stops) do
        if stop == anchor then from = index end
        if not visit and stop ~= anchor and (stop.kind == "objective" or stop.kind == "turnIn") then
            for _, target in ipairs(targets) do
                if stop.mapID == target.mapID and Distance(stop, target) <= POCKET_REACH
                    and (not terrain or not terrain.Blocks(stop, target)) then
                    visit = index
                    break
                end
            end
        end
    end
    if not from or not visit or Distance(start, stops[visit]) <= NEARBY_TURN_IN_YARDS then return end
    local to = hub and Distance(start, hub) <= POCKET_REACH and 1 or visit
    while to < from do
        local stop = stops[to]
        if stop.manualNext or stop.taxiContinuation or stop.nearbyTurnIn or QuestLoomRouter.UrgentTurnIn(stop)
            or not stop.questIDs or #stop.questIDs == 0 then
            to = to + 1
        else
            break
        end
    end
    if to < from and to <= visit then
        anchor.preparationReason = hub and "Advance a quest chain before visiting this area" or "Deliver the follow-up on the return trip"
        table.insert(stops, to, table.remove(stops, from))
        return true
    end
end

function QuestLoomRouter.StopReason(stop, sort, completionist)
    if stop.mapKey then return stop.detail end
    if stop.kind == "corpse" then return "Recover your body" end
    if stop.approachHint then return stop.approachHint end
    if stop.manualNext then return "Chosen as next stop" end
    if stop.preparationReason then return stop.preparationReason end
    if stop.customOrder and #stop.questIDs > 0 and not stop.fieldStep then return "Custom route" end
    if stop.taxiContinuation then return "Continue toward the quest you flew here for" end
    if stop.beforeHearth then return "Nearby quest before leaving" end
    if stop.localObjective then return "Saves travel time on this route" end
    if QuestLoomRouter.UrgentTurnIn(stop) then return "Turn in before this quest goes grey" end
    if stop.fieldStep then return stop.fieldStep.collect and "Required quest item" or "Use the quest item" end
    if stop.kind == "vendor" then
        return stop.vendorFree == 0 and "Bags full · sell items" or ("Bags may fill · " .. stop.vendorFree .. " free")
    end
    if stop.kind == "trainer" or stop.kind == "bank" then return stop.detail end
    if stop.kind == "book" then return stop.mapName .. " · " .. stop.detail end
    if stop.kind == "gear" then
        local count = #stop.gearItems
        return count == 1 and stop.gearItems[1].name or count .. " gear upgrades"
    end
    if stop.kind == "recipe" then
        local count = #stop.recipeItems
        return (stop.recipeSeenAt and "" or "Possible · ") .. count .. (count == 1 and " recipe to buy" or " recipes to buy")
    end
    if stop.profession then return "Gathering detour" end
    if stop.xpQuick then return "Quick follow-up near this turn-in" end
    if stop.chainTravelSaved then return "Turn in now · follow-up on your route" end
    if stop.xpRoutePlan then
        return (stop.xpRoutePlan.travelSaved or 0) >= MIN_XP_ROUTE_GAIN and "Less travel across upcoming quests"
            or "Earlier XP across upcoming quests"
    end
    if stop.onWaySaving then return "Objective on the way · avoids backtracking" end
    if stop.nearbyPair then return "Nearby objective before leaving the area" end
    if stop.recentFollowUp then
        return stop.pickupCount == stop.possiblePickupCount and "Possible pickup near your turn-in"
            or "Pick up quests near your turn-in"
    end
    if stop.departurePickup then
        return stop.pickupCount == stop.possiblePickupCount and "Possible pickup before leaving the area"
            or "Pick up quests before leaving the area"
    end
    if stop.pickupDetour then
        local reason = stop.pickupCount == stop.possiblePickupCount and "Possible pickup along your route"
            or "Quest pickup along your route"
        return reason .. (stop.pickupDetour < 3 and " · on the way" or string.format(" · ~%.0fs extra travel", stop.pickupDetour))
    end
    if (stop.pickupCount or 0) > 0 and stop.pickupCount == #(stop.questIDs or {}) then
        if stop.possiblePickupCount == stop.pickupCount then return "Possible pickup · " .. (addon.QuestieLocations and addon.QuestieLocations.Source or "QuestieDB") end
        return stop.sharedPickupTargets and "Pickup shares your quest targets" or "Confirmed quest pickup"
    end
    if completionist and stop.completionTravel then
        if stop.turnInCount > 0 then
            return stop.completionBeforeHub and "Finish this before the pickup hub" or "Shorter hand-in route"
        end
        return stop.completionTravel.crossZone and "Clear this objective before leaving" or "Do this now to save travel"
    end
    if (stop.turnInCount or 0) > 1 then return "Turn in " .. stop.turnInCount .. " quests here" end
    if stop.nearbyTurnIn then return "Ready to turn in nearby" end
    if sort == "xp" and stop.estimate and stop.estimate.rate then
        return string.format("Estimated %.0f XP/min", stop.estimate.rate)
    end
    if sort == "difficulty" and stop.difficultyReason then return stop.difficultyReason end
    if sort == "region" then return "Finish this area before moving on" end
    if completionist then
        if (stop.turnInCount or 0) > 0 then return "Completionist · Ready to turn in" end
        if stop.completionStarted then return "Completionist · Finish a started quest" end
        return "Completionist · Work on an active quest"
    end
    if sort == "gold" then
        local estimate = stop.estimate
        return estimate and estimate.rate and ((estimate.partial and "At least " or "Estimated ")
            .. addon.QuestGold.Coins(estimate.rate) .. "/hr") or "Gold per hour unknown"
    end
    if sort == "items" then
        if stop.itemSource == "bags" then return "Turn in items from your bags" end
        if stop.itemSource == "bank" then return "Turn in after the bank pickup" end
        return "Route after item turn-ins"
    end
    if sort == "areas" then return "Finish nearby work in one visit" end
    if sort == "route" then return "Optimized travel order" end
    if sort == "travel" then return "Least travel across planned stops" end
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

-- Insert personal detours without disturbing protected work or reordering quest stops.
function QuestLoomRouter.PersonalStopStart(route, start)
    local lead = route[1]
    local protectFirst = lead and (lead.manualNext or lead.taxiContinuation or lead.chainTravelSaved or lead.localObjective
        or lead.vendorHandIns or lead.vendorFree == 0 or QuestLoomRouter.UrgentTurnIn(lead)
        or ((lead.turnInCount or 0) > 0 and QuestLoomRouter.FindNearbyTurnIn(route, start) == lead))
    return protectFirst and 2 or 1
end

function QuestLoomRouter.PersonalStopCost(route, start, stop, first, distance, last)
    local index, best = #route + 1, math.huge
    for i = first, last or #route + 1 do
        local from = i == 1 and start or QuestLoomRouter.Exit(route[i-1])
        local to = route[i]
        local cost = distance(from, stop)
        if to then cost = cost + distance(stop, to) - distance(from, to) end
        if cost < best then index, best = i, cost end
    end
    return best, index
end

function QuestLoomRouter.InsertPersonalStop(route, start, stop, first, distance)
    local _, index = QuestLoomRouter.PersonalStopCost(route, start, stop, first, distance)
    table.insert(route, index, stop)
end

-- Read the old stages before retiring them. A pickup is still just an
-- offer, and an existing objective becoming a turn-in is not a new quest.
function QuestLoomRouter.LockedFollowUps(stops, ranks, turnedIn)
    local previous, candidates = {}, {}
    for key in pairs(ranks) do
        local id, kind = key:match("^quest:(%d+):(%a+)")
        if not id then id, kind = key:match("^party:(%d+):(%a+):") end
        if kind == "objective" or kind == "turnIn" then previous[tonumber(id)] = true end
    end
    for id in pairs(turnedIn or {}) do previous[id] = true end
    if not next(previous) then return candidates end
    for _, stop in ipairs(stops) do
        if (stop.kind == "objective" or stop.kind == "turnIn") and not previous[stop.questID] then
            candidates[stop.questID] = true
        end
    end
    return addon.QuestieLocations.AcceptedFollowUps(previous, candidates)
end

-- Insert each new step once, without optimizing the locked route. Make room
-- in the rank table too, preserving hidden stops through temporary map gaps.
function QuestLoomRouter.FitLockedFollowUps(route, start, ranks, followUps, priorities, waiting, manual)
    if not next(followUps) then return end
    local distance = waiting and QuestLoomRouter.RouteDistance or QuestLoomRouter.JourneyDistance
    local function Leg(from, to) return distance(QuestLoomRouter.Exit(from), to) end
    local first = manual and 2 or QuestLoomRouter.PersonalStopStart(route, start)
    for i, stop in ipairs(route) do
        if i > first and followUps[stop.questID] and (stop.kind == "objective" or stop.kind == "turnIn") then
            local earliest = first
            for _, parent in ipairs(waiting and waiting[stop] or {}) do
                for j = earliest, i - 1 do
                    if route[j] == parent then earliest = j + 1 break end
                end
            end
            -- The original slot remains a candidate. Never move a prerequisite
            -- later than the dependent that caused it to be admitted.
            table.remove(route, i)
            local _, at = QuestLoomRouter.PersonalStopCost(route, start, stop, earliest, Leg, i)
            table.insert(route, at, stop)
            if at < i then
                local before = math.huge
                -- A newly admitted party prerequisite can itself be unranked.
                -- Anchor to the first saved stop after the insertion.
                for j = at + 1, #route do
                    for _, key in ipairs(WaypointKeys(route[j], priorities)) do
                        before = math.min(before, ranks[key] or math.huge)
                    end
                    if before < math.huge then break end
                end
                if before < math.huge then
                    for key, rank in pairs(ranks) do
                        if rank >= before then ranks[key] = rank + 1 end
                    end
                    for _, key in ipairs(WaypointKeys(stop, priorities)) do ranks[key] = before end
                end
            end
        end
    end
end

local function AccessibleJourney(from, to, travel)
    local seconds, source = (travel or JourneySeconds)(from, to)
    -- A direct estimate cannot establish a shortcut across a known barrier.
    if seconds and (source or not terrain or not terrain.Blocks(from, to)) then return seconds end
end

QuestLoomRouter.AccessibleJourney = AccessibleJourney

-- Compare both sides of a shopping stop with the leg it would replace.
-- Score bonuses (full bags, rare recipes) never increase this allowance.
local MAX_VENDOR_DETOUR_SECONDS = 10
function QuestLoomRouter.VendorDetour(from, vendor, to, direct)
    local approach = QuestLoomRouter.AccessibleJourney(from, vendor)
    if not approach then return end
    local onward = QuestLoomRouter.AccessibleJourney(vendor, to)
    if not onward then return end
    local extra = math.max(0, approach + onward - direct)
    if extra <= MAX_VENDOR_DETOUR_SECONDS then return extra, approach end
end

-- Moving one stop changes only the first leg and the two edges at its old
-- position. Work at each stop cancels, but a sweep can end far from its entry.
local function MoveSaving(route, index, direct, approach, travel, maxExtra)
    local stop = route[index]
    local exit = QuestLoomRouter.Exit(stop)
    local onward = AccessibleJourney(exit, route[1], travel)
    if not onward then return end
    local extra = approach + onward - direct
    if maxExtra and extra > maxExtra then return end
    local previous, tail = QuestLoomRouter.Exit(route[index - 1]), route[index + 1]
    local oldIn = AccessibleJourney(previous, stop, travel)
    if not oldIn then return end
    if not tail then return oldIn - extra end
    local oldOut, bypass = AccessibleJourney(exit, tail, travel), AccessibleJourney(previous, tail, travel)
    if oldOut and bypass then return oldIn + oldOut - bypass - extra end
end

-- With green deadlines disabled, compare each eligible solo objective to
-- the selected order. Preserve that order on ties or unknown connections.
function QuestLoomRouter.LeadWithLocalObjective(route, player, differentFloors, transport)
    local first = route[1]
    if #route < 2 or first.fieldStep or first.manualNext or first.taxiContinuation or first.customOrder
        or QuestLoomRouter.UrgentTurnIn(first) then return end
    -- When the planner prices the shared fare budget and Hearthstone, start
    -- with walking times so a flight cannot be counted twice.
    local travel = transport and TravelSeconds or JourneySeconds
    local direct = AccessibleJourney(player, first, travel)
    if not direct then return end
    local best, index = 0, nil
    for i = 2, #route do
        local stop = route[i]
        if stop.kind == "objective" and stop.difficultyTier == difficultyTiers.normal and stop.mapID == player.mapID
            and not stop.fieldStep and not stop.xpGroup and stop.turnInCount == 0 and not stop.sharedPickupTargets
            and not differentFloors(player, stop) then
            local approach = AccessibleJourney(player, stop, travel)
            local saving = approach and MoveSaving(route, i, direct, approach, travel)
            if saving and transport then saving = saving + transport(i) end
            if saving and saving > best + 1e-7 then best, index = saving, i end
        end
    end
    if index then
        first.xpRoutePlan, first.xpQuick = nil, nil
        table.insert(route, 1, table.remove(route, index))
        route[1].localObjective, route[1].onWaySaving = true, best
    end
end

-- Compare the first two legs after inserting pickups. Keep the first
-- objective fixed and avoid leaving the area just to walk back to it.
function QuestLoomRouter.PairNearbyObjectives(route, player, differentFloors)
    local first, second = route[1], route[2]
    if #route < 3 or first.kind ~= "objective" or first.fieldStep or first.xpGroup
        or first.mapID ~= player.mapID or Distance(player, first) > 400
        or first.turnInCount > 0 or first.difficultyTier ~= difficultyTiers.normal then return end
    local origin = QuestLoomRouter.Exit(first)
    if Distance(origin, second) <= 500 then return end
    local direct = AccessibleJourney(origin, second)
    if not direct then return end
    local function LocalTravel(i)
        local stop = route[i]
        if stop.kind ~= "objective" or stop.mapID ~= first.mapID or stop.xpGroup
            or stop.difficultyTier ~= first.difficultyTier or differentFloors(first, stop)
            or Distance(player, stop) > 400 or Distance(first, stop) > 500 then return end
        local travel = AccessibleJourney(origin, stop)
        if not travel or travel > 90 or travel + 15 >= direct then return end
        -- Compare both changed gaps, including where a farming sweep ends.
        local previous, tail = QuestLoomRouter.Exit(route[i-1]), route[i+1]
        local exit = QuestLoomRouter.Exit(stop)
        local onward, old = AccessibleJourney(exit, second), AccessibleJourney(previous, stop)
        if not onward or not old then return end
        local extra = travel + onward - direct - old
        if tail then
            local bypass, original = AccessibleJourney(previous, tail), AccessibleJourney(exit, tail)
            if not bypass or not original then return end
            extra = extra + bypass - original
        end
        if extra <= 15 then return travel end
    end
    local best, at
    for index = 2, #route do
        local stop = route[index]
        if stop.turnInCount > 0 or stop.fieldStep or stop.sharedPickupTargets
            or stop.manualNext or stop.taxiContinuation then break end
        if index > 2 then
            local travel = LocalTravel(index)
            if travel and (not best or travel < best) then best, at = travel, index end
        end
    end
    if at then
        table.insert(route, 2, table.remove(route, at))
        route[2].nearbyPair = true
    end
end

function QuestLoomRouter.PromoteNearbyObjective(route, start, differentFloors, onWay)
    local first = route[1]
    if #route < 2 or (first.xpRoutePlan and not onWay) or first.xpQuick or first.fieldStep or QuestLoomRouter.UrgentTurnIn(first)
        or first.difficultyTier > difficultyTiers.normal then return end
    if onWay and (first.kind ~= "objective" or first.xpGroup) then return end
    local direct = AccessibleJourney(start, first)
    if not direct or direct <= NEARBY_TURN_IN_YARDS * 1.25 / 7 then return end
    local function TravelSaved(index)
        local stop = route[index]
        if stop.kind ~= "objective" or stop.turnInCount > 0 or stop.xpGroup or start.mapID ~= stop.mapID
            or (first.completionStarted and not stop.completionStarted)
            or (not onWay and Distance(start, stop) > 80) or differentFloors(start, stop) then return end
        if onWay then
            local work = stop.estimate and stop.estimate.workSeconds
            if not work then work = QuestLoomRouter.ObjectiveWork(stop.questID) end
            if not work or work > 75 then return end
        end
        local approach = AccessibleJourney(start, stop)
        if not approach or (not onWay and approach > 15) or approach >= direct then return end
        return MoveSaving(route, index, direct, approach, nil, onWay and 8 or 15)
    end
    local bestIndex, bestSaving = nil, onWay and 20 or 5
    for index = 2, #route do
        if route[index].difficultyTier ~= first.difficultyTier then break end
        local saving = TravelSaved(index)
        if saving and saving > bestSaving then
            bestIndex, bestSaving = index, saving
        end
    end
    if bestIndex then
        local stop = table.remove(route, bestIndex)
        first.xpRoutePlan = nil
        stop.onWaySaving = bestSaving
        table.insert(route, 1, stop)
    end
end

-- Compare the same accepted work, including the next leg after the compared
-- quests. Charge up to 50% extra per second while XP is still unearned.

local function XPVisit(stop)
    -- A multi-objective quest pays out only once, after all its stops.
    if stop.objectiveIndex then return end
    local estimate = stop.estimate
    if not estimate or (estimate.xp or 0) <= 0 or stop.fieldStep or stop.xpGroup then return end
    if stop.kind == "turnIn" then
        return { at = stop, exit = stop, stop = stop, seconds = HAND_IN_SECONDS, xp = estimate.xp, handIn = true }
    end
    if stop.kind ~= "objective" or not estimate.workSeconds or not stop.xpTurnIn then return end
    local killXP = estimate.killXP or 0
    return { at = stop, exit = QuestLoomRouter.Exit(stop), stop = stop, seconds = estimate.workSeconds, xp = killXP,
        next = { at = stop.xpTurnIn, exit = stop.xpTurnIn, seconds = HAND_IN_SECONDS,
            xp = estimate.xp - killXP, handIn = true } }
end

local function XPWindow(stops, start, travel)
    local candidates = {}
    for index, stop in ipairs(stops) do
        local visit = XPVisit(stop)
        -- Keep the route's fallback priority for work we cannot compare.
        if not visit then break end
        visit.index, visit.approach = index, travel(start, stop)
        candidates[#candidates + 1] = visit
    end
    if #candidates <= XP_LOOKAHEAD_QUESTS then return candidates end

    -- Keep the strongest immediate payouts and let nearby work compete even
    -- when its individual rate put it near the end of the greedy order.
    table.sort(candidates, function(a, b)
        if a.index <= 2 or b.index <= 2 then return a.index < b.index end
        if a.approach ~= b.approach then return a.approach < b.approach end
        return a.index < b.index
    end)
    for index = #candidates, XP_LOOKAHEAD_QUESTS + 1, -1 do candidates[index] = nil end
    table.sort(candidates, function(a, b) return a.index < b.index end)
    return candidates
end

local function SolveXPWindow(jobs, start, tail, totalXP, travel)
    local pending, step, states = {}, {}, 1
    for index, visit in ipairs(jobs) do
        pending[index], step[index] = visit, states
        states = states * (visit.next and 3 or 2)
    end
    local complete, memo = states - 1, {}
    local delay = XP_DELAY_WEIGHT / totalXP

    -- A state records each quest's stage and the last exit. Charging each
    -- interval by its pending XP is equivalent to weighting reward arrival
    -- times by their size, so elapsed time need not be in the cache key.
    local function Search(state, at, unpaid)
        if state == complete then return travel(at, tail) end
        -- There are at most two exits per quest plus the start. Keep the
        -- numeric state scores and choices together per exit, avoiding a
        -- separate allocation for every visited (state, exit) pair.
        local row = memo[at]
        if not row then row = { choices = {} } memo[at] = row end
        local known = row[state]
        if known then return known end
        local best, choice = math.huge
        local weight = 1 + delay * math.max(0, unpaid)
        for index = 1, #jobs do
            local visit = pending[index]
            if visit then
                local edge = (travel(at, visit.at) + visit.seconds) * weight
                if edge < best then
                    pending[index] = visit.next
                    local score = edge + Search(state + step[index], visit.exit, unpaid - visit.xp)
                    pending[index] = visit
                    if score < best then best, choice = score, index end
                end
            end
        end
        row[state], row.choices[state] = best, choice
        return best
    end

    local score = Search(0, start, totalXP)
    if score == math.huge then return end
    local visits, state, at = {}, 0, start
    while state < complete do
        local index = memo[at].choices[state]
        local visit = pending[index]
        visits[#visits + 1] = visit
        pending[index], state, at = visit.next, state + step[index], visit.exit
    end
    return visits, score
end

local function MeasureXPVisits(visits, start, tail, totalXP, travel)
    local at, seconds, travelSeconds, paidDelay, firstHandIn = start, 0, 0, 0, nil
    for _, visit in ipairs(visits) do
        local leg = travel(at, visit.at)
        seconds, travelSeconds, at = seconds + leg + visit.seconds, travelSeconds + leg, visit.exit
        if visit.xp > 0 then paidDelay = paidDelay + visit.xp * seconds end
        if visit.handIn and not firstHandIn then firstHandIn = seconds end
    end
    local onward = travel(at, tail)
    return { seconds = seconds, travel = travelSeconds + onward, firstPayout = firstHandIn,
        score = seconds + onward + XP_DELAY_WEIGHT * paidDelay / totalXP }
end

local function QuickDelivery(ready, start, field, plan, travel, quickPickups)
    local best
    for _, offer in ipairs(quickPickups(ready)) do
        local anchor = offer.anchor
        local delivery = travel(anchor, offer.start) + travel(offer.start, offer.finish) + 2 * HAND_IN_SECONDS
        local seconds = travel(start, anchor) + HAND_IN_SECONDS + delivery
        local direct, onward = travel(anchor, field), travel(offer.finish, field)
        if delivery <= 110 and seconds + HAND_IN_SECONDS <= plan.firstPayout
            and direct < math.huge and onward < math.huge then
            local rate = (anchor.estimate.xp + offer.xp) / seconds
            local detour = math.max(30, delivery + onward - direct)
            local planRate = plan.xp / plan.seconds
            if rate > planRate and offer.xp / detour > planRate and (not best or rate > best.rate) then
                best = { anchor = anchor, title = offer.title, seconds = seconds, rate = rate,
                    unlock = offer.unlock, firstPayout = plan.firstPayout }
            end
        end
    end
    return best
end

function QuestLoomRouter.PlanXPRoute(stops, start, quickPickups)
    if #stops < 2 or QuestLoomRouter.FindNearbyTurnIn(stops, start) then return stops end
    local legs = {}
    local function Travel(from, to)
        if not to or from == to then return 0 end
        local row = legs[from]
        if not row then row = {} legs[from] = row end
        if row[to] == nil then row[to] = AccessibleJourney(from, to) or math.huge end
        return row[to]
    end

    local jobs = XPWindow(stops, start, Travel)
    if #jobs < 2 then return stops end
    local selected, sequential, ready, totalXP = {}, {}, {}, 0
    for _, visit in ipairs(jobs) do
        selected[visit.stop] = true
        sequential[#sequential + 1] = visit
        totalXP = totalXP + visit.xp
        if visit.next then
            sequential[#sequential + 1] = visit.next
            totalXP = totalXP + visit.next.xp
        else
            ready[#ready + 1] = visit.stop
        end
    end
    local tail
    for _, stop in ipairs(stops) do
        if not selected[stop] then
            if Travel(start, stop) < math.huge then tail = stop end
            break
        end
    end
    local baseline = MeasureXPVisits(sequential, start, tail, totalXP, Travel)
    local visits, score = SolveXPWindow(jobs, start, tail, totalXP, Travel)
    if not visits then return stops end
    local plan = MeasureXPVisits(visits, start, tail, totalXP, Travel)
    plan.count, plan.xp = #jobs, totalXP
    if baseline.travel < math.huge then plan.travelSaved = baseline.travel - plan.travel end

    local ordered, quick = {}
    if quickPickups and #ready > 0 and not visits[1].handIn then
        quick = QuickDelivery(ready, start, visits[1].stop, plan, Travel, quickPickups)
    end
    if quick then
        ordered[1] = quick.anchor
        for _, stop in ipairs(stops) do if stop ~= quick.anchor then ordered[#ordered + 1] = stop end end
        return ordered, nil, quick
    end
    if score + MIN_XP_ROUTE_GAIN >= baseline.score then return stops end

    for _, visit in ipairs(visits) do
        -- Predicted hand-ins are scored here. They become waypoints when the
        -- quest log actually reports the quest ready.
        if visit.stop then ordered[#ordered + 1] = visit.stop end
    end
    for _, stop in ipairs(stops) do if not selected[stop] then ordered[#ordered + 1] = stop end end
    return ordered, plan
end

local function Reverse(route, first, last)
    while first < last do
        route[first], route[last] = route[last], route[first]
        first, last = first + 1, last - 1
    end
end

local function TourCost(legDistance, travelOnly)
    legDistance = legDistance or QuestLoomRouter.JourneyDistance
    -- The optimizer revisits the same directed leg during refinement. Cache the
    -- trip from each sweep exit, including work time only for weighted tours.
    local rows = {}
    return function(from, to)
        local row = rows[from]
        if not row then row = {} rows[from] = row end
        if not row[to] then
            local origin = QuestLoomRouter.Exit(from)
            local distance = legDistance(origin, to)
            row[to] = distance + (not travelOnly and to.spawnPlan and to.spawnPlan.seconds * 7 / 1.25 or 0)
        end
        return row[to]
    end
end

local RefineVisits

local function OptimizeTour(stops, start, Cost, prefer, travelOnly)
    local remaining, route, turnInWeights = {}, {}, {}
    local totalWeight = 0
    for _, stop in ipairs(stops) do
        remaining[#remaining + 1] = stop
        if not travelOnly and stop.turnInCount > 0 then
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
    local nearby, nearbyIndex
    if not travelOnly then nearby, nearbyIndex = QuestLoomRouter.FindNearbyTurnIn(remaining, start) end
    if nearby then
        route[1] = table.remove(remaining, nearbyIndex)
        nearby.nearbyTurnIn = true
        current = nearby
    end
    while #remaining > 0 do
        local bestIndex, bestScore
        for i, stop in ipairs(remaining) do
            local distance = Cost(current, stop)
            local score = distance - (turnInWeights[stop] or 0) * math.min(distance, 1500)
            if not bestScore or score < bestScore
                or (score == bestScore and stop.label < remaining[bestIndex].label) then
                bestIndex, bestScore = i, score
            end
        end
        local nextStop = table.remove(remaining, bestIndex)
        route[#route + 1] = nextStop
        current = nextStop
    end

    -- Forward and reverse prefix sums preserve asymmetric taxis and sweep exits.
    -- They give the new arrival time at any stop in a reversal in O(1).
    local n, first = #route, nearby and 2 or 1
    if n <= first then return route end
    local forward, reverse, weighted = { [0] = 0 }, {}, {}
    local function Index()
        local previous, delay, count = start, 0, 0
        for i, stop in ipairs(route) do
            forward[i] = forward[i-1] + Cost(previous, stop)
            reverse[i] = i == 1 and 0 or reverse[i-1] + Cost(stop, previous)
            if turnInWeights[stop] then
                count = count + 1
                weighted[count] = i
                delay = delay + turnInWeights[stop] * math.min(forward[i], 1500)
            end
            previous = stop
        end
        return forward[n] + delay
    end
    local best = Index()
    -- A secondary preference can choose an equally good tour. Compare the
    -- complete travel and hand-in cost, not just the first leg.
    local function Resolve()
        if not prefer then return route end
        local baseline = route
        route = prefer({unpack(baseline)}, start)
        if (not nearby or route[1] == nearby) and Index() <= best + .000001 then return route end
        local rank = {}
        for i, stop in ipairs(route) do rank[stop] = i end
        route = baseline
        for i = first + 1, n do
            for j = i, first + 1, -1 do
                if rank[route[j-1]] < rank[route[j]] then break end
                route[j-1], route[j] = route[j], route[j-1]
                local score = Index()
                if score > best + .000001 then
                    route[j-1], route[j] = route[j], route[j-1]
                    break
                end
                best = score
            end
        end
        return route
    end
    if n - first + 1 <= 7 then
        -- Exact search on small tours. Remaining cost and all delay penalties
        -- are nonnegative, so a partial score can safely prune its subtree.
        local path, used = {}, {}
        local function Visit(previous, depth, elapsed, delay)
            for i = first, n do
                if not used[i] then
                    local stop = remaining[i]
                    local arrival = elapsed + Cost(previous, stop)
                    local penalty = delay + (turnInWeights[stop] or 0) * math.min(arrival, 1500)
                    if arrival + penalty + .000001 < best then
                        used[i], path[depth] = true, stop
                        if depth == n then
                            best = arrival + penalty
                            for k = first, n do route[k] = path[k] end
                        else Visit(stop, depth + 1, arrival, penalty) end
                        used[i] = nil
                    end
                end
            end
        end
        for i = first, n do remaining[i] = route[i] end
        local prefixDelay = nearby and turnInWeights[nearby] * math.min(forward[1], 1500) or 0
        Visit(nearby or start, first, forward[first-1], prefixDelay)
        return Resolve()
    end

    for _ = 1, 8 do
        local changed = false
        for i = first, n - 1 do
            for j = i + 1, n do
                local arrival = forward[i-1] + Cost(route[i-1] or start, route[j])
                local last = arrival + reverse[j] - reverse[i]
                local delta = j == n and last - forward[n] or last + Cost(route[i], route[j+1]) - forward[j+1]
                local score = forward[n] + delta
                for _, k in ipairs(weighted) do
                    if score >= best then break end
                    local t = k < i and forward[k] or k <= j and arrival + reverse[j] - reverse[k] or forward[k] + delta
                    score = score + turnInWeights[route[k]] * math.min(t, 1500)
                end
                if score + .01 < best then
                    Reverse(route, i, j)
                    best, changed = Index(), true
                end
            end
        end
        if not changed then break end
    end
    if travelOnly then
        -- A single stop can still have a cheaper position even when no
        -- reversal improves the trip. Reuse the directed camp insertion pass.
        RefineVisits(route, 1, function(from, to)
            return to and Cost(from or start, to) or 0
        end)
        best = Index()
    end
    return Resolve()
end

function QuestLoomRouter.OrderByTravel(stops, start, legDistance, prefer)
    return OptimizeTour(stops, start, TourCost(legDistance, true), prefer, true)
end

function QuestLoomRouter.Optimize(stops, start, legDistance)
    return OptimizeTour(stops, start, TourCost(legDistance))
end

-- Use the same local range as PairNearbyObjectives. Center each visit
-- on a real stop with the most neighbors, breaking ties by total distance.
-- Every member must be close to the center, so a chain cannot join a zone.
local function GroupVisits(tour)
    local centers, assigned, visits = {}, {}, {}
    for i, stop in ipairs(tour) do
        local center = { index = i, distance = 0 }
        for _, other in ipairs(tour) do
            local distance = Distance(stop, other)
            if distance <= 400 and (stop == other or not terrain or not terrain.Blocks(stop, other)) then
                center[#center + 1] = other
                center.distance = center.distance + distance
            end
        end
        centers[i] = center
    end
    table.sort(centers, function(a, b)
        if #a ~= #b then return #a > #b end
        if a.distance ~= b.distance then return a.distance < b.distance end
        return a.index < b.index
    end)
    for _, center in ipairs(centers) do
        if not assigned[tour[center.index]] then
            local visit = { after = {} }
            for _, stop in ipairs(center) do assigned[stop] = assigned[stop] or visit end
        end
    end
    for _, stop in ipairs(tour) do
        local visit = assigned[stop]
        if #visit == 0 then visits[#visits + 1] = visit end
        visit[#visit + 1] = stop
    end
    return visits
end

local function VisitNear(visits, point)
    local best, closest
    for _, visit in ipairs(visits) do
        for _, stop in ipairs(visit) do
            local distance = Distance(point, stop)
            if distance <= POCKET_REACH and (not closest or distance < closest)
                and (not terrain or not terrain.Blocks(point, stop)) then
                best, closest = visit, distance
            end
        end
    end
    return best
end

RefineVisits = function(items, first, Leg)
    -- Move whole visits. Crossing a camp changes only the two possible
    -- delivery constraints between it and the moving visit. Minimize early
    -- hub visits first, then directed travel cost. Bound work even for cycles.
    for _ = 1, 4 do
        local changed = false
        for i = first, #items do
            local moving, before, following = items[i], items[i-1], items[i+1]
            local remove = Leg(before, following) - Leg(before, moving) - Leg(moving, following)
            local best, minReturns, minCost = i, 0, 0
            local function Scan(direction, last)
                local returns = 0
                for j = i + direction, last, direction do
                    local other = items[j]
                    if moving.after then
                        returns = returns + direction * ((other.after[moving] or 0) - (moving.after[other] or 0))
                    end
                    if returns <= minReturns then
                        local left = items[direction == 1 and j or j-1]
                        local right = items[direction == 1 and j+1 or j]
                        local delta = remove + Leg(left, moving) + Leg(moving, right) - Leg(left, right)
                        if returns < minReturns or delta + .01 < minCost then
                            best, minReturns, minCost = j, returns, delta
                        end
                    end
                end
            end
            Scan(-1, first)
            Scan(1, #items)
            if best ~= i then
                table.insert(items, best, table.remove(items, i))
                changed = true
            end
        end
        if not changed then break end
    end
end

function QuestLoomRouter.OrderByArea(stops, start, legDistance, within, onward)
    local cost = TourCost(legDistance)
    local tour = OptimizeTour(stops, start, cost)
    if #tour < 2 then return tour end
    local visits = GroupVisits(tour)
    -- A predicted hand-in is a reason to postpone an existing visit, never
    -- a new waypoint. Several quests from the same camp need only one trip.
    for _, visit in ipairs(visits) do
        for _, stop in ipairs(visit) do
            local function Deliver(point)
                local hub = VisitNear(visits, point)
                if hub and hub ~= visit then hub.after[visit] = 1 end
            end
            if stop.xpTurnIn then Deliver(stop.xpTurnIn) end
            if stop.otherTurnIns then
                for _, point in ipairs(stop.otherTurnIns) do Deliver(point) end
            end
        end
    end

    -- Finish the current camp before leaving. Preserve an immediate hand-in.
    local current = tour[1].nearbyTurnIn and visits[1] or VisitNear(visits, start)
    if current then
        for i, visit in ipairs(visits) do
            if visit == current then table.insert(visits, 1, table.remove(visits, i)) break end
        end
    end
    local first = current and 2 or 1
    local function Leg(a, b)
        local destination = b and b[1] or onward
        return destination and cost(a and a[#a] or start, destination) or 0
    end
    RefineVisits(visits, first, Leg)
    -- A different approach to a camp can change which end to enter.
    -- Optimize inside its boundaries with the preceding and following legs.
    for i, visit in ipairs(visits) do
        if #visit > 1 then
            local previous, following = visits[i-1], visits[i+1]
            local entry = previous and previous[#previous] or start
            local exit = following and following[1] or onward
            RefineVisits(visit, i == 1 and tour[1].nearbyTurnIn and 2 or 1, function(a, b)
                if not b and not exit then return 0 end
                return cost(a or entry, b or exit)
            end)
        end
    end
    local ordered = {}
    for i, visit in ipairs(visits) do
        if within and #visit > 1 then
            if i == 1 and tour[1].nearbyTurnIn then ordered[1] = table.remove(visit, 1) end
            visit = within(visit, ordered[#ordered] or start)
        end
        for _, stop in ipairs(visit) do ordered[#ordered + 1] = stop end
    end
    return ordered
end

local LOCAL_OBJECTIVE_REACH, MIN_TRAVEL_SAVING, MAX_COMPLETION_PASSES = 1100, 5, 4
local SHORT_HAND_IN_DELAY = 120

-- Plan from the current part of the zone outward. Freeze each local boundary
-- at entry so a string of nearby stops cannot drag the whole zone into it.
-- The next destination prices the last leg without becoming a speculative pin.
function QuestLoomRouter.OrderByRegion(stops, start, legDistance, within)
    local regions, ordered, pending = {}, {}, {}
    local function Region(point)
        local map = point.mapID
        if not map then return false end
        if not regions[map] then
            local locations = addon.QuestieLocations
            regions[map] = locations and locations.RegionMap and locations.RegionMap(map) or map
        end
        return regions[map]
    end
    local function Nearest(group, from)
        local best, distance
        for _, stop in ipairs(group) do
            local yards = Distance(from, stop)
            if not distance or yards < distance then best, distance = stop, yards end
        end
        return best
    end
    local current = start
    local function Append(group, onward)
        if #group == 0 then return end
        local route = QuestLoomRouter.OrderByArea(group, current, legDistance, within, onward)
        for _, stop in ipairs(route) do ordered[#ordered+1] = stop end
        current = QuestLoomRouter.Exit(route[#route])
    end
    for i, stop in ipairs(stops) do
        -- Reranking after movement reuses the same candidate objects.
        stop.nearbyTurnIn = nil
        pending[i] = stop
    end
    local region = Region(start)
    while #pending > 0 do
        local nearby, farther, outside, deliveries, hubs = {}, {}, {}, {}, {}
        for _, stop in ipairs(pending) do
            if Region(stop) ~= region then
                outside[#outside+1] = stop
            else
                local close = Distance(current, stop) <= LOCAL_OBJECTIVE_REACH
                    and (not terrain or not terrain.Blocks(current, stop))
                local group = close and nearby or farther
                group[#group+1] = stop
                local hub = stop.xpTurnIn
                if hub and DirectTravelSeconds(current, hub) then
                    if Region(hub) ~= region then
                        deliveries[#deliveries+1] = hub
                    elseif close and Distance(current, hub) > LOCAL_OBJECTIVE_REACH then
                        hubs[#hubs+1] = hub
                    end
                end
            end
        end
        local nextZone = Nearest(outside, current)
        local onward = nextZone or Nearest(deliveries, current)
        Append(nearby, Nearest(farther, current) or onward or Nearest(hubs, current))
        Append(farther, onward)
        if not nextZone then break end
        pending, region = outside, Region(nextZone)
    end
    return ordered
end

local function CompletionExit(stop)
    local exit = QuestLoomRouter.Exit(stop)
    -- Price the onward trip after a known future hand-in without creating a pin.
    if stop.turnInCount == 0 and stop.xpTurnIn and DirectTravelSeconds(exit, stop.xpTurnIn) then
        return stop.xpTurnIn
    end
    return exit
end

local function ImproveCompletionTravel(ordered, start)
    local cache, exits = {}, {}
    for _, stop in ipairs(ordered) do exits[stop] = CompletionExit(stop) end
    local function Leg(from, to)
        if not to then return 0 end
        local row = cache[from]
        if not row then row = {} cache[from] = row end
        if row[to] == nil then row[to] = JourneySeconds(from, to) or math.huge end
        return row[to]
    end
    local moves = {}
    -- Look across the whole itinerary before taking a saving at its start.
    -- A later saving can be larger and prevent a premature trip out of the area.
    for _ = 1, MAX_COMPLETION_PASSES do
        local current, best, bestSaving = start, nil, MIN_TRAVEL_SAVING
        for index = 1, #ordered - 1 do
            local first = ordered[index]
            if first.turnInCount > 0 and DirectTravelSeconds(current, first)
                and (Distance(current, first) > NEARBY_TURN_IN_YARDS or (terrain and terrain.Blocks(current, first))) then
                local approach = Leg(current, first)
                for later = index + 1, #ordered do
                    local other = ordered[later]
                    local exit = exits[other]
                    local work = other.completionWork
                    local localWork = other.kind == "objective" and not other.xpGroup and not other.fieldStep
                        and work and other.mapID == current.mapID and exit.mapID == current.mapID
                        and Distance(current, other) <= LOCAL_OBJECTIVE_REACH
                    if (other.turnInCount > 0 or localWork) and DirectTravelSeconds(current, other) then
                        -- Compare the same visits through their next common point.
                        -- Unchanged legs, combat and hand-in time cancel.
                        local previous, tail = exits[ordered[later - 1]], ordered[later + 1]
                        local before = approach + Leg(previous, other) + Leg(exit, tail)
                        local via = Leg(current, other) + Leg(exit, first)
                        local saving = before - (via + Leg(previous, tail))
                        if before < math.huge and saving > bestSaving then
                            local delay = via - approach
                            if localWork then
                                delay = delay + work
                                local fieldExit = QuestLoomRouter.Exit(other)
                                if fieldExit ~= exit then delay = delay + Leg(fieldExit, exit) + 15 end
                            end
                            -- A long task can save walking and still hold up a ready reward.
                            if not localWork or delay <= math.max(SHORT_HAND_IN_DELAY, approach + saving) then
                                bestSaving = saving
                                best = { from = later, to = index, target = first, crossZone = current.mapID ~= first.mapID }
                            end
                        end
                    end
                end
            end
            current = exits[first]
        end
        if not best then break end
        local promoted = table.remove(ordered, best.from)
        table.insert(ordered, best.to, promoted)
        best.seconds = bestSaving
        moves[promoted] = best
    end
    local positions = {}
    for index, stop in ipairs(ordered) do positions[stop] = index end
    for stop, move in pairs(moves) do
        if positions[stop] < positions[move.target] then
            stop.completionBeforeHub = move.target.completionHub
            stop.completionTravel = { seconds = move.seconds, title = move.target.title, crossZone = move.crossZone }
        end
    end
end

local function CompletionPriority(stop)
    return stop.turnInCount > 0 and 1 or stop.completionStarted and 2 or 3
end

-- Apply lower priorities only to ties, or within an already chosen camp.
-- Each metric is evaluated once per stop in the group, before sorting.
function QuestLoomRouter.OrderByPriority(stops, start, order, legDistance, completing, estimateOrigin)
    -- Keep Completionist inside the explicitly chosen visit or difficulty tier.
    if completing and (order[1] == "region" or order[1] == "difficulty") then
        order = {unpack(order)}
        table.insert(order, 2, "completion")
        completing = false
    end
    local function Rank(group, origin, level)
        local id = level == 0 and "completion" or order[level]
        if #group < 2 or not id then return group end
        local function Next(subset, from) return Rank(subset, from, level + 1) end
        local more = order[level + 1] and Next
        if id == "region" then return QuestLoomRouter.OrderByRegion(group, origin, legDistance, more) end
        if id == "areas" then return QuestLoomRouter.OrderByArea(group, origin, legDistance, more) end
        if id == "travel" then return QuestLoomRouter.OrderByTravel(group, origin, legDistance, more) end
        if id == "route" then return OptimizeTour(group, origin, TourCost(legDistance), more) end

        local values, positions = {}, {}
        for i, stop in ipairs(group) do
            positions[stop] = i
            if id == "completion" then values[stop] = CompletionPriority(stop)
            elseif id == "difficulty" then values[stop] = stop.difficultyKey or DifficultyKey(stop)
            elseif id == "items" then
                values[stop] = stop.itemSource == "bags" and 1 or stop.itemSource == "bank" and 2 or 3
            elseif id == "teammates" then values[stop] = -(stop.sharedCount or 0)
            elseif id == "name" then values[stop] = (stop.title or stop.label):lower()
            elseif id == "distance" then values[stop] = Distance(origin, stop)
            elseif id == "log" then values[stop] = stop.logIndex or math.huge
            else
                local estimate
                if level == 1 and origin == estimateOrigin and stop.estimate then
                    estimate = stop.estimate
                elseif id == "xp" then
                    estimate = QuestLoomRouter.EstimateXP(stop.questID, origin, stop, stop.xpTurnIn,
                        stop.kind == "turnIn", stop.xpGroup)
                else
                    estimate = QuestLoomRouter.EstimateGold(stop.questID, origin, stop)
                end
                if level == 1 then stop.estimate = estimate end
                values[stop] = -(estimate.rate or -math.huge)
            end
        end
        table.sort(group, function(a, b)
            if values[a] == values[b] then return positions[a] < positions[b] end
            return values[a] < values[b]
        end)
        if not more then return group end
        local first = 1
        while first <= #group do
            local last = first
            while last < #group and values[group[first]] == values[group[last+1]] do last = last+1 end
            if last > first then
                local tied = Next({unpack(group, first, last)}, origin)
                for i, stop in ipairs(tied) do group[first+i-1] = stop end
            end
            origin = QuestLoomRouter.Exit(group[last])
            first = last+1
        end
        return group
    end
    return Rank(stops, start, completing and 0 or 1)
end

local function XPTieBreak(stop, other, completing)
    if completing then
        local a, b = CompletionPriority(stop), CompletionPriority(other)
        if a ~= b then return a < b end
    end
    return QuestLoomRouter.QuestLess(stop, other, "log")
end

-- The quest work and its trip from the objective to the hand-in are fixed
-- for a planning pass. Reprice only the approach from each preceding stop.
-- At most one quote per remaining quest per step (quadratic in log size).
function QuestLoomRouter.OrderForXP(stops, start, completing, estimateOrigin)
    local remaining, ordered, origin = {unpack(stops)}, {}, start
    for _, stop in ipairs(remaining) do
        stop.nearbyTurnIn, stop.completionTravel, stop.completionBeforeHub = nil, nil, nil
    end
    while #remaining > 0 do
        local _, nearby = QuestLoomRouter.FindNearbyTurnIn(remaining, origin)
        local best, bestRate, bestTravel = nearby
        if not best then
            for index, stop in ipairs(remaining) do
                local estimate = stop.estimate
                local cached = origin == estimateOrigin and estimate and estimate.approachSeconds
                local travel = cached or JourneySeconds(origin, stop) or math.huge
                local rate = estimate and estimate.xp and estimate.afterApproachSeconds and travel < math.huge
                    and estimate.xp * 60 / math.max(30, travel + estimate.afterApproachSeconds) or -math.huge
                if not best or rate > bestRate or (rate == bestRate and
                    (travel < bestTravel or (travel == bestTravel and XPTieBreak(stop, remaining[best], completing)))) then
                    best, bestRate, bestTravel = index, rate, travel
                end
            end
        end
        local nextStop = table.remove(remaining, best)
        if nearby then nextStop.nearbyTurnIn = true end
        ordered[#ordered + 1] = nextStop
        origin = nextStop.estimate and nextStop.estimate.workSeconds and CompletionExit(nextStop)
            or QuestLoomRouter.Exit(nextStop)
    end
    if completing then ImproveCompletionTravel(ordered, start) end
    return ordered
end

function QuestLoomRouter.OrderForCompletion(stops, start, sort)
    if sort == "xp" then return QuestLoomRouter.OrderForXP(stops, start, true, start) end
    if sort == "travel" then return QuestLoomRouter.OrderByPriority(stops, start, {"travel"}, nil, true) end
    -- Start with the chosen sort inside each tier. Only override it when the
    -- travel comparison finds a shorter sequence of the same accepted work.
    local tiers, ordered = { {}, {}, {} }, {}
    for _, stop in ipairs(stops) do
        stop.completionBeforeHub = nil
        stop.completionTravel = nil
        local rank = CompletionPriority(stop)
        local tier = tiers[rank]
        tier[#tier + 1] = stop
    end
    local current = start
    for _, tier in ipairs(tiers) do
        if #tier > 0 then
            if sort == "route" then tier = QuestLoomRouter.Optimize(tier, current)
            elseif sort == "areas" then tier = QuestLoomRouter.OrderByArea(tier, current)
            else table.sort(tier, function(a, b) return QuestLoomRouter.QuestLess(a, b, sort) end) end
            for _, stop in ipairs(tier) do ordered[#ordered + 1] = stop end
            current = CompletionExit(ordered[#ordered])
        end
    end
    if sort ~= "areas" then ImproveCompletionTravel(ordered, start) end
    return ordered
end

function QuestLoomRouter.AddPickups(route, pickups, start)
    -- Only the split leg changes after each insertion. Keep directed quotes
    -- local to this pass so a later sort sees new terrain, fares and money.
    local costs = {}
    local function Cost(from, to)
        local row = costs[from]
        if not row then row = {} costs[from] = row end
        if not row[to] then row[to] = QuestLoomRouter.JourneyDistance(from, to) end
        return row[to]
    end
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
                local keepConfirmedFirst = pickupsOnly and nextIndex == 1 and confirmed == 0
                    and nextStop.pickupCount > nextStop.possiblePickupCount
                local preserveFirst = nextIndex == 1 and (keepTurnInFirst or keepConfirmedFirst)
                -- Large placeholder distances mean there is no shared coordinate space.
                local direct = not preserveFirst and not QuestLoomRouter.UrgentTurnIn(nextStop) and Cost(previous, nextStop)
                if direct and direct < 100000 then
                    local toPickup, fromPickup = Cost(previous, stop), Cost(stop, nextStop)
                    local detour = math.max(0, toPickup + fromPickup - direct)
                    local score = (detour + 30) / benefit + penalty
                    if toPickup < 100000 and fromPickup < 100000 and detour <= limit and (not bestScore or score < bestScore) then
                        pickupIndex, routeIndex, bestDetour, bestScore = index, nextIndex, detour, score
                    end
                end
                previous = QuestLoomRouter.Exit(nextStop)
            end
            local distance = Cost(previous, stop)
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

-- Ground paths cannot beat a straight walk at seven yards per second.
-- Allow faster flights and fall back to exact quotes for unknown positions.
local function PickupBound(a, b, flight)
    if flight == 0 or not (a.worldX and a.worldY and b.worldX and b.worldY) then return 0 end
    local dx, dy = a.worldX - b.worldX, a.worldY - b.worldY
    return math.min(flight, math.sqrt(dx * dx + dy * dy) / 7)
end

-- Insert spare-capacity offers into cheap walking legs without reordering
-- accepted work. Use a bounded greedy insertion, not a permutation search.
function QuestLoomRouter.AddRoutePickups(route, pickups, start, slots, differentFloors, completionist)
    if slots <= 0 or #pickups == 0 then return end
    local used = {}
    for _, stop in ipairs(route) do
        slots = slots - (stop.pickupCount or 0)
        if slots <= 0 then return end
        if stop.pickups then
            for _, pickup in ipairs(stop.pickups) do used[pickup.questID] = true end
        end
    end
    local groups, inbound, outbound = {}, {}, {}
    for _, stop in ipairs(pickups) do
        local duplicate
        for _, id in ipairs(stop.questIDs) do duplicate = duplicate or used[id] end
        if not duplicate then
            groups[#groups + 1] = stop
            if travelContext and travelContext.PickupFlightBounds then
                inbound[stop], outbound[stop] = travelContext:PickupFlightBounds(stop)
            elseif travelContext then
                inbound[stop], outbound[stop] = 0, 0
            end
        end
    end
    local budget, seen = 70, {}
    local function Time(from, to)
        if not from or not to then return end
        local row = seen[from]
        if not row then row = {} seen[from] = row end
        if row[to] == nil then
            row[to] = AccessibleJourney(from, to) or false
        end
        return row[to] or nil
    end
    local first = route[1]
    -- On departure, price a short local visit by the walk between givers.
    -- Subtracting two walks to a distant goal (or a flight master) can
    -- drop the entire visit as individual city paths finish loading.
    local leaving = completionist and first and first.mapID ~= start.mapID and not first.customOrder
    local function Detour(from, stop, destination, localFrom, limit)
        -- Append to this visit so its budget always covers the whole walk.
        if destination and destination.departurePickup then return end
        if leaving and destination == first and localFrom and stop.mapID == start.mapID
            and addon.TravelPlanner.InHub(start, stop) then
            local walk = QuestLoomRouter.AccessibleJourney(from, stop, TravelSeconds)
            if walk and walk <= budget and Time(stop, destination) then
                return walk, walk, true
            end
        end
        -- Inventory discovery can mark a distant delivery after the walk
        -- starts. Only the bounded local visit above may precede that delivery.
        if first and first.itemSource and destination == first then return end
        local direct = destination and Time(from, destination)
        local approachMin = PickupBound(from, stop, inbound[stop] or math.huge)
        if direct then
            local onwardMin = PickupBound(stop, destination, outbound[stop] or math.huge)
            if approachMin + onwardMin > direct + limit + .001 then return end
            local approach = Time(from, stop)
            if not approach or approach + onwardMin > direct + limit + .001 then return end
            local onward = Time(stop, destination)
            if onward then return math.max(0, approach + onward - direct), approach end
        elseif localFrom and approachMin <= limit + .001 then
            local approach = Time(from, stop)
            if approach and (not destination or approach <= 14) then
                return destination and approach * 2 or approach, approach
            end
        end
    end
    local protectFirst = first and (first.manualNext or first.taxiContinuation or first.recentFollowUp or first.fieldStep
        or (first.turnInCount > 0 and QuestLoomRouter.FindNearbyTurnIn({ first }, start)))
    local handIn, handInIndex
    for index, stop in ipairs(route) do
        if stop.kind ~= "pickup" and stop.kind ~= "possiblePickup" then
            if stop.turnInCount > 0 then handIn, handInIndex = stop, index end
            break
        end
    end
    local atHandSeconds = 17
    local afterHandIn = {}
    if handIn then
        -- Visit the givers around the first hand-in on the same trip. Only
        -- put them ahead of it if the player is already close to the offer.
        for _, stop in ipairs(groups) do
            if stop.mapID == handIn.mapID and Distance(stop, handIn) <= 125
                and (Time(start, stop) or math.huge) > atHandSeconds then
                afterHandIn[stop] = true
            end
        end
    end
    for _ = 1, 6 do
        if slots <= 0 or #groups == 0 then break end
        local best, at, bestScore, extra, bestIndex, bestAtHand, departure
        for i, stop in ipairs(groups) do
            local count = math.min(slots, stop.pickupCount)
            local confirmed = math.min(count, stop.pickupCount - stop.possiblePickupCount)
            local value = math.min(3, confirmed + (count - confirmed) * .75)
            local penalty = confirmed > 0 and 0 or 5
            local minimumScore = 5 / value + penalty
            local limit = math.min(budget, (confirmed > 0 and 28 or 20) + 6 * (math.min(count, 3) - 1))
            local from = start
            for index = 1, #route + 1 do
                -- Even a zero-cost detour only gets worse farther down the route.
                -- Only the first leg can win the at-hand priority.
                local delay = (index - 1) * 1.5
                if index > 1 and bestScore and (bestAtHand or minimumScore + delay >= bestScore) then break end
                local destination = route[index]
                local coLocatedHandIn = destination and destination.turnInCount > 0
                    and Distance(stop, destination) <= NEARBY_TURN_IN_YARDS
                if not coLocatedHandIn and not (afterHandIn[stop] and index <= handInIndex)
                    and not QuestLoomRouter.UrgentTurnIn(destination) and not (index == 1 and protectFirst) then
                    local localFrom = from.mapID == stop.mapID
                    local localTo = destination and destination.mapID == stop.mapID
                    if (localFrom or localTo) and not differentFloors(from, stop)
                        and (not destination or not differentFloors(destination, stop)) then
                        local added, approach, localVisit = Detour(from, stop, destination, localFrom, limit)
                        if added and (localVisit or added <= limit) then
                            -- Spend a stop on cheap work at hand before filling the
                            -- preview with zero-cost offers around a distant hub.
                            local atHand = index == 1 and localFrom and approach <= atHandSeconds
                            local score = (added + 5) / value + penalty + delay
                            if not bestScore or (atHand and not bestAtHand) or (atHand == bestAtHand and score < bestScore) then
                                best, at, bestScore, extra, bestIndex, bestAtHand = stop, index, score, added, i, atHand
                                departure = localVisit
                            end
                        end
                    end
                end
                if destination then from = QuestLoomRouter.Exit(destination) end
            end
        end
        if not best then break end
        local stop = CopyXPPickup(best, slots)
        if departure then stop.departurePickup = true else stop.pickupDetour = extra end
        table.insert(route, at, stop)
        if handInIndex and at <= handInIndex then handInIndex = handInIndex + 1 end
        table.remove(groups, bestIndex)
        slots, budget = slots - stop.pickupCount, budget - extra
    end
end

-- These are cheap preparatory stops, not XP estimates for unaccepted quests.
-- Keep the accepted quests in XP order and revisit the decision on acceptance.
function QuestLoomRouter.AddXPPickup(route, pickups, start, slots, sharesTargets)
    if #pickups == 0 or QuestLoomRouter.UrgentTurnIn(route[1]) then return end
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
                    local onward = QuestLoomRouter.JourneyDistance(stop, first)
                    local direct = QuestLoomRouter.JourneyDistance(start, first)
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
    local direct = first and QuestLoomRouter.JourneyDistance(stop, first)
    for _, candidate in ipairs(pickups) do
        if candidate ~= best and candidate.mapID == stop.mapID then
            local sameSite = stop.pickupSite and stop.pickupSite == candidate.pickupSite
            local leg = QuestLoomRouter.RouteDistance(stop, candidate)
            if leg <= (sameSite and 65 or 45) then
                local extra = leg
                if direct and direct < 100000 then
                    local onward = QuestLoomRouter.JourneyDistance(candidate, first)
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

if addon.Profiler then
    QuestLoomRouter.OrderByRegion = addon.Profiler.Wrap("Plan regional progression", QuestLoomRouter.OrderByRegion)
    QuestLoomRouter.OrderByArea = addon.Profiler.Wrap("Plan area visits", QuestLoomRouter.OrderByArea)
    QuestLoomRouter.Optimize = addon.Profiler.Wrap("Optimize quest tour", QuestLoomRouter.Optimize)
    QuestLoomRouter.OrderByTravel = addon.Profiler.Wrap("Minimize quest travel", QuestLoomRouter.OrderByTravel)
    QuestLoomRouter.AddPickups = addon.Profiler.Wrap("Rank smart pickups", QuestLoomRouter.AddPickups)
    QuestLoomRouter.AddRoutePickups = addon.Profiler.Wrap("Check route pickups", QuestLoomRouter.AddRoutePickups)
    QuestLoomRouter.PlanSpawnSweep = addon.Profiler.Wrap("Model objective sweep", QuestLoomRouter.PlanSpawnSweep)
    QuestLoomRouter.OrderForXP = addon.Profiler.Wrap("XP route ordering", QuestLoomRouter.OrderForXP)
    QuestLoomRouter.PlanXPRoute = addon.Profiler.Wrap("XP route lookahead", QuestLoomRouter.PlanXPRoute)
end
