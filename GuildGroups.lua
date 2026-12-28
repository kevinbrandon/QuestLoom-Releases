local _, addon = ...
local Groups = {}
addon.GuildGroups = Groups

local codec = addon.GuildFlags
local roles = { { name = "Tank", bit = 32, stride = 8, max = 1 }, { name = "Healer", bit = 16, stride = 4, max = 1 },
    { name = "Damage", bit = 8, stride = 1, max = 3 } }
Groups.Roles = roles
local components = { "quests", "loot", "level", "interest", "travel", "talents", "rested" }
Groups.Weights = { quests = 25, loot = 20, level = 15, interest = 15, travel = 10, talents = 10, rested = 5 }
local EMPTY = {}

local function Clamp(value)
    return math.max(0, math.min(1, value))
end

function Groups.LevelProximity(a, b)
    return Clamp(1 - math.abs(a - b) / 6)
end

function Groups.Score(evidence, weights)
    local score, covered, total = 0, 0, 0
    for _, component in ipairs(components) do
        local weight = weights and weights[component]
        if type(weight) ~= "number" or weight ~= weight or weight < 0 or weight > 100 then weight = Groups.Weights[component] end
        local value = evidence[component]
        if type(value) == "number" and value == value then
            score, covered = score + weight * Clamp(value), covered + weight
        end
        total = total + weight
    end
    if total == 0 then return 0, 0 end
    return score / total, covered / total
end

local function Fill(state, role)
    if math.floor(state / role.stride) % (role.max + 1) < role.max then return state + role.stride end
end

