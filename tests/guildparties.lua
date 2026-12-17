local addon = {}
assert(loadfile("GuildParties.lua"))("QuestLoom", addon)
local parties = addon.GuildParties

local function Character(key, level, classID, goals, owner)
    return { key = key, name = key, level = level, classID = classID, goals = goals or {},
        partyAccount = owner or key, map = 1421 }
end

local function Includes(party, ...)
    local names = {}
    for _, member in ipairs(party.members) do names[member.key] = true end
    for _, key in ipairs({ ... }) do if not names[key] then return false end end
    return true
end

local objective = { id = 424, stage = "o", mask = 1 }
local otherObjective = { id = 424, stage = "o", mask = 2 }
local ready = { id = 424, stage = "t", mask = 0 }
local roster = {
    Character("warrior", 19, 1, { objective }, "account-one"),
    Character("warrior's druid alt", 19, 11, { objective }, "account-one"),
    Character("priest", 19, 5, { objective }),
    Character("mage", 19, 8, { objective }),
    Character("rogue", 19, 4, { ready }),
    Character("hunter", 20, 3, { otherObjective }),
    Character("distant", 42, 1, { objective }),
}
local top = assert(parties.Suggest(roster, 3)[1])
assert(top.both and Includes(top, "priest", "mage") and top.shared[1].count == 3 and top.shared[1].sameStep)
for _, party in ipairs(parties.Suggest(roster)) do
    assert(#party.members >= 2 and #party.members <= 5)
    assert(party.high - party.low <= 5)
    assert(not Includes(party, "warrior", "warrior's druid alt"), "An account gets at most one party slot")
end
local nextParties = parties.Begin(roster, 3)
assert(nextParties(2) == nil and nextParties(2) == nil)
assert(nextParties(#roster)[1].key == top.key, "Incremental ranking gives the same parties")
for size = 2, 5 do
    local matches = parties.Suggest(roster, size, function(member) return member.key == "priest" end)
    assert(#matches > 0)
    for _, party in ipairs(matches) do
        assert(#party.members == size and Includes(party, "priest"), "Search anchors parties at the selected size")
    end
end

local flex = Character("druid", 16, 11)
local mage = Character("caster", 16, 8)
local knight = Character("paladin", 16, 2)
local duo = assert(parties.Suggest({ flex, mage }, 2)[1])
assert(duo.tank and duo.healer and not duo.both, "One hybrid cannot be counted in both support roles")
assert(parties.Suggest({ flex, mage, knight }, 2)[1].both)
local trainee = Character("young warrior", 9, 1)
assert(not parties.Suggest({ trainee, Character("young priest", 9, 5) }, 2)[1].tank)
assert(#parties.Suggest({ flex, roster[#roster] }) == 0, "Exclude incompatible level bands")
assert(not parties.Suggest({ roster[5], roster[6] }, 2)[1].shared[1].sameStep,
    "A common quest with different progress is distinguishable from matching objectives")

local sameClass = {}
for i = 1, 8 do
    sameClass[i] = Character("mage " .. i, 20, 8, {}, "account " .. math.max(1, i - 3))
end
local sameClassParty = assert(parties.Suggest(sameClass, 5)[1])
assert(#sameClassParty.members == 5, "A five-player suggestion can include five distinct accounts of one class")
print("Verified suggested party size, class and level fit, objective overlap, and account exclusivity")
