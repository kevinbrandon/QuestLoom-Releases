local addon, tasks, widgets = {}, {}, {}
for _, file in ipairs({"Router", "QuestieLocations", "QuestLootDrawer"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
local function drain()
    local count = 0
    while #tasks > 0 do
        table.remove(tasks, 1)()
        count = count + 1
        assert(count < 100, "Loot scan did not complete")
    end
    return count
end
C_Timer = {After = function(_, callback) tasks[#tasks + 1] = callback end}
local rarityMenu
MenuUtil = {CreateContextMenu=function(owner, build)
    rarityMenu = {}
    local group
    build(owner, {
        CreateTitle=function(_, title) group = {}; rarityMenu[title] = group end,
        CreateDivider=function() end,
        CreateRadio=function(_, label, selected, pick) group[label] = {selected=selected, pick=pick} end,
    })
end}
local widget = {}
function widget:SetScript(event, handler) self.scripts[event] = handler end
function widget:SetText(text) self.text = text end
function widget:GetText() return self.text or "" end
function widget:SetSize(w, h) self.width, self.height = w, h end
function widget:SetHeight(h) self.height = h end
function widget:GetHeight() return rawget(self, "height") or 350 end
function widget:GetLeft() return self.left end
function widget:GetRight() return self.right end
function widget.GetStringHeight(_) return 12 end
function widget:SetPoint(...) self.anchor = {...} end
function widget:IsShown() return self.shown end
function widget:SetShown(value)
    if self.shown == value then return end
    self.shown = value
    local handler = self.scripts[value and "OnShow" or "OnHide"]
    if handler then handler(self) end
end
function widget:Show() self:SetShown(true) end
function widget:Hide() self:SetShown(false) end
function widget:SetVerticalScroll(value) self.scroll = value end
function widget:GetVerticalScroll() return rawget(self, "scroll") or 0 end
function widget:IsMouseOver() return rawget(self, "hover") == true end
function widget:SetOwner(owner) self.owner = owner end
function widget:IsOwned(owner) return self.owner == owner end
function widget:SetHyperlink(link) self.link, self.lines = link, {} end
function widget:AddLine(text) self.lines[#self.lines + 1] = text end
local function noop() end
local function New(kind, name, parent)
    local new = setmetatable({kind=kind, name=name or false, parent=parent or false, text=false, scripts={}, shown=true},
        {__index = function(_, field) return widget[field] or noop end})
    widgets[#widgets + 1] = new
    return new
end
function widget:CreateFontString() return New("FontString", nil, self) end
function widget:CreateTexture() return New("Texture", nil, self) end
CreateFrame = function(kind, name, parent) return New(kind, name, parent) end
UIParent, GameTooltip = New("Frame"), New("GameTooltip")
UIParent.left, UIParent.right, UIParent.height = 0, 1280, 720
local function visible(w)
    return w.shown and (not w.parent or visible(w.parent))
end
local function find(text, name)
    for _, w in ipairs(widgets) do
        if visible(w) and (name and w.name == name
            or text and w.text and w.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find(text, 1, true)) then return w end
    end
end

local instance, questFinished, playerMap
playerMap = 101
GetInstanceInfo = function() return instance, instance and "party" or "none" end
Enum = {UIMapType={Zone=3, Dungeon=4, Micro=5}}
C_Map = {
    GetBestMapForUnit=function() return instance and 201 or playerMap end,
    GetMapInfo=function(id)
        if id == 111 then return {name="Field cellar", mapType=5, parentMapID=101} end
        if id == 102 then return {name="Other Fields", mapType=3} end
        return {name=id == 201 and "The Deadmines" or "Sample Fields", mapType=id == 201 and 4 or 3}
    end,
}
C_QuestLog = {GetQuestObjectives=function(id)
    if id ~= 101 then return {} end
    return {
        {type="monster",text="0/1 Test captain slain",finished=questFinished == true},
        {type="item",text="1/3 Sample keepsake",finished=false},
    }
end}
local owner = New("Frame", "Tracker", UIParent)
owner.left, owner.right = 910, 1250
local controller = addon.QuestLootDrawer.Attach(owner, noop)
assert(not find("Loot") and not find(nil, "QuestLoomLootDrawer"), "The drawer no longer makes a separate launcher")
controller:SetQuest(101, "First quest", "objective")
assert(#tasks == 0, "No loot scans until the drawer opens")
controller:Toggle()
local frame = assert(find(nil, "QuestLoomLootDrawer"))
assert(find("Sample Fields") and find("Area loot requires QuestieDB") and not find("First quest"))
frame.quest.scripts.OnClick(frame.quest)
assert(frame.anchor[3] == "TOPLEFT" and find("First quest") and find("0/1 Test captain slain"))
assert(find("Creature and drop details require QuestieDB") and #tasks == 0)
frame.scripts.OnUpdate(frame, .2)
assert(not frame.scripts.OnUpdate and frame.anchor[4] == -4)

local itemIDs, itemReads, npcReads, dropRateReads = {55, 56, 57, 66, 67, 68}, 0, 0, 0
for id = 1000, 1450 do itemIDs[#itemIDs + 1] = id end
local npcNames = { [11]="Test captain", [12]="Dungeon guard", [13]="Remote rare", [14]="Cellar creature",
    [15]="Other zone wolf", [21]="Quest contact" }
local itemNames = {[55]="Sample keepsake",[56]="Captain's belt",[57]="Guard's tabard",
    [66]="Chest contents",[67]="Remote token",[68]="Hidden primer"}
local qualities, requests = {[55]=2, [66]=4}, {}
local qualityColors = {[0]={.62,.62,.62}, [2]={30/255, 1, 0}, [3]={0, 112/255, 221/255},
    [4]={163/255, 53/255, 238/255}}
C_Item = {
    GetItemQualityByID=function(id) return qualities[id] end,
    GetItemQualityColor=function(quality) return unpack(qualityColors[quality]) end,
    RequestLoadItemDataByID=function(id) requests[id] = (requests[id] or 0) + 1 end,
}
LibQuestieDB = {
    RequireContract=function() return true end, flavor={name="Forever"},
    Enum={dropCorrectionKeys={WOWHEAD=-1}},
    Support={Get=function(key)
        if key == "ZoneDB" then
            return {private={areaIdToUiMapId="return { [1581] = 201, [10029] = 201, [7] = 101, [8] = 111, [9] = 102 }"}}
        elseif key == "QuestieClassicItemDrops" then
            dropRateReads = dropRateReads + 1
            return {wowheadData="return { [55]={[11]=60}, [56]={[11]=2.5,[12]=5}, [57]={[12]=.0049}, [66]={[91]=100} }"}
        elseif key == "QuestieItemDropCorrections" then
            return {Forever={[55]={[11]=41.25}}, Era={[55]={[11]=70},[56]={[11]=-1}}}
        end
    end},
    Quest={
        objectives=function(id) return id == 101 and {{{11}},nil,{{55}}} or nil end,
        startedBy=function() return {{21},nil,{55}} end,
        finishedBy=function() return {{21}} end,
    },
    Npc={
        GetAllIds=function() return {11,12,13,14,15,21} end,
        name=function(id) return npcNames[id] end,
        rank=function(id) return id == 11 and 3 or id == 13 and 4 or 0 end,
        zoneID=function(id)
            npcReads = npcReads + 1
            if id == 12 then return end
            return id == 11 and 1581 or id == 14 and 8 or id == 15 and 9 or 7
        end,
        spawns=function(id) return id == 12 and {[10029]={{40,50}}} or {} end,
    },
    Object={name=function() return "Sample chest" end, GetAllIds=function() return {91} end,
        spawns=function() return {[7]={{20,30}}} end},
    Item={
        GetAllIds=function() return itemIDs end,
        name=function(id) return itemNames[id] end,
        npcDrops=function(id)
            itemReads = itemReads + 1
            if id == 55 then return {11} end
            if id == 56 then return {11,12} end
            if id == 57 then return {12,14,15} end
            if id == 67 then return {13} end
        end,
        objectDrops=function(id) if id == 55 or id == 66 or id == 68 then return {91} end end,
    },
}
frame.scripts.OnEvent(frame, "ADDON_LOADED", "QuestieDB")
assert(find("[Quest] Sample keepsake") and not find("Captain's belt") and itemReads == 1,
    "Show the one known quest item before the general item scan starts")
assert(dropRateReads == 0, "Don't decode the drop rate data during the initial draw")
assert(find("[Quest] Sample keepsake").text == "|cff91f5bf[Quest]|r |cff1eff00Sample keepsake|r",
    "The quest badge keeps its own color, and the name uses the native quality palette")
assert(drain() >= 3 and find("Captain's belt") and not find("Guard's tabard"))
local belt = find("Captain's belt")
local keepsake = find("[Quest] Sample keepsake").parent
assert(find("Test captain") and not find("From Test captain"), "Show the source in the heading only")
assert(keepsake.rate.text == "41.25%", "Prefer the Forever rate over the Classic reference")
assert(belt.parent.rate.text == "2.5%" and keepsake:GetHeight() == 20 and keepsake.rate.anchor[1] == "RIGHT",
    "Keep the chance on the same line as the item name")
assert(belt.text == "Captain's belt" and requests[56] == 1 and not requests[57],
    "Unknown colors stay neutral, and hidden drops aren't requested")
frame.scroll:SetVerticalScroll(71)
qualities[56] = 3
frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 56, false)
assert(belt.text == "Captain's belt")
frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 56, true)
assert(belt.text == "|cff0070ddCaptain's belt|r" and frame.scroll:GetVerticalScroll() == 71)
local row = belt.parent
row.scripts.OnEnter(row)
assert(GameTooltip.link == "item:56" and GameTooltip.shown)
assert(GameTooltip.lines[1] == "From Test captain" and GameTooltip.lines[2] == "Classic reference · 2.5%")
row.scripts.OnLeave(row)
assert(not GameTooltip.shown)
local search = frame.search
local function rarity(group, label)
    frame.rarity.scripts.OnClick(frame.rarity)
    return rarityMenu[group][label]
end
local function chooseQuality(label) rarity("Item quality", label).pick() end
local function chooseRank(label) rarity("Creature rank", label).pick() end
search:SetText("chest contents")
search.scripts.OnTextChanged(search, true)
assert(find("Sample chest") and find("Chest contents") and not find("Captain's belt"))
assert(find("Chest contents").text == "|cffa335eeChest contents|r")
local contents = find("Chest contents").parent
assert(not find("From Sample chest") and contents.rate.text == "—",
    "An object with the same numeric ID as an NPC does not inherit its drop rate")
contents.scripts.OnEnter(contents)
assert(GameTooltip.lines[1] == "From Sample chest" and GameTooltip.lines[2] == "Drop chance not recorded")
contents.scripts.OnLeave(contents)
search:SetText("")
search.scripts.OnTextChanged(search, true)
assert(rarity("Item quality", "All item qualities").selected())
chooseQuality("Rare")
assert(rarity("Item quality", "Rare").selected() and frame.rarity.text == "Rarity · 1")
assert(find("Captain's belt") and not find("Sample chest") and not find("[Quest] Sample keepsake"))
assert(find("Remaining objectives") and find("Checking item quality"))
drain()
assert(requests[68] == 1, "Filtering can discover qualities for drops from collapsed sources")
qualities[68] = 3
frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 68, true)
drain()
assert(find("Sample chest") and not find("Checking item quality"))
find("Sample chest").parent.scripts.OnClick()
assert(find("Hidden primer") and not find("Chest contents"), "A filtered source only shows matching drops")
search:SetText("contents")
search.scripts.OnTextChanged(search, true)
assert(find("No matching creatures or drops.") and not find("Sample chest"), "Item search and rarity intersect")
chooseQuality("Rare or better")
assert(find("Chest contents") and not find("Hidden primer"))
search:SetText("")
search.scripts.OnTextChanged(search, true)
chooseRank("Boss")
assert(rarity("Creature rank", "Boss").selected() and frame.rarity.text == "Rarity · 2")
assert(find("Captain's belt") and not find("Sample chest"), "Creature rank filters sources, not item colors")
chooseQuality("All item qualities")
assert(find("[Quest] Sample keepsake") and not find("Sample chest"))
chooseRank("All creature ranks")
assert(frame.rarity.text == "Rarity" and find("Sample chest"))
questFinished = true
frame.scripts.OnEvent(frame, "QUEST_LOG_UPDATE")
assert(not find("0/1 Test captain slain") and #tasks == 0, "Do not rescan if live text changes but the targets don't")
controller:SetQuest(101, "First quest", "turnIn")
assert(find("Quest contact") and find("Turn in here") and not find("Test captain") and #tasks == 0)
controller:SetQuest(102, "Second quest", "pickup")
assert(find("Second quest") and find("Quest contact") and find("[Quest] Sample keepsake"))
controller:Toggle()
local beforeCancel = itemReads
drain()
assert(itemReads == beforeCancel and not frame.shown, "Closing cancels pending scan work")

instance = "The Deadmines"
controller:Toggle()
assert(find("The Deadmines") and npcReads == 0)
assert(drain() >= 4 and find("Test captain") and find("Dungeon guard") and not find("Remote rare"))
find("Dungeon guard").parent.scripts.OnClick()
assert(find("Guard's tabard") and not find("Sample keepsake"))
local tabard = find("Guard's tabard").parent
assert(not find("From Dungeon guard") and tabard.rate.text == "<0.01%" and tabard:GetHeight() == 20)
assert(find("Captain's belt").parent.rate.text == "5%", "One item can have different rates on different creatures")
assert(dropRateReads == 1, "Quest and dungeon loot share one decoded rate table")
drain()
assert(requests[57] == 1)
qualities[57] = 0
frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 57, true)
assert(find("Guard's tabard").text == "|cff9e9e9eGuard's tabard|r", "Poor quality is a valid quality")
chooseQuality("Poor")
chooseRank("Normal")
assert(find("Guard's tabard") and not find("Test captain"), "Both zero-valued filters work in dungeon mode")
chooseQuality("All item qualities")
chooseRank("All creature ranks")
search:SetText("guard")
search.scripts.OnTextChanged(search, true)
controller:SetQuest(101, "First quest", "objective")
assert(search.text == "guard", "Changing the route does not disturb a dungeon search")
frame.quest.scripts.OnClick()
assert(find("First quest"))
local heading = find("Test captain").parent
assert(not heading.lootLayout and (type(heading.rate) ~= "table" or not heading.rate.shown),
    "Reused heading rows do not show a previous item's drop rate")
drain()
frame.dungeon.scripts.OnClick()
assert(#tasks == 0 and find("The Deadmines"), "Return to the already-scanned dungeon")
instance = nil
frame.scripts.OnEvent(frame, "PLAYER_ENTERING_WORLD")
assert(find("Sample Fields") and not find("The Deadmines") and not frame.dungeon.shown and frame.area.shown)
drain()
assert(find("Remote rare") and find("Cellar creature") and find("Sample chest"))
assert(not find("Quest contact") and not find("Test captain") and not find("Other zone wolf"))
search:SetText("chest contents")
search.scripts.OnTextChanged(search, true)
controller:SetQuest(102, "Second quest", "pickup")
assert(find("Chest contents") and search.text == "chest contents" and not find("Second quest"),
    "An area search stays open when the route changes")
playerMap = 102
frame.scripts.OnEvent(frame, "ZONE_CHANGED_NEW_AREA")
drain()
assert(find("Other Fields") and not find("Sample chest"))
search:SetText("")
search.scripts.OnTextChanged(search, true)
assert(find("Other zone wolf") and not find("Remote rare"))
playerMap = 101
owner.left, owner.right = 12, 320
controller:Place()
assert(frame.anchor[3] == "TOPRIGHT")
controller:Close()
assert(not frame.shown)
print("Verified current-area loot, zone changes, quest and dungeon drop rates, filters, tooltips and docking")

do
    local save = {}
    local playerName, playerToken = "Hunter", "HUNTER"
    _G.UnitClass = function() return playerName, playerToken end
    _G.LOCALIZED_CLASS_NAMES_MALE = { MAGE="Magicien" }
    _G.LOCALIZED_CLASS_NAMES_FEMALE = { MAGE="Magicienne" }
    _G.ITEM_CLASSES_ALLOWED = "Classes: %s"
    local extra = {
        {69,"Mail hauberk",4,3,"INVTYPE_CHEST"},
        {70,"Steel breastplate",4,4,"INVTYPE_CHEST"},
        {71,"Woven gloves",4,1,"INVTYPE_HAND"},
        {72,"Ash wand",2,19,"INVTYPE_RANGEDRIGHT"},
        {73,"Hunting bow",2,2,"INVTYPE_RANGED"},
        {74,"Field cloak",4,1,"INVTYPE_CLOAK"},
        {75,"Locked ring",4,0,"INVTYPE_FINGER"},
        {76,"Uncached shield"},
        {77,"Crafting stone",7,0,""},
        {78,"Rune of Precision",0,0,""},
    }
    local metadata = {[55]={4,4,"INVTYPE_CHEST"},[56]={4,2,"INVTYPE_WAIST"},[57]={4,1,"INVTYPE_TABARD"}}
    for _, entry in ipairs(extra) do
        local id, name, kind, sub, slot = unpack(entry)
        itemIDs[#itemIDs + 1], itemNames[id], qualities[id] = id, name, id == 77 and 2 or 3
        if kind then metadata[id] = {kind, sub, slot} end
    end
    local nativeDrops = LibQuestieDB.Item.npcDrops
    LibQuestieDB.Item.npcDrops = function(id)
        if id >= 69 and id <= 77 then return {11} end
        return nativeDrops(id)
    end
    local objectDrops = LibQuestieDB.Item.objectDrops
    LibQuestieDB.Item.objectDrops = function(id)
        if id == 78 then return {92} end
        return objectDrops(id)
    end
    LibQuestieDB.Object.GetAllIds = function() return {91, 92} end
    LibQuestieDB.Object.name = function(id) return id == 92 and "Dusty Chest" or "Sample chest" end
    C_Item.GetItemInfoInstant = function(id)
        local item = metadata[id] or (id ~= 76 and {7,0,""})
        if item then return id, nil, nil, item[3], nil, item[1], item[2] end
    end
    local runeTooltipReady = false
    _G.C_TooltipInfo = { GetItemByID=function(id)
        if id == 75 then return {
            lines={{args={{field="leftText",stringVal="Classes: |cffffffffPriest, Magicienne|r"}}}},
        } end
        if id == 78 then
            return runeTooltipReady and {lines={{leftText="|cffff2020Classes: Rogue|r"}}} or nil
        end
        return {lines={{leftText="Item name"}}}
    end }
    questFinished = false
    controller = addon.QuestLootDrawer.Attach(owner, noop, save)
    controller:SetQuest(101, "First quest", "objective")
    controller:Toggle()
    frame = assert(find(nil, "QuestLoomLootDrawer"))
    frame.quest.scripts.OnClick(frame.quest)
    local function class(label)
        frame.classPicker.scripts.OnClick(frame.classPicker)
        return assert(rarityMenu["Loot class"][label])
    end
    local function searchFor(text)
        frame.search:SetText(text)
        frame.search.scripts.OnTextChanged(frame.search, true)
    end
    assert(class("My class (Hunter)").selected() and frame.classPicker.text == "Class · Hunter")
    assert(class("All classes") and class("Warrior") and class("Magicien"))
    drain()
    assert(find("Captain's belt") and find("Mail hauberk") and find("Hunting bow")
        and find("Field cloak") and find("Crafting stone") and find("[Quest] Sample keepsake"))
    assert(not find("Steel breastplate") and not find("Woven gloves") and not find("Ash wand") and not find("Locked ring"),
        "Default Hunter armor and weapon matches, with explicit class restrictions")
    assert(find("Uncached shield") and requests[76] == 1, "Don't guess an unknown item's class and don't double-request it")
    metadata[76] = {4,6,"INVTYPE_SHIELD"}
    frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 76, true)
    drain()
    assert(not find("Uncached shield"), "Resolve the delayed gear type")

    chooseQuality("Rare")
    searchFor("steel")
    assert(find("No matching creatures or drops.") and not find("Steel breastplate"))
    class("All classes").pick()
    assert(frame.classPicker.text == "All classes" and save.lootClassFilter == "all" and find("Steel breastplate"))
    searchFor("")
    assert(find("Woven gloves") and not find("Crafting stone"), "All classes doesn't clear rarity")
    class("Magicien").pick()
    assert(save.lootClassFilter == "MAGE" and find("Woven gloves") and find("Ash wand")
        and find("Locked ring") and not find("Hunting bow") and not find("Steel breastplate"))
    instance = "The Deadmines"
    frame.scripts.OnEvent(frame, "PLAYER_ENTERING_WORLD")
    drain()
    assert(find("The Deadmines") and find("Ash wand") and not find("Hunting bow"), "Same filter in the dungeon")
    controller:Close()

    instance = nil
    controller = addon.QuestLootDrawer.Attach(owner, noop, save)
    controller:Toggle()
    frame = assert(find(nil, "QuestLoomLootDrawer"))
    assert(frame.classPicker.text == "Class · Magicien" and class("Magicien").selected())
    class("My class (Hunter)").pick()
    assert(save.lootClassFilter == nil and frame.classPicker.text == "Class · Hunter")
    controller:Close()

    playerName, playerToken = "Warrior", "WARRIOR"
    controller = addon.QuestLootDrawer.Attach(owner, noop, {})
    controller:Toggle()
    frame = assert(find(nil, "QuestLoomLootDrawer"))
    assert(frame.classPicker.text == "Class · Warrior" and class("My class (Warrior)").selected())
    drain()
    assert(find("Dusty Chest") and requests[78] == 1, "An uncached rune queues its class tooltip")
    runeTooltipReady = true
    frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 78, true)
    drain()
    assert(not find("Dusty Chest"), "Hide an area source whose only drop belongs to another class")
    searchFor("rune of precision")
    assert(not find("Rune of Precision") and find("No matching creatures or drops."))
    class("Rogue").pick()
    assert(find("Dusty Chest") and find("Rune of Precision"))
    class("All classes").pick()
    assert(find("Rune of Precision"))
    class("My class (Warrior)").pick()
    searchFor("chest contents")
    assert(find("Sample chest") and find("Chest contents"), "Unrestricted area drops still match Warrior")
    controller:Close()
    drain()
    print("Verified class filters in area, quest and dungeon loot, class-restricted runes, delayed item data, and saved choices")
end

do
    -- The rare elite and its recorded drop from the Zephras Isle report.
    local snapbeak, slippers = 259394, 285264
    itemIDs[#itemIDs + 1], itemNames[slippers], qualities[slippers] = slippers, "Skyseer's Slippers", 2
    local providerDrops = LibQuestieDB.Item.npcDrops
    LibQuestieDB.Item.npcDrops = function(id)
        if id == slippers then return {snapbeak} end
        return providerDrops(id)
    end
    local rare = {id=snapbeak, name="Snapbeak the Quick", rank="rareelite", level=9}
    local secret = {}
    local units = {
        target=rare, nameplate1=rare, nameplate2={id=11, name="Test captain", rank="worldboss"},
        nameplate3={id=14, name="Common hippogryph", rank="normal"},
        nameplate4={id=15, name="Friendly trainer", rank="elite", reaction=5},
        nameplate5={id=16, name="Restricted creature", rank="rare", secret=true},
    }
    local plates = {{GetUnit=function() return "nameplate1" end}, {namePlateUnitToken="nameplate2"},
        {unitToken="nameplate3"}, {unitToken="nameplate4"}, {unitToken="nameplate5"}}
    C_NamePlate = {GetNamePlates=function() return plates end}
    issecretvalue = function(value) return value == secret end
    UnitClassification = function(token) return units[token] and units[token].rank end
    UnitCreatureID = function(token) return token == "target" and units.target and units.target.id end
    UnitGUID = function(token)
        local unit = units[token]
        if unit and token ~= "target" then
            return unit.secret and secret or ("Creature-0-0-0-0-" .. unit.id .. "-00001")
        end
    end
    UnitName = function(token) return units[token].name end
    UnitLevel = function(token) return units[token].level end
    UnitReaction = function(token) return units[token].reaction or 2 end
    UnitIsVisible = function(token) return units[token].hidden ~= true end

    questFinished = false
    controller = addon.QuestLootDrawer.Attach(owner, noop, {lootClassFilter="all"})
    controller:SetQuest(101, "First quest", "objective")
    controller:Toggle()
    frame = assert(find(nil, "QuestLoomLootDrawer"))
    frame.quest.scripts.OnClick(frame.quest)
    assert(find("Nearby rares and elites") and find("Snapbeak the Quick  ·  Rare elite  ·  Lv 9") and find("Quest sources"))
    assert(not find("Common hippogryph") and not find("Friendly trainer") and not find("Restricted creature"))
    drain()
    local function count(text)
        local result = 0
        for _, field in ipairs(widgets) do
            if visible(field) and field.text and field.text:find(text, 1, true) then result = result + 1 end
        end
        return result
    end
    assert(count("Snapbeak the Quick") == 1 and count("Test captain  ·  Boss") == 1,
        "Deduplicate target, nameplates and quest sources")
    local drop = assert(find("Skyseer's Slippers")).parent
    assert(drop.rate.text == "—")
    drop.scripts.OnEnter(drop)
    assert(GameTooltip.link == "item:285264" and GameTooltip.lines[1] == "From Snapbeak the Quick")
    drop.scripts.OnLeave(drop)
    frame.search:SetText("skyseer's")
    frame.search.scripts.OnTextChanged(frame.search, true)
    assert(find("Snapbeak the Quick") and find("Skyseer's Slippers") and not find("Test captain"))

    local reads = itemReads
    units.nameplate1 = nil
    frame.scripts.OnEvent(frame, "NAME_PLATE_UNIT_REMOVED")
    drain()
    assert(find("Skyseer's Slippers"), "The targeted creature remains after its nameplate goes away")
    units.target = nil
    frame.scripts.OnEvent(frame, "PLAYER_TARGET_CHANGED")
    drain()
    assert(not find("Skyseer's Slippers") and not find("Nearby rares and elites"))
    units.nameplate1 = rare
    frame.scripts.OnEvent(frame, "NAME_PLATE_UNIT_ADDED", "nameplate1")
    drain()
    assert(find("Skyseer's Slippers") and itemReads == reads, "A nameplate can show the rare again without another loot scan")

    units.nameplate1, units.nameplate2 = nil, nil
    frame.scripts.OnEvent(frame, "ZONE_CHANGED_NEW_AREA")
    drain()
    assert(not find("Nearby rares and elites"))
    units.mouseover = {id=13, name="Remote rare", rank="rare"}
    frame.scripts.OnEvent(frame, "UPDATE_MOUSEOVER_UNIT")
    table.remove(tasks, 1)()
    assert(#tasks > 0)
    reads = itemReads
    controller:Close()
    drain()
    assert(itemReads == reads, "Closing the drawer cancels pending nearby loot reads")

    LibQuestieDB = nil
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
    units.target, units.mouseover = rare, nil
    controller = addon.QuestLootDrawer.Attach(owner, noop)
    controller:Toggle()
    assert(find("Snapbeak the Quick") and find("Loot data unavailable.") and not find("Skyseer's Slippers"),
        "A live sighting is available without a quest or a loot database")
    controller:Close()
    print("Verified live nearby rares and elites, unique sources, drop filters, cached lookups, and cancellation")
end
