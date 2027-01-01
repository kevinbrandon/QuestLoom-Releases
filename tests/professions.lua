local addon = {}
for _, module in ipairs({ "Router", "QuestieLocations", "TravelPlanner", "CharacterStorage", "CharacterProgress", "CharacterMail", "ProfessionKnowledge",
    "VendorRoute", "ProfessionRoutes" }) do
    assert(loadfile(module .. ".lua"))("QuestLoom", addon)
end
local recipes, storage = addon.ProfessionRoutes, addon.CharacterStorage
local now, wallet, free = 1764520000, 500, 4
local function point(id, x, y)
    return {mapID=id,x=x,y=y,continentID=1,worldX=x*1000,worldY=y*1000}
end
local player = point(10,.1,.2)
local objective, ready = point(10,.7,.2), point(10,.11,.2)
objective.kind, ready.kind = "objective", "turnIn"
function GetServerTime() return now end
function GetMoney() return wallet end
function UnitFactionGroup() return "Alliance" end
function UnitFullName() return "Player" end
_G.GetRealmName = function() return "Realm" end
function UnitGUID(unit) return unit == "player" and "current" or "Creature-0-0-0-0-40-ABC" end
function UnitName() return "Bay Cook" end
Enum = {UIMapType={Zone=3}}
C_Map = {GetMapInfo=function() return {name="The Bay",mapType=3} end}
C_Container = {GetContainerNumSlots=function(bag) return bag == 0 and 16 or 0 end,
    GetContainerNumFreeSlots=function() return free,0 end}
local ids, names = {101,102,103,104,16083,276952,276957}, {[101]="Recipe: Seaweed Stew",[102]="Recipe: Red Tea",
    [103]="Recipe: Bound Blend",[104]="Recipe: Smuggler's Salt",[16083]="Expert Fishing",
    [276952]="Plans: Azure Skyforged Chainmail",[276957]="Plans: Azure Skyforged Greaves"}
