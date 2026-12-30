local addon = {}
for _, name in ipairs({"Router","LootAvailability","ForeverDropData","DropRates","QuestieLocations"}) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end

local rates = addon.DropRates
local function near(a,b) return math.abs(a-b)<1e-9 end
-- Sanity check the shipped snapshot, then isolate the provider tests.
local snapshot = rates.ForScan()
local boar = snapshot(1,3099,774)
assert(boar and boar.sample >= 10 and boar.chance>0 and boar.chance<=1)
assert(not snapshot(2,3099,774))
assert(near(snapshot(1,5808,284321).chance,15/84))
assert(snapshot(1,268530,15944).sample==2625)
addon.ForeverDropData = {[11]="100 80 40 123:1 234:10"}
local lookup = rates.ForScan()
local recorded = lookup(1,11,234)
assert(near(recorded.chance,.2) and recorded.sample==40 and recorded.rateSource=="Forever Drop Tables")
assert(not lookup(1,11,23) and not lookup(1,11,12) and not lookup(1,1,234))

local loads, reads = 0,0
_G.C_AddOns = {LoadAddOn=function(name)
    assert(name=="ForeverDB")
    loads=loads+1
    _G.ForeverDBAPI = {VERSION=1,SCHEMA=1,GetDrops=function(item)
        reads=reads+1
        if item==234 then return {
            {source="c11",chance=.35,looted=35}, {source="o11",chance=.5,looted=60},
            {source="i11",chance=1,looted=300}, {source="c12",chance=.1},
            {source="o12",chance=.8,looted=9}, {source="c13",chance=2,looted=100},
        } end
        error("no data")
    end}
end}
_G.InCombatLockdown=function() return true end
assert(not rates.ForScan()(2,11,234) and loads==0)
_G.InCombatLockdown=nil
lookup=rates.ForScan()
assert(near(lookup(1,11,234).chance,.2), "Prefer larger samples, never add overlapping counts")
local chest=lookup(2,11,234)
assert(chest.rateSource=="ForeverDB" and chest.chance==.5 and chest.sample==60)
assert(lookup(1,12,234).rateSource=="ForeverDB reference")
assert(not lookup(2,12,234) and not lookup(1,13,234))
assert(reads==1 and loads==1)
assert(not lookup(1,11,9999) and reads==2)
_G.ForeverDBAPI.VERSION=2
assert(not rates.ForScan()(2,11,234) and reads==2)
_G.ForeverDBAPI=nil
_G.DropTablesData={format=1, GetChance=function(npc,item)
    assert(npc==11)
    if item==234 then return 15,80 end
    if item==235 then return 0,100 end
    if item==236 then return 100,2 end
    if item==237 then return 200,50 end
    error("optional module unavailable")
end}
lookup=rates.ForScan()
assert(lookup(1,11,234).chance==.15 and lookup(1,11,234).sample==80)
assert(not lookup(2,11,234))
for id=235,238 do assert(not lookup(1,11,id)) end
_G.DropTablesData.GetMob=function() return {from={["blackthornes-mit"]=5}} end
assert(near(lookup(1,11,234).chance,.2))
assert(loads==1)

-- Resolve only pairs already assigned to a source, preserving recorded zeros.
_G.C_Timer={After=function(_,callback) callback() end}
_G.LibQuestieDB={
    flavor={name="Forever"}, RequireContract=function() return true end,
    Support={Get=function(key)
        if key=="ZoneDB" then return {private={areaIdToUiMapId="return {}"}} end
        if key=="QuestieItemDropCorrections" then return {Forever={[234]={[11]=0}}} end
        if key=="QuestieClassicItemDrops" then return {wowheadData="return {[123]={[11]=5}}"} end
    end},
    Item={
        GetAllIds=function() return {123,234,235,288927} end,
        npcDrops=function() return {11} end,
    },
}
local result
assert(addon.QuestieLocations.ScanUnitDrops({{key="npc:11",kind=1,id=11,questItems={},searchLoot=true}},
    function() return true end,function(rows) result=rows["npc:11"] end))
assert(result[234].chance==0 and near(result[123].chance,.02) and result[123].sample==40)
assert(result[235]==true and not result[288927])
print("Verified drop samples, source identity, provider fallback, quest corrections and beta filtering")
