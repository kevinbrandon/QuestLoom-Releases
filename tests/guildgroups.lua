local addon = {}
for _, name in ipairs({ "GuildFlags", "GuildParties", "GuildRoster", "GuildOwners", "GuildGroups", "GuildSync" }) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end
local groups, sync = addon.GuildGroups, addon.GuildSync
local function Candidate(key, flags, score, owner, fixed)
    return { key = key, flags = flags, score = score, owner = owner, fixed = fixed, ready = true }
end
local party = {
    Candidate("Tank alt", 32, .9, "Owner 1"), Candidate("Healer alt", 16, .95, "Owner 1"),
    Candidate("Hybrid", 48, .7), Candidate("First damage", 8, 1, nil, true),
    Candidate("Second damage", 8, .6), Candidate("Third damage", 8, .5),
}
local full = assert(groups.Compose(party))
assert(full.ready and #full.members == 5 and full.members[1].candidate.key == "Hybrid")
assert(full.members[2].candidate.key == "Healer alt")
local partial = assert(groups.Compose({ party[1], party[4], party[5], party[6] }))
assert(not partial.ready and partial.missing[1] == "1 healer")

local caps = { 1, 1, 3 }
local roleBits = { 32, 16, 8 }
local function Brute(rows)
    local bestCount, bestScore = -1, -1
    local count, used = { 0, 0, 0 }, {}
    local function Walk(index, size, score)
        local row = rows[index]
        if not row then
            if size > bestCount or (size == bestCount and score > bestScore) then bestCount, bestScore = size, score end
            return
        end
        if not row.fixed then Walk(index + 1, size, score) end
        local owner = row.owner or row.key
        if used[owner] then return end
        used[owner] = true
        for i, role in ipairs(roleBits) do
            if addon.GuildFlags.Has(row.flags, role) and count[i] < caps[i] then
                count[i] = count[i] + 1
                Walk(index + 1, size + 1, score + row.score)
                count[i] = count[i] - 1
            end
        end
        used[owner] = nil
    end
    Walk(1, 0, 0)
    return bestCount, bestScore
end
local seed = 11273
local function Random(n)
    seed = seed * 16807 % 2147483647
    return seed % n
end
for _ = 1, 200 do
    local small = {}
    for i = 1, 7 do small[i] = Candidate(tostring(i), (Random(7) + 1) * 8, Random(100) / 100, tostring(Random(5)), i == 1) end
    local count, score = Brute(small)
    local solution = assert(groups.Compose(small))
    assert(solution.count == count and math.abs(solution.score - score) < 1e-10)
end
local score, measured = groups.Score({ quests = 1, level = .5 })
assert(score == .325 and measured == .4)
local person = { key = "guild", identity = "guid-guild", name = "Kestrel Bay", level = 19, availableNow = true,
    intent = { flags = 34, dungeon = 209, access = true }, tag = "Account#92", map = 1421 }
local selection = { mode = "ready", minimum = 16, maximum = 22, target = 19, dungeon = 209 }
assert(groups.Candidate(person, { map = 1421 }, selection).ready)
person.intent.access = false
assert(not groups.Candidate(person, { map = 1421 }, selection))
person.intent.access, person.intent, person.availableNow = true, nil, false
assert(not groups.Candidate(person, { map = 1421 }, selection))
local now, outgoing = 100, {}
GetTime = function() return now end
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function(prefix) assert(prefix == "QuestLoomGuild2") return 0 end,
    SendAddonMessage = function(prefix, message, channel)
        assert(prefix == "QuestLoomGuild2" and channel == "GUILD")
        outgoing[#outgoing + 1] = message
        return 0
    end,
}
local roster = { ["kestrel bay"] = { identityGUID = "guid-guild", name = "Kestrel Bay", online = true } }
sync.Init({}, function() return "guild-key", roster end, function() end)
assert(sync.Receive("QuestLoomGuild2", "I34,209,1,0", "GUILD", "Kestrel Bay"))
assert(sync.Lookup("kestrel bay", now).access)
assert(sync.Receive("QuestLoomGuild2", "I34,209,1,0", "GUILD", "Unrostered Sender"))
assert(not sync.Lookup("unrostered sender", now))
assert(not sync.Lookup("kestrel bay", now + 120))
sync.SetIntent({ flags = 34, dungeon = 209, access = true })
assert(#outgoing == 1 and outgoing[1] == "I34,209,1,0")
sync.Tick(now + 54)
assert(#outgoing == 1)
sync.Tick(now + 55)
assert(#outgoing == 2)
sync.SetIntent(nil)
assert(outgoing[3] == "IX")
sync.ScopeChanged()
assert(not sync.Seeking())
print("Verified exact role assignment against brute force, access requirements, and session-only guild intentions")
