local _, addon = ...
local Parties = {}
addon.GuildParties = Parties

local MAX_LEVEL_GAP, MAX_SIZE, MAX_RESULTS = 5, 5, 15
local PER_BUCKET, PER_CLASS = MAX_SIZE - 1, MAX_SIZE - 1
local EMPTY = {}
local classes = {
    [1] = { file = "WARRIOR", name = "Warrior", tank = true },
    [2] = { file = "PALADIN", name = "Paladin", tank = true, healer = true },
    [3] = { file = "HUNTER", name = "Hunter" },
    [4] = { file = "ROGUE", name = "Rogue" },
    [5] = { file = "PRIEST", name = "Priest", healer = true },
    [7] = { file = "SHAMAN", name = "Shaman", healer = true },
    [8] = { file = "MAGE", name = "Mage" },
    [9] = { file = "WARLOCK", name = "Warlock" },
    [11] = { file = "DRUID", name = "Druid", tank = true, healer = true },
}
local classIDs = {}
for id, class in pairs(classes) do classIDs[class.file] = id end

function Parties.ClassID(file)
    return classIDs[file]
end

function Parties.Class(id)
    return classes[id]
end

local function Index(buckets, node)
    local level, id = node.level, node.profile.classID or 0
    local byClass = buckets[level]
    if not byClass then byClass = {} buckets[level] = byClass end
    local bucket = byClass[id]
    if not bucket then bucket = {} byClass[id] = bucket end
    -- A seed can exclude its own account, so keep one extra distinct account.
    if #bucket >= PER_BUCKET + 1 then return end
    for _, other in ipairs(bucket) do if other.account == node.account then return end end
    bucket[#bucket + 1] = node
end

local function Overlaps(a, b)
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then return true end
        a, b = math.floor(a / 2), math.floor(b / 2)
    end
    return false
end

local function SameStep(a, b)
    return a.stage == b.stage and (a.stage == "t" or Overlaps(a.mask, b.mask))
end

local function PairScore(a, b)
    if a.index > b.index then a, b = b, a end
    local value = a.pairs[b.index]
    if value then return value end
    value = (a.profile.map and a.profile.map > 0 and a.profile.map == b.profile.map) and 4 or 0
    for id, goal in pairs(a.goals) do
        local other = b.goals[id]
        if other then value = value + (SameStep(goal, other) and 36 or 14) end
    end
    a.pairs[b.index] = value
    return value
end

local function Composition(members, extra)
    local tanks, healers, hybrids, switches = 0, 0, 0, 0
    local seen, distinct = {}, 0
    for i = 1, #members + (extra and 1 or 0) do
        local node = members[i] or extra
        local id, class = node.profile.classID, node.class
        if id and not seen[id] then
            seen[id] = true
            distinct = distinct + 1
        end
        local canTank = class.tank and node.level >= 10
        if canTank then tanks = tanks + 1 end
        if class.healer then healers = healers + 1 end
        if canTank and class.healer then hybrids = hybrids + 1 end
        if node.profile.availableThrough then switches = switches + 1 end
    end
    local both = tanks * healers > hybrids
    local roles = both and 2 or ((tanks + healers > 0) and 1 or 0)
    return roles * 8 + distinct - switches * 2, tanks > 0, healers > 0, both
end

local function Neighbors(seed, byLevel, byQuest)
    local seen, nearby = {}, {}
    local function Collect(buckets)
        for level = seed.level - MAX_LEVEL_GAP, seed.level + MAX_LEVEL_GAP do
            for _, bucket in pairs(buckets[level] or EMPTY) do
                local count = 0
                for _, node in ipairs(bucket) do
                    if node.account ~= seed.account then
                        count = count + 1
                        if not seen[node] then
                            seen[node] = true
                            nearby[#nearby + 1] = node
                        end
                        if count == PER_BUCKET then break end
                    end
                end
            end
        end
    end
    Collect(byLevel)
    for id in pairs(seed.goals) do Collect(byQuest[id]) end

    local ranks = {}
    for _, node in ipairs(nearby) do
        ranks[node] = PairScore(seed, node) - math.abs(seed.level - node.level) * 4
    end
    table.sort(nearby, function(a, b)
        if ranks[a] ~= ranks[b] then return ranks[a] > ranks[b] end
        return a.key < b.key
    end)
    local choices, byClass = {}, {}
    for _, node in ipairs(nearby) do
        local id = node.profile.classID or 0
        local accounts = byClass[id]
        if not accounts then accounts = { count = 0 } byClass[id] = accounts end
        if accounts.count < PER_CLASS and not accounts[node.account] then
            choices[#choices + 1] = node
            accounts[node.account], accounts.count = true, accounts.count + 1
        end
    end
    return choices
end

local function Describe(members, score, low, high, key)
    local _, tank, healer, both = Composition(members)
    local profiles, byQuest, shared = {}, {}, {}
    for _, node in ipairs(members) do
        profiles[#profiles + 1] = node.profile
        for id, goal in pairs(node.goals) do
            local list = byQuest[id]
            if not list then list = {} byQuest[id] = list end
            list[#list + 1] = goal
        end
    end
    for id, goals in pairs(byQuest) do
        if #goals > 1 then
            local sameStep = false
            for i = 1, #goals - 1 do
                for j = i + 1, #goals do
                    if SameStep(goals[i], goals[j]) then sameStep = true end
                end
            end
            shared[#shared + 1] = { id = id, count = #goals, sameStep = sameStep }
        end
    end
    table.sort(shared, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if a.sameStep ~= b.sameStep then return a.sameStep end
        return a.id < b.id
    end)
    table.sort(profiles, function(a, b) return a.key < b.key end)
    return { members = profiles, shared = shared, tank = tank, healer = healer, both = both,
        low = low, high = high, score = score, key = key }
end

local function Better(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return a.key < b.key
end

local function Grow(seed, neighbors, size, results, seen)
    local members, accounts = { seed }, { [seed.account] = true }
    local low, high, pairTotal = seed.level, seed.level, 0
    for count = 2, size or MAX_SIZE do
        local best, bestScore, bestPairs, bestLow, bestHigh
        for _, node in ipairs(neighbors) do
            local nextLow, nextHigh = math.min(low, node.level), math.max(high, node.level)
            local gap = nextHigh - nextLow
            if gap <= MAX_LEVEL_GAP and not accounts[node.account] then
                local pairPoints = pairTotal
                for _, member in ipairs(members) do pairPoints = pairPoints + PairScore(member, node) end
                local score = pairPoints / (count * (count - 1) / 2) + Composition(members, node) + count * 3 - gap * 4
                if not best or score > bestScore or (score == bestScore and node.key < best.key) then
                    best, bestScore, bestPairs, bestLow, bestHigh = node, score, pairPoints, nextLow, nextHigh
                end
            end
        end
        if not best then break end
        members[#members + 1], accounts[best.account] = best, true
        pairTotal, low, high = bestPairs, bestLow, bestHigh
        if not size or count == size then
            local names = {}
            for _, member in ipairs(members) do names[#names + 1] = member.key end
            table.sort(names)
            local key = table.concat(names, "\031")
            if not seen[key] then
                seen[key] = true
                local candidate = { score = bestScore, key = key, low = low, high = high }
                if #results < MAX_RESULTS or Better(candidate, results[#results]) then
                    candidate.members = { unpack(members) }
                    results[#results + 1] = candidate
                    table.sort(results, Better)
                    results[MAX_RESULTS + 1] = nil
                end
            end
        end
    end
end

function Parties.Begin(profiles, size, matchesSearch)
    local nodes, byLevel, byQuest = {}, {}, {}
    for _, profile in ipairs(profiles) do
        local node = { profile = profile, key = profile.key, account = profile.partyAccount,
            level = profile.level, class = classes[profile.classID] or EMPTY, goals = {}, pairs = {} }
        nodes[#nodes + 1] = node
        for _, goal in ipairs(profile.goals or EMPTY) do node.goals[goal.id] = goal end
    end
    table.sort(nodes, function(a, b) return a.key < b.key end)
    for index, node in ipairs(nodes) do
        node.index = index
        Index(byLevel, node)
        for id in pairs(node.goals) do
            local buckets = byQuest[id]
            if not buckets then buckets = {} byQuest[id] = buckets end
            Index(buckets, node)
        end
    end
    local results, seen, cursor = {}, {}, 1
    return function(budget)
        local last = math.min(#nodes, cursor + budget - 1)
        for index = cursor, last do
            local node = nodes[index]
            if not matchesSearch or matchesSearch(node.profile) then
                Grow(node, Neighbors(node, byLevel, byQuest), size, results, seen)
            end
        end
        cursor = last + 1
        if cursor <= #nodes then return end
        local described = {}
        for index, result in ipairs(results) do
            described[index] = Describe(result.members, result.score, result.low, result.high, result.key)
        end
        return described
    end
end

function Parties.Suggest(profiles, size, matchesSearch)
    return Parties.Begin(profiles, size, matchesSearch)(#profiles)
end
