local _, addon = ...
local Services = {}
addon.GuildServices = Services
local manifest = addon.GuildManifest.latest
local EMPTY = {}
manifest.materials = { 2589, 2592, 4306, 4338, 14047, 2840, 2841, 3575, 3859, 12359, 2770, 2771, 2772, 3858,
    10620, 2318, 2319, 4234, 4304, 8170, 2447, 765, 2449, 785, 2450, 2452, 2453, 3355, 3356, 3357, 8831,
    8836, 13463, 13464, 13465, 13466, 10940, 11083, 11137, 11176, 16204, 2320, 2321, 4291 }
manifest.factions = { 529, 609, 576, 59, 749, 270, 87, 910 }
manifest.standings = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
Services.ReputationRuns = { [529] = "Stratholme or Scholomance", [609] = "Silithus quests", [576] = "Felwood furbolg quests",
    [59] = "Thorium Brotherhood turn-ins", [749] = "Molten Core", [270] = "Zul'Gurub", [87] = "Bloodsail quests",
    [910] = "Ahn'Qiraj" }
local materialIndex = {}
for i, id in ipairs(manifest.materials) do materialIndex[id] = i end
Services.MaterialIndex = materialIndex

local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end
local function Integer(value, min, max)
    return Plain(value, "number") and value >= min and value <= max and value % 1 == 0
end
local function PublicTable(value)
    return Plain(value, "table") and (not _G.issecrettable or not _G.issecrettable(value))
end

local function Skill(record, id)
    return record and record.professions and record.professions[id]
end

