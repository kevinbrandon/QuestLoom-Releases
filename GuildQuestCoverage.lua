local _, addon = ...
local Coverage = {}
addon.GuildQuestCoverage = Coverage
local manifests = addon.GuildManifest
local manifest = manifests.latest
local EMPTY = {}
manifest.zones, manifest.zoneIndex = { unpack(manifest.zones) }, {}
manifest.zones[#manifest.zones + 1] = 1449
for index, map in ipairs(manifest.zones) do manifest.zoneIndex[map] = index end
manifest.questRows, manifest.questIDs, manifest.questByID = addon.GuildQuestCatalog, {}, {}
for _, row in ipairs(manifest.questRows) do
    manifest.questIDs[row.index], manifest.questByID[row.id] = row.id, row
end

local function Eligible(row, combo, level)
    return row.minimum <= level and (not row.faction or (combo and row.faction == combo.faction))
        and (not row.class or (combo and row.class == combo.classID))
        and (not row.race or (combo and row.race == combo.raceID))
end

function Coverage.State(profile, id)
    local flags = profile and profile.coverage and profile.coverage.facts
    if flags and flags[id] ~= nil then return flags[id] and "Completed at scan" or "No completion recorded" end
    return "Completion unknown"
end

function Coverage.Find(rows, questID, knownOnly)
    local matches = {}
    for _, row in ipairs(rows) do
        local state = Coverage.State(row.snapshot, questID)
        local active
        if row.live or row.snapshot and row.snapshot.goals then
            for _, goal in ipairs(row.displayGoals or row.snapshot and row.snapshot.goals or EMPTY) do
                if goal.id == questID then active = goal break end
            end
        end
        if active or state ~= "Completion unknown" or not knownOnly then
            matches[#matches + 1] = { row = row, state = state, active = active }
        end
    end
    return matches
end

local function Has(requirement, id)
    return requirement == nil or requirement == 0 or (id and id > 0 and math.floor(requirement / 2 ^ (id - 1)) % 2 == 1)
end

function Coverage.Availability(id, row, offered)
    if offered then return "Confirmed offer" end
    local data = row and row.snapshot and manifests.Get(row.snapshot.revision)
    local localRow = data and data.questByID and data.questByID[id] or manifest.questByID[id]
    local combo = data and data.combos[row.snapshot.combo]
    local level = row and (row.facts and row.facts.level.value or row.level)
    local facts = row and row.snapshot and row.snapshot.coverage and row.snapshot.coverage.facts or EMPTY
    local locations = addon.QuestieLocations
    local extra = locations and locations.GuildQuestRequirements and locations.GuildQuestRequirements(id)
    local minimum = extra and extra.minimum or localRow and localRow.minimum
    if level and minimum and minimum > level then return "Blocked · level " .. minimum end
    if combo and localRow and not Eligible(localRow, combo, level or 60) then return "Blocked · character requirements" end
    if not extra then return "Availability unknown" end
    if extra.maximum and extra.maximum > 0 and level and level > extra.maximum then return "Blocked · above level range" end
    if combo and ((extra.class and not Has(extra.class, combo.classID))
        or (extra.race and combo.raceID > 0 and not Has(extra.race, combo.raceID))) then
        return "Blocked · class or race requirement"
    end
    local uncertain = extra.special or extra.repeatable or not combo or not level or (extra.race and combo.raceID == 0)
    local note = row and row.snapshot
    local needed = extra.skill
    if type(needed) == "table" and needed[1] and needed[2] then
        local available
        for _, profession in ipairs(note and note.professions or EMPTY) do
            if data.professions[profession.id] == needed[1] and profession.skill < 511 then available = profession.skill break end
        end
        if available and available < needed[2] then return "Blocked · profession skill " .. needed[2] end
        if not available then uncertain = true end
    end
    local standing = note and note.blocks and note.blocks.D
    local thresholds = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000, 43000 }
    local function ReputationGate(requirement, minimumGate)
        if type(requirement) ~= "table" or type(requirement[1]) ~= "number" or type(requirement[2]) ~= "number" then return end
        if standing then
            for index, faction in ipairs(data.factions or EMPTY) do
                if faction == requirement[1] then
                    local rank = standing.standings[index] + 1
                    local low, high = thresholds[rank], thresholds[rank + 1] - 1
                    if minimumGate then
                        if high < requirement[2] then return false end
                        if low >= requirement[2] then return true end
                    else
                        if low > requirement[2] then return false end
                        if high < requirement[2] then return true end
                    end
                end
            end
        end
    end
    for i = 1, 2 do
        local requirement = i == 1 and extra.minRep or (i == 2 and extra.maxRep)
        if requirement then
            local meets = ReputationGate(requirement, i == 1)
            if meets == false then return "Blocked · reputation requirement" end
            if meets == nil then uncertain = true end
        end
    end
    for _, parent in ipairs(extra.parents) do
        if facts[parent] == false then return "Blocked · prerequisite " .. parent end
        if not facts[parent] then uncertain = true end
    end
    for _, group in ipairs(extra.alternatives) do
        local complete, unknown = false, false
        for _, parent in ipairs(group) do
            if facts[parent] == true then complete = true elseif facts[parent] == nil then unknown = true end
        end
        if not complete and not unknown then return "Blocked · alternative prerequisites" end
        if not complete then uncertain = true end
    end
    for _, exclusion in ipairs(extra.excludes) do
        if facts[exclusion] then return "Blocked · conflicting quest " .. exclusion end
        if facts[exclusion] == nil then uncertain = true end
    end
    if uncertain then return "Availability unknown · requirements need review" end
    return "Likely available"
end
