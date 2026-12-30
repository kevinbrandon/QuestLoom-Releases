local _, addon = ...
local Rates = {}
addon.DropRates = Rates

-- Individual Forever observations for sparse Durotar gear, checked 2026-12-23.
-- NPC -> item -> {drops, sample}. Never combine potentially overlapping samples.
-- https://www.wowhead.com/forever/item=15944/ancestral-orb
-- https://www.wowhead.com/forever/item=284321/centaur-raiders-axe
-- https://www.wowhead.com/forever/npc=3227/corrupted-bloodtalon-scythemaw
local observations = {
    [268530] = {[15944]={2,2625}},
    [5808] = {[284321]={15,84}},
    [3227] = {[4692]={1,509}, [15297]={1,509}},
}

local function Snapshot(npc, item)
    local row = addon.ForeverDropData and addon.ForeverDropData[npc]
    if not row then return end
    local drops = tonumber(row:match(" " .. item .. ":(%d+)"))
    if not drops then return end
    local kills, lootable, opened = row:match("^(%d+) (%d+) (%d+) ")
    kills, lootable, opened = tonumber(kills), tonumber(lootable), tonumber(opened)
    -- Drop Tables adjusts observed frequency for kills with no lootable corpse.
    local share = kills > 0 and math.min(1, lootable / kills) or 1
    return share * drops / opened, opened
end

local function Community(db, npc, item)
    if db.format ~= 1 then return end
    if db.GetMob then
        local mob = db.GetMob(npc)
        -- The installed API aggregates imports. Use our beta-subtracted copy
        -- when the public counts still include the identified beta sample.
        if not mob or mob.from and mob.from["blackthornes-mit"] then return end
    end
    local percent, opened = db.GetChance(npc, item)
    if type(percent) == "number" then return percent / 100, opened end
end

local function Sources(db, item)
    local bySource = {}
    if db.VERSION == 1 and db.SCHEMA == 1 then
        for _, row in ipairs(db.GetDrops(item)) do
            if type(row.source) == "string" then bySource[row.source] = row end
        end
    end
    return bySource
end

local function Valid(value)
    return type(value) == "number" and value > 0 and value <= 1
end

-- ForeverDB is load-on-demand. Only ask for its base tables, outside combat,
-- when the provider is first needed. Failed loads leave other sources usable.
local attempted
function Rates.LoadDatabase()
    local addons = _G.C_AddOns
    local load = addons and addons.LoadAddOn or _G.LoadAddOn
    if attempted or _G.ForeverDBAPI or not load then return end
    local locked = InCombatLockdown and InCombatLockdown()
    if (issecretvalue and issecretvalue(locked)) or locked then return end
    attempted = true
    pcall(load, "ForeverDB")
end

-- QuestieDB scans item first, then all sources. Retain one ForeverDB result
-- per active scan, so common drops don't need a fresh copy for every NPC.
function Rates.ForScan()
    Rates.LoadDatabase()
    local lastItem, sources
    return function(kind, id, item)
        local chance, sample, label, priority
        local function Consider(value, count, name, rank)
            rank = rank or 1
            if Valid(value) and type(count) == "number" and count >= 10 and count % 1 == 0
                and (not priority or rank > priority or rank == priority and count > sample) then
                priority = rank
                chance, sample, label = value, count, name
            end
        end
        if kind == 1 then
            local observed = observations[id] and observations[id][item]
            if observed then Consider(observed[1] / observed[2], observed[2], "Wowhead Forever") end
            local data = _G.DropTablesData
            if data then
                local ok, rate, opened = pcall(Community, data, id, item)
                if ok then Consider(rate, opened, "Forever Drop Tables") end
            end
            local rate, opened = Snapshot(id, item)
            Consider(rate, opened, "Forever Drop Tables")
        end
        local db = _G.ForeverDBAPI
        if db then
            if item ~= lastItem then
                local ok, rows = pcall(Sources, db, item)
                lastItem, sources = item, ok and rows or {}
            end
            local row = sources[(kind == 1 and "c" or "o") .. id]
            if row then
                local empty = not row.whileNeeded and row.emptyCorpses
                local factor = Valid(empty) and 1-empty or 1
                if not row.whileNeeded and type(row.recent) == "table" and Valid(row.recent.chance) then
                    Consider(row.recent.chance * factor, row.recent.looted, "ForeverDB · last 4 weeks", 2)
                end
                if not chance and row.looted == nil and Valid(row.chance) then
                    return {chance=row.chance * factor, rateSource="ForeverDB reference"}
                end
                if Valid(row.chance) then
                    Consider(row.chance * factor, row.looted, row.whileNeeded and "ForeverDB · while needed" or "ForeverDB",
                        row.whileNeeded and 3 or 1)
                end
            end
        end
        if chance then return {chance=chance, rateSource=label, sample=sample} end
    end
end

-- Supplemental sources can add missing pairs, even with too few samples
-- for a percentage.
function Rates.VisitItems(id, visit)
    local snapshot = addon.ForeverDropData and addon.ForeverDropData[id]
    if snapshot then
        for item in snapshot:gmatch(" (%d+):") do visit(tonumber(item)) end
    end
    for item in pairs(observations[id] or {}) do visit(item) end
    local db = _G.DropTablesData
    if db and db.format == 1 and db.GetMob then
        local ok, mob = pcall(db.GetMob,id)
        if ok and type(mob) == "table" and not (mob.from and mob.from["blackthornes-mit"]) then
            for _, bucket in pairs(mob.buckets or {}) do
                for item in pairs(bucket.items or {}) do visit(item) end
            end
        end
    end
end
