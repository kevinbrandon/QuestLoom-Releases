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
function widget:SetHyperlink(link) self.link = link end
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

local instance, questFinished
GetInstanceInfo = function() return instance, instance and "party" or "none" end
Enum = {UIMapType={Zone=3, Dungeon=4}}
C_Map = {
    GetBestMapForUnit=function() return instance and 201 or 101 end,
    GetMapInfo=function(id)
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
assert(frame.anchor[3] == "TOPLEFT" and find("First quest") and find("0/1 Test captain slain"))
assert(find("Creature and drop details require QuestieDB") and #tasks == 0)
frame.scripts.OnUpdate(frame, .2)
assert(not frame.scripts.OnUpdate and frame.anchor[4] == -4)

local itemIDs, itemReads, npcReads = {55, 56, 57, 66, 67, 68}, 0, 0
for id = 1000, 1450 do itemIDs[#itemIDs + 1] = id end
local npcNames = { [11]="Test captain", [12]="Dungeon guard", [13]="Remote rare", [21]="Quest contact" }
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
    Support={Get=function() return {private={areaIdToUiMapId="return { [1581] = 201, [10029] = 201, [7] = 101 }"}} end},
    Quest={
        objectives=function(id) return id == 101 and {{{11}},nil,{{55}}} or nil end,
        startedBy=function() return {{21},nil,{55}} end,
        finishedBy=function() return {{21}} end,
    },
    Npc={
        GetAllIds=function() return {11,12,13,21} end,
        name=function(id) return npcNames[id] end,
        rank=function(id) return id == 11 and 3 or id == 13 and 4 or 0 end,
        zoneID=function(id)
            npcReads = npcReads + 1
            return id == 11 and 1581 or 7
        end,
        spawns=function(id) return id == 12 and {[10029]={{40,50}}} or {} end,
    },
    Object={name=function() return "Sample chest" end},
    Item={
        GetAllIds=function() return itemIDs end,
        name=function(id) return itemNames[id] end,
        npcDrops=function(id)
            itemReads = itemReads + 1
            if id == 55 or id == 56 then return {11} end
            if id == 57 then return {12} end
            if id == 67 then return {13} end
        end,
        objectDrops=function(id) if id == 55 or id == 66 or id == 68 then return {91} end end,
    },
}
frame.scripts.OnEvent(frame, "ADDON_LOADED", "QuestieDB")
assert(find("[Quest] Sample keepsake") and not find("Captain's belt") and itemReads == 1,
    "Show the one known quest item before the general item scan starts")
assert(find("[Quest] Sample keepsake").text == "|cff91f5bf[Quest]|r |cff1eff00Sample keepsake|r",
    "The quest badge keeps its own color, and the name uses the native quality palette")
assert(drain() >= 3 and find("Captain's belt") and not find("Guard's tabard"))
local belt = find("Captain's belt")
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
assert(find("Guard's tabard") and not find("Captain's belt"))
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
drain()
frame.dungeon.scripts.OnClick()
assert(#tasks == 0 and find("The Deadmines"), "Return to the already-scanned dungeon")
instance = nil
frame.scripts.OnEvent(frame, "PLAYER_ENTERING_WORLD")
assert(find("First quest") and not find("The Deadmines") and not frame.dungeon.shown)
owner.left, owner.right = 12, 320
controller:Place()
assert(frame.anchor[3] == "TOPRIGHT")
controller:Close()
assert(not frame.shown)
print("Verified quest and dungeon loot, combined rarity and search filters, async quality, tooltips, cancellation and docking")
