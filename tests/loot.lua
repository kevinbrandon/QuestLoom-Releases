local addon, tasks, widgets = {}, {}, {}
local held, grouped, sharedDungeon = {}, false, nil
addon.PartyShare = {
    DungeonQuests=function(key) return held[key] or {}, grouped and held[key] ~= nil end,
    StartDungeon=function(key) sharedDungeon = key end,
}
addon.PartyProgress = {PlayerStatus=function(id) return id == 201 and "Ready to turn in" or "1/3" end}
assert(loadfile("AuraAccess.lua"))("QuestLoom", addon)
assert(loadfile("WindowMover.lua"))("QuestLoom", addon)
local windowSettings = {}
addon.WindowMover.Init(windowSettings)
assert(loadfile("MenuStyle.lua"))("QuestLoom", addon)
for _, file in ipairs({"Router", "LootAvailability", "ForeverDropData", "DropRates", "QuestieLocations", "MonsterIcons", "DungeonGuides", "TrackerMap", "GearPlanner", "GearRoute", "QuestLootDrawer"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
do
    local count = 0
    for _, group in ipairs(addon.QuestieLocations.DungeonGroups) do
        for _, row in ipairs(group.entries) do
            local guide = assert(addon.DungeonGuides[row.key], row.key)
            assert(guide.levels and guide.zone and guide.mapID and guide.approach and guide.strategy)
            assert(guide.x > 0 and guide.x < 100 and guide.y > 0 and guide.y < 100)
            assert(#guide.drops >= 2 and row[2][1])
            count = count + 1
        end
    end
    assert(count == 28)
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
        CreateButton=function(_, label, action) rarityMenu[label] = action end,
        CreateRadio=function(_, label, selected, pick) group[label] = {selected=selected, pick=pick} end,
    })
end}
IsControlKeyDown = function() return false end
local widget = {}
function widget:SetScript(event, handler) self.scripts[event] = handler end
function widget:HookScript(event, handler)
    assert(not self.scripts[event])
    self.scripts[event] = handler