local reaction = 4
_G.C_Reputation = {GetFactionDataByID=function(id) if id == 2758 then return {reaction=reaction} end end}
local catalogReads = 0
LibQuestieDB = {
    RequireContract=function(version) return version == 4 end, flavor={name="Forever"},
    Support={Get=function() return {private={areaIdToUiMapId="return {[71]=10}"}} end},
    Item={GetAllIds=function() catalogReads=catalogReads+1 return ids end, class=function() return 9 end,
        subClass=function(id) return id == 16083 and 9 or id > 276000 and 4 or 5 end, name=function(id) return names[id] end,
        vendors=function(id) if id < 276000 then return {id == 104 and 41 or 40} end end},
    Npc={name=function(id)
        return id == 254151 and "Vayn Moongaze" or id == 40 and "Bay Cook" or "Enemy merchant"
    end,
        friendlyToFaction=function(id) return id == 254151 and "AH" or id == 40 and "A" or "H" end,
        spawns=function() return {[71]={{24,20}}} end},
}
C_Item = {
    GetItemInfoInstant=function(id) return id,nil,nil,nil,123,9,5 end,
    GetItemInfo=function(id) return names[id],nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,9,5,id == 103 and 1 or 2 end,
}
local linked, partial, skillRank, learned = true, false, 22, false
_G.C_SkillInfo = {GetNumSkillLines=function() return 1 end, GetSkillLineInfoByID=function(id)
    if id == 185 and skillRank > 0 then return {name="Cooking",rank=skillRank,maxRank=75} end
end}
_G.C_TradeSkillUI = {
    IsTradeSkillLinked=function() return linked end,
    GetBaseProfessionInfo=function() return {professionID=185,professionName="Cooking",skillLevel=skillRank,maxSkillLevel=75} end,
    GetAllRecipeIDs=function() return {501,502} end,
    GetRecipeLink=function(id) if id == 501 then return "|Henchant:501|h[Seaweed Stew]|h" end end,
    GetRecipeSchematic=function(id, recraft)
        assert(not recraft)
        if id == 502 then return {outputItemID=602,quantityMin=2,reagentSlotSchematics={
            {required=true,quantityRequired=1,reagents={{itemID=703}}}}} end
        if id == 501 then return {outputItemID=601,reagentSlotSchematics={
            {required=true,quantityRequired=2,reagents={{itemID=701}}},
            {required=false,reagentType=2,quantityRequired=1,reagents={{itemID=702}}},
        }} end
    end,
    GetRecipeRequirements=function(id) if id == 501 then return {{name="Cooking Fire",met=false}} end end,
    GetRecipeInfo=function(id)
        if id == 501 then return {name="Seaweed Stew",learned=true,canSkillUp=true} end
        if not partial then return {name="Red Tea",learned=learned} end
    end,
}
local stock, extended, canAfford, unreadable = 1, false, false, false
_G.C_MerchantFrame = {GetItemInfo=function(index)
    if index == 2 then return end
    return {name=names[102],price=120,numAvailable=stock,isPurchasable=true,stackCount=1,hasExtendedCost=extended}
end}
_G.CanAffordMerchantItem = function() return canAfford end
_G.GetMerchantNumItems = function() return unreadable and 2 or 1 end
_G.GetMerchantItemID = function(index) return index == 1 and 102 or 106 end
local handlers, callbacks = {}, {}
C_Timer = {After=function(_, callback) callbacks[#callbacks+1] = callback end}
function CreateFrame()
    local frame = {events={}}
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:SetScript(_, handler)
        for event in pairs(self.events) do handlers[event] = handler end
    end
    return frame
end
local function flush()
    local i = 1
    while i <= #callbacks do
        callbacks[i]()
        i = i + 1
        assert(i < 30, "expected scans to settle")
    end
    callbacks = {}
end
local function fire(event, ...)
    handlers[event](nil, event, ...)
    flush()
end
local function inventory(item, bound)
    return {at=now,containers={{size=16,items={{id=item,count=1,bound=bound}}}}}
end
local account = {characters={alt={name="Alt",realm="Realm",professions={
    [185]={name="Cooking",rank=15,cap=75,scannedAt=now,recipes={[501]={name="Seaweed Stew",learned=true}}},
    [197]={name="Tailoring",rank=5,cap=75},
}}}}
storage.Init(account)
addon.ProfessionKnowledge.Init()
local current = storage.Current()
assert(current.professions[185].rank == 22)
assert(current.progressHistory[185][1].value == 22 and not account.characters.alt.progressHistory)
fire("TRADE_SKILL_SHOW")
assert(not current.professions[185].scannedAt, "Ignore a linked profession window")
fire("TRADE_SKILL_CLOSE")
linked, partial = false, true
fire("TRADE_SKILL_SHOW")
assert(current.professions[185].recipes[501].learned and not current.professions[185].scannedAt)
partial = false
fire("TRADE_SKILL_LIST_UPDATE")
assert(current.professions[185].scannedAt == now and current.professions[185].recipes[502].learned == false)
assert(current.professions[185].recipes[501].link == "|Henchant:501|h[Seaweed Stew]|h")
local future = current.professions[185].recipes[502].crafting
assert(future.outputID == 602 and future.yieldMin == 2 and future.materials[1].items[1] == 703)
assert(current.professions[185].recipes[501].canSkillUp and current.professions[185].recipes[501].skillUpRank == 22)
local crafting = current.professions[185].recipes[501].crafting
assert(crafting.outputID == 601 and #crafting.materials == 1)
assert(crafting.materials[1].items[1] == 701 and crafting.materials[1].quantity == 2 and crafting.requirements[1] == "Cooking Fire")
fire("TRADE_SKILL_CLOSE")

do
    local changes = 0
    storage.Listen(function(kind) if kind == "professions" then changes = changes + 1 end end)
    crafting.materials[1].items = {}
    fire("TRADE_SKILL_SHOW")
    assert(changes == 1, "Refresh reagent recommendations when a missing item ID arrives")
    fire("TRADE_SKILL_CLOSE")
    fire("TRADE_SKILL_SHOW")
    assert(changes == 1, "Identical ingredients should reuse the index")
    fire("TRADE_SKILL_CLOSE")
end

local options, updates = {}, 0
local send, tickMail
_G.SendMail = function() end
hooksecurefunc = function(fn, hook) assert(fn == "SendMail") send = hook end
C_Timer.NewTicker = function(_, tick) tickMail = tick end
addon.CharacterMail.Init(options)
addon.VendorRoute.Init({}, options, point, function() end)
recipes.Init(account, options, point, function() return point(10,.24,.2) end, function() updates=updates+1 end)
local function plan(protect)
    local route = protect and {ready,objective} or {objective}
    recipes.Insert(route, player, protect)
    return route
end
assert(options.recipeProfessions[185] and not options.recipeProfessions[197], "Default only the player's learned skills")
assert(catalogReads == 0, "Enabling a profession should not scan vendors until needed")
assert(plan()[1] == objective)
flush()
assert(catalogReads == 1 and updates > 0)
local route = plan()
assert(route[1].kind == "recipe" and route[1].label == "Bay Cook" and #route[1].recipeItems == 2)
do
    local north = point(10,.1,.8)
    local stops = {north}
    recipes.Insert(stops, player)
    assert(#stops == 1 and stops[1] == north, "A nearby recipe seller cannot divert a distant quest leg")
    local cleanup = point(10,.24,.2)
    cleanup.kind, cleanup.vendorGiver = "vendor", "1:40"
    stops = {north, cleanup, objective}
    recipes.Insert(stops, player)
    assert(stops[1] == north and stops[2] == cleanup and cleanup.recipeItems, "Combine without promoting a detour")
    stops = {}
    recipes.Insert(stops, player)
    assert(#stops == 0, "Recipe alerts alone cannot create an itinerary")
end
do
    local menu, choices = {}, {}
    function menu:CreateButton() return self end
    function menu.CreateTitle() end
    function menu.CreateDivider() end
    function menu.CreateCheckbox() end
    function menu.CreateRadio(_, label, checked, toggle)
        choices[label] = { selected=checked, click=toggle }
    end
    addon.CharacterInventoryView = {}
    function menu.CreatePanel() end
    recipes.Describe(menu)
    local count, nearest, yards = recipes.Nearby(player)
    assert(options.recipeSkillRange == nil and choices["250 yd"].selected())
    assert(count == 2 and nearest == "Bay Cook" and yards == 140)
    choices["100 yd"].click()
    assert(recipes.Nearby(player) == 0 and recipes.Nearby(point(10, .24, .2)) == 2)
    choices["250 yd"].click()
    local before = updates
    recipes.ToggleWaypoints()
    assert(updates > before and plan()[1] == objective and recipes.Nearby(player) == 2)
    assert(options.recipeProfessions[185] and not options.recipeWaypoints)
    assert(#recipes.MinimapSites(player, true)[1].recipeItems == 2)
    local paused = recipes.MinimapSites(player, false)
    assert(#paused[1].recipeItems == 2 and recipes.MinimapSites(player, false) == paused)
    local remote = point(11, .5, .5)
    local header = recipes.MinimapSites(player, false, true)
    local world = recipes.MinimapSites(remote, false, true)
    assert(header and world and recipes.MinimapSites(player, false, true) == header)
    assert(recipes.MinimapSites(remote, false, true) == world and recipes.MinimapSites(player, false) == paused)
    recipes.ToggleWaypoints()
    assert(plan()[1].kind == "recipe")
    local loaded, requests = false, 0
    C_TooltipInfo = { GetItemByID = function(id)
        if id == 102 and loaded then
            return {lines={{leftText="Requires Level 15"}, {leftText="Requires Cooking (27)"}}}
        end
        if id == 103 then return {lines={{leftText="Requires Alchemy (5)"}}} end
    end }
    C_Item.RequestLoadItemDataByID = function() requests = requests + 1 end
    recipes.SetRange(5)
    assert(plan()[1] == objective and recipes.Nearby(player) == 0 and requests == 2)
    loaded = true
    fire("ITEM_DATA_LOAD_RESULT", 102, true)
    local items = plan()[1].recipeItems
    assert(#items == 1 and items[1].id == 102 and requests == 2, "Include exact skill threshold after async lookup")
    recipes.SetRange(0)
    assert(plan()[1] == objective and options.recipeSkillRange == 0)
    current.professions[185].rank = 27
    assert(plan()[1].recipeItems[1].id == 102)
    current.professions[185].rank = 22
    options.recipeCharacters.alt = true
    recipes.SetRange(10)
    assert(#plan()[1].recipeItems[1].recipients == 1, "Compare each recipient's own rank")
    recipes.SetRange(15)
    local offer = plan()[1].recipeItems[1]
    assert(#offer.recipients == 2)
    local requirement = {skill=185, required=0, rank=20}
    assert(recipes.ReadyCount(offer, requirement) == 1, "Only the current character has enough rank")
    requirement.rank = 15
    assert(recipes.ReadyCount(offer, requirement) == 2)
    requirement.required = 15
    account.characters.alt.progressHistory = {xp={{level=16}}}
    assert(recipes.ReadyCount(offer, requirement) == 1, "Unknown levels do not meet a level requirement")
    requirement.restricted = true
    assert(recipes.ReadyCount(offer, requirement) == 0)
    options.recipeCharacters.alt = nil
    recipes.SetRange(nil)
    assert(#plan()[1].recipeItems == 2 and options.recipeSkillRange == nil)
    recipes.Insert({}, nil)
    assert(recipes.Nearby(player) == 0, "Clear old alerts when routing is unavailable")
    C_TooltipInfo, C_Item.RequestLoadItemDataByID = nil, nil
end
current.professions[164] = {name="Blacksmithing",rank=72,cap=150,scannedAt=now}
options.recipeProfessions[185], options.recipeProfessions[164] = false, true
assert(plan()[1] == objective, "Do not suggest Nightclaw plans below Friendly")
reaction = 5
fire("UPDATE_FACTION")
local urgent = point(10,.85,.2)
urgent.kind, urgent.turnInCount = "turnIn", 1
route = {urgent, objective}
recipes.Insert(route, player, true)
assert(route[1].label == "Vayn Moongaze" and route[2] == urgent, "Visit the nearby seller before a distant urgent turn-in")
assert(#route[1].recipeItems == 1 and route[1].recipeItems[1].name == names[276957])
local home = point(10, urgent.x, urgent.y)
home.name = "Town inn"
local travel = addon.TravelPlanner.Plan(player, route, addon.TravelPlanner.BuildContext(), home)
assert(travel.kind == "hearth" and travel.index == 2, "Save the Hearthstone leg until after buying")
route = {urgent}
recipes.Insert(route, player, false, function() return home end, addon.TravelPlanner.BuildContext())
assert(#route == 1 and route[1] == urgent, "Skip a seller on the walking path when already planning to hearth")
urgent.manualNext = true
route = {urgent, objective}
recipes.Insert(route, player, true)
assert(route[1] == urgent, "Keep a player-chosen waypoint ahead of a nearby recipe stop")
reaction = 6
fire("UPDATE_FACTION")
assert(#plan()[1].recipeItems == 2, "Honored unlocks the additional plans")
options.recipeProfessions[185], options.recipeProfessions[164] = true, false
current.professions[356] = {name="Fishing",rank=140,cap=150}
options.recipeProfessions[185], options.recipeProfessions[356] = false, true
assert(plan()[1].recipeItems[1].name == names[16083], "Expert books use the recipient's skill cap")
current.professions[356].cap = 225
assert(plan()[1] == objective, "Skip an already unlocked skill tier")
options.recipeProfessions[185], options.recipeProfessions[356] = true, false
assert(plan(true)[1] == ready and plan(true)[2].kind == "recipe")
assert(plan()[1].recipeItems[1].recipients[1] == "Player")
current.bank = inventory(102, false)
assert(#plan()[1].recipeItems == 1, "Do not buy a copy already in your bank")
options.recipeCharacters.alt = true
current.bank = nil
current.professions[185].recipes[999] = {name="Red Tea", learned=true}
assert(#plan()[1].recipeItems == 2, "Keep the selected alt on the shopping list")
for _, pins in ipairs({recipes.MinimapSites(player,true), recipes.MinimapSites(player,false),
    recipes.MinimapSites(player,false,true)}) do
    assert(#pins == 1 and #pins[1].recipeItems == 1 and pins[1].recipeItems[1].id == 103)
end
current.professions[185].recipes[999] = nil
current.bank = inventory(102, false)
options.recipeCharacters.current = false
assert(plan()[1] == objective, "An owned transferable copy can supply the alt, and a bind-on-pickup one cannot")
current.bank = nil
route = plan()
assert(#route[1].recipeItems == 1 and route[1].recipeItems[1].recipients[1] == "Alt")
assert(#recipes.MinimapSites(player,true)==0 and #recipes.MinimapSites(player,false)==0
    and #recipes.MinimapSites(player,false,true)==0, "Hide alt-only sellers on both maps")
account.characters.alt.bank = inventory(102, false)
assert(plan()[1] == objective, "Use the selected alt's own bank to prevent duplicate purchases")
account.characters.alt.bank = nil
do
    local before = updates
    _G.GetSendMailItem = function(i) if i == 1 then return names[102],102,123,1,1 end end
    send("Alt")
    assert(plan()[1].kind == "recipe", "An unsent draft does not cover a purchase")
    fire("MAIL_FAILED")
    assert(plan()[1].kind == "recipe" and updates == before)
    send("Alt")
    fire("MAIL_SEND_SUCCESS")
    assert(updates > before and plan()[1] == objective and recipes.Nearby(player) == 0,
        "A mailed copy clears the last alt's vendor stop and alert")
    options.recipeCharacters.current = true
    local needs = plan()[1].recipeItems
    assert(#needs == 2)
    for _, item in ipairs(needs) do
        assert(#item.recipients == 1 and item.recipients[1] == "Player")
    end
    options.recipeCharacters.current = false
    local trainee = {rank=3,cap=75,scannedAt=now,recipes={[501]={name="Seaweed Stew",learned=true}}}
    account.characters.trainee = {name="Aardvark",realm="Realm",professions={[185]=trainee}}
    options.recipeCharacters.trainee = true
    local alt = account.characters.alt.professions[185]
    alt.rank = 30
    assert(plan()[1] == objective and recipes.Nearby(player) == 0,
        "Mail for the last ready cook clears the stop even with a selected trainee")
    options.recipeSkillRange = 25
    assert(plan()[1].recipeItems[1].recipients[1] == "Aardvark", "Honor explicit buy-ahead settings")
    options.recipeSkillRange = nil
    trainee.rank = 27
    assert(plan()[1].recipeItems[1].recipients[1] == "Aardvark", "Restore the stop on reaching the required rank")
    trainee.rank = 3
    local old = now
    now = now + 30*86400
    before = updates
    tickMail()
    assert(updates > before and plan()[1].kind == "recipe", "An expired package no longer covers the recipe")
    now, account.characters.alt.mail, _G.GetSendMailItem = old, nil, nil
    current.bags = inventory(102, false)
    assert(plan()[1] == objective, "An unbound copy covers the ready alt before an alphabetically earlier trainee")
    current.bags = nil
    account.characters.trainee, options.recipeCharacters.trainee, alt.rank = nil, nil, 15
end
recipes.Skip(route[1])
assert(plan()[1] == objective)
recipes.ResetSkip()
assert(plan()[1].kind == "recipe")

do
    local guid, name = UnitGUID, UnitName
    UnitGUID = function(unit) return unit == "npc" and "Creature-0-0-0-0-248197-ABC" or guid(unit) end
    UnitName = function() return "Gor'mak" end
    fire("MERCHANT_SHOW")
    assert(not next(account.recipeMerchants), "Opening Gor'mak should not record recipe offers")
    fire("MERCHANT_CLOSED")
    UnitGUID, UnitName = guid, name
end
stock = 0
fire("MERCHANT_SHOW")
assert(plan()[1] == objective, "Observed sold-out stock supersedes the database")
do
    local _, visit = next(account.recipeMerchants)
    local old = {}
    for k, v in pairs(visit) do old[k] = v end
    old.giver, old.name = "1:248197", "Gor'mak"
    old.recipes = {{id=102, name=names[102], skill=185, stock=1, purchasable=true, price=120}}
    account.recipeMerchants.old = old
    assert(plan()[1] == objective and recipes.Nearby(player) == 0 and #recipes.MinimapSites(player, true) == 0)
    assert(#recipes.KnownOffers("Red Tea") == 1, "Saved Gor'mak offers stay out of recipe sources")
end
stock, wallet = 1, 50
fire("MERCHANT_UPDATE")
assert(plan()[1] == objective, "Use the buyer's money for observed prices")
wallet = 500
assert(plan()[1].recipeItems[1].price == 120)
options.recipeSkillRange = 11
assert(plan()[1] == objective and recipes.Nearby(player) == 0)
assert(#recipes.MinimapSites(player, true) == 0)
options.recipeSkillRange = 12
assert(plan()[1].recipeItems[1].price == 120, "A visited vendor uses the same inclusive cutoff")
options.recipeSkillRange = nil
local offer = assert(recipes.KnownOffers("Red Tea")[1])
assert(offer.name == "Bay Cook" and offer.item == 102 and offer.price == 120 and offer.at == now)
assert(#recipes.KnownOffers("Smuggler's Salt") == 0, "Only observed offers from an eligible vendor are shown")
unreadable = true
fire("MERCHANT_UPDATE")
assert(plan()[1].recipeItems[1].price == 120, "Keep a readable recipe on a partially loaded merchant page")
unreadable = false
extended = true
fire("MERCHANT_UPDATE")
assert(plan()[1] == objective)
canAfford = true
fire("MERCHANT_UPDATE")
assert(plan()[1].recipeItems[1].extended)
free = 0
assert(plan()[1] == objective, "A full bag needs a cleanup stop before a separate purchase")
local vendor = point(10,.24,.2)
vendor.kind, vendor.label, vendor.vendorGiver = "vendor", "Bay Cook", "1:40"
route = {vendor,objective}
recipes.Insert(route, player)
assert(#route == 2 and #vendor.recipeItems == 1, "Combine buying and cleanup at the same merchant")
account.characters.alt.bank = inventory(102, false)
recipes.Insert(route, player)
assert(route[1] == vendor and not vendor.recipeItems, "Keep cleanup without stale shopping details")
account.characters.alt.bank = nil
fire("MERCHANT_CLOSED")

free, options.recipeCharacters.current, options.recipeCharacters.alt = 4, nil, false
learned = true
fire("NEW_RECIPE_LEARNED", 502)
assert(current.professions[185].recipes[502].learned and plan()[1] == objective)
skillRank = 0
fire("SKILL_LINES_CHANGED")
assert(not current.professions[185] and account.characters.alt.professions[185].rank == 15)
-- Both the tracker menu and the config tab use these checkbox callbacks.
local menu, checks, refreshes = {}, {}, 0
function menu:CreateButton() return self end
function menu.CreateTitle() end
function menu.CreateDivider() end
function menu.CreatePanel() end
function menu.CreateRadio() end
function menu.CreateCheckbox(_, _, checked, toggle, id)
    if type(id) == "number" then
        checks[id] = {checked=function() return checked(id) end, toggle=function() toggle(id) end}
    end
end
addon.CharacterInventoryView = {}
addon.SettingsPanel = {RefreshTab=function(tab) assert(tab == "Professions") refreshes = refreshes + 1 end}
recipes.Describe(menu)
checks[185].toggle()
assert(not recipes.Enabled() and not checks[185].checked(), "Disabling the final profession stops recipe routing")
local before = updates
local original = _G.C_SkillInfo.GetSkillLineInfoByID
_G.C_SkillInfo.GetSkillLineInfoByID = function(id)
    if id == 171 or id == 186 then return {rank=1,maxRank=75} end
    return original(id)
end
fire("SKILL_LINES_CHANGED")
assert(checks[171].checked() and recipes.Enabled() and refreshes == 1 and updates > before)
assert(options.recipeProfessions[186] == nil and not checks[197].checked(), "Skip Mining and alt-only Tailoring")
checks[171].toggle()
skillRank = 1
fire("CHAT_MSG_SKILL")
assert(not recipes.Enabled() and refreshes == 1, "A later skill change respects manual choices")
recipes.Init(account, options, point, function() return player end, function() end)
assert(not recipes.Enabled() and not checks[171].checked(), "Saved opt-outs survive initialization")
checks[171].toggle()
assert(checks[171].checked() and recipes.Enabled())
print("Verified own profession scans, alt opt-in, recipe ownership and binding, vendor catalog, observed stock and prices, and route priority")

-- The Forever catalog contains both versions of the same recipe and two
-- different Gishah records. Only the camp vendors should make it onto maps.
local camp = { ProfessionKnowledge = addon.ProfessionKnowledge }
assert(loadfile("QuestieLocations.lua"))("QuestLoom", camp)
local locations = camp.QuestieLocations
local faction = "Horde"
function UnitFactionGroup() return faction end
local officers = {213077,214070,214096,214098,214099,214101}
local areas = {[213077]=1519,[214070]=1637,[214096]=1638,[214098]=1497,[214099]=1537,[214101]=1657,
    [256384]=17,[248196]=17,[248197]=17,[256729]=44}
local alliance = {[213077]=true,[214099]=true,[214101]=true,[256729]=true}
local db = LibQuestieDB
db.Support.Get = function() return {private={areaIdToUiMapId=
    "return {[1497]=1458,[1637]=1454,[1638]=1456,[1519]=1453,[1537]=1455,[1657]=1457,[17]=1413,[44]=1433}"}} end
db.Enum = {npcFlags={VENDOR=128}}
db.Npc = {
    GetAllIds=function() return {213077,214070,214096,214098,214099,214101,256384,248196,248197,256729} end,
    npcFlags=function() return 128 end,
    name=function(id)
        if id == 248197 then return "Gor'mak" end
        return id == 248196 and "Apothecary Durelle" or id == 256729 and "Nina Surefire" or "Gishah"
    end,
    spawns=function(id) return {[areas[id]]={{65.6,38.4}}} end,
    friendlyToFaction=function(id) return alliance[id] and "A" or "H" end,
}
db.Item = {
    GetAllIds=function() return {217399,250378,300001} end,
    teachesSpell=function(id) if id == 300001 then return 600 end end,
    npcDrops=function(id) if id == 300001 then return {248196} end end,
    objectDrops=function(id) if id == 300001 then return {45} end end,
    questRewards=function(id) if id == 300001 then return {51} end end,
    class=function() return 9 end, subClass=function() return 6 end,
    name=function() return "Recipe: Lesser Arcane Elixir" end,
    vendors=function(id) if id ~= 300001 then return id == 217399 and officers or {248196,248197,256729} end end,
}
local cities = {[1458]=true,[1454]=true,[1456]=true,[1453]=true,[1455]=true,[1457]=true}
local camps = {[1413]=true,[1433]=true}
locations.GetRecipeVendors(cities)
locations.GetTownService("VENDOR", cities)
flush()
for side, seller in pairs({Horde=248196, Alliance=256729}) do
    faction = side
    assert(#locations.GetRecipeVendors(cities) == 0 and #locations.GetTownService("VENDOR", cities) == 0)
    local sites = locations.GetRecipeVendors(camps)
    assert(#sites == 1 and sites[1].npcID == seller and sites[1].recipes[1].id == 250378)
end
faction = "Horde"
local vendors = locations.GetTownService("VENDOR", camps)
assert(#vendors == 3 and vendors[1].npcID == 256384 and vendors[2].npcID == 248196 and vendors[3].npcID == 248197,
    "Gor'mak remains available for ordinary vendor stops")
print("Verified Forever camp merchants and Lesser Arcane Elixir sellers without obsolete city supply officers")

db.Object = {name=function() return "Cache" end, spawns=function() return {[17]={{10,20}}} end}
db.Quest = {name=function() return "Recover the recipe" end, startedBy=function() return {{256729,256384}} end}
local books = locations.RecipeSources(600,171,"Elixir")
assert(#books == 1 and books[1].id == 300001 and #books[1].sources == 3)
local points = books[1].sources
assert(points[1].point.npcID == 256384 and points[1].label:find("Recover the recipe"))
assert(points[2].point.mapID == 1413 and points[3].point.x == .1)
local elixirs = locations.RecipeSources(601,171,"Lesser Arcane Elixir")
assert(#elixirs == 2 and #elixirs[2].sources == 1 and elixirs[2].sources[1].point.npcID == 248196)
assert(#locations.RecipeSources(601,197,"Lesser Arcane Elixir") == 0)
