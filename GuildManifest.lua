local _, addon = ...
local Manifest = {}
addon.GuildManifest = Manifest

-- Wire IDs use this authored order and never the current localization or QuestieDB.
local classes = {
    { 1, "Human", "Alliance", { 1, 2, 3, 4, 5, 8, 9 } },
    { 2, "Orc", "Horde", { 1, 3, 4, 7, 8, 9 } },
    { 3, "Dwarf", "Alliance", { 1, 2, 3, 4, 5, 7 } },
    { 4, "NightElf", "Alliance", { 1, 3, 4, 5, 11 } },
    { 5, "Scourge", "Horde", { 1, 2, 4, 5, 8, 9 } },
    { 6, "Tauren", "Horde", { 1, 3, 7, 11 } },
    { 7, "Gnome", "Alliance", { 1, 4, 5, 8, 9 } },
    { 8, "Troll", "Horde", { 1, 3, 4, 5, 7, 8, 9 } },
    { 0, "Skyborne", "Alliance", { 1, 3, 4, 8, 11 } },
    { 0, "Skyborne", "Horde", { 1, 3, 4, 7, 11 } },
}
local combos, comboKeys = {}, {}
for _, race in ipairs(classes) do
    for _, classID in ipairs(race[4]) do
        local id = #combos + 1
        combos[id] = { raceID = race[1], race = race[2], faction = race[3], classID = classID }
        comboKeys[race[2] .. ":" .. race[3] .. ":" .. classID] = id
    end
end

local zones = { 1411, 1412, 1413, 1416, 1417, 1418, 1419, 1420, 1421, 1422, 1423, 1424, 1425, 1426,
    1427, 1428, 1429, 1430, 1431, 1432, 1433, 1434, 1435, 1436, 1437, 1438, 1439, 1440, 1441, 1442, 1443,
    1444, 1445, 1446, 1447, 1448, 1450, 1451, 1452, 1453, 1454, 1455, 1456, 1457, 1458 }
local professions = { 171, 164, 333, 202, 182, 165, 186, 393, 197, 129, 185, 356, 755, 773, 794 }
local function Index(values)
    local result = {}
    for i, value in ipairs(values) do result[value] = i end
    return result
end
local prototype = {
    revision = 1, combos = combos, zones = zones, professions = professions,
    zoneIndex = Index(zones), professionIndex = Index(professions),
    slots = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 },
    bags = { 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32 },
}

-- Wire order within each effect runs from weakest to strongest. The second
-- value is the First Aid use rank for bandages and player level for potions.
-- https://questing.wiki/wow-forever/professions/first-aid/
-- https://questing.wiki/wow-forever/professions/alchemy/
prototype.supplyFamilies = {
    { aid = true, {1251,1}, {2581,20}, {3530,50}, {3531,75}, {6450,100}, {6451,125}, {8544,150}, {8545,175}, {14529,200}, {14530,225} },
    { {118,1}, {858,3}, {929,12}, {1710,21}, {3928,35}, {13446,45} }, -- healing
    { mana = true, {2455,5}, {3385,14}, {3827,22}, {6149,31}, {13443,41}, {13444,49} },
    { {2456,5}, {18253,50} }, -- rejuvenation
    { rage = true, {5631,4}, {5633,25}, {13442,46} },
    { {6049,23}, {13457,48} }, { {6050,28}, {13456,48} }, -- fire and frost
    { {6052,28}, {13458,48} }, { {6048,17}, {13459,48} }, -- nature and shadow
    { {6051,10}, {13460,48} }, { {13461,48} }, -- holy and arcane
    { {4623,33}, {13455,46} }, { {3823,23}, {9172,37} }, -- stoneshield and invisibility
    { {2459,5} }, { {6372,10} }, { {9030,32} }, { {5634,20} }, { {3387,45} }, { {13462,47} }, { {20008,47} },
}
prototype.supplyIndex, prototype.supplyCount = {}, 0
for _, family in ipairs(prototype.supplyFamilies) do
    for _, item in ipairs(family) do
        prototype.supplyCount = prototype.supplyCount + 1
        prototype.supplyIndex[item[1]] = prototype.supplyCount
    end
end

Manifest.latest = prototype
function Manifest.Get(revision) if revision == prototype.revision then return prototype end end


function Manifest.Combo(race, raceID, faction, classID)
    if not faction or not classID then return 0 end
    if raceID and raceID > 0 then
        for index, combo in ipairs(combos) do
            if combo.raceID == raceID and combo.faction == faction and combo.classID == classID then return index end
        end
    end
    if race then return comboKeys[race .. ":" .. faction .. ":" .. classID] or 0 end
    return 0
end