local function Better(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.key < b.key
end

local function Put(states, state, path)
    local options = states[state]
    if not options then options = {} states[state] = options end
    for _, prior in ipairs(options) do if path.key == prior.key then return end end
    options[#options + 1] = path
    table.sort(options, Better)
    options[3] = nil
end

local function Members(path)
    local result = {}
    while path and path.candidate do
        result[#result + 1] = { candidate = path.candidate, role = path.role }
        path = path.previous
    end
    table.sort(result, function(a, b)
        if a.role.bit ~= b.role.bit then return a.role.bit > b.role.bit end
        return a.candidate.key < b.candidate.key
    end)
    return result
end

function Groups.Compose(candidates)
    local buckets, owners = {}, {}
    for _, candidate in ipairs(candidates) do
        local key = candidate.owner or candidate.key
        if not buckets[key] then
            buckets[key] = { rows = {} }
            owners[#owners + 1] = key
        end
        local bucket = buckets[key]
        bucket.rows[#bucket.rows + 1] = candidate
        if candidate.fixed then
            if bucket.fixed and bucket.fixed.key ~= candidate.key then return nil, "Two fixed members share an owner." end
            bucket.fixed = candidate
        end
    end
    table.sort(owners)
    local states = { [0] = { { score = 0, key = "", count = 0 } } }
    for _, owner in ipairs(owners) do
        local source, output = states, {}
        local group = buckets[owner]
        for state = 0, 15 do
            for _, path in ipairs(source[state] or EMPTY) do
                if not group.fixed then Put(output, state, path) end
                for _, candidate in ipairs(group.fixed and { group.fixed } or group.rows) do
                    for _, role in ipairs(roles) do
                        local newState = Fill(state, role)
                        if newState and codec.Has(candidate.flags, role.bit) then
                            local score = candidate.scores and candidate.scores[role.bit] or candidate.score or 0
                            Put(output, newState, { candidate = candidate, role = role, previous = path,
                                score = path.score + score, key = path.key .. "\031" .. candidate.key .. "/" .. role.bit,
                                count = path.count + 1 })
                        end
                    end
                end
            end
        end
        states = output
    end
    local best, bestState
    for state = 0, 15 do
        local path = states[state] and states[state][1]
        if path and (not best or path.count > best.count or (path.count == best.count and Better(path, best))) then
            best, bestState = path, state
        end
    end
    if not best then return nil, "Check the fixed members' roles and dungeon access." end
    local remaining, members = {}, Members(best)
    for _, role in ipairs(roles) do
        local count = math.floor(bestState / role.stride) % (role.max + 1)
        if count < role.max then remaining[#remaining + 1] = (role.max - count) .. " " .. role.name:lower() end
    end
    local out = { members = members, missing = remaining, score = best.score, count = best.count, ready = bestState == 15 }
    for _, member in ipairs(members) do
        if not member.candidate.ready then out.ready = false break end
    end
    if states[bestState][2] then out.alternative = Members(states[bestState][2]) end
    return out
end

local function Overlaps(a, b)
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then return true end
        a, b = math.floor(a / 2), math.floor(b / 2)
    end
    return false
end

function Groups.QuestBenefit(ownGoals, row, dungeon)
    local goals, same, total = {}, 0, 0
    local locations = addon.QuestieLocations
    for _, goal in ipairs(ownGoals or EMPTY) do
        if not dungeon or (locations and locations.MatchesDungeon(dungeon, goal.id)) then goals[goal.id] = goal total = total + 1 end
    end
    local overlaps = {}
    local revision = locations and locations.PrerequisiteRevision and locations.PrerequisiteRevision() or 0
    local scanned = row.snapshot and row.snapshot.goals
    for _, goal in ipairs(row.live and row.displayGoals or scanned or EMPTY) do
        local localGoal = goals[goal.id]
        if localGoal and localGoal.stage == goal.stage
            and (goal.stage == "t" or Overlaps(localGoal.mask, goal.mask)) then overlaps[goal.id] = row.live and 1 or .5 end
        if revision > 0 then
            local parents = locations.RequiredQuestAncestors(goal.id, revision)
            for id in pairs(goals) do
                if parents[id] or locations.RequiredQuestAncestors(id, revision)[goal.id] then
                    overlaps[id] = overlaps[id] or .4
                end
            end
        end
    end
    local published = row.snapshot and row.snapshot.coverage and row.snapshot.coverage.facts
    for id in pairs(goals) do
        if overlaps[id] then same = same + overlaps[id]
        elseif published and published[id] == false then same = same + .15 end
    end
    return total > 0 and (row.live or scanned or published) and same / total or nil
end

function Groups.Proximity(own, row)
    if not own or not row or not row.availableNow then return nil, "Proximity unknown" end
    if own.map and own.map > 0 and row.map and row.map > 0 then
        if own.map == row.map then return 1, "Same zone" end
    end
    if row.facts and row.facts.zone and row.facts.zone.confidence ~= "last seen" and own.zone == row.facts.zone.value then
        return 1, "Same zone"
    end
    local neighbors = {
        [1411] = { [1413] = true }, [1412] = { [1413] = true },
        [1421] = { [1420] = true, [1424] = true }, [1436] = { [1429] = true },
    }
    if own.map and row.live and ((neighbors[own.map] and neighbors[own.map][row.map])
        or (neighbors[row.map] and neighbors[row.map][own.map])) then return .5, "Adjacent zone" end
    return nil, "Proximity unknown"
end

local function TalentFit(person, role)
    local note = person.snapshot
    local total = note and note.talents[note.tree]
    local class = note and addon.GuildManifest.Get(note.revision).combos[note.combo]
    if not total or total == 63 or not class then return end
    local build = addon.GuildGearModel.Builds[class.classID]
    build = build and build[note.tree]
    if not build then return end
    local preferred = role.bit == 32 and build == "tank" or role.bit == 16 and build == "heal"
        or role.bit == 8 and build ~= "tank" and build ~= "heal"
    return preferred and Clamp(total / math.max(note.level - 9, 1)) or 0
end

function Groups.Candidate(person, own, selection)
    local note, intent = person.snapshot, person.intent
    local flags = intent and intent.flags or note and note.flags
    local level = person.facts and person.facts.level.value or person.level
    if not (flags and level and codec.Has(flags, codec.Flags.dungeons)) or level < selection.minimum or level > selection.maximum then return end
    local access = intent and intent.dungeon == selection.dungeon and intent.access
    local conflict = person.ownerConflict or not person.identity
    local resolved = not conflict and (person.ownerID or person.tag or person.alt or person.fixed
        or (selection.confirmOwners and selection.confirmOwners[person.key]))
    local ready = person.availableNow and intent and access and resolved or false
    local switching = person.availableThrough and (person.ownerSwitching or (intent and intent.switching)
        or (note and note.blocks.C and codec.Has(note.blocks.C.flags, codec.TravelFlags.switching)))
    if selection.mode == "ready" and not ready then return end
    if selection.mode == "switching" and not (ready or switching) then return end
    if intent and intent.dungeon == selection.dungeon and not intent.access and selection.mode == "ready" then return end
    local travel, proximity = Groups.Proximity(own, person)
    local rest = note and note.blocks.B and note.blocks.B.rested
    local drops = addon.GuildLootView
    local evidence = { quests = Groups.QuestBenefit(own and own.displayGoals, person, selection.questDungeon),
        loot = drops and drops.GearOpportunity(person, selection.questDungeon),
        level = selection.target and Groups.LevelProximity(level, selection.target) or nil,
        interest = intent and (intent.dungeon == selection.dungeon and 1 or .5) or .5, travel = travel,
        rested = rest and rest < 31 and rest / 30 or nil }
    local scores, cover = {}, {}
    for _, role in ipairs(roles) do
        evidence.talents = TalentFit(person, role)
        scores[role.bit], cover[role.bit] = Groups.Score(evidence, selection.weights)
    end
    return { key = person.key or person.name, owner = person.partyAccount, flags = flags, scores = scores, coverage = cover,
        fixed = person.fixed, ready = ready, switching = switching, level = level, person = person, proximity = proximity,
        access = access, ownerConfirmed = resolved and true or false }
end

function Groups.LocalTravel(position, destination)
    if not position or not destination then return end
    local travel, flights, hearth = addon.TravelPlanner, addon.FlightNetwork, addon.Hearthstone
    if not (travel and flights and hearth and addon.Router) then return end
    local context = travel.BuildContext(flights.Snapshot(), GetMoney and GetMoney() or 0, addon.Router.TravelSeconds)
    local _, bind = hearth.CurrentBind()
    local home = hearth.Ready() and bind or nil
    local route = { destination }
    local seconds = travel.RouteTime(position, route, context, home)
    local option = travel.Plan(position, route, context, home)
    if seconds then return { seconds = seconds, option = option } end
end

if addon.Profiler then Groups.Compose = addon.Profiler.Wrap("Compose guild dungeon group", Groups.Compose) end
