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
local mailed, mailChanged = {}, nil
addon.CharacterMail = {
    Listen=function(fn) mailChanged=fn end,
    HasItem=function(identity, id) return mailed[identity] and mailed[identity] == id end,
}
local storageChanged
addon.CharacterStorage = { Listen=function(fn) storageChanged = fn end }
local view, options = addon.GuildLootView, {}
view.Init(options)
local attachments, recipient, open = {}, "", true
_G.GetSendMailItemLink = function(slot) return attachments[slot] end
_G.SendMailNameEditBox = {
    IsVisible=function() return open end,
    GetText=function() return recipient end,
    SetText=function(_, value) recipient = value end,
}
local message, note = "", "Hey! QuestLoom thinks you could benefit from this loot. Hope it helps!"
_G.SendMailBodyEditBox = {
    GetText=function() return message end,
    SetText=function(_, value) message = value end,
}
_G.SendMail = function() error("Only the player can send mail") end
local function Attach(ref, slot)
    attachments[slot or 1] = ref
    view.MailChanged("MAIL_SEND_INFO_UPDATE")
end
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
assert(recipient == "" and message == "", "Hovering alone never fills mail")
Attach(falcon)
assert(recipient == "Birch" and message == note and scans == 1, "Reuse the top advisory for the exact attachment")
Attach(bear, 2)
assert(recipient == "Birch" and message == note, "Extra items cannot redirect a draft")
Attach(nil, 2)
Attach(nil)
assert(recipient == "" and message == "", "Removing the attachment clears both automatic fields")
message = "For your next dungeon!"
Attach(falcon)
assert(recipient == "Birch" and message == "For your next dungeon!")
Attach(nil)
assert(message == "For your next dungeon!", "Keep existing messages on removal")
message = ""
Attach(falcon)
message = "I saved this for you."
Attach(nil)
assert(recipient == "" and message == "I saved this for you.", "Keep edits to a generated note")
message = ""
Attach(falcon)
message = ""
Attach(falcon)
assert(message == "", "Respect a cleared note on repeated updates")
Attach(nil)
_G.SendMailBodyEditBox.IsForbidden = function() return true end
Attach(falcon)
assert(recipient == "Birch" and message == "")
Attach(nil)
_G.SendMailBodyEditBox.IsForbidden = nil
Attach(falcon)
Attach(bear, 2)
Attach(old, 3)
Attach(nil)
assert(recipient == "" and message == "", "No stale suggestion when multiple attachments remain")
Attach(nil, 3)
Attach(nil, 2)
recipient = "Chosen Friend"
Attach(falcon)
Attach(nil)
assert(recipient == "Chosen Friend" and message == "", "Leave manual addresses alone")
recipient = ""
Attach(bear, 4)
Tick()
assert(recipient == "")
recipient = "Changed Mind"
Tick()
assert(recipient == "Changed Mind" and message == "", "Typing during a roster scan wins")
Attach(nil, 4)
recipient = ""
Attach(bear, 4)
Tick()
Attach(nil, 4)
Tick()
assert(recipient == "", "Do not address a removed attachment")
Attach(bear, 4)
Tick()
message = "Typed during lookup"
Tick()
assert(message == "Typed during lookup")
assert(recipient == "Ash", "A quick click without a hover checks the actual roll")
recipient = ""
Attach(bear, 4)
assert(recipient == "" and #timers == 0, "Do not rewrite a manually cleared field on a repeat event")
Attach(nil, 4)
assert(message == "Typed during lookup")
message = ""
Attach(bear)
view.MailChanged("MAIL_CLOSED")
Tick()
Tick()
assert(recipient == "")
Attach(nil)
options.guildMailAutofill = false
Attach(falcon)
assert(recipient == "" and message == "")
Attach(nil)
options.guildMailAutofill = nil
options.guildLootTooltips = false
Attach(falcon)
assert(recipient == "")
Attach(nil)
options.guildLootTooltips = true
open = false
Attach(falcon)
assert(recipient == "")
open = true
Attach(nil)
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
primary = { getterName="GetBagItem", getterArgs={0,4}, tooltipData=data }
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
do
    local prior = roster
    local mine, other = Scored("Mine", 2, 15), Scored("Second", 3, 5)
    mine.alt, other.alt = true, true
    roster = {other, prior[1], mine}
    view.RosterChanged()
    lines = {}
    post(GameTooltip, data)
    Tick()
    assert(lines[1] == "Best guild upgrade · Cedar", "The mail option leaves the tooltip ranking alone")
    Attach(copy.hyperlink)
    assert(recipient == "Mine", "Prefer the best eligible alt over a larger guild upgrade by default")
    Attach(nil)
    options.guildMailPreferAlts = false
    Attach(copy.hyperlink)
    assert(recipient == "Cedar", "Changing the preference uses the same cached comparison")
    Attach(nil)
    options.guildMailPreferAlts = true
    mine.snapshot.builds[1].stale, other.ambiguous = true, true
    view.RosterChanged()
    Attach(copy.hyperlink)
    Tick()
    assert(recipient == "Cedar", "Ineligible alts do not prevent a guild fallback")
    Attach(nil)
    roster, options.guildMailPreferAlts = prior, nil
end
do
    local prior = roster
    local worn, playerLevel = nil, 30
    UnitClass = function() return "Mage", "MAGE", 8 end
    UnitRace = function() return "Human", "Human", 1 end
    UnitLevel = function() return playerLevel end
    UnitFactionGroup = function() return "Alliance" end
    GetInventoryItemID = function(_, slot) assert(slot == 5) return worn end
    _G.GetInventoryItemLink = function() if worn == 6682 then return "item:6682" end end
    roster = { clear }
    local function Advice()
        view.RosterChanged()
        lines = {}
        post(GameTooltip, data)
        Tick()
        return lines[1]
    end
    assert(Advice() == "Upgrade for you · +187 score", "Prefer the character wearing an empty chest slot")
    local found, counts = gear.Candidates(robe, {clear, possible}, false, 187)
    assert(#found == 0 and counts.upgrades == 0 and counts.excluded == 2)
    Attach(copy.hyperlink)
    assert(recipient == "", "Keep a personal upgrade out of mail autofill")
    Attach(nil)
    view.RosterChanged()
    Attach(copy.hyperlink)
    Tick()
    assert(recipient == "", "Also compare the player without hovering first")
    Attach(nil)
    worn = 6682
    assert(Advice() == "Best guild upgrade · Clear", "The same robe already equipped gives the player no gain")
    worn = 900010
    assert(Advice() == "Best guild upgrade · Clear", "A missing equipped link cannot prove the slot empty")
    worn, playerLevel = nil, 25
    assert(Advice() == "Best guild upgrade · Clear", "Do not reserve a future upgrade")
    playerLevel = 30
    clear.alt = true
    roster = {clear, prior[1]}
    assert(Advice() == "Best guild upgrade · Cedar", "Equal gains still allow the guild suggestion")
    Attach(copy.hyperlink)
    assert(recipient == "Cedar", "Do not prefer an alt whose gain is below the player's")
    Attach(nil)
    clear.alt, roster = nil, prior
    GetInventoryItemID, _G.GetInventoryItemLink, UnitRace, UnitClass, UnitFactionGroup, UnitLevel = nil,nil,nil,nil,nil,nil
end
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

addon.CharacterStorage.Current = function() return {} end
for _, name in ipairs({"ProfessionKnowledge", "GuildCrafting"}) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end
options.guildLootTooltips = true
local pattern = "item:2409"
local taught, bind = nil, 0
addon.QuestieLocations = { RecipeSpell = function(id) assert(id == 2409) return taught end }
C_Item.GetItemInfo = function(ref)
    assert(ref == pattern)
    return "Pattern: Dark Leather Tunic", ref, 2, 20, 0, nil,nil,1,"",nil,0,9,1,bind
end
C_Item.GetItemStats = function() error("A pattern is not wearable gear") end
C_Spell = { GetSpellName = function(id)
    if id == 100 then return "Dark Leather Tunic" end
    if id == 101 then return "Fine Leather Gloves" end
end }
local function Crafter(name, rank, learned)
    return {name=name, level=12, snapshot={revision=1, professions={{id=6, skill=rank}}, recipes=learned}}
end
local eligible = Crafter("Fern", 75, {[101]=165})
roster = { Crafter("Known", 120, {[100]=165}), Crafter("Apprentice",74), Crafter("No rank",511),
    {name="Chef",skillRanks={[185]=200}}, {name="Taylor",rosterRanks={Leatherworking=81}},
    {name="Live",skillRanks={[165]=90},availableNow=true}, eligible, Crafter("Hint",120), Crafter("Partial",80,{[101]=165}) }
roster[8].snapshot.unverified = true
roster[9].snapshot.incomplete = true
copy.hyperlink = pattern
local function PatternHover(requirement)
    lines = {}
    local info = {id=2409,hyperlink=pattern,lines={{leftText="Requires Level 15"},{leftText=requirement}}}
    primary = { getterName="GetBagItem", getterArgs={0,4}, tooltipData=info }
    post(GameTooltip, info)
end
local requirement = "|cffff0000Requires Leatherworking (75)|r"
view.RosterChanged()
PatternHover("Requires Tailoring (75)")
assert(#timers == 0 and #lines == 0, "Do not guess a profession rank from a different requirement")
PatternHover(requirement)
Tick()
assert(#lines == 0 and #timers == 1)
Tick()
assert(lines[1] == "Guild recipe matches · Leatherworking 75+" and #lines == 2)
assert(lines[2] == "Fern · 75 · Can learn now", "Only a verified missing recipe belongs on the tooltip")
Attach(pattern)
assert(recipient == "Fern" and message == note, "Prefer a confirmed recipe match over an online unverified one")
Attach(nil)
do
    local redraws, before = 0, scans
    local function redraw() redraws = redraws + 1 end
    C_TooltipInfo = {GetItemByID = function(id)
        assert(id == 2409)
        return {lines={{leftText=requirement}}}
    end}
    assert(not view.WaypointLearners(2409, redraw))
    assert(not view.WaypointLearners(2409, redraw) and #timers == 1)
    Tick()
    assert(redraws == 0 and #timers == 1)
    Tick()
    local learners = view.WaypointLearners(2409, redraw)
    assert(redraws == 1 and scans == before and learners.guild == 1 and learners.recipe.rank == 75)
    assert(view.WaypointLearners(2409, redraw) == learners and #timers == 0)
    eligible.identity, mailed.fern = "fern", 2409
    mailChanged("guildRecipes")
    assert(redraws == 2 and not view.WaypointLearners(2409, redraw))
    Tick()
    Tick()
    local remaining = view.WaypointLearners(2409, redraw)
    assert(remaining.guild == 0, "Do not count mailed copies or uncertain learners")
    PatternHover(requirement)
    Tick()
    Tick()
    assert(#lines == 0, "A sent recipe clears its tooltip recommendation")
    Attach(pattern)
    Tick()
    Tick()
    assert(recipient == "", "Do not autofill the same recipe recipient twice")
    Attach(nil)
    mailed.fern = nil
    mailChanged("attachments")
    PatternHover(requirement)
    Tick()
    Tick()
end
PatternHover(requirement)
assert(#lines == 2 and #timers == 0)
copy.isBound = true
PatternHover(requirement)
assert(#lines == 0 and #timers == 0)
copy.isBound, bind = false, 1
view.RosterChanged()
assert(not view.WaypointLearners(2409, function() end))
Tick()
assert(view.WaypointLearners(2409, function() end).guild == 0 and #timers == 0, "No guild suggestions for a bound recipe")
PatternHover(requirement)
assert(#lines == 0 and #timers == 0)
bind, taught = 0, 999
eligible.snapshot.recipes[999] = 165
roster = {eligible}
PatternHover(requirement)
Tick()
assert(#lines == 0, "Honor exact spell knowledge even when its name is unavailable")
roster = {}
for i=1,7 do roster[i]=Crafter("Crafter "..i, 100+i, {[101]=165}) end
roster[8]=Crafter("Unscanned", 150)
roster[8].alt, roster[1].alt, roster[1].identity = true, true, "own"
view.RosterChanged()
PatternHover(requirement)
copy.hyperlink = falcon
Tick()
assert(#lines == 0, "Discard recipe matches when the bag slot changes")
copy.hyperlink = pattern
PatternHover(requirement)
assert(#lines == 7 and lines[7]:find("+2 more",1,true), "Count only ready learners beyond the first five")
Attach(pattern)
assert(recipient == "Crafter 1", "An eligible alt below the five visible recipe matches wins mail")
Attach(nil)
options.guildMailPreferAlts = false
Attach(pattern)
assert(recipient == "Crafter 7", "Use normal learner ranking when the preference is off")
Attach(nil)
options.guildMailPreferAlts = nil
mailed.own = 2409
mailChanged("attachments")
Attach(pattern)
Tick()
assert(recipient == "Crafter 7", "Skip an alt who has already been mailed the recipe")
Attach(nil)
roster = {roster[8]}
view.RosterChanged()
PatternHover(requirement)
Tick()
assert(#lines == 0, "Rank alone cannot establish eligibility")
Attach(pattern)
assert(recipient == "", "Ask first is not advice to mail a recipe")
Attach(nil)
options.guildLootTooltips = false
PatternHover(requirement)
assert(#lines == 0 and #timers == 0)
print("Verified guild recipe matches, skill gating, knowledge, incomplete scans, binding, caching and hover changes")
do
    local function refresh() end
    view.RosterChanged()
    view.WaypointLearners(2409, refresh)
    roster = {eligible, Crafter("My alt", 100, {[101]=165}), Crafter("New tailor", 76, {[101]=165})}
    for i=4,10 do roster[i] = Crafter("Tailor "..i, 80, {[101]=165}) end
    roster[11] = roster[4]
    roster[10].partyAccount = "local"
    roster[2].alt = true
    view.RosterChanged()
    Tick()
    assert(not view.WaypointLearners(2409, refresh))
    Tick()
    local learners = view.WaypointLearners(2409, refresh)
    assert(not learners)
    Tick()
    assert(view.WaypointLearners(2409, refresh).guild == 7, "Include all verified guildmates once, excluding local characters")
    local stock = {id=2409}
    primary = {getterName="GetMerchantItem", getterArgs={2}, tooltipData=stock}
    lines = {}
    post(GameTooltip, stock)
    assert(#lines == 0, "Disabled guild loot tooltips also hide cached merchant suggestions")
    options.guildLootTooltips = true
    post(GameTooltip, stock)
    assert(#timers == 0 and #lines == 7 and lines[7]:find("+2 more",1,true))
    assert(not table.concat(lines):find("My alt") and not table.concat(lines):find("Tailor 10"))
end
print("Verified vendor waypoint guild suggestions, uncapped learner counts and roster invalidation")

do
    local cookbook = "item:99002"
    local minimum, additional = 0, nil
    C_Item.GetItemInfo = function(ref)
        assert(ref == cookbook)
        return "Recipe: Smoked Bear Meat", ref, 1, 10, minimum, nil,nil,1,"",nil,62,9,5,0
    end
    addon.QuestieLocations.RecipeSpell = function(id) assert(id == 99002) return 811 end
    local function Tooltip()
        return {id=99002, hyperlink=cookbook, lines={{leftText="Requires Cooking (40)"},
            {leftText="Already known"}, {leftText=additional}}}
    end
    C_TooltipInfo.GetItemByID = Tooltip
    local function Cook(name, skill, learned)
        return {name=name, level=10, snapshot={revision=1, professions={{id=11,skill=skill}}, recipes={[learned]=185}}}
    end
    local cook = Cook("Baker",40,812)
    roster = {Cook("Knows",75,811), Cook("Novice",39,812), cook, Cook("Old skill",125,812)}
    roster[4].live, roster[4].skillRanks = true, {[185]=30}
    local function HoverCookbook()
        view.RosterChanged()
        lines = {}
        local info = Tooltip()
        primary = {getterName="GetHyperlink",tooltipData=info}
        post(GameTooltip,info)
        Tick()
    end
    options.guildLootTooltips = true
    HoverCookbook()
    assert(#lines == 2 and lines[2] == "Baker · 40 · Can learn now", "Known to the sender is independent of guild eligibility")
    do
        C_Item.GetItemInfoInstant = function(id)
            assert(id == 99002)
            return id, nil, nil, nil, nil, 9
        end
        _G.GetMerchantItemID = function(index) assert(index == 2) return 99002 end
        local function VendorHover(id)
            lines = {}
            local stock = Tooltip()
            stock.id, stock.hyperlink = id, nil
            primary = {getterName="GetMerchantItem", getterArgs={2}, tooltipData=stock}
            post(GameTooltip, stock)
        end
        local other, alt = Cook("Chef",60,812), Cook("Local",100,812)
        alt.alt, cook.availableNow = true, true
        roster[5], roster[6], roster[7] = other, alt, other
        view.RosterChanged()
        VendorHover(99002)
        local redraws = 0
        assert(not view.WaypointLearners(99002, function() redraws = redraws + 1 end) and #timers == 1)
        Tick()
        assert(redraws == 1 and #lines == 3 and lines[1] == "Guild recipe matches · Cooking 40+")
        assert(lines[2] == "Baker · 40 · Can learn now" and lines[3] == "Chef · 60 · Can learn now")
        VendorHover(nil)
        assert(#lines == 3 and #timers == 0, "Stock index alone reuses the same verified guildmates")
        view.RosterChanged()
        VendorHover(99002)
        primary = {getterName="GetMerchantItem", tooltipData={id=123}}
        Tick()
        assert(#lines == 0, "A delayed roster scan cannot write names to the next merchant item")
        roster[5], roster[6], roster[7], cook.availableNow = nil, nil, nil, nil
        C_Item.GetItemInfoInstant, _G.GetMerchantItemID = nil, nil
    end
    minimum = 11
    HoverCookbook()
    assert(#lines == 0, "The character must meet the recipe item's actual level requirement")
    minimum, additional = 10, "Requires Artisan Specialization"
    HoverCookbook()
    assert(#lines == 0, "Unverified additional requirements prevent a ready recommendation")
    Attach(cookbook)
    Tick()
    assert(recipient == "", "A cold mail lookup also checks additional requirements")
    Attach(nil)
    additional = nil
    Attach(cookbook)
    Tick()
    assert(recipient == "Baker", "A character at both minimums can learn the recipe")
    Attach(nil)
    cook.snapshot.recipes[811] = 185
    HoverCookbook()
    assert(#lines == 0, "A new shared scan removes the learner")
end

assert(loadfile("QuestGold.lua"))("QuestLoom", addon)
options.guildLootTooltips = true
copy.hyperlink, copy.isBound = falcon, false
C_Item.GetItemInfo = function(ref)
    return "Spiked Club of the Wolf", ref, 2, 13, 8, nil,nil,1,"INVTYPE_2HWEAPON",nil,610,2,5,2
end
C_Item.GetItemStats = function() return {} end
local house, rolled = "Horde", "15011:123"
local prices = {[rolled]=1500, [15011]=625, [10940]=100, [10938]=1000}
_G.AuctionDB = {
    PlayerHouse = function() return house end,
    SuffixKey = function(_, link) assert(link == falcon) return rolled end,
    LastPrice = function(_, key, faction)
        assert(faction == house)
        if prices[key] then return { now - (key == 10940 and 345600 or 60), prices[key] } end
    end,
}
roster = {
    {name="Offline", snapshot={revision=1, professions={{id=3, skill=200}}}},
    {name="Apprentice", availableNow=true, live=true, skillRanks={[333]=1}},
    {name="Other", rosterRanks={Enchanting=125}},
    {name="My alt", alt=true, rosterRanks={Enchanting=300}},
    {name="Unverified", snapshot={unverified=true}, skillRanks={[333]=300}},
    {name="Unknown", skillRanks={[333]=511}},
    {name="Ambiguous", ambiguous=true, skillRanks={[333]=300}},
    {name="Me", current=true, skillRanks={[333]=300}},
    {name="Other", rosterRanks={Enchanting=250}},
}
view.RosterChanged()
Hover()
Tick()
assert(lines[1] == "Best · Sell at AH 14s 25c vs Disenchant ~11s 69c", table.concat(lines, " / "))
assert(lines[2]:find("4 d ago") and not lines[3], "Use the oldest quote and the exact roll")
Attach(falcon)
assert(recipient == "", "Sale advice does not pick an enchanter")
Attach(nil)
prices[10938] = 1500
Hover()
assert(lines[1] == "Best · Disenchant ~17s 39c vs Sell at AH 14s 25c" and #timers == 0)
assert(lines[3] == "Guild enchanters · Apprentice (online), Other, Offline", "Prioritize online guildmates and skip duplicates")
Attach(falcon)
assert(recipient == "My alt", "Prefer an eligible alt when disenchanting is the fallback")
Attach(nil)
options.guildMailPreferAlts = false
Attach(falcon)
assert(recipient == "Apprentice", "Address the top enchanter without the online label")
Attach(nil)
options.guildMailPreferAlts = nil
_G.ITEM_DISENCHANT_NOT_DISENCHANTABLE = "Cannot disenchant"
C_TooltipInfo.GetSendMailItem = function() return {lines={{leftText="Cannot disenchant"}}} end
Attach(falcon)
assert(recipient == "", "Respect disenchant restrictions on the actual attachment")
Attach(nil)
C_TooltipInfo.GetSendMailItem = nil
_G.ITEM_DISENCHANT_NOT_DISENCHANTABLE = nil
prices[rolled], prices[10938] = nil, 100
Hover()
assert(lines[1] == "Best · Vendor 6s 10c vs Disenchant ~1s 43c" and lines[2]:find("Any suffix") and not lines[3])
prices[10938] = nil
Hover()
assert(#lines == 1 and lines[1]:find("Missing material"), "Missing prices cannot count as free materials")
prices[15011], prices[10938] = nil, 1500
Hover()
assert(#lines == 1 and lines[1]:find("Missing item"))
prices[rolled] = 1500
copy.isBound = true
Hover()
assert(#lines == 0)
copy.isBound = false
local linked = { hyperlink=falcon, isBound=false }
primary = { getterName="GetHyperlink", tooltipData=linked }
post(GameTooltip, linked)
Tick()
assert(#lines == 0, "Do not reuse bag recommendations for unrelated links")
roster = {}
view.RosterChanged()
Hover()
Tick()
assert(lines[3] == "Guild enchanters · None known")
local item = assert(gear.Read(falcon, false))
item.classID, item.loc, item.required = 4, "CHEST", 15
prices[10939], prices[10978] = 500, 1000
local value = addon.GuildCrafting.DisenchantValue
assert(value(item).materials == 368, "Uncommon armor favors dust")
house, item.quality = "Neutral", 3
assert(value(item).materials == 850 and value(item).auction == 1275)
item.quality, item.required, prices[20725] = 4, 56, 2000
assert(value(item).materials == 2550)
item.quality, item.required, prices[10978] = 3, 15, 1500
assert(value(item).disenchant == false, "Prefer a sale on ties")
item.quality = 1
assert(not value(item))
_G.AuctionDB = nil
Hover()
assert(#lines == 0)
print("Verified disenchant estimates, exact roll, fees, missing prices and eligible guild enchanters")

do
    local catalog = addon.GuildManifest.latest
    local bowl = {learned=true,crafting={materials={{items={6291}},{items={3371}}}}}
    local current = {faction="Horde",professions={
        [185]={rank=121,cap=150,recipes={[7751]={learned=true,skillUpRank=121,canSkillUp=false}}},
        [356]={rank=123,cap=150,recipes={[1229745]=bowl}},
    }}
    local novice = {name="Novice Cook",realm="Realm",faction="Horde",
        professions={[185]={rank=1,cap=75,recipes={[7751]={learned=false}}}}}
    local alt = {name="Cook",realm="Realm",faction="Horde",professions={[185]={rank=18,cap=75,recipes={[7751]={learned=true}}}}}
    addon.CharacterStorage.Current = function() return current end
    addon.CharacterStorage.Characters = function() return {{key="alt",record=alt},{key="novice",record=novice}} end
    addon.CharacterStorage.SameRealm = function(key) return key=="alt" or key=="novice" end
    addon.CharacterStorage.CharacterName = function(record) return record.name end
    local sharedNeeds = {needs="2"..string.rep("0",9).."3"..string.rep("0",catalog.supplyCount-11), materials={[6291]=185}}
    local function Guildie(name,age)
        return {name=name,snapshot={times={supplies=now-age},supplies=sharedNeeds}}
    end
    local stale, hint, own = Guildie("Stale",86400),Guildie("Hint",12),Guildie("Own",60)
    hint.snapshot.unverified, own.alt = true,true
    roster = { stale, hint, own, Guildie("Friend",30) }
    view.RosterChanged()
    local function Supply(id)
        lines = {}
        copy.hyperlink = "item:"..id
        local info = { id=id, hyperlink=copy.hyperlink }
        primary = { getterName="GetBagItem", getterArgs={0,4}, tooltipData=info }
        post(GameTooltip,info)
        return table.concat(lines,"/")
    end
    Attach("item:1251")
    assert(recipient=="Friend", "Use a verified guild supply match even without a prior hover")
    Attach(nil)
    assert(Supply(1251):find("Friend") and #lines==2 and lines[2]:find("Cannot craft"))
    assert(Supply(2581)=="")
    assert(Supply(118):find("Cannot craft more"))
    copy.isBound=true
    assert(Supply(1251)=="")
    copy.isBound=false
    assert(Supply(6291):find("Your alt · Cook") and lines[2]:find("Cooking"))
    assert(lines[3]=="Potential · Novice Cook" and lines[4]=="Needs recipe · Brilliant Smallfish")
    Attach("item:6291")
    assert(recipient=="Cook", "Prefer an alt who already knows a skill-up recipe")
    Attach(nil)
    current = {faction="Horde",professions=current.professions}
    alt.faction="Alliance"
    assert(Supply(6291):find("Novice Cook") and lines[4]:find("Cooking"))
    Attach("item:6291")
    assert(recipient=="Friend", "A potential recipient cannot displace a confirmed guild cook")
    Attach(nil)
    local scope = addon.GuildFinder.GuildScope
    addon.GuildFinder.GuildScope = function() end
    Attach("item:6291")
    assert(recipient=="", "A missing recipe alone cannot address mail")
    Attach(nil)
    addon.GuildFinder.GuildScope = scope
    novice.professions[185].rank,novice.professions[185].cap=85,150
    current = {faction="Horde",professions=current.professions}
    assert(Supply(6291):find("Guildmate · Friend") and lines[2]:find("Cooking"))
    -- A character without Alchemy can still send Stranglekelp. Check the
    -- actual attachment before any hover, then reuse the same recipe index.
    do
        local info, characters, reads = C_Item.GetItemInfo, addon.CharacterStorage.Characters, 0
        C_Item.GetItemInfo = function(ref)
            if ref == "item:3820" or ref == "item:900001" then
                local trade = ref == "item:3820"
                return "Reagent", ref, 1, 1, 1, nil,nil,20,"",nil,100,trade and 7 or 0,9,0,nil,nil,not trade
            end
            return info(ref)
        end
        addon.CharacterStorage.Characters = function() reads = reads + 1 return characters() end
        local recipe = {learned=true,canSkillUp=true,skillUpRank=100,
            crafting={materials={{items={3820},quantity=1},{items={900001},quantity=2}}}}
        alt.faction = "Horde"
        alt.professions[171] = {rank=100,cap=150,recipes={[900002]=recipe}}
        sharedNeeds.materials[3820], sharedNeeds.materials[900001] = 171,171
        local request = {name="Requester",snapshot={times={materials=now-60},
            blocks={E={priority=2,requests={{item=3820,quantity=5}}}}}}
        roster[#roster+1] = request
        view.RosterChanged()
        storageChanged("professions")
        Attach("item:3820")
        assert(recipient=="Cook", "A learned alt recipe takes priority even over a guild request")
        Attach(nil)
        assert(Supply(3820):find("Your alt · Cook") and lines[2]:find("Alchemy") and #lines==2)
        assert(Supply(900001):find("Your alt · Cook") and reads==1, "Reagents reuse the alt index")
        options.guildMailPreferAlts=false
        Attach("item:3820")
        assert(recipient=="Requester", "Respect the existing mail preference")
        Attach(nil)
        options.guildMailPreferAlts=true
        alt.professions[171].cap=100
        storageChanged("professions")
        assert(Supply(3820):find("Requester · Requested ×5"))
        Attach("item:3820")
        assert(recipient=="Requester")
        Attach(nil)
        assert(Supply(900001):find("Guildmate · Friend"), "Check flagged ingredients outside trade goods")
        local beforeExpiry = now
        now=beforeExpiry+86350
        assert(Supply(3820):find("Guildmate · Friend") and lines[2]:find("Alchemy"),
            "An expired request gives way to a recent guild skill-up")
        Attach("item:3820")
        assert(recipient=="Friend")
        Attach(nil)
        now=now+20
        assert(Supply(3820)=="Mail · No confirmed recipient", "Stale, unverified and own guild reports never qualify")
        Attach("item:3820")
        assert(recipient=="")
        Attach(nil)
        -- A scanned alchemist on a client that did not return a reagent
        -- list or recipe color can still be matched by the learned spell.
        local alchemy = alt.professions[171]
        alchemy.cap, alchemy.recipes = 150, {[7179]={learned=true}}
        storageChanged("professions")
        assert(Supply(3820):find("Your alt · Cook") and lines[2]:find("Alchemy"))
        Attach("item:3820")
        assert(recipient=="Cook")
        Attach(nil)
        alchemy.recipes[7179].learned=false
        storageChanged("professions")
        assert(Supply(3820):find("Potential · Cook") and lines[2]:find("Draught of Water Breathing"))
        Attach("item:3820")
        assert(recipient=="", "A potential Alchemy match never addresses mail")
        Attach(nil)
        alchemy.recipes = {}
        storageChanged("professions")
        assert(Supply(3820)=="Open Alchemy on Cook to check", "Identify a missing scan without assuming a recipe")
        Attach("item:3820")
        assert(recipient=="")
        Attach(nil)
        alchemy.rank, alchemy.cap = 250,300
        storageChanged("professions")
        assert(loadfile("Gathering.lua"))("QuestLoom", addon)
        C_Item.GetItemInfo = function() return nil end
        GameTooltip.GetOwner = function() return {GetBagID=function() return 0 end, GetID=function() return 4 end} end
        local bagData = {id=3820, hyperlink="item:3820"}
        primary = {getterName="GetHyperlink", tooltipData=bagData}
        lines = {}
        post(GameTooltip,bagData)
        assert(lines[1]=="Mail · No confirmed recipient", "A bag link identifies an herb without cached item data")
        lines, copy.isBound = {}, true
        post(GameTooltip,bagData)
        assert(#lines==0, "Bound copies must stay silent")
        copy.isBound, copy.hyperlink = false, "item:900001"
        post(GameTooltip,bagData)
        assert(#lines==0, "The bag button no longer holds the hovered item")
        GameTooltip.GetOwner = nil
        now=beforeExpiry
        current.professions[171] = {rank=100,cap=150,recipes={[900002]=recipe}}
        storageChanged("professions")
        assert(Supply(3820)=="Keep · Can level Alchemy", "Explain why the sender should keep it")
        recipe.skillUpRank=99
        storageChanged("professions")
        assert(Supply(3820)=="Keep · Check your recipe difficulty")
        Attach("item:3820")
        assert(recipient=="", "An outdated sender difficulty does not justify a donation")
        Attach(nil)
        current.professions[171], alt.professions[171] = nil,nil
        sharedNeeds.materials[3820], sharedNeeds.materials[900001] = nil,nil
        table.remove(roster)
        addon.CharacterStorage.Characters, C_Item.GetItemInfo = characters, info
        view.RosterChanged()
        storageChanged("professions")
    end
    do
        local characters, info, oldRoster = addon.CharacterStorage.Characters, C_Item.GetItemInfo, roster
        local mage = {name="Orc Mage", faction="Horde", realm="Realm", guildScan={combo=12, sections={basic={{raw="12,33"}}}},
            bags={containers={{items={{id=17056,count=2}}}}}}
        local priest = {name="Priest", faction="Horde", realm="Realm", classID=5, progressHistory={xp={{level=17}}}}
        addon.CharacterStorage.Characters = function()
            return {{key="novice",record=priest},{key="alt",record=mage}}
        end
        roster = {{name="Left",classID=8,level=60,fromRoster=true,left=true},
            {name="Too young",classID=8,level=11,fromRoster=true},
            {name="Guild Priest",classID=5,level=34,fromRoster=true}}
        view.RosterChanged()
        storageChanged("professions")
        C_Item.GetItemInfo = function() return nil end
        Attach("item:17056")
        assert(recipient=="Orc Mage" and message==note, "A class reagent uses the saved alt profile without cached item data or a prior hover")
        Attach(nil)
        assert(Supply(17056):find("Orc Mage · Class spell · Slow Fall · 2 in stock") and #lines==2)
        assert(Supply(17031):find("Teleport") and Supply(17032)=="Mail · No confirmed recipient")
        mailed.alt=17056
        assert(Supply(17056):find("Guild Priest · Class spell · Levitate") and #lines==2)
        mailed.alt=nil
        options.guildMailPreferAlts=false
        Attach("item:17056")
        assert(recipient=="Guild Priest")
        Attach(nil)
        options.guildMailPreferAlts=true
        priest.progressHistory.xp[1].level=34
        priest.bags={containers={{items={}}}}
        storageChanged("professions")
        assert(Supply(17056):find("Priest") and lines[2]:find("Levitate") and lines[3]:find("Slow Fall"))
        copy.isBound=true
        assert(Supply(17056)=="")
        copy.isBound=false
        roster[#roster+1] = {name="Crafter",snapshot={times={materials=now},
            blocks={E={priority=1,requests={{item=900004,quantity=3}}}}}}
        view.RosterChanged()
        assert(Supply(900004):find("Crafter · Requested ×3"), "A request identifies an uncached material")
        C_Item.GetItemInfo = function() return "Misc",nil,1,nil,nil,nil,nil,20,"",nil,7,15,1 end
        assert(Supply(900003)=="Mail · No confirmed recipient", "Miscellaneous reagents count without the crafting flag")
        roster, addon.CharacterStorage.Characters, C_Item.GetItemInfo = oldRoster, characters, info
        view.RosterChanged()
        storageChanged("professions")
    end
    -- Local inventory is useful even if the alt has not logged in recently
    -- or the current character is outside a guild.
    local function Medic(name, age, stock)
        return {name=name, faction="Horde", realm="Realm",
            bags={at=now-age,containers={{items=stock}}},
            progressHistory={xp={{level=7}}}, guildScan={combo=1},
            professions={[129]={rank=1,scannedAt=now-age,recipes={
                [3275]={learned=true,crafting={outputID=1251,materials={{items={2589},quantity=1}}}}
            }}}}
    end
    local stocked = Medic("Medic",3600,{{id=1251,count=1}})
    local empty = Medic("Rookie Medic",5*86400,{{id=2589,count=2}})
    local better = Medic("Better",10,{})
    better.bank = {containers={{items={{id=2581,count=1}}}}}
    local enemy = Medic("Enemy",10,{})
    enemy.faction="Alliance"
    local reads = 0
    addon.CharacterStorage.Characters = function()
        reads=reads+1
        return {{key="alt",record=stocked},{key="novice",record=empty},{key="alt",record=better},
            {key="alt",record=enemy},{key="elsewhere",record=empty},{key="alt",record=empty,current=true}}
    end
    current = {faction="Horde",professions=current.professions}
    local bandage = "|cffffffff|Hitem:1251::::::::19:::::::::|h[Linen Bandage]|h|r"
    Attach(bandage)
    assert(recipient=="Rookie Medic", "An empty alt comes before a guildmate or a top-up")
    Attach("item:118",2)
    assert(recipient=="Rookie Medic")
    Attach(nil,2)
    Attach(nil)
    assert(recipient=="")
    options.guildMailPreferAlts=false
    Attach(bandage)
    assert(recipient=="Friend")
    Attach(nil)
    options.guildMailPreferAlts=true
    mailed.novice=1251
    Attach(bandage)
    assert(recipient=="Medic" and not Supply(1251):find("Rookie"), "Skip alts with a stack in the mail")
    Attach(nil)
    mailed.novice=nil
    assert(Supply(1251):find("Friend") and #lines==5)
    assert(lines[2]:find("Rookie") and lines[2]:find("5 d ago") and lines[3]:find("Medic · Cannot craft more"))
    addon.GuildFinder.GuildScope = function() end
    assert(Supply(1251):find("Rookie") and #lines==3)
    assert(Supply(2581)=="" and Supply(118):find("Rookie") and Supply(2455)=="")
    Attach(bandage)
    assert(recipient=="Rookie Medic", "Local alt autofill also works outside a guild")
    recipient="Chosen Friend"
    Attach(nil)
    assert(recipient=="Chosen Friend")
    recipient=""
    Attach("item:118")
    assert(recipient=="Better", "Use the potion's own matches")
    Attach(nil)
    Attach("item:2581")
    assert(recipient=="", "Skip bandages above the recipients' rank")
    Attach(nil)
    options.guildMailAutofill=false
    Attach(bandage)
    assert(recipient=="" and Supply(1251):find("Rookie"))
    Attach(nil)
    assert(reads==1, "Changing hovered supply must not rescan alt bags")
    options.guildLootTooltips=false
    assert(Supply(6291)=="" and Supply(1251)=="")
end
