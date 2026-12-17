-- Shared source, loaded into each addon's own private table. No storage, scoring or transport.
local _, addon = ...
local Reader = {}
addon.GuildBuildReader = Reader

local function Safe(x)
    assert(not issecretvalue or not issecretvalue(x))
    assert(type(x) ~= "table" or not _G.issecrettable or not _G.issecrettable(x))
    return x
end
local function Num(x)
    assert(type(Safe(x)) == "number" and x >= 0 and x < 2^31 and x%1 == 0)
    return x
end
Reader.Safe, Reader.Num = Safe, Num

function Reader.Group()
    local specs = _G.C_SpecializationInfo
    local getter = specs and specs.GetActiveSpecGroup or _G.GetActiveTalentGroup
    if getter then
        local group = Num(getter())
        assert(group == 1 or group == 2)
        return group
    end
end

local function Legacy()
    assert(Num(_G.GetNumTalentTabs()) == 3)
    local trees = {}
    for i = 1, 3 do
        local n = Num(_G.GetNumTalents(i))
        assert(n > 0 and n <= 64)
        trees[i] = {}
        for j = 1, n do
            local _, _, row, column, rank, maximum = _G.GetTalentInfo(i,j)
            assert(Num(rank) <= Num(maximum) and maximum > 0)
            trees[i][j] = { Num(row), Num(column), rank, maximum }
        end
    end
    return trees
end

local function Modern(class)
    local api, specs = _G.C_Traits, _G.C_SpecializationInfo
    local group = Reader.Group()
    local config = group and specs and specs.GetCombatConfigIDForSpecGroup and Safe(specs.GetCombatConfigIDForSpecGroup(group))
    config = Num(config or _G.C_ClassTalents.GetActiveConfigID())
    if api.ConfigHasStagedChanges then assert(Safe(api.ConfigHasStagedChanges(config)) == false) end
    local info, result = Safe(api.GetConfigInfo(config)), {}
    local definitions = {}
    for t, tree in ipairs(addon.GuildTalentCatalog[class]) do
        result[t] = {}
        for i, node in ipairs(tree) do definitions[node.definition] = { t, i, node } end
    end
    for _, treeID in ipairs(Safe(info.treeIDs)) do
        for _, id in ipairs(Safe(api.GetTreeNodes(Num(treeID)))) do
            local node = Safe(api.GetNodeInfo(config,Num(id)))
            local rank, match = Num(node.ranksPurchased), nil
            for _, entry in ipairs(Safe(node.entryIDs)) do
                local detail = Safe(api.GetEntryInfo(config,Num(entry)))
                local known = definitions[Safe(detail.definitionID)]
                if known then assert(not match) match = known end
            end
            if match then
                local t, i, talent = unpack(match)
                assert(not result[t][i] and Num(node.maxRanks) == talent.max and rank <= talent.max)
                result[t][i] = { talent.row, talent.col, rank, talent.max }
            else assert(rank == 0) end
        end
    end
    for t, tree in ipairs(addon.GuildTalentCatalog[class]) do
        for i = 1, #tree do assert(result[t][i]) end
    end
    return result
end

function Reader.Talents(class)
    local traits = _G.C_Traits
    if traits and traits.GetEntryInfo and traits.GetNodeInfo and traits.GetTreeNodes and traits.GetConfigInfo then
        return Modern(class)
    end
    return Legacy()
end

function Reader.Quests()
    local ids, seen = {}, {}
    local function Add(id)
        assert(Num(id) > 0 and not seen[id])
        seen[id], ids[#ids+1] = true, id
    end
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local list = Safe(C_QuestLog.GetAllCompletedQuestIDs())
        for i,id in pairs(list) do assert(Num(i) > 0 and i <= #list) Add(id) end
        assert(#ids == #list)
    else
        local flags = {}
        _G.GetQuestsCompleted(flags)
        for id,yes in pairs(flags) do if Safe(yes) then Add(id) end end
    end
    assert(#ids > 0)
    table.sort(ids)
    return ids
end

function Reader.Item(id,link)
    if not (Safe(id) and type(Safe(link)) == "string") then return end
    local data = link:match("|Hitem:([^|]+)|h") or link:match("^item:([%d:%-]+)$")
    if not data or tonumber(data:match("^(%d+):")) ~= Num(id) then return end
    local suffix = data:match("^[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([^:]*)")
    if suffix and (suffix == "" or suffix:match("^%-?%d+$")) then return { id, tonumber(suffix) or 0 } end
end
