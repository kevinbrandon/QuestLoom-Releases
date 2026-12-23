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
    local row = addon.ForeverDropData[npc]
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
-- on the first missing rate. A failed optional load never blocks the scan.
local attempted
local function LoadDatabase()
    local addons = _G.C_AddOns
    if attempted or _G.ForeverDBAPI or not (addons and addons.LoadAddOn) then return end
    local locked = InCombatLockdown and InCombatLockdown()
    if (issecretvalue and issecretvalue(locked)) or locked then return end
    attempted = true
    pcall(addons.LoadAddOn, "ForeverDB")
end

-- QuestieDB scans item first, then all sources. Retain one ForeverDB result
-- per active scan, so common drops don't need a fresh copy for every NPC.
function Rates.ForScan()
    LoadDatabase()
    local lastItem, sources
    return function(kind, id, item)
        local chance, sample, label
        local function Consider(value, count, name)
            if Valid(value) and type(count) == "number" and count >= 10 and count % 1 == 0
                and (not sample or count > sample) then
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
                if not chance and row.looted == nil and Valid(row.chance) then
                    return {chance=row.chance, rateSource="ForeverDB reference"}
                end
                Consider(row.chance, row.looted, "ForeverDB")
            end
        end
        if chance then return {chance=chance, rateSource=label, sample=sample} end
    end
end
