local _, addon = ...
local Model = {}
addon.GuildGearModel = Model

-- Primary stats, generic healing and spell power, attack power, ranged attack power,
-- hit, crit, haste, defense, armor. Weapon DPS is supplied in hundredths.
local weights = {
    tank = { 7, 8, 19, 1, 1, 0, 1, 3, 0, 6, 4, 3, 15, 2, 15 },
    melee = { 20, 18, 5, 1, 1, 0, 1, 10, 2, 15, 12, 9, 2, 0, 32 },
    ranged = { 3, 22, 6, 6, 2, 0, 1, 2, 15, 14, 12, 9, 2, 0, 36 },
    spell = { 1, 2, 9, 17, 7, 2, 19, 0, 0, 17, 12, 9, 2, 0, 0 },
    heal = { 1, 2, 9, 17, 13, 18, 11, 0, 0, 0, 8, 10, 1, 0, 0 },
}

-- Tree indices follow the class's client tab order. Index 0 is the leveling default.
local builds = {
    [1] = { [0] = "melee", "melee", "melee", "tank" },
    [2] = { [0] = "melee", "heal", "tank", "melee" },
    [3] = { [0] = "ranged", "ranged", "ranged", "ranged" },
    [4] = { [0] = "melee", "melee", "melee", "melee" },
    [5] = { [0] = "spell", "heal", "heal", "spell" },
    [7] = { [0] = "melee", "spell", "melee", "heal" },
    [8] = { [0] = "spell", "spell", "spell", "spell" },
    [9] = { [0] = "spell", "spell", "spell", "spell" },
    [11] = { [0] = "melee", "spell", "melee", "heal" },
}
Model.Builds = builds
Model.StatIndices = { 0, 1, 2, 3, 13, 4, 5, 14, 15, 17, 18, 19, 22, 27 }
local classArmor = { [1] = 3, [2] = 3, [3] = 2, [4] = 2, [5] = 1, [7] = 2, [8] = 1, [9] = 1, [11] = 2 }
local weapons = {
    [1] = "12346789", [2] = "14679", [3] = "123689", [4] = "2349", [5] = "248",
    [7] = "123478", [8] = "289", [9] = "289", [11] = "23468",
}
local ranged = { [1] = "12349", [2] = "7", [3] = "123", [4] = "1234", [5] = "5",
    [7] = "8", [8] = "5", [9] = "5", [11] = "6" }
local sourceType = { 1, 2, 3, 5, 8, 9, 10, 6, 7, 11, 11, 12, 12, 4, 13, 13, 14 }
Model.SourceType = sourceType

function Model.Score(stats, dps, classID, tree)
    local build = builds[classID] and weights[builds[classID][tree]]
    if not build or type(stats) ~= "table" or type(dps) ~= "number" then return end
    local sum = build[15] * dps
    for i = 1, #Model.StatIndices do
        local value = stats[i] or 0
        if type(value) ~= "number" or value ~= value or math.abs(value) > 100000 then return end
        sum = sum + build[i] * value * 100
    end
    return math.floor(sum / 100 + .5)
end

function Model.Eligible(item, classID, level, faction, index)
    local maxArmor = classArmor[classID]
    if not maxArmor or item.required > level or item.type ~= sourceType[index]
        or (faction and item.faction ~= 0 and item.faction ~= faction)
        or (item.classes ~= 0 and math.floor(item.classes / 2 ^ classID) % 2 == 0) then return false end
    if level >= 40 and (classID == 1 or classID == 2 or classID == 3 or classID == 7) then maxArmor = maxArmor + 1 end
    if item.armor > maxArmor then return false end
    if item.type == 13 then
        if (index == 15 and (item.hand == 3 or item.weapon == 5 or item.weapon == 7))
            or (index == 16 and (item.hand == 1 or item.hand == 4)) then return false end
        if item.weapon ~= 5 and not weapons[classID]:find(tostring(item.weapon), 1, true) then return false end
    elseif item.type == 14 and not ranged[classID]:find(tostring(item.ranged), 1, true) then return false end
    return true
end

function Model.BuildRanges(scores, bits)
    local values = {}
    for value in pairs(scores) do values[#values + 1] = value end
    table.sort(values)
    local buckets, codes = {}, {}
    local usable = 2 ^ bits - 2
    for i, value in ipairs(values) do
        local code = 1 + math.floor(usable * (i - 1) / #values)
        local bucket = buckets[code]
        if not bucket then bucket = { min = value } buckets[code] = bucket end
        bucket.max, codes[value] = value, code
    end
    return buckets, codes, #values
end

function Model.Compare(score, interval)
    if not score or not interval then return "review" end
    if score > interval.max then return "clear" end
    if score > interval.min then return "possible" end
    return "none"
end

local function ReadNumbers(text)
    local values = {}
    for field in text:gmatch("%-?%d+") do values[#values + 1] = tonumber(field) end
    return values
end

local typed, byID, suffixes = {}, {}, {}
function Model.Items(kind)
    if typed[kind] then return typed[kind] end
    local rows = {}
    local catalog = addon.GuildGearCatalog
    for line in (catalog[kind] or ""):gmatch("[^\n]+") do
        local f = ReadNumbers(line)
        if #f >= 28 then
            local row = {
                id = f[1], type = kind, required = f[2], armor = f[3], weapon = f[4], hand = f[5], ranged = f[6],
                faction = f[7], classes = f[8], profession = f[9], complex = f[10] == 1, binding = f[11],
                ilvl = f[12], dps = f[13], budget = f[14], stats = {}, suffixes = {},
            }
            for i = 1, #Model.StatIndices do row.stats[i] = f[14 + i] end
            for i = 29, #f do row.suffixes[#row.suffixes + 1] = f[i] end
            rows[#rows + 1], byID[row.id] = row, row
        end
    end
    typed[kind] = rows
    return rows
end

function Model.Item(id, index)
    if not byID[id] then Model.Items(sourceType[index]) end
    return byID[id]
end

function Model.Suffix(id, item)
    local catalog = addon.GuildGearCatalog.suffixes
    local coeff = suffixes[id]
    if not coeff and catalog[id] then coeff = ReadNumbers(catalog[id]) suffixes[id] = coeff end
    if not coeff then return end
    local stats = {}
    for i, base in ipairs(item.stats) do stats[i] = base + math.floor(coeff[i] * item.budget / 10000) end
    return stats
end

function Model.Scores(item, classID, tree, visit)
    visit(Model.Score(item.stats, item.dps, classID, tree), 0)
    for _, suffixID in ipairs(item.suffixes) do
        local stats = Model.Suffix(suffixID, item)
        if stats then visit(Model.Score(stats, item.dps, classID, tree), suffixID) end
    end
end

local ranges, rangeKeys = {}, {}
function Model.Ranges(profile, index, combo)
    local classID, tree, level = combo.classID, profile.tree, profile.level
    local key = ("%d:%d:%d:%d"):format(classID, tree, level, index)
    local result = ranges[key]
    if not result then
        local scores = {}
        for _, item in ipairs(Model.Items(sourceType[index])) do
            if Model.Eligible(item, classID, level, nil, index) then
                Model.Scores(item, classID, tree, function(score) if score then scores[score] = true end end)
            end
        end
        result = { Model.BuildRanges(scores, 6) }
        ranges[key], rangeKeys[#rangeKeys + 1] = result, key
        if #rangeKeys > 96 then ranges[table.remove(rangeKeys, 1)] = nil end
    end
    return result[1], result[2], result[3]
end
