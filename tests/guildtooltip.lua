local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildParties", "GuildFlags", "GuildManifest", "GuildGearCatalog",
    "GuildGearCardinality", "GuildGearModel", "GuildGear", "GuildProfile", "GuildWorkspace",
    "GuildPresentation", "GuildLootView" }) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end

local now, timers, lines, scans = 1800000000, {}, {}, 0
GetServerTime = function() return now end
C_Timer = { After = function(_, callback) timers[#timers+1] = callback end }
local function Tick()
    local pending = timers
    timers = {}
    for _, callback in ipairs(pending) do callback() end
end
local post, primary
Enum = { TooltipDataType = { Item = 1 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, callback) assert(kind == 1) post = callback end }
GameTooltip = {
    IsShown = function() return true end, Show = function() end,
    GetPrimaryTooltipInfo = function() return primary end,
    AddLine = function(_, line) lines[#lines+1] = line end,
}

local falcon, bear, old = "item:15011:0:0:0:0:0:1", "item:15011:0:0:0:0:0:2", "item:900010"
local copy = { hyperlink = falcon, isBound = false }
C_Container = { GetContainerItemInfo = function(bag, slot) assert(bag == 0 and slot == 4) return copy end }
C_Item = {
    GetItemInfo = function(ref)
        if ref == "item:6682" then return "Robe", ref, 3, 31, 26, nil,nil,1,"INVTYPE_CHEST",nil,0,4,1,2 end
        return "Cord", ref, 2, 15, 10, nil,nil,1,"INVTYPE_WAIST",nil,0,4,2,2
    end,
    GetItemStats = function(ref)
        if ref == falcon then return { ITEM_MOD_AGILITY_SHORT=2, ITEM_MOD_INTELLECT_SHORT=2, RESISTANCE0_NAME=39 } end
        if ref == bear then return { ITEM_MOD_STRENGTH_SHORT=2, ITEM_MOD_STAMINA_SHORT=2 } end
        if ref == old then return { ITEM_MOD_AGILITY_SHORT=1 } end
        if ref == "item:6682" then return { ITEM_MOD_INTELLECT_SHORT=11 } end
        error("Expected the exact roll")
    end,
}
local function Member(name, class, level, link)
    local combo = assert(addon.GuildManifest.Combo("Human", 1, "Alliance", class))
    local build = { revision=1, combo=combo, level=level, tree=0, gear={}, observedAt=now-120 }
    local snapshot = { active=1, builds={build}, exact={{at=build.observedAt, value={[5]=link}}} }
    return { name=name, classID=class, level=level, snapshot=snapshot }
end
local rogue = Member("Ash", 4, 19, old)
local hunter = Member("Birch", 3, 15, old)
local roster = { rogue, Member("Cloth", 8, 30, false), Member("Young", 3, 9, false),
    Member("Unknown", 3, 19, "?"), Member("Stale", 3, 19, false), Member("Hint", 3, 19, false),
    Member("Changed", 3, 19, false), Member("Spare", 3, 19, false), hunter }
roster[5].snapshot.builds[1].stale = true
roster[6].snapshot.unverified = true
roster[7].level = 20
local spare = roster[8].snapshot
spare.active, spare.builds[2] = 2, spare.builds[1]
spare.exact[2] = { at=now-120, value={[5]=falcon} }
addon.GuildFinder = { GuildScope = function() return "Fixture" end, Profiles = function() scans = scans + 1 return roster end }
local view, options = addon.GuildLootView, {}
view.Init(options)
local function Hover()
    lines = {}
    local data = { id=15011, hyperlink="item:15011" }
    primary = { getterName="GetBagItem", getterArgs={0,4}, tooltipData=data }
    post(GameTooltip, data)
end

Hover()
Tick()
assert(#lines == 0 and #timers == 1, "Finish every batch before picking the winner")
Tick()
assert(lines[1] == "Possible guild upgrade · Birch" and lines[2] == "Lv 15 Hunter · Waist · +34 score")
assert(lines[3] == "Gear scan · 2 min ago" and scans == 1)
Hover()
assert(#lines == 3 and #timers == 0, "Use cached results for the same roll")
copy.isBound = true
Hover()
assert(#lines == 0 and #timers == 0, "An identical bound copy cannot be given away")
copy.isBound, copy.hyperlink = false, bear
Hover()
Tick()
Tick()
assert(lines[1]:find("Ash") and lines[2]:find("Rogue") and scans == 1, "Different rolls favor different classes")
view.RosterChanged()
Hover()
Tick()
copy.hyperlink = falcon
Tick()
assert(#lines == 0, "Never append a delayed result for a different copy")
hunter.snapshot.exact[1].value[5] = falcon
view.RosterChanged()
Hover()
Tick()
Tick()
assert(lines[1]:find("Ash"), "Recheck gear after a shared loadout change")
rogue.snapshot.exact[1].value[5] = falcon
view.RosterChanged()
Hover()
Tick()
Tick()
assert(#lines == 0, "No recommendation for equal, private, stale, ineligible or unknown equipment")
roster = { Member("Cedar", 8, 30, false) }
roster[1].snapshot.exact = nil
roster[1].snapshot.builds[1].gear[4] = 0
view.RosterChanged()
copy.hyperlink = "item:6682"
local data = { id=6682, hyperlink=copy.hyperlink, isBound=false }
primary = { getterName="GetHyperlink", tooltipData=data }
post(GameTooltip, data)
Tick()
assert(lines[1] == "Best guild upgrade · Cedar" and lines[2]:find("187 score"), "Shared scores work without exact links")
-- A clear gain beats a larger speculative one. Compare the lower bound
-- between clear upgrades even when the competing range is much wider.
local model, gear = addon.GuildGearModel, addon.GuildGear
local ranges = model.Ranges
model.Ranges = function()
    return { { min=1, max=200 }, { min=140, max=160 }, { min=10, max=170 } }
end
local robe = assert(gear.Read(copy.hyperlink, false))
local function Scored(name, code, age)
    local row = Member(name, 8, 30, false)
    row.snapshot.exact = nil
    row.snapshot.builds[1].gear[4] = code
    row.snapshot.builds[1].observedAt = now - age
    return row
end
local possible, clear, wide = Scored("Possible", 1, 10), Scored("Clear", 2, 30), Scored("Wide", 3, 10)
local best = gear.BestUpgrade(robe, possible)
assert(best.state == "possible" and best.gain == 186)
best = gear.BestUpgrade(robe, clear, best)
assert(best.row == clear and best.gain == 27)
assert(gear.BestUpgrade(robe, wide, best) == best and gear.BestUpgrade(robe, possible, best) == best)
local recent = Scored("Recent", 2, 5)
assert(gear.BestUpgrade(robe, recent, best).row == recent)
model.Ranges = ranges

view.RosterChanged()
lines = {}
post(GameTooltip, data)
primary = nil
Tick()
assert(#lines == 0, "Discard the suggestion when the original tooltip was cleared")
options.guildLootTooltips = false
lines = {}
post(GameTooltip, data)
assert(#lines == 0 and #timers == 0)
print("Verified guild tooltip scoring, active outfits, eligibility, exact bag copies and delayed hover cancellation")