function Services.Professions(record)
    local ordered = {}
    for id, skillID in ipairs(manifest.professions) do
        local skill = Skill(record, skillID)
        if skill and Integer(skill.rank, 1, 510) then ordered[#ordered + 1] = { id = id, skill = skill.rank } end
    end
    while #ordered < 2 do ordered[#ordered + 1] = { id = 15, skill = 511 } end
    return { ordered[1], ordered[2] }
end

function Services.RecipeKnown(profile, spell)
    return profile and profile.recipes and profile.recipes[spell]
end

function Services.Rested()
    local rest, maxXP = _G.GetXPExhaustion and _G.GetXPExhaustion(), UnitXPMax and UnitXPMax("player")
    if Integer(rest, 0, 2 ^ 31 - 1) and Integer(maxXP, 1, 2 ^ 31 - 1) then return math.min(30, math.floor(rest * 20 / maxXP)) end
    return 31
end

-- Forever's talent window orders its three headers by display group. The
-- specialization is the class itself and has no per-tree point totals.
local talentNames = {}
local function TalentHeaders(traits, info)
    if not (PublicTable(info) and PublicTable(info.treeIDs)) then return end
    for _, tree in ipairs(info.treeIDs) do
        if Integer(tree, 1, 2 ^ 31 - 1) then
            local headers = traits.GetGroupDisplayInfoByTreeID(tree)
            if PublicTable(headers) and #headers == 3 then return headers, tree end
        end
    end
end

-- Forever selects a combat configuration for the active Primary/Secondary
-- tab. The generic class config can be missing or point to a different build.
local function CombatConfig()
    local specs = _G.C_SpecializationInfo
    if specs and specs.GetActiveSpecGroup and specs.GetCombatConfigIDForSpecGroup then
        local group = specs.GetActiveSpecGroup()
        if Integer(group, 1, 2) then return specs.GetCombatConfigIDForSpecGroup(group) end
    end
end

-- Only trust a fallback count when every purchased rank belongs to exactly
-- one of the three displayed groups. Granted ranks are not spent points.
local function PurchasedRanks(traits, config, tree, indices)
    if not (traits.GetTreeNodes and traits.GetNodeInfo) then return end
    local nodes = traits.GetTreeNodes(tree)
    if not PublicTable(nodes) or #nodes == 0 then return end
    local totals, seen = { 0, 0, 0 }, {}
    for _, id in ipairs(nodes) do
        if not Integer(id, 1, 2 ^ 31 - 1) or seen[id] then return end
        seen[id] = true
        local node = traits.GetNodeInfo(config, id)
        if not PublicTable(node) or not Integer(node.ranksPurchased, 0, 62) then return end
        if node.ranksPurchased > 0 then
            if not PublicTable(node.groupIDs) then return nil, true end
            local index
            for _, group in ipairs(node.groupIDs) do
                if indices[group] then
                    if index then return nil, true end
                    index = indices[group]
                end
            end
            if not index then return nil, true end
            totals[index] = totals[index] + node.ranksPurchased
        end
    end
    local total = totals[1] + totals[2] + totals[3]
    if total > 0 and total <= 62 then return totals end
end

local function ActiveTalents()
    local api, traits = _G.C_ClassTalents, _G.C_Traits
    if not (traits and traits.GetConfigInfo and traits.GetGroupDisplayInfoByTreeID) then return end
    local ok, config = pcall(CombatConfig)
    if not ok or not Integer(config, 1, 2 ^ 31 - 1) then
        config = api and api.GetActiveConfigID and api.GetActiveConfigID()
    end
    if not Integer(config, 1, 2 ^ 31 - 1) then return end
    local headers, tree = TalentHeaders(traits, traits.GetConfigInfo(config))
    if not headers then return end
    local ids, indices, names = {}, {}, {}
    for index, header in ipairs(headers) do
        if not PublicTable(header) then return end
        local id = header.groupID
        if not Integer(id, 1, 2 ^ 31 - 1) or indices[id] then return end
        ids[index], indices[id] = id, index
        if Plain(header.displayName, "string") and header.displayName ~= "" then names[index] = header.displayName end
    end
    local _, _, class = UnitClass("player")
    if Plain(class, "number") then talentNames[class] = names end
    if traits.ConfigHasStagedChanges and traits.ConfigHasStagedChanges(config) then
        return nil, "Apply or discard your talent changes, then refresh."
    end

    local read, groups = pcall(traits.GetGroupCurrencyInfo, config, ids)
    local points = { 63, 63, 63 }
    for _, group in ipairs(read and PublicTable(groups) and groups or EMPTY) do
        if PublicTable(group) and Plain(group.traitNodeGroupID, "number") then
            local index = indices[group.traitNodeGroupID]
            local currency = PublicTable(group.currencyInfos) and group.currencyInfos[1]
            if index and PublicTable(currency) and Integer(currency.spent, 0, 62) then
                points[index] = currency.spent
            end
        end
    end
    if points[1] + points[2] + points[3] == 0 or points[1] == 63 or points[2] == 63 or points[3] == 63 then
        local counted, totals, ambiguous = pcall(PurchasedRanks, traits, config, tree, indices)
        if ambiguous then return nil, "Couldn’t match spent points to talent trees. Open Talents and refresh." end
        if counted and totals then
            for i, spent in ipairs(points) do
                if spent > 0 and spent < 63 and spent ~= totals[i] then return points end
            end
            return totals
        end
    end
    return points
end

function Services.TalentName(class, tree)
    return talentNames[class] and talentNames[class][tree]
end

function Services.Talents()
    local ok, points, reason = pcall(ActiveTalents)
    if not ok or not points then points = { 63, 63, 63 } end
    for _, count in ipairs(points) do
        if count == 63 then return points, reason or "Talent points unavailable. Open Talents and refresh." end
    end
    return points
end

function Services.Standings(values)
    local result = {}
    for index, id in ipairs(manifest.factions) do
        local standing = values[id]
        if not Integer(standing, 1, 8) then return end
        result[index] = standing - 1
    end
    return result
end

function Services.Reputation()
    local api = _G.C_Reputation
    local values = {}
    if api and api.GetFactionDataByID then
        for _, id in ipairs(manifest.factions) do
            local ok, info = pcall(api.GetFactionDataByID, id)
            if ok and PublicTable(info) and Integer(info.reaction, 1, 8) then values[id] = info.reaction end
        end
    end
    return values
end

function Services.Requests(requests, priority)
    local result, seen = {}, {}
    for _, request in ipairs(requests or EMPTY) do
        local id = type(request) == "table" and materialIndex[request.item]
        if id and not seen[id] and Integer(request.quantity, 1, 2 ^ 31 - 1) then
            seen[id] = true
            result[#result + 1] = { id = id, quantity = math.min(127, request.quantity) }
            if #result == 2 then break end
        end
    end
    local used = #result
    while #result < 2 do result[#result + 1] = { id = 0, quantity = 0 } end
    return { requests = result, priority = used > 0 and Integer(priority, 0, 3) and priority or 0 }
end

function Services.Record()
    local scope = addon.GuildFinder.GuildScope()
    local record = addon.CharacterStorage.Current()
    if not (scope and record) then return end
    if type(record.guildServiceHistory) ~= "table" then record.guildServiceHistory = { version = 1, guilds = {} } end
    local saved = record.guildServiceHistory
    if saved.version ~= 1 or type(saved.guilds) ~= "table" then return end
    local destination, home
    if addon.Hearthstone then destination, home = addon.Hearthstone.CurrentBind() end
    local level = UnitLevel and UnitLevel("player")
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local xp, xpMax = UnitXP and UnitXP("player"), UnitXPMax and UnitXPMax("player")
    saved.guilds[scope] = { at = addon.GuildProfile.ServerTime(), rested = Services.Rested(),
        map = Integer(map, 1, 2 ^ 31 - 1) and map or nil,
        free = addon.VendorRoute and addon.VendorRoute.FreeSlots(), hearth = home and home.mapID,
        hearthName = Plain(destination, "string") and destination or nil,
        level = Integer(level, 1, 60) and level or nil, xp = Integer(xp, 0, 2 ^ 31 - 1) and xp or nil,
        xpMax = Integer(xpMax, 0, 2 ^ 31 - 1) and xpMax or nil }
end
