-- Level 60 PvE targets from Icy Veins' WoW Forever guides, December 2026.
-- See docs/TALENT_BUILDS.md for per-build sources. One digit per talent in
-- GuildTalentCatalog order. Keep these local and separate from guild data.
local _, addon = ...
local targets = {
    [1] = {
        { "Arms · Two-handed", "30303213132215201", "050500050110000000", "200000000000000000" },
        { "Fury · Dual wield", "30303213102000000", "050530055102100231", "000000000000000000" },
        { "Protection · Raids", "05000000000000000", "055000050000000000", "050530120301021251" },
    },
    [2] = {
        { "Holy · Healing", "50320215012101251", "50012000000000000", "05230000200000000" },
        { "Protection · Holy hybrid", "05025210220121000", "05302102213501030", "00000000000000000" },
        { "Retribution · Shockadin", "05025210220101000", "00000000000000000", "05233011201301350" },
    },
    [3] = {
        { "Beast Mastery", "5120201505101251", "0053052000500000", "000000000000000000" },
        { "Marksmanship · Pet", "5120201400100000", "0053052001522051", "400000000000000000" },
        { "Survival · Melee weaving", "0000000000000000", "0053150011400000", "500230230050220151" },
    },
    [4] = {
        { "Combat · Sinister Strike", "00530320201000000", "3200132202012321551", "000000000000000000" },
        { "Subtlety · Bleed", "02530201200000000", "3200000000000000000", "305223031301001151" },
    },
    [5] = {
        { "Discipline", "005005031330011531", "30505103102000000", "00000000000000000" },
        { "Holy", "005305001030000000", "03505103032021531", "00000000000000000" },
        { "Shadow", "005304000030000000", "30000000000000000", "50042101251312051" },
    },
    [7] = {
        { "Enhancement", "0533031020000000", "055030110051212251", "0000000000000000" },
        { "Enhancement · Dungeons", "5030010000000000", "055030110051212251", "0530000000000000" },
        { "Restoration", "0000000000000000", "055000000000000000", "5530003315513151" },
    },
    [8] = {
        { "Arcane · Fire", "050205203100311531", "52500001200100000", "003000000000000000" },
        { "Fire · Arcane", "050205200100100000", "55500001230133031", "003000000000000000" },
        { "Frost · AoE", "203205003000300000", "00000000000000000", "203502333101331201" },
    },
    [9] = {
        { "Affliction", "25500020135201351", "0050203001000000000", "0500000000000000" },
        { "Demonology · Succubus", "00200000000000000", "0005003231220301351", "0550005003000000" },
    },
    [11] = {
        { "Restoration", "5520220110000000", "00000000000000000000", "0553005103113051" },
    },
}

local cache = {}

-- The source guides specify only the final ranks. QuestLoom suggests a
-- path through those ranks, starting with the largest tree and taking the
-- deepest unlocked targets first. Catalog order breaks ties within a tier.
local function LevelingOrder(build)
    local order, trees = {}, {1, 2, 3}
    table.sort(trees, function(a, b)
        if build.totals[a] == build.totals[b] then return a < b end
        return build.totals[a] > build.totals[b]
    end)
    for _, t in ipairs(trees) do
        local tree, ranks = build.catalog[t], {}
        for spent = 0, build.totals[t] - 1 do
            local best
            for i, node in ipairs(tree) do
                if (node.row - 1) * 5 > spent then break end
                if (ranks[i] or 0) < build.ranks[t][i] and (not best or node.row > tree[best].row)
                    and (node.parent == 0 or ranks[node.parent] == tree[node.parent].max) then
                    best = i
                end
            end
            ranks[best] = (ranks[best] or 0) + 1
            order[#order+1] = {tree=t, index=best, rank=ranks[best]}
        end
    end
    return order
end

function addon.GuildTalentView.AtLevel(guide, level)
    guide.order = guide.order or LevelingOrder(guide)
    local points = math.max(0, level - 9)
    local trees = {}
    for t, tree in ipairs(guide.catalog) do
        trees[t] = {}
        for i, node in ipairs(tree) do trees[t][i] = {node.row, node.col, 0, node.max} end
    end
    for i = 1, points do
        local pick = guide.order[i]
        trees[pick.tree][pick.index][3] = pick.rank
    end
    local build = addon.GuildTalentView.FromTrees(guide.class, trees)
    build.name, build.level = guide.name, level
    build.pick, build.upcoming = guide.order[points], guide.order[points+1]
    return build
end

function addon.GuildTalentView.Guides(class)
    if not targets[class] then return {} end
    if cache[class] then return cache[class] end
    local builds = {}
    for _, entry in ipairs(targets[class]) do
        local trees = {}
        for t, tree in ipairs(addon.GuildTalentCatalog[class]) do
            local digits = entry[t+1]
            if #digits ~= #tree then break end
            trees[t] = {}
            for i, node in ipairs(tree) do
                trees[t][i] = {node.row, node.col, tonumber(digits:sub(i,i)), node.max}
            end
        end
        -- Apply the same tier, prerequisite and point limits as inspected builds.
        local build = addon.GuildTalentView.FromTrees(class, trees)
        if build and build.totals[1]+build.totals[2]+build.totals[3] == 51 then
            build.name = entry[1]
            builds[#builds+1] = build
        end
    end
    cache[class] = builds
    return builds
end