end
function widget:SetCreature(id) self.creature = id end
function widget:ClearModel() self.creature = nil end
function widget:GetModelFileID() return self.creature end
function widget:SetPortraitZoom(zoom) self.portraitZoom = zoom end
function widget:SetText(text) self.text = text end
function widget:GetText() return self.text or "" end
function widget:SetSize(w, h) self.width, self.height = w, h end
function widget:SetHeight(h) self.height = h end
function widget:SetEnabled(enabled) self.enabled = enabled end
function widget:SetWidth(w) self.width = w end
function widget:GetWidth() return rawget(self, "width") or 1280 end
function widget:GetHeight() return rawget(self, "height") or 350 end
function widget.GetFrameLevel() return 1 end
function widget:GetNormalTexture() return self:CreateTexture() end
widget.GetHighlightTexture, widget.GetPushedTexture = widget.GetNormalTexture, widget.GetNormalTexture
function widget:GetLeft() return self.left end
function widget:GetTop() return self.top end
function widget.GetEffectiveScale() return 1 end
function widget:StartMoving() self.moving = true end
function widget:StopMovingOrSizing() self.moving = false end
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
function widget:SetVerticalScroll(value)
    self.scroll = value
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self, value) end
end
function widget:GetVerticalScroll() return rawget(self, "scroll") or 0 end
function widget:IsMouseOver() return rawget(self, "hover") == true end
function widget:SetOwner(owner) self.owner = owner end
function widget:IsOwned(owner) return self.owner == owner end
function widget:SetHyperlink(link) self.link, self.lines = link, {} end
function widget:AddLine(text) self.lines[#self.lines + 1] = text end
local function noop() end
local function New(kind, name, parent)
    local new = setmetatable({kind=kind, name=name or false, parent=parent or false, text=false, scripts={}, shown=true},
        {__index = function(_, field) return widget[field] or (field:match("^[A-Z]") and noop or nil) end})
    widgets[#widgets + 1] = new
    return new
end
function widget:CreateFontString() return New("FontString", nil, self) end
function widget:CreateTexture() return New("Texture", nil, self) end
CreateFrame = function(kind, name, parent) return New(kind, name, parent) end
UIParent, GameTooltip = New("Frame"), New("GameTooltip")
UIParent.left, UIParent.right, UIParent.height = 0, 1280, 720
UIParent.top = 720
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
do
    local previewOwner = New("Frame", "Preview", UIParent)
    previewOwner.left, previewOwner.right = 910, 1250
    local guideDrawer = addon.QuestLootDrawer.Attach(previewOwner, noop)
    local opened
    _G.OpenWorldMap = function(id) opened = id end
    guideDrawer:ShowDungeon("shapersterrace", true)
    assert(find("Nanaya's Control Spire") and find("Strategy"))
    find("Open zone map").parent.scripts.OnClick()
    assert(opened == 1449 and find("Dungeon loot requires QuestieDB"))
    guideDrawer:Close()
    _G.OpenWorldMap = nil
end

local owner = New("Frame", "Tracker", UIParent)
owner.left, owner.right = 910, 1250
local controller = addon.QuestLootDrawer.Attach(owner, noop, windowSettings)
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
do
    local slot = assert(frame.portraits[1])
    local portrait = assert(slot.stopPortrait)
    local captain = find("-  Test captain").parent
    assert(slot.shown and slot.anchor[2] == captain and portrait.creature == 11)
    assert(portrait.portraitZoom == 1 and not slot.fallback.shown and captain.height > 44)
    frame.scroll:SetVerticalScroll(captain.portraitTop + captain.height)
    assert(not slot.shown and not portrait.creature, "Scroll out of view to release the model")
    frame.scroll:SetVerticalScroll(0)
    assert(slot.stopPortrait == portrait and portrait.creature == 11 and #frame.portraits == 1)
    captain.scripts.OnClick()
    assert(not slot.shown and not portrait.creature and find("+  Test captain").parent.height == 20)
    portrait.GetModelFileID = function() return 0 end
    captain.scripts.OnClick()
    local late = portrait.scripts.OnModelLoaded
    assert(slot.fallback.shown, "An uncached model has a sword fallback")
    captain.scripts.OnClick()
    portrait.GetModelFileID = nil
    late(portrait)
    drain()
    assert(not slot.shown and not portrait.creature, "A late load must not reopen a collapsed portrait")
    captain.scripts.OnClick()
    assert(portrait.creature == 11 and not slot.fallback.shown)
end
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
assert(not frame.portraits[1].shown and find("Sample chest").parent.height == 20, "Objects never show a creature model")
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

do
    local opened
    _G.OpenWorldMap = function(id) opened = id end
    C_Map.GetMapChildrenInfo = function() return {{mapID=201}, {mapID=101}} end
    C_Map.GetMapArtLayers = function() return {{layerWidth=600,layerHeight=400,tileWidth=256,tileHeight=256}} end
    C_Map.GetMapArtLayerTextures = function(id) return {id,2,3,4,5,6} end
    controller:ShowDungeon("deadmines", true)
    assert(find("18–23") and find("Westfall") and find("Strategy") and find("Cruel Barb"))
    do
        local marks = {}
        addon.DungeonPickups = {
            List=function(key)
                assert(key == "deadmines")
                local offers, marked = {}, {}
                for id=1,2 do
                    local offer = {questID=id, title="Mine quest " .. id, mapName="Westfall",
                        pickupGiverName="Scout", x=.25, y=.32, selected=marks[id]}
                    offers[id] = offer
                    if marks[id] then marked[#marked+1] = offer end
                end
                return offers, nil, marked
            end,
            Set=function(key, list, add)
                assert(key == "deadmines")
                for _, entry in ipairs(list) do marks[entry.questID] = add end
            end,
        }
        find("+  Quest pickups").parent.scripts.OnClick()
        assert(find("Scout  ·  Westfall  ·  25.0, 32.0"))
        find("Add all pickup waypoints (2)").parent.scripts.OnClick()
        find("[Selected] Mine quest 2").parent.scripts.OnClick()
        assert(marks[1] and not marks[2])
        find("Clear pickup waypoints (1)").parent.scripts.OnClick()
        assert(not marks[1] and find("Add all pickup waypoints (2)"))
        find("-  Quest pickups").parent.scripts.OnClick()
        assert(not find("Mine quest"))
        addon.DungeonPickups = nil
    end
    local header = frame.dragHeader
    header.scripts.OnDragStart(header)
    frame.left, frame.top = 200, 600
    frame.scripts.OnUpdate(frame, .08)
    assert(frame.moving and not frame.scripts.OnUpdate, "Dragging cancels the slide-in")
    header.scripts.OnDragStop(header)
    controller:Place()
    assert(not frame.moving and frame.anchor[2] == UIParent and frame.anchor[4] == 200 and frame.anchor[5] == -120)
    local map
    for _, w in ipairs(widgets) do
        if rawget(w, "Display") then map = w end
    end
    assert(map and map.shown and map.height <= 200)
    header.grip.scripts.OnDragStart(header.grip)
    frame:SetSize(540, 500)
    header.grip.scripts.OnDragStop(header.grip)
    assert(frame.content.width == 499 and map.height > 200, "Widening a guide expands its map and content")
    local small = map.width
    assert(not map.grips[1].shown and not map.grips[2].shown)
    map.scripts.OnClick(map, "LeftButton")
    local large = map.width
    assert(not opened and large > small and frame.height <= UIParent.height - 20)
    assert(map.grips[1].shown and map.grips[2].shown and header.grip.shown)
    frame.nextMap.scripts.OnClick()
    assert(map.width == large and find("Dungeon map"))
    local grip, previousCursor = map.grips[1], _G.GetCursorPosition
    _G.GetCursorPosition = function() return 100, 200 end
    grip.scripts.OnDragStart(grip)
    _G.GetCursorPosition = function() return 175, 200 end
    grip.scripts.OnUpdate(grip)
    grip.scripts.OnDragStop(grip)
    _G.GetCursorPosition = previousCursor
    assert(map.width == large - 75 and windowSettings.dungeonMapWidth == map.width)
    map.scripts.OnClick(map, "LeftButton")
    assert(not opened and map.width == small and frame.width == 540 and frame.height == 500 and header.grip.shown)
    assert(map.canvas.art.id == 201 and not grip.shown)
    map.scripts.OnClick(map, "LeftButton")
    assert(map.width == large - 75 and map.canvas.art.id == 201)
    local right = map.grips[2]
    _G.GetCursorPosition = function() return 500, 160 end
    right.scripts.OnDragStart(right)
    _G.GetCursorPosition = function() return 500, 140 end
    right.scripts.OnUpdate(right)
    right.scripts.OnMouseUp(right, "LeftButton")
    _G.GetCursorPosition = previousCursor
    assert(not right.scripts.OnUpdate and map.width == large - 45)
    UIParent.height = 640
    addon.WindowLayout.Refresh()
    assert(frame.height <= 620 and map.width < large - 45 and windowSettings.dungeonMapWidth == large - 45)
    UIParent.height = 720
    addon.WindowLayout.Refresh()
    assert(map.width == large - 45, "A smaller screen must not erase the preferred size")
    local function ResizeWindow(w, h)
        assert(header.grip.shown)
        header.grip.scripts.OnDragStart(header.grip)
        frame:SetSize(w, h)
        header.grip.scripts.OnDragStop(header.grip)
        assert(frame.width == w and frame.height == h and frame.content.width == w - 41)
        assert(windowSettings.dungeonWindow.width == w and windowSettings.dungeonWindow.height == h)
        assert(windowSettings.windowPositions["QuestLoom:LootDrawer"].width == 540)
    end
    ResizeWindow(810, 695)
    assert(map.width == large - 45 and map.canvas.art.id == 201, "Extra window space leaves the map size alone")
    ResizeWindow(490, 480)
    assert(map.width <= 490 - 47 and map.height <= 480 - 274, "A smaller window must still leave room for drops")
    map.scripts.OnClick(map, "LeftButton")
    assert(frame.width == 540 and frame.height == 500 and map.width == small)
    map.scripts.OnClick(map, "LeftButton")
    assert(frame.width == 490 and frame.height == 480 and map.canvas.art.id == 201)
    local before = map.width
    _G.GetCursorPosition = function() return 500, 160 end
    right.scripts.OnDragStart(right)
    _G.GetCursorPosition = function() return 500, 130 end
    right.scripts.OnUpdate(right)
    right.scripts.OnMouseUp(right, "LeftButton")
    _G.GetCursorPosition = previousCursor
    assert(map.width == before + 45 and frame.height == 510, "Map grips can still grow the window when needed")
    ResizeWindow(810, 695)
    grip.scripts.OnClick(grip, "RightButton")
    assert(not windowSettings.dungeonMapWidth and map.width == small)
    find("Browse drops by enemy").parent.scripts.OnClick()
    assert(map.shown and frame.scroll.scroll > 0 and map.parent == frame)
    drain()
    assert(find("Dungeon guard") and not find("Other zone wolf"))
    local guard = find("Dungeon guard").parent
    guard.scripts.OnEnter(guard)
    assert(map.pins[1]:IsShown() and map.pins[1].anchor[4] == map.canvas.width * .4)
    guard.scripts.OnLeave(guard)
    assert(not map.pins[1]:IsShown(), "A hover preview clears on leave")
    guard.scripts.OnClick()
    assert(map.pins[1]:IsShown(), "The native floor keeps the open enemy marked")
    find("-  Dungeon guard").parent.scripts.OnClick()
    assert(not map.pins[1]:IsShown())
    do
        local button = find("Your quests (0)").parent.share
        assert(find("No quests for this dungeon") and button.shown and not button.enabled)
        held.deadmines = {{id=201, title="Mine rescue"}, {id=202, title="Lost ore"}}
        frame.scripts.OnEvent(frame, "QUEST_ACCEPTED", 201)
        frame.scripts.OnEvent(frame, "QUEST_LOG_UPDATE")
        drain()
        assert(find("Your quests (2)") and find("Mine rescue  ·  Ready to turn in") and find("Lost ore  ·  1/3"))
        assert(not button.enabled, "Your dungeon log is visible solo")
        grouped = true
        frame.scripts.OnEvent(frame, "GROUP_ROSTER_UPDATE")
        drain()
        assert(button.enabled and button.text == "Share")
        button.scripts.OnClick()
        assert(sharedDungeon == "deadmines")
        table.remove(held.deadmines, 1)
        frame.scripts.OnEvent(frame, "QUEST_TURNED_IN", 201)
        drain()
        assert(find("Your quests (1)") and not find("Mine rescue") and find("Lost ore"))
    end
    controller:ShowDungeon("wailingcaverns", true)
    assert(find("Your quests (0)") and not find("Lost ore") and not find("Your quests (0)").parent.share.enabled)
    assert(find("15–25") and not find("Dungeon guard"))
    assert(frame.width == 540 and frame.height == 500)
    assert(frame.anchor[2] == UIParent and not frame.scripts.OnUpdate, "A new guide keeps the dragged position")
    addon.WindowMover.ResetPositions()
    drain()
    assert(frame.anchor[2] == owner and frame.anchor[4] == -4, "Reset docks the drawer to its tracker again")
    assert(frame.width == 342)
    frame.area.scripts.OnClick()
    assert(not find("Your quests (") and not find("Share"), "Reused loot rows must drop the dungeon share button")
    drain()
    assert(find("Sample Fields") and not map.shown and frame.picker.shown)
    frame.picker.scripts.OnClick(frame.picker)
    local menu = rarityMenu
    assert(menu["Forever dungeons"] and menu["Classic dungeons"] and menu["Alcaz Prison  ·  Lv 48–53"])
    assert(loadfile("DungeonTiles.lua"))("QuestLoom", addon)
    assert(loadfile("DungeonSpawns.lua"))("QuestLoom", addon)
    local ids, zone, drops = LibQuestieDB.Npc.GetAllIds, LibQuestieDB.Npc.zoneID, LibQuestieDB.Item.npcDrops
    npcNames[4829], npcNames[4805], npcNames[4977] = "Aku'mai", "Other enemy", "Unknown site"
    LibQuestieDB.Npc.GetAllIds = function() return {4829,4805,4977} end
    LibQuestieDB.Npc.zoneID = function() return 719 end
    LibQuestieDB.Item.npcDrops = function(id) if id == 56 then return {4829,4805,4977} end end
    menu["Blackfathom Deeps  ·  Lv 24–32"]()
    drain()
    assert(frame:IsShown() and find("24–32") and find("Zoom in on the entrance"))
    local canvas, cursor = map.canvas, _G.GetCursorPosition
    assert(canvas.art.id == 1440 and canvas.entrance.shown and canvas.zoom == 1 and canvas.interior.used == 0,
        "Blackfathom Deeps starts in Ashenvale even after the first enemy expands automatically")
    assert(math.abs(canvas.entrance.anchor[4] / canvas.width - .145) < .001)
    assert(math.abs(canvas.entrance.anchor[5] / canvas.height + .142) < .001)
    map.left, map.top = 0, 300
    local function Wheel(x, y, delta)
        _G.GetCursorPosition = function() return map.width * x, 300 - map.height * y end
        map.scripts.OnMouseWheel(map, delta)
        if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .2) end
    end
    Wheel(.145, .142, 20)
    Wheel(.75, .7, 1)
    assert(canvas.art.id == 1440 and canvas.zoom == 16, "Only zoom through the marked entrance")
    local px, py = canvas.panX, canvas.panY
    Wheel(.145, .142, 1)
    assert(canvas.art.dungeon.instance == 48 and canvas.zoom == 1 and not canvas.entrance.shown)
    assert(canvas.interior.used > 0 and map.pins[1].shown and not map.pins[2])
    do
        local chest, boss, mob, seen = nil, nil, nil, {}
        for _, pin in ipairs(canvas.sitePins) do
            if pin.shown then
                for _, site in ipairs(pin.point) do
                    seen[site.unit.key] = true
                    if site.unit.id == 75295 then chest = pin end
                    if site.unit.id == 4829 then boss = pin end
                    if not site.chest and not site.boss and #pin.point == 1 then mob = pin end
                end
            end
        end
        for _, site in ipairs(canvas.sites) do assert(seen[site.unit.key]) end
        local function Inspect(pin, id)
            pin.hover = true
            map.scripts.OnMouseDown(map, "LeftButton")
            map.scripts.OnClick(map, "LeftButton")
            pin.hover = false
            if #pin.point > 1 then
                local pick
                for label, action in pairs(rarityMenu) do
                    if label:find("(#" .. id .. ")",1,true) then pick = action end
                end
                assert(pick)()
            end
            drain()
            assert(find("Possible spawn ·") and canvas.zoom == 1 and not map.expanded)
        end
        assert(chest and #chest.point >= 2 and boss and mob)
        Inspect(chest,75295)
        assert(find("−  Chest · Sample chest") and find("No recorded loot available."))
        Inspect(mob,mob.point[1].unit.id)
        assert(find("−  Creature ·"))
        Inspect(boss,4829)
        find("−  Boss · Aku'mai").parent.scripts.OnClick()
        assert(not find("Possible spawn ·"))
    end
    Wheel(.5, .5, -1)
    for _, pin in ipairs(canvas.sitePins) do assert(not pin.shown) end
    assert(canvas.art.id == 1440 and canvas.entrance.shown and canvas.interior.used == 0 and not map.pins[1].shown)
    assert(canvas.zoom == 16 and math.abs(canvas.panX-px) < .0001 and math.abs(canvas.panY-py) < .0001)
    Wheel(.145, .142, 1)
    assert(canvas.art.dungeon.instance == 48 and map.pins[1].shown)
    local boss, second = find("-  Aku'mai").parent, find("+  Other enemy").parent
    second.scripts.OnEnter(second)
    assert(map.pins[2].shown and map.pins[1].shown)
    second.scripts.OnLeave(second)
    assert(map.pins[1].shown and not map.pins[2].shown)
    local missing = find("+  Unknown site").parent
    missing.scripts.OnEnter(missing)
    assert(find("No mapped sites") and map.pins[1].shown and not map.pins[2].shown)
    missing.scripts.OnLeave(missing)
    local original = map.pins[1].anchor[4]
    Wheel(.5, .5, 1)
    assert(map.canvas.zoom > 1 and map.pins[1].anchor[4] > original)
    map.scripts.OnMouseDown(map, "LeftButton")
    map.scripts.OnDragStart(map)
    _G.GetCursorPosition = function() return 2, 270 end
    map.scripts.OnDragStop(map)
    assert(map.canvas.panX > .125)
    local compact, pan, zoom = map.width, canvas.panX, canvas.zoom
    map.scripts.OnClick(map, "LeftButton")
    assert(map.width == compact, "A pan does not expand the map")
    local glow = map.pins[1].questGlow:GetWidth()
    second.scripts.OnEnter(second)
    second.scripts.OnLeave(second)
    assert(not map.pins[2].shown)
    map.scripts.OnMouseDown(map, "LeftButton")
    map.scripts.OnClick(map, "LeftButton")
    assert(map.pins[1].questGlow:GetWidth() > glow and map.pins[2].shown and map.pins[2].questGlow.shown)
    second.scripts.OnEnter(second)
    second.scripts.OnLeave(second)
    addon.WindowLayout.Refresh()
    assert(map.pins[1].shown and map.pins[2].shown, "Keep the open enemy and last hover glowing on the expanded map")
    missing.scripts.OnEnter(missing)
    missing.scripts.OnLeave(missing)
    assert(map.pins[2].shown, "An unmapped enemy does not erase the last mapped preview")
    local outer = frame.dragHeader.grip
    outer.scripts.OnDragStart(outer)
    frame:SetSize(750, 670)
    outer.scripts.OnMouseUp(outer, "LeftButton")
    assert(frame.width == 750 and frame.height == 670 and map.pins[1].shown and map.pins[2].shown)
    assert(map.width > compact and canvas.panX == pan and canvas.zoom == zoom)
    assert(map.pins[1].shown and canvas.art.dungeon.instance == 48 and canvas.interior.used > 0)
    map.scripts.OnClick(map, "LeftButton")
    assert(map.width == compact and canvas.panX == pan and canvas.zoom == zoom and map.pins[1].shown)
    assert(not map.pins[2].shown and map.pins[1].questGlow:GetWidth() == glow)
    map.scripts.OnClick(map, "RightButton")
    assert(map.canvas.zoom == 1)
    _G.GetCursorPosition = cursor
    boss.scripts.OnClick()
    assert(not map.pins[1].shown)
    frame.nextMap.scripts.OnClick()
    assert(map.canvas.art.id == 1440 and map.canvas.interior.used == 0)
    boss.scripts.OnEnter(boss)
    assert(map.canvas.art.dungeon.instance == 48 and map.pins[1].shown)
    boss.scripts.OnLeave(boss)
    assert(not map.pins[1].shown)
    controller:ShowDungeon("blackfathomdeeps", true)
    assert(canvas.art.id == 1440 and canvas.zoom == 1 and canvas.entrance.shown, "Reopening starts on the region")
    find("+  Aku'mai").parent.scripts.OnClick()
    assert(canvas.art.dungeon.instance == 48 and map.pins[1].shown, "Explicitly opening an enemy shows its sites")
    assert(frame.portraits[1].stopPortrait.creature == 4829, "The open boss has its own animated model")
    map.scripts.OnClick(map, "LeftButton")
    second.scripts.OnEnter(second)
    second.scripts.OnLeave(second)
    assert(map.pins[2].shown and map.pins[1].shown)
    assert(frame.width == 750 and frame.height == 670, "Reopening restores the expanded window size")
    assert(frame.portraits[1].stopPortrait.creature == 4829, "Hovering another spawn leaves the open portrait alone")
    frame.nextMap.scripts.OnClick()
    assert(canvas.art.id == 1440 and not map.pins[1].shown, "Retained sites stay off the entrance map")
    second.scripts.OnEnter(second)
    second.scripts.OnLeave(second)
    assert(canvas.art.dungeon.instance == 48 and map.pins[2].shown)
    frame.search:SetText("Aku'mai")
    frame.search.scripts.OnTextChanged(frame.search, true)
    assert(map.pins[1].shown and not map.pins[2].shown, "A filter removes stale previews")
    find("-  Aku'mai").parent.scripts.OnClick()
    assert(not map.pins[1].shown, "Closing the enemy clears its glow")
    assert(not frame.portraits[1].shown, "Folding the boss hides the portrait")
    frame.search:SetText("")
    LibQuestieDB.Npc.GetAllIds, LibQuestieDB.Npc.zoneID, LibQuestieDB.Item.npcDrops = ids, zone, drops
    do
        local info, rect, children = C_Map.GetMapInfo, C_Map.GetMapRectOnMap, C_Map.GetMapChildrenInfo
        local parents = {[1454]=1411, [1411]=1414, [1414]=947}
        C_Map.GetMapInfo = function(id)
            return {mapID=id, mapType=id == 947 and 1 or id == 1414 and 2 or 3, parentMapID=parents[id]}
        end
        C_Map.GetMapRectOnMap = function(id)
            if id == 1454 then return .25, .5, .125, .375 end
            if id == 1411 then return .5, .7, .3, .5 end
            if id == 1414 then return .1, .5, .2, .6 end
        end
        C_Map.GetMapChildrenInfo = function(_, kind)
            if kind == 3 then return {C_Map.GetMapInfo(1411), C_Map.GetMapInfo(1454)} end
            return {}
        end
        function widget:CreateMaskTexture() return self:CreateTexture() end
        local guide = addon.DungeonGuides.ragefirechasm
        assert(loadfile("GuildPortrait.lua"))("QuestLoom", addon)
        assert(loadfile("MinimapOverlay.lua"))("QuestLoom", addon)
        local now = 10
        _G.GetTime = function() return now end
        local members = {{name="Runner", zone="Ragefire Chasm", online=true},
            {name="Scout", zone="Ragefire Chasm", online=true}, {name="Away", zone="The Deadmines", online=true}}
        addon.GuildFinder = {
            GuildRoster=function() return "Guild", members end,
            MapPosition=function(index)
                if index == 1 then return {dungeon="ragefirechasm", dungeonX=.25, dungeonY=.6} end
            end,
        }
        windowSettings.showGuildLocations = true
        map:Display("ragefirechasm", guide, 1454, 360, 240)
        assert(canvas.guildPins[1].count.text=="2" and not canvas.guildPins[2].shown)
        assert(canvas.art.id == 1454 and canvas.entrance.shown and canvas.entranceGuide)
        Wheel(.526, .49, -1)
        assert(canvas.art.id == 1411 and canvas.mosaic)
        Wheel(.5, .5, -6)
        assert(canvas.art.id == 1414 and canvas.entrance.shown)
        Wheel(.5, .5, -60)
        local wx = .1 + .4 * (.5 + .2 * (.25 + .25 * .526))
        local wy = .2 + .4 * (.3 + .2 * (.125 + .25 * .49))
        local function CheckWorld()
            assert(canvas.art.id == 947 and canvas.entrance.shown and not map.pins[1].shown)
            assert(math.abs(canvas.entrance.anchor[4] / canvas.width - wx) < .0001)
            assert(math.abs(canvas.entrance.anchor[5] / canvas.height + wy) < .0001)
        end
        CheckWorld()
        Wheel(.5, .5, -1)
        map:Display("ragefirechasm", guide, 1454, 540, 360)
        CheckWorld()
        Wheel(wx, wy, 60)
        assert(canvas.art.id == 1454 and canvas.zoom == 16 and canvas.entrance.shown)
        Wheel(wx, wy, 1)
        assert(canvas.art.dungeon and not canvas.entrance.shown)
        local previousInstance = _G.IsInInstance
        _G.IsInInstance = function() return true, "party" end
        Wheel(.5, .5, -1)
        assert(canvas.art.dungeon and canvas.zoom == 1, "Scrolling inside a dungeon stays on the floor")
        _G.IsInInstance = previousInstance
        local exact, groupedPin = canvas.guildPins[1], canvas.guildPins[2]
        if exact.point.zone then exact, groupedPin = groupedPin, exact end
        assert(exact.point.shared and exact.anchor[2]==canvas and exact.anchor[4]==canvas.width*.25)
        assert(groupedPin.count.text=="1" and groupedPin.anchor[2]==map)
        members[1].online, now = false, 13
        Wheel(.5, .5, -1)
        assert(canvas.guildPins[1].count.text=="1" and not canvas.guildPins[2].shown)
        windowSettings.showGuildLocations = false
        assert(canvas.art.id == 1454 and canvas.zoom == 16)
        Wheel(.5, .5, -60)
        assert(not canvas.guildPins[1].shown)
        addon.GuildFinder, _G.GetTime = nil, nil
        CheckWorld()
        map.scripts.OnClick(map, "RightButton")
        assert(canvas.art.id == 1454 and canvas.zoom == 1 and not opened)
        C_Map.GetMapInfo, C_Map.GetMapRectOnMap, C_Map.GetMapChildrenInfo = info, rect, children
        _G.GetCursorPosition, widget.CreateMaskTexture = cursor, nil
    end
    addon.DungeonTiles, addon.DungeonSpawns = nil, nil
    npcNames[4829], npcNames[4805], npcNames[4977] = nil, nil, nil
    controller:Close()
    addon.WindowMover.ResetPositions()
    assert(not windowSettings.dungeonWindow and not windowSettings.dungeonMapWidth)
    drain()
    C_Map.GetMapChildrenInfo, C_Map.GetMapArtLayers, C_Map.GetMapArtLayerTextures = nil, nil, nil
    _G.OpenWorldMap = nil
    local saved = LibQuestieDB.Npc.GetAllIds
    LibQuestieDB.Npc.GetAllIds = function() return {261809, 12} end
    local found
    addon.QuestieLocations.ScanDungeonLootUnits("shapersterrace", nil, function() return true end,
        function(units) found = units end)
    drain()
    assert(#found == 1 and found[1].id == 261809, "Include known dungeon bosses without spawn coordinates")
    LibQuestieDB.Npc.GetAllIds = saved
    npcReads = 0
end

local previousTabardRequests = requests[57] or 0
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
assert(requests[57] == previousTabardRequests + 1)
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
controller:ShowCreature(12)
drain()
assert(search:GetText() == "Dungeon guard" and find("Guard's tabard") and not find("Sample keepsake"))
assert(frame.portraits[1].stopPortrait.creature == 12)
controller:Close()
assert(not frame.portraits[1].shown and not frame.portraits[1].stopPortrait.creature)
controller:ShowCreature(11)
drain()
assert(search:GetText() == "Test captain" and find("Captain's belt") and not find("Guard's tabard"))
search:SetText("")
search.scripts.OnTextChanged(search, true)
drain()
assert(find("Remote rare") and not find("Test captain"), "Editing the portrait search resumes area browsing")
controller:Close()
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
    local oldDrops = LibQuestieDB.Item.npcDrops
    local equipped, bank, ready, inspected = 81, false, false, 0
    local info = {
        [79] = {"Marsh boots", "FEET", 14, 4},
        [80] = {"River boots", "FEET", 11, 7},
        [81] = {"Old shoes", "FEET", 9, 2},
        [82] = {"Hunter cap", "HEAD", 8, 2},
        [83] = {"Spare boots", "FEET", 9, 2},
        [84] = {"Future boots", "FEET", 30, 8, 15},
        [85] = {"Locked cap", "HEAD", 35, 10},
    }
    local extraReads = 0
    for id = 2001, 2060 do info[id] = {"Common shoes " .. id, "FEET", 1, 1} end
    for id, item in pairs(info) do
        itemIDs[#itemIDs+1] = id
        itemNames[id], qualities[id] = item[1], id == 80 and 2 or 3
    end
    LibQuestieDB.Item.npcDrops = function(id)
        if id == 79 then return {13,14} end
        if id == 80 then return {14} end
        if info[id] and id ~= 56 then return {13} end
        return oldDrops(id)
    end
    info[56] = {"Captain's belt", "WAIST", 12, 3}
    UnitClass = function() return "Hunter", "HUNTER" end
    UnitLevel = function() return 10 end
    C_PlayerInfo = {CanUseItem=function(id) return id ~= 85 end}
    GetInventoryItemID = function(_, slot) if slot == 8 then return equipped end end
    C_Item.GetItemCount = function(id, includeBank)
        assert(includeBank)
        return bank and id == 82 and 1 or 0
    end
    C_Item.GetItemInfoInstant = function(id)
        if info[id] then return id, nil, nil, "INVTYPE_" .. info[id][2], nil, 4, 2 end
        return id, nil, nil, "", nil, 7, 0
    end
    C_Item.IsItemDataCachedByID = function(id) return id ~= 79 or ready end
    C_Item.GetItemInfo = function(id)
        local item = assert(info[id], "Do not load crafting items to check gear")
        if id == 79 then inspected = inspected + 1 end
        if id >= 2001 then extraReads = extraReads + 1 end
        return item[1], id, qualities[id], item[3], item[5] or 1, "", "", 1, "INVTYPE_" .. item[2], 0, 0, 4, 2, item.bind or 2
    end
    C_Item.GetItemStats = function(id) return {ITEM_MOD_AGILITY_SHORT=info[id][4]} end
    addon.BankWindow = {Listen=noop}
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    local function point(map, x, y) return {mapID=map, x=x, y=y, continentID=1} end
    addon.GearRoute.Init(point, function() return point(101, .21, .25) end, function() controller:RefreshWaypoints() end)
    local saved = {lootClassFilter="MAGE"}
    local requester = {}
    addon.CharacterStorage = {Current=function() return requester end}
    assert(loadfile("CharacterMail.lua"))("QuestLoom", addon)
    controller = addon.QuestLootDrawer.Attach(owner, noop, saved)
    controller:SetQuest(101, "First quest", "objective")
    controller:Toggle()
    frame = assert(find(nil, "QuestLoomLootDrawer"))
    drain()
    local reads = itemReads
    assert(not requests[79] and not find("Marsh boots"), "Normal browsing keeps the selected class")
    frame.upgrades.scripts.OnClick()
    assert(frame.classPicker.text == "Class · Hunter" and saved.lootClassFilter == "MAGE")
    drain()
    assert(extraReads == 60, "Check each additional item once during an area comparison")
    assert(requests[79] == 1 and inspected == 0 and find("River boots") and find("Hunter cap"))
    assert(not find("Future boots") and not find("Locked cap") and not find("Spare boots"))
    ready = true
    frame.scripts.OnEvent(frame,"ITEM_DATA_LOAD_RESULT",79,true)
    drain()
    local boots = assert(find("Marsh boots")).parent
    assert(boots.rate.text == "—" and boots.label.text:find("Feet · +5 item level", 1, true) and boots.label.text:find("Old shoes"))
    assert(inspected == 1 and not find("River boots") and frame.footer.text:find("2 upgrades"))
    local compared
    _G.GameTooltip_ShowCompareItem = function(tip) compared = tip.link end
    boots.scripts.OnEnter(boots)
    assert(compared == "item:79")
    _G.GameTooltip_ShowCompareItem = nil
    assert(GameTooltip.link == "item:79" and GameTooltip.lines[1] == "From Cellar creature"
        and GameTooltip.lines[2] == "Drop chance not recorded" and GameTooltip.lines[4]:find("Remote rare"))
    boots.scripts.OnLeave(boots)
    find("Suggested set · Show stats").parent.scripts.OnClick()
    assert(find("Agility   2   to   6") and find("Replaces Old shoes"))
    find("Suggested set · Hide stats").parent.scripts.OnClick()
    chooseRank("Rare")
    assert(find("Remote rare") and find("Marsh boots") and not find("Cellar creature"))
    chooseRank("All creature ranks")
    chooseQuality("Uncommon")
    assert(find("River boots") and not find("Hunter cap"), "Compute the best loadout inside the filter")
    chooseQuality("All item qualities")
    frame.compare.scripts.OnClick(frame.compare)
    rarityMenu["Find upgrades by"].Agility.pick()
    drain()
    assert(find("River boots") and find("Feet · +5 agility") and not find("Marsh boots"))
    frame.search:SetText("marsh")
    frame.search.scripts.OnTextChanged(frame.search, true)
    assert(find("Feet · +2 agility") and not find("Hunter cap"))
    frame.search:SetText("")
    frame.search.scripts.OnTextChanged(frame.search, true)
    bank = true
    frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
    drain()
    assert(not find("Hunter cap") and find("River boots") and itemReads == reads)
    equipped = 80
    frame.scripts.OnEvent(frame, "PLAYER_EQUIPMENT_CHANGED")
    drain()
    assert(find("No wearable upgrades") and not find("River boots"))
    instance = "The Deadmines"
    frame.scripts.OnEvent(frame, "PLAYER_ENTERING_WORLD")
    drain()
    local waist = assert(find("Waist · +3 agility")).parent
    assert(waist.rate.text == "5%" and find("Dungeon guard") and not find("Test captain"))
    waist.scripts.OnEnter(waist)
    assert(GameTooltip.lines[2] == "Classic reference · 5%" and GameTooltip.lines[4]:find("Test captain · 2.5%",1,true))
    waist.scripts.OnLeave(waist)
    frame.quest.scripts.OnClick()
    drain()
    assert(find("0/1 Test captain slain") and find("Captain's belt").parent.rate.text == "2.5%")
    frame.waypoints.scripts.OnClick(frame.waypoints)
    rarityMenu["Add all shown (1)"]()
    assert(frame.footer.text:find("without a mapped source") and not addon.GearRoute.Selected(56))
    frame.dungeon.scripts.OnClick()
    drain()
    find("Captain's belt").parent.scripts.OnClick()
    drain()
    local routed = addon.GearRoute.List()[1]
    assert(routed.metric == "Agility" and routed.score == 3 and routed.loc == "WAIST")
    assert(routed.label == "Dungeon guard" and routed.point.mapID == 201 and routed.point.x == .4 and routed.rate == "5%")
    assert(find("[Route] Captain's belt"))
    frame.waypoints.scripts.OnClick(frame.waypoints)
    rarityMenu["Clear gear waypoints"]()
    drain()
    assert(not find("[Route]") and #addon.GearRoute.List() == 0)
    assert(frame.auction:IsShown())
    frame.auction.scripts.OnClick()
    assert(find("Enable auction prices") and not frame.waypoints:IsShown())
    assert(loadfile("QuestGold.lua"))("QuestLoom",addon)
    local money, listeners = 150, {}
    local house = {scans={{800}},items={[79]=true,[80]=true,[82]=true,[84]=true,[85]=true,[999]=true}}
    GetMoney=function() return money end
    GetServerTime=function() return 1100 end
    _G.AuctionDB = {
        sv={}, PlayerHouse=function() return "Alliance" end, SavedHouse=function() return house end,
        Listen=function(_,event,listener) listeners[event]=listener end,
        LastPrice=function(_,id) return {800,id==79 and 120 or 250,500,1} end,
    }
    equipped,ready=81,false
    frame.scripts.OnEvent(frame,"ADDON_LOADED","AuctionDB")
    drain()
    assert(find("Alliance AH · Scanned 5 min ago") and find("River boots  ·  2s 50c · over budget"))
    assert(not find("Marsh boots") and not find("Hunter cap") and not find("Future boots") and not find("Locked cap"))
    ready=true
    frame.scripts.OnEvent(frame,"ITEM_DATA_LOAD_RESULT",79,true)
    drain()
    local auctionRow=assert(find("Marsh boots  ·  1s 20c")).parent
    assert(find("Best loadout · 1 item · 1s 20c") and find("+2 agility · 30c left"))
    assert(find("Feet · +2 agility") and not auctionRow.scripts.OnClick and not auctionRow.rate:IsShown())
    auctionRow.scripts.OnEnter(auctionRow)
    assert(GameTooltip.lines[1]:find("Buyout 1s 20c") and GameTooltip.lines[2]:find("Replaces Old shoes"))
    auctionRow.scripts.OnLeave(auctionRow)
    frame.budget.scripts.OnClick(frame.budget)
    rarityMenu["Buyout price"]["Affordable only"].pick()
    assert(not find("River boots") and find("Marsh boots"))
    money=250
    frame.scripts.OnEvent(frame,"PLAYER_MONEY")
    drain()
    assert(find("River boots") and frame.footer.text:find("2 upgrades"))
    local best = assert(find("Best loadout · 1 item · 2s 50c")).parent
    best.scripts.OnClick()
    assert(find("+5 agility · 0c left") and find("River boots") and not find("Marsh boots"))
    find("Loadout · Show stats").parent.scripts.OnClick()
    assert(find("Agility   2   to   7"))
    find("Loadout · Hide stats").parent.scripts.OnClick()
    bank=false
    money=500
    frame.scripts.OnEvent(frame,"BAG_UPDATE_DELAYED")
    drain()
    assert(find("Best loadout · 2 items · 5s") and find("Hunter cap") and find("River boots") and not find("Marsh boots"))
    bank=true
    money=250
    frame.scripts.OnEvent(frame,"BAG_UPDATE_DELAYED")
    drain()
    find("Best loadout").parent.scripts.OnClick()
    assert(find("River boots") and find("Marsh boots"))
    chooseQuality("Uncommon")
    assert(find("River boots") and not find("Marsh boots"))
    chooseQuality("All item qualities")
    frame.search:SetText("feet")
    frame.search.scripts.OnTextChanged(frame.search,true)
    assert(find("River boots") and find("Marsh boots"))
    house.scans[2]={1100}
    listeners.SCAN_DATA()
    drain()
    assert(find("No wearable upgrades") and not find("River boots"))
    house.scans[2]=nil
    for id=2001,2060 do
        house.items[id]=true
        info[id][4]=4
    end
    local readsBefore=extraReads
    listeners.SCAN_LINKS()
    table.remove(tasks,1)()
    assert(extraReads==readsBefore, "Do not synchronously inspect the whole auction house")
    table.remove(tasks,1)()
    assert(extraReads>readsBefore and extraReads<=readsBefore+12)
    drain()
    find("Show more upgrades (22 remaining)").parent.scripts.OnClick()
    assert(not find("Show more upgrades") and find("Common shoes 2060"))
    listeners.SCAN_DATA()
    table.remove(tasks,1)()
    readsBefore=extraReads
    frame.dungeon.scripts.OnClick()
    drain()
    assert(extraReads==readsBefore, "Cancel queued auction reads when returning to drops")
    for id=2001,2060 do info[id][4]=1 end
    assert(frame.waypoints:IsShown() and not frame.budget:IsShown() and find("Dungeon guard"))
    _G.AuctionDB, GetServerTime, GetMoney = nil,nil,nil
    print("Verified auction filters, deferred item data, money changes, scan refresh and return to drops")
    do
        local function book(name, recipes)
            return {name=name, professions={[165]={name="Leatherworking",recipes=recipes}}}
        end
        local function learned(id) return {learned=true,crafting={outputID=id}} end
        local player = book("Hunter", {[701]=learned(79), [702]={learned=false}, [703]=learned(84),
            [704]=learned(85), [705]=learned(999)})
        local alt = book("Stitch", {[706]=learned(82), [701]=learned(79)})
        local remote = book("Other realm", {[707]=learned(56)})
        local other = book("Other faction", {[707]=learned(56)})
        player.faction, other.faction = "Horde", "Alliance"
        addon.CharacterStorage = {
            Current=function() return player end,
            Characters=function() return {{record=player,current=true},{record=alt},
                {record=remote,key="remote"},{record=other}} end,
            SameRealm=function(key) return key ~= "remote" end,
            CharacterName=function(record) return record.name end,
        }
        assert(loadfile("ProfessionKnowledge.lua"))("QuestLoom", addon)
        addon.GuildFinder = {Profiles=function() return {
            {name="Taylor",snapshot={recipes={[702]=197,[708]=197}}},
            {name="Unconfirmed",snapshot={recipes={[707]=197},unverified=true}},
        } end}
        addon.GuildCrafting = {Status=function(_,spell) if spell ~= 708 then return "Confirmed recipe" end end}
        local checks, opened, preview = 0
        local oldRef, oldShift = _G.SetItemRef, _G.IsShiftKeyDown
        _G.SetItemRef = function(ref) preview = ref end
        _G.C_TradeSkillUI = {GetRecipeItemLink=function(spell)
            checks = checks + 1
            if spell == 702 then return "|Hitem:80:0|h[River boots]|h" end
            if spell == 707 or spell == 708 then return "item:56" end
        end}
        _G.C_TradeSkillUI.OpenRecipe = function(spell) opened = spell end
        _G.C_TradeSkillUI.IsRecipeProfessionLearned = function() return true end
        info[79].bind, bank, ready = 1, false, false
        frame.professions.scripts.OnClick()
        assert(checks == 0 and find("Checking known recipes") and not frame.waypoints:IsShown())
        drain()
        assert(checks == 1 and find("River boots  ·  Taylor") and find("Hunter cap  ·  Stitch (alt)"))
        assert(find("Tailoring") and find("Leatherworking") and not find("Captain's belt") and not find("Locked cap"))
        local craft = find("River boots").parent
        assert(craft.scripts.OnClick and (not craft.rate or not craft.rate:IsShown()))
        craft.scripts.OnClick(craft, "LeftButton")
        local mail = addon.CharacterMail
        assert(mail.CraftRequest(80).address == "Taylor" and find("Queued for Taylor"))
        craft.scripts.OnClick(craft, "LeftButton")
        assert(not mail.CraftRequest(80))
        local altRow = find("Hunter cap").parent
        altRow.scripts.OnClick(altRow, "LeftButton")
        assert(mail.CraftRequest(82).address == "Stitch" and not opened and not preview)
        frame.crafters.scripts.OnClick(frame.crafters)
        rarityMenu["Hunter cap · Stitch"]()
        assert(#mail.CraftRequests() == 0)
        craft.scripts.OnEnter(craft)
        assert(GameTooltip.lines[1] == "Tailoring · Taylor" and GameTooltip.lines[2]:find("Replaces Old shoes"))
        craft.scripts.OnLeave(craft)
        ready = true
        frame.scripts.OnEvent(frame, "ITEM_DATA_LOAD_RESULT", 79, true)
        drain()
        chooseQuality("Rare or better")
        assert(find("Marsh boots  ·  You") and not find("Marsh boots  ·  You, Stitch") and not find("River boots"))
        local mine = find("Marsh boots").parent
        mine.scripts.OnEnter(mine)
        assert(GameTooltip.lines[3] == "Click to open the crafting recipe")
        mine.scripts.OnLeave(mine)
        _G.IsShiftKeyDown = function() return true end
        mine.scripts.OnClick(mine, "LeftButton")
        _G.IsShiftKeyDown = oldShift
        mine.scripts.OnClick(mine, "RightButton")
        assert(not opened and not preview)
        mine.scripts.OnClick(mine, "LeftButton")
        assert(opened == 701 and not preview and #addon.GearRoute.List() == 0)
        opened = nil
        _G.C_TradeSkillUI.IsRecipeProfessionLearned = function() return false end
        mine.scripts.OnClick(mine, "LeftButton")
        assert(not opened and preview == "spell:701")
        _G.C_TradeSkillUI.IsRecipeProfessionLearned = nil
        _G.C_TradeSkillUI.OpenRecipe = function() error("Window unavailable") end
        preview = nil
        mine.scripts.OnClick(mine, "LeftButton")
        assert(preview == "spell:701")
        _G.C_TradeSkillUI.OpenRecipe = function(spell) opened = spell end
        _G.SetItemRef = oldRef
        chooseQuality("All item qualities")
        frame.search:SetText("taylor")
        frame.search.scripts.OnTextChanged(frame.search, true)
        assert(find("Feet · +5 agility") and not find("Hunter cap"))
        frame.search:SetText("")
        frame.search.scripts.OnTextChanged(frame.search, true)
        local profiles = addon.GuildFinder.Profiles
        addon.GuildFinder.Profiles = function()
            local rows = profiles()
            rows[#rows+1] = {name="Second Maker",snapshot={recipes={[702]=197}}}
            return rows
        end
        controller:RefreshCrafters()
        drain()
        local shared = find("River boots").parent
        shared.scripts.OnClick(shared, "LeftButton")
        assert(not mail.CraftRequest(80))
        rarityMenu["Second Maker"]()
        assert(mail.CraftRequest(80).address == "Second Maker")
        mail.CancelCraftRequest(mail.CraftRequest(80))
        addon.GuildFinder.Profiles = function() return {} end
        controller:RefreshCrafters()
        controller:RefreshCrafters()
        drain()
        assert(find("Marsh boots") and not find("River boots"), "Remove withdrawn guild recipes")
        addon.GuildFinder.Profiles = profiles
        local function scope(label)
            frame.crafters.scripts.OnClick(frame.crafters)
            rarityMenu["Known recipes"][label].pick()
            drain()
        end
        player.professions[165].recipes[709] = learned(82)
        scope("Me and my alts")
        local sameOutput = find("Hunter cap").parent
        sameOutput.scripts.OnClick(sameOutput, "LeftButton")
        assert(opened == 709, "Choose the current character's recipe when another spell makes the same gear")
        player.professions[165].recipes[709] = nil
        assert(find("Hunter cap") and find("Marsh boots") and not find("River boots"))
        scope("Only me")
        assert(find("Marsh boots") and not find("Hunter cap"))
        info[80].bind, bank = 1, true
        frame.compare.scripts.OnClick(frame.compare)
        rarityMenu["Find upgrades by"]["Item level"].pick()
        scope("Me, my alts and guildmates")
        assert(find("Marsh boots") and not find("Hunter cap") and not find("River boots"))
        info[79].bind, info[80].bind, bank = nil, nil, false
        C_PlayerInfo.IsSelfFoundActive = function() return true end
        scope("Me, my alts and guildmates")
        assert(find("Marsh boots") and not find("Hunter cap") and not find("River boots"))
        C_PlayerInfo.IsSelfFoundActive = nil
        player.professions = {}
        scope("Only me")
        assert(find("Open your profession windows"))
        frame.compare.scripts.OnClick(frame.compare)
        rarityMenu["Find upgrades by"].Agility.pick()
        frame.dungeon.scripts.OnClick()
        drain()
        assert(frame.waypoints:IsShown() and not frame.crafters:IsShown() and find("Dungeon guard"))
        addon.CharacterStorage, addon.ProfessionKnowledge, addon.GuildFinder, addon.GuildCrafting, _G.C_TradeSkillUI = nil,nil,nil,nil,nil
        addon.CharacterMail = nil
        print("Verified profession scopes, recipe clicks, queued mail, crafter choices, stat and rarity filters")
    end
    instance = nil
    frame.scripts.OnEvent(frame, "PLAYER_ENTERING_WORLD")
    drain()
    frame.upgrades.scripts.OnClick()
    assert(frame.classPicker.text == "Class · Magicien" and frame.upgrades.text == "Find upgrades")
    extraReads = 0
    frame.upgrades.scripts.OnClick()
    assert(extraReads == 0 and #tasks > 0, "Do not synchronously load an entire zone of gear")
    table.remove(tasks, 1)()
    assert(extraReads > 0 and extraReads <= 12, "Limit native drop reads per batch")
    local partialReads = extraReads
    frame.quest.scripts.OnClick()
    drain()
    assert(extraReads == partialReads, "Changing scope cancels pending area gear comparisons")
    frame.area.scripts.OnClick()
    controller:Close()
    local before = inspected
    drain()
    assert(before == inspected, "Close cancels queued comparisons")
    C_Item.GetItemInfo, C_Item.GetItemInfoInstant, C_Item.IsItemDataCachedByID = nil, nil, nil
    LibQuestieDB.Item.npcDrops = oldDrops
    print("Verified gear targets, alternate sources, delayed item data, filters, metric, ownership and equipment changes")
end

do
    -- Starter-zone enemies have real drops alongside beta copies of raid gear.
    local db = LibQuestieDB
    local npc, object, item, native, inventory = db.Npc, db.Object, db.Item, C_Item, GetInventoryItemID
    local creatures = {[448]="Hogger", [278256]="Super Hogger", [3128]="Kul Tiras Sailor"}
    local eggs = {113768,113769,113770,113771,113772}
    local names = {[7809]="Easter Dress", [6835]="Black Tuxedo Pants", [288927]="Beta ring",
        [289303]="Beta bow", [18821]="Original ring", [9101]="Field boots", [9102]="Boss boots"}
    db.Npc = {
        GetAllIds=function() return {448,278256,3128} end, name=function(id) return creatures[id] end,
        zoneID=function() return 7 end, spawns=function() return {[7]={{35,25}}} end,
    }
    db.Object = {GetAllIds=function() return eggs end, name=function() return "Brightly Colored Egg" end,
        zoneID=function() return 7 end}
    db.Item = {
        GetAllIds=function() return {7809,6835,288927,289303,18821,9101,9102} end,
        name=function(id) return names[id] end,
        npcDrops=function(id)
            if id == 288927 or id == 7809 or id == 18821 then return {3128} end
            if id == 9101 then return {448} end
            if id == 289303 or id == 9102 then return {278256} end
        end,
        objectDrops=function(id) if id == 7809 or id == 6835 then return eggs end end,
    }
    GetInventoryItemID = noop
    C_Item = {
        GetItemCount=function() return 0 end,
        GetItemInfoInstant=function(id) return id,nil,nil,"INVTYPE_FEET",nil,4,2 end,
        GetItemInfo=function(id)
            return names[id],id,2,id==9101 and 8 or 45,id==18821 and 60 or 1,"","",1,"INVTYPE_FEET"
        end,
    }
    local active = addon.LootAvailability.NoblegardenActive
    assert(not active())
    local today = {year=2026,month=12,monthDay=23,hour=12}
    local holiday = {name="Winter Veil"}
    _G.C_DateAndTime = {GetCurrentCalendarTime=function() return today end}
    C_Calendar = {
        GetMonthInfo=function() return {year=2026,month=today.month-1} end,
        GetNumDayEvents=function(offset,day) return offset == 1 and day == today.monthDay and 1 or 0 end,
        GetHolidayInfo=function() return holiday end,
    }
    local original = addon.ForeverDropData[448]
    addon.ForeverDropData[448] = "100 80 40 9101:3"
    controller = addon.QuestLootDrawer.Attach(owner,noop,{lootClassFilter="all"})
    controller:Toggle()
    frame = assert(find(nil,"QuestLoomLootDrawer"))
    drain()
    local function filterLoot(text)
        frame.search:SetText(text)
        frame.search.scripts.OnTextChanged(frame.search,true)
        drain()
    end
    assert(find("Hogger") and not find("Super Hogger") and not find("Brightly Colored Egg"))
    filterLoot("ring")
    assert(find("Original ring") and not find("Beta ring"))
    filterLoot("dress")
    assert(not find("Easter Dress"))
    today = {year=2026,month=4,monthDay=7,hour=9}
    holiday = {name="Noblegarden",startTime={year=2026,month=4,monthDay=7,hour=10},
        endTime={year=2026,month=4,monthDay=7,hour=18}}
    assert(not active())
    today.hour=10
    frame.scripts.OnEvent(frame,"CALENDAR_UPDATE_EVENT_LIST")
    assert(find("Easter Dress") and find("Brightly Colored Egg"))
    local count = 0
    for _,w in ipairs(widgets) do
        if visible(w) and w.text and w.text:find("Brightly Colored Egg") then count=count+1 end
    end
    assert(count==1, "Five egg variants should share one heading")
    filterLoot("")
    frame.upgrades.scripts.OnClick()
    drain()
    assert(find("Field boots") and not find("Easter Dress") and not find("Black Tuxedo Pants"))
    local boots = find("Field boots").parent
    assert(boots.rate.text=="6%")
    boots.scripts.OnEnter(boots)
    assert(GameTooltip.lines[2]=="Forever Drop Tables · 6% · 40 samples")
    boots.scripts.OnLeave(boots)
    frame.waypoints.scripts.OnClick(frame.waypoints)
    rarityMenu["Add all shown (1)"]()
    assert(#addon.GearRoute.List()==1 and addon.GearRoute.Selected(9101))
    assert(addon.GearRoute.List()[1].rate=="6%")
    addon.ForeverDropData[448] = original
    addon.GearRoute.Remove(addon.GearRoute.List())
    frame.upgrades.scripts.OnClick()
    today.hour=18
    frame.scripts.OnEvent(frame,"CALENDAR_UPDATE_EVENT_LIST")
    assert(not active() and not find("Brightly Colored Egg"))
    C_Calendar.GetHolidayInfo=function() error("Unavailable") end
    assert(not active())
    controller:Close()
    drain()
    db.Npc, db.Object, db.Item, C_Item, GetInventoryItemID = npc, object, item, native, inventory
    _G.C_DateAndTime, C_Calendar = nil, nil
    print("Verified beta loot exclusions, seasonal browsing, calendar boundaries and legitimate farming targets")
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
