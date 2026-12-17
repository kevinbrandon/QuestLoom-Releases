local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildParties", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildProfile" }) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end
local manifest, gear, model = addon.GuildManifest, addon.GuildGear, addon.GuildGearModel
local interval = { min = 100, max = 112 }
assert(model.Compare(100, interval) == "none" and model.Compare(106, interval) == "possible")
assert(model.Compare(112, interval) == "possible" and model.Compare(113, interval) == "clear")
local buckets, codes = model.BuildRanges({ [10] = true, [20] = true, [21] = true }, 6)
assert(codes[10] == 1 and codes[20] == 21 and codes[21] == 42 and buckets[21].max == 20)

local fields = { [1] = 20, [2] = 15, [3] = 6, [14] = 185 }
local function Info(link)
    if link:find("1488", 1, true) then
        return "Fixture chest", link, 3, 31, 26, nil, nil, 1, "INVTYPE_CHEST", nil, 117, 4, 3, 2
    end
end
C_Item = {
    GetItemInfo = Info,
    GetItemStats = function(link)
        assert(link:find("item:", 1, true), "Use the exact link for stats")
        return { ITEM_MOD_STRENGTH_SHORT = fields[1], ITEM_MOD_AGILITY_SHORT = fields[2],
            ITEM_MOD_STAMINA_SHORT = fields[3], ITEM_MOD_ARMOR_SHORT = fields[14] }
    end,
}
local data = {
    revision = 1, combo = manifest.Combo("Human", 1, "Alliance", 1), level = 28, tree = 0, owner = 0,
    flags = 0, day = 100, zone = 0, preset = 0, gear = { 63, 63, 63, 0, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63 },
    talents = { 63, 63, 63 }, professions = { { id = 15, skill = 511 }, { id = 15, skill = 511 } }, layout = 0,
}
local snapshot = data
local row = { name = "Fixture Offline", level = 28, online = false, snapshot = snapshot }
local ref = "item:1488:0:0:0:0:0:12718"
local item = assert(gear.Read(ref, false))
assert(item.vendorPrice == 117)
local result = gear.Compare(item, row)
assert(result.state == "clear" and result.slot == "Chest", "An offline score supports an upgrade with no messages")
assert(gear.Compare(assert(gear.Read(ref, true)), row) == nil, "Current binding is separate from the original binding")
assert(gear.Compare(assert(gear.Read(ref)), row).state == "review")
local combo = manifest.latest.combos[snapshot.combo]
local _, ranges = model.Ranges(snapshot, 4, combo)
local newScore = model.Score(item.actual, 0, combo.classID, 0)
local below
for score, code in pairs(ranges) do if score < newScore and (not below or score > below) then below, data.gear[4] = score, code end end
row.snapshot = data
local beforeSuffix = gear.Compare(item, row)
fields[1], fields[2] = 0, 0
local other = assert(gear.Read("item:1488:0:0:0:0:0:12719", false))
local afterSuffix = gear.Compare(other, row)
assert(beforeSuffix.score > afterSuffix.score and beforeSuffix.state ~= afterSuffix.state)
row.classID, row.online = 1, true
row.detail = { gear = { live = true, at = 1000, value = { [4] = other.link } } }
local exact = gear.Compare(item, row)
assert(exact.state == "clear" and exact.interval.min == exact.interval.max and exact.exactAt == 1000)
row.detail.gear.value[4] = "?"
assert(gear.Compare(item, row).reason == "The exact slot is unknown")
row.snapshot, row.detail.gear.value[4] = nil, other.link
assert(gear.Compare(item, row).state == "clear", "A fresh authorized loadout works without a summary")
row.detail.gear.live = false
assert(not gear.Compare(item, row), "A saved detail does not stand in for a current loadout")
GetInventoryItemID = function(_, slot) return slot == 5 and 1488 or nil end
_G.GetInventoryItemLink = function() return nil end
gear.Disclose(data, manifest.latest, {})
assert(data.gear[4] == 63 and data.gear[5] == 0, "A known equipped item without a link never becomes empty")

-- Use the same exact-stat fixture with alternate slot rules.
local links = {}
for index=1,17 do links[index]=false end
row.detail.gear = {live=true,at=1000,value=links}
local function Variant(kind,slots)
    local variant = {}
    for k,v in pairs(item) do variant[k]=v end
    variant.model,variant.slots = {},slots
    for k,v in pairs(item.model) do variant.model[k]=v end
    variant.model.type=kind
    return variant
end
local ring=Variant(11,{11,12})
links[10],links[11]=other.link,false
assert(gear.Compare(ring,row).interval.max==0, "Prefer the weaker legal ring")
ring.unique=true
links[11]=other.link
assert(gear.Compare(ring,row).reason=="Unique-equip limit reached")
local two=Variant(13,{16})
two.loc,two.model.weapon,two.model.hand="2HWEAPON",1,4
local read=gear.Read
gear.Read=function(link,...)
    if link=="main" then
        local main=Variant(13,{16})
        main.model.weapon,main.model.hand,main.actual=1,1,other.actual
        return main
    end
    return read(link,...)
end
links[15],links[16]="main","?"
assert(gear.Compare(two,row).reason=="Off-hand tradeoff is unknown")
links[16]=false
local alone=gear.Compare(two,row).interval.max
links[16]=other.link
assert(gear.Compare(two,row).interval.max>alone, "Include the sacrificed off-hand")
gear.Read=read
C_Item.GetItemStats=function() error("hidden") end
local hidden,_,state=gear.Read(ref,false)
assert(not hidden and state=="Unavailable")
print("Verified weaker rings, unique limits, two-handed tradeoffs and hidden stats")
