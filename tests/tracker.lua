-- Synthetic accounts use underscores and a single digit to avoid real BattleTags.
-- UI scenarios share a fake frame tree and drive actual tracker callbacks.
local inventory = {items={},pickups={},byQuest={},bankQuests={},bagsKnown=true}
local addon = {}
assert(loadfile("AuraAccess.lua"))("QuestLoom", addon)
assert(loadfile("MenuStyle.lua"))("QuestLoom", addon)
local bankListener, bankReady
addon.BankWindow = {
    Listen=function(callback) bankListener = callback end,
    GetPersonalPanel=function()
        local bank = _G.BankFrame and _G.BankFrame.BankPanel
        if bankReady and bank and bank:IsVisible() and bank.bankType==Enum.BankType.Character then return bank end
    end,
}
date = os.date
assert(loadfile("QuestItems.lua"))("QuestLoom", addon)
addon.QuestItems.Get = function() return inventory end
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("BankRoute.lua"))("QuestLoom", addon)
assert(loadfile("QuestGold.lua"))("QuestLoom", addon)
assert(loadfile("Gathering.lua"))("QuestLoom", addon)
assert(loadfile("SocialReactions.lua"))("QuestLoom", addon)
assert(loadfile("FishingWeapons.lua"))("QuestLoom", addon)
assert(loadfile("MonsterIcons.lua"))("QuestLoom", addon)
assert(loadfile("MinimapOverlay.lua"))("QuestLoom", addon)
assert(loadfile("DungeonGuides.lua"))("QuestLoom", addon)
assert(loadfile("DungeonRun.lua"))("QuestLoom", addon)
assert(loadfile("DungeonOverlay.lua"))("QuestLoom", addon)
assert(loadfile("GuildPortrait.lua"))("QuestLoom", addon)
assert(loadfile("TrackerMap.lua"))("QuestLoom", addon)
assert(loadfile("PartyProgress.lua"))("QuestLoom", addon)
assert(loadfile("WindowMover.lua"))("QuestLoom", addon)
assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)

local grouped, ctrlDown, inCombat = true, false, false
function IsControlKeyDown() return ctrlDown end
function IsInGroup() return grouped end
function IsInRaid() return false end
function IsInInstance() return false end
function InCombatLockdown() return inCombat end
local roster = {party1 = "TestHunter", party2 = "TestMage", party3 = "TestRogue", party4 = "TestShaman"}
function UnitName(unit) return roster[unit] end
function UnitFullName(unit) return roster[unit] end
function UnitIsConnected(unit) return unit ~= "party4" end
function UnitClass(unit)
    local class = unit == "party1" and "HUNTER" or "MAGE"
    return class, class
end
RAID_CLASS_COLORS = {HUNTER = {r=.65,g=.83,b=.45}, MAGE = {r=.25,g=.77,b=.92}}
Enum = {TooltipDataLineType = {None = 0, QuestPlayer = 1, QuestObjective = 2}}
C_TooltipInfo = {GetQuestPartyProgress = function(id)
    if id ~= 1 then return end
    return {lines = {
        {type=1, leftText="TestHunter"}, {type=2,leftText="5/10 Harpies"},
        {type=1, leftText="TestRogue"}, {type=2,leftText="Not on quest"},
        {type=1, leftText="TestShaman"}, {type=2,leftText="2/10 Harpies"},
    }}
end}
local quests = {{questID=1, title="Shared quest", level=6}, {questID=2, title="Solo quest", level=6}}
C_QuestLog = {
    GetNumQuestLogEntries = function() return #quests, #quests end,
    GetMaxNumQuestsCanAccept = function() return 40 end,
    GetInfo = function(index) return quests[index] end,
    GetNumQuestWatches = function() return #quests end,
    GetQuestIDForQuestWatchIndex = function(index) return quests[index].questID end,
    IsUnitOnQuest = function(unit, id) return unit == "party2" and id == 1 end,
    IsComplete = function(id) return id == 2 end,
    GetQuestObjectives = function() return {{text="1/10 Harpies"}} end,
    GetDistanceSqToQuest = function(id) return id == 1 and 500 ^ 2 or 1200 ^ 2, true end,
}
local entries = addon.PartyProgress.Collect("log", false, {}, {})
assert(#entries == 2 and entries[1].sharedCount == 2)
assert(entries[1].sharedMembers[1].name == "TestHunter" and entries[1].sharedMembers[2].name == "TestMage")
assert(entries[2].sharedMembers == nil)
assert(addon.PartyProgress.SharedCounts({{questID=1}, {questID=2}})[1] == 2)

do
    local original = C_QuestLog.IsUnitOnQuest
    C_QuestLog.IsUnitOnQuest=function(unit) if unit=="party4" then return false end end
    local missing = addon.PartyProgress.MissingQuestCheck()
    assert(missing(1), "Tooltip explicitly names an online player missing this quest")
    assert(not missing(2), "Unknown progress and an offline player must not trigger an offer")
    C_QuestLog.IsUnitOnQuest=function() return true end
    assert(not missing(2), "Already shared with all online members")
    C_QuestLog.IsUnitOnQuest=original
end

local widget = {}
local created, timers = {}, {}
function widget:CreateFontString(_, _, template)
    local label = CreateFrame("FontString", nil, self)
    label.fontTemplate = template
    return label
end
function widget:CreateTexture(_, layer, _, sublevel)
    local texture = CreateFrame("Texture", nil, self)
    texture.layer, texture.sublevel = layer, sublevel
    return texture
end
function widget:CreateLine(_, layer, _, sublevel)
    return self:CreateTexture(nil, layer, nil, sublevel)
end
function widget:SetStartPoint(...) self.startPoint = {...} end
function widget:SetEndPoint(...) self.endPoint = {...} end

function widget:SetBackdrop(backdrop) self.backdrop=backdrop end
function widget:SetBackdropColor(...) self.background={...} end
function widget:SetAlpha(alpha) self.alpha = alpha end
function widget:GetAlpha() return self.alpha or 1 end
function widget:SetClipsChildren(enabled) self.clipped = enabled end
function widget.IsMouseOver(self) return self.mouseOver == true end
function widget:SetColorTexture(...) self.color={...} end
function widget:SetTextColor(...) self.textColor={...} end
function widget:GetThumbTexture() self.thumb = self.thumb or self:CreateTexture(); return self.thumb end
function widget:GetValue() return self.sliderValue or 0 end
function widget:SetValue(value)
    self.sliderValue=value
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value) end
end
function widget:SetText(value)
    self.text = value
    if self.kind == "GameTooltip" then self.lines = {} end
    if self.kind == "EditBox" and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function widget:GetText() return self.text or "" end
function widget:ClearFocus() self.focused = false end
function widget:SetFocus() self.focused = true end
function widget:HasFocus() return self.focused == true end
function widget:HighlightText() self.highlighted = true end
function widget:GetVerticalScroll() return self.scroll or 0 end
function widget:SetNormalTexture(value) self.texture = value end
function widget:SetFontObject(font) self.fontObject = font end
function widget:GetFont()
    local template = self.fontObject or self.fontTemplate
    return "Tracker.ttf", self.fontSize or (template == "GameFontNormalLarge" and 16
        or template == "GameFontHighlightSmall" and 10 or 12), "OUTLINE"
end
function widget:SetFont(path, size, flags)
    assert((path == "Tracker.ttf" or path:match("^Fonts\\")) and flags == "OUTLINE")
    if path == "Fonts\\skurri.ttf" then return false end
    self.fontSize, self.fontPath = size, path
    return true
end
function widget:RegisterForClicks(...) self.clicks = { ... } end
function widget:RegisterEvent(event)
    self.events = self.events or {}
    self.events[event] = true
end
function widget:SetScript(event, action) self.scripts[event] = action end
function widget:GetScript(event) return self.scripts[event] end
function widget:HookScript(event, callback)
    local previous = self.scripts[event]
    self.scripts[event] = function(...)
        if previous then previous(...) end
        callback(...)
    end
end
function widget:SetShown(value)
    if self.visible == not not value then return end
    self.visible = not not value
    local cb = self.scripts[value and "OnShow" or "OnHide"]
    if cb then cb(self) end
end
function widget:Show() self:SetShown(true) end
function widget:Hide() self:SetShown(false) end
function widget:IsShown() return self.visible end
function widget:IsVisible() return self.visible and (not self.parent or self.parent:IsVisible()) end
function widget:SetChecked(value) self.checked = value end
function widget:GetChecked() return self.checked end
function widget:SetVerticalScroll(value) self.scroll = value end
function widget:GetVerticalScroll() return self.scroll or 0 end
function widget:GetHeight() return self.height or 900 end
function widget:GetWidth() return self.width or 1400 end
function widget:SetHeight(value) self.height = value end
function widget:SetWidth(value) self.width = value end
function widget:SetSize(w,h) self:SetWidth(w); self:SetHeight(h) end
function widget:GetEffectiveScale() return self.scale or 1 end
function widget:SetPadding(right, bottom, left, top) self.padding = {right, bottom, left, top} end
function widget:SetPoint(point, ...)
    self.anchor = {point, ...}
    self.anchors = self.anchors or {}
    self.anchors[point] = self.anchor
end
function widget:GetTop() return self.top or self:GetHeight() end
function widget:GetBottom() return self:GetTop() - self:GetHeight() end
function widget:GetLeft() return self.left or 0 end
function widget:GetRight() return self:GetLeft() + self:GetWidth() end
function widget:SetFrameLevel(level) self.frameLevel = level end
function widget:SetFrameStrata(strata) self.strata = strata end
function widget:GetParent() return self.parent end
function widget:GetFrameLevel() return self.frameLevel or 1 end
function widget:SetAllPoints(target) self.allPoints = target or self.parent end
function widget:EnableMouse(enabled) self.mouseEnabled = enabled end
function widget:EnableMouseWheel(enabled) self.wheelEnabled = enabled end
function widget:GetNormalTexture() return self.image or self:CreateTexture() end
widget.GetHighlightTexture = widget.GetNormalTexture
widget.GetPushedTexture = widget.GetNormalTexture
function widget:SetMovable(value) self.movable = value end
function widget:SetResizable(value) self.resizable = value end
function widget:SetUserPlaced(value) self.placed = value end
function widget:StartMoving() assert(self.movable); self.gesture = "move" end
function widget:StartSizing(corner) assert(self.resizable); self.gesture = corner end
function widget:StopMovingOrSizing() self.gesture = nil end
function widget:GetStringHeight() return self.fontSize or 12 end
function widget:GetStringWidth() return self.text and #self.text * 6 or 0 end
function widget:SetTexture(texture) self.texture=texture end
function widget:SetTexCoord(...) self.uv = {...} end
function widget:SetDrawLayer(layer, order) self.layer, self.sublevel = layer, order end
function widget:SetAtlas(atlas) self.atlas = atlas end
function _G.SetPortraitTextureFromCreatureDisplayID(texture, id)
    texture:SetTexture("display-" .. id)
end
local portraitCalls={}
function SetPortraitTexture(texture,unit)
    portraitCalls[unit]=(portraitCalls[unit] or 0)+1
    texture.portraitUnit=unit
end
function widget:SetupMenu(cb) self.menu = cb end
function widget:SetSelectionText(callback) self.selectionText = callback end
function widget:Update()
    self.text = self.selectionText and self.selectionText() or self.text
    if self.Text then self.Text:SetText(self.text) end
end
function widget:GenerateMenu() self.menuGenerations = (self.menuGenerations or 0) + 1 end
function widget:IsMenuOpen() return self.menuOpen == true end
function widget:CloseMenu() self.menuOpen = false end
function widget:SetOwner(owner) self.owner = owner end
function widget:IsOwned(owner) return self.owner == owner end
function widget:AddLine(text) self.lines = self.lines or {}; self.lines[#self.lines+1] = text end
function widget:SetEnabled(value) self.enabled = value end
function widget:SetQuestPartyProgress(id) self.shownQuest = id; self:Show() end
local noop = function() end
function CreateFrame(kind, name, parent, template)
    local frame = setmetatable({kind=kind, name=name, parent=parent, scripts={}, visible=true}, {
        __index = function(_, key)
            return widget[key] or (key:find("^Set") or key == "EnableMouse" or key == "EnableMouseWheel" or key == "EnableKeyboard" or key == "RegisterForDrag"
                or key == "RegisterEvent" or key == "UnregisterAllEvents" or key == "ClearAllPoints") and noop or nil
        end,
    })
    created[#created+1] = frame
    if template == "SecureActionButtonTemplate" then
        frame.attributes = {}
        function frame:SetAttribute(key, value)
            assert(not inCombat, "Cannot edit protected quest actions in combat")
            self.attributes[key] = value
        end
    end
    if kind == "PlayerModel" then
        function frame:ClearModel() self.file, self.zoom, self.unit = nil, nil, nil end
        function frame:SetUnit(unit)
            self.unit, self.file = unit, 98765
            self.scripts.OnModelLoaded(self)
        end
        function frame:GetModelFileID() return self.file end
        function frame:GetDisplayInfo() return self.file and self.creature + 200 end
        function frame:SetPortraitZoom(zoom) self.zoom = zoom end
        function frame:SetCreature(id)
            self.creature, self.calls = id, (self.calls or 0) + 1
            if id == 999 then return end
            self.file = id + 100
            if id == 123 then self.scripts.OnModelLoaded(self) end
        end
    elseif kind == "DropdownButton" then
        frame.Arrow = frame:CreateTexture()
        frame.Text = frame:CreateFontString()
    end
    return frame
end
UIParent = CreateFrame("Frame")
GameTooltip = CreateFrame("GameTooltip")
ObjectiveTrackerFrame = CreateFrame("Frame", "ObjectiveTrackerFrame", UIParent)
function QuestMapFrame_OpenToQuestDetails(id) OpenedQuestID = id end
C_Timer = {
    After = function(_, f) timers[#timers+1] = f end,
    NewTicker = function(_, f) return {Cancel=noop, Tick=f} end,
}
local function flush()
    for _, f in ipairs(timers) do f() end
    timers = {}
end

local function menu()
    local container = {children={},order={},initializers={}}
    function container:AddMenuAcquiredCallback(callback) self.acquire = callback end
    function container:AddMenuReleasedCallback(callback) self.release = callback end
    function container:AddInitializer(init) self.initializers[#self.initializers + 1] = init end
    function container:SetScrollMode(height) self.scrollMode = height end
    function container:SetMaximumWidth(width) self.maximumWidth = width end
    function container:CreateTitle(title)
        self.order[#self.order+1] = "#" .. title
        local child = menu()
        self.children["#" .. title] = child
        return child
    end
    function container:CreateDivider() self.order[#self.order+1]="|" end
    function container:CreatePanel(label, create)
        self.order[#self.order+1] = label
        self.children[label] = { create = create }
    end
    function container:CreateButton(label, action)
        self.order[#self.order+1]=label
        local child = menu()
        child.action = action
        function child.SetEnabled(description, enabled) description.enabled = enabled end
        self.children[label] = child
        return child
    end
    function container:CreateCheckbox(label, state, action, data)
        self.order[#self.order+1]=label
        local item = {selected=function() return state(data) end, click=function() action(data) end,
            SetEnabled=function(description, enabled) description.enabled = enabled end,
            SetTooltip=function(description, callback) description.tooltip = callback end,
            SetSelectionIgnored=function(description) description.selectionIgnored = true end}
        self.children[label] = item
        return item
    end
    function container:CreateRadio(...)
        local item = self:CreateCheckbox(...)
        item.radio = true
        function item.SetShouldRespondIfSubmenu(radio, value) radio.respond = value end
        return setmetatable(item, {__index=menu()})
    end
    return container
end
local context, dungeonChanged, sortChanged, gatheringChanged, mapChanged
local describeConfig
assert(loadfile("SettingsPanel.lua"))("QuestLoom", addon)
addon.SettingsPanel.Init = function(_, build) describeConfig = build end
addon.SettingsPanel.Refresh = nil
addon.SettingsPanel.RefreshTab = function(tab) assert(tab == "Minimap") end
local function ConfigMenu()
    local config = menu()
    assert(describeConfig)(config)
    return config.children
end
function widget:Click() self.scripts.OnClick(self) end
MenuUtil = {CreateContextMenu=function(owner, generator)
    context = menu()
    context.owner = owner
    generator(owner, context)
end}
addon.Terrain = {}
local flightCalls = {changed = 0, list = 0}
local vendorChanges = 0
local bindChanges = 0
local terrainChanged=0
local dungeonChanges=0
local difficultyChanges=0
local automaticFocus
local xpChanges,xpResets=0,0
local saved = {includeDungeonQuests=true, minimapInterests=true, gatheringPins=true,
    partyQuestSort="log", trackerLocked=true, vendorRouting=true}
local function InitManualDetails(state, actions)
    state.trackerDetailRangeMeters = 0
    addon.Tracker.Init(state, actions)
end
_G.Minimap = {GetFrameStrata=function() return "LOW" end}
InitManualDetails(saved, {
    rebuild=noop,skip=noop,
    withdrawBank=function(stop) addon.withdrawn = stop end,
    toggleWaypointAdvice=function()
        saved.routePaused = not saved.routePaused or nil
        addon.Tracker.SetRouteState(not saved.routePaused, {}, nil, {})
    end,
    toggleRouteLock=function() addon.Tracker.routeLock = not addon.Tracker.routeLock and {} or nil end,
    showFlights=function() flightCalls.list=flightCalls.list+1 end,
    flightsChanged=function() flightCalls.changed=flightCalls.changed+1 end,
    vendorRoutingChanged=function() vendorChanges=vendorChanges+1 end,
    hearthstoneBindChanged=function() bindChanges=bindChanges+1 end,
    pauseXP=function() xpChanges=xpChanges+1 end,
    resetXP=function() xpResets=xpResets+1 end,
    getDungeonFocus=function() return automaticFocus or saved.dungeonFocus end,
    dungeonFocusChanged=function(key) saved.dungeonFocus=key dungeonChanges=dungeonChanges+1 end,
    autoDungeonFocusChanged=function()
        automaticFocus=saved.autoDungeonFocus and "wailingcaverns" or nil
    end,
    terrainChanged=function() terrainChanged=terrainChanged+1 end,
    dungeonsChanged=function() dungeonChanged=true end,
    difficultyChanged=function() difficultyChanges=difficultyChanges+1 end,
    sortChanged=function() sortChanged=true end,
    minimapChanged=function() mapChanged=true end,
    gatheringChanged=function() gatheringChanged=true end,
})
flush()
local function Routing(prefix)
    local items = ConfigMenu()["Route Planning"].children
    if not prefix then return items end
    for label, choice in pairs(items) do
        if label==prefix or label:find(prefix .. " · ",1,true)==1 then return choice end
    end
    error("No route option " .. prefix)
end
local function SetNearby(value)
    local nearby = Routing("Nearby")
    if nearby.selected() ~= value then nearby.click() end
    assert(nearby.selected()==value)
end
local summary, returnButton, trackerPanel
for _, frame in ipairs(created) do
    assert(frame.text ~= "Blizzard")
    if frame.name == "QuestLoomTracker" then trackerPanel = frame end
    if frame.kind == "Button" and frame.text == "QuestLoom" then returnButton=frame end
    if frame.kind == "FontString" and frame.visible and frame.text=="Party" then summary=frame end
    assert(not frame.text or not frame.text:find("5/10 Harpies", 1, true), "party objectives should not be inline")
end
assert(summary and summary.visible)
assert(trackerPanel.strata == "BACKGROUND", "The high frame levels of the header map stay below a LOW minimap")
_G.Minimap = nil
local chips=summary.parent.partyChips
assert(chips[1].anchors.TOPLEFT[4] > summary.anchors.TOPLEFT[4] and summary.anchors.TOPLEFT[4] > 0)
assert(#chips==2 and chips[1].label.text:find("TestHunter", 1, true) and chips[1].label.text:find("5/10", 1, true))
assert(chips[2].label.text:find("TestMage", 1, true) and chips[2].label.text:find("On quest", 1, true))
assert(chips[1].portrait.portraitUnit=="party1" and chips[2].portrait.portraitUnit=="party2")
summary.parent.scripts.OnEnter(summary.parent)
assert(GameTooltip.owner == summary.parent and GameTooltip.shownQuest == 1)
summary.parent.scripts.OnClick(summary.parent)
assert(OpenedQuestID == 1)
summary.parent.scripts.OnLeave(summary.parent)
assert(not GameTooltip.visible)
SetNearby(true)
assert(saved.partyNearbyOnly)
local sorts = Routing("Sort")
do
    local hints = {
        ["Quest log order"] = "your quest log",
        ["Route order"] = "several stops",
        ["Nearest first"] = "closest quest waypoints",
        ["XP per minute"] = "quest and kill XP",
        ["Gold per hour"] = "vendor value",
        ["Quest item turn-ins"] = "bank pickup",
        ["Most teammates"] = "party members",
        ["Regional progression"] = "nearby camps",
        ["Easiest first"] = "elites and bosses",
        Completionist = "quests with progress",
    }
    for label, phrase in pairs(hints) do
        local tooltip = {}
        function tooltip:SetText(text) self.title = text end
        function tooltip:AddLine(text, _, _, _, wrap) self.description, self.wrap = text, wrap end
        sorts.children[label].tooltip(tooltip)
        assert(tooltip.title == label and tooltip.wrap and tooltip.description:find(phrase, 1, true), label)
    end
    assert(saved.partyQuestSort == "log" and not saved.completionist and not sortChanged,
        "Hovering over routing choices must not change the route")
end
sorts.children["Easiest first"].click()
assert(saved.partyQuestSort == "difficulty" and not saved.sortThen and sortChanged)
sorts.children["Regional progression"].click()
assert(saved.partyQuestSort == "region" and not saved.sortThen and sortChanged)
sorts.children["Most teammates"].click()
assert(saved.partyQuestSort == "teammates" and sortChanged)
do
    local owner = trackerPanel
    assert(not owner.strategyPicker)
    owner.strategyButton:Click()
    flush()
    local picker = assert(owner.strategyPicker)
    assert(picker:IsShown() and picker.parent == UIParent and picker.background[4] == 1 and picker.mouseEnabled)
    assert(picker.anchor[1] == "TOPRIGHT" and picker.anchor[2] == owner and picker.anchor[3] == "TOPLEFT"
        and picker.anchor[4] < 0, "Start just left of the tracker")
    local drag = picker.dragHeader
    drag.scripts.OnDragStart(drag)
    assert(picker.gesture == "move")
    drag.scripts.OnDragStop(drag)
    assert(drag.detached and not picker.gesture)
    local choices = picker.rows
    assert(choices.items and not choices.items.rank)
    assert(not choices.travel and not choices.areas and not choices.name, "Only current strategies appear in the picker")
    choices.distance:Click()
    assert(saved.partyQuestSort == "teammates" and saved.sortThen[1] == "distance")
    choices.gold:Click()
    local slot = choices.gold.position
    assert(saved.sortThen[2] == "gold" and choices.gold.mark.text == "3." and choices.gold.check:IsShown())
    choices.gold:Click()
    assert(not choices.gold.check:IsShown() and choices.gold.position == slot)
    choices.xp:Click()
    do
        local xp, first = choices.xp, choices.teammates
        local original, changes = picker.actions.sortChanged, 0
        picker.actions.sortChanged = function() changes = changes + 1 end
        local function Start(row)
            row.scripts.OnMouseDown(row, "LeftButton")
            row.scripts.OnDragStart(row)
        end
        Start(choices.gold)
        assert(picker.dragging == choices.gold)
        choices.log.mouseOver = true
        choices.gold.scripts.OnDragStop(choices.gold)
        choices.log.mouseOver = false
        assert(choices.gold.position == 2 and not choices.gold.rank and changes == 0)
        Start(xp)
        first.mouseOver = true
        xp.scripts.OnUpdate(xp)
        assert(picker.dropLine:IsShown() and picker.dropLine.anchor[3] == "TOP" and changes == 0)
        xp.scripts.OnDragStop(xp)
        first.mouseOver = false
        xp:Click() -- A click delivered after the drop must not remove it.
        assert(saved.partyQuestSort == "xp" and table.concat(saved.sortThen, ",") == "teammates,distance")
        assert(changes == 1 and xp.mark.text == "1." and not picker.dropLine:IsShown() and not xp.scripts.OnUpdate)
        Start(xp)
        choices.distance.mouseOver = true
        xp.scripts.OnUpdate(xp)
        assert(picker.dropLine.anchor[3] == "BOTTOM")
        xp.scripts.OnDragStop(xp)
        choices.distance.mouseOver = false
        assert(changes == 2 and saved.partyQuestSort == "teammates" and table.concat(saved.sortThen, ",") == "distance,xp")
        Start(xp)
        xp.scripts.OnDragStop(xp)
        assert(changes == 2 and not picker.dragging and xp.alpha == 1, "Dropping outside cancels")
        Start(xp)
        picker:Hide()
        assert(not xp.scripts.OnUpdate and not picker.dragging and changes == 2)
        picker:Show()
        picker.actions.sortChanged = original
    end
    assert(not choices.distance.up and picker:IsShown())
    assert(owner.recalculate.parent == picker and owner.guildMapButton.parent == owner.summary)
    choices.distance.scripts.OnDragStart(choices.distance)
    choices.teammates.mouseOver = true
    choices.distance.scripts.OnDragStop(choices.distance)
    choices.teammates.mouseOver = false
    choices.distance.scripts.OnMouseDown(choices.distance, "LeftButton")
    assert(saved.partyQuestSort == "distance" and table.concat(saved.sortThen, ",") == "teammates,xp")
    assert(choices.distance.mark.text == "1." and choices.xp.mark.text == "3.")
    choices.distance:Click()
    assert(saved.partyQuestSort == "teammates" and saved.sortThen[1] == "xp")
    assert(choices.distance.position == 1 and not choices.distance.rank)
    choices.distance:Click()
    assert(choices.distance.position == 1 and saved.partyQuestSort == "distance")
    choices.distance:Click()
    picker.done:Click()
    assert(not picker:IsShown())
    Routing("Sort").children["Most teammates"].click()
    owner.strategyButton:Click()
    assert(owner.strategyPicker == picker and picker:IsShown() and drag.detached and choices.teammates.enabled)
    choices.distance:Click()
    assert(saved.partyQuestSort == "distance" and saved.sortThen[1] == "teammates")
    choices.distance:Click()
    drag.reset()
    assert(not drag.detached and picker.anchor[3] == "TOPLEFT")
    choices.teammates:Click()
    picker.scripts.OnEvent(picker, "GLOBAL_MOUSE_DOWN")
    assert(not picker:IsShown())
    assert(saved.partyQuestSort == "teammates" and not saved.sortThen)
end
assert(not trackerPanel.optionsButton)
assert(Routing("Include dungeon quests").tooltip)
Routing("Include dungeon quests").click()
ConfigMenu()["Maps & Waypoints"].children["Show quest pickup and turn-in pins"].click()
assert(not saved.includeDungeonQuests and dungeonChanged and not saved.minimapInterests and mapChanged)
do
    local inventoryChanged
    addon.CharacterStorage = { Listen = function(callback) inventoryChanged = callback end }
    addon.Gathering.Configure(saved)
    addon.FishingWeapons.Init(saved)
    local content = CreateFrame("Frame")
    local editor = ConfigMenu().Gathering.children.Resources.create(content)
    editor:Show()
    assert(editor.slider:GetValue() == 25 and editor.enabled:GetChecked())
    assert(editor.minimumSlider:GetValue() == 0)
    assert(not editor.restore:GetChecked())
    editor.restore:SetChecked(true)
    editor.restore:Click()
    assert(saved.restoreFishingWeapons)
    editor.restore:SetChecked(false)
    editor.restore:Click()
    assert(not saved.restoreFishingWeapons)
    local questing = ConfigMenu()["Bags & Loot"].children
    local chests = questing["Lockboxes and treasure chests"].create(content)
    chests:Show()
    local sound = questing["Play a lockpick sound when in range"]
    assert(not editor.treasureSlider and chests.slider:GetValue() == 100 and sound.selected())
    chests.slider:SetValue(225)
    sound.click()
    assert(saved.treasureRange == 225 and not saved.treasureSound)
    chests.slider:SetValue(0)
    assert(saved.treasureRange == 0 and editor.enabled:GetChecked())
    assert(not editor.selected and not editor.tabs.herb:IsShown() and not next(editor.rows))
    local function skills(herb, ore, fish)
        addon.Gathering.SetProfessions({professions={
            [182]={rank=herb}, [186]={rank=ore}, [356]={rank=fish},
        }})
        inventoryChanged("professions")
    end
    skills(59)
    assert(editor.selected == "herb" and #editor.rows.herb == 30)
    assert(not editor.tabs.ore:IsShown() and not editor.tabs.fish:IsShown())
    local briar, last = editor.rows.herb[5], editor.rows.herb[30]
    assert(briar.id == 2450 and briar.field:IsShown() and briar.rank:GetText() == "70")
    assert(briar.rank.textColor[1] == 1 and editor.rows.herb[4].rank.textColor[1] < 1)
    assert(last.label:GetText() == "Marefoil" and last.field:IsShown())
    assert(content:GetHeight() == editor:GetHeight()
        and content:GetHeight() >= -last.field.anchor[3] + last.field:GetHeight(), "last field fits the scroll child")
    briar.field:SetText("10")
    briar.field.scripts.OnEditFocusLost()
    skills(70)
    assert(briar.rank.textColor[1] < 1 and briar.field:GetText() == "10")
    skills(59, 64, 7)
    assert(briar.rank.textColor[1] == 1 and briar.field:IsShown() and saved.gatheringMinimums[2450] == 10)
    editor.slider:SetValue(100)
    assert(saved.gatheringThreshold == 100)
    editor.enabled:SetChecked(false)
    editor.enabled:Click()
    assert(not saved.gatheringPins)
    editor.enabled:SetChecked(true)
    editor.enabled:Click()
    local bloom = editor.rows.herb[2]
    assert(bloom.id == 2447 and bloom.field:GetText() == "0")
    bloom.field:SetText("20")
    bloom.field.scripts.OnEditFocusLost()
    assert(saved.gatheringMinimums[2447] == 20 and bloom.need:GetText():find("20"))
    bloom.field:SetText("5")
    bloom.field.scripts.OnEscapePressed(bloom.field)
    assert(bloom.field:GetText() == "20")
    local snapshot = {containers={{items={{id=2447,count=10}}}}}
    addon.Gathering.SetInventory({bags=snapshot, bank=snapshot})
    inventoryChanged("inventory")
    assert(bloom.need:GetText():find("Met") and bloom.owned:GetText() == "20")
    editor.minimumSlider:SetValue(25)
    assert(saved.gatheringThreshold == 100 and saved.gatheringDefaultMinimum == 25)
    assert(bloom.need:GetText():find("5") and bloom.field:GetText() == "25")
    assert(briar.field:GetText() == "25" and last.field:GetText() == "25")
    assert(not editor.rows.fish and not editor.rows.ore)
    for _, items in pairs(addon.Gathering.Items) do
        for _, item in ipairs(items) do
            assert(saved.gatheringMinimums[item.id] == 25, "all resources, including unopened tabs")
        end
    end
    bloom.field:SetText("20")
    bloom.field.scripts.OnEditFocusLost()
    editor:Hide()
    addon.Gathering.Configure(saved)
    editor:Show()
    assert(editor.minimumSlider:GetValue() == 25 and bloom.field:GetText() == "20",
        "restoring the editor must not reapply a default over a manual edit")
    editor.tabs.ore:Click()
    assert(not bloom.field:IsShown() and not briar.rank:IsShown() and #editor.rows.ore == 10)
    assert(editor.rows.ore[9].id == 10620 and editor.rows.ore[9].rank:GetText() == "245")
    assert(editor.rows.ore[10].field:IsShown() and editor.rows.ore[10].rank:GetText() == "300")
    assert(editor.rows.ore[10].field:GetText() == "25")
    editor.tabs.fish:Click()
    local fishRows = editor.rows.fish
    assert(#fishRows == 41 and not editor.rows.ore[1].field:IsShown())
    local sagefish = fishRows[4]
    assert(sagefish.id == 21071 and sagefish.field:IsShown() and not sagefish.rank)
    assert(sagefish.field:GetText() == "25")
    editor.minimumSlider:SetValue(0)
    assert(not next(saved.gatheringMinimums) and sagefish.field:GetText() == "0"
        and sagefish.need:GetText() == "—", "zero clears all tabs and their overrides")
    editor.tabs.herb:Click()
    assert(bloom.field:GetText() == "0" and bloom.need:GetText() == "—")
    bloom.field:SetText("20")
    bloom.field.scripts.OnEditFocusLost()
    briar.field:SetText("10")
    briar.field.scripts.OnEditFocusLost()
    editor.tabs.fish:Click()
    sagefish.field:SetText("20")
    assert(sagefish.need:GetText():find("20") and not saved.gatheringMinimums[21071])
    sagefish.field.scripts.OnEscapePressed(sagefish.field)
    assert(sagefish.need:GetText() == "—")
    local fishByID = {}
    for _, row in ipairs(fishRows) do
        assert(not fishByID[row.id] and row.field:IsShown())
        fishByID[row.id] = row
    end
    assert(fishByID[6291].label:GetText() == "Raw Brilliant Smallfish")
    assert(fishByID[251524].label:GetText() == "Whimsyfin")
    assert(fishByID[21153] and fishByID[13422] and fishByID[13755])
    assert(content:GetHeight() >= -fishRows[#fishRows].field.anchor[3] + fishRows[#fishRows].field:GetHeight())
    fishByID[6291].field:SetText("15")
    fishByID[6291].field.scripts.OnEditFocusLost()
    assert(saved.gatheringMinimums[6291] == 15)
    skills(59, 64)
    assert(editor.selected == "herb" and not editor.tabs.fish:IsShown())
    editor.tabs.herb:Click()
    assert(bloom.field:IsShown() and bloom.field:GetText() == "20")
    assert(briar.field:GetText() == "10" and briar.rank:IsShown() and last.field:IsShown())
    bloom.field:SetText("")
    bloom.field.scripts.OnEditFocusLost()
    assert(not saved.gatheringMinimums[2447] and bloom.field:GetText() == "0")
    editor:Hide()
    addon.CharacterStorage = nil
end
ConfigMenu().Gathering.children["Add gathering detours"].click()
assert(saved.gatheringDetours and gatheringChanged)
assert(not ConfigMenu()["Maps & Waypoints"].children["Show gathering areas"])
do
    assert(loadfile("MinimapServices.lua"))("QuestLoom", addon)
    saved.minimapServices = {}
    local mode, writes = "0", 0
    local label = "Keep target nameplate at screen edge (WoW)"
    assert(not ConfigMenu()["Maps & Waypoints"].children[label])
    _G.C_CVar = {
        GetCVar=function(key) assert(key=="nameplateTargetRadialPosition") return mode end,
        SetCVar=function(key, value)
            assert(key=="nameplateTargetRadialPosition" and not inCombat)
            mode, writes = value, writes+1
        end,
    }
    local choices = ConfigMenu()["Maps & Waypoints"].children
    local arrow = choices["Show 3D waypoint arrow"]
    assert(not arrow.selected() and choices["Reset arrow position"])
    arrow.click()
    assert(arrow.selected() and saved.waypointArrow)
    arrow.click()
    assert(not arrow.selected())
    local waypoints = choices["Show waypoints on the world map"]
    assert(waypoints.selected())
    waypoints.click()
    assert(saved.worldMapWaypoints == false and not waypoints.selected())
    waypoints.click()
    assert(waypoints.selected())
    local confirmed = ConfigMenu().Gathering.children["Hide unconfirmed gathering sites on the header map"]
    assert(not confirmed.selected())
    confirmed.click()
    assert(confirmed.selected() and saved.hidePossibleGathering and saved.gatheringPins)
    confirmed.click()
    assert(not confirmed.selected())
    choices.Mailboxes.click()
    assert(choices.Mailboxes.selected() and saved.minimapServices.mailbox)
    choices.Mailboxes.click()
    assert(saved.minimapServices.mailbox == false)
    local trainer, target = choices.Trainers, choices["Show current target"]
    assert(not trainer.selected() and not target.selected())
    trainer.click()
    assert(saved.minimapServices.trainer and not target.selected())
    target.click()
    trainer.click()
    assert(saved.minimapTarget and not trainer.selected() and saved.gatheringPins)
    local radial = choices[label]
    assert(writes==0 and not radial.selected())
    radial.click()
    assert(writes==1 and radial.selected())
    target.click()
    assert(writes==1 and radial.selected(), "only explicit clicks change native preferences")
    inCombat = true
    radial.click()
    inCombat = false
    assert(writes==1)
    radial.click()
    assert(writes==2 and not radial.selected())
    mode = "2"
    radial.click()
    assert(writes==2 and not ConfigMenu()["Maps & Waypoints"].children[label], "preserve all-combat mode")
    _G.C_CVar = nil
end
assert(not returnButton.visible)
addon.Tracker.SetEnabled(false)
assert(returnButton.visible and ObjectiveTrackerFrame.visible)
returnButton.scripts.OnClick(returnButton)
flush()
assert(not returnButton.visible and not ObjectiveTrackerFrame.visible)
grouped = false
addon.Tracker.SetCollapsed(true)
addon.Tracker.SetCollapsed(false)
assert(not summary.visible, "solo tracker must not show stale party names")
print("Verified compact party labels, confirmation-only names, hover, filter/sort, Config, and Blizzard slash-command return")

local tracker, events
for _, f in ipairs(created) do
    if f.name == "QuestLoomTracker" then tracker = f end
    if f.events and f.events.MODIFIER_STATE_CHANGED then events = f end
    assert(not (type(f.texture) == "string" and f.texture:find("LockButton", 1, true) and f.scripts.OnClick), "No frame movement padlock")
end
assert(tracker and events)
do
    assert(_G.BINDING_NAME_QUESTLOOM_TOGGLE_HEADER_MAP == "Toggle QuestLoom header map")
    addon.Tracker.SetCollapsed(true)
    tracker:ToggleHeaderMap()
    assert(not saved.trackerCollapsed and tracker.summary:IsVisible())
    tracker:ToggleHeaderMap()
    assert(not tracker.summary:IsVisible() and tracker.scroll:IsVisible())
    flush()
    assert(not tracker.summary:IsVisible() and tracker.scroll:IsVisible() and tracker.header:IsVisible())
    tracker.collapse:Click()
    assert(tracker.summary:IsVisible() and tracker.scroll:IsVisible())
    local shift, clicked, ticks = tracker.listShift, nil, 0
    local previousKey = _G.IsShiftKeyDown
    _G.IsShiftKeyDown = function() return false end
    addon.Transit = {Mark = function(dock) clicked = dock end, SettingsChanged = function() ticks = ticks + 1 end}
    saved.transitTimers = true
    ConfigMenu().Travel.children["Boat and zeppelin timers"].click()
    assert(ticks == 1 and not saved.transitTimers)
    saved.transitTimers = true
    saved.transitSharing = true
    ConfigMenu().Travel.children["Share timers with guild and group"].click()
    assert(ticks == 2 and not saved.transitSharing and saved.transitTimers)
    local docks = {
        {label="Boat to Southshore", name="Menethil", destination="Southshore", interval="8m 06s", status="Watching for arrival"},
        {label="Boat to Theramore", name="Menethil", destination="Theramore", interval="5m 29s", status="Arrives in ~5s", source="Ride"},
    }
    addon.Tracker.SetTransitRows(docks)
    flush()
    local a, b = unpack(tracker.transitRows)
    assert(tracker.listShift == shift + 68 and a.label.text == docks[1].label and b.timer.text == "Arrives in ~5s")
    assert(a.interval.text == "Every ~8m 06s" and a.timer.text == "Watching for arrival")
    assert(b.interval.text == "Every ~5m 29s")
    a.scripts.OnEnter(a)
    assert(GameTooltip.visible and GameTooltip.text == "Menethil to Southshore" and GameTooltip.lines[1]:find("8m 06s"))
    assert(GameTooltip.lines[2]:find("dock calls") and GameTooltip.lines[3]:find("also click"))
    a:Click()
    assert(clicked == docks[1])
    b:Click()
    assert(clicked == docks[1], "changing a calibrated timer needs Shift")
    _G.IsShiftKeyDown = function() return true end
    b:Click()
    assert(clicked == docks[2])
    docks[1].source, docks[1].status, docks[1].docked = "Manual", "Leaves in ~1m 00s", true
    docks[2].status = "Arrives in ~4s"
    addon.Tracker.SetTransitRows(docks)
    assert(b.timer.text == "Arrives in ~4s" and #timers == 0)
    assert(a.timer.text == "Leaves in ~1m 00s" and a.interval.text == "Every ~8m 06s")
    docks[1].observed, docks[1].stale = "7h ago", true
    a.scripts.OnEnter(a)
    assert(GameTooltip.lines[2]:find("Manual · 7h ago") and GameTooltip.lines[3]:find("shifted"))
    docks[1].observed, docks[1].stale = nil, nil
    docks[1].source, docks[1].status, docks[1].docked = nil, "Watching for arrival", nil
    addon.Tracker.SetTransitRows(docks)
    assert(a.timer.text == "Watching for arrival" and #timers == 0)
    addon.Tracker.SetTransitRows({})
    flush()
    assert(tracker.listShift == shift and not a.visible and not b.visible and not GameTooltip.visible)
    _G.IsShiftKeyDown, addon.Transit = previousKey, nil
end
do
    local priorMap, priorParty = C_Map, addon.PartyPlan
    addon.PartyPlan = nil
    C_Map = {GetBestMapForUnit=function() return 1420 end, GetMapInfo=function(id) return {name="Zone "..id} end}
    assert(loadfile("LibraryBooks.lua"))("QuestLoom", addon)
    local function project(map,x,y) return {mapID=map,x=x,y=y} end
    addon.LibraryBooks.Init({options=saved}, project, noop)
    local questing = ConfigMenu().Questing.children
    local range = questing["Library books"].create(CreateFrame("Frame"))
    range:Show()
    local sound = questing["Play a page-turn sound when in range"]
    assert(range.slider:GetValue() == 100 and not sound.selected())
    range.slider:SetValue(55)
    sound.click()
    assert(saved.bookAlertRange == 55 and saved.bookAlertSound and not saved.treasureSound)
    local automatic = questing["Auto-add books on zone entry"]
    assert(not automatic.selected())
    automatic.click()
    assert(automatic.selected() and addon.LibraryBooks.Selected(79095))
    local route = {}
    addon.LibraryBooks.Insert(route, project(1420,.60,.53))
    addon.Tracker.SetRouteState(true, route, 100, {}, {}, {[route[1]]=100^2})
    flush()
    assert(tracker.focusKind:find("Library book") and tracker.routeDetail.text:find("Brill"))
    local row = tracker.taskRows[1]
    assert(row.visible and row.label.text:find("Primer") and row.detail.text:find("59.4, 52.3"))
    row.scripts.OnEnter(row)
    assert(GameTooltip.lines[1]:find("Brill"))
    automatic.click()
    assert(not automatic.selected() and not addon.LibraryBooks.Selected(79095))
    row.scripts.OnLeave(row)
    addon.Tracker.SetRouteState(false, {}, nil, {})
    C_Map, addon.LibraryBooks, addon.PartyPlan = priorMap, nil, priorParty
    flush()
end
local header = tracker.header
local gripLeft, gripRight = unpack(tracker.resizeGrips)
local function Control(down, key)
    ctrlDown = down
    events.scripts.OnEvent(events, "MODIFIER_STATE_CHANGED", key or "LCTRL", down and 1 or 0)
end
assert(not saved.trackerLocked and tracker.movable and tracker.resizable)
assert(not gripLeft.visible and gripRight.visible)
gripLeft.scripts.OnDragStart(gripLeft)
assert(not tracker.gesture, "The left grip requires Ctrl")
gripRight.scripts.OnDragStart(gripRight)
assert(tracker.gesture == "BOTTOMRIGHT")
gripRight.scripts.OnMouseUp(gripRight, "LeftButton")
assert(saved.trackerWidth and saved.trackerHeight)
header.scripts.OnDragStart(header)
assert(tracker.gesture == "move", "Left-drag the tracker title without Ctrl")
header.scripts.OnMouseUp(header, "LeftButton")
assert(not tracker.gesture and saved.trackerPosition)
addon.Tracker.ResetPosition()
assert(not saved.trackerWidth and not saved.trackerHeight)
assert(not saved.trackerPosition and tracker.anchor[1] == "TOPRIGHT" and tracker.anchor[4] == -24)
Control(true)
assert(gripLeft.visible and gripRight.visible)
header.scripts.OnDragStart(header)
assert(tracker.gesture == "move")
tracker.left, tracker.top = 1010, 765
Control(false)
assert(not tracker.gesture and not tracker.placed and not gripLeft.visible)
assert(saved.trackerPosition[1] == "TOPRIGHT" and saved.trackerPosition[3] == -104 and saved.trackerPosition[4] == -135)
header.scripts.OnDragStop(header) -- Release of Ctrl already committed the gesture.
Control(true, "RCTRL")
gripLeft.scripts.OnDragStart(gripLeft)
assert(tracker.gesture == "BOTTOMLEFT")
tracker.left = 866
tracker:SetSize(430, 355)
gripLeft.scripts.OnDragStop(gripLeft)
flush()
assert(saved.trackerWidth == 430 and saved.trackerHeight == 355)
assert(tracker.content:GetWidth() == 392 and tracker.rows[1]:GetWidth() == 392)
assert(tracker:GetHeight() == 355)
events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
flush()
assert(tracker:GetHeight() == 355, "quest refresh must not change manual height")
do
    local count, capacity = C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetMaxNumQuestsCanAccept
    assert(not tracker.accent and not tracker.header.backdrop and not tracker.header.background)
    assert(tracker.title.text == "Quest Loom: 2/40")
    assert(tracker.collapse.texture:find("ActiveQuestIcon") and tracker.title.anchors.LEFT[2] == tracker.collapse)
    assert(tracker.summary:IsVisible() and tracker.summary.anchors.TOP[2] == tracker.header
        and tracker.summary.anchors.TOP[3] == "BOTTOM")
    local previousHeight = tracker.listHeight
    tracker.collapse:Click()
    assert(not saved.trackerCollapsed and not tracker.summary.visible and tracker.collapse.tooltip == "Show route controls")
    assert(tracker.scroll:IsVisible() and tracker.rows[1]:IsVisible())
    assert(tracker.scroll.anchors.TOPLEFT[5] == 0 and tracker.listHeight == previousHeight + tracker.summaryHeight)
    assert(gripRight:IsVisible() and not tracker.routeLabel:IsVisible() and not tracker.skip)
    tracker.collapse:Click()
    assert(tracker.summary:IsVisible() and tracker.listHeight == previousHeight)
    do
        local oldMap, oldOpen = C_Map, _G.OpenWorldMap
        local zone, opened, reads = 1424, nil, 0
        local discoveries, surveys = {}, 0
        _G.C_MapExplorationInfo = {GetExploredMapTextures = function(id)
            surveys = surveys + 1
            return discoveries[id]
        end}
        discoveries[zone] = {
            {textureWidth=300, textureHeight=265, offsetX=16, offsetY=32, fileDataIDs={41,42,43,44}},
            {textureWidth=32, textureHeight=32, offsetX=64, offsetY=40, fileDataIDs={45}, isShownByMouseOver=true},
        }
        C_Map = { GetBestMapForUnit=function() return zone end,
            GetMapArtLayers=function(id)
                reads = reads + 1
                if id ~= 999 then return {{layerWidth=600,layerHeight=400,tileWidth=256,tileHeight=256}} end
            end,
            GetMapArtLayerTextures=function(id) return {id,2,3,4,5,6} end }
        _G.OpenWorldMap = function(id) opened = id end
        local function Redraw()
            events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
            flush()
        end
        Redraw()
        local map = addon.Tracker.routeMap
        local view, oldCursor = map.viewport, GetCursorPosition
        local wheel = map.wheel
        assert(view.mouseEnabled and view.wheelEnabled and wheel.wheelEnabled and wheel.allPoints == view)
        assert(wheel.mouseEnabled == false and wheel:GetFrameLevel() > map.player:GetFrameLevel()
            and wheel:GetFrameLevel() > map.grips[1]:GetFrameLevel(), "Wheel-only input above the map controls")
        do
            local originalDock, priorScale = addon.WindowMover.HeaderMinimap, view.scale
            local host, mouseX, mouseY = nil, 100, 100
            _G.GetCursorPosition = function() return mouseX, mouseY end
            addon.WindowMover.HeaderMinimap = function(request, outdoors)
                assert(not request or outdoors)
                host = request
                return host ~= nil, true
            end
            view.scale = .5
            map:RefreshMinimap()
            local inset = assert(host)
            local box, toggle = inset.box, inset.toggle
            assert(inset.clipped and box:IsShown() and box.mouseEnabled and not inset.overlay and not toggle.label)
            assert(toggle.texture:find("MinusButton") and toggle.anchor[1]=="BOTTOMLEFT")
            local width, height, zoom, pan = view:GetWidth(), view:GetHeight(), map.zoom, map.panX
            do
                local zoomInset, after, hide = addon.WindowMover.ZoomInset, C_Timer.After
                addon.WindowMover.ZoomInset = function(target, delta)
                    assert(target == inset and delta == -1)
                    return 0
                end
                C_Timer.After = function(_, callback) hide = callback end
                assert(box.wheelEnabled and box:GetFrameLevel() > wheel:GetFrameLevel())
                box.scripts.OnMouseWheel(box, -1)
                assert(hide and map.zoom == zoom and map.panX == pan)
                hide()
                addon.WindowMover.ZoomInset, C_Timer.After = zoomInset, after
            end
            local function Drag(control, dx, dy)
                control.scripts.OnDragStart(control)
                mouseX, mouseY = mouseX+dx, mouseY+dy
                control.scripts.OnUpdate(control)
                control.scripts.OnMouseUp(control)
                assert(not control.scripts.OnUpdate and map.zoom==zoom and map.panX==pan)
            end
            local x, y, size = box.left, box.top, box.size
            Drag(box,25,35)
            assert(math.abs(box.left-x-50)<.01 and math.abs(box.top-y+70)<.01)
            Drag(box.grip,15,-10)
            assert(math.abs(box.size-size-30)<.01 and saved.headerInset.size==box.size)
            Drag(box,1000,1000)
            assert(box.left+box.size<=width and box.top>=0)
            local preference = saved.headerInset.size
            view:SetSize(160,100)
            map:RefreshMinimap()
            assert(box.size<preference and box.left+box.size<=160 and box.top+box.size<=100)
            view:SetSize(width,height)
            toggle.scripts.OnClick(toggle)
            assert(not host and not box:IsShown() and toggle:IsShown() and toggle.texture:find("PlusButton"))
            toggle.scripts.OnClick(toggle)
            assert(host==inset and box:IsShown() and box.size==preference)
            view:Hide()
            assert(not host)
            view:Show()
            assert(host==inset and box.size==preference)
            box.grip.scripts.OnClick(box.grip)
            assert(not saved.headerInset and box.left==x and box.top==y)
            addon.WindowMover.HeaderMinimap, _G.GetCursorPosition, view.scale = originalDock, oldCursor, priorScale
            map:RefreshMinimap()
        end
        do
            local function sample(id)
                return {kind="objective",label="Test",questNames={"Test"},questIDs={id},
                    turnInCount=0,pickupCount=0,possiblePickupCount=0,mapName="Hillsbrad",mapID=zone}
            end
            local a, b, c = sample(1), sample(2), sample(3)
            local stops = {a,b,c}
            a.cityPath, b.cityPath, c.cityPath = "mapped", "pending", "fallback"
            addon.Tracker.SetRouteState(true, stops, 100, {})
            flush()
            local slider = map.rangeSlider
            assert(slider.label:GetText():find("Routing"))
            b.cityPath = "mapped"
            addon.Tracker.SetRouteState(true, stops, 100, {})
            assert(slider.label:GetText():find("ForeverDB 2/2"))
            slider:SetValue(3)
            assert(slider.label:GetText():find("ForeverDB 2/3"))
            a.cityPath, b.cityPath, c.cityPath = nil, nil, nil
            slider:SetValue(2)
            assert(slider.label:GetText() == "Waypoints · 2")
            assert(slider:IsVisible() and slider:GetValue() == 2 and map.stopLimit == 2)
            slider:SetValue(2)
            assert(saved.trackerMapStops == 2 and map.stopLimit == 2)
            addon.Tracker.SetRouteState(true, {a}, 100, {})
            flush()
            assert(slider:GetValue() == 1 and saved.trackerMapStops == 2)
            addon.Tracker.SetRouteState(true, {a,b,c}, 100, {})
            flush()
            assert(slider:GetValue() == 2)
            slider:SetValue(3)
            assert(saved.trackerMapStops == "all" and map.stopLimit == "all")
            slider:SetValue(0)
            assert(saved.trackerMapStops == 0 and map.stopLimit == 0)
            addon.Tracker.SetRouteState(false, {}, nil, {})
            flush()
            assert(not slider:IsVisible())
        end
        assert(map:IsVisible() and map.parent == view and view.parent == tracker.summary and map.art.id == zone and #map.tiles == 6)
        assert(map.player.parent == map and map.tiles[1].parent == map)
        assert(map.player.icon.portraitUnit == "player" and map.player:GetWidth() == 28)
        local function CheckHeading()
            local previous, angle = GetPlayerFacing, 0
            GetPlayerFacing = function() return angle end
            local pin = map.player
            local line = pin.arrow[3]
            for i, tip in ipairs({{0,25}, {-25,0}, {0,-25}, {25,0}}) do
                angle = (i-1) * math.pi / 2
                pin.scripts.OnUpdate(pin)
                assert(line:IsShown() and line.endPoint[2] == pin)
                assert(math.abs(line.endPoint[3]-tip[1]) < .001 and math.abs(line.endPoint[4]-tip[2]) < .001)
                assert(line.startPoint[3]^2 + line.startPoint[4]^2 > 16^2)
            end
            angle = nil
            pin.scripts.OnUpdate(pin)
            assert(not line:IsShown())
            GetPlayerFacing = previous
        end
        CheckHeading()
        local edge = map.overlays[4]
        assert(#map.overlays == 4 and edge.texture == 44 and edge.parent == map and edge.layer == "ARTWORK")
        assert(edge.uv[2] == 44/64 and edge.uv[4] == 9/16)
        assert(math.abs(edge.anchor[4] - 272 * map.tileScale) < .001
            and math.abs(edge.anchor[5] + 288 * map.tileScale) < .001)
        assert(map:GetWidth() == tracker:GetWidth()-24 and tracker.listHeight < previousHeight)
        assert(math.abs(map:GetWidth()/map:GetHeight()-1.5) < .001)
        Redraw()
        assert(reads == 1, "Refreshing quest rows should reuse map art")
        local w, h, listHeight = view:GetWidth(), view:GetHeight(), tracker.listHeight
        view.left, view.top, view.scale = 300, 530, .75
        local x, y = .75, .25
        GetCursorPosition = function()
            return (view.left + w * x) * view.scale, (view.top - h * y) * view.scale
        end
        local function Wheel(delta)
            wheel.scripts.OnMouseWheel(wheel, delta)
            if view.scripts.OnUpdate then view.scripts.OnUpdate(view, .2) end
        end
        assert(ctrlDown)
        view.scripts.OnMouseDown(view, "LeftButton")
        view.scripts.OnClick(view, "LeftButton")
        view.scripts.OnUpdate(view, .2)
        assert(map.zoom == 1.25 and not opened)
        view.scripts.OnMouseDown(view, "RightButton")
        view.scripts.OnClick(view, "RightButton")
        view.scripts.OnUpdate(view, .2)
        assert(map.zoom == 1 and not opened)
        Control(false, "RCTRL")
        Wheel(1)
        assert(surveys == 1 and math.abs(edge:GetWidth() - 44 * map:GetWidth()/600) < .001)
        discoveries[zone][3] = {textureWidth=56, textureHeight=48, offsetX=50, offsetY=80,
            fileDataIDs={46}, isDrawOnTopLayer=true}
        assert(view.events.MAP_EXPLORATION_UPDATED)
        view.scripts.OnEvent(view, "MAP_EXPLORATION_UPDATED")
        assert(surveys == 2 and map.overlays[5].texture == 46 and map.overlays[5].sublevel == 1)
        assert(map.zoom == 1.25 and math.abs(map:GetWidth() - w * map.zoom) < .001
            and math.abs(map:GetHeight() - h * map.zoom) < .001)
        assert(math.abs(map.anchor[4] + map:GetWidth() * x - w * x) < .001
            and math.abs(map.anchor[5] - map:GetHeight() * y + h * y) < .001, "Zoom anchors to the scaled cursor")
        Redraw()
        assert(map.zoom == 1.25 and view:GetWidth() == w and view:GetHeight() == h and tracker.listHeight == listHeight)
        do
            local token = CreateFrame("Button", nil, map)
            map:BindToken(token)
            token.stop, token.diameter = {mapID=zone}, 18
            token.previewX, token.previewY = (map.panX+x)*w, (map.panY+y)*h
            map.tokens, map.tokenCount = {token}, 1
            local toggled, moved
            addon.Tracker.CanMoveDestination = function() return true end
            addon.Tracker.ToggleTokenGlow = function(_, t) toggled = t end
            addon.Tracker.MoveDestination = function(source, id, u, v)
                assert(source == token.stop and id == zone)
                moved = {u, v}
            end
            addon.Tracker.RedrawRouteMap = noop
            x = .75 + 9.1 / w
            assert(not map:CursorToken(), "Outside the circle")
            x = .75 + 8.9 / w
            assert(map:CursorToken() == token, "Hit the outer rim at non-default UI scale and zoom")
            token.scripts.OnMouseDown(token, "LeftButton")
            token.scripts.OnClick(token, "LeftButton")
            assert(toggled == token and not opened and not tracker.mapMaximized)
            local removed
            addon.Tracker.RemoveMapWaypoint = function(stop) removed = stop end
            token.scripts.OnMouseDown(token, "RightButton")
            token.scripts.OnClick(token, "RightButton")
            assert(removed == token.stop and map.zoom == 1.25)
            token.scripts.OnMouseDown(token, "RightButton")
            token.stop = {kind="mapPin", mapKey="replacement"}
            token.scripts.OnClick(token, "RightButton")
            assert(removed ~= token.stop, "A recycled marker must not remove its new waypoint")
            token.stop = removed
            addon.Tracker.RemoveMapWaypoint = nil
            do
                local original, played = addon.SocialReactions.VoicePack
                addon.SocialReactions.VoicePack = function()
                    return {HasNarration = function(id) return id == 855 end,
                        ToggleNarration = function(id) played = id end}
                end
                ctrlDown, token.stop.questID, toggled = true, 855, nil
                token.scripts.OnMouseDown(token, "LeftButton")
                token.scripts.OnClick(token, "LeftButton")
                assert(played == 855 and not toggled and map.zoom == 1.25)
                ctrlDown, token.stop.questID, addon.SocialReactions.VoicePack = false, nil, original
            end
            toggled = nil
            token.scripts.OnMouseDown(token, "LeftButton")
            token.scripts.OnDragStart(token)
            x, y = .4, .7
            view.scripts.OnUpdate(view)
            assert(map.movingToken == token)
            token.scripts.OnDragStop(token)
            token.scripts.OnClick(token, "LeftButton")
            assert(math.abs(moved[1] - (.4 + .1875)/1.25) < .001 and math.abs(moved[2] - (.7 + .0625)/1.25) < .001)
            assert(not toggled and not opened and not map.movingToken)
            x, y, moved = .75, .25, nil
            token.scripts.OnMouseDown(token, "LeftButton")
            token.scripts.OnDragStart(token)
            x = 1.1
            token.scripts.OnDragStop(token)
            assert(not moved, "Dropping outside cancels")
            -- A viewport press on the rim must grab the pin even when the
            -- native drag callbacks are missing or arrive after mouse-up.
            x, y = .75 + 8.9/w, .25
            view.scripts.OnMouseDown(view, "LeftButton")
            x, y = .52, .38
            assert(view.scripts.OnUpdate, "Track a pin press even when the viewport receives it")
            view.scripts.OnUpdate(view, .01)
            assert(map.movingToken == token and math.abs(map.panX-.1875)<.001)
            assert(math.abs(token.anchor[4] - (map.panX+x)*w) < .001
                and math.abs(token.anchor[5] + (map.panY+y)*h) < .001)
            view.scripts.OnMouseUp(view, "LeftButton")
            assert(moved and math.abs(moved[1] - (.52 + .1875)/1.25) < .001 and not map.movingToken)
            moved = nil
            view.scripts.OnDragStop(view)
            view.scripts.OnClick(view, "LeftButton")
            assert(not moved and not opened and not toggled and not view.scripts.OnUpdate)
            x, y = .75, .25
            token.scripts.OnMouseDown(token, "LeftButton")
            x = .75 + 1/w
            token.scripts.OnMouseUp(token, "LeftButton")
            token.scripts.OnClick(token, "LeftButton")
            assert(not moved and toggled == token and not view.scripts.OnUpdate, "Small motion still clicks")
            toggled = nil
            token.scripts.OnMouseDown(token, "LeftButton")
            x = .45
            token.scripts.OnMouseUp(token, "LeftButton")
            token.scripts.OnClick(token, "LeftButton")
            assert(moved and not toggled and math.abs(moved[1] - (.45 + .1875)/1.25) < .001, "Fast drop between frames")
            local down = _G.IsMouseButtonDown
            _G.IsMouseButtonDown = function(button) assert(button == "LeftButton") return false end
            x, moved = .75, nil
            token.scripts.OnMouseDown(token, "LeftButton")
            token.scripts.OnDragStart(token)
            x = .6
            view.scripts.OnUpdate(view, .01)
            _G.IsMouseButtonDown = down
            assert(moved and not map.movingToken and not view.scripts.OnUpdate, "A missed release cannot leave the pin attached")
            -- A drag starting on a number must never become a terrain pan.
            local panX, panY = map.panX, map.panY
            addon.Tracker.CanMoveDestination = function() return false end
            moved, x, y = nil, .75, .25
            token.scripts.OnMouseDown(token, "LeftButton")
            token.scripts.OnDragStart(token)
            x, y = .35, .6
            view.scripts.OnUpdate(view, .01)
            token.scripts.OnDragStop(token)
            assert(not moved and map.panX == panX and map.panY == panY, "Fixed pins must not pan the map")
            addon.Tracker.CanMoveDestination = function() return true end
            x, y = .75, .25
            Control(true, "LCTRL")
            token.scripts.OnMouseDown(token, "LeftButton")
            x, y = .3, .7
            view.scripts.OnMouseDown(view, "LeftButton")
            view.scripts.OnDragStart(view)
            view.scripts.OnDragStop(view)
            Control(false, "LCTRL")
            assert(moved and map.panX == panX and map.panY == panY, "The original pin press wins over map input")
            -- WoW includes the button's hit insets when a scaled position
            -- rounds just outside the mathematical circle.
            moved, x, y = nil, .75 + 9.5/w, .25
            token.mouseOver = true
            view.scripts.OnMouseDown(view, "LeftButton")
            token.mouseOver = false
            view.scripts.OnDragStart(view)
            x, y = .5, .55
            view.scripts.OnDragStop(view)
            assert(moved and map.panX == panX and map.panY == panY, "The clickable rim also grabs the pin")
            x, y = .75, .25
            map.tokens, map.tokenCount = nil, nil
            addon.Tracker.CanMoveDestination, addon.Tracker.MoveDestination = nil, nil
            addon.Tracker.ToggleTokenGlow, addon.Tracker.RedrawRouteMap = nil, nil
        end
        view.scripts.OnMouseDown(view, "LeftButton")
        view.scripts.OnDragStart(view)
        x, y = x + .1, y - .1
        view.scripts.OnUpdate(view)
        assert(math.abs(map.panX - .0875) < .001 and math.abs(map.panY - .1625) < .001)
        x, y = -1, 2
        view.scripts.OnDragStop(view)
        view:Click()
        assert(not opened and not tracker.mapMaximized and not view.scripts.OnUpdate and map.panX == .25 and map.panY == 0,
            "Drag ends at the map edges without opening the world map")
        do
            local exists = UnitExists
            UnitExists = function(unit) return unit == "player" or roster[unit] ~= nil end
            C_Map.GetPlayerMapPosition = function(id, unit)
                assert(id == zone)
                if unit == "party1" then return {GetXY=function() return .35,.53 end} end
                if unit == "party2" then return {GetXY=function() return 0,0 end} end
                if unit == "party3" then return {GetXY=function() return .5,.5 end} end
                if unit == "party4" then return {GetXY=function() return .55,.66 end} end
            end
            map:TrackUnits(.5, .5)
            do
                local zoom, left, top = map.zoom, map.panX, map.panY
                map:FocusWaypoint({mapID=zone, x=.4, y=.6})
                local first = table.remove(timers)
                map:FocusWaypoint({mapID=zone, x=.7, y=.3})
                local second = table.remove(timers)
                map:TrackUnits(.5,.5)
                first()
                assert(math.abs((map.panX+.5)/map.zoom-.7)<.001 and math.abs((map.panY+.5)/map.zoom-.3)<.001)
                assert(map.playerX == .5 and map.playerY == .5 and not map.scripts.OnUpdate)
                second()
                assert(map.zoom == zoom and map.panX == left and map.panY == top)
                map:TrackUnits(.5,.5)
            end
            local teammate = map.party.party1
            assert(not teammate.arrow)
            assert(teammate:IsShown() and teammate.icon.portraitUnit == "party1" and teammate:GetWidth() == 20)
            assert(math.abs(teammate.anchor[4] - map:GetWidth() * .35) < .001)
            assert(map.party.party3.icon.portraitUnit == "party3"
                and map.party.party3.anchor[4] == map:GetWidth() * .5 + 32, "Stacked teammate clears the player")
            assert(not map.party.party2 and not map.party.party4, "No origin or offline teammate pins")
            local before = portraitCalls.party1
            map:TrackUnits(.5, .5)
            assert(portraitCalls.party1 == before, "Position updates reuse portraits")
            view.scripts.OnEvent(view, "GROUP_ROSTER_UPDATE")
            map:TrackUnits(.5,.5)
            assert(portraitCalls.party1 == before + 1)
            C_Map.GetPlayerMapPosition, UnitExists = nil, exists
            x, y = .5, .5
            view.scripts.OnMouseDown(view, "LeftButton")
            view.scripts.OnDragStart(view)
            assert(not map.scripts.OnUpdate, "Taking hold cancels a return immediately")
            view.scripts.OnDragStop(view)
            map.scripts.OnUpdate(map, 1)
            assert(map.panX == .25 and map.panY == 0)
            map.scripts.OnUpdate(map, .04)
            assert(map.panX > .125 and map.panX < .25 and map.panY > 0 and map.panY < .125)
            for _ = 1, 20 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            assert(not map.scripts.OnUpdate and map.panX == .125 and map.panY == .125,
                "After release the visible player eases to the viewport center")
            map:TrackUnits(.95, .5)
            CheckHeading()
            assert(not map.scripts.OnUpdate and not teammate:IsShown(), "Stay put when the player is outside the view")
            assert(view.events.PLAYER_DEAD and view.events.PLAYER_ALIVE)
            view.scripts.OnEvent(view, "PLAYER_DEAD")
            map.scripts.OnUpdate(map, .04)
            assert(map.panX > .125 and map.panX < .25 and map.zoom == 1.25,
                "Death starts a smooth return to an offscreen player without the drag delay")
            local function finishPan()
                for _ = 1, 20 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
                assert(not map.scripts.OnUpdate)
            end
            finishPan()
            assert(map.panX == .25 and map.panY == .125, "Respect the map edge on death")
            map:TrackUnits(.05, .5)
            assert(not map.scripts.OnUpdate, "The forced return only lasts for one pan")
            local oldGhost = UnitIsGhost
            UnitIsGhost = function() return true end
            view.scripts.OnEvent(view, "PLAYER_ALIVE")
            map:TrackUnits(nil, nil)
            map:TrackUnits(.05, .5)
            finishPan()
            assert(map.panX == 0, "Follow the released spirit when its position becomes available")
            UnitIsGhost = function() return false end
            view.scripts.OnEvent(view, "PLAYER_ALIVE")
            UnitIsGhost = oldGhost
            map:TrackUnits(.95, .5)
            assert(not map.scripts.OnUpdate, "An ordinary login or resurrection leaves browsing alone")
            view.scripts.OnEvent(view, "PLAYER_DEAD")
            view.scripts.OnMouseDown(view, "LeftButton")
            view.scripts.OnDragStart(view)
            view.scripts.OnDragStop(view)
            map:TrackUnits(.95, .5)
            assert(not map.scripts.OnUpdate, "Dragging interrupts the death pan")
            map:TrackUnits(nil, nil)
        end
        x, y = .5, .5
        do
            assert(loadfile("MinimapTiles.lua"))("QuestLoom", addon)
            assert(loadfile("InteriorTiles.lua"))("QuestLoom", addon)
            assert(loadfile("GroundPaths.lua"))("QuestLoom", addon)
            Enum.UIMapType = {Zone=3}
            C_Map.GetMapInfo = function() return {mapType=3} end
            local cityMap = addon.CreateRouteMap(tracker.summary)
            for _, city in ipairs({
                {1453,0,-8830,640,204413}, {1454,1,1540,-4400,208333},
                {1456,1,-1275,100,207936}, {1457,1,9950,2200,207727},
            }) do
                addon.GroundPaths.Init(function(_, u, v)
                    return {continentID=city[2], worldX=city[3]+(.5-v)*800, worldY=city[4]+(.5-u)*1200}
                end)
                local art = {}
                for k,v in pairs(map.art) do art[k]=v end
                art.id = city[1]
                for zoom=1,2 do
                    cityMap:Fit(art, map.tileScale, {zoom=zoom, x=.5, y=.5})
                    local center
                    for i=1,cityMap.terrain.used do
                        local tile = cityMap.terrain[i]
                        local dx = cityMap:GetWidth()/2-tile.anchor[4]
                        local dy = cityMap:GetHeight()/2+tile.anchor[5]
                        if dx>=0 and dx<tile:GetWidth() and dy>=0 and dy<tile:GetHeight() then center=tile end
                    end
                    assert(center and center.texture==city[5] and center.alpha==1, "City terrain "..city[1])
                end
            end
            cityMap:Fit(map.art, map.tileScale)
            assert(cityMap.terrain.used==0)
            do
                local original, position = addon.QuestieLocations, UnitPosition
                addon.QuestieLocations = {DungeonLabel=function(key) return key end, Provider=noop, HasProvider=noop}
                assert(loadfile("DungeonTiles.lua"))("QuestLoom", addon)
                assert(loadfile("DungeonSpawns.lua"))("QuestLoom", addon)
                local art = {}
                for k,v in pairs(map.art) do art[k]=v end
                art.id = 1413
                cityMap:Fit(art, map.tileScale, {zoom=16, x=.46, y=.365})
                local frame = cityMap.viewport
                frame.left, frame.top, frame.scale = view.left, view.top, view.scale
                frame.scripts.OnMouseWheel(frame, 1)
                local dungeon = assert(cityMap.dungeonView)
                local inner = dungeon.viewport
                inner.left, inner.top, inner.scale = view.left, view.top, view.scale
                assert(not cityMap:IsVisible() and dungeon:IsVisible() and dungeon.art.dungeon.instance==43)
                assert(dungeon.interior.used==50 and dungeon.terrain.used==0 and not dungeon.player:IsShown())
                local width = dungeon.interior[1]:GetWidth()
                assert(not cityMap.wheel:IsShown() and dungeon.wheel:IsVisible())
                frame.scripts.OnMouseWheel(frame, 1)
                inner.scripts.OnUpdate(inner,.2)
                assert(dungeon.zoom==1.25 and math.abs(dungeon.interior[1]:GetWidth()-width*1.25)<.001)
                local instance = 43
                UnitPosition = function(unit)
                    if unit=="player" then return -163, 132, -72, instance end
                    if unit=="party1" then return -140, 100, -72, instance end
                end
                dungeon:RefreshDungeon()
                assert(dungeon.player:IsShown() and dungeon.playerX > .44 and dungeon.playerX < .46)
                assert(dungeon.party.party1:IsShown())
                do
                    local finder, clock, token = addon.GuildFinder, _G.GetTime, _G.UnitTokenFromGUID
                    _G.GetTime = function() return 1 end
                    _G.UnitTokenFromGUID = function(id) return id end
                    addon.GuildFinder = {GuildRoster=function() return "Guild", {
                        {online=true, identityGUID="party1", name="Party"},
                        {online=true, identityGUID="target", name="Scout"},
                    } end}
                    local originalPosition = UnitPosition
                    UnitPosition = function(unit)
                        if unit=="target" then return -140, 80, -72, instance end
                        return originalPosition(unit)
                    end
                    cityMap.showGuild = true
                    dungeon:RefreshDungeon()
                    assert(dungeon.guildPins[1].point.member.name=="Scout" and not dungeon.guildPins[2],
                        "Live guild positions never duplicate a visible party pin")
                    cityMap.showGuild = false
                    cityMap:RefreshGuild()
                    assert(not dungeon.guildPins[1]:IsShown())
                    addon.GuildFinder, _G.GetTime, _G.UnitTokenFromGUID = finder, clock, token
                    UnitPosition = originalPosition
                end
                instance = 0
                dungeon:RefreshDungeon()
                assert(not dungeon.party.party1:IsShown())
                assert(not dungeon.player:IsShown(), "No outside player on a dungeon preview")
                local wasInside = IsInInstance
                IsInInstance = function() return true, "party" end
                frame.scripts.OnMouseWheel(frame, -8)
                dungeon.wheel.scripts.OnMouseWheel(dungeon.wheel, -1)
                inner.scripts.OnUpdate(inner,.2)
                assert(dungeon.zoom==1 and dungeon:IsVisible() and not cityMap.wheel:IsShown(),
                    "Fast scrolling stops at the full dungeon even without a player position")
                inner.scripts.OnMouseWheel(inner, -1)
                assert(dungeon:IsVisible() and not inner.scripts.OnUpdate)
                IsInInstance = wasInside
                inner.scripts.OnMouseWheel(inner, -3)
                assert(not inner:IsShown() and cityMap:IsVisible() and cityMap.zoom==16 and cityMap.wheel:IsVisible())
                do
                    local share, pins, complete, ctrl = addon.PartyShare, addon.PartyWaypoints, C_QuestLog.IsComplete, ctrlDown
                    local ready, calls, pings = false, 0, 0
                    ctrlDown = false
                    local provider = {bossItems={[11520]={}, [11519]={}, [11518]={}}}
                    addon.QuestieLocations.Provider = function() return provider end
                    addon.PartyShare = {DungeonQuests=function(key)
                        assert(key=="ragefirechasm")
                        calls = calls+1
                        return {{id=5761, title="Slaying the Beast"}}
                    end}
                    C_QuestLog.IsComplete = function() return ready end
                    addon.QuestieLocations.QuestLootUnits = function(id, action)
                        assert(id==5761)
                        return {{kind=1, id=action=="objective" and 11520 or 3216}}
                    end
                    addon.PartyWaypoints = {Add=function() return false end}
                    addon.DungeonOverlay.Alert = function() pings=pings+1 end
                    addon.DungeonOverlay.DrawPing = function() end
                    cityMap:ShowDungeon("ragefirechasm")
                    dungeon:RefreshDungeon()
                    local site
                    for _, pin in ipairs(dungeon.sitePins) do
                        if pin:IsShown() and pin.point.npcID == 11520 then site = pin break end
                    end
                    assert(calls==1 and not dungeon.player:IsShown() and site.point.npcID==11520)
                    assert(site.point.target.index==1 and site.point.detail:find("Slaying the Beast"))
                    assert(dungeon.sitePins[1].point.boss and dungeon.sitePins[5]:IsShown())
                    dungeon.wheel.scripts.OnMouseWheel(dungeon.wheel,1)
                    inner.scripts.OnUpdate(inner,.2)
                    assert(dungeon.zoom==1.25 and cityMap.zoom==16 and calls==1)
                    dungeon.wheel.scripts.OnMouseWheel(dungeon.wheel,-1)
                    inner.scripts.OnUpdate(inner,.2)
                    assert(dungeon.zoom==1 and inner:IsShown())
                    dungeon.wheel.scripts.OnMouseWheel(dungeon.wheel,1)
                    inner.scripts.OnUpdate(inner,.2)
                    inner.scripts.OnMouseDown(inner,"LeftButton")
                    inner.scripts.OnClick(inner,"LeftButton")
                    local token = dungeon.tokens[1]
                    assert(pings==1 and token.stop.dungeonInstance==389 and not token.stop.mapID)
                    assert(math.abs(token.stop.x-.5)<.001 and math.abs(token.stop.y-.5)<.001)
                    token.scripts.OnMouseDown(token,"LeftButton")
                    x = .75
                    token.scripts.OnDragStart(token)
                    token.scripts.OnDragStop(token)
                    token.scripts.OnClick(token,"LeftButton")
                    assert(dungeon.tokenCount==1 and math.abs(token.stop.x-.7)<.001)
                    token.scripts.OnMouseDown(token,"RightButton")
                    token.scripts.OnClick(token,"RightButton")
                    assert(inner:IsShown() and dungeon.tokenCount==0)
                    x = .5
                    site.mouseOver = true
                    inner.scripts.OnMouseDown(inner,"LeftButton")
                    inner.scripts.OnClick(inner,"LeftButton")
                    site.mouseOver = false
                    assert(token.stop.x==site.point.x and token.stop.label==site.point.label)
                    token.scripts.OnMouseDown(token,"RightButton")
                    token.scripts.OnClick(token,"RightButton")
                    addon.DungeonOverlay.SetShared({{dungeonInstance=43,x=.7,y=.6}, {dungeonInstance=389,x=.3,y=.4}})
                    dungeon:RefreshDungeon()
                    assert(dungeon.tokenCount==1 and token.stop.dungeonInstance==389)
                    addon.DungeonOverlay.SetShared({})
                    ready = true
                    inner.scripts.OnEvent(inner,"QUEST_LOG_UPDATE")
                    dungeon:RefreshDungeon()
                    assert(dungeon.tokenCount==0 and calls==2 and not site.point.target, "No outdoor hand-in on an instance floor")
                    local clock, alt, plan = _G.GetTime, _G.IsAltKeyDown, addon.PartyPlan
                    _G.GetTime = function() return 42 end
                    _G.IsAltKeyDown = function() return true end
                    addon.PartyPlan = {SharingWaypoints=noop}
                    provider.Npc = {name=function(id) return "Boss "..id end}
                    provider.dungeonEncounters = {[389]={{n={11518}}, {n={11519}}, {n={11520}}}}
                    addon.DungeonRun.Enter({},"ragefirechasm")
                    dungeon:RefreshDungeon()
                    assert(dungeon.caption.text:find("Bosses 0/3") and dungeon.fog.used>0)
                    assert(not dungeon.caption.text:find("Alt-click",1,true))
                    inner.scripts.OnMouseDown(inner,"LeftButton")
                    inner.scripts.OnClick(inner,"LeftButton")
                    assert(not dungeon.player:IsShown() and dungeon.tokenCount==1)
                    token.scripts.OnMouseDown(token,"RightButton")
                    token.scripts.OnClick(token,"RightButton")
                    addon.DungeonRun.Arrive()
                    dungeon:RefreshDungeon()
                    assert(dungeon.player:IsShown() and dungeon.player.estimate:IsShown() and dungeon.tokenCount==0)
                    assert(dungeon.fog.used>40 and dungeon.caption.text:find("Entrance estimate",1,true))
                    do
                        local getPosition, minimap, cvar = addon.DungeonRun.Position, _G.C_Minimap, _G.GetCVar
                        local dock = addon.WindowMover.HeaderMinimap
                        addon.WindowMover.HeaderMinimap = function(host) return host ~= nil end
                        _G.GetCVar = function() return "0" end
                        _G.C_Minimap = {GetViewRadius=function() return 60*dungeon.art.dungeon.width/dungeon:GetWidth() end}
                        dungeon:RefreshDungeon()
                        assert(not cityMap.nearby.overlay, "Never align native terrain to an estimated position")
                        assert(cityMap.nearby.box:IsShown(), "Inset blocks waypoint clicks on the underlying terrain")
                        addon.DungeonRun.Position = function(unit)
                            if unit == "player" then return .5,.5 end
                        end
                        dungeon:RefreshDungeon()
                        assert(cityMap.nearby.overlay and math.abs(cityMap.nearby.displaySize-120)<.01)
                        assert(not cityMap.nearby.box:IsShown(), "Aligned overlay passes clicks to the map")
                        _G.GetCVar = function() return "1" end
                        dungeon:RefreshDungeon()
                        assert(not cityMap.nearby.overlay, "Rotating terrain needs a separate inset")
                        addon.DungeonRun.Position, _G.C_Minimap, _G.GetCVar = getPosition, minimap, cvar
                        addon.WindowMover.HeaderMinimap = dock
                    end
                    addon.DungeonRun.Encounter("BOSS_KILL",77,"Boss 11520")
                    dungeon:RefreshDungeon()
                    for _, pin in ipairs(dungeon.sitePins) do
                        if pin:IsShown() and pin.point.npcID == 11520 then site = pin break end
                    end
                    assert(dungeon.caption.text:find("Bosses 1/3") and site.point.defeated)
                    assert(site.serviceIcon.texture:find("ReadyCheck-Ready",1,true))
                    addon.DungeonRun.Enter({},nil)
                    dungeon:RefreshDungeon()
                    assert(dungeon.fog.used==0 and not site.point.defeated)
                    _G.GetTime, _G.IsAltKeyDown, addon.PartyPlan = clock, alt, plan
                    addon.QuestieLocations.Provider = noop
                    addon.PartyShare, addon.PartyWaypoints, C_QuestLog.IsComplete, ctrlDown = share, pins, complete, ctrl
                end
                for key in pairs(addon.DungeonGuides) do
                    cityMap:ShowDungeon(key)
                    assert(dungeon.art.dungeon == addon.DungeonTiles[key] and dungeon:IsVisible(), key)
                    assert(dungeon.interior.used + dungeon.terrain.used > 0, key)
                end
                cityMap:ShowDungeon("blackrockdepths")
                local oldShift = _G.IsShiftKeyDown
                _G.IsShiftKeyDown = function() return true end
                inner.scripts.OnClick(inner, "LeftButton")
                _G.IsShiftKeyDown = oldShift
                assert(dungeon.art.dungeon.instance==229 and dungeon.alternate=="blackrockdepths")
                inner.scripts.OnClick(inner, "RightButton")
                assert(not inner:IsShown() and cityMap:IsVisible())
                local tile = dungeon.terrain[1]
                tile.SetTexture = function() return false end
                cityMap:ShowDungeon("alcazprison")
                assert(cityMap:IsVisible() and not inner:IsShown(), "Keep the entrance when no dungeon tiles load")
                tile.SetTexture = nil
                local savedArea, beforeReads, beforeSurveys = tracker.currentArea, reads, surveys
                tracker.currentArea = "wailingcaverns"
                addon.Tracker.LayoutRouteMap(25)
                assert(map.dungeonView:IsVisible() and map.dungeonView.art.dungeon.instance==43)
                map:ShowDungeon(nil)
                addon.Tracker.LayoutRouteMap(25)
                assert(map:IsVisible() and map.art.id==1413, "Keep the entrance open across refreshes")
                do
                    local plan, clock, now = addon.PartyPlan, _G.GetTime, 10
                    _G.GetTime = function() return now end
                    local originalMap = addon.Tracker.routeMap
                    cityMap.sizeButton, cityMap.grips = originalMap.sizeButton, originalMap.grips
                    addon.Tracker.routeMap = cityMap
                    local db, settings = {}, {areas={[1454]=true}, dungeonFocus=false}
                    addon.DungeonRun.Enter(db,"ragefirechasm")
                    tracker.currentArea = "ragefirechasm"
                    addon.Tracker.LayoutRouteMap(25)
                    local floor = cityMap.dungeonView
                    assert(floor:IsVisible() and floor.art.dungeon.instance==389)
                    addon.PartyPlan = {RouteOptions=function() return settings end}
                    addon.Tracker.LayoutRouteMap(25)
                    assert(floor:IsVisible() and not cityMap:IsVisible(), "A party hand-in in Orgrimmar must not close Ragefire Chasm")
                    tracker.currentArea = 1454
                    addon.Tracker.LayoutRouteMap(25)
                    assert(floor:IsVisible() and floor.art.dungeon.instance==389, "Keep the run through a stale outdoor area update")
                    local after, pending = C_Timer.After
                    C_Timer.After = function(_, f) pending=f end
                    for _=1,5 do
                        now = now+.55
                        floor:Zoom(-1)
                    end
                    assert(floor:IsVisible() and not pending, "Slow scrolling stays at the full floor")
                    now = now+1
                    for _=1,4 do
                        now = now+.08
                        floor:Zoom(-1)
                    end
                    assert(pending and cityMap:IsVisible() and not floor:IsVisible() and cityMap.returnHint:IsVisible())
                    addon.Tracker.LayoutRouteMap(25)
                    assert(cityMap:IsVisible(), "Allow an intentional look outside through a party refresh")
                    now = now+3
                    cityMap:Zoom(1)
                    now = now+2.1
                    pending()
                    assert(cityMap:IsVisible(), "Keep the outdoor map while zooming")
                    addon.PartyPlan.SharingWaypoints = noop
                    local getPosition, connected = addon.DungeonPosition, UnitIsConnected
                    addon.DungeonPosition = function(unit) if unit=="player" then return .35,.6 end end
                    UnitIsConnected = function() return false end
                    now = now+5.1
                    addon.DungeonRun.Tick()
                    addon.DungeonPosition, UnitIsConnected = getPosition, connected
                    pending()
                    assert(floor:IsVisible() and not cityMap:IsVisible() and floor.zoom>=2)
                    assert(math.abs(.35*floor.zoom-floor.panX-.5)<.001 and math.abs(.6*floor.zoom-floor.panY-.5)<.001)
                    assert(not cityMap.returnHint:IsShown())
                    now = now+61
                    cityMap:ShowDungeon(nil)
                    cityMap.viewport.scripts.OnClick(cityMap.viewport, "RightButton")
                    assert(floor:IsVisible() and floor.player.estimate:IsShown(), "Right-click keeps the last known location")
                    cityMap:ShowDungeon(nil)
                    addon.DungeonRun.Enter(db,nil)
                    addon.Tracker.LayoutRouteMap(25)
                    now = now+6
                    pending()
                    assert(cityMap:IsVisible() and cityMap.art.id==1454 and not floor:IsVisible(), "Resume the party area on exit")
                    C_Timer.After, addon.Tracker.routeMap = after, originalMap
                    addon.PartyPlan, _G.GetTime = plan, clock
                end
                tracker.currentArea = savedArea
                addon.Tracker.LayoutRouteMap(25)
                assert(map:IsVisible() and not map.dungeonView:IsVisible())
                reads, surveys = beforeReads, beforeSurveys
                addon.QuestieLocations, UnitPosition = original, position
            end
            -- Center this six by four tile zone on the corner of map32_27.
            addon.GroundPaths.Init(function(_, u, v)
                return {continentID=0, worldX=(7-4*v)*1600/3, worldY=(3-6*u)*1600/3}
            end)
            view.scripts.OnClick(view, "RightButton")
            local pool = map.terrain
            assert(#pool == 0)
            local normal = map.art
            map.art = {id=1458}
            map:TrackUnits(nil,nil)
            assert(map.zoom==1 and map.interior.used>100 and not map.interior.shade)
            for i=1,map.interior.used do
                assert(map.interior[i].texture~=7755931, "Omit the ruins above Undercity")
            end
            do
                local here = {mapID=1458, continentID=0, worldX=1647.72, worldY=239.83,
                    elevation=62, elevationMap=0}
                map:TrackUnits(.5,.5,here)
                assert(map.aboveUndercity and map.interior.used==0, "Keep the ruins above the city")
                here.elevation = -45
                map:TrackUnits(.5,.5,here)
                assert(not map.aboveUndercity and map.interior.used>100, "Descend without changing map ID")
                here.mapID, here.elevation = 1420, nil
                map:TrackUnits(.5,.5,here)
                assert(map.aboveUndercity and map.interior.used==0, "Fall back to the reported zone")
                here.mapID, here.elevationMap, here.elevation = 1458, 1, 60
                map:TrackUnits(.5,.5,here)
                assert(not map.aboveUndercity and map.interior.used>100, "Ignore heights from other worlds")

                -- UnitPosition can supply a placeholder zero on both floors.
                local services = {{mapID=1458, serviceIcon="Mailbox"}}
                local function project() return .5,.5 end
                local function checkFloor(above)
                    map:TrackUnits(.5,.5,here)
                    addon.MinimapOverlay.WorldServices(map, services, nil, project, map)
                    assert(map.aboveUndercity == above and (map.interior.used == 0) == above,
                        "Switch floors with the same city ID and no usable height")
                    local pin = map.serviceLayout.services[1]
                    assert((pin and pin:IsShown() or false) == not above, "City pins must follow the artwork")
                end
                local subzone, minimap = "Trade Quarter", "Undercity"
                local oldArea, oldZone, oldMini = C_Map.GetAreaInfo, _G.GetSubZoneText, _G.GetMinimapZoneText
                C_Map.GetAreaInfo = function(id) assert(id == 153) return "Ruines de Lordaeron" end
                _G.GetSubZoneText = function() return subzone end
                _G.GetMinimapZoneText = function() return minimap end
                here.elevationMap, here.elevation = 0, 0
                checkFloor(false)
                subzone = "Ruins of Lordaeron"
                checkFloor(true)
                subzone, minimap = "", "Ruines de Lordaeron"
                here.elevation = nil
                checkFloor(true)
                here.elevation = -45
                checkFloor(false)
                here.elevation, here.worldX, minimap = 0, 1805, "Undercity"
                checkFloor(true) -- north courtyard with no specific subzone
                here.worldY = 390
                checkFloor(false) -- underground wing at the same latitude
                here.mapID, here.worldY = 1420, 240
                checkFloor(true)
                C_Map.GetAreaInfo, _G.GetSubZoneText, _G.GetMinimapZoneText = oldArea, oldZone, oldMini
            end
            map.art = {id=1455}
            map:TrackUnits(nil,nil)
            assert(map.interior.used>90 and map.interior[1].texture==8113065, "Ironforge main floor")
            for i=1,map.interior.used do
                local file = map.interior[i].texture
                assert(file~=8113682 and file~=8113270, "Omit lower and upper rooms in Ironforge")
            end
            map.art = normal
            map:TrackUnits(nil,nil)
            assert(map.interior.used==0 and not map.interior.shade)
            Wheel(6)
            assert(pool.used == 4 and pool[1].alpha > 0 and pool[1].alpha < 1)
            local cave = {continentID=0, worldX=1451, worldY=1950, knownIndoors=true, elevation=19, elevationMap=0}
            map:TrackUnits(.5, .5, cave)
            assert(map.interior.used == 0, "Interior stays hidden below maximum zoom")
            Wheel(40)
            map:TrackUnits(.5, .5, cave)
            local inside = map.interior
            assert(inside.used == 11 and inside[1].texture == 215383 and #inside[1].uv == 8
                and inside.shade:IsShown(), "The Skittering Dark draws the rotated spider mine at full zoom")
            map.art = {id=1455}
            map:TrackUnits(nil,nil)
            assert(inside.used>90 and not inside.shade:IsShown(), "Never carry cave shading into a city")
            map.art = normal
            map:TrackUnits(.5, .5, cave)
            assert(inside.shade:IsShown())
            local firstTile = inside[1]
            do
                -- Ratchet has both a single-room shop and a small building
                -- split over two floors. Neither warrants a dark overlay.
                local ratchetBounds = addon.GroundPaths.ZoneBounds(map.art.id)
                local continent, north, west = ratchetBounds.continentID, ratchetBounds.north, ratchetBounds.west
                ratchetBounds.continentID = 1
                for _, point in ipairs({{-912.4, -3725.2}, {-919.85, -3686.41}}) do
                    ratchetBounds.north, ratchetBounds.west = point[1]+ratchetBounds.height/2, point[2]+ratchetBounds.width/2
                    map:TrackUnits(.5, .5, {continentID=1, worldX=point[1], worldY=point[2], knownIndoors=true})
                    assert(inside.used == 0 and not inside.shade:IsShown() and not firstTile:IsShown(),
                        "Small Ratchet buildings keep the outdoor map")
                end
                Wheel(40)
                map:TrackUnits(nil, nil)
                assert(map.zoom == 64 and inside.used == 0 and not inside.shade:IsShown(),
                    "Zooming over a small building keeps outdoor terrain")
                ratchetBounds.continentID, ratchetBounds.north, ratchetBounds.west = continent, north, west
                view.scripts.OnClick(view, "RightButton")
                Wheel(40)
                map:TrackUnits(.5, .5, cave)
                assert(inside.used == 11 and firstTile:IsShown())
            end
            Wheel(-1)
            map:TrackUnits(.5, .5, cave)
            assert(inside.used == 0 and not firstTile:IsShown() and not inside.shade:IsShown())
            Wheel(1)
            map:TrackUnits(.5, .5, cave)
            assert(inside.used == 11 and firstTile:IsShown())
            map:TrackUnits(.5, .5, {continentID=0, worldX=530, worldY=1635, knownIndoors=true,
                elevation=107, elevationMap=0})
            assert(inside.used > 0 and inside.used <= 4 and inside[1] == firstTile
                and inside[inside.used].texture == 214524 and not inside[11]:IsShown(),
                "Moving to the Sepulcher reuses textures and hides old cave rooms")
            -- Silverpine 43.2, 40.8 in the crypt. Test both missing and
            -- contradictory height/indoor signals at the same position.
            local crypt = {continentID=0, worldX=1666.6666-.408*2800, worldY=3450-.432*4200,
                knownIndoors=true, elevation=145, elevationMap=0}
            map:TrackUnits(.5, .5, crypt)
            assert(inside.used == 4 and inside[4].texture == 214524, "Indoor view wins over conflicting height")
            crypt.knownIndoors = false
            map:TrackUnits(.5, .5, crypt)
            assert(inside.used == 0, "Surface stays visible until the player inspects below it")
            crypt.elevation = 105
            map:TrackUnits(.5, .5, crypt)
            assert(inside.used > 0, "Crypt altitude identifies the room without an indoor flag")
            crypt.elevation = nil
            map:TrackUnits(.5, .5, crypt)
            Wheel(1)
            map:TrackUnits(.5, .5, crypt)
            assert(map.zoom == 20 and inside.used == 4 and inside.shade:IsShown())
            local width = inside[4]:GetWidth()
            Wheel(40)
            map:TrackUnits(.5, .5, crypt)
            assert(map.zoom == 64 and math.abs(inside[4]:GetWidth() - width*64/20) < .001)
            Wheel(-40)
            map:TrackUnits(.5, .5, crypt)
            assert(inside.used == 0 and not inside.shade:IsShown())
            Wheel(40)
            cave.knownIndoors, cave.worldY = false, 1800
            map:TrackUnits(.5, .5, cave)
            Wheel(2)
            map:TrackUnits(.5, .5, cave)
            assert(map.zoom == 25 and inside.used == 0 and not firstTile:IsShown() and not inside.shade:IsShown())
            view.scripts.OnClick(view, "RightButton")
            -- Use a zone centered on the spider mine instead of the tile boundary.
            local bounds = addon.GroundPaths.ZoneBounds(map.art.id)
            local north, west = bounds.north, bounds.west
            bounds.north, bounds.west = 1451+bounds.height/2, 1950+bounds.width/2
            x, y = .5, .5
            Wheel(40)
            Wheel(40)
            map:TrackUnits(nil, nil, cave)
            assert(map.zoom == 64 and inside.used > 0, "Inspect a distant cave without entering it")
            bounds.north, bounds.west = north, west
            view.scripts.OnClick(view, "RightButton")
            Wheel(40)
            map:TrackUnits(nil, nil)
            assert(pool.used == 4 and pool[1].alpha == 1 and pool[1].sublevel == 2)
            assert(pool[1].texture == 204431 and pool[2].texture == 204471
                and pool[3].texture == 204432 and pool[4].texture == 204472, "North-up client minimap tiles")
            local function aligned()
                return math.abs(pool[4].anchor[4] - map:GetWidth()/2) < .001
                    and math.abs(pool[4].anchor[5] + map:GetHeight()/2) < .001
                    and math.abs(pool[4]:GetWidth() - map:GetWidth()/6) < .001
            end
            assert(aligned())
            local scale = map.tileScale
            map:Fit(map.art, scale * .8)
            assert(aligned())
            map:Fit(map.art, scale)
            view.scripts.OnMouseDown(view, "LeftButton")
            view.scripts.OnDragStart(view)
            x = -1.1
            view.scripts.OnDragStop(view)
            assert(#pool == 4 and pool.used == 2 and pool[1].texture == 204471 and pool[2].texture == 204472)
            assert(not pool[3]:IsShown() and not pool[4]:IsShown(), "Pan retires offscreen tiles")
            pool[1].SetTexture = function() return false end
            view.scripts.OnMouseDown(view, "LeftButton")
            view.scripts.OnDragStart(view)
            x = .5
            view.scripts.OnDragStop(view)
            assert(not pool[1]:IsShown() and pool[2]:IsShown() and edge:IsShown(),
                "An unavailable client texture leaves parchment in place, never the previous tile")
            pool[1].SetTexture = nil
            Enum.UIMapType, C_Map.GetMapInfo = nil, nil
        end
        assert(map.zoom == 16 and #map.tiles == 6 and reads == 1)
        view.scripts.OnClick(view, "RightButton")
        assert(map.terrain.used == 0 and not map.terrain[1]:IsShown() and edge:IsShown())
        assert(map.zoom == 1 and map.panX == 0 and map.panY == 0 and not opened)
        Wheel(-1)
        assert(map:GetWidth() == w and map:GetHeight() == h)
        Wheel(2)
        local pan = map.panX
        map:Fit(map.art, map.tileScale * .8)
        assert(map.panX == pan and math.abs(map.anchor[4] + pan * view:GetWidth()) < .001)
        Redraw()
        assert(map.panX == pan and map.zoom > 1)
        tracker.collapse:Click()
        assert(not map:IsVisible() and not wheel:IsVisible() and tracker.scroll:IsVisible())
        zone = 1417
        tracker.collapse:Click()
        assert(wheel:IsVisible())
        assert(map.zoom == 1 and map.panX == 0 and map.panY == 0, "New regions start zoomed out")
        assert(not edge:IsShown() and not map.overlays[5]:IsShown(), "Reveals stay on their own map")
        local function ClickSize()
            map.sizeButton:Click()
            flush()
            assert(not opened, "The header map must not open the world map")
        end
        assert(not tracker.mapMaximized and not map.grips[1]:IsVisible())
        do
            local placed
            addon.Tracker.AddMapWaypoint = function(...) placed = {...} end
            local function ClickTerrain()
                placed = nil
                view.scripts.OnMouseDown(view, "LeftButton")
                view.scripts.OnMouseUp(view, "LeftButton")
                view.scripts.OnClick(view, "LeftButton")
            end
            x, y = .43, .62
            ClickTerrain()
            assert(placed and placed[1] == zone and math.abs(placed[2]-x) < .001 and math.abs(placed[3]-y) < .001)
            assert(not tracker.mapMaximized and map.sizeButton.tooltip == "Maximize map")
            local pin = CreateFrame("Frame", nil, map)
            pin.mouseOver, pin.point = true, {mapID=zone, x=.44,y=.61,label="Mailbox"}
            map.serviceLayout = {services={pin}}
            ClickTerrain()
            assert(placed[2] == .44 and placed[3] == .61 and placed[4] == pin.point)
            pin:Hide()
            ClickTerrain()
            assert(not placed[4], "Ignore hidden service icons")
            map.serviceLayout = nil
            addon.Tracker.AddMapWaypoint = nil
        end
        ClickSize()
        assert(map:IsVisible() and view:GetWidth() > w and tracker.summary:GetWidth() == map.maxWidth)
        assert(tracker:GetWidth() == 430 and not saved.trackerSummary and tracker.listHeight >= 100)
        ClickSize()
        assert(view:GetWidth() == w and tracker.listHeight == listHeight and reads == 2)
        GetCursorPosition = oldCursor
        C_Map.GetMapInfo = function(id)
            if id == zone then return {mapType=3, parentMapID=1415} end
            if id == 1415 then return {mapType=2, parentMapID=947} end
            return {mapType=1, parentMapID=946}
        end
        C_Map.GetMapRectOnMap = function(id, parent)
            if id == zone and parent == 1415 then return .4, .5, .5, .6 end
            if id == 1415 and parent == 947 then return .5, 1, .25, .75 end
            error("Unexpected map pair")
        end
        x, y = .5, .5
        GetCursorPosition = function()
            return (view.left + view:GetWidth() * x) * view.scale, (view.top - view:GetHeight() * y) * view.scale
        end
        local function Centered()
            local a, b = map:Project({mapID=zone, x=.5, y=.5})
            return math.abs(map.anchor[4] + a * map:GetWidth() - .5 * view:GetWidth()) < .001
                and math.abs(map.anchor[5] - b * map:GetHeight() + .5 * view:GetHeight()) < .001
        end
        view.scripts.OnMouseWheel(view, -1)
        view.scripts.OnUpdate(view, .04)
        assert(map.zoom > .8 and map.zoom < 1 and map.art.id == 1415 and Centered())
        Wheel(-1)
        assert(math.abs(map.zoom - .64) < .00001 and Centered() and not view.scripts.OnUpdate)
        Redraw()
        assert(map.art.id == 1415 and reads == 4 and tracker.listHeight == listHeight)
        Wheel(2)
        assert(map.art.id == zone and Centered() and math.abs(map.zoom - 1) < .00001)
        Wheel(-60)
        assert(map.art.id == 947 and math.abs(map:GetWidth() - view:GetWidth()) < .001)
        local worldX, worldY = map:Project({mapID=zone, x=.5, y=.5})
        assert(math.abs(worldX - .725) < .001 and math.abs(worldY - .525) < .001)
        do
            local finder, manifest, clock = addon.GuildFinder, addon.GuildManifest, _G.GetTime
            local info, now, calls = C_Map.GetMapInfo, 10, 0
            local members = {
                {name="Zed", online=true, zone="Arathi"},
                {name="Ari", online=true, zone="Arathi"},
                {name="Offline", online=false, zone="Arathi"},
                {name="Self", online=true, current=true, zone="Arathi"},
                {name="Unknown", online=true},
            }
            addon.GuildManifest = {latest={zones={zone}}}
            addon.GuildFinder = {GuildRoster=function() calls = calls + 1 return "Guild", members end}
            C_Map.GetMapInfo = function(id) local record = info(id) record.name = "Arathi" return record end
            _G.GetTime = function() return now end
            local guild = tracker.guildMapButton
            assert(not guild.selectedWash:IsShown() and not map.guildPins)
            guild:Click()
            assert(saved.showGuildLocations and guild.selectedWash:IsShown() and calls == 1)
            local pin = map.guildPins[1]
            assert(pin.count.text == "2" and not map.guildPins[2])
            assert(math.abs(pin.anchor[4] - worldX * map:GetWidth()) < .01)
            pin.scripts.OnEnter(pin)
            assert(GameTooltip.text == "Arathi · Zone only" and GameTooltip.lines[1] == "Ari"
                and GameTooltip.lines[2] == "Zed")
            map:TrackUnits(nil, nil)
            assert(calls == 1)
            members[1].online, now = false, 13
            map:TrackUnits(nil, nil)
            assert(pin.count.text == "1" and #GameTooltip.lines == 1)
            members[2].online, now = false, 16
            map:TrackUnits(nil, nil)
            assert(not pin:IsShown() and not GameTooltip.visible)
            members[2].online, now = true, 19
            map:TrackUnits(nil, nil)
            assert(pin:IsShown())
            local oldArt = map.art
            map.art = {id=1415}
            map:TrackUnits(nil, nil)
            assert(math.abs(pin.anchor[4] - .45 * map:GetWidth()) < .01)
            map.art = {id=zone}
            map:TrackUnits(nil, nil)
            assert(pin.anchor[2] == view, "A zone-level count stays in the corner while viewing its zone")
            local token, exists, position = _G.UnitTokenFromGUID, UnitExists, C_Map.GetPlayerMapPosition
            _G.UnitTokenFromGUID = function(guid) if guid == "AriGUID" then return "target" end end
            UnitExists = function(unit) return unit == "target" end
            C_Map.GetPlayerMapPosition = function(id, unit)
                assert(id == zone and unit == "target")
                return {GetXY=function() return .22, .49 end}
            end
            members[2].identityGUID, now = "AriGUID", 22
            map:TrackUnits(nil, nil)
            assert(pin.anchor[2] == map and pin.count.text == "" and pin.point.names[1] == "Ari")
            assert(pin.icon.portraitUnit == "target" and pin:GetWidth() == 20)
            assert(math.abs(pin.anchor[4] - map:GetWidth() * .22) < .01)
            _G.UnitTokenFromGUID, UnitExists, C_Map.GetPlayerMapPosition = token, exists, position
            local oldInfo, width = _G.GetPlayerInfoByGUID, map:GetWidth()
            _G.GetPlayerInfoByGUID = function(guid)
                assert(guid == "AriGUID")
                return "Mage", "MAGE", "Undead", "Scourge", 3
            end
            addon.GuildFinder.MapPosition = function(key, member)
                if key == 2 and member == members[2] then return {mapID=zone, x=.35, y=.61} end
            end
            now = 25
            map:TrackUnits(nil, nil)
            assert(pin.point.shared and pin.icon.texture == "Interface\\Icons\\Achievement_Character_Undead_Female")
            assert(math.abs(pin.anchor[4] - width * .35) < .01)
            map:SetWidth(width * 3)
            map:TrackUnits(nil, nil)
            assert(math.abs(pin.anchor[4] - width * 3 * .35) < .01 and pin.anchor[2] == map)
            map:SetWidth(width)
            local files, coords, parties = _G.GetFileIDFromPath, _G.CLASS_ICON_TCOORDS, addon.GuildParties
            _G.GetFileIDFromPath = function() return 0 end
            _G.CLASS_ICON_TCOORDS = {MAGE={.25,.5,0,.25}}
            addon.GuildParties = {Class=function() return {file="MAGE"} end}
            members[2].classID, now = 8, 28
            map:TrackUnits(nil, nil)
            assert(not pin.icon.texture and pin.badge.texture:find("CLASSES") and pin.badge.uv[1]==.25,
                "An unavailable racial portrait leaves the guildmate's class badge visible")
            _G.GetFileIDFromPath, _G.CLASS_ICON_TCOORDS, addon.GuildParties = files, coords, parties
            _G.GetPlayerInfoByGUID = oldInfo
            map.art = oldArt
            guild:Click()
            assert(not saved.showGuildLocations and not pin:IsShown())
            addon.GuildFinder, addon.GuildManifest, _G.GetTime, C_Map.GetMapInfo = finder, manifest, clock, info
        end
        ClickSize()
        assert(map.art.id == 947 and view:GetWidth() > w)
        ClickSize()
        assert(map.art.id == 947 and view:GetWidth() == w)
        x, y = worldX, worldY
        Wheel(60)
        assert(map.art.id == zone and map.zoom == 16 and reads == 4)
        view.scripts.OnMouseWheel(view, -3)
        view.scripts.OnClick(view, "RightButton")
        assert(not view.scripts.OnUpdate and map.zoom == 1 and map.art.id == zone)
        local left, right = unpack(map.grips)
        local function Aligned()
            return tracker.summary.anchors.TOP[4] == 0 and view.anchors.TOP[4] == 0
                and view.anchors.TOP[2] == tracker.summary
        end
        assert(not left:IsVisible() and not right:IsVisible())
        local mx, my = 500, 300
        GetCursorPosition = function() return mx * view.scale, my * view.scale end
        Wheel(-1)
        local width, oldZoom, oldX = view:GetWidth(), map.zoom, map.panX
        ClickSize()
        assert(left:IsVisible() and right:IsVisible() and left.anchor[1] == "BOTTOMLEFT" and right.anchor[1] == "BOTTOMRIGHT")
        left.scripts.OnDragStart(left)
        my = my + (view:GetWidth() - width - 150) / 1.5
        left.scripts.OnUpdate(left)
        assert(Aligned() and math.abs(view:GetWidth() - width - 150) < .001)
        left.scripts.OnDragStop(left)
        flush()
        assert(not left.scripts.OnUpdate and math.abs(view:GetWidth() - width - 150) < .001)
        assert(saved.trackerSummary and tracker:GetWidth() == 430 and saved.trackerHeight == 355
            and tracker.listHeight >= 100 and map.zoom == oldZoom and map.panX == oldX)
        tracker.collapse:Click()
        assert(not left:IsVisible() and not right:IsVisible())
        tracker.collapse:Click()
        assert(math.abs(view:GetWidth() - width - 150) < .001 and Aligned() and not saved.trackerSummary.offset)
        addon.Tracker.PlaceBar(true)
        assert(right:IsVisible() and tracker.header.anchor[1] == "BOTTOMRIGHT")
        right.scripts.OnDragStart(right)
        my = my + 50
        right.scripts.OnUpdate(right)
        assert(Aligned())
        right.scripts.OnMouseUp(right, "LeftButton")
        flush()
        assert(not right.scripts.OnUpdate and math.abs(view:GetWidth() - width - 75) < .001)
        assert(math.abs(view:GetWidth() / view:GetHeight() - 1.5) < .001)
        ClickSize()
        assert(view:GetWidth() == width and not right:IsVisible() and saved.trackerSummary.width == width + 99)
        ClickSize()
        assert(view:GetWidth() == width + 75 and map.zoom == oldZoom and map.panX == oldX)
        local oldLeft = tracker.left
        tracker.left = UIParent:GetWidth() - tracker:GetWidth()
        Redraw()
        assert(tracker.summary.anchors.TOP[4] == (430 - tracker.summary:GetWidth()) / 2)
        Control(true, "RCTRL")
        gripLeft.scripts.OnDragStart(gripLeft)
        tracker.left = UIParent:GetWidth() - 268
        tracker:SetWidth(268)
        tracker.scripts.OnSizeChanged(tracker)
        assert(saved.trackerSummary and Aligned() and view:GetWidth() == 268 - 24)
        tracker.left = 600
        tracker:SetWidth(580)
        tracker.scripts.OnSizeChanged(tracker)
        assert(Aligned() and view:GetWidth() == 580 - 24 and map.zoom == oldZoom and map.panX == oldX)
        tracker.left = oldLeft
        tracker:SetSize(430, 355)
        tracker.scripts.OnSizeChanged(tracker)
        assert(Aligned())
        gripLeft.scripts.OnDragStop(gripLeft)
        Control(false, "RCTRL")
        flush()
        addon.Tracker.PlaceBar(false)
        ClickSize()
        assert(view:GetWidth() == width + 75, "Tracker resizing preserves the custom maximum")
        right.scripts.OnDragStart(right)
        mx = mx - 12.5
        right.scripts.OnUpdate(right)
        right.scripts.OnDragStop(right)
        flush()
        assert(saved.trackerSummary and view:GetWidth() == width + 50)
        right.scripts.OnClick(right, "RightButton")
        flush()
        assert(not saved.trackerSummary and view:GetWidth() == width and tracker.listHeight == listHeight)
        do
            -- Durotar overlaps the eastern edge of the Barrens. Orgrimmar
            -- has its own smaller rectangle in the north of Durotar.
            local barrens, durotar, city, kalimdor = 1413, 1411, 1454, 1414
            zone = barrens
            GetCursorPosition = function()
                return (view.left + view:GetWidth() * x) * view.scale, (view.top - view:GetHeight() * y) * view.scale
            end
            local parents = {[barrens]=kalimdor, [durotar]=kalimdor, [city]=durotar, [kalimdor]=947}
            C_Map.GetMapInfo = function(id)
                return {mapID=id, mapType=id == 947 and 1 or id == kalimdor and 2 or 3, parentMapID=parents[id]}
            end
            C_Map.GetMapRectOnMap = function(id)
                if id == kalimdor then return .1, .5, .2, .6 end
                if id == barrens then return .3, .7, .3, .7 end
                if id == durotar then return .5, .7, .3, .5 end
                if id == city then return .25, .5, .125, .375 end
            end
            C_Map.GetMapInfoAtPosition = function(id, u, v)
                if id == barrens and u > .5 and v < .5 then return C_Map.GetMapInfo(durotar) end
                if id == durotar and u > .25 and u < .5 and v > .125 and v < .375 then return C_Map.GetMapInfo(city) end
                if id == kalimdor and u > .5 and u < .7 and v > .3 and v < .5 then return C_Map.GetMapInfo(durotar) end
            end
            discoveries[durotar] = {{textureWidth=80,textureHeight=64,offsetX=15,offsetY=20,fileDataIDs={78}}}
            Redraw()
            x, y = .75, .25
            Wheel(1)
            assert(map.art.id == durotar and map.overlays[1].texture == 78 and map.homeArt.id == barrens)
            x, y = map.anchor[4]/view:GetWidth() + .375*map:GetWidth()/view:GetWidth(),
                -map.anchor[5]/view:GetHeight() + .25*map:GetHeight()/view:GetHeight()
            for _ = 1, 8 do Wheel(1) end
            assert(map.art.id == city and not map.overlays[1]:IsShown())
            Redraw()
            assert(map.art.id == city and map.homeArt.id == barrens)
            ClickSize()
            assert(map.art.id == city and view:GetWidth() > w)
            ClickSize()
            assert(map.art.id == city and view:GetWidth() == w)
            Wheel(-60)
            assert(map.art.id == 947)
            assert(map.waypointAlpha == 0, "World overview hides waypoints even without a region mosaic")
            view.scripts.OnClick(view, "RightButton")
            assert(map.art.id == barrens and map.zoom == 1 and map.panX == 0 and map.panY == 0)
            assert(map.waypointAlpha == 1)
            -- A missing zone hit can still be resolved by the continent.
            local locate = C_Map.GetMapInfoAtPosition
            C_Map.GetMapInfoAtPosition = function(id, u, v)
                if id ~= barrens then return locate(id, u, v) end
            end
            x, y = .75, .25
            Wheel(1)
            assert(map.art.id == durotar)
            view.scripts.OnClick(view, "RightButton")
            x, y = .75, .25
            Wheel(-3)
            assert(map.art.id == kalimdor)
            x, y = map.anchor[4]/view:GetWidth() + .6*map:GetWidth()/view:GetWidth(),
                -map.anchor[5]/view:GetHeight() + .4*map:GetHeight()/view:GetHeight()
            Wheel(9)
            assert(map.art.id == durotar, "Zoom into another zone from the continent")
            map:TrackUnits(nil, nil)
            view.scripts.OnEvent(view, "PLAYER_DEAD")
            assert(map.art.id == barrens, "Return from another zone when it cannot show the player")
            map:TrackUnits(.1, .7)
            assert(map.scripts.OnUpdate, "Resume the pan on the home map")
            tracker.collapse:Click()
            view.scripts.OnEvent(view, "PLAYER_DEAD")
            assert(not view:IsVisible() and not tracker.summary:IsVisible(), "Death leaves a folded header closed")
            map:RecenterAfterHearth({mapID=durotar, x=.4, y=.6})
            assert(not view:IsVisible() and map.art.id == barrens, "Hearthing leaves a folded header closed")
            tracker.collapse:Click()
            view.scripts.OnClick(view, "RightButton")
            x, y = .2, .8
            Wheel(8)
            local hearthZoom = map.zoom
            map:RecenterAfterHearth({mapID=barrens, x=.7, y=.25})
            assert(map.scripts.OnUpdate and map.panX < .7 * hearthZoom - .5)
            for _ = 1, 24 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            assert(not map.scripts.OnUpdate and map.panX == .7 * hearthZoom - .5
                and map.panY == .25 * hearthZoom - .5, "Hearth pans to an offscreen inn")
            map:TrackUnits(.1, .8)
            assert(not map.scripts.OnUpdate, "Hearth does not lock the camera")
            map:RecenterAfterHearth({mapID=durotar, x=.4, y=.6})
            assert(map.art.id == durotar and map.zoom == hearthZoom and map.panX == .4 * hearthZoom - .5)
            zone = durotar
            Redraw()
            assert(map.homeArt.id == zone and map.zoom == hearthZoom and map.panY == .6 * hearthZoom - .5,
                "The zone refresh preserves the landing view")

            -- The same point on either side of a gate uses different zone units.
            Enum.UIMapType = {Zone=3}
            addon.GroundPaths.Init(function(id, u, v)
                if id == city then
                    return {continentID=1, worldX=1540+(.5-v)*800, worldY=-4400+(.5-u)*1200}
                elseif id == durotar then
                    return {continentID=1, worldX=1540+(.25-v)*3200, worldY=-4400+(.375-u)*4800}
                end
            end)
            local function enter(id)
                tracker.currentArea, zone = id, id
                addon.Tracker.LayoutRouteMap(25)
            end
            local function centered(u, v)
                local px, py = map:Project({mapID=zone, x=u, y=v})
                return math.abs(map.anchor[4]+px*map:GetWidth()-view:GetWidth()/2) < .001
                    and math.abs(map.anchor[5]-py*map:GetHeight()+view:GetHeight()/2) < .001
            end
            enter(city)
            map:TrackUnits(.5, .99)
            assert(centered(.5,.99) and map.zoom == 1, "Center at the city edge even at 1x")
            local tileWidth = map.terrain.tw
            enter(durotar)
            map:TrackUnits(nil, nil)
            assert(map.zoom == 4 and centered(.375,.3725), "Keep the same ground in view while player coordinates load")
            map:TrackUnits(.375,.373)
            assert(centered(.375,.373) and map.terrain.alpha == 1 and map.terrain.tw == tileWidth,
                "The gate and portrait keep their scale and position on the outdoor map")
            enter(city)
            map:TrackUnits(.5, .992)
            assert(map.zoom == 1 and centered(.5,.992), "Returning through the gate restores the original scale")
            x, y = .5, .5
            Wheel(6)
            local closeZoom, closeWidth = map.zoom, map.terrain.tw
            assert(closeZoom > 3 and centered(.5,.992), "Zooming at the player preserves the center at the gate")
            enter(durotar)
            map:TrackUnits(.375,.373)
            assert(map.zoom == closeZoom * 4 and math.abs(map.terrain.tw - closeWidth) < .001 and centered(.375,.373),
                "Crossing at close zoom preserves the same ground scale")
            enter(city)
            map:TrackUnits(.5,.992)
            assert(map.zoom == closeZoom and centered(.5,.992), "Repeated transitions do not drift")
            enter(durotar)
            view.scripts.OnClick(view, "RightButton")
            map:TrackUnits(.375,.37)
            for _ = 1, 24 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            assert(centered(.375,.37) and map.terrain.used == 0 and map.levels[2].art.id == kalimdor,
                "At parchment scale the parent fills the exposed edges")
            enter(city)
            map:TrackUnits(.375,.37)
            assert(map.zoom == .25 and map.art.id == durotar and centered(.5,.98),
                "A wide view stays on the parent when the city is smaller than the viewport")
            assert(map.waypointAlpha == 1, "Leaving a city for its surrounding region keeps waypoints visible")
            -- Southern Durotar exposes both the Barrens and open water.
            -- All parchment sheets must move together through the 1x switch.
            local enumerated, distant = 0, 1999
            parents[distant] = kalimdor
            local getRect, getArt = C_Map.GetMapRectOnMap, C_Map.GetMapArtLayers
            C_Map.GetMapRectOnMap = function(id)
                if id == distant then return .01, .21, .01, .21 end
                return getRect(id)
            end
            local distantReads = 0
            C_Map.GetMapArtLayers = function(id)
                if id == distant then distantReads = distantReads + 1 end
                return getArt(id)
            end
            C_Map.GetMapChildrenInfo = function(id, kind, recursive)
                enumerated = enumerated + 1
                assert(id == kalimdor and kind == 3 and recursive)
                return {C_Map.GetMapInfo(durotar), C_Map.GetMapInfo(barrens), C_Map.GetMapInfo(city),
                    C_Map.GetMapInfo(distant), C_Map.GetMapInfo(durotar), C_Map.GetMapInfo(999)}
            end
            function widget:CreateMaskTexture() return self:CreateTexture() end
            function widget:AddMaskTexture(mask) assert(not self.maskApplied); self.maskApplied = mask end
            local function sheet(id)
                for _, frame in ipairs(created) do
                    if frame.parent == map and frame.mask and frame.layer.id == id and frame:IsShown() then
                        return frame
                    end
                end
            end
            enter(durotar)
            map:TrackUnits(.58,.83)
            local function aligned()
                local west, east = sheet(barrens), sheet(durotar)
                assert(west and east and west:GetFrameLevel() < east:GetFrameLevel()
                    and east:GetFrameLevel() < map:GetFrameLevel())
                assert(math.abs(west:GetWidth() - 2*east:GetWidth()) < .001)
                assert(math.abs(west.anchor[4]+west:GetWidth()/2-east.anchor[4]) < .001)
                assert(math.abs(west.anchor[5]-east.anchor[5]) < .001)
                assert(math.abs(east.anchor[4]+.58*east:GetWidth()-view:GetWidth()/2) < .001)
                assert(math.abs(east.anchor[5]-.83*east:GetHeight()+view:GetHeight()/2) < .001)
                assert(east.mask.allPoints == east and east.mask.texture == "Interface\\AddOns\\QuestLoom\\RegionMask")
                assert(east.tiles[1].maskApplied == east.mask and east.overlays[1].maskApplied == east.mask)
                assert(not map.tiles[1]:IsShown(), "No untrimmed sheet underneath the mosaic")
            end
            aligned()
            assert(centered(.58,.83) and not sheet(city) and not sheet(distant))
            local first = sheet(durotar)
            local coast
            for _, frame in ipairs(created) do
                if frame.parent == map and frame.wash and frame:IsShown() then coast = frame end
            end
            assert(coast and coast.tiles.art.id == kalimdor and coast.wash.maskApplied == coast.mask)
            local shade = coast.wash.alpha
            assert(shade < .5, "Keep the underlying coastline visible in gaps between regions")
            map:TrackUnits(.58,.99)
            for _ = 1, 24 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            assert(coast:IsShown() and coast.wash.alpha == shade and centered(.58,.99))
            map:TrackUnits(.58,.83)
            for _ = 1, 24 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            aligned()
            x, y = .5, .5
            Wheel(-1)
            assert(map.art.id == kalimdor and centered(.58,.83))
            local fading = map.waypointAlpha
            assert(fading > 0 and fading < 1)
            aligned()
            Wheel(-2)
            assert(map.waypointAlpha == 0)
            assert(first.alpha > 0 and first.alpha < 1, "Region fades in at continent scale")
            aligned()
            Wheel(3)
            aligned()
            assert(map.waypointAlpha == 1)
            assert(sheet(durotar) == first and enumerated == 1 and distantReads == 0)
            discoveries[durotar][2] = {textureWidth=80,textureHeight=64,offsetX=4,offsetY=5,fileDataIDs={79}}
            view.scripts.OnEvent(view, "MAP_EXPLORATION_UPDATED")
            assert(first.overlays[2].texture == 79 and first.overlays[2].maskApplied == first.mask)
            Wheel(-60)
            assert(map.art.id == 947 and not sheet(durotar) and map.tiles[1]:IsShown())
            assert(map.waypointAlpha == 0)
            view.scripts.OnClick(view, "RightButton")
            assert(sheet(durotar) and enumerated == 1, "Return from the world reuses regional art")
            -- Follow the player north to Orgrimmar. The regional parchment
            -- should fade directly into terrain without a separate city inset.
            map:TrackUnits(.375,.25)
            for _ = 1, 24 do if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end end
            x, y = .5, .5
            Wheel(3)
            assert(sheet(durotar) and not sheet(city) and map.terrain.used > 0
                and map.terrain.alpha > 0 and map.terrain.alpha < 1, "Fade from Durotar into terrain")
            local tiles = addon.MinimapTiles
            addon.MinimapTiles = nil
            Wheel(2)
            assert(sheet(durotar) and not sheet(city), "Keep Durotar at intermediate zoom without terrain")
            addon.MinimapTiles = tiles
            Wheel(3)
            assert(map.art.id == city and map.terrain.used > 0 and map.terrain.alpha == 1 and not sheet(city),
                "The city still provides close-up coordinates")
            enter(barrens)
            view.scripts.OnClick(view, "RightButton")
            x, y = .75, .25
            Wheel(1)
            assert(map.zoom == 1.25 and sheet(durotar) and sheet(barrens),
                "A wheel step over a neighbor no longer skips to its 1x zoom")
            local neighbor = sheet(durotar)
            assert(math.abs(neighbor.anchor[4]+.5*neighbor:GetWidth()-.75*view:GetWidth()) < .001)
            assert(math.abs(neighbor.anchor[5]-.5*neighbor:GetHeight()+.25*view:GetHeight()) < .001)
            do
                local function drag(dx, dy)
                    x, y = .5, .5
                    view.scripts.OnMouseDown(view, "LeftButton")
                    view.scripts.OnDragStart(view)
                    x, y = x - dx, y - dy
                    view.scripts.OnUpdate(view)
                    view.scripts.OnDragStop(view)
                    view.scripts.OnClick(view, "LeftButton")
                end
                enter(city)
                view.scripts.OnClick(view, "RightButton")
                map:TrackUnits(.5,.5)
                drag(.2, .1)
                map:TrackUnits(.5,.5)
                assert(map.scripts.OnUpdate, "A terrain drag resumes follow for a visible player")
                map.scripts.OnUpdate(map, 1)
                assert(math.abs(map.panX - .2) < .001 and math.abs(map.panY - .1) < .001,
                    "The map waits a second before returning")
                map.scripts.OnUpdate(map, .04)
                assert(map.panX > 0 and map.panX < .2 and map.panY > 0 and map.panY < .1)
                for _ = 1, 24 do
                    map:TrackUnits(.5,.5)
                    if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end
                end
                assert(centered(.5,.5) and not map.scripts.OnUpdate, "Player refreshes do not restart the delay")
                drag(.2, .1)
                drag(0, .8)
                assert(map.art.id == durotar and math.abs(map.panY - .9) < .001 and map.zoom == 1,
                    "Pan south past the Orgrimmar gate at city scale")
                assert(map.terrain.used > 0 and map.terrain.alpha == 1, "Keep outdoor detail past the gate")
                map:TrackUnits(map:Project({mapID=city, x=.5, y=.5}))
                if map.scripts.OnUpdate then map.scripts.OnUpdate(map, .05) end
                assert(not map.scripts.OnUpdate, "Leave the view alone while the portrait is offscreen")
                map:TrackUnits(map:Project({mapID=city, x=.5, y=.95}))
                assert(map.scripts.OnUpdate, "Resume follow when the player walks back into the viewport")
                drag(-.2, -.9)
                assert(map.art.id == city and centered(.5,.5), "Reversing the drag returns to the same coordinates")
                drag(0, .9)
                x, y = .5, .5
                Wheel(1)
                assert(math.abs(map.panY - (1.4 * map.zoom - .5)) < .001, "Zoom stays on the dragged location")
                Wheel(-1)
                local world = map.levels[#map.levels]
                assert(world.art.id == 947)
                drag(-500, -500)
                assert(map.art.id == 947 and map.panX == world.x and map.panY == world.y and map.terrain.used == 0,
                    "Pan to the northwest world edge")
                drag(500, 500)
                assert(map.panX == world.x + world.w - 1 and map.panY == world.y + world.h - 1,
                    "Keep the entire viewport inside the southeast world edge")
                local previousLookup = C_Map.GetMapInfoAtPosition
                C_Map.GetMapInfoAtPosition = function(id, u, v)
                    if id == 947 then return C_Map.GetMapInfo(barrens) end
                    return previousLookup(id, u, v)
                end
                local bx = world.x + (.1 + .4 * .4) * world.w
                local by = world.y + (.2 + .4 * .5) * world.h
                drag(bx - .5 - map.panX, by - .5 - map.panY)
                assert(map.art.id == barrens and map.homeArt.id == city, "A new region never replaces the tracked zone")
                assert(math.abs(map.panX + .5 - bx) < .001 and math.abs(map.panY + .5 - by) < .001)
                C_Map.GetMapInfoAtPosition = previousLookup
                view.scripts.OnClick(view, "RightButton")
                map:TrackUnits(.55,.55)
                assert(map.art.id == city and map.scripts.OnUpdate, "Right-click restores player follow")
            end
            -- The native continent rectangles overlap over the ocean and
            -- already span more than 60% of the world at minimum zoom.
            local eastern, arathi = 1415, 1417
            parents[eastern], parents[arathi] = 947, eastern
            C_Map.GetMapInfo = function(id)
                local continent = id == kalimdor or id == eastern
                return {mapID=id, mapType=id == 947 and 1 or continent and 2 or 3, parentMapID=parents[id]}
            end
            C_Map.GetMapRectOnMap = function(id)
                if id == kalimdor then return -.04, .63, .07, .89 end
                if id == eastern then return .37, 1.04, .08, .9 end
                if id == arathi then return .42, .62, .4, .6 end
                return getRect(id)
            end
            C_Map.GetMapChildrenInfo = function(id)
                return {C_Map.GetMapInfo(id == kalimdor and durotar or arathi)}
            end
            for _, id in ipairs({durotar, arathi}) do
                enter(id)
                local continent = parents[id]
                x, y = id == durotar and .3 or .7, .5
                Wheel(-60)
                assert(map.art.id == 947 and map.tiles[1]:IsShown())
                local function continentFrame()
                    for _, frame in ipairs(created) do
                        if frame.parent == map and frame.tiles and frame.tiles.art
                            and frame.tiles.art.id == continent and frame:IsShown() then return frame end
                    end
                end
                assert(not continentFrame(), "The full world view must not contain a second continent rectangle")
                wheel.scripts.OnMouseWheel(wheel, 1)
                view.scripts.OnUpdate(view, .02)
                local overlay = assert(continentFrame())
                assert(map.art.id == 947 and overlay.alpha > 0 and overlay.alpha < 1)
                assert(overlay.mask and overlay.mask.allPoints == overlay and overlay.tiles[1].maskApplied == overlay.mask)
                assert(overlay:GetFrameLevel() < map:GetFrameLevel())
                view.scripts.OnUpdate(view, .2)
                assert(map.art.id == continent and continentFrame() == overlay and overlay.alpha == 1,
                    "Keep the same trimmed edges through the continent handoff")
                Wheel(-60)
                assert(not continentFrame() and map.tiles[1]:IsShown())
            end
            widget.CreateMaskTexture, widget.AddMaskTexture = nil, nil
            C_Map.GetMapChildrenInfo, C_Map.GetMapRectOnMap, C_Map.GetMapArtLayers = nil, getRect, getArt
            tracker.currentArea, Enum.UIMapType = nil, nil
        end
        GetCursorPosition = oldCursor
        zone = 999
        Redraw()
        assert(not map:IsVisible() and not wheel:IsVisible() and tracker.listHeight == previousHeight)
        Control(true, "RCTRL")
        C_Map, _G.OpenWorldMap = oldMap, oldOpen
        _G.C_MapExplorationInfo = nil
    end
    addon.Tracker.SetCollapsed(true)
    assert(saved.trackerCollapsed and not tracker.body.visible and not tracker.summary.visible)
    C_QuestLog.GetNumQuestLogEntries = function() return 47, 40 end
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(tracker.title.text == "Quest Loom: 40/40", "Exclude headings and refresh even when collapsed")
    C_QuestLog.GetNumQuestLogEntries = function() return {numShownEntries=8,numQuests=17} end
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return 25 end
    events.scripts.OnEvent(events, "QUEST_REMOVED", 301)
    flush()
    assert(tracker.title.text == "Quest Loom: 17/25", "Use the live quest limit and include hidden log categories")
    C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetMaxNumQuestsCanAccept = count, capacity
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
end
assert(tracker:GetHeight() == 34 and not gripLeft.visible and not gripRight.visible)
gripRight.scripts.OnDragStart(gripRight)
assert(not tracker.gesture, "Collapsed tracker can move, not resize")
tracker.collapse:Click()
assert(tracker.body.visible and tracker:GetHeight() == 355 and gripRight.visible)
gripRight.scripts.OnDragStart(gripRight)
assert(tracker.gesture == "BOTTOMRIGHT")
tracker:SetSize(330, 260)
gripRight.scripts.OnDragStop(gripRight)
Control(false, "RCTRL")
flush()
assert(saved.trackerWidth == 330 and saved.trackerHeight == 260)
assert(not gripLeft.visible and gripRight.visible)
print("Verified title dragging, Ctrl-drag compatibility, both resize corners, row reflow and collapse")

local hides={id=6443,name="Deviate Hide",icon=134366,pickup=4,bags=16,bank=4,
    bagsSlots={{bag="Backpack",slot=2,count=16}},bankSlots={{bag="Bank bag 1",slot=7,count=4}},quests={}}
local feather={id=5165,name="Sunscale Feather",pickup=1,bags=0,bank=1,
    bagsSlots={},bankSlots={{bag="Main bank",slot=3,count=1}},quests={}}
local update={id=16744,name="Warsong Scout Update",icon=133471,pickup=0,bags=1,bank=0,
    bagsSlots={{bag="Bag 2",slot=2,count=1}},bankSlots={},quests={}}
local visibleQuest={title="Shared quest", items={{item=hides,count=4},{item=feather,count=1},{item=update,count=0}}}
local unwatchedQuest={title="Unwatched bank quest", items={{item=hides,count=4}}}
inventory = {
    items={hides,feather,update},pickups={hides,feather},
    byQuest={[1]=visibleQuest,[3]=unwatchedQuest},
    bankQuests={[1]=visibleQuest,[3]=unwatchedQuest},bagsKnown=true,at=1764520000,
}
SetNearby(true)
addon.Tracker.InventoryChanged(inventory)
flush()
assert(tracker.bankButton.visible and tracker.bankButton.count.text=="2" and tracker.bankButton.tooltip:find("Bank pickups"))
local row=tracker.rows[1]
assert(row.itemLines[1].anchors.TOPLEFT[2] == row.objectives[1].anchors.TOPLEFT[2])
assert(row.itemLines[1].label.text:find("Withdraw 4 × |T134366:12:12|t Deviate Hide",1,true))
assert(row.itemLines[1].label.text:find("16 in bags · 4 in bank",1,true))
assert(row.itemLines[2].label.text:find("Withdraw 1 × Sunscale Feather",1,true))
assert(row.itemLines[3].label.text:find("|T133471:12:12|t Warsong Scout Update",1,true))
assert(row.itemLines[3].label.text:find("1 in bags",1,true))
row.itemLines[1].scripts.OnEnter(row.itemLines[1])
local itemTip
for _, frame in ipairs(created) do if frame.name == "QuestLoomItemTooltip" then itemTip = frame end end
assert(itemTip.visible and itemTip.text=="Deviate Hide" and itemTip.lines[1]=="Quest · Shared quest" and
    itemTip.lines[4]=="Bank last seen (4)  Bank bag 1")
assert(itemTip.icon.texture==134366 and itemTip.icon.visible and itemTip.icon:GetWidth()==37)
assert(itemTip.icon.anchor[1]=="TOPLEFT" and itemTip.icon.anchor[2]==itemTip and itemTip.padding[3]>37)
row.itemLines[1].scripts.OnLeave(row.itemLines[1])
assert(not itemTip.visible)
do
    local bank, bankEvents = CreateFrame("Frame"), {}
    local questBorders = {}
    addon.BagAuctionHighlights = {
        SetBankQuestBorder = function(button, shown) questBorders[button] = shown end,
    }
    local function makePulse(border)
        local pulse = CreateFrame("AnimationGroup", nil, border)
        border.pulse = pulse
        function pulse:GetParent() return self.parent end
        function pulse:CreateAnimation() return CreateFrame("Alpha", nil, self) end
        function pulse:Play() self.playing = true end
        function pulse:Stop() self.playing = false end
        function pulse:IsPlaying() return self.playing end
        return pulse
    end
    local function slot(id)
        local button = CreateFrame("Button", nil, bank)
        button.itemInfo = {itemID=id}
        function button:CreateTexture()
            local border = CreateFrame("Texture", nil, self)
            self.border = border
            border.CreateAnimationGroup = makePulse
            return border
        end
        return button
    end
    local a, b, c, other = slot(hides.id), slot(hides.id), slot(feather.id), slot(update.id)
    local active = {[a]=true, [b]=true, [c]=true, [other]=true}
    function bank.EnumerateValidItems() return pairs(active) end
    function bank:IsVisible() return self.visible end
    function bank:GetActiveBankType() return self.bankType end
    local oldRegistry = _G.EventRegistry
    _G.EventRegistry = { RegisterCallback = function(_, event) bankEvents[event] = true end }
    function bank.HookScript() error("Quest withdrawal highlights must not hook native bank scripts") end
    local oldHook = hooksecurefunc
    hooksecurefunc = function()
        error("Quest withdrawal highlights must not hook native bank methods")
    end
    _G.BankFrame, Enum.BankType, bank.bankType = {BankPanel=bank}, {Character=0, Account=1}, 0
    inventory.bankLive = true
    addon.Tracker.InventoryChanged(inventory)
    assert(not a.border and not next(bankEvents), "Do not decorate the bank before the stock slots are ready")
    bankReady = true
    bankListener()
    flush()
    assert(a.border.pulse.playing and b.border.pulse.playing and c.border.pulse.playing and not other.border)
    assert(questBorders[a] and questBorders[b] and questBorders[c] and not questBorders[other])
    row.itemLines[2].scripts.OnEnter(row.itemLines[2])
    assert(not a.border.visible and not b.border.pulse.playing and c.border.pulse.playing)
    assert(questBorders[a] == false and questBorders[b] == false and questBorders[c])
    visibleQuest.items[2] = {item=feather, count=1}
    addon.Tracker.InventoryChanged(inventory)
    flush()
    assert(itemTip.visible and not a.border.visible and c.border.pulse.playing)
    row.itemLines[2].scripts.OnLeave(row.itemLines[2])
    assert(a.border.visible and b.border.pulse.playing)
    a.itemInfo, b.itemInfo, other.itemInfo = nil, {itemID=update.id}, {itemID=hides.id}
    addon.Tracker.InventoryChanged(inventory)
    assert(not a.border.visible and not b.border.visible and other.border.pulse.playing)
    bank.bankType = 1
    bankListener()
    flush()
    assert(not c.border.visible and not other.border.visible)
    bank.bankType = 0
    bankListener()
    flush()
    assert(c.border.visible)
    bank:Hide()
    bankReady = false
    inventory.bankLive = false
    addon.Tracker.InventoryChanged(inventory)
    assert(not c.border.pulse.playing and not other.border.visible)
    assert(questBorders[c] == false and questBorders[other] == false)
    assert(not next(bankEvents), "Do not register on the bank's internal page callbacks")
    _G.BankFrame, Enum.BankType, _G.EventRegistry, hooksecurefunc = nil, nil, oldRegistry, oldHook
    addon.BagAuctionHighlights = nil
end
do
    local slot = CreateFrame("Button")
    slot.icon = slot:CreateTexture()
    slot.icon:SetSize(40,40)
    _G.ContainerFrameSettingsManager = {IsUsingCombinedBags=function() return true end}
    _G.ContainerFrameCombinedBags = {Items={slot}}
    slot.scale, itemTip.scale = 0.75, 1.25
    row.itemLines[3].scripts.OnEnter(row.itemLines[3])
    assert(itemTip.icon.texture==133471 and itemTip.icon:GetWidth()==24 and itemTip.icon:GetHeight()==24)
    assert(itemTip.padding[3]>24 and itemTip.icon:GetWidth()*itemTip.scale==slot.icon:GetWidth()*slot.scale)
    row.itemLines[3].scripts.OnLeave(row.itemLines[3])
    local backpackSlot = CreateFrame("Button")
    backpackSlot:SetSize(35,35)
    _G.ContainerFrame1 = {Items={backpackSlot}}
    _G.ContainerFrameSettingsManager.IsUsingCombinedBags = function() return false end
    row.itemLines[1].scripts.OnEnter(row.itemLines[1])
    assert(itemTip.icon:GetWidth()==28 and itemTip.icon:GetHeight()==28, "Use separate backpack slots in separate-bag mode")
    row.itemLines[1].scripts.OnLeave(row.itemLines[1])
    _G.ContainerFrame1, _G.ContainerFrameCombinedBags, _G.ContainerFrameSettingsManager, itemTip.scale = nil, nil, nil, nil
end
do
    local oldComplete = C_QuestLog.IsComplete
    C_QuestLog.IsComplete = function() return true end
    local function refreshInventory()
        addon.Tracker.InventoryChanged(inventory)
        flush()
    end
    refreshInventory()
    local line = row.itemLines[1]
    assert(row.disclosure.visible and not row.collapsed and line.visible and line.scripts.OnUpdate)
    local red = line.label.textColor[2]
    line.scripts.OnUpdate(line, .9)
    assert(line.label.textColor[1] == 1 and line.label.textColor[2] > red and not row.itemLines[3].scripts.OnUpdate)
    local needs = visibleQuest.items
    local carried = {item={name="Test sample", bags=1, bank=2}, count=0}
    visibleQuest.items, inventory.bankQuests[1] = {carried}, nil
    refreshInventory()
    assert(row.disclosure.visible and row.header.label.text:find("Ready", 1, true))
    assert(not line.visible and not row.objectives[1].visible)
    local compactHeight = row:GetHeight()
    row.disclosure.scripts.OnClick(row.disclosure)
    flush()
    assert(row:GetHeight() > compactHeight and line.visible and line.label.text:find("1 in bags · 2 in bank", 1, true))
    assert(not line.label.text:find("|T", 1, true), "A recycled row must clear the previous item's icon")
    assert(not line.scripts.OnUpdate and line.label.textColor[1] ~= 1, "Carried items must regain the normal text color")
    assert(row.objectives[1].visible and row.objectives[1].text == "Ready to turn in")
    row.header.scripts.OnClick(row.header, "LeftButton")
    assert(OpenedQuestID == 1)
    row.disclosure.scripts.OnClick(row.disclosure)
    flush()
    assert(row:GetHeight() == compactHeight)
    visibleQuest.items, inventory.bankQuests[1] = {{item=hides, count=0, shared=true}}, visibleQuest
    refreshInventory()
    assert(line.visible and line.scripts.OnUpdate and line.label.text:find("Shared bank pickup", 1, true))
    visibleQuest.items, C_QuestLog.IsComplete = needs, oldComplete
    refreshInventory()
end
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(tracker.bankButton.tooltip:find("return to the normal quest list") and tracker.bankButton.count.text=="" and tracker.bankMode.visible and not Routing("Nearby").selected())
assert(tracker.rows[2].visible and tracker.rows[2].header.questID==3, "bank view must include unwatched quests hidden by Nearby")
for _, f in ipairs(created) do assert(f.text~="Quest items", "the Bank button must not open a popup") end
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(not tracker.bankMode.visible and Routing("Nearby").selected() and saved.partyNearbyOnly and not tracker.rows[2].visible, "Back must restore previous filtering")
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
inventory = {items={},pickups={},byQuest={},bankQuests={},bagsKnown=true,bankLive=true}
addon.Tracker.InventoryChanged(inventory)
flush()
assert(tracker.empty.visible and tracker.empty.text=="No bank pickups to show.")
assert(tracker.bankButton.visible and tracker.bankButton.tooltip:find("return to the normal quest list") and tracker.bankButton.count.text=="")
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(tracker.bankButton.visible and tracker.bankButton.count.text=="")
do
    local items = {{id=6443,link="|Hitem:6443|h[Deviate Hide]|h",icon=133471,count=2,favorite=true}}
    local fishLink = "|Henchant:7751|h[Brilliant Smallfish]|h"
    local player = {name="Main", realm="Test Realm", faction="Horde", professions={
        [185]={name="Cooking",rank=42,cap=75,scannedAt=1,recipes={[2538]={name="Charred Wolf Meat",learned=true}}},
    }}
    local alt = {name="Bank alt", realm="Test Realm", faction="Horde", bank={at=1,containers={{label="Bank",size=2,items=items}}}}
    alt.professions = {
        [185]={name="Cooking",rank=150,cap=225,scannedAt=1,recipes={
            [7751]={name="Brilliant Smallfish",learned=true,link=fishLink},
            [7752]={name="Slitherskin Mackerel",learned=false},
        }},
        [333]={name="Enchanting",rank=40,cap=75,scannedAt=1,recipes={
            [7420]={name="Enchant Chest - Minor Health",learned=true},
        }},
    }
    addon.CharacterStorage = {Listen=function() end, Current=function() return player, "main" end,
        CharacterName=function(record) return record.name end, Characters=function()
        return {{key="main",record=player,current=true},{key="alt",record=alt,current=false}}
    end}
    local bankMoney = { test = { copper = 23456, at = 1 } }
    addon.CharacterStorage.Account = function() return { guildBankMoney = bankMoney } end
    player.money = { copper = 10506, at = 1 }
    alt.moneyGuildKey, alt.moneyGuildName = "test", "Test guild"
    assert(loadfile("CharacterMoney.lua"))("QuestLoom", addon)
    addon.CharacterMoney.Init()
    local snapshotGlow, snapshotTooltip
    local quote
    addon.CharacterStorage.SameRealm = function(key, realm)
        return key == "alt" and (realm == player.realm or realm == "")
    end
    addon.BagAuctionHighlights = {PriceContext=function() return true end,
        MaterialBuyout=function(ids, faction)
            if quote then
                assert(ids[1] == 6291)
                if not faction then return "42c", "2d", "Horde" end
                assert(faction == "Alliance")
                if quote == "missing" then return nil, nil, faction end
                return "75c", "4d", faction
            end
        end,
        ShowSnapshot=function(_, item, cache) if item and cache then snapshotGlow = item.id end end,
        AddSnapshotPrices=function(_, item, faction) snapshotTooltip = item.id == 6443 and faction == "Horde" end}
    assert(loadfile("ProfessionKnowledge.lua"))("QuestLoom", addon)
    assert(loadfile("CharacterMail.lua"))("QuestLoom", addon)
    assert(loadfile("CharacterInventoryView.lua"))("QuestLoom", addon)
    addon.CharacterInventoryView.Show()
    local window
    for _, candidate in ipairs(created) do if candidate.name == "QuestLoomCharacterInventory" then window = candidate end end
    assert(window and window:IsShown() and window.tabs[1].entry.current)
    do
        local oldTime = GetServerTime
        GetServerTime = function() return 90000 end
        alt.mail = {at=89900,messages={{items=items,expires=93600,money=0,cod=0}}}
        local search = window.itemSearch
        assert(search:IsShown())
        local carried = {[2]={id=6443,name="Deviate Hide",count=3}, [9]={id=6443,name="Deviate Hide",count=5}}
        player.bags = {at=89700,containers={{label="Backpack",items=carried}}}
        player.mail = {messages={{items=items,expires=89999},{items=items,sent=89000,expires=95000}}}
        alt.realm = "Other Realm"
        search:SetText("  ViATE Hi  ")
        assert(window.resultSummary.text:find("2 results") and window.headingCount==3 and window.slotCount==0)
        assert(window.headings[1].text:find("Deviate Hide") and not window.tabs[1]:IsShown())
        assert(window.headings[2].text:find("Main · Test Realm    Backpack ×8  ·  Mail (unconfirmed) ×2",1,true))
        assert(window.headings[3].text:find("Bank alt · Other Realm    Bank ×2  ·  Mail ×2",1,true))
        search:SetText("6443")
        assert(window.headingCount==3)
        search:SetText("644")
        assert(window.headingCount==1 and window.headings[1].text:find("No matches"))
        for i=1,31 do carried[10+i]={id=i,name=("Ore [%02d]"):format(i),count=1} end
        search:SetText("ore [")
        assert(window.resultPage==1 and window.next:IsShown())
        window.next:Click()
        assert(window.resultPage==2 and window.headings[1].text=="Ore [31]")
        window.previous:Click()
        assert(window.resultPage==1 and window.headings[1].text=="Ore [01]")
        player.bags, player.mail, alt.realm = nil, nil, player.realm
        search:SetText("")
        assert(window.tabs[1]:IsShown() and not window.next:IsShown() and window.character==player)
        window.mailButton:Click()
        assert(not search:IsShown())
        assert(window.showMail and window.slotCount==0 and window.headings[2].text:find("mailbox"))
        window.tabs[2]:Click()
        assert(window.showMail and window.headings[3].text:find("expires in 1h") and window.slots[1].item.id==6443)
        alt.mailHistory={{at=89900,name="Sample Sender",subject="Craft request",body="Heavy Woolen Pants |T123|t"}}
        window.historyButton:Click()
        assert(window.slotCount==0 and window.headings[3].text:find("From Sample Sender"))
        assert(window.headings[4].text=="Craft request" and window.headings[5].text=="Heavy Woolen Pants ||T123||t")
        window.clearHistory:Click()
        assert(alt.mailHistory and window.confirmClear)
        window.tabs[1]:Click()
        assert(not window.confirmClear and window.headingCount==2)
        window.tabs[2]:Click()
        window.clearHistory:Click()
        window.clearHistory:Click()
        assert(not alt.mailHistory and window.headingCount==2)
        window.historyButton:Click()
        assert(window.slots[1].item.id==6443)
        window.recipes:Click()
        assert(not window.showMail and window.showRecipes)
        addon.CharacterInventoryView.Show("alt","mail")
        assert(window.showMail and window.character==alt and not window.recipeSearch:IsShown())
        addon.CharacterInventoryView.ToggleInventory()
        assert(window:IsShown() and not window.showMail and window.character==player)
        GetServerTime = oldTime
    end
    assert(window.headings[1].text:find("On hand · 1|T", 1, true))
    local total = window.headings[2].text
    assert(total:find("Account total · 1|T", 1, true) and total:find("1 of 2 characters recorded", 1, true))
    window.tabs[2].scripts.OnClick(window.tabs[2])
    assert(window.headings[1].text:find("Log in", 1, true))
    assert(window.headings[2].text == total)
    assert(window.headings[3].text:find("Guild bank · Test guild · 2|T", 1, true))
    assert(window.headings[3].text:find("Last seen", 1, true))
    assert(window.slots[1].item == items[1] and snapshotGlow == 6443 and window.slots[1].star.visible)
    assert(window.slots[2].item == nil and window.slots[2].visible, "Keep empty bank slots visible")
    local hyperlink = GameTooltip.SetHyperlink
    GameTooltip.SetHyperlink = function(self, link) self.itemLink = link self.lines = {} end
    window.slots[1].scripts.OnEnter(window.slots[1])
    assert(GameTooltip.itemLink == items[1].link and snapshotTooltip and GameTooltip.lines[1] == "Stack of 2")
    local recipeView
    for _, candidate in ipairs(created) do
        if candidate.parent == window and candidate.text == "View recipes" then recipeView = candidate end
    end
    recipeView.scripts.OnClick(recipeView)
    local search = window.recipeSearch
    assert(search:IsShown() and window.recipeCount == 2, "Show only learned recipes")
    local recipeRow = window.recipeRows[1]
    recipeRow.scripts.OnEnter(recipeRow)
    assert(GameTooltip.itemLink == fishLink, "Use the saved recipe hyperlink on another character")
    search:SetText("  smallFISH  ")
    assert(window.recipeCount == 1 and recipeRow.label.text == "Brilliant Smallfish" and not window.recipeRows[2]:IsShown())
    window.tabs[1].scripts.OnClick(window.tabs[1])
    assert(window.recipeCount == 0 and search:GetText() == "  smallFISH  ")
    window.tabs[2].scripts.OnClick(window.tabs[2])
    search:SetText("enCHANTing")
    assert(window.recipeCount == 1 and recipeRow.label.text == "Enchant Chest - Minor Health")
    recipeRow.scripts.OnEnter(recipeRow)
    assert(GameTooltip.itemLink == "spell:7420", "Recipes saved before links were recorded still have tooltips")
    GameTooltip.SetHyperlink = function(self, link)
        if link == fishLink then error("Unknown link type") end
        self.itemLink = link
    end
    search:SetText("smallfish")
    recipeRow.scripts.OnEnter(recipeRow)
    assert(GameTooltip.itemLink == "spell:7751", "A rejected recipe link falls back to the spell tooltip")
    local tradeSkill, itemAPI = _G.C_TradeSkillUI, C_Item
    _G.C_TradeSkillUI = {GetRecipeSchematic=function(id)
        if id == 7751 then return {outputItemID=6290,reagentSlotSchematics={
            {required=true,quantityRequired=2,reagents={{itemID=6291}}},
        }} end
    end, GetRecipeRequirements=function() return {{name="Cooking Fire",met=false}} end}
    C_Item = {GetItemNameByID=function(id) if id == 6291 then return "Raw Brilliant Smallfish" end end}
    alt.bags = {containers={{items={{id=6291,count=1}}}}}
    alt.bank.containers[1].items[3] = {id=6291,count=3}
    player.bags = {containers={{items={{id=6291,count=90}}}}}
    GameTooltip.SetHyperlink = function(self, link) self.itemLink = link self.lines = {} end
    recipeRow.scripts.OnEnter(recipeRow)
    assert(GameTooltip.itemLink == "item:6290" and GameTooltip.lines[2] == "Materials per craft · Bank alt")
    assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 · 1 in bags · 3 in bank")
    assert(GameTooltip.lines[4] == "Requires Cooking Fire")
    _G.C_TradeSkillUI = nil
    recipeRow.scripts.OnEnter(recipeRow)
    assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 · 1 in bags · 3 in bank", "Preserve captured materials offline")
    do
        local original = GameTooltip.AddDoubleLine
        GameTooltip.AddDoubleLine = function(self, left, right) self:AddLine(left .. " / " .. right) end
        quote, alt.faction = true, "Alliance"
        recipeRow.scripts.OnEnter(recipeRow)
        assert(GameTooltip.lines[2] == "Materials per craft · Bank alt / AH min each")
        assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 / 75c")
        assert(GameTooltip.lines[4] == "  1 in bags · 3 in bank / 4d ago")
        assert(GameTooltip.lines[5] == "Requires Cooking Fire")
        alt.realm = ""
        recipeRow.scripts.OnEnter(recipeRow)
        assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 / 75c", "Use realm IDs when the realm text is blank")
        quote = "missing"
        recipeRow.scripts.OnEnter(recipeRow)
        assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 / No buyout")
        alt.realm, alt.faction, quote = nil, nil, true
        recipeRow.scripts.OnEnter(recipeRow)
        assert(GameTooltip.lines[2]:find("Current AH min each") and GameTooltip.lines[3]:find("42c"))
        alt.realm = "Another Realm"
        recipeRow.scripts.OnEnter(recipeRow)
        assert(GameTooltip.lines[3] == "Raw Brilliant Smallfish ×2 · 1 in bags · 3 in bank")
        GameTooltip.AddDoubleLine, alt.realm, alt.faction, quote = original, player.realm, "Horde", nil
    end
    _G.C_TradeSkillUI, C_Item = tradeSkill, itemAPI
    recipeView.scripts.OnClick(recipeView)
    assert(not search:IsShown() and not recipeRow:IsShown() and window.slots[1].item == items[1])
    recipeView:Click()
    window.scroll:SetVerticalScroll(120)
    addon.CharacterInventoryView.ToggleInventory()
    assert(window:IsShown() and window.character == player and not search:IsShown() and window.scroll:GetVerticalScroll() == 0,
        "The bag shortcut returns from an alt's recipes to the current character's inventory")
    addon.CharacterInventoryView.ToggleInventory()
    assert(not window:IsShown())
    addon.CharacterInventoryView.Show("alt", true)
    window:Hide()
    addon.CharacterInventoryView.ToggleInventory()
    assert(window:IsShown() and window.character == player and not search:IsShown())
    window:Hide()
    GameTooltip.SetHyperlink = hyperlink
    addon.CharacterInventoryView, addon.CharacterStorage, addon.BagAuctionHighlights = nil, nil, nil
    addon.CharacterMail = nil
    addon.ProfessionKnowledge = nil
    inventory.items, inventory.questTitlesByItem = {update}, {[update.id]={"Shared quest"}}
    addon.Tracker.ShowQuestItems()
    local details
    for _, frame in ipairs(created) do if frame.text == "Quest items" then details = frame.parent end end
    assert(details.text.text:find("|T133471:12:12|t Warsong Scout Update", 1, true))
    assert(details.text.text:find("Shared quest", 1, true))
    details:Hide()
end
do
    local enabled
    local previousLocations = addon.QuestieLocations
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
    local sharingAddon = {QuestieLocations=addon.QuestieLocations}
    assert(loadfile("PartyShare.lua"))("QuestLoom", sharingAddon)
    addon.PartyShare = sharingAddon.PartyShare
    addon.PartyShare.Init({})
    addon.PartyShare.Regions = function() return {{id=20, name="Test vale"}} end
    addon.PartyShare.OtherDungeons = function() return {} end
    addon.PartyQuestChat = {SetEnabled=function(value) enabled=value end}
    local sharing = ConfigMenu()["Party & Social"]
    assert(sharing.children["Clear queue"].action == addon.PartyShare.Clear)
    local filter = menu()
    sharing.children["Share filter · Current region"].native(nil, filter)
    assert(filter.scrollMode > 0)
    local refreshTab = addon.SettingsPanel.RefreshTab
    addon.SettingsPanel.RefreshTab = function(label) assert(label == "Party & Social") end
    local current = filter.children["Current region"]
    assert(current.selected() and not filter.children["All quests"].selected())
    local region = filter.children["Test vale"]
    local dungeon = filter.children["The Deadmines"]
    assert(not region.radio and not dungeon.radio and not filter.children["Classic dungeons"])
    region.click()
    dungeon.click()
    assert(dungeon.selected() and region.selected() and not current.selected() and not filter.children["All quests"].selected())
    assert(not saved.dungeonFocus and ConfigMenu()["Party & Social"].children["Share filter · 2 selected"])
    filter.children["All quests"].click()
    assert(filter.children["All quests"].selected() and not dungeon.selected() and not region.selected())
    current.click()
    assert(current.selected() and not filter.children["All quests"].selected())
    addon.SettingsPanel.RefreshTab = refreshTab
    local checkbox = sharing.children["Announce completions and reply with progress"]
    assert(not checkbox.selected())
    checkbox.click()
    assert(enabled and saved.partyQuestChat and checkbox.selected())
    checkbox.click()
    assert(enabled == false and saved.partyQuestChat == false)
    addon.PartyShare, addon.PartyQuestChat = nil, nil
    addon.QuestieLocations = previousLocations
    print("Verified scrollable party share filter and independent checkboxes in Party & Social")
end
print("Verified every item row, carried and banked counts, last-seen slot tooltips, Bank filter without a popup, and restoration of Nearby")
inventory.abandoned = {{title="Abandoned raptor quest", id=10,
    items={{item=feather,count=0,alsoActive=true}}}}
inventory.abandonedCount = 1
inventory.at=1764520000
inventory.bankLive=false
addon.Tracker.InventoryChanged(inventory)
flush()
local section=tracker.abandoned
assert(section.visible and section.header.label.text:find("+  Abandoned quests · 1  ·  1 item",1,true))
assert(not section.itemLines[1], "collapsed by default")
section.header:Click()
assert(saved.abandonedItemsExpanded and section.titles[1].text=="Abandoned raptor quest")
do
    local clicked
    section.actions.restartQuest=function(id) clicked=id return "Quest pickup location unknown." end
    assert(section.buttons[1].visible and section.buttons[1].text=="Add waypoint")
    section.buttons[1]:Click()
    flush()
    assert(clicked==10 and section.message.visible and section.message.text=="Quest pickup location unknown.")
    table.insert(inventory.abandoned,1,{id=11,title="Itemless quest",items={}})
    addon.Tracker.InventoryChanged(inventory)
    flush()
    assert(section.titles[1].text=="Itemless quest" and section.header.label.text:find("2  ·  1 item",1,true))
    section.buttons[1]:Click()
    assert(clicked==11, "a reused button must target the new quest")
    table.remove(inventory.abandoned,1)
    flush()
    assert(not section.message.visible and not section.buttons[2].visible)
end
local abandonedEntry=section.itemLines[1]
assert(abandonedEntry.visible and abandonedEntry.label.text:find("Sunscale Feather",1,true))
assert(abandonedEntry.label.text:find("active quest too",1,true))
abandonedEntry.scripts.OnEnter(abandonedEntry)
assert(itemTip.text=="Sunscale Feather" and not itemTip.icon.visible and itemTip.padding[3]==0)
assert(itemTip.lines[1]=="Abandoned quest · Abandoned raptor quest" and itemTip.lines[2]=="Also used by an active quest.")
assert(itemTip.lines[4]=="Bank last seen (1)  Main bank")
section.header.scripts.OnClick(section.header)
assert(not abandonedEntry.visible and not itemTip.visible and not section.buttons[1].visible)
inventory.pickups={feather}
inventory.bankQuests={[3]=unwatchedQuest}
addon.Tracker.InventoryChanged(inventory)
flush()
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(not section.visible, "abandoned items must not appear in the active-only bank view")
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(section.visible)
print("Verified collapsible abandoned section, menu shortcut, inventory slot tooltip, active quest warning and exclusion from Bank view")

grouped = true
local reviewState = "ready"
addon.IsDungeonQuest = function(info) return info.questID == 36 end
addon.QuestItems.GetActiveQuests = function()
    return { [31]={title="Protected class step"}, [32]={title="Lowest reward"},
        [33]={title="Worked on it"}, [34]={title="Server-only quest"},
        [35]={title="Higher reward"}, [36]={title="Native dungeon"},
        [37]={title="Ready hand-in"}, [38]={title="Banked quest item"}, [39]={title="Party objective"},
        [40]={title="Apprentice errand", header="Camping"} }
end
addon.QuestieLocations = {
    PrepareQuestReview = function() return reviewState end,
    QuestReviewRegion = function(id) if id == 32 then return "Silverpine Forest" end end,
    QuestChainRisk = function(id, category)
        if category == "Camping" then return "profession", "Apprentice errand", id end
        if id == 31 then return "class", "Final class quest", 101 end
        if id == 34 or reviewState == "unavailable" then return "unknown" end
        return "standalone"
    end,
}
C_QuestLog.GetQuestObjectives = function(id)
    return {{type="monster", numRequired=5, numFulfilled=id == 33 and 1 or 0, finished=false}}
end
C_QuestLog.IsComplete = function(id) return id == 37 end
local reviewMembership = C_QuestLog.IsUnitOnQuest
C_QuestLog.IsUnitOnQuest = function(unit,id) return id == 39 or reviewMembership(unit,id) end
GetQuestLogRewardXP = function(id) return id == 32 and 100 or 500 end
inventory.byQuest[38]={items={{item=feather,count=1}}}
ConfigMenu().Questing.children["Abandon advisor"].action()
local review
for _, frame in ipairs(created) do
    if frame.text == "Abandon advisor" then review=frame.parent end
end
assert(review)
local cautions=review.keepText.text
assert(review.text.text:find("Consider abandoning  ·  2",1,true) and #review.rows==2)
assert(review.rows[1].action.questID==32 and review.rows[1].label.text:find("Lowest reward",1,true))
assert(review.rows[1].label.text:find("Silverpine Forest  ·  100 XP",1,true))
assert(review.rows[2].action.questID==35 and review.rows[2].label.text:find("Region unknown",1,true))
assert(review.rows[2].label.text:find("Higher reward",1,true))
assert(cautions:find("Profession quest",1,true))
assert(cautions:find("Class quest ahead · Final class quest",1,true))
assert(cautions:find("Quest line could not be verified",1,true))
assert(cautions:find("Dungeon quest",1,true))
assert(cautions:find("Progress or quest items already collected",1,true))
assert(cautions:find("Ready to turn in",1,true))
assert(cautions:find("Shared with a party member",1,true))
do
    local opened, pending
    addon.OpenQuestActions=function(id) opened=id; return true end
    _G.QuestMapQuestOptions_AbandonQuest=function(id) pending=id end
    _G.StaticPopup_Visible=function(which) return which=="ABANDON_QUEST" and pending end
    local first, second = review.rows[1].action, review.rows[2].action
    second.scripts.OnClick(second)
    assert(pending==35 and review:IsShown(), "The second row opens that quest's confirmation")
    first.scripts.OnClick(first)
    assert(pending==35, "A second button cannot retarget an open confirmation")
    pending=nil
    C_QuestLog.CanAbandonQuest=function(id) return id ~= 32 end
    first.scripts.OnClick(first)
    assert(not pending and not opened and first.questID==35 and not review.rows[2]:IsShown(),
        "Rechecking may recycle the row but cannot abandon the replacement quest")
    C_QuestLog.CanAbandonQuest=nil
    addon.Tracker.ShowQuestReview()
    first.scripts.OnClick(first)
    assert(pending==32 and not opened)
    pending=nil
    _G.QuestMapQuestOptions_AbandonQuest=nil
    second.scripts.OnClick(second)
    assert(opened==35 and not review:IsShown(), "Clients without the confirmation helper open quest details")
    _G.StaticPopup_Visible=nil
end
reviewState = "unavailable"
addon.Tracker.ShowQuestReview()
assert(review.status.text:find("Enable QuestieDB",1,true))
assert(review.text.text:find("No recommended candidates.",1,true))
assert(not review.rows[1]:IsShown() and not review.rows[1].action.questID and not review.rows[2]:IsShown())
review:Hide()
grouped = false
C_QuestLog.IsUnitOnQuest = reviewMembership

local xpSort = Routing("Sort")
assert(xpSort.children["XP per minute"])
SetNearby(false)
xpSort.children["Gold per hour"].click()
assert(saved.partyQuestSort == "gold")
xpSort.children["XP per minute"].click()
assert(saved.partyQuestSort == "xp")
local estimate = {xp=860, seconds=120, rate=430}
do
    local width = tracker:GetWidth()
    local sample = {kind="objective", label="Shared quest", questNames={"Shared quest"},
        questIDs={1}, estimate=estimate, pickupCount=0, possiblePickupCount=0, mapName="Barrens"}
    local function SetWidth(value)
        tracker:SetWidth(value)
        addon.Tracker.SetRouteState(true, {sample}, 100, {[1]={estimate=estimate}})
        flush()
    end
    local roads = assert(tracker.roadButton)
    assert(not tracker.listControls and not tracker.nearby and not tracker.sortDropdown and not tracker.locationButton)
    SetWidth(380)
    local lock = assert(tracker.routeToggles.routeLock)
    assert(lock.parent == tracker.routeTools and tracker.routeToggles.stickToRoads.parent == lock.parent
        and tracker.greenButton.parent == lock.parent)
    local function CheckLockSize()
        assert(lock.icon.allPoints == lock and lock.icon.uv[1] == 6/32 and lock.icon.uv[2] == 25/32
            and lock.icon.uv[3] == 7/32 and lock.icon.uv[4] == 25/32, "Lock artwork fills the button in either state")
        assert(roads.icon:GetWidth() == 16 and roads.icon:GetHeight() == 16)
    end
    assert(lock.icon.texture == 525908 and not lock.selectedWash:IsShown())
    CheckLockSize()
    lock:Click()
    assert(lock.icon.texture == 525906 and lock.selectedWash:IsShown() and tracker.recalculate.enabled ~= false)
    CheckLockSize()
    lock:Click()
    assert(lock.icon.texture == 525908 and not lock.selectedWash:IsShown())
    assert(roads:GetText() == "" and roads.icon:IsShown(), "Show the road icon on a wide tracker")
    SetWidth(268)
    local shortcut = assert(tracker.strategyButton)
    assert(shortcut.parent == tracker.summary and shortcut.tooltip == "Routing Strategy")
    assert(shortcut.anchors.RIGHT[2] == tracker.guildMapButton and shortcut.texture)
    local advice = assert(tracker.waypointButton)
    assert(roads.parent == tracker.summary and roads.anchors.RIGHT[2] == shortcut)
    assert(advice.parent == tracker.summary and advice.anchors.RIGHT[2] == roads)
    assert(advice.symbol.text == "1" and advice.selectedWash:IsShown() and advice.tooltip:find("Waypoint advice · On",1,true))
    advice:Click()
    flush()
    assert(saved.routePaused and tracker.routeLabel.text == "Route paused")
    assert(advice.symbol.text == "II" and not advice.selectedWash:IsShown() and advice.tooltip:find("resume"))
    assert(tracker.routeLabel.anchors.TOPRIGHT[4] <= -117, "A narrow header reserves space for all four icons")
    advice:Click()
    flush()
    assert(not saved.routePaused and advice.symbol.text == "1" and advice.selectedWash:IsShown(),
        "Advice remains enabled even when the current region has no waypoints")
    SetWidth(268)
    assert(tracker.guildMapButton.tooltip:find("Guild Info > Sharing > Live profile", 1, true))
    assert(Routing()["Sort · XP/min"].children["XP per minute"].selected())
    assert(roads:GetText() == "" and roads.icon:IsShown(), "Keep the road icon on a narrow tracker")
    SetWidth(width)
    local sampleRow = tracker.rows[1]
    assert(sampleRow.objectives[1].fontObject == "GameFontHighlight"
        and sampleRow.objectives[2].fontObject == "GameFontHighlightSmall")
    assert(sampleRow.objectives[1].anchors.TOPLEFT[2] > sampleRow.header.anchors.TOPLEFT[2])
    assert(sampleRow.objectives[1].anchors.TOPLEFT[2] == sampleRow.objectives[2].anchors.TOPLEFT[2])
end
local inline = false
for _, frame in ipairs(created) do
    if type(frame.text) == "string" and frame.text:find("860 XP · ~2.0 min · ~430 XP/min",1,true) then inline=true end
end
assert(inline)
assert(tracker.rows[1].header.questID == 1)
print("Verified XP selector, inline estimate text, protected quests, ordered suggestions, and no-database caution")
GameTooltip.lines={}
addon.Tracker.AddStopEntries(GameTooltip,{questNames={"Find the hooves"},
    estimate={questXP=860,xp=1280,killXP=420,seconds=120,rate=640},
    spawnPlan={kills=8,locations=5,passes=2,firstDrops=1.6,assumedDrops=true,killXP=420}})
assert(GameTooltip.lines[2]:find("~1280 XP",1,true))
assert(GameTooltip.lines[3]:find("~8 kills",1,true) and GameTooltip.lines[3]:find("2 modeled passes",1,true))
assert(GameTooltip.lines[4]:find("1.6 expected quest drops",1,true) and GameTooltip.lines[4]:find("25%",1,true))
assert(GameTooltip.lines[5]:find("860 quest XP + ~420 kill XP",1,true))
print("Verified tooltip shows a spawn-volume and XP breakdown without adding tracker controls")

do
    local target = "Windsong Crawler (Lv 8-9)"
    local stop = {
        title = "Crab Season", questNames = {"Crab Season · " .. target}, targetLabel = target,
        estimate = {xp=1629, questXP=600, killXP=1029, seconds=492, rate=199},
        xpRoutePlan = {count=5, xp=8745, seconds=2862, travelSaved=600},
        spawnPlan = {kills=16, locations=20, passes=1, firstDrops=4, assumedDrops=true, killXP=1029},
        terrainHint = "Direct-line travel estimate",
    }
    GameTooltip.lines = {}
    addon.Tracker.AddStopEntries(GameTooltip, stop, {titleShown=true, compact=true})
    local lines = GameTooltip.lines
    assert(#lines == 4 and lines[1] == target and lines[2] == "~1629 XP · ~8.2 min total"
        and lines[3] == "~10.0 min less travel across 5 quests" and lines[4] == "Hold Shift for details")
    GameTooltip.lines = {}
    addon.Tracker.AddStopEntries(GameTooltip, stop, {titleShown=true, compact=false})
    local detail = table.concat(GameTooltip.lines, "\n")
    assert(detail:find("199 XP/min", 1, true) and detail:find("~8745 XP", 1, true)
        and detail:find("Direct-line travel estimate", 1, true) and detail:find("4.0 expected quest drops", 1, true))
end
print("Verified the Crab Season tooltip summary and its optional XP, route, and drop breakdown")

addon.QuestItems.GetActiveQuests = function() return {[77]={title="Collapsed quest"}} end
quests[#quests+1]={questID=55,title="Unwatched near objective",level=6}
quests[#quests+1]={questID=56,title="Unwatched across the zone",level=6}
C_QuestLog.GetNumQuestWatches=function() return 2 end
C_QuestLog.GetDistanceSqToQuest=function(id)
    if id==1 then return 100^2,true end
    if id==56 then return 1500^2,true end
    if id==77 then return 700^2,true end
end
saved.partyQuestSort="log"
local function shown(id)
    for _, r in ipairs(tracker.rows) do
        if r.visible and r.header.questID==id then return true end
    end
end
addon.Tracker.SetRouteState(true, {}, nil, {}, {[55]=520^2})
flush()
assert(saved.partyNearbyRange==1000 and not shown(55))
inventory.pickups={hides}
inventory.bankQuests={[1]=visibleQuest}
addon.Tracker.InventoryChanged(inventory)
flush()
tracker.bankButton.scripts.OnClick(tracker.bankButton, "RightButton")
assert(tracker.bankMode.visible and not Routing("Nearby").selected())
SetNearby(true)
assert(not tracker.bankMode.visible and saved.partyNearbyOnly and shown(55) and shown(77) and not shown(56))
local picker=Routing()["Nearby range · 1000 yd"]
assert(picker.children["1000 yd"].selected())
picker.children["250 yd"].click()
assert(saved.partyNearbyRange==250 and Routing("Nearby").selected() and shown(1) and not shown(55) and not shown(77))
Routing()["Nearby range · 250 yd"].children["1500 yd"].click()
assert(saved.partyNearbyRange==1500 and shown(1) and shown(55) and shown(56))
assert(Routing()["Nearby range · 1500 yd"])
print("Verified bank-view escape, range menu, exact boundary, collapsed and unwatched quests, and waypoint-distance fallback")
saved.terrainRouting,saved.terrainLearn=true,true
local submenu=ConfigMenu().Travel
local changes = terrainChanged
local roads = assert(tracker.roadButton)
do
    local green = assert(tracker.greenButton)
    assert(green.anchors.RIGHT[2] == tracker.routeToggles.stickToRoads and green.icon.texture == "Interface\\Icons\\INV_Misc_Note_05")
    assert(green.selectedWash:IsShown() and Routing()["Prioritize green turn-ins"].selected())
    sortChanged = false
    green:Click()
    assert(saved.ignoreGreenPriority and sortChanged and not green.selectedWash:IsShown())
    assert(green.tooltip:find("Off", 1, true) and not Routing()["Prioritize green turn-ins"].selected())
    Routing()["Prioritize green turn-ins"].click()
    assert(not saved.ignoreGreenPriority and green.selectedWash:IsShown())
end
assert(not roads.selectedWash:IsShown() and not submenu.children["Stick to roads"].selected())
roads:Click()
assert(saved.stickToRoads and roads.selectedWash:IsShown() and submenu.children["Stick to roads"].selected())
assert(roads.tooltip:find("On", 1, true) and tracker.routeToggles.stickToRoads.selectedWash:IsShown())
submenu.children["Stick to roads"].click()
assert(not saved.stickToRoads and not roads.selectedWash:IsShown() and terrainChanged == changes + 2)
assert(not tracker.routeToggles.stickToRoads.selectedWash:IsShown())
assert(submenu.children["Use mapped and learned ground paths"].selected())
assert(submenu.children["Learn from my ground travel"].selected())
submenu.children["Learn from my ground travel"].click()
assert(saved.terrainRouting and saved.terrainLearn==false and terrainChanged == changes + 3)
submenu.children["Use mapped and learned ground paths"].click()
assert(saved.terrainRouting==false and terrainChanged == changes + 4)
GameTooltip.lines={}
addon.Tracker.AddStopEntries(GameTooltip,{questNames={"Test stop"},terrainHint="Mapped Hillsbrad bridge"})
assert(GameTooltip.lines[2]=="Mapped Hillsbrad bridge")
print("Verified tracker terrain controls and map tooltip, with nearby and bank UI still passing")
assert(loadfile("QuestieLocations.lua"))("QuestLoom",addon)
quests[#quests+1]={isHeader=true,title="Wailing Caverns"}
quests[#quests+1]={questID=914,title="Leaders of the Fang"}
quests[#quests+1]={isHeader=true,title="Shadowfang Keep"}
quests[#quests+1]={questID=1013,title="The Book of Ur"}
addon.QuestItems.GetActiveQuests=function() return {[1486]={title="Deviate Hides",header="Wailing Caverns"}} end
GetInstanceInfo=function() return "Wailing Caverns","party" end
do
    local preview, expanded
    tracker.lootDrawer = {ShowDungeon=function(_, key, showGuide) preview, expanded = key, showGuide end}
    tracker.dungeonMode.scripts.OnClick(tracker.dungeonMode)
    local popups, fills = {}, {}
    for depth = 1, 5 do
        local popup = CreateFrame("Frame", nil, UIParent)
        popup.level = 9500 + depth
        function popup:GetFrameLevel() return self.level end
        function popup:SetFrameLevel(level) self.level = level end
        local lookup = getmetatable(popup).__index
        getmetatable(popup).__index = function(frame, key)
            assert(key ~= "CreateTexture", "Menu compositor disallows even looking up CreateTexture")
            return lookup(frame, key)
        end
        function popup:AttachTexture()
            self.attached = widget.CreateTexture(self, nil, "ARTWORK")
            return self.attached
        end
        -- Professions and Share filter use Blizzard's child ScrollBox at depths 2 and 4.
        if depth % 2 == 0 then popup.ScrollBox = CreateFrame("Frame", nil, popup) end
        context.acquire(popup)
        local texture = assert(popup.attached)
        assert(texture.parent == popup and texture.layer == "BACKGROUND" and texture.sublevel < 0,
            "Use the popup's own background so the scroll list cannot be covered by a sibling frame")
        assert(texture:IsShown() and texture.color[4] == 1)
        if depth > 1 then assert(popup.level > popups[depth - 1].level + 20, "Cover the previous menu's labels") end
        if depth == 2 then
            popup.ScrollBox.entry = CreateFrame("Button", nil, popup.ScrollBox)
            function popup:GetChildren() return self.ScrollBox end
            function popup.ScrollBox:GetChildren() return self.entry end
            popup.ScrollBox.entry:SetFrameLevel(popup.level + 80)
        elseif depth >= 3 then
            -- A late layout pass should still keep deeper menus above earlier rows.
            local watcher = created[#created-1]
            popup.level = 9500 + depth
            watcher.scripts.OnUpdate(watcher)
            assert(not watcher.scripts.OnUpdate and popup.level > popups[depth-1].level
                and popup.level > popups[2].level + 80)
        end
        popups[depth], fills[depth] = popup, texture
    end
    local function Release(popup)
        context.release(popup)
        -- The compositor reclaims its attachments before another menu opens.
        popup.attached:Hide()
        popup.attached = nil
    end
    Release(popups[5])
    Release(popups[4])
    assert(not fills[4]:IsShown() and fills[3]:IsShown())
    local count = #created
    context.acquire(popups[4])
    assert(#created == count + 1 and not fills[4]:IsShown(), "Reuse only the watcher when switching dungeons")
    fills[4] = assert(popups[4].attached)
    assert(fills[4]:IsShown() and fills[4].layer == "BACKGROUND" and fills[4].color[4] == 1)
    for depth = 4, 1, -1 do
        Release(popups[depth])
        assert(not fills[depth]:IsShown(), "Leave Blizzard's pooled menus clean")
    end
    local category = ConfigMenu().Questing.children["Dungeon filter"].children["Forever dungeons"]
    local alcaz = category.children["Alcaz Prison  ·  Lv 48–53"]
    assert(alcaz.radio and not alcaz.respond and not next(alcaz.children))
    assert(not preview and not expanded and not saved.dungeonFocus)
    tracker.lootDrawer = nil
end
local dungeonMenu=ConfigMenu().Questing.children["Dungeon filter"]
assert(dungeonMenu.children["All quests"].selected())
assert(dungeonMenu.children["Current dungeon · Wailing Caverns"])
dungeonMenu.children["Classic dungeons"].children["Wailing Caverns  ·  Lv 15–25"].click()
assert(saved.dungeonFocus=="wailingcaverns" and dungeonChanges==1)
assert(tracker.dungeonMode.visible and tracker.dungeonMode.text == "Wailing Caverns")
assert(tracker.dungeonMode.menuArrow.texture == "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
assert(shown(914) and shown(1486) and not shown(1013) and not shown(1))
assert(not Routing("Nearby").selected() and saved.partyNearbyOnly)
tracker.dungeonMode.scripts.OnClick(tracker.dungeonMode)
context.children["Classic dungeons"].children["Shadowfang Keep  ·  Lv 22–30"].click()
assert(saved.dungeonFocus=="shadowfangkeep" and shown(1013) and not shown(914))
tracker.dungeonMode.scripts.OnClick(tracker.dungeonMode)
context.children["All quests"].click()
assert(not saved.dungeonFocus and not tracker.dungeonMode.visible and Routing("Nearby").selected() and dungeonChanges==3)
ConfigMenu().Questing.children["Dungeon filter"].children["Current dungeon · Wailing Caverns"].action()
assert(saved.dungeonFocus=="wailingcaverns")
SetNearby(true)
assert(not saved.dungeonFocus and Routing("Nearby").selected() and dungeonChanges==5)
do
    local stops = {}
    addon.Tracker.SetRouteState(false, stops, nil, {})
    flush()
    automaticFocus = "wailingcaverns"
    addon.Tracker.SetRouteState(false, stops, nil, {})
    flush()
    assert(tracker.dungeonMode.visible and shown(914) and not shown(1013) and not Routing("Nearby").selected(),
        "The tracker updates its filter and Nearby control even with routing paused")
    tracker.dungeonMode.scripts.OnClick(tracker.dungeonMode)
    local automatic = context.children["Automatically focus current dungeon"]
    local questing = ConfigMenu().Questing.children
    local focus = questing["Automatically focus current dungeon"]
    assert(automatic.selected() and saved.autoDungeonFocus == nil and focus.selected())
    assert(not questing["Dungeon filter · Wailing Caverns"].children["Automatically focus current dungeon"])
    focus.click()
    assert(not automatic.selected() and not ConfigMenu().Questing.children["Automatically focus current dungeon"].selected())
    assert(saved.autoDungeonFocus == false and not tracker.dungeonMode.visible and Routing("Nearby").selected())
    focus.click()
    assert(saved.autoDungeonFocus and focus.selected() and tracker.dungeonMode.visible and not saved.dungeonFocus)
    saved.autoDungeonFocus, automaticFocus = nil, nil
    addon.Tracker.SetRouteState(false, stops, nil, {})
    flush()
end
print("Verified dungeon picker, current dungeon, selected label, exact list, collapsed quest, and restoring Nearby")

SetNearby(false)
saved.partyQuestSort="log"
C_QuestLog.GetNumQuestWatches=function() return 3 end
local function stop(title,ids)
    return {kind="objective",label=title,questNames={title},questIDs=ids,
        pickupCount=0,possiblePickupCount=0,mapName="Tirisfal Glades"}
end
local stops={stop("Solo quest",{2})}
do
    local vendor = stop("Merchant", {})
    vendor.vendorFree, vendor.mapID = 0, 21
    vendor.kind, vendor.vendorGiver = "vendor", "1:123"
    addon.Tracker.SetRouteState(true, {vendor}, 45, {})
    flush()
    local function questRow(id)
        for _, questFrame in ipairs(tracker.rows) do
            if questFrame.visible and questFrame.header.questID == id then return questFrame end
        end
        error("Missing quest " .. id)
    end
    local task = tracker.taskRows[1]
    local model = task.stopPortrait
    assert(not tracker.stopPortrait and not tracker.routeDetail.visible and tracker.routeLabel.text=="Route · 1 stop")
    assert(model.creature==123 and model.zoom==1 and model:GetAlpha()==1 and task.portraitReady)
    assert(task.label.anchors.TOPLEFT[2] == 24 and model:GetWidth() == 36 and model:GetHeight() == 36)
    assert(-model.anchors.TOPLEFT[5] >= task.label:GetStringHeight() and task.detail.anchors.TOPLEFT[4] > model:GetWidth())
    assert(task:GetHeight() >= -model.anchors.TOPLEFT[5] + model:GetHeight())
    local plan = {kind="hearth", index=2, name="The Sepulcher"}
    local itinerary = {vendor, stops[1]}
    addon.Tracker.SetRouteState(true, itinerary, 45, {}, nil, nil, plan)
    flush()
    assert(task.hearthHint:IsShown() and task.hearthHint.text:find("to The Sepulcher after completing", 1, true))
    addon.Tracker.SetRouteState(true, itinerary, 45, {})
    flush()
    assert(not task.hearthHint:IsShown(), "Withdraw hearth instructions even if the route table hasn't changed")
    addon.Tracker.SetRouteState(true, {vendor}, 25, {})
    assert(model.calls==1, "Moving toward the same NPC must not restart its animation")
    local handin = stop("Hand-in", {2})
    handin.questID, handin.kind, handin.turnInGiver = 2, "turnIn", "1:456"
    addon.Tracker.SetRouteState(true, {handin}, 20, {})
    flush()
    assert(not model:IsShown())
    local handRow = questRow(2)
    if not handRow.detailsExpanded then handRow.disclosure:Click() flush() end
    model = handRow.stopPortrait
    assert(model.creature==456 and model.zoom==1 and handRow.portraitReady)
    handin.turnInGiver = "1:999"
    addon.Tracker.SetRouteState(true, {handin}, 15, {})
    flush()
    assert(model.calls==4 and not handRow.portraitReady and handRow.header.anchors.TOPLEFT[2]==24)
    model.file = 1099
    model.scripts.OnModelLoaded(model)
    flush()
    assert(model.zoom==1 and handRow.portraitReady)
    handin.turnInGiver = "2:123"
    addon.Tracker.SetRouteState(true, {handin}, 10, {})
    flush()
    assert(not model:IsShown() and not model.file and handRow.header.anchors.TOPLEFT[2]==24)
    addon.Tracker.SetRouteState(true, {handin, vendor}, 20, {}, nil, nil, plan)
    flush()
    assert(handRow.hearthHint:IsShown() and handRow.hearthHint.text ==
        "|TInterface\\Icons\\INV_Misc_Rune_01:14:14|t to The Sepulcher after completing")
    handRow.disclosure:Click()
    flush()
    assert(not handRow.hearthHint:IsShown(), "Folded waypoint titles stay unchanged")
    handRow.disclosure:Click()
    flush()
    vendor.vendorGiver = "1:999"
    addon.Tracker.SetRouteState(true, {vendor}, 5, {})
    addon.Tracker.SetRouteState(true, {stops[1]}, 4, {})
    flush()
    model = task.stopPortrait
    assert(model.calls==1 and not model:IsShown(), "Coalesce updates before loading a new model")
    local oldGUID, units = UnitGUID, {}
    UnitGUID = function(unit) return units[unit] end
    vendor.label, vendor.vendorGiver = "Derak Nightfall", "1:2397"
    addon.Tracker.SetRouteState(true, {vendor}, 45, {})
    flush()
    assert(model.creature==2397 and not model.unit)
    units.target = "Creature-0-1-0-1-2397-ABCDE"
    events.scripts.OnEvent(events, "PLAYER_TARGET_CHANGED")
    flush()
    assert(model.unit=="target" and model.zoom==1 and model.file==98765)
    units.npc = units.target
    events.scripts.OnEvent(events, "MERCHANT_SHOW")
    units.target = "Creature-0-1-0-1-2398-DEF"
    events.scripts.OnEvent(events, "PLAYER_TARGET_CHANGED")
    flush()
    assert(model.unit=="npc" and model.calls==2, "Use Derak's live appearance while trading")
    units.npc = nil
    events.scripts.OnEvent(events, "MERCHANT_CLOSED")
    flush()
    assert(not model.unit and model.creature==2397 and model.calls==3, "Never use a different NPC's appearance")
    local priorQuests, priorWatches = quests, C_QuestLog.GetNumQuestWatches
    quests = {{questID=556, title="Stone Tokens"}, {questID=2, title="Solo quest"}}
    C_QuestLog.GetNumQuestWatches = function() return 2 end
    local tokens = stop("Stone Tokens", {556})
    tokens.questID, tokens.npcID = 556, 321
    tokens.spawnPlan = {npcID=322, label="Example wizard"}
    tokens.vendorGiver, tokens.turnInGiver = "1:2397", "1:123"
    units.target = "Creature-0-1-0-1-2397-ABCDE"
    addon.Tracker.SetRouteState(true, {tokens, vendor}, 908, {})
    flush()
    local tokenRow = questRow(556)
    assert(not task.expanded and not model:IsShown(), "The closed vendor row hides its portrait")
    task.disclosure:Click()
    flush()
    assert(model.creature==2397 and model.unit=="target" and model:IsShown())
    if tokenRow.detailsExpanded then tokenRow.disclosure:Click() flush() end
    assert(not tokenRow.portraitReady and tokenRow.header.anchors.TOPLEFT[2]==24)
    tokenRow.disclosure:Click()
    flush()
    model = tokenRow.stopPortrait
    assert(model:GetWidth() == 36 and model:GetHeight() == 36 and tokenRow.header.anchors.TOPLEFT[2] == 24)
    assert(-model.anchors.TOPLEFT[5] > tokenRow.header:GetHeight() and tokenRow:GetHeight() >= 36 - model.anchors.TOPLEFT[5])
    assert(tokenRow.objectives[1].anchors.TOPLEFT[2] > model.anchors.TOPLEFT[4] + model:GetWidth())
    assert(tracker.focusID == 556 and model.kind == "PlayerModel" and model.creature == 322 and model.zoom == 1 and not model.unit,
        "Use the first waypoint's specific farming enemy, even when a merchant is still targeted")
    addon.MonsterIcons.SetStyle("sword")
    assert(model:IsShown() and model.creature == 322 and task.stopPortrait.unit == "target",
        "Sword map markers leave the animated monster and merchant models intact")
    model.scripts.OnEnter(model)
    assert(GameTooltip.lines[1] == "Click to view drops" and #GameTooltip.lines == 1)
    local oldDrawer, clicked = tracker.lootDrawer
    tracker.lootDrawer = {ShowCreature=function(_, id) clicked = id end}
    model.scripts.OnMouseUp(model, "LeftButton")
    assert(clicked == 322, "Clicking a waypoint portrait opens its creature's drops")
    tracker.lootDrawer = oldDrawer
    model.scripts.OnLeave(model)
    units.target = "Creature-0-1-0-1-322-ABC"
    events.scripts.OnEvent(events, "PLAYER_TARGET_CHANGED")
    assert(model.unit == "target" and model.zoom == 1, "The matching live enemy supplies the animated model")
    units.target = "Creature-0-1-0-1-2397-ABCDE"
    events.scripts.OnEvent(events, "PLAYER_TARGET_CHANGED")
    assert(not model.unit and model.creature == 322 and model.file == 422)
    tokens.spawnPlan = {npcID=999}
    addon.Tracker.SetRouteState(true, {tokens, vendor}, 750, {})
    flush()
    assert(not tokenRow.portraitReady and not model.file and model:GetAlpha() == 0,
        "A loading monster never shows the previous enemy or the map sword")
    local staleLoad = model.scripts.OnModelLoaded
    tokens.spawnPlan = nil
    addon.Tracker.SetRouteState(true, {tokens, vendor}, 740, {})
    flush()
    staleLoad(model)
    assert(model.creature == 321 and model.file == 421 and tokenRow.portraitReady,
        "Refresh the animated enemy even when the quest ID stays the same and map markers use swords")
    addon.MonsterIcons.SetStyle("portrait")
    tokens.manualQuestID, tokens.questIDs = 2, {556,2}
    tokens.pickups = {{kind="pickup", questID=2, title="Another quest", pickupGiver="1:456"}}
    addon.Tracker.SetRouteState(true, {tokens}, 730, {})
    flush()
    if not questRow(2).detailsExpanded then questRow(2).disclosure:Click() flush() end
    local other = questRow(2).stopPortrait
    assert(tracker.focusID == 2 and other.creature == 456 and model.creature == 321, "Each grouped action owns its portrait")
    tokens.pickups[1].pickupGiver = "2:456"
    addon.Tracker.SetRouteState(true, {tokens}, 730, {})
    flush()
    assert(not other:IsShown() and model:IsShown(), "An object pickup never inherits the grouped enemy")
    local trainer = stop("Class instructor", {})
    trainer.kind, trainer.npcID, trainer.mapID, trainer.detail = "trainer", 345, 21, "Mage Trainer · Check level 34 skills"
    addon.Tracker.SetRouteState(true, {trainer, tokens}, 100, {})
    flush()
    assert(task.stopPortrait.creature == 345 and task.label.text:find("Train", 1, true))
    assert(task.detail.text:find("Mage Trainer", 1, true) and not tracker.routeDetail.visible)
    tracker.collapse:Click()
    flush()
    assert(not tracker.summary:IsShown() and task.stopPortrait:IsVisible() and tokenRow.stopPortrait:IsVisible())
    tracker.collapse:Click()
    flush()
    tokenRow.disclosure:Click()
    task.disclosure:Click()
    flush()
    assert(not model:IsShown() and not task.stopPortrait:IsShown() and tokenRow:GetHeight()==tokenRow.header:GetHeight())
    local bank = stop("Town banker", {})
    bank.kind, bank.npcID, bank.mapID, bank.detail = "bank", 456, 21, "Withdraw 4 × Deviate Hide"
    addon.Tracker.SetRouteState(true, {bank, tokens}, 100, {})
    flush()
    assert(task.label.text:find("Bank pickup", 1, true) and task.detail.text == bank.detail)
    assert(task.stopPortrait.creature == 456 and task.stopPortrait:IsShown())
    local button = task.bankPickup
    assert(button:IsShown() and button.icon.texture == addon.BankRoute.WorldMarker.fallback and button:GetWidth() == 32)
    task.disclosure:Click()
    flush()
    assert(not task.detail:IsShown() and button:IsShown() and task:GetHeight() >= button:GetHeight())
    button:Click()
    assert(addon.withdrawn == bank and not task.expanded)
    addon.Tracker.SetRouteState(true, {trainer, tokens}, 100, {})
    flush()
    assert(not button:IsShown() and task.label.anchors.TOPRIGHT[2] == -4, "Recycled task rows release the bag slot")
    quests, C_QuestLog.GetNumQuestWatches = priorQuests, priorWatches
    UnitGUID = oldGUID
end
for i=2,9 do stops[i]=stop("Pickup",{70000+i}) end
stops[10]=stop("Shared quest",{1})
addon.Tracker.SetRouteState(true,stops,nil,{})
flush()
assert(tracker.rows[1].header.questID==1)
assert(tracker.rows[1].header.label.text:find("10.|r",1,true))
assert(tracker.rows[2].header.label.text:find("1.|r",1,true))
assert(tracker.rows[3].visible and not tracker.rows[3].header.label.text:find("|r",1,true), "must not number an unrouted quest")
local completionMenu = Routing("Sort")
for _, label in ipairs({"Least travel", "Avoid return trips", "Quest name"}) do
    assert(not completionMenu.children[label], "Removed from the single sort menu: " .. label)
end
completionMenu.children["Quest log order"].click()
local completionChoice = completionMenu.children.Completionist
assert(completionChoice.selectionIgnored and not completionChoice.selected())
sortChanged = false
completionChoice.click()
assert(completionChoice.selected() and sortChanged and saved.partyQuestSort == "log")
assert(tracker.rows[1].header.questID == 2 and tracker.rows[2].header.questID == 1)
addon.Tracker.SetRouteState(true,stops,nil,{})
assert(tracker.routeDetail.text:find("Completionist", 1, true))
completionChoice.click()
assert(not completionChoice.selected() and tracker.rows[1].header.questID == 1)
addon.Tracker.SetRouteState(true,{stop("Grouped",{1,2})},nil,{})
flush()
assert(tracker.rows[1].header.label.text:find("1.|r",1,true) and tracker.rows[2].header.label.text:find("1.|r",1,true))
do
    local area = stop("The Chill of Death", {1})
    local active = {area}
    area.questID, area.targetLabel, area.inSearchArea = 1, "Duskbat", true
    addon.Tracker.SetRouteState(true, active, 125, {}, {}, {[1]=125^2})
    flush()
    assert(tracker.routeDetail.text == "In search area · Duskbat")
    assert(not tracker.routeDetail.visible and tracker.rows[1].header.label.text:find("In search area", 1, true))
    assert(not tracker.rows[1].header.label.text:find("125 yd", 1, true))
    area.inSearchArea = false
    addon.Tracker.SetRouteState(true, active, 125, {}, {}, {[1]=125^2})
    flush()
    assert(tracker.routeDetail.text:find("125 yd", 1, true) and not tracker.rows[1].header.label.text:find("125 yd", 1, true))
end
local groupedStop = stop("Grouped",{1,2})
groupedStop.turnInCount = 2
addon.Tracker.SetRouteState(true,{groupedStop},310,{}, {[1]=301^2,[2]=310^2}, {[1]=310^2,[2]=310^2})
flush()
for i = 1, 2 do
    local groupedRow = tracker.rows[i]
    assert(not groupedRow.header.label.text:find("310 yd",1,true))
    local folded = groupedRow.collapsed
    if folded then groupedRow.disclosure:Click() flush() end
    assert(groupedRow.distance:IsVisible() and groupedRow.distance.text == "310 yd")
    if folded then
        groupedRow.disclosure:Click()
        flush()
        assert(not groupedRow.distance:IsShown())
    end
end
assert(tracker.routeDetail.text == "Turn in 2 quests here  ·  310 yd")
GameTooltip.lines = {}
tracker.rows[1].header.scripts.OnEnter(tracker.rows[1].header)
assert(table.concat(GameTooltip.lines," "):find("Game marker distance: 100 yd",1,true))
saved.partyNearbyRange = 250
SetNearby(true)
assert(shown(1) and not shown(2), "Nearby still uses game distance before the candidate fallback")
SetNearby(false)
saved.partyNearbyRange = 1500
addon.Tracker.SetRouteState(false,{},nil,{})
flush()
assert(not tracker.rows[1].header.label.text:find("1.|r",1,true), "must clear number when route pauses")
print("Verified route indices in quest log order, multi-digit numbers, grouped stops, unrouted rows and clearing on pause")
-- The pinned comparison follows the route identity even when a filter hides
-- the current row. All names, counts, and readiness come from this fixture.
do
    local oldRoster, wasGrouped, oldObjectives = roster, grouped, C_QuestLog.GetQuestObjectives
    local oldDistance = C_QuestLog.GetDistanceSqToQuest
    C_QuestLog.GetDistanceSqToQuest = function() return 500^2, true end
    C_QuestLog.GetQuestObjectives = function() return {{text="1/10 Harpies"}} end
    local oldTooltip, oldComplete, oldTitle = C_TooltipInfo.GetQuestPartyProgress, C_QuestLog.IsComplete, C_QuestLog.GetTitleForQuestID
    local reads, progress = 0, { { type=2, leftText="5/10 Harpies" } }
    roster, grouped = { party1="TestHunter" }, true
    C_QuestLog.IsComplete = function(id) return id == 2 end
    C_QuestLog.GetTitleForQuestID = function(id) return id == 2 and "Solo quest" or "Shared quest" end
    C_TooltipInfo.GetQuestPartyProgress = function(id)
        if id ~= 1 then return end
        reads = reads + 1
        local lines = { { type=1, leftText="TestHunter" } }
        for _, line in ipairs(progress) do lines[#lines+1] = line end
        return { lines=lines }
    end
    local first = stop("Shared quest", {1, 2})
    first.questID, first.kind = 1, "objective"
    local oldPalette = _G.QuestDifficultyColors
    _G.QuestDifficultyColors = { difficult = { r = .93, g = .88, b = .04 } }
    local priorities = { [1] = { difficulty = "yellow", level = 6, difficultyTier = 3 },
        [2] = { difficulty = "green", level = 3, difficultyTier = 3 } }
    addon.Tracker.SetRouteState(true, {first}, 200, priorities, {}, {})
    flush()
    assert(reads == 1, "The party summary and row must share the same native progress read")
    assert(tracker.focusKind == "Current quest" and tracker.focusTitle == "Shared quest +1 more")
    assert(tracker.partyProgress.visible and tracker.partyProgress.text == "You · 1/10    TestHunter · 5/10")
    local current, other = tracker.rows[1], tracker.rows[2]
    assert(current.focusWash.visible and current.rule.width == 4 and current.header.label.text:find("NOW", 1, true))
    assert(current.header.label.textColor[1] == .93 and current.header.label.textColor[2] == .88,
        "The NOW row keeps the map's yellow difficulty color")
    assert(other.header.label.textColor[2] == .75, "Each quest at a shared stop has its own difficulty color")
    assert(current.objectives[1].text == "You · 1/10 Harpies")
    assert(not other.focusWash.visible and not other.header.label.text:find("NOW", 1, true))
    do
        local previous = C_QuestLog.GetQuestObjectives
        C_QuestLog.GetQuestObjectives = function()
            return {{type="object", text="Use lever"}, {type="monster", text="Speak with the guard"}}
        end
        events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
        flush()
        assert(current.objectives[1].text:find("BinderGossipIcon:0|t Use lever", 1, true))
        assert(current.objectives[2].text:find("GossipGossipIcon:0|t Speak with the guard", 1, true))
        C_QuestLog.GetQuestObjectives = previous
    end
    local wasComplete, priorBank = C_QuestLog.IsComplete, inventory.bankQuests
    inventory.bankQuests = {}
    C_QuestLog.IsComplete = function() return true end
    priorities[1].difficultyTier = 2
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(current.header.label.text:find("Ready · Near grey", 1, true) and
        current.header.label.text:find("Party in progress", 1, true) and not current.header.party.visible)
    current.disclosure.scripts.OnClick(current.disclosure)
    flush()
    priorities[1].difficultyTier = 3
    quests[1], quests[2] = quests[2], quests[1]
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(current.header.questID == 2 and not current.objectives[1].visible)
    assert(other.header.questID == 1 and other.header.party.visible and other.objectives[1].visible)
    events.scripts.OnEvent(events, "QUEST_REMOVED", 1)
    flush()
    assert(not other.objectives[1].visible, "A repeat of the same quest starts compact")
    quests[1], quests[2] = quests[2], quests[1]
    C_QuestLog.IsComplete, inventory.bankQuests = wasComplete, priorBank
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    local compactShift, compactHeight = tracker.listShift, current:GetHeight()
    tracker.partyProgress.GetStringHeight = function() return 36 end
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(tracker.listShift == compactShift and current:GetHeight() == compactHeight + 24
        and tracker.partyProgress.anchors.TOPLEFT[2] == current.header, "Wrapped progress belongs to the current row")
    tracker.partyProgress.GetStringHeight = nil
    saved.partyNearbyRange = 250
    SetNearby(true)
    assert(not shown(1) and tracker.partyProgress.text:find("TestHunter · 5/10", 1, true))
    progress = { {type=2, leftText="10/10 Harpies", completed=true}, {type=2, leftText="1/2 Feathers"} }
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(tracker.partyProgress.text:find("TestHunter · 1/2 objectives", 1, true))
    progress[2] = {type=2, leftText="2/2 Feathers"}
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(tracker.partyProgress.text:find("TestHunter · Objectives done", 1, true))
    progress = { {type=2, leftText="Quest Complete"} }
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(tracker.partyProgress.text:find("TestHunter · Ready to turn in", 1, true))
    SetNearby(false)
    local oldGUID, oldSurface = UnitGUID, _G.TooltipUtil
    UnitGUID = function(unit) return "test-guid-" .. unit end
    _G.TooltipUtil = { SurfaceArgs = function(line)
        for _, arg in ipairs(line.args) do line[arg.field] = arg.value end
    end }
    C_TooltipInfo.GetQuestPartyProgress = function(id)
        if id == 1 then return {lines={
            {type=1, leftText="Unmatched display alias", guid="test-guid-party1"},
            {type=2, leftText="Gather feathers", args={{field="numFulfilled",value=3},{field="numRequired",value=8}}},
        }} end
    end
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(tracker.partyProgress.text:find("TestHunter · 3/8", 1, true), "Use native counters and roster identity")
    GameTooltip.lines = {}
    tracker.partyDetails.scripts.OnEnter(tracker.partyDetails)
    assert(table.concat(GameTooltip.lines," "):find("Gather feathers · 3/8", 1, true))
    UnitGUID, _G.TooltipUtil = oldGUID, oldSurface
    C_TooltipInfo.GetQuestPartyProgress = function(id)
        if id == 1 then return {lines={{type=1,leftText="TestHunter"},{type=2,leftText="Quest Complete"},
            {type=1,leftText="TestShaman"},{type=2,leftText="4/5 Turnips"}}} end
    end
    roster = oldRoster
    events.scripts.OnEvent(events, "GROUP_ROSTER_UPDATE")
    flush()
    assert(tracker.partyProgress.text:find("1 ready", 1, true) and tracker.partyProgress.text:find("1 offline", 1, true)
        and tracker.partyProgress.text:find("1 unknown", 1, true))
    GameTooltip.lines = {}
    tracker.partyDetails.scripts.OnEnter(tracker.partyDetails)
    assert(table.concat(GameTooltip.lines, " "):find("TestShaman · Offline", 1, true))
    assert(not table.concat(GameTooltip.lines, " "):find("4/5 Turnips", 1, true), "Ignore stale offline counts")
    roster = {party4="TestShaman"}
    events.scripts.OnEvent(events, "UNIT_CONNECTION", "party4", false)
    flush()
    assert(not tracker.partyProgress.visible and not tracker.partyDetails.visible and current.focusWash.visible,
        "When the last teammate disconnects, keep our quest without an offline progress comparison")
    roster = oldRoster
    events.scripts.OnEvent(events, "GROUP_ROSTER_UPDATE")
    local override = stop("Shared quest", {1,2})
    override.questID, override.manualQuestID = 1, 2
    addon.Tracker.SetRouteState(true, {override}, nil, priorities)
    flush()
    assert(tracker.focusTitle == "Solo quest +1 more" and tracker.focusKind == "Current quest · Turn in")
    assert(not current.focusWash.visible and other.focusWash.visible)
    assert(other.header.label.textColor[1] == .25 and other.header.label.textColor[2] == .75)
    assert(tracker.partyProgress.text:find("You · Ready to turn in", 1, true))
    grouped = false
    events.scripts.OnEvent(events, "GROUP_ROSTER_UPDATE")
    flush()
    assert(not tracker.partyProgress.visible and not tracker.partyDetails.visible)
    addon.Tracker.SetRouteState(false, {}, nil, {})
    flush()
    assert(not tracker.focusKind and tracker.routeLabel.text == "Route paused" and not other.focusWash.visible)
    grouped, saved.partyNearbyRange, C_QuestLog.GetQuestObjectives = wasGrouped, 1500, oldObjectives
    C_QuestLog.GetDistanceSqToQuest = oldDistance
    C_TooltipInfo.GetQuestPartyProgress, C_QuestLog.IsComplete, C_QuestLog.GetTitleForQuestID = oldTooltip, oldComplete, oldTitle
    _G.QuestDifficultyColors = oldPalette
end
print("Verified pinned current quest, individual and group progress, grouped overrides, filters, wrapped layout, solo and pause")
do
    ConfigMenu().Travel.children["Use flight paths"].click()
    assert(saved.flightRouting and flightCalls.changed == 1)
    Routing()["Show learned flight paths"].action()
    assert(flightCalls.list == 1)
    local details
    for _, frame in ipairs(created) do
        if frame.kind == "Frame" and frame.parent == tracker.summary and frame.scripts.OnMouseUp and frame.scripts.OnEnter then
            details = frame
            break
        end
    end
    local function travel(plan)
        addon.Tracker.SetRouteState(true, {groupedStop, groupedStop}, 310, {}, nil, nil, plan)
        GameTooltip.lines = {}
        details.scripts.OnEnter(details)
        return table.concat(GameTooltip.lines, " ")
    end
    local plan = {kind="flight", index=1, from={name="First"}, to={name="Second"}, finalTo={name="Third"},
        hops=2, firstFare=12, fare=24, via=70, walk=240, savings=170, estimated=true}
    local info = travel(plan)
    assert(tracker.routeDetail.visible and tracker.routeDetail.text == "Fly to Second · then transfer")
    assert(info:find("select Second (12 copper)",1,true) and info:find("2 tickets, 24 copper total",1,true))
    plan.kind, plan.name = "hearth", "Home"
    assert(travel(plan):find("After hearthing, visit the flight master at First",1,true))
    assert(tracker.routeDetail.text == "Hearth to Home · fly to Second")
    plan.kind, plan.hops, plan.finalTo, plan.walkAfter = "flight", 1, plan.to, 180
    info = travel(plan)
    assert(tracker.routeDetail.text == "Fly to Second · then walk")
    assert(info:find("From Second, continue on foot",1,true) and info:find("~3.0 min walking",1,true))
    plan.nextTravel = {kind="flight", index=2, from=plan.to, to=plan.from, fare=9, via=90, walk=360}
    info = travel(plan)
    assert(tracker.routeDetail.text == "Fly to Second · After #1, fly to First")
    assert(info:find("After stop #1, visit the flight master at Second and select First (9 copper)",1,true))
    travel(plan.nextTravel)
    assert(tracker.routeDetail.visible and tracker.routeDetail.text == "After #1, fly to First")
    addon.Tracker.SetRouteState(false,{},nil,{})
end
assert(not Routing()["Trail length · 2 legs"])
do
    local previous, level, range = quests, UnitLevel, C_QuestLog.GetTrivialRange
    local watchCount = C_QuestLog.GetNumQuestWatches
    UnitLevel, C_QuestLog.GetTrivialRange = function() return 20 end, function() return 5 end
    C_QuestLog.GetNumQuestWatches = function() return #quests end
    quests = {}
    for index, questLevel in ipairs({ 12, 15, 20, 23, 25 }) do
        quests[index] = { questID = 71000 + index, title = "Test quest " .. index, level = questLevel }
    end
    local choices = ConfigMenu().Questing.children["Quest difficulty · Automatic"].children
    assert(choices.Automatic.selected() and ConfigMenu().Questing.children["Quest difficulty · Automatic"].children.Automatic.selected())
    for index, band in ipairs({ "grey", "green", "yellow", "orange", "red" }) do
        local label = "Up to " .. band
        choices[label].click()
        assert(saved.questDifficulty == band and choices[label].selected())
        for rank, quest in ipairs(quests) do assert((shown(quest.questID) == true) == (rank <= index)) end
        assert(ConfigMenu().Questing.children["Quest difficulty · " .. label].children[label].selected())
    end
    choices.Automatic.click()
    assert(difficultyChanges == 6 and saved.questDifficulty == nil and shown(71005))
    quests, UnitLevel, C_QuestLog.GetTrivialRange = previous, level, range
    C_QuestLog.GetNumQuestWatches = watchCount
end
do
    local reset
    addon.WindowMover = {
        SetEnabled = function(active) saved.movableWindows = active end,
        SetMinimapHidden = function(hidden) saved.hideMinimap = hidden end,
        ResetPositions = function() reset = true end,
    }
    assert(loadfile("BagAuctionHighlights.lua"))("QuestLoom", addon)
    addon.BagAuctionHighlights.Init(saved)
    local warning = 72
    addon.CharacterMail = {Hours=function() return warning end, SetHours=function(hours) warning=hours end}
    local windows = assert(ConfigMenu().Windows).children
    local mailSettings = ConfigMenu()["Bags & Loot"].children["Mail expiration warning"].children
    assert(mailSettings["3 days"].selected())
    mailSettings.Off.click()
    assert(warning==0)
    mailSettings["12 hours"].click()
    assert(warning==12)
    addon.CharacterMail = nil
    local hideMap = ConfigMenu()["Maps & Waypoints"].children["Hide minimap"]
    local outdoor = ConfigMenu()["Maps & Waypoints"].children["Embed minimap outdoors"]
    local square = ConfigMenu()["Maps & Waypoints"].children["Square minimap inset"]
    assert(not square.selected() and outdoor.selected())
    square.click()
    assert(square.selected() and outdoor.selected())
    square.click()
    assert(not square.selected() and outdoor.selected())
    outdoor.click()
    assert(not outdoor.selected() and ConfigMenu()["Maps & Waypoints"].children["Embed minimap in dungeons"].selected())
    outdoor.click()
    assert(not hideMap.selected())
    hideMap.click()
    assert(hideMap.selected() and not saved.movableWindows)
    hideMap.click()
    assert(not hideMap.selected())
    local toggle = windows["Enable movable windows"]
    assert(not toggle.selected() and not context.children.Windows)
    toggle.click()
    assert(toggle.selected())
    local active = ConfigMenu().Windows.children
    assert(not active["Show Move grips"] and not active["Hide Move grips"])
    windows["Reset window positions"].action()
    assert(reset)
    toggle.click()
    assert(not toggle.selected())
    local auctions = assert(ConfigMenu()["Auction House"]).children
    assert(not windows["Sparkle when auction beats vendor"] and not windows["Minimum above vendor · 50%"])
    local dollars = auctions["Show $ on profitable auction items"]
    assert(not dollars.selected())
    dollars.click()
    assert(saved.bagAuctionDollars and dollars.selected())
    local editor = auctions["$ profit threshold"].create(CreateFrame("Frame"))
    editor:Show()
    assert(editor.slider:GetValue() == 1)
    editor.slider:SetValue(25)
    assert(saved.bagAuctionDollarStep==25 and addon.BagAuctionHighlights.DollarThreshold()==2500)
    editor.slider:SetValue(100)
    assert(addon.BagAuctionHighlights.DollarThreshold()==10000)
    editor.slider:SetValue(addon.BagAuctionHighlights.MaxDollarStep)
    assert(addon.BagAuctionHighlights.DollarThreshold()==1000000)
    dollars.click()
    assert(not dollars.selected())
    local sparkles = auctions["Sparkle when auction beats vendor"]
    assert(sparkles.selected(), "Bag highlights default to on independently of the window mover")
    sparkles.click()
    assert(saved.bagAuctionHighlights == false and not sparkles.selected())
    sparkles.click()
    assert(saved.bagAuctionHighlights == true and sparkles.selected())
    local silver = auctions["Sparkles at 1 silver+ profit · 4"].children
    local gold = auctions["Sparkles at 1 gold+ profit · 9"].children
    assert(silver["4 sparkles"].selected() and gold["9 sparkles"].selected())
    silver["2 sparkles"].click()
    assert(saved.bagAuctionSilverSparkles == 2 and silver["2 sparkles"].selected() and gold["9 sparkles"].selected())
    gold["Glow only"].click()
    assert(saved.bagAuctionGoldSparkles == 0 and gold["Glow only"].selected() and silver["2 sparkles"].selected())
    assert(ConfigMenu()["Auction House"].children["Sparkles at 1 gold+ profit · Glow only"])
    local intensity = auctions["Sparkle intensity · 100%"].children
    assert(intensity["100%"].selected() and not intensity["25%"].selected())
    intensity["25%"].click()
    assert(saved.bagAuctionSparkleIntensity == 25 and intensity["25%"].selected())
    assert(ConfigMenu()["Auction House"].children["Sparkle intensity · 25%"])
    intensity["150%"].click()
    assert(saved.bagAuctionSparkleIntensity == 150 and intensity["150%"].selected())
    local premiums = auctions["Minimum above vendor · 50%"].children
    assert(premiums["50%"].selected() and not premiums["0% (any higher price)"].selected())
    premiums["30%"].click()
    assert(saved.bagAuctionMinPercent == 30 and premiums["30%"].selected())
    assert(ConfigMenu()["Auction House"].children["Minimum above vendor · 30%"])
    local durations = auctions["Listing duration · 24 h"].children
    assert(durations["24 hours"].selected() and not durations["8 hours"].selected())
    durations["8 hours"].click()
    assert(saved.bagAuctionListingHours == 8 and durations["8 hours"].selected())
    assert(ConfigMenu()["Auction House"].children["Listing duration · 8 h"])
    addon.WindowMover = nil
    assert(ConfigMenu()["Auction House"] and not ConfigMenu().Windows)
    addon.BagAuctionHighlights = nil
end
do
    assert(loadfile("QuestCompletionVoice.lua"))("QuestLoom", addon)
    local voice = addon.QuestCompletionVoice
    voice.Init(saved)
    local function Modes(label)
        return ConfigMenu()["Party & Social"].children["Completion chat (/say) · " .. label].children
    end
    assert(loadfile("DropRates.lua"))("QuestLoom", addon)
    assert(loadfile("ForeverProvider.lua"))("QuestLoom", addon)
    local function Contributions() return ConfigMenu().Advanced.children["ForeverDB contributions"].children end
    assert(Contributions()["#ForeverDB Collector unavailable"])
    local previous, commands, enabled = _G.SlashCmdList, {}, false
    _G.DBCollector = {Enabled=function() return enabled end, SetEnabled=function() error("Consent belongs to ForeverDB") end}
    _G.SlashCmdList = {DBCOLLECTOR=function(msg) commands[#commands+1]=msg end}
    local controls = Contributions()
    assert(controls["#Recording disabled"] and #commands==0)
    controls["Review participation…"].action()
    assert(commands[1]=="ask" and not enabled)
    enabled = true
    assert(Contributions()["#Recording enabled"])
    controls["Show contribution status"].action()
    controls["Check installation"].action()
    assert(commands[2]=="" and commands[3]=="check" and #commands==3)
    _G.DBCollector, _G.SlashCmdList = nil, previous
    local social = assert(ConfigMenu()["Party & Social"]).children
    local audio = ConfigMenu()["Voices & Sounds"].children
    do
        addon.SocialReactions.Init(saved)
        local questing = audio
        local offers = questing["Narrate when opening a quest offer"]
        local nearby = questing["Narrate near quest objectives"]
        assert(not offers.selected() and not nearby.selected())
        local delay = questing["After an offer · 30 min"]
        assert(not delay.enabled() and delay.children["30 min"].selected())
        offers.click()
        assert(saved.narrateQuestOffers and not nearby.selected())
        nearby.click()
        assert(saved.autoNarrateQuests and questing["Play within · 100 yd"].children["100 yd"].selected())
        questing["Play within · 100 yd"].children["50 yd"].click()
        assert(saved.narrationYards == 50 and ConfigMenu()["Voices & Sounds"].children["Play within · 50 yd"])
        offers.click()
        assert(not saved.narrateQuestOffers and nearby.selected() and delay.enabled())
        delay.children["5 min"].click()
        questing["Objective replay delay · 60 min"].children["15 min"].click()
        questing["Leave by at least · 600 yd"].children["300 yd"].click()
        assert(saved.offerDelayMinutes == 5 and saved.narrationMinutes == 15 and saved.narrationDeparture == 300)
        questing["Reset narration…"].children["Restore defaults for narration"].action()
        assert(not nearby.selected() and not delay.enabled() and saved.narrationYards == 100)
        assert(saved.offerDelayMinutes == 30 and saved.narrationMinutes == 60 and saved.narrationDeparture == 600)
    end
    do
        local previousAddons = _G.C_AddOns
        _G.C_AddOns = {
            IsAddOnLoaded = function(name) return name == "QuestLoomVoices" end,
            GetAddOnLocalTable = function(name)
                assert(name == "QuestLoomVoices")
                return {Menu=function(parent) parent:CreateTitle("Fixture voices") end}
            end,
        }
        assert(ConfigMenu()["Voices & Sounds"].children["#Fixture voices"])
        _G.C_AddOns.GetAddOnLocalTable = function() error("Unavailable") end
        assert(not ConfigMenu()["Voices & Sounds"].children["#Fixture voices"])
        _G.C_AddOns = previousAddons
    end
    assert(not social["Sayings picker fade · 15 sec"])
    local reactions = assert(social["Nearby level-ups · Off"]).children
    assert(reactions.Off.selected())
    reactions.Clap.click()
    assert(reactions.Clap.selected() and ConfigMenu()["Party & Social"].children["Nearby level-ups · Clap"])
    reactions.Cheer.click()
    assert(saved.nearbyLevelEmote == "CHEER" and ConfigMenu()["Party & Social"].children["Nearby level-ups · Cheer"])
    reactions.Random.click()
    assert(reactions.Random.selected() and ConfigMenu()["Party & Social"].children["Nearby level-ups · Random"])
    reactions.Off.click()
    assert(not saved.nearbyLevelEmote)
    for label, key in pairs({
        ["Play a private joke after fishing"]="fishingPoleJokes",
        ["Play a private Aspect of the Cheetah joke"]="cheetahJokes",
    }) do
        local toggle = audio[label]
        assert(not toggle.selected())
        toggle.click()
        assert(saved[key] and ConfigMenu()["Voices & Sounds"].children[label].selected())
        toggle.click()
        assert(not saved[key])
    end
    local dance = social["Dance on level up"]
    local thanks = social["Auto-thank players for buffs"]
    assert(not thanks.selected())
    thanks.click()
    assert(saved.autoThankBuffs and thanks.selected())
    thanks.click()
    assert(not dance.selected())
    dance.click()
    assert(saved.danceOnLevelUp == true and ConfigMenu()["Party & Social"].children["Dance on level up"].selected())
    dance.click()
    assert(saved.danceOnLevelUp == false and not dance.selected())
    local modes = Modes("Off")
    assert(modes.Off.selected() and not modes["Say a sample"])
    local sound = audio["Play Quest Complete sound"]
    local cues = audio["Completion sound · Work complete"].children
    assert(cues["Work complete"].selected())
    cues["Page turn"].click()
    assert(saved.questCompletionCue=="page" and cues["Page turn"].selected())
    assert(not sound.selected())
    sound.click()
    assert(saved.questCompletionSound and voice.GetMode()=="off")
    sound.click()
    assert(not sound.selected())
    assert(not modes.Funny and not social["Completion chat (/say) · Off"].children.Funny)
    modes.Standard.click()
    assert(Modes("Standard").Standard.selected())
    assert(not ConfigMenu()["Party & Social"].children["Say quest completion"])
    local active, sayNext, requested = voice.PendingCount, voice.SayNext, false
    voice.PendingCount = function() return 1 end
    voice.SayNext = function() requested = true end
    ConfigMenu()["Party & Social"].children["Say quest completion"].action()
    assert(requested)
    voice.PendingCount, voice.SayNext = active, sayNext
    Modes("Standard").Off.click()
    assert(saved.questCompletionVoice == "off")
end
do
    local pages = addon.SettingsPanel.Sections(describeConfig)
    assert(pages[1].label == "General" and pages[2].label == "Appearance")
    assert(pages[3].label == "Maps & Waypoints" and pages[4].label == "Route Planning")
    assert(pages[#pages].label == "Advanced")
end
local configSections = ConfigMenu()
for label, key in pairs({["Auto-accept quests"]="autoAcceptQuests",
    ["Auto-turn in completed quests"]="autoTurnInQuests"}) do
    local option = configSections.Questing.children[label]
    assert(not option.selected())
    option.click()
    assert(saved[key] and option.selected())
    option.click()
end
assert(configSections["Maps & Waypoints"] and configSections.Appearance and configSections.Travel and configSections.Gathering
    and configSections["Party & Social"])
assert(not configSections.Tracker and not configSections["Route & map"] and not configSections["XP tracking"]
    and not configSections["Quest tools"])
local routeOptions=configSections["Route Planning"]
for label in pairs(routeOptions.children) do assert(not label:find("Trail length",1,true)) end
assert(table.concat(routeOptions.order,","):find("#Route planning",1,true))
assert(table.concat(routeOptions.order,","):find("#Map display",1,true))
do
    local bind = routeOptions.children["Suggest an inn to bind at"]
    assert(not bind.selected())
    bind.click()
    assert(saved.hearthstoneBindSuggestions and bind.selected() and bindChanges == 1)
    bind.click()
    assert(saved.hearthstoneBindSuggestions == false and not bind.selected() and bindChanges == 2)
end
do
    local vendor = routeOptions.children["Vendor stops for bag space"]
    assert(vendor.selected())
    vendor.click()
    assert(saved.vendorRouting == false and not vendor.selected() and vendorChanges == 1)
    vendor.click()
    assert(saved.vendorRouting == true and vendor.selected() and vendorChanges == 2)
end
do
    local highlights = routeOptions.children["Keep quest area highlights"]
    saved.keepQuestAreaHighlights = true
    assert(highlights.selected())
    highlights.click()
    assert(saved.keepQuestAreaHighlights == false and not highlights.selected())
end
local meter=ConfigMenu().General
meter.children["Pause XP timer"].click()
assert(saved.xpPaused and xpChanges==1)
meter=ConfigMenu().General
assert(meter and meter.children["Pause XP timer"].selected())
meter.children["Reset XP meter"].action()
assert(xpResets==1)
meter.children["Pause XP timer"].click()
assert(not saved.xpPaused and xpChanges==2)
saved.dungeonFocus="wailingcaverns"
assert(ConfigMenu().Questing.children["Dungeon filter · Wailing Caverns"].children["Classic dungeons"].children["Wailing Caverns  ·  Lv 15–25"].selected())
saved.dungeonFocus=nil
print("Verified unified config, current-value labels, XP actions and remembered selections")

grouped = true
local priorUnitOnQuest = C_QuestLog.IsUnitOnQuest
local priorQuestDistance = C_QuestLog.GetDistanceSqToQuest
C_QuestLog.IsUnitOnQuest = function(unit, id)
    return id == 2 and roster[unit] == "TestRogue" or priorUnitOnQuest(unit, id)
end
local partyRoute = { stop("Solo quest",{2}), stop("Shared quest",{1}), stop("Pickup",{70025}) }
partyRoute[3].pickups = { {questID=70025,title="Pickup",kind="pickup"} }
partyRoute[3].kind, partyRoute[3].pickupCount = "pickup", 1
addon.Tracker.SetRouteState(true, partyRoute, 120, {}, {[70025]=160^2}, {[1]=100^2,[2]=120^2,[70025]=160^2})
flush()
assert(shown(1) and shown(2) and shown(70025))
local beforeFilter = tracker.focusTitle
sortChanged = false
local function partyMenu()
    local root = Routing("Sort")
    return root
end
local root = partyMenu()
local memberChoices = assert(root.children["Shared with"]).children
assert(root.children["Quest log order"].selected())
assert(not memberChoices.TestHunter.selected() and memberChoices.TestHunter.selectionIgnored)
memberChoices.TestHunter.click()
assert(shown(1) and not shown(2) and not shown(70025))
assert(tracker.partyMode.visible and tracker.partyMode.text:find("TestHunter",1,true))
assert(tracker.rows[1].header.label.text:find("2.|r",1,true) and tracker.focusTitle == beforeFilter)
assert(not sortChanged and not tracker.abandoned.visible)

memberChoices.TestRogue.click()
assert(shown(1) and shown(2) and not shown(70025) and tracker.partyMode.text:find("any of 2",1,true))
assert(memberChoices.TestHunter.selected() and memberChoices.TestRogue.selected())
memberChoices["Require all selected"].click()
assert(not shown(1) and not shown(2) and tracker.partyMode.text:find("all 2",1,true))
memberChoices.TestRogue.click()
memberChoices.TestMage.click()
assert(shown(1) and not shown(2))
memberChoices.TestMage.click()
memberChoices["Require all selected"].click()
assert(root.children["Quest log order"].selected() and not sortChanged)

-- Retain the chosen identity if party slots move, but clear on departure.
roster.party1, roster.party3 = roster.party3, roster.party1
events.scripts.OnEvent(events, "GROUP_ROSTER_UPDATE")
flush()
assert(shown(1) and not shown(2) and tracker.partyMode.visible)
saved.partyNearbyRange = 250
SetNearby(true)
assert(shown(1))
C_QuestLog.GetDistanceSqToQuest = function() return 500^2, true end
events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
flush()
assert(not shown(1) and tracker.empty.text:find("TestHunter",1,true))
C_QuestLog.GetDistanceSqToQuest = priorQuestDistance
SetNearby(false)
saved.partyNearbyRange = 1500
tracker.partyMode.scripts.OnClick(tracker.partyMode)
assert(shown(1) and shown(2) and shown(70025) and not tracker.partyMode.visible)
memberChoices = partyMenu().children["Shared with"].children
memberChoices.TestRogue.click()
memberChoices.TestHunter.click()
assert(shown(1) and shown(2))
roster.party1, roster.party3 = "NewMember", "TestHunter"
events.scripts.OnEvent(events, "GROUP_ROSTER_UPDATE")
flush()
assert(tracker.partyMode.visible and shown(1) and not shown(2))
memberChoices = partyMenu().children["Shared with"].children
assert(not memberChoices.TestRogue and memberChoices.NewMember)
memberChoices["Clear selection"].action()
assert(not tracker.partyMode.visible and shown(1) and shown(2))
roster.party1, roster.party3 = "TestHunter", "TestRogue"
C_QuestLog.IsUnitOnQuest = priorUnitOnQuest
grouped = false
addon.Tracker.SetRouteState(false, {}, nil, {})
flush()
assert(not partyMenu().children["Shared with"], "Don't show a party picker while solo")
print("Verified dropdown member subsets, any/all matching, unchanged route and sort, Nearby, clear and roster changes")

do
    local priorQuests, priorMap, priorTypes = quests, C_Map, Enum.UIMapType
    local watchCount, watchID = C_QuestLog.GetNumQuestWatches, C_QuestLog.GetQuestIDForQuestWatchIndex
    local priorComplete = C_QuestLog.IsComplete
    local priorSort, priorNearby = saved.partyQuestSort, saved.partyNearbyOnly
    local function heading(name) return {isHeader=true, title=name} end
    local function quest(id) return {questID=id, title="Area test " .. id} end
    quests = {heading("West Vale"), quest(501),
        heading("Deadmines"), quest(502), quest(503), heading("Professions"), quest(504)}
    Enum.UIMapType = {Zone=3, Dungeon=4, Micro=5}
    local maps = {[21]={mapID=21,name="West Vale",mapType=3},
        [22]={mapID=22,name="East Vale",mapType=3}, [23]={mapType=5,parentMapID=22},
        [24]={name="The Deadmines",mapType=4}}
    C_Map = {GetMapInfo=function(id) return maps[id] end, GetMapChildrenInfo=function() return {maps[21], maps[22]} end}
    local watched = {501, 502, 503, 504}
    C_QuestLog.GetNumQuestWatches = function() return #watched end
    C_QuestLog.GetQuestIDForQuestWatchIndex = function(index) return watched[index] end
    saved.partyQuestSort, saved.partyNearbyOnly = "route", false
    local route = {stop("First",{501}), stop("Dungeon",{502}), stop("Return",{503}), stop("Pickup",{505})}
    route[1].mapID, route[2].mapID, route[3].mapID = 21, 24, 21
    route[4].pickups = {{questID=505,title="Pickup",kind="possiblePickup",mapID=23}}
    route[4].kind, route[4].pickupCount, route[4].possiblePickupCount = "possiblePickup", 1, 1
    addon.Tracker.SetRouteState(true, route, 80, {[503]={mapID=24}}, {[505]=150^2})
    flush()
    local headers = tracker.locationHeaders
    assert(headers[1].label.text=="West Vale" and headers[2].label.text=="The Deadmines"
        and headers[3].label.text=="East Vale" and headers[4].label.text=="Other quests")
    for _, areaHeader in ipairs(headers) do
        assert(areaHeader.label.fontTemplate == "GameFontNormal")
        local left, right = areaHeader.divider.anchors.BOTTOMLEFT, areaHeader.divider.anchors.BOTTOMRIGHT
        assert(left[2] == areaHeader and right[2] == areaHeader and left[4] == 0 and right[4] == 0)
        assert(areaHeader.divider.parent == areaHeader and areaHeader.divider:GetHeight() == 1)
    end
    assert(tracker.rows[2].header.questID==503 and tracker.rows[2].header.label.text:find("3.|r",1,true),
        "The routed waypoint takes precedence over both the quest log category and the unmerged candidate")
    local current = tracker.focusTitle
    local function CheckRegions()
        local priorActive, oldInstance, oldInfo = addon.QuestItems.GetActiveQuests, IsInInstance, GetInstanceInfo
        local live, writes = 21, {}
        quests[8], quests[9] = heading("East Vale"), quest(506)
        C_Map.GetBestMapForUnit = function(unit) assert(unit == "player") return live end
        addon.QuestItems.GetActiveQuests = function()
            return {[501]={index=2,header="West Vale"}, [502]={index=4,header="Deadmines"},
                [503]={index=5,header="Deadmines"}, [504]={index=7,header="Professions"},
                [506]={index=9,header="East Vale"}}
        end
        C_QuestLog.RemoveQuestWatch = function(id)
            writes[#writes+1] = "-" .. id
            for i, value in ipairs(watched) do if value == id then table.remove(watched,i) return end end
        end
        C_QuestLog.AddQuestWatch = function(id)
            writes[#writes+1], watched[#watched+1] = "+" .. id, id
        end
        local function changeArea(event)
            events.scripts.OnEvent(events, event or "ZONE_CHANGED_NEW_AREA")
            flush()
            table.sort(watched)
            return table.concat(watched,",")
        end
        assert(changeArea()=="501" and shown(501) and shown(503) and not shown(502),
            "Only the local log heading is checked, even when a dungeon quest has a local turn-in")
        assert(changeArea("QUEST_WATCH_LIST_CHANGED")=="501" and #writes==3)
        do
            local getInfo, reads = C_QuestLog.GetInfo, 0
            C_QuestLog.GetInfo = function(index)
                reads = reads + 1
                return getInfo(index)
            end
            assert(changeArea("QUEST_LOG_UPDATE") == "501")
            assert(reads == #quests, "Readiness, watches and tracker rows must share one log scan")
            assert(changeArea("QUEST_LOG_UPDATE") == "501" and reads == 2 * #quests,
                "Each update must read fresh quest data")
            C_QuestLog.GetInfo = getInfo
        end
        -- The log heading wins even when the next stop lies across the border.
        route[1].mapID = 22
        watched = {506}
        _G.C_Secrets = {ShouldAurasBeSecret=function() return true end}
        assert(changeArea("QUEST_WATCH_LIST_CHANGED")=="506" and #writes==3 and tracker.watchDirty,
            "Leave Blizzard watches alone while auras are restricted outside combat")
        assert(changeArea("PLAYER_REGEN_ENABLED")=="506" and #writes==3)
        _G.C_Secrets.ShouldAurasBeSecret = function() return false end
        assert(changeArea("ADDON_RESTRICTION_STATE_CHANGED")=="501" and writes[4]=="-506" and writes[5]=="+501")
        _G.C_Secrets = nil
        assert(tracker.rows[1].header.questID == 501 and tracker.rows[1].header.label.text:find("NOW",1,true)
            and tracker.rows[1].header.label.text:find("1.|r",1,true) and tracker.rows[2].header.questID == 503,
            "Current Region keeps the first waypoint even across the border")
        assert(headers[1].label.text == "West Vale" and headers[1].anchor[5] > tracker.rows[1].anchor[5]
            and tracker.rows[1].anchor[5] > tracker.rows[2].anchor[5] and not headers[2].visible,
            "The cross-border waypoint belongs under the same heading as the other current-region entries")
        route[1].mapID = 21
        changeArea()
        saved.partyNearbyOnly = true
        local distance = C_QuestLog.GetDistanceSqToQuest
        C_QuestLog.GetDistanceSqToQuest = function() return 5000^2 end
        changeArea()
        assert(shown(501) and not shown(503), "Nearby cannot hide the current waypoint")
        C_QuestLog.GetDistanceSqToQuest = distance
        context = Routing("Area")
        assert(context.children["Current Region"].selected())
        context.children["East Vale"].click()
        assert(addon.Tracker.PartyAreas()[21], "An area preview does not change the party planning region")
        assert(shown(506) and shown(505) and not shown(501) and headers[1].label.text=="Preview · East Vale")
        assert(tracker.focusTitle==current and changeArea("QUEST_LOG_UPDATE")=="501" and #writes==5)
        addon.Tracker.SetCollapsed(true)
        live = nil
        assert(changeArea()=="501")
        live, inCombat = 23, true
        assert(changeArea()=="501")
        inCombat = false
        assert(changeArea("PLAYER_REGEN_ENABLED")=="506" and writes[7]=="+506")
        saved.partyNearbyOnly = false
        tracker.collapse:Click()
        flush()
        context = Routing("Area")
        assert(context.children["Current Region"].selected() and shown(506) and headers[1].label.text=="East Vale")
        IsInInstance = function() return true, "party" end
        GetInstanceInfo = function() return "The Deadmines", "party" end
        assert(changeArea()=="502,503")
        IsInInstance, GetInstanceInfo = oldInstance, oldInfo
        assert(changeArea()=="506")
        C_Map.GetBestMapForUnit, C_QuestLog.AddQuestWatch, C_QuestLog.RemoveQuestWatch = nil, nil, nil
        addon.QuestItems.GetActiveQuests = priorActive
        quests[8], quests[9], watched = nil, nil, {501,502,503,504}
        changeArea()
    end
    CheckRegions()
    context = Routing("Area")
    assert(table.concat(context.order,","):find("#Regions,East Vale,West Vale,|,#Dungeons,The Deadmines",1,true))
    assert(not context.children["The Deadmines"].radio and not context.children["East Vale"].radio)
    context.children["The Deadmines"].click()
    assert(shown(502) and not shown(501) and not shown(505) and not headers[2].visible)
    assert(headers[1].label.text=="The Deadmines" and tracker.rows[1].header.label.text:find("2.|r",1,true)
        and tracker.focusTitle==current and saved.partyQuestSort=="route")
    context.children["East Vale"].click()
    assert(context.children["The Deadmines"].selected() and context.children["East Vale"].selected())
    assert(shown(505) and shown(502) and not shown(501) and Routing()["Area · 2 areas"])
    context.children["West Vale"].click()
    context.children["The Deadmines"].click()
    assert(shown(501) and shown(505) and not shown(502) and not context.children["The Deadmines"].selected())
    table.remove(route)
    addon.Tracker.SetRouteState(true, {unpack(route)}, 80, {})
    flush()
    context = Routing("Area")
    assert(context.children["West Vale"].selected() and not context.children["East Vale"] and not shown(502))
    sortChanged = false
    context.children["All areas"].click()
    assert(sortChanged, "All areas requests a route rebuild")
    sortChanged = false
    context.children["Current Region"].click()
    assert(sortChanged, "Current Region requests a route rebuild")
    context.children["All areas"].click()
    assert(context.children["All areas"].selected() and not context.children["West Vale"].selected() and shown(502))
    context.children["West Vale"].click()
    context.children["West Vale"].click()
    assert(context.children["All areas"].selected() and shown(502) and tracker.focusTitle==current)
    C_QuestLog.IsComplete = function(id) return id == 503 or priorComplete(id) end
    route[3].mapID, route[3].kind, route[3].turnInCount = 24, "turnIn", 1
    addon.Tracker.SetRouteState(true, {unpack(route)}, 80, {})
    flush()
    context = Routing("Area")
    context.children["The Deadmines"].click()
    assert(shown(502) and shown(503) and not shown(501),
        "When the route advances to a hand-in on a different map, move the quest to that section")

    local priorWorldMap, priorPOIs, priorPOIMap = WorldMapFrame, C_QuestLog.GetQuestsOnMap, C_QuestLog.GetMapForQuestPOIs
    quests, watched = {heading("West Vale"), quest(501)}, {501}
    local loaded = 21
    WorldMapFrame = {IsShown=function() return true end, GetMapID=function() return 22 end}
    C_QuestLog.GetMapForQuestPOIs = function() return loaded end
    C_QuestLog.GetQuestsOnMap = function(map)
        assert(map == 22 and map == loaded)
        return {{questID=501, mapID=22, isQuestStart=false}, {questID=501, mapID=21, isQuestStart=true}}
    end
    addon.Tracker.SetRouteState(true, {}, nil, {})
    flush()
    assert(headers[1].label.text == "West Vale", "Ignore POIs from an old map context")
    loaded = 22
    events.scripts.OnEvent(events, "QUEST_POI_UPDATE")
    flush()
    assert(headers[1].label.text == "East Vale" and shown(501),
        "The active remote objective POI beats the pickup's origin without a numbered route stop")
    context = Routing("Area")
    assert(context.children["East Vale"] and not context.children["West Vale"])
    do
        local open, live, ready = true, 22, false
        local originalComplete, originalSetter = C_QuestLog.IsComplete, C_QuestLog.SetMapForQuestPOIs
        local originalDistance = C_QuestLog.GetDistanceSqToQuest
        saved.partyNearbyOnly = true
        C_QuestLog.GetDistanceSqToQuest = function(id) return (id == 505 and 5000 or 85)^2, true end
        local writes = 0
        C_QuestLog.SetMapForQuestPOIs = function() writes = writes + 1 end
        C_Map.GetBestMapForUnit = function() return live end
        WorldMapFrame.IsShown = function() return open end
        C_QuestLog.IsComplete = function(id) return id == 502 and ready end
        quests, watched = {heading("Deadmines"), quest(502), quest(503), quest(504), quest(505)}, {}
        local pins = {{questID=502}, {questID=503, mapID=22}, {questID=504, isQuestStart=true}, {questID=505}}
        C_QuestLog.GetQuestsOnMap = function(map)
            assert(map == loaded)
            return pins
        end
        local function refresh(event)
            events.scripts.OnEvent(events, event or "QUEST_LOG_UPDATE")
            flush()
        end
        Routing("Area").children["Current Region"].click()
        refresh()
        assert(shown(502) and shown(503) and not shown(504) and headers[1].label.text == "East Vale")
        open, loaded = false, 21
        refresh("QUEST_POI_UPDATE")
        assert(shown(502) and shown(503), "Closing the map with M must keep local dungeon rows during a POI context change")
        loaded, pins = 22, {}
        refresh()
        assert(shown(502) and shown(503) and not shown(504) and not shown(505),
            "Keep the nearby objectives after closing the map without adding pickups or distant quests")
        ready = true
        refresh()
        assert(not shown(502) and shown(503), "A local objective does not establish the turn-in location")
        pins = {{questID=504}}
        refresh("QUEST_POI_UPDATE")
        assert(shown(504) and not shown(503), "Fresh local pins must replace the old set with the map closed")
        live, pins = 21, {}
        refresh("ZONE_CHANGED_NEW_AREA")
        live = 22
        refresh("ZONE_CHANGED_NEW_AREA")
        assert(not shown(504) and writes == 0, "Local hints expire on zone changes and grouping never writes the POI context")
        C_QuestLog.IsComplete, C_QuestLog.SetMapForQuestPOIs = originalComplete, originalSetter
        C_QuestLog.GetDistanceSqToQuest, saved.partyNearbyOnly = originalDistance, false
        C_Map.GetBestMapForUnit = nil
        quests, watched = {heading("West Vale"), quest(501)}, {501}
        Routing("Area").children["All areas"].click()
    end
    WorldMapFrame, C_QuestLog.GetQuestsOnMap, C_QuestLog.GetMapForQuestPOIs = priorWorldMap, priorPOIs, priorPOIMap
    do
        local priorRange = saved.partyNearbyRange
        assert(loadfile("ProfessionRoutes.lua"))("QuestLoom", addon)
        local seller, node = stop("Ronald Burch", {}), stop("Peacebloom", {})
        seller.kind, seller.mapID, seller.recipeSeenAt = "recipe", 21, 123456
        seller.recipeItems = {
            {name="Recipe: Bristle Whisker Catfish", recipients={"Main"}},
            {name="Recipe: Rainbow Fin Albacore", recipients={"Main", "Alt"}},
            {name="Recipe: Brilliant Smallfish", recipients={"Alt"}, price=40, stock=3},
        }
        node.kind, node.profession, node.mapID, node.nodeKey = "herb", "herb", 23, "23:recorded:1"
        node.detail = "Herbalism · Gathered here · Approximate position"
        node.questNames[2] = node.detail
        local distances = {[seller]=0, [node]=2000^2, [501]=100^2}
        addon.Tracker.SetRouteState(true, {seller, route[1], node}, 0, {}, {}, distances)
        flush()
        local first, later = tracker.taskRows[1], tracker.taskRows[2]
        assert(first.visible and first.focusWash.visible and first.label.text:find("NOW", 1, true))
        assert(first.label.text:find("1.|r  Ronald Burch · |TInterface\\Icons\\INV_Scroll_03:0|t ×3", 1, true)
            and not first.label.text:find("0 yd", 1, true) and first.distance.text == "0 yd")
        local itemAPI = C_Item
        C_Item = {GetItemInfoInstant=function(id) assert(id==6330) return id,nil,nil,nil,134939 end}
        seller.recipeItems[1].id = 6330
        local offers = seller.recipeItems
        seller.recipeItems = {offers[1]}
        addon.Tracker.SetRouteState(true, {seller, route[1], node}, 0, {}, {}, distances)
        flush()
        assert(first.label.text:find("Ronald Burch · |T134939:0|t", 1, true) and not first.label.text:find("Buy"))
        seller.recipeItems, C_Item = offers, itemAPI
        addon.Tracker.SetRouteState(true, {seller, route[1], node}, 0, {}, {}, distances)
        flush()
        assert(first.detail.visible and first.detail.text:find("Catfish",1,true)
            and not first.detail.text:find("Main",1,true) and not first.detail.text:find("Alt",1,true))
        local priorLoot, priorCount = addon.GuildLootView, addon.ProfessionRoutes.ReadyCount
        addon.GuildLootView = {WaypointLearners=function(id)
            if id == 6330 then return {guild=7,recipe={}} end
            return {guild=0,recipe={}}
        end}
        addon.ProfessionRoutes.ReadyCount = function(offer) return #offer.recipients end
        addon.Tracker.SetRouteState(true, {seller, route[1], node}, 0, {}, {}, distances)
        flush()
        assert(first.detail.text:find("Catfish\n    Can learn now · Guildmates 7 · Yours 1\nRecipe: Rainbow",1,true))
        assert(first.detail.text:find("Albacore\n    Can learn now · Guildmates 0 · Yours 2",1,true))
        first.scripts.OnEnter(first)
        assert(table.concat(GameTooltip.lines, " "):find("Guildmates 7 · Yours 1",1,true))
        first.scripts.OnLeave(first)
        addon.ProfessionRoutes.ReadyCount = priorCount
        addon.GuildLootView = priorLoot
        assert(first.anchor[5] > tracker.rows[1].anchor[5] and tracker.rows[1].anchor[5] > later.anchor[5]
            and tracker.rows[1].header.label.text:find("2.|r", 1, true))
        assert(later.visible and not later.detail.visible and later.label.text:find("3.|r  Peacebloom", 1, true))
        first.scripts.OnEnter(first)
        assert(table.concat(GameTooltip.lines, " "):find("3 last seen in stock", 1, true))
        first.scripts.OnLeave(first)
        assert(not GameTooltip.visible)
        first.disclosure:Click()
        later:Click()
        flush()
        assert(not first.detail.visible and later.detail.visible and later.detail.text == node.detail)
        assert(not first.distance:IsShown() and later.distance:IsShown() and later.distance.text == "2000 yd")
        context = Routing("Area")
        context.children["East Vale"].click()
        assert(first.stop == node and not later.visible and not shown(501) and not tracker.empty.visible,
            "A resource in a subzone can be the only row in the selected region")
        context.children["All areas"].click()
        quests, watched = {}, {}
        saved.partyNearbyOnly, saved.partyNearbyRange = true, 250
        seller.kind, seller.vendorFree, seller.recipeSeenAt = "vendor", 0, nil
        seller.recipeItems = {seller.recipeItems[1]}
        addon.Tracker.SetRouteState(true, {seller, node}, 0, {}, {}, distances)
        flush()
        assert(first.visible and not later.visible and not tracker.empty.visible and not tracker.rows[1].visible)
        assert(first.label.text:find("Sell items · |TInterface\\Icons\\INV_Scroll_03:0|t?", 1, true)
            and first.detail.visible and first.detail.text:find("Bags full", 1, true)
            and first.detail.text:find("Catfish", 1, true), "Sell and buy at the same stop even with no quests")
        seller.recipeItems = nil
        addon.Tracker.SetRouteState(true, {seller}, 0, {}, {}, distances)
        flush()
        assert(not first.detail.text:find("Catfish", 1, true) and not first.label.text:find("|T", 1, true))
        local farm = stop("River beast", {})
        farm.kind, farm.mapID = "gear", 21
        farm.gearItems = {{id=901, name="River boots", rate="4%"}, {id=902, name="Hunter cap"}}
        addon.Tracker.SetRouteState(true, {farm}, 30, {}, {}, {[farm]=30^2})
        flush()
        local boots, cap = first.gearLines[1], first.gearLines[2]
        assert(first.label.text:find("River beast · Farm gear", 1, true) and not first.detail.visible)
        assert(first.distance:IsVisible() and first.distance.text == "30 yd")
        assert(boots.label.text == "River boots · 4%" and cap.label.text == "Hunter cap")
        assert(tracker.focusKind == "Current stop · Farm gear" and tracker.routeDetail.text:find("2 gear upgrades"))
        first.scripts.OnEnter(first)
        assert(table.concat(GameTooltip.lines, " "):find("Gear · River boots · 4%", 1, true))
        first.scripts.OnLeave(first)
        local original, compared = GameTooltip.SetHyperlink
        GameTooltip.SetHyperlink = function(self, link) self.itemLink = link self.lines = {} end
        _G.GameTooltip_ShowCompareItem = function(tip) compared = tip.itemLink end
        boots.scripts.OnEnter(boots)
        assert(GameTooltip:IsOwned(boots) and compared == "item:901" and GameTooltip.lines[1] == "From River beast · 4%")
        boots.scripts.OnLeave(boots)
        assert(not GameTooltip.visible)
        cap.scripts.OnEnter(cap)
        assert(GameTooltip:IsOwned(cap) and compared == "item:902")
        cap:Click()
        flush()
        assert(not cap.visible and not boots.visible and not GameTooltip.visible)
        first.disclosure:Click()
        flush()
        assert(cap.visible and boots.visible)
        _G.GameTooltip_ShowCompareItem = nil
        boots.scripts.OnEnter(boots)
        assert(GameTooltip.visible and GameTooltip.itemLink == "item:901")
        farm.gearItems = {farm.gearItems[2]}
        addon.Tracker.SetRouteState(true, {farm}, 30, {}, {}, {[farm]=30^2})
        flush()
        assert(not GameTooltip.visible and boots.item.id == 902 and not cap.visible)
        GameTooltip.SetHyperlink = original
        addon.Tracker.SetRouteState(false, {}, nil, {})
        flush()
        assert(not first.visible and tracker.empty.visible)
        saved.partyNearbyRange = priorRange
        addon.ProfessionRoutes = nil
    end
    print("Verified numbered recipe, sell and gathering rows, task disclosure, area and Nearby filters, and pause")
    quests, C_Map, Enum.UIMapType = priorQuests, priorMap, priorTypes
    C_QuestLog.GetNumQuestWatches, C_QuestLog.GetQuestIDForQuestWatchIndex = watchCount, watchID
    C_QuestLog.IsComplete = priorComplete
    saved.partyQuestSort, saved.partyNearbyOnly = priorSort, priorNearby
    addon.Tracker.SetRouteState(false, {}, nil, {})
    flush()
end
print("Verified tracker area choices and headers, waypoint fallbacks, filtering pickups, and preserving route numbers")

local config
local rgb={0,0,0}
ColorPickerFrame={
    SetupColorPickerAndShow=function(_, info) config=info end,
    GetColorRGB=function() return unpack(rgb) end,
}
assert(saved.trackerBackground.opacity==0 and tracker.background[4]==0)
local configContent = CreateFrame("Frame", nil, UIParent)
local function openAppearance()
    local editor = ConfigMenu().Appearance.create(configContent)
    assert(editor.parent == configContent)
    editor:Show()
    return editor
end
local appearance=openAppearance()
assert(appearance:GetHeight() == 430)
appearance.colorsButton:Click()
assert(appearance:GetHeight() == 696)
do
    local trail = ConfigMenu()["Maps & Waypoints"].children["Waypoint trail"].create(configContent)
    assert(saved.trailSize == 100 and saved.trailSpacing == 100 and saved.trailOpacity == 100 and saved.trailPulse)
    trail.color:Click()
    assert(config.r == .15 and config.g == .95 and config.b == 1)
    rgb = {.9, .5, .4}
    config.swatchFunc()
    assert(saved.trailColor[1] == .9)
    config.cancelFunc()
    assert(saved.trailColor[1] == .15)
    trail.size:SetValue(200)
    trail.spacing:SetValue(125)
    trail.opacity:SetValue(30)
    trail.pulse:SetChecked(false)
    trail.pulse.scripts.OnClick()
    assert(saved.trailSize == 200 and saved.trailSpacing == 125 and saved.trailOpacity == 30 and not saved.trailPulse)
end
assert(saved.monsterIcon == "portrait")
do
local mapIcons = ConfigMenu()["Maps & Waypoints"].children["Quest locations"].create(configContent)
mapIcons:Show()
mapIcons.monster:Click()
assert(context.children["Creature portrait"].selected())
context.children.Sword.click()
assert(saved.monsterIcon == "sword" and mapIcons.monster.text == "Sword")
mapIcons.size:SetValue(18)
mapIcons.opacity:SetValue(50)
assert(saved.questIconSize == 18 and saved.questIconOpacity == 50)
assert(saved.questAreaColor == "Blue" and saved.questAreaOpacity == 50)
mapIcons.areaColors.Teal:Click()
mapIcons.areaOpacity:SetValue(0)
assert(saved.questAreaColor == "Teal" and saved.questAreaOpacity == 0 and saved.questIconOpacity == 50)
assert(mapIcons.areaColors.Teal.selected.visible and not mapIcons.areaColors.Blue.selected.visible)
end
assert(appearance.visible and appearance.themeButton.text=="QuestLoom"
    and appearance.opacityValue.text=="0% · Transparent" and appearance.fade:GetChecked())
do
    local accent = appearance.colorRows.accent.swatch.color
    local complete = appearance.colorRows.complete.swatch.color
    assert(accent[1]==1 and accent[2]==206/255 and accent[3]==56/255)
    assert(complete[1]==0 and complete[2]==227/255 and complete[3]==5/255)
end
addon.Tracker.SetEnabled(false)
assert(appearance:IsShown(), "The embedded editor belongs to Config, not the tracker")
addon.Tracker.SetEnabled(true)
assert(appearance.themeButton.menuArrow.texture == "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
local choose, reset = appearance.colorRows.background
for _,f in ipairs(created) do
    if f.parent==appearance and f.text=="Reset to default" then reset=f end
end
appearance.slider:SetValue(47)
assert(saved.trackerBackground.opacity==47 and tracker.background[4]==.47 and appearance.opacityValue.text=="47%")
do
    local slider = appearance.textSizeSlider
    assert(slider:GetValue() == 100 and appearance.textSizeValue.text == "100%")
    slider:SetValue(150)
    flush()
    local largeShift = tracker.listShift
    assert(saved.trackerTextSize == 150 and appearance.textSizeValue.text == "150%")
    assert(tracker.routeLabel.fontSize == 24 and tracker.routeDetail.fontSize == 15)
    assert(tracker.rows[1].header.label.fontSize == 18 and tracker.abandoned.empty.fontSize == 15)
    assert(not appearance.opacityValue.fontSize and tracker.background[4] == .47)
    slider:SetValue(80)
    flush()
    assert(tracker.routeLabel.fontSize == 12.8 and tracker.listShift < largeShift)
    slider:SetValue(125)
    assert(tracker.routeLabel.fontSize == 20 and tracker.routeDetail.fontSize == 12.5)
end
choose.scripts.OnClick(choose)
assert(config.r==.06 and config.g==.10 and config.b==.10 and config.hasOpacity==false)
rgb={.25,.50,.75}
config.swatchFunc()
assert(tracker.background[1]==.25 and tracker.background[2]==.50 and tracker.background[3]==.75 and tracker.background[4]==.47)
assert(appearance.colorRows.background.swatch.color[1]==.25 and appearance.colorRows.background.swatch.color[4]==1)
config.cancelFunc()
assert(tracker.background[1]==.06 and tracker.background[4]==.47)
choose.scripts.OnClick(choose)
config.swatchFunc()
appearance.slider:SetValue(0)
assert(tracker.background[4]==0 and tracker.background[1]==.25 and appearance.colorRows.background.swatch.color[1]==.25)
appearance.slider:SetValue(100)
assert(tracker.background[4]==1)
appearance.themeName.focused = true
appearance:Hide()
assert(not appearance.visible and not appearance.themeName.focused and openAppearance()==appearance
    and appearance.slider:GetValue()==100)
appearance.fade:SetChecked(false)
appearance.fade.scripts.OnClick(appearance.fade)
assert(saved.trackerFadeOnIdle==false)
reset.scripts.OnClick(reset)
assert(saved.trailSize == 200 and saved.trailSpacing == 125 and saved.trailOpacity == 30 and not saved.trailPulse)
assert(saved.monsterIcon == "sword")
assert(saved.questAreaColor == "Teal" and saved.questAreaOpacity == 0)
assert(saved.trackerTextSize == 100 and tracker.routeLabel.fontSize == 16 and appearance.textSizeSlider:GetValue() == 100)
assert(tracker.background[4]==0 and tracker.background[1]==.06 and appearance.slider:GetValue()==0)
assert(appearance.opacityValue.text=="0% · Transparent" and appearance.fade:GetChecked()
    and saved.trackerFadeOnIdle and tracker.scripts.OnUpdate)
choose.scripts.OnClick(choose)
config.swatchFunc()
appearance.slider:SetValue(65)

local function themeMenu()
    appearance.themeButton.scripts.OnClick(appearance.themeButton)
    return context
end
local apply=themeMenu()
assert(appearance.themeButton.text=="Custom" and apply.children.Hearthlight and apply.children.Moonlit)
apply.children.Hearthlight.click()
assert(appearance.themeButton.text=="Hearthlight" and tracker.background[4]==.73)
assert(tracker.title.textColor[2]==.71 and tracker.routeLabel.textColor[2]==.71)
assert(saved.trackerCustomTheme.background.opacity==65)
assert(themeMenu().children.Hearthlight.selected())
context.children["Restore custom theme"].action()
assert(appearance.themeButton.text=="Custom" and tracker.background[1]==.25 and tracker.background[4]==.65)
themeMenu().children.QuestLoom.click()
assert(appearance.themeButton.text=="QuestLoom" and tracker.background[4]==0)
themeMenu().children.Moonlit.click()
assert(tracker.background[4]==.76 and tracker.title.textColor[3]==1)
C_QuestLog.IsComplete=function(id) return id==2 end
local recentStyle={ label="Shared quest", questNames={"Shared quest"}, questIDs={1},
    pickupCount=0,possiblePickupCount=0,mapName="Test map" }
addon.Tracker.SetRouteState(true,{recentStyle},nil,{},{})
flush()
local active, finished
for _,r in ipairs(tracker.rows) do
    if r.header.questID==1 then active=r end
    if r.header.questID==2 then finished=r end
end
assert(active and active.visible and finished and finished.visible)
assert(active.header.label.textColor[3]==1 and finished.header.label.textColor[3]==1)
assert(finished.header.label.text:find("|cff8fe8d4Ready|r",1,true))
finished.disclosure.scripts.OnClick(finished.disclosure)
flush()
assert(finished.objectives[1].text=="Ready to turn in" and finished.objectives[1].textColor[1]==.56)
do
    local function chooseEntry(button, name)
        button:Click()
        context.children[name].click()
        flush()
    end
    assert(appearance.positionButton.text == "Top" and appearance.paddingSlider:GetValue() == 8)
    chooseEntry(appearance.positionButton, "Bottom (footer)")
    assert(saved.trackerFooter and tracker.header.anchor[1] == "BOTTOMRIGHT")
    assert(not tracker.header.backdrop and not tracker.header.background, "Footer shares the tracker background")
    local summaryHeight = tracker.summary:GetHeight()
    assert(tracker.summary:IsVisible() and tracker.header.anchor[3] == summaryHeight)
    assert(tracker.summary.anchors.TOP[2]==tracker.header and tracker.summary.anchors.TOP[3]=="BOTTOM")
    assert(tracker.body.anchors.TOPLEFT[3] == 0 and tracker.body.anchors.BOTTOMRIGHT[3] == 49 + summaryHeight)
    assert(tracker.resizeGrips[2].anchor[5] == 35 + summaryHeight and tracker.anchor[1]:match("^BOTTOM"))
    tracker.collapse:Click()
    assert(not tracker.summary.visible and tracker.body:IsVisible() and tracker.rows[1]:IsVisible())
    assert(tracker.header.anchor[3] == 0 and tracker.body.anchors.BOTTOMRIGHT[3] == 49)
    assert(tracker.scroll.anchors.TOPLEFT[5] == 0 and tracker.resizeGrips[2].anchor[5] == 35)
    tracker.collapse:Click()
    flush()
    assert(tracker.summary:IsVisible() and tracker.body.visible and tracker.header.anchor[1] == "BOTTOMRIGHT")
    local first, second = tracker.rows[1], tracker.rows[2]
    local y = second.anchor[5]
    appearance.paddingSlider:SetValue(0)
    flush()
    assert(second.anchor[5] == y + 8)
    appearance.elementSizeSlider:SetValue(80)
    flush()
    first.disclosure:Click()
    flush()
    assert(first:GetHeight()==first.header.label:GetStringHeight() and first.disclosure:GetHeight()<=first:GetHeight())
    assert(first.rule.anchors.BOTTOMLEFT and second.anchor[5]==first.anchor[5]-first:GetHeight())
    local singleLineSize = first.disclosure:GetHeight()
    first.header.label.GetStringHeight = function() return singleLineSize * 2 end
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(first.header:GetHeight() == singleLineSize * 2 and first.disclosure:GetWidth() == singleLineSize
        and first.disclosure:GetHeight() == singleLineSize, "Wrapping changes row height without enlarging the toggle")
    first.header.label.GetStringHeight = nil
    first.disclosure:Click()
    appearance.elementSizeSlider:SetValue(100)
    flush()
    appearance.paddingSlider:SetValue(24)
    flush()
    assert(second.anchor[5] == y - 16 and appearance.paddingValue.text == "24 px")
    assert(appearance.elementButton.text == "Quest titles")
    chooseEntry(appearance.fontButton, "Arial Narrow")
    appearance.elementSizeSlider:SetValue(150)
    flush()
    assert(first.header.label.fontPath == "Fonts\\ARIALN.TTF" and second.header.label.fontSize == 18)
    chooseEntry(appearance.elementButton, "Objectives")
    assert(appearance.fontButton.text == "Default" and appearance.elementSizeSlider:GetValue() == 100)
    chooseEntry(appearance.fontButton, "Skurri")
    assert(finished.objectives[1].fontPath == "Tracker.ttf", "Missing fonts fall back to the template")
    chooseEntry(appearance.fontButton, "Morpheus")
    appearance.elementSizeSlider:SetValue(80)
    appearance.textSizeSlider:SetValue(125)
    flush()
    assert(finished.objectives[1].fontPath == "Fonts\\MORPHEUS.TTF" and finished.objectives[1].fontSize == 12)
    assert(first.header.label.fontSize == 22.5 and tracker.routeLabel.fontSize == 20)
    chooseEntry(appearance.elementButton, "Header / footer")
    chooseEntry(appearance.fontButton, "Friz Quadrata")
    assert(tracker.title.fontPath == "Fonts\\FRIZQT__.TTF")
end
local editAccent=appearance.colorRows.accent
editAccent.scripts.OnClick(editAccent)
assert(config.r==.68 and config.g==.83 and config.b==1)
rgb={.30,.40,.50}
config.swatchFunc()
flush()
assert(tracker.title.textColor[1]==.30 and tracker.routeLabel.textColor[2]==.40)
assert(active.header.label.textColor[2]==.40 and active.header.label.text:find("|cff4d6680",1,true))
assert(appearance.themeButton.text=="Custom")
config.cancelFunc()
flush()
assert(tracker.title.textColor[1]==.68 and appearance.themeButton.text=="Moonlit")
local editQuest=appearance.colorRows.quest
editQuest.scripts.OnClick(editQuest)
rgb={.45,.55,.65} config.swatchFunc()
flush()
assert(finished.header.label.textColor[1]==.45)
assert(tracker.routeLabel.textColor[1]==.68)
local alphaBefore=tracker.background[4]
reset.scripts.OnClick(reset)
flush()
assert(alphaBefore==.76 and tracker.background[4]==0 and tracker.routeLabel.textColor[2]==206/255)
assert(not saved.trackerFooter and tracker.header.anchor[1]=="TOPRIGHT" and tracker.body.anchors.TOPLEFT[3]==-34)
assert(appearance.paddingSlider:GetValue()==8 and tracker.resizeGrips[2].anchor[5]==1)
assert(finished.header.label.fontPath=="Tracker.ttf" and finished.header.label.fontSize==12)
assert(finished.objectives[1].fontPath=="Tracker.ttf" and appearance.fontButton.text=="Default")
assert(finished.objectives[1].textColor[2]==227/255)
assert(appearance.themeButton.text=="QuestLoom")
themeMenu().children["Restore custom theme"].action()
assert(tracker.background[4]==.65 and tracker.background[1]==.25)
editAccent.scripts.OnClick(editAccent)
rgb={.70,.80,.90} config.swatchFunc()
flush()
local before=#created
assert(loadfile("QuestTracker.lua"))("QuestLoom",addon)
InitManualDetails(saved,{})
local restored=created[before+1]
assert(restored.name=="QuestLoomTracker" and restored.background[1]==.25 and restored.background[4]==.65 and restored.title.textColor[1]==.70)
print("Verified theme presets, recall of custom settings, live per-role color updates, transparent gold and green defaults, cancellation, reset, and reload persistence")

local currentAppearance = openAppearance

appearance = currentAppearance()
appearance.themeName:SetText("  My Twilight  ")
appearance.saveTheme.scripts.OnClick(appearance.saveTheme)
assert(appearance.themeButton.text == "My Twilight" and saved.trackerSavedTheme == "my twilight")
assert(saved.trackerSavedThemes["my twilight"].background.opacity == 65)
assert(saved.trackerSavedThemes["my twilight"].palette.accent[1] == .70)
assert(appearance.themeMessage.text:find("Saved account-wide", 1, true))

appearance.slider:SetValue(33)
appearance.textSizeSlider:SetValue(130)
appearance.positionButton:Click()
context.children["Bottom (footer)"].click()
appearance.paddingSlider:SetValue(13)
appearance.elementSizeSlider:SetValue(115)
appearance.fontButton:Click()
context.children["Arial Narrow"].click()
appearance.colorRows.accent.scripts.OnClick(appearance.colorRows.accent)
rgb={.11,.22,.33}
config.swatchFunc()
assert(appearance.themeButton.text == "Custom")
assert(saved.trackerSavedThemes["my twilight"].palette.accent[1] == .70)
appearance.themeName:SetText("my TWILIGHT")
appearance.themeName.scripts.OnEnterPressed(appearance.themeName)
assert(saved.trackerSavedThemes["my twilight"].background.opacity == 65)
assert(appearance.themeMessage.text:find("already saved", 1, true))
appearance.themeName:SetText("Moonlit")
appearance.themeName.scripts.OnEnterPressed(appearance.themeName)
assert(saved.trackerSavedThemes.moonlit == nil)
appearance.themeName:SetText("|cffffffffUnsafe")
appearance.themeName.scripts.OnEnterPressed(appearance.themeName)
assert(saved.trackerSavedTheme == "my twilight")
appearance.themeName:SetText("Pale Dawn")
appearance.themeName.scripts.OnEnterPressed(appearance.themeName)
assert(saved.trackerSavedThemes["pale dawn"].background.opacity == 33)
assert(saved.trackerSavedThemes["pale dawn"].palette.accent[1] == .11)
themeMenu().children.Moonlit.click()
assert(appearance.themeButton.text == "Moonlit")
assert(themeMenu().children["My Twilight"] and context.children["Pale Dawn"])
context.children["My Twilight"].click()
assert(appearance.themeButton.text == "My Twilight" and restored.background[4] == .65)
assert(appearance.textSizeSlider:GetValue() == 130, "Color themes preserve the preferred text size")

before = #created
assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
InitManualDetails(saved, {})
assert(created[before+1].routeLabel.fontSize == 20.8, "Size applies before opening the editor")
appearance = currentAppearance()
assert(appearance.themeButton.text == "My Twilight" and themeMenu().children["My Twilight"].selected())
assert(appearance.textSizeValue.text == "130%" and saved.trackerTextSize == 130)
assert(appearance.positionButton.text == "Bottom (footer)" and appearance.paddingSlider:GetValue() == 13)
assert(appearance.fontButton.text == "Arial Narrow" and appearance.elementSizeSlider:GetValue() == 115)
flush()
assert(created[before+1].rows[1].header.label.fontPath == "Fonts\\ARIALN.TTF")
context.children["Remove saved theme"].children["My Twilight"].action()
assert(not saved.trackerSavedThemes["my twilight"] and saved.trackerBackground.opacity == 65)
assert(appearance.themeButton.text == "Custom" and themeMenu().children["Pale Dawn"])

assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
local newCharacter = {}
InitManualDetails(newCharacter, {})
assert(newCharacter.partyQuestSort == "items" and table.concat(newCharacter.sortThen, ",") == "route,xp,distance",
    "Fresh settings prioritize item turn-ins, route order, XP and distance")
appearance = currentAppearance()
assert(appearance.textSizeSlider:GetValue() == 100 and newCharacter.trackerTextSize == 100)
assert(appearance.paddingSlider:GetValue() == 8 and appearance.fontButton.text == "Default" and not newCharacter.trackerFooter)
print("Verified live tracker text sizing, layout, reset, theme independence and character persistence")
assert(not next(newCharacter.trackerSavedThemes) and not themeMenu().children["Pale Dawn"])
print("Verified named theme save, load, edits, duplicate and reserved names, removal, reload, and character separation")

local function currentTracker()
    for i = #created, 1, -1 do
        if created[i].name == "QuestLoomTracker" then return created[i] end
    end
end

tracker = currentTracker()
assert(tracker.alpha == 1 and tracker.background[4] == 0 and appearance.fade:GetChecked()
    and newCharacter.trackerFadeOnIdle and tracker.scripts.OnUpdate, "New characters use the new appearance defaults")
local function tick(elapsed) tracker.scripts.OnUpdate(tracker, elapsed) end
tick(5)
assert(tracker.alpha == 1, "The appearance panel should keep the tracker visible")
appearance:Hide()
tick(3)
assert(tracker.alpha == 1)
tick(0.25)
assert(tracker.alpha == 0.625, "The fade should be gradual")
tick(4)
assert(tracker.alpha == 0.25 and tracker:IsShown(), "The faded tracker must remain visible and hoverable")
tracker.mouseOver = true
tick(0.01)
assert(tracker.alpha == 1)
tracker.mouseOver = false
tick(1)
assert(tracker.alpha == 1, "Hovering should restart the idle delay")
tick(4)
appearance = currentAppearance()
assert(tracker.alpha == 1 and appearance.fade:GetChecked())

assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
InitManualDetails(newCharacter, {sortChanged=noop})
tracker = currentTracker()
appearance = currentAppearance()
assert(appearance.fade:GetChecked() and tracker.scripts.OnUpdate, "Idle fade should persist on reload")
assert(newCharacter.partyQuestSort == "items" and table.concat(newCharacter.sortThen, ",") == "route,xp,distance")
do
    tracker.strategyButton:Click()
    local strategyPicker = assert(tracker.strategyPicker)
    assert(table.concat(strategyPicker.order, ",") == "teammates,items,route,xp,distance,log,gold,difficulty,region")
    for index, id in ipairs(strategyPicker.order) do
        local rank = index >= 2 and index <= 5 and index - 1 or nil
        assert(strategyPicker.rows[id].rank == rank and strategyPicker.rows[id].check:IsShown() == (rank ~= nil), id)
    end
    strategyPicker.done:Click()
end
addon.Router.SetStrategies(newCharacter, {"route"})
appearance.fade:SetChecked(false)
appearance.fade.scripts.OnClick(appearance.fade)
assert(newCharacter.trackerFadeOnIdle == false and tracker.alpha == 1 and tracker.scripts.OnUpdate == nil)
assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
InitManualDetails(newCharacter, {})
tracker = currentTracker()
appearance = currentAppearance()
assert(not appearance.fade:GetChecked() and not tracker.scripts.OnUpdate, "Preserve an explicit fade opt-out")
assert(newCharacter.partyQuestSort == "route" and not newCharacter.sortThen, "Keep an explicit single sort on reload")
print("Verified idle fade delay, gradual fade, hover recovery, appearance protection, toggle and reload persistence")

do
    local legacy = {partyQuestSort="areas", sortThen={"gold", "name", "distance", "travel"}}
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails(legacy, {})
    assert(legacy.partyQuestSort == "gold" and table.concat(legacy.sortThen, ",") == "distance")
    legacy.partyQuestSort, legacy.sortThen = "travel", {"areas", "name"}
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails(legacy, {})
    assert(legacy.partyQuestSort == "items" and table.concat(legacy.sortThen, ",") == "route,xp,distance")
    local existing = {partyQuestSort="route", sortThen={"xp"}, strategyOrder={"log", "route", "xp"}}
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails(existing, {})
    assert(existing.partyQuestSort == "route" and table.concat(existing.sortThen, ",") == "xp")
    assert(table.concat(existing.strategyOrder, ",") == "log,route,xp", "Keep saved priorities and inactive rows")
end

do
    local previousQuests, previousComplete, previousGroup = quests, C_QuestLog.IsComplete, grouped
    grouped = false
    quests = {}
    for id = 701, 703 do quests[#quests + 1] = {questID=id, title="Ready cue quest " .. id} end
    local ready = {[703]=true}
    C_QuestLog.IsComplete = function(id) return ready[id] == true end
    local character = {partyQuestSort="log"}
    local function startTracker()
        assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
        InitManualDetails(character, {})
        tracker = currentTracker()
        for i = #created, 1, -1 do
            if created[i].scripts.OnEvent then events = created[i]; break end
        end
        flush()
    end
    local function tickReady(elapsed)
        tracker.scripts.OnUpdate(tracker, elapsed)
        flush()
    end
    local function questLogUpdate()
        events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
        flush()
    end
    local function findReady(id)
        for _, questRow in ipairs(tracker.rows) do
            if questRow:IsShown() and questRow.header.questID == id then return questRow end
        end
    end
    local steadyReady = "|cff00e305Ready|r"
    startTracker()
    local first, second, alreadyReady = findReady(701), findReady(702), findReady(703)
    local previousLabel = alreadyReady.header.label.text
    tickReady(3.5)
    assert(tracker.alpha == .25 and previousLabel:find(steadyReady, 1, true), "Ready quests on login stay quiet")
    ready[701] = true
    questLogUpdate()
    assert(tracker.alpha == 1 and first.collapsed and character.trackerFadeOnIdle)
    local firstLabel = first.header.label.text
    tickReady(.5)
    assert(first.header.label.text ~= firstLabel and alreadyReady.header.label.text == previousLabel,
        "Only the newly ready label pulses")
    ready[702] = true
    questLogUpdate()
    second.disclosure:Click()
    flush()
    tickReady(.5)
    assert(second.objectives[1].text == "Ready to turn in" and second.objectives[1].textColor[1] > 0)
    questLogUpdate()
    tickReady(2)
    assert(tracker.alpha == 1 and first.header.label.text == firstLabel and second.objectives[1].textColor[1] > 0,
        "Each pulse ends on its own schedule while the tracker stays visible")
    tickReady(.5)
    assert(tracker.alpha == 1 and second.objectives[1].textColor[1] == 0)
    tickReady(.25)
    assert(tracker.alpha == .625 and character.trackerFadeOnIdle, "Fade resumes after the final three-second pulse")

    character.trackerFadeOnIdle, ready[701] = false, false
    startTracker()
    assert(not tracker.scripts.OnUpdate)
    ready[701] = true
    questLogUpdate()
    tickReady(.5)
    assert(tracker.alpha == 1 and not findReady(701).header.label.text:find(steadyReady, 1, true))
    tickReady(2.5)
    assert(tracker.alpha == 1 and not tracker.scripts.OnUpdate and character.trackerFadeOnIdle == false,
        "A ready pulse works with fade disabled and releases its update handler")

    quests, C_QuestLog.IsComplete, grouped = previousQuests, previousComplete, previousGroup
end
print("Verified instant completion visibility, individual Ready pulses, overlapping completions, and fade preferences")

local controlCalls, manual, prefer = 0, false, false
local pickedZone
local locationSettings = {questIconSize=14,questIconOpacity=85}
InitManualDetails(locationSettings, {
    inspectQuest = function(id)
        assert(id == 1)
        return { target = "Sample creature", location = "Tirisfal Glades · 84.1, 43.8",
            zones={{mapID=101,name="West Vale",distance=100},{mapID=102,name="East Vale",distance=300,blocked=true}},
            zone=pickedZone,
            source = "Game quest marker", reason = "Route stop #2",
            canPrefer = true, canMakeNext = true, prefer = prefer, manual = manual,
            alternatives = { "Historical QuestieDB sighting" }, prerequisites = { "A prior quest" } }
    end,
    selectZone = function(id, value) assert(id==1) pickedZone = value end,
    preferGameMarker = function(_, value) prefer = value controlCalls = controlCalls + 1 end,
    makeNext = function(_, value) manual = value controlCalls = controlCalls + 1 end,
})
flush()
tracker = currentTracker()
local questHeader = tracker.rows[1].header
assert(questHeader.questID == 1 and questHeader.clicks[2] == "RightButtonUp")
questHeader.scripts.OnClick(questHeader, "RightButton")
local inspectFrame
for _, frame in ipairs(created) do
    if frame.visible and frame.prefer and frame.next then inspectFrame = frame break end
end
assert(inspectFrame and controlCalls == 0, "Opening Inspect quest must not change routing")
do
    local oldMap, cursor, oldTiles = C_Map, GetCursorPosition, addon.MinimapTiles
    addon.MinimapTiles = nil
    C_Map = {
        GetMapArtLayers = function(id)
            if id ~= 999 then return {{layerWidth=600,layerHeight=400,tileWidth=256,tileHeight=256}} end
        end,
        GetMapArtLayerTextures = function(id) return {id,2,3,4,5,6} end,
    }
    local function site(x)
        return {mapID=101, x=x, y=.45, questID=1, questLocation=true, npcID=44,
            locationKind="fight", recorded=true, label="Wolf", detail="Recorded location"}
    end
    local info = {mapTarget=site(.55), sites={site(.55),site(.558),site(.60)}}
    local function draw() return addon.LayoutInspectorMap(inspectFrame, info, 14, 85) end
    assert(draw() > 100)
    local map = inspectFrame.questMap
    local view = map.viewport
    assert(map ~= addon.Tracker.routeMap and not map.player and map.zoom > 1 and map.targetPin:IsShown())
    assert(map.sitePins[1].spawnCount == 2 and map.sitePins[2].point == info.sites[3])
    assert(map.caption.text:find("3 recorded locations") and map.targetPin.anchor[4] == .55 * map:GetWidth())
    GetCursorPosition = function() return view:GetLeft()+view:GetWidth()/2,view:GetTop()-view:GetHeight()/2 end
    view.scripts.OnMouseWheel(view, 5)
    view.scripts.OnUpdate(view, .2)
    assert(map.sitePins[3]:IsShown() and map.sitePins[1].spawnCount == 1)
    local zoom = map.zoom
    draw()
    assert(map.zoom == zoom, "Refreshing quest data preserves the inspection camera")
    info = {mapTarget={mapID=102,x=.7,y=.8}}
    draw()
    assert(map.art.id == 102 and not map.sitePins[1]:IsShown() and map.targetPin:IsShown())
    info.mapTarget.mapID = 999
    assert(draw() == 0 and not view:IsShown() and not map.caption:IsShown())
    C_Map, GetCursorPosition, addon.MinimapTiles = oldMap, cursor, oldTiles
end
assert(inspectFrame.text.text:find("Game quest marker",1,true))
assert(inspectFrame.text.text:find("Historical QuestieDB sighting",1,true))
assert(inspectFrame.text.text:find("A prior quest",1,true))
inspectFrame.zoneButton:Click()
assert(context.children.Automatic.selected() and context.children["East Vale"].enabled==false)
context.children["West Vale"].click()
assert(pickedZone==101 and inspectFrame.zoneButton.text:find("West Vale"))
inspectFrame.zoneButton:Click()
context.children.Automatic.click()
assert(not pickedZone)
do
    local editor = ConfigMenu()["Maps & Waypoints"].children["Quest locations"].create(CreateFrame("Frame"))
    editor:Show()
    editor.monster:Click()
    context.children.Sword.click()
    assert(locationSettings.monsterIcon == "sword" and context.children.Sword.selected())
    context.children["Creature portrait"].click()
    editor.size:SetValue(24)
    editor.opacity:SetValue(40)
    assert(locationSettings.questIconSize==24 and locationSettings.questIconOpacity==40)
    assert(not editor.quests and not inspectFrame.locations)
    editor:Hide()
end
inspectFrame.prefer.scripts.OnClick(inspectFrame.prefer)
assert(prefer and inspectFrame.prefer.text == "Clear game marker preference")
inspectFrame.next.scripts.OnClick(inspectFrame.next)
assert(manual and inspectFrame.next.text == "Clear next stop")
inspectFrame.prefer.scripts.OnClick(inspectFrame.prefer)
inspectFrame.next.scripts.OnClick(inspectFrame.next)
assert(not manual and not prefer and controlCalls == 4)
print("Verified right-click inspection and both reversible controls without changing routing on open")

local function NoQuestieAccess() error("Tracker switching must not touch Questie settings") end
for profile = 1, 3 do
    LibQuestieDB = profile > 1 and {} or nil
    rawset(_G, "Questie", profile == 3 and setmetatable({}, { __index = NoQuestieAccess, __newindex = NoQuestieAccess }) or nil)
    ObjectiveTrackerFrame = CreateFrame("Frame", "ObjectiveTrackerFrame", UIParent)
    ObjectiveTrackerFrame:Show()
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails({}, {})
    flush()
    tracker = currentTracker()
    assert(tracker:IsShown() and not ObjectiveTrackerFrame:IsShown())
    addon.Tracker.SetEnabled(false)
    flush()
    assert(not tracker:IsShown() and ObjectiveTrackerFrame:IsShown())
    addon.Tracker.SetEnabled(true)
    flush()
    assert(tracker:IsShown() and not ObjectiveTrackerFrame:IsShown())
end
print("Mocked Blizzard/QuestLoom tracker switching alone, with QuestieDB, and with Questie present without touching its settings")

do
    local native = CreateFrame("Frame", "ObjectiveTrackerFrame", UIParent)
    native:SetAlpha(.65)
    local nativeWrites = 0
    function native:SetShown(value)
        nativeWrites = nativeWrites + 1
        assert(not InCombatLockdown(), "QuestLoom tried to change Blizzard's tracker during combat")
        widget.SetShown(self, value)
    end
    ObjectiveTrackerFrame = native
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    local position = {"TOPRIGHT", "TOPRIGHT", -16, -260}
    local state = {trackerPosition=position, trackerHeight=300}
    InitManualDetails(state, {})
    for i = #created, 1, -1 do
        if created[i].scripts.OnEvent then events = created[i]; break end
    end
    flush()
    tracker = currentTracker()
    assert(tracker:IsShown() and not native:IsShown() and native:GetAlpha() == 0,
        "Mask in advance so a native Show during combat won't flash")
    local trackerHides = 0
    tracker:HookScript("OnHide", function() trackerHides = trackerHides + 1 end)
    local initialWrites = nativeWrites
    local function EnterCombat()
        inCombat = true
        events.scripts.OnEvent(events, "PLAYER_REGEN_DISABLED")
    end
    local function EndCombat()
        inCombat = false
        events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
        flush()
    end
    EnterCombat()
    widget.SetAlpha(native, .7) -- Blizzard recalculates its display before showing it.
    widget.SetShown(native, true)
    assert(native:GetAlpha() == .7, "The stock Show callback must leave native opacity alone")
    flush()
    assert(tracker:IsShown() and native:IsShown() and tracker:GetAlpha() == 1 and native:GetAlpha() == 0,
        "Apply the mask to the stock tracker after its callback returns")
    assert(nativeWrites == initialWrites)
    assert(tracker.anchor[1] == "TOPRIGHT" and tracker.anchor[4] == -16 and tracker.anchor[5] == -260
        and state.trackerPosition == position, "Never displace QuestLoom when the stock tracker reappears")
    widget.SetAlpha(native, .55)
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    flush()
    assert(native:GetAlpha() == 0 and trackerHides == 0, "Refresh the mask without toggling QuestLoom")
    addon.Tracker.SetEnabled(false)
    flush()
    assert(not tracker:IsShown() and native:IsShown() and native:GetAlpha() == .55,
        "An explicit switch to the game tracker restores its last native opacity")
    addon.Tracker.SetEnabled(true)
    flush()
    assert(tracker:IsShown() and native:IsShown() and native:GetAlpha() == 0 and nativeWrites == initialWrites)
    EndCombat()
    assert(tracker:IsShown() and not native:IsShown() and nativeWrites == initialWrites + 1)

    EnterCombat()
    addon.Tracker.SetEnabled(false)
    flush()
    assert(tracker:IsShown() and not native:IsShown(), "Keep a tracker usable while an explicit switch is pending")
    widget.SetShown(native, true)
    flush()
    assert(not tracker:IsShown() and native:IsShown() and native:GetAlpha() == .55,
        "Finish the requested switch if Blizzard shows its tracker")
    EndCombat()
    assert(not tracker:IsShown() and native:IsShown())

    native:SetAlpha(0) -- An alpha QuestLoom did not set.
    addon.Tracker.SetEnabled(true)
    flush()
    addon.Tracker.SetEnabled(false)
    flush()
    assert(native:IsShown() and native:GetAlpha() == 0, "Don't override another addon's existing alpha")

    native:SetAlpha(.65)
    addon.Tracker.SetEnabled(true)
    flush()
    native:SetAlpha(.4) -- A later Edit Mode or addon change.
    addon.Tracker.SetEnabled(false)
    flush()
    assert(native:IsShown() and native:GetAlpha() == .4, "Release the mask without overriding a later alpha")

    local writesBeforeRestriction = nativeWrites
    _G.C_Secrets = {ShouldAurasBeSecret=function() return true end}
    addon.Tracker.SetEnabled(true)
    events.scripts.OnEvent(events, "PLAYER_LEVEL_UP")
    events.scripts.OnEvent(events, "QUEST_WATCH_UPDATE")
    events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
    flush()
    assert(nativeWrites == writesBeforeRestriction and native:IsShown() and native:GetAlpha() == 0 and tracker:IsShown(),
        "A level-up with secret auras must not trigger native managed layout callbacks")
    local function unrestricted() return false end
    _G.C_Secrets.ShouldAurasBeSecret = unrestricted
    events.scripts.OnEvent(events, "ADDON_RESTRICTION_STATE_CHANGED")
    _G.C_Secrets.ShouldAurasBeSecret = function() error("unavailable") end
    flush()
    assert(nativeWrites == writesBeforeRestriction, "Recheck after dispatch and defer when the predicate fails")
    _G.C_Secrets.ShouldAurasBeSecret = unrestricted
    events.scripts.OnEvent(events, "ADDON_RESTRICTION_STATE_CHANGED")
    flush()
    assert(nativeWrites == writesBeforeRestriction + 1 and not native:IsShown())
    _G.C_Secrets.ShouldAurasBeSecret = function() return true end
    addon.Tracker.SetEnabled(false)
    flush()
    assert(nativeWrites == writesBeforeRestriction + 1 and tracker:IsShown(), "Keep QuestLoom available until Show is safe")
    _G.C_Secrets = nil
    events.scripts.OnEvent(events, "ADDON_RESTRICTION_STATE_CHANGED")
    flush()
    assert(nativeWrites == writesBeforeRestriction + 2 and native:IsShown() and native:GetAlpha() == .4 and not tracker:IsShown())
end
print("Verified deferred stock tracker masking, stable placement and reversible tracker selection during combat")

do
    local savedQuests, savedInventory, savedGroup = quests, inventory, grouped
    local savedComplete, savedSpecialItem = C_QuestLog.IsComplete, GetQuestLogSpecialItemInfo
    local savedWatchCount = C_QuestLog.GetNumQuestWatches
    local savedHyperlink = GameTooltip.SetHyperlink
    local tool = {id=99001, name="Practice Tool", icon=123456, bags=1, bank=0}
    local drop = {id=99002, name="Quest Drop", icon=123457, bags=2, bank=0}
    local complete, showWhenComplete = false, false
    grouped = false
    quests = {{questID=1, title="Tool quest", level=6}, {questID=2, title="Drop quest", level=6}}
    inventory = {
        items={tool, drop}, pickups={}, bagsKnown=true, bankQuests={},
        byQuest={[1]={title=quests[1].title, items={{item=tool, count=0}}},
            [2]={title=quests[2].title, items={{item=drop, count=0}}}},
    }
    C_QuestLog.IsComplete = function(id) return id == 1 and complete end
    C_QuestLog.GetNumQuestWatches = function() return #quests end
    local link = "|Hitem:99001|h[Practice Tool]|h"
    GetQuestLogSpecialItemInfo = function(index)
        if quests[index] and quests[index].questID == 1 then return link, 123456, 3, showWhenComplete end
    end
    GameTooltip.SetHyperlink = function(self, value) self.itemLink = value; self.lines = {} end
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails({partyQuestSort="log"}, {})
    flush()
    tracker = currentTracker()
    for i = #created, 1, -1 do
        if created[i].events and created[i].events.QUEST_LOG_UPDATE then events = created[i]; break end
    end
    local toolRow, dropRow = tracker.rows[1], tracker.rows[2]
    local icon = assert(toolRow.useIcon, "Show the use-item icon for the native special item")
    assert(icon:IsShown() and icon:GetWidth() == 32 and icon:GetHeight() == 32)
    assert(icon.kind == "Button" and icon.parent == UIParent and icon.anchor[2] == UIParent)
    assert(icon.attributes.type1 == "item" and icon.attributes.type2 == "item" and icon.attributes.item == "item:99001")
    assert(table.concat(icon.clicks, ",") == "LeftButtonDown,LeftButtonUp,RightButtonDown,RightButtonUp")
    local slot = toolRow.useSlot
    local savedClock, container, spells = _G.GetTime, _G.C_Container, _G.C_Spell
    local clock, duration, enabled, queried = 100, 1.5, 1
    _G.GetTime = function() return clock end
    _G.C_Container = {GetItemCooldown = function(id)
        queried = id
        return 100, duration, enabled
    end}
    _G.C_Spell = {GetSpellCooldown = function() return {startTime=100, duration=1.5} end}
    assert(icon.events.BAG_UPDATE_COOLDOWN and not icon.timer:IsShown())
    icon.scripts.OnEvent(icon, "BAG_UPDATE_COOLDOWN")
    assert(queried == 99001 and not icon.timer:IsShown(), "Ignore a matching global cooldown")
    duration = 1
    icon.scripts.OnEvent(icon, "BAG_UPDATE_COOLDOWN")
    assert(icon.timer:IsShown() and icon.timer.text == "1", "Keep genuine short item timers")
    enabled = 0
    icon.scripts.OnEvent(icon, "BAG_UPDATE_COOLDOWN")
    assert(not icon.timer:IsShown() and not icon.shade:IsShown())
    duration, enabled = 65, 1
    icon.scripts.OnEvent(icon, "BAG_UPDATE_COOLDOWN")
    assert(icon.timer:IsShown() and icon.timer.text == "1:05" and icon.shade:IsShown())
    clock, queried = 106.8, nil
    icon.scripts.OnUpdate(icon)
    assert(icon.timer.text == "59" and not queried, "Count down without polling the item API")
    slot.top = -20
    slot.scripts.OnUpdate(slot)
    assert(not icon:IsShown(), "A scrolled-out quest shouldn't leave a click target")
    assert(not icon.timer:IsShown() and not icon.expires)
    clock = 110
    slot.top = nil
    slot.scripts.OnUpdate(slot)
    assert(icon:IsShown() and icon.timer:IsShown() and icon.timer.text == "55")
    assert(icon.icon.texture == tool.icon and icon.charges.text == "3" and icon.anchor[1] == "TOPRIGHT")
    assert(toolRow.header.anchors.TOPRIGHT[2] == -41 and toolRow.objectives[1].anchors.TOPRIGHT[2] == -41,
        "Reserve room beside the quest text")
    assert(not toolRow.itemLines[1].label.text:find("|T", 1, true)
        and toolRow.itemLines[1].label.text:find("1 in bags", 1, true), "Don't repeat the small icon or lose bag counts")
    assert(not dropRow.useIcon and dropRow.itemLines[1].label.text:find("|T", 1, true),
        "Keep regular quest drops compact")
    icon.scripts.OnEnter(icon)
    assert(GameTooltip:IsOwned(icon) and GameTooltip.itemLink == link and GameTooltip.lines[1] == "Quest · Tool quest")
    icon.scripts.OnLeave(icon)
    assert(not GameTooltip:IsShown())

    toolRow.disclosure.scripts.OnClick(toolRow.disclosure)
    flush()
    assert(toolRow.collapsed and not icon:IsShown() and not icon.attributes.item
        and toolRow:GetHeight() < 34 and toolRow.header.anchors.TOPRIGHT[2] == -4,
        "Folding a quest clears the usable item and its space")
    toolRow.disclosure.scripts.OnClick(toolRow.disclosure)
    flush()
    assert(icon:IsShown() and icon.attributes.item == "item:99001", "Reopening restores the action")
    assert(icon.timer:IsShown() and icon.timer.text == "55" and icon.charges.text == "3")
    inCombat = true
    complete = true
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(icon:IsShown() and icon.attributes.item == "item:99001", "Preserve the item and its visible action in combat")
    clock, queried = 164.5, nil
    icon.scripts.OnEvent(icon, "BAG_UPDATE_COOLDOWN")
    assert(queried == 99001 and icon.timer.text == "1", "Use the combat binding even after completion")
    clock = 165
    icon.scripts.OnUpdate(icon)
    assert(not icon.timer:IsShown() and not icon.shade:IsShown() and icon:IsShown())
    _G.GetTime, _G.C_Container, _G.C_Spell = savedClock, container, spells
    inCombat = false
    icon.scripts.OnEvent(icon, "PLAYER_REGEN_ENABLED")
    assert(not icon.attributes.item)
    assert(not icon:IsShown() and toolRow.header.anchors.TOPRIGHT[2] == -4)
    showWhenComplete = true
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(toolRow.collapsed and not icon:IsShown(), "Completion cannot expose the item in a folded row")
    toolRow.disclosure.scripts.OnClick(toolRow.disclosure)
    flush()
    assert(icon:IsShown(), "Respect the game's flag for keeping certain items after quest completion")
    icon.scripts.OnEnter(icon)
    table.remove(quests, 1)
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(toolRow.header.questID == 2 and not icon:IsShown() and icon.itemLink == nil and not GameTooltip:IsShown(),
        "Clear the old item and tooltip when a row gets reused")

    quests, inventory, grouped = savedQuests, savedInventory, savedGroup
    C_QuestLog.IsComplete, GetQuestLogSpecialItemInfo = savedComplete, savedSpecialItem
    C_QuestLog.GetNumQuestWatches = savedWatchCount
    GameTooltip.SetHyperlink = savedHyperlink
end
print("Verified full-size native quest-use icons, compact drops, folded rows, tooltips and row reuse")

do
    local wearingSet
    local oldLocations, oldDrawer = addon.QuestieLocations, addon.QuestLootDrawer
    addon.QuestieLocations = {
        CurrentDungeon=noop, DungeonLabel=noop, RegionMap=noop,
        PrepareGear=function() return "ready" end,
        DropLookup=function()
            return function(kind, npc, item)
                assert(kind==1 and npc==88 and item==500)
                return {chance=.125, rateSource="Forever Drop Tables", sample=80}
            end
        end,
        VisitQuestGear=function(id,_,_,add)
            if id == 1 then for item = 500, 502 do add(item, "drop", "Sample creature", 88) end end
        end,
        GearSpawns=function(kind, id)
            assert(kind == 1 and id == 88)
            return {{mapID=1, x=.2, y=.3}}
        end
    }
    for _, name in ipairs({"LootAvailability", "GearPlanner", "GearRoute", "QuestLootDrawer"}) do
        assert(loadfile(name .. ".lua"))("QuestLoom", addon)
    end
    local function position(map,x,y) return {mapID=map,x=x,y=y} end
    addon.GearRoute.Init(position, function() return position(1,.1,.1) end, addon.Tracker.RefreshGearWaypoints)
    InitManualDetails({}, {})
    GetInventoryItemID=function(_,slot) return ({[1]=499, [3]=498})[slot] end
    local equippedLink="|cff00aa00|Hitem:499:0:0:0:0:0:17|h[Old helm]|h|r"
    _G.GetInventoryItemLink=function(_, slot) if slot == 1 then return equippedLink end end
    C_Item={
        GetItemInfo=function(ref)
            local set = wearingSet and 44 or nil
            if ref==equippedLink then
                return "Old helm","item:499",2,5,1,"Armor","Cloth",1,"INVTYPE_HEAD",nil,nil,nil,nil,nil,nil,set
            end
            if ref==498 then
                return "Unchanged shawl","item:498",2,8,1,"Armor","Cloth",1,"INVTYPE_SHOULDER",nil,nil,nil,nil,nil,nil,set
            end
            if ref==501 then return "Equal helm","item:501",2,5,1,"Armor","Cloth",1,"INVTYPE_HEAD" end
            if ref==502 then return "Worse helm","item:502",2,3,1,"Armor","Cloth",1,"INVTYPE_HEAD" end
            return "Test helm","item:500",2,20,1,"Armor","Cloth",1,"INVTYPE_HEAD"
        end,
        GetItemStats=function(link)
            if link == "item:498" then return {} end
            return {ITEM_MOD_STAMINA_SHORT=link==equippedLink and 2 or 6}
        end,
        GetItemSetInfo=function(id) if id==44 then return "Sample Vestments" end end,
    }
    C_PlayerInfo={CanUseItem=function() return true end}
    UnitLevel=function() return 20 end
    addon.Tracker.SetRouteState(true,{stop("Shared quest",{1})},150,{}, {}, {})
    addon.Tracker.ShowGear()
    local drawer
    for _, frame in ipairs(created) do if frame.name == "QuestLoomLootDrawer" then drawer=frame end end
    assert(drawer and drawer.title.text == "Quest gear" and drawer.waypoints:IsShown())
    local function findText(text)
        for _, entry in ipairs(created) do
            if entry.parent == drawer.content and entry:IsShown() and entry.label and entry.label.text:find(text,1,true) then return entry end
        end
    end
    local helm = assert(findText("Test helm"))
    assert(helm.rate.text=="12.5%" and helm.lootItem.sample==80)
    assert(findText("Drop from Sample creature") and not findText("Unchanged shawl"))
    assert(drawer.footer.text:find("1 upgrade",1,true) and #addon.GearRoute.List()==0)
    local oldHyperlink = GameTooltip.SetHyperlink
    GameTooltip.SetHyperlink=function(self,link) self.itemLink=link end
    local compared
    _G.GameTooltip_ShowCompareItem = function(tip) compared = tip.itemLink end
    helm.scripts.OnEnter(helm)
    assert(compared == "item:500")
    assert(GameTooltip:IsOwned(helm) and GameTooltip.itemLink=="item:500")
    helm.scripts.OnLeave(helm)
    ctrlDown = true
    helm.scripts.OnEnter(helm)
    assert(GameTooltip.itemLink==equippedLink and compared=="item:500")
    _G.GameTooltip_ShowCompareItem = nil
    helm.scripts.OnLeave(helm)
    ctrlDown = false
    GameTooltip.SetHyperlink = oldHyperlink
    assert(helm.upgrade.previous.link==equippedLink and findText("Replaces Old helm"))
    local function loadout() drawer.loadout.scripts.OnClick(drawer.loadout); return context.children end
    local choices = loadout()
    assert(not choices.Shoulders and not choices.Head.children["Equal helm  (+0)"] and not choices.Head.children["Worse helm  (-2)"])
    findText("Show stats").scripts.OnClick()
    assert(findText("Stamina   2   to   6"))
    loadout()["Start from equipped gear"].action()
    assert(findText("Stamina   2   to   2") and not findText("Test helm"))
    loadout().Head.children["Test helm  (+15)"].click()
    assert(findText("Stamina   2   to   6") and findText("Test helm"))
    findText("Hide stats").scripts.OnClick()
    loadout().Head.children["Leave empty"].click()
    assert(not findText("Test helm") and findText("No upgrades selected"))
    loadout().Head.children["Test helm  (+15)"].click()
    drawer.waypoints.scripts.OnClick(drawer.waypoints)
    context.children["Add all shown (1)"].action()
    assert(addon.GearRoute.List()[1].rate=="12.5%")
    assert(addon.GearRoute.Selected(500) and findText("[Route]") and drawer:IsShown())
    findText("Test helm").scripts.OnClick()
    assert(not addon.GearRoute.Selected(500))
    wearingSet = true
    addon.Tracker.ShowGear()
    loadout()["Use suggested gear"].action()
    assert(findText("Keeping Sample Vestments · 2 pieces") and not findText("Test helm") and not loadout().Head)
    loadout()["Preview set swaps (item stats only)"].action()
    assert(findText("Sample Vestments · 2 to 1 pieces") and not findText("Test helm").scripts.OnClick and not drawer.waypoints.enabled)
    findText("Show stats").scripts.OnClick()
    assert(findText("Stamina   2   to   6") and findText("not upgrade recommendations"))
    loadout()["Keep equipped sets"].action()
    assert(findText("Stamina   2   to   2"))
    loadout()["Preview set swaps (item stats only)"].action()
    drawer:Hide()
    addon.Tracker.ShowGear()
    assert(findText("Keeping Sample Vestments") and not drawer.plan.previewSetSwaps)
    assert(drawer.auction:IsShown())
    drawer.auction.scripts.OnClick()
    assert(drawer.title.text=="Auction House upgrades" and not drawer.loadout:IsShown() and not drawer.waypoints:IsShown())
    drawer.questGear.scripts.OnClick()
    assert(drawer.title.text=="Quest gear" and drawer.loadout:IsShown() and findText("Keeping Sample Vestments"))
    drawer:Hide()
    addon.QuestieLocations, addon.QuestLootDrawer = oldLocations, oldDrawer
end
print("Verified upgrade-only gear, route actions, set protection and explicit whole-loadout previews")

do
    local poll, native = nil, {}
    Enum.UIMapType = {Zone=3, Dungeon=4, Micro=5}
    local maps = {[21]={name="West Vale",mapType=3}, [22]={name="East Vale",mapType=3},
        [24]={name="The Deadmines",mapType=4}}
    C_Map = {GetMapInfo=function(id) return maps[id] end}
    C_Timer.NewTicker = function(_, callback) poll = callback return {Cancel=noop} end
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    quests = {}
    for id = 601, 605 do quests[#quests+1] = {questID=id,title="Disclosure quest "..id} end
    C_QuestLog.GetNumQuestWatches = function() return #quests end
    C_QuestLog.GetQuestIDForQuestWatchIndex = function(index) return quests[index].questID end
    local completed = {[603]=true}
    C_QuestLog.IsComplete = function(id) return completed[id] == true end
    C_QuestLog.GetQuestObjectives = function() return {{text="0/5 Sample item"}} end
    C_QuestLog.GetDistanceSqToQuest = function(id) return native[id], native[id] ~= nil end
    local character = {trackerFadeOnIdle=false, partyQuestSort="log"}
    addon.Tracker.Init(character, {})
    tracker = currentTracker()
    for i = #created, 1, -1 do
        if created[i].scripts.OnEvent then events = created[i]; break end
    end
    assert(character.trackerDetailRangeMeters == 100)
    local route = {}
    for i, destination in ipairs({21,21,22,24}) do
        route[i] = stop("Destination "..destination, {600+i})
        route[i].mapID = destination
    end
    local boundary = (100/.9144)^2
    route[3].kind, route[3].turnInGiver, route[3].floorHint = "turnIn", "1:1952", "Downstairs in the Sepulcher"
    local distances = {[601]=boundary, [602]=400^2, [603]=110^2, [604]=900^2}
    local routed, proximity = {}, {}
    local function updateDistances()
        addon.Tracker.SetRouteState(true, route, 80, {}, distances, routed, nil, proximity)
        flush()
    end
    updateDistances()
    local function find(id)
        for _, r in ipairs(tracker.rows) do if r.visible and r.header.questID == id then return r end end
    end
    local function idle(elapsed)
        assert(tracker.scripts.OnUpdate, "The disclosure timer should run even with fade off")
        tracker.scripts.OnUpdate(tracker, elapsed)
        flush()
    end
    local function toggle(id)
        local button = find(id).disclosure
        assert(button:IsShown())
        button.scripts.OnClick(button)
        flush()
    end
    assert(not find(601).collapsed and find(602).collapsed and find(603).collapsed and find(605).collapsed,
        "Use the exact 100 m boundary, not the whole region, and don't open unknown distances")
    assert(find(603).header.label.text:find("Ready", 1, true))
    do
        local savedObjectives = C_QuestLog.GetQuestObjectives
        C_QuestLog.GetQuestObjectives = function() return {{text="0/2 Wolves"}, {text="0/1 Cache"}} end
        local body = stop("Your body", {})
        body.kind, body.mapID = "corpse", 21
        local one, two = stop("Wolves", {601}), stop("Cache", {601})
        one.questID, one.objectiveIndex, one.mapID = 601, 1, 21
        two.questID, two.objectiveIndex, two.mapID = 601, 2, 21
        addon.Tracker.SetRouteState(true, {body, two, one}, 22, {}, distances, {[body]=484})
        flush()
        assert(tracker.taskRows[1].label.text:find("Your body") and tracker.taskRows[1].waypoint == body)
        local quest = find(601)
        assert(quest.objectives[1].text:find("#3") and quest.objectives[2].text:find("#2"))
        local pin = stop("Mailbox", {})
        pin.kind, pin.mapID, pin.mapKey, pin.mapIcon, pin.detail = "mapPin", 21, "map:1", 123, "21.0, 34.0"
        addon.Tracker.SetRouteState(true, {pin, two, one}, 22, {}, distances, {[pin]=484})
        flush()
        local task = tracker.taskRows[1]
        assert(task.label.text:find("|T123:14:14|t Mailbox", 1, true) and task.waypoint == pin)
        local removed
        addon.Tracker.RemoveMapWaypoint = function(selected) removed = selected end
        task.scripts.OnClick(task, "RightButton")
        assert(removed == pin)
        addon.Tracker.RemoveMapWaypoint = nil
        C_QuestLog.GetQuestObjectives = savedObjectives
        updateDistances()
    end
    distances[602], proximity[602] = 297^2, 0
    updateDistances()
    assert(not find(602).collapsed and addon.Tracker.ExpandedQuests()[602] and find(604).collapsed,
        "Entering a later objective area opens its details and map spawns despite a distant waypoint")
    toggle(602)
    updateDistances()
    assert(find(602).collapsed, "Respect a manual fold inside the area")
    proximity[602] = nil
    updateDistances()
    proximity[602] = 0
    updateDistances()
    assert(not find(602).collapsed, "Re-entering the objective area opens the row again")
    proximity[602] = nil
    updateDistances()
    idle(3.1)
    assert(find(602).collapsed, "The usual grace period applies after leaving the area")
    distances[602], distances[603] = 105^2, 95^2
    updateDistances()
    assert(not find(602).collapsed and not find(603).collapsed and addon.Tracker.ExpandedQuests()[603],
        "Coming into range opens unfinished quests and nearby turn-ins")
    assert(find(603).stopPortrait.creature == 1952 and find(603).objectives[2].text == route[3].floorHint)
    toggle(603)
    updateDistances()
    assert(find(603).collapsed, "Manually folding a nearby turn-in sticks until re-entry")
    assert(addon.Tracker.ExpandedQuests()[602])
    distances[602] = 200^2
    updateDistances()
    idle(2)
    tracker.mouseOver = true
    idle(4)
    assert(not find(602).collapsed, "Hovering prevents automatic closure")
    tracker.mouseOver = false
    idle(2.9)
    assert(not find(602).collapsed)
    idle(.2)
    assert(find(602).collapsed and find(604).collapsed and not find(601).collapsed and find(605).collapsed)
    assert(not find(602).objectives[1].visible and not find(602).header.label.text:find("Ready", 1, true))
    assert(find(602).header.label.text:find("2.|r", 1, true), "Collapsing a row does not change its route number")
    assert(tracker.alpha == 1 and not tracker.scripts.OnUpdate, "Folding should neither fade nor keep an idle handler")
    local remote = find(602)
    local function hover(frame)
        tracker.mouseOver, tracker.scroll.mouseOver, remote.mouseOver = true, true, true
        frame.scripts.OnEnter(frame)
        flush()
    end
    local originalNPC, calls = addon.QuestieLocations.QuestNPC, 0
    route[2].x, route[2].y, route[2].questPortrait = .48, .36, nil
    addon.QuestieLocations.QuestNPC = function(id, kind, marker)
        if id == 602 and kind == "objective" and marker == route[2] then
            calls = calls + 1
            return 3272
        end
    end
    local previousAddons, playedID, playback = _G.C_AddOns
    _G.C_AddOns = {
        IsAddOnLoaded = function(name) return name == "QuestLoomVoices" end,
        GetAddOnLocalTable = function()
            return {
                HasNarration = function(id) return id == 602 end,
                ToggleNarration = function(id, notify) playedID, playback = id, notify end,
            }
        end,
    }
    hover(remote.header)
    assert(remote.narration:IsShown() and remote.narration:GetText() == "")
    assert(remote.narration.tooltip:find("Ctrl-click", 1, true))
    assert(not find(601).narration or not find(601).narration:IsShown())
    remote.narration:Click()
    assert(playedID == 602)
    local speaker = remote.narration.speaker
    function speaker:SetScale(scale) self.scale = scale end
    assert(not speaker.scripts.OnUpdate)
    playback(true)
    assert(speaker.scripts.OnUpdate and speaker.alpha == 1 and speaker.scale > 1)
    speaker.scripts.OnUpdate(speaker, .5)
    assert(speaker.alpha == .55 and speaker.scale == 1)
    playback(false)
    assert(not speaker.scripts.OnUpdate and speaker.alpha == 1 and speaker.scale == 1)
    playback(true)
    assert(remote.portraitReady and remote.stopPortrait.creature == 3272, "Hover previews show the waypoint creature")
    assert(addon.Tracker.HoveredQuest() == 602 and not addon.Tracker.ExpandedQuests()[602])
    assert(not remote.collapsed and remote.objectives[1].visible and remote.disclosure.texture:find("Plus", 1, true),
        "Hover shows the quest details and keeps the expand toggle available")
    remote.header.scripts.OnLeave(remote.header)
    idle(0)
    assert(remote.objectives[1].visible, "Moving from the title into the details keeps the preview open")
    remote.mouseOver = false
    idle(0)
    assert(not addon.Tracker.HoveredQuest() and remote.collapsed and not remote.objectives[1].visible and not tracker.scripts.OnUpdate,
        "Leaving the row folds the preview even while the pointer remains on the tracker")
    assert(not remote.stopPortrait:IsShown(), "Leaving the preview releases the creature model")
    assert(not remote.narration:IsShown() and not remote.narration.questID)
    assert(not speaker.scripts.OnUpdate and speaker.alpha == 1)
    playback(false)
    ctrlDown, playedID = true, nil
    remote.header.scripts.OnClick(remote.header, "LeftButton")
    assert(playedID == 602 and remote.collapsed, "A folded waypoint still plays its own narration")
    ctrlDown = false
    _G.C_AddOns = previousAddons
    hover(remote.disclosure)
    assert(not remote.narration:IsShown(), "An unavailable pack cannot leave a stale button")
    assert(remote.portraitReady and calls == 1, "Reuse the resolved target when previewing the same stop")
    addon.QuestieLocations.QuestNPC = originalNPC
    assert(remote.objectives[1].visible, "Hovering the expand toggle also previews the details")
    tracker.scroll.mouseOver = false
    idle(0)
    assert(remote.collapsed, "A scrolled-out part of the row does not keep the preview open")
    hover(remote.header)
    toggle(602)
    assert(addon.Tracker.ExpandedQuests()[602])
    assert(remote.objectives[1].visible and remote.disclosure.texture:find("Minus", 1, true),
        "Clicking the plus during a preview keeps the details open")
    tracker.mouseOver, tracker.scroll.mouseOver, remote.mouseOver = false, false, false
    idle(3.1)
    assert(remote.objectives[1].visible and tracker.alpha == 1 and not tracker.scripts.OnUpdate,
        "An explicitly opened row stays open when the pointer leaves")
    hover(remote.disclosure)
    toggle(602)
    assert(not addon.Tracker.ExpandedQuests()[602])
    assert(remote.collapsed, "Clicking the minus closes the details even with the pointer still on the row")
    hover(remote.header)
    assert(remote.collapsed, "Moving across a manually closed row does not immediately reopen it")
    remote.mouseOver = false
    idle(0)
    hover(remote)
    assert(remote.objectives[1].visible, "Reentering a folded row starts a new preview")
    tracker.mouseOver, tracker.scroll.mouseOver, remote.mouseOver = false, false, false
    idle(0)
    assert(remote.collapsed)
    local readyRow = find(605)
    toggle(605)
    assert(readyRow.objectives[1].visible)
    tracker.mouseOver, tracker.scroll.mouseOver, readyRow.mouseOver = true, true, true
    readyRow.header.scripts.OnEnter(readyRow.header)
    completed[605] = true
    events.scripts.OnEvent(events, "QUEST_LOG_UPDATE")
    flush()
    assert(readyRow.collapsed and readyRow.header.label.text:find("Ready", 1, true),
        "A newly ready quest folds even when pinned open or under the pointer")
    readyRow.mouseOver = false
    idle(0)
    readyRow.mouseOver = true
    readyRow.header.scripts.OnEnter(readyRow.header)
    flush()
    assert(readyRow.objectives[1].visible and readyRow.objectives[1].text == "Ready to turn in",
        "Ready quests can still be previewed on hover")
    toggle(605)
    tracker.mouseOver, tracker.scroll.mouseOver, readyRow.mouseOver = false, false, false
    idle(0)
    assert(readyRow.objectives[1].visible, "The plus can keep a ready quest open again")
    toggle(601)
    updateDistances()
    assert(find(601).collapsed, "A local manual collapse survives refreshes")
    distances[601] = 120^2
    updateDistances()
    distances[601] = 95^2
    updateDistances()
    assert(not find(601).collapsed, "Crossing back into range should reopen the quest")
    distances[601] = 220^2
    updateDistances()
    idle(3.1)
    assert(find(601).collapsed)
    routed[601] = 20^2
    updateDistances()
    assert(not find(601).collapsed, "The actual route stop can be near even if the candidate marker is far away")
    routed[601] = 260^2
    updateDistances()
    idle(3.1)
    assert(find(601).collapsed)
    proximity[601] = 0
    updateDistances()
    assert(not find(601).collapsed, "Open at a later spawn in the current sweep")
    proximity[601] = nil
    updateDistances()
    idle(3.1)
    assert(find(601).collapsed)
    native[601] = 10^2
    updateDistances()
    assert(not find(601).collapsed, "An in-range native objective opens the current incomplete quest")
    native[601] = nil
    local range = ConfigMenu().Questing.children["Auto-open quests"].create(CreateFrame("Frame"))
    range:Show()
    assert(range.slider:GetValue() == 100)
    range.slider:SetValue(200)
    flush()
    assert(character.trackerDetailRangeMeters == 200 and not find(602).collapsed and find(604).collapsed)
    assert(not find(605).collapsed, "Changing the distance preserves the new pin on a ready quest")
    addon.Tracker.SetRouteState(false, {}, nil, {})
    flush()
    native[604] = 100^2
    poll()
    flush()
    assert(not find(604).collapsed, "When routing is paused, poll the native objective distance")
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    addon.Tracker.Init(character, {})
    flush()
    tracker = currentTracker()
    assert(tracker.detailRadiusSq == (200/.9144)^2 and not find(604).collapsed, "Preserve the chosen distance on reload")
    local editor = ConfigMenu().Questing.children["Auto-open quests"].create(CreateFrame("Frame"))
    editor:Show()
    assert(editor.slider:GetValue() == 200)
    editor.slider:SetValue(0)
    flush()
    assert(not tracker.detailRadiusSq and character.trackerDetailRangeMeters == 0)
    editor.slider:SetValue(500)
    flush()
    assert(tracker.detailRadiusSq == (500/.9144)^2)
    editor.slider:SetValue(135)
    flush()
    assert(character.trackerDetailRangeMeters == 135 and not find(604).collapsed)
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    addon.Tracker.Init(character, {})
    flush()
    tracker = currentTracker()
    assert(tracker.detailRadiusSq == (135/.9144)^2, "Non-preset slider ranges survive reload")
end
print("Verified hover previews, manual toggles, folding ready turn-ins, the saved 100 m disclosure default, exact range changes, idle folding, actual stop and sweep proximity, and native distance on task or when paused")

do
    local received, toggles, closes = nil, 0, 0
    local inventories = 0
    local alertRows, alertChanged, opened = {}
    local oldStorage = addon.CharacterStorage
    addon.CharacterStorage = {CharacterName=function(record) return record.name end}
    addon.CharacterMail = {Listen=function(fn) alertChanged=fn end, Warnings=function() return alertRows end}
    addon.CharacterInventoryView = {ToggleInventory=function() inventories = inventories + 1 end,
        Show=function(key,mode) opened=key..mode end}
    addon.GuildFinderView = {}
    addon.QuestLootDrawer = {Attach=function(owner)
        assert(owner.name == "QuestLoomTracker")
        return {
            Place=noop, IsMouseOver=function() return false end,
            SetQuest=function(_, ...) received = {...} end,
            Toggle=function() toggles = toggles + 1 end,
            Close=function() closes = closes + 1 end,
        }
    end}
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    local free, bagChanges, character = 12, 0, {vendorRouting=true}
    addon.SettingsPanel.GuildOnMinimap = function() return character.guildInfoOnMinimap ~= false end
    local priorTab = addon.SettingsPanel.RefreshTab
    addon.SettingsPanel.RefreshTab = function(tab) assert(tab == "Route Planning") end
    addon.VendorRoute = {FreeSlots=function() return free end}
    InitManualDetails(character, {vendorRoutingChanged=function() bagChanges = bagChanges + 1 end})
    flush()
    local lootTracker = currentTracker()
    local gear = assert(lootTracker.lootButton)
    local letter = assert(lootTracker.mailAlert)
    assert(not letter:IsShown())
    alertRows[1]={entry={key="alt",record={name="Test alt",realm="Other Realm"}},
        remaining="1h",message={items={{name="Bolt",count=2}}}}
    alertChanged()
    assert(letter:IsShown() and letter.tooltip:find("Test alt · Other Realm · Bolt ×2"))
    letter:Click()
    assert(opened=="altmail")
    alertRows={}
    alertChanged()
    assert(not letter:IsShown())
    addon.CharacterStorage,addon.CharacterMail=oldStorage,nil
    assert(gear.parent == lootTracker.header and gear.texture == "Interface\\Icons\\INV_Chest_Chain_04")
    assert(gear:IsShown() and lootTracker.title.anchors.RIGHT[2] == gear)
    local coins, bag, guild = lootTracker.bankButton, lootTracker.bagButton, lootTracker.guildButton
    local minimap = ConfigMenu().General.children
    coins.launcher = {setting="bankOnMinimap", count=coins.count}
    gear.launcher = {setting="lootOnMinimap"}
    addon.Tracker.LayoutHeader()
    assert(not coins:IsShown() and not gear:IsShown() and lootTracker.title.anchors.RIGHT[2] == bag)
    local configButton = assert(lootTracker.configButton)
    assert(not configButton:IsShown() and configButton.texture == "Interface\\AddOns\\QuestLoom\\QuestLoom.png")
    character.hideMinimap = true
    addon.Tracker.LayoutHeader()
    assert(configButton:IsShown() and configButton.anchors.RIGHT[2] == lootTracker.header and bag.anchors.RIGHT[2] == configButton)
    configButton.scripts.OnEnter(configButton)
    assert(GameTooltip.text:find("QuestLoom Config", 1, true))
    local oldOpen, configClicks = addon.SettingsPanel.Open, 0
    addon.SettingsPanel.Open = function() configClicks = configClicks + 1 end
    configButton.scripts.OnClick(configButton, "LeftButton")
    assert(configClicks == 1 and not GameTooltip:IsShown())
    addon.SettingsPanel.Open = oldOpen
    assert(coins:IsShown() and gear:IsShown() and guild:IsShown())
    character.hideMinimap = false
    addon.Tracker.LayoutHeader()
    assert(not configButton:IsShown() and bag.anchors.RIGHT[2] == lootTracker.header)
    assert(not coins:IsShown() and not gear:IsShown() and not guild:IsShown())
    minimap["Show bank and bags on the minimap"].click()
    assert(coins:IsShown() and not gear:IsShown())
    minimap["Show loot on the minimap"].click()
    assert(gear:IsShown())
    local launcher = minimap["Show Guild Info on the minimap"]
    assert(launcher.selected() and not guild:IsShown() and coins.anchors.RIGHT[2] == bag)
    launcher.click()
    assert(not launcher.selected() and character.guildInfoOnMinimap == false)
    assert(gear.anchors.RIGHT[2]==coins and coins.anchors.RIGHT[2]==guild and guild.anchors.RIGHT[2]==bag)
    assert(bag.anchors.RIGHT[2]==lootTracker.header and bag.texture=="Interface\\Icons\\INV_Misc_Bag_10")
    assert(guild:IsShown() and lootTracker.title.anchors.LEFT[2]==lootTracker.collapse)
    assert(guild.texture=="Interface\\Icons\\INV_Shirt_GuildTabard_01")
    guild.scripts.OnEnter(guild)
    assert(GameTooltip.text=="Guild Info")
    assert(coins.texture=="Interface\\Icons\\INV_Misc_Coin_01")
    coins.scripts.OnEnter(coins)
    assert(GameTooltip.text:find("Characters bank and inventories"))
    coins:Click()
    assert(inventories==1 and toggles==0 and not GameTooltip:IsShown())
    coins.scripts.OnClick(coins, "RightButton")
    assert(inventories==1 and lootTracker.bankMode:IsShown())
    coins.scripts.OnClick(coins, "RightButton")
    assert(not lootTracker.bankMode:IsShown())
    assert(bag.count.text=="12" and bag.tooltip:find("On"))
    bag:Click()
    assert(bagChanges==1 and not character.vendorRouting and bag.tooltip:find("Off") and inventories==1)
    Routing()["Vendor stops for bag space"].click()
    assert(bagChanges==2 and character.vendorRouting and bag.tooltip:find("On"))
    free = 0
    for _, frame in ipairs(created) do
        if frame.events and frame.events.BAG_UPDATE_DELAYED and frame.events.MODIFIER_STATE_CHANGED then
            frame.scripts.OnEvent(frame, "BAG_UPDATE_DELAYED")
        end
    end
    assert(bag.count.text=="0" and bagChanges==2)
    gear.scripts.OnEnter(gear)
    assert(GameTooltip.text == "Area, quest and dungeon loot")
    gear:Click()
    assert(toggles == 1 and inventories == 1 and not GameTooltip:IsShown())
    local first, second = stop("Sample first", {601,603}), stop("Sample second", {604})
    addon.Tracker.SetRouteState(true, {first, second}, 80, {})
    assert(received[1] == 601 and received[3] == "objective")
    first.manualQuestID = 603
    addon.Tracker.SetRouteState(true, {first, second}, 80, {})
    assert(received[1] == 603 and received[3] == "turnIn")
    first.pickups = {{questID=603,title="Sample pickup",kind="pickup"}}
    addon.Tracker.SetRouteState(true, {first, second}, 80, {})
    assert(received[1] == 603 and received[2] == "Sample pickup" and received[3] == "pickup")
    addon.Tracker.SetRouteState(false, {}, nil, {})
    assert(not received[1], "Pausing clears the drawer's current quest")
    addon.Tracker.SetCollapsed(true)
    assert(closes == 1 and not gear:IsShown() and bag:IsShown() and not guild:IsShown())
    character.hideMinimap = true
    addon.Tracker.LayoutHeader()
    assert(configButton:IsShown() and bag.anchors.RIGHT[2] == configButton and not gear:IsShown())
    character.hideMinimap = false
    addon.Tracker.LayoutHeader()
    assert(not configButton:IsShown())
    assert(lootTracker.title.anchors.RIGHT[2] == coins and coins.anchors.RIGHT[2] == bag)
    launcher.click()
    addon.Tracker.SetCollapsed(false)
    assert(launcher.selected() and not guild:IsShown() and coins.anchors.RIGHT[2] == bag)
    launcher.click()
    addon.SettingsPanel.GuildOnMinimap = nil
    assert(gear:IsShown() and bag:IsShown() and guild:IsShown() and lootTracker.title.anchors.RIGHT[2] == gear)
    lootTracker.title.IsTruncated = function() return true end
    local fullTitle = lootTracker.title.text
    addon.Tracker.LayoutHeader()
    assert(lootTracker.title.text == fullTitle and lootTracker.title.fontObject == "GameFontNormalSmall")
    lootTracker.title.IsTruncated = nil
    addon.Tracker.LayoutHeader()
    assert(lootTracker.title.text == fullTitle and lootTracker.title.fontObject == "GameFontNormal")
    addon.VendorRoute, addon.SettingsPanel.RefreshTab = nil, priorTab
    addon.Tracker.SetEnabled(false)
    assert(closes == 2)
    addon.CharacterInventoryView = nil
    flush()
end
print("Verified gear, inventory and guild shortcuts, tracker visibility, and the loot drawer's selected quest")

do
    local character = {recipeAlertDistance=250, trackerFooter=true}
    local opened, oldOpen = nil, addon.SettingsPanel.Open
    addon.SettingsPanel.Open = function(tab) opened = tab end
    addon.ProfessionRoutes = {
        WorldMarker={fallback="scroll"},
        Nearby=function(player)
            if player then return 3, "Bay Cook", 140 end
            return 0
        end,
        ToggleWaypoints=function() character.recipeWaypoints = character.recipeWaypoints == false end,
    }
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails(character, {})
    flush()
    local window = currentTracker()
    assert(not window.summary:IsVisible() and window.header:IsVisible(), "Footer controls also start folded")
    local scroll = assert(window.recipeAlert)
    assert(scroll.texture == "scroll" and scroll.count.text == "" and scroll.parent == window.header)
    addon.Tracker.SetRouteState(true, {}, nil, {}, nil, nil, nil, nil, {})
    assert(scroll.count.text == "3" and scroll.tooltip:find("Bay Cook") and scroll.tooltip:find("250 yd"))
    assert(scroll.anchors.RIGHT[2] == window.header)
    window.collapse:Click()
    scroll:Click()
    assert(scroll:IsShown() and scroll.count.text == "3" and character.recipeWaypoints == false and scroll.tooltip:find("Off"))
    scroll.scripts.OnClick(scroll, "RightButton")
    assert(opened == "Professions" and not character.recipeWaypoints)
    scroll:Click()
    assert(character.recipeWaypoints and scroll.tooltip:find("On"))
    addon.Tracker.SetRouteState(false, {}, nil, {})
    assert(scroll.count.text == "")
    addon.ProfessionRoutes, addon.SettingsPanel.Open = nil, oldOpen
end

do
    local prefs = { recipeSkillRange = -1, recipeAlertDistance = "bad", recipeWaypoints = false }
    local fixture = { CharacterStorage = { Current=noop, Listen=noop, Characters=function() return {} end },
        ProfessionKnowledge = {RecipeSkills={}}, CharacterInventoryView={Show=noop} }
    assert(loadfile("ProfessionRoutes.lua"))("QuestLoom", fixture)
    local routes, controls = fixture.ProfessionRoutes, menu()
    routes.Init({}, prefs, noop, noop, noop)
    assert(not prefs.recipeWaypoints and prefs.recipeSkillRange == nil and prefs.recipeAlertDistance == 250)
    routes.Describe(controls)
    local editor = controls.children.Professions.children["Recipe skill range"].create(UIParent)
    editor:Show()
    local field, always
    for _, child in ipairs(created) do
        if child.parent == editor and child.kind == "EditBox" then field = child end
        if child.parent == editor and child.text == "Always notify" then always = child end
    end
    field:SetText("17")
    field.scripts.OnEnterPressed(field)
    assert(prefs.recipeSkillRange == 17)
    editor:Hide()
    editor:Show()
    assert(always.enabled and field.text == "17")
    always:Click()
    assert(not prefs.recipeSkillRange and field.text == "")
end

do
    local previousXP, previousQuests, previousGroup = addon.XPMonitor, quests, grouped
    local previousRewards = C_QuestLog.GetQuestLogRewardXP
    C_QuestLog.GetQuestLogRewardXP = function(id) if id == 703 then return 200 end end
    addon.XPMonitor = {Rate=function() return 119 end, RateSeconds=15}
    quests, grouped = {{questID=701,title="One"}, {questID=702,title="Two"}, {questID=703,title="Three"}}, false
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    local prefs = {partyQuestSort="xp", trackerWidth=268, trackerQuestPadding=0, trackerStopRange=50}
    local route
    local recalculations = 0
    local removed
    InitManualDetails(prefs, {sortChanged=noop, rebuild=function() recalculations = recalculations + 1 end,
        skip=function(waypoint, id) removed = {waypoint, id} end,
        isSkipped=function(id) return removed and removed[2] == id end,
        moveWaypoint=function(source, target, after)
            prefs.customRoute = addon.Router.MoveWaypoint(route, source, target, after)
        end})
    local window = currentTracker()
    local first, last = stop("One", {701,702}), stop("Three", {703})
    first.questID, last.questID = 701, 703
    route = {first,last}
    local priorities = {
        [701]={kind="turnIn",estimate={xp=100}},
        [702]={kind="objective",estimate={xp=300,killXP=50}},
        [703]={kind="objective",spawnPlan={killXP=17}},
    }
    local function approach(distance, updatedRoute)
        addon.Tracker.SetRouteState(true, updatedRoute or route, distance, priorities)
        flush()
    end
    local function forecast(remaining, status)
        addon.Tracker.SetXPState({xp=12,seconds=6}, status or "tracking", nil, nil,
            remaining and {level=6, remaining=remaining})
        flush()
    end
    approach(90)
    local oldCursor, source, target = GetCursorPosition, window.rows[1].header, window.rows[3]
    GetCursorPosition = function() return 1, target:GetBottom() + 1 end
    source.scripts.OnDragStart(source)
    source.scripts.OnDragStop(source)
    assert(not prefs.customRoute and removed[1] == first and removed[2] == 701)
    approach(90, {last})
    local visible = {}
    for _, entry in ipairs(window.rows) do if entry.visible then visible[entry.header.questID] = true end end
    assert(not visible[701] and visible[702], "Only the dragged quest disappears from the log-backed rows")
    removed = nil
    approach(90)
    window.scroll.mouseOver = true
    source.scripts.OnDragStart(source)
    source.scripts.OnDragStop(source)
    assert(not removed and not prefs.customRoute, "Dropping on a blank part of the list cancels")
    window.scroll.mouseOver, target.mouseOver = true, true
    source.scripts.OnDragStart(source)
    first = stop("One", {701,702})
    first.questID = 701
    route = {first,last}
    approach(90, {last,first})
    assert(window.dragging == source and source.questID == 701, "Do not recycle the dragged row during a rerank")
    approach(90)
    source.scripts.OnUpdate(source, .01)
    assert(window.dropLine:IsShown())
    source.scripts.OnDragStop(source)
    assert(prefs.customRoute and not window.dropLine:IsShown() and not source.scripts.OnUpdate)
    window.scroll.mouseOver, target.mouseOver, GetCursorPosition = false, false, oldCursor
    assert(not addon.Router.CurrentWaypoint({last}, first), "A missing source must cancel")
    assert(not addon.Router.CurrentWaypoint({stop("Three",{703}),stop("Three",{703})}, last), "Reject ambiguous replacements")
    assert(not addon.Router.MoveWaypoint({first, last}, {kind="turnIn",questIDs={703}}, first, false),
        "Do not move a replacement stage")
    local reordered = {stop("New",{704}),stop("Two",{702}),stop("One",{701}),last}
    addon.Router.ApplyCustomOrder(reordered, prefs.customRoute)
    assert(reordered[1]==last and reordered[2].label=="Two" and reordered[3].label=="One"
        and reordered[4].label=="New", "Merged stops move together, new waypoints follow them")
    approach(90, reordered)
    assert(window.rows[1].header.questID==703)
    do
        local custom = prefs.customRoute
        prefs.customRoute, prefs.partyQuestSort, addon.Tracker.routeLock = nil, "name", {}
        approach(90, {last,first})
        assert(window.rows[1].header.questID == 703, "Locked row order must follow the drag even with name sorting")
        prefs.customRoute, prefs.partyQuestSort, addon.Tracker.routeLock = custom, "xp", nil
        approach(90, reordered)
    end
    local original = Routing()["Sort · Custom"].children["XP per minute"]
    assert(not original.selected())
    local custom = prefs.customRoute
    ctrlDown = false
    window.recalculate:Click()
    assert(recalculations == 1 and prefs.customRoute == custom and not original.selected())
    ctrlDown = true
    window.recalculate:Click()
    ctrlDown = false
    assert(recalculations == 2 and not prefs.customRoute and original.selected() and prefs.partyQuestSort == "xp",
        "Ctrl-click resumes the pre-drag sort before recalculating")
    prefs.customRoute = custom
    original.click()
    assert(not prefs.customRoute and original.selected())
    approach(90)
    local editor, line = openAppearance(), window.levelLine
    assert(not window.xpMeter and not line:IsVisible() and editor.levelLine:GetChecked())
    forecast(618)
    assert(not line:IsVisible(), "A route short of the next level has no divider")
    forecast(617)
    assert(line:IsVisible() and line.color[3] == 1 and line.color[1] < .2)
    local finalY = line.anchors.TOPLEFT[5]
    forecast(400)
    local second, third = window.rows[2], window.rows[3]
    assert(line.anchors.TOPLEFT[5] > finalY and line.anchors.TOPLEFT[5] == second.anchor[5] - second.height)
    assert(third.anchor[5] == line.anchors.TOPLEFT[5] - 2, "Only the line needs space at zero padding")
    window.header.scripts.OnEnter(window.header)
    assert(table.concat(GameTooltip.lines, " "):find("119 XP/min", 1, true))
    window.header.scripts.OnLeave(window.header)
    editor.colorRows.levelLine:Click()
    rgb={.15,.25,.35}
    config.swatchFunc()
    flush()
    assert(line.color[1] == .15 and line.color[3] == .35)
    editor.levelLine:SetChecked(false)
    editor.levelLine:Click()
    flush()
    assert(not line:IsShown() and third.anchor[5] == second.anchor[5] - second.height)
    editor.levelLine:SetChecked(true)
    editor.levelLine:Click()
    flush()
    assert(line:IsShown())
    forecast(400, "paused")
    assert(not line:IsShown())
    forecast(nil)
    assert(not line:IsShown())
    forecast(400)
    assert(not editor.stopRange and not window.summary:IsVisible())
    for _, footer in ipairs({false,true}) do
        addon.Tracker.PlaceBar(footer)
        approach(50)
        assert(not window.summary:IsVisible() and line:IsVisible() and window.scroll:IsVisible())
        approach(0, {last})
        assert(not window.summary:IsVisible() and window.scroll:IsVisible(),
            "Even with a saved range, arriving or changing stops leaves route controls closed")
        window.collapse:Click()
        approach(90)
        assert(window.summary:IsVisible(), "Leaving the waypoint preserves manual expansion")
        window.collapse:Click()
        approach(12, {stop("One", {701,702}),last})
        assert(not window.summary:IsVisible(), "Rebuilding the route respects manual collapse")
        window.collapse:Click()
        local bar = window.header
        bar.scripts.OnMouseDown(bar)
        bar.scripts.OnDragStart(bar)
        bar.scripts.OnDragStop(bar)
        bar:Click()
        assert(window.body:IsVisible(), "Dragging the title must not toggle the tracker")
        bar.scripts.OnMouseDown(bar)
        bar:Click()
        approach(5, {last})
        assert(prefs.trackerCollapsed and not window.body:IsVisible() and not window.summary:IsVisible())
        assert(window.title:IsVisible() and window:GetHeight() == 34)
        bar.scripts.OnMouseDown(bar)
        bar:Click()
        assert(window.body:IsVisible() and window.summary:IsVisible())
        window.collapse:Click()
    end
    C_QuestLog.GetQuestLogRewardXP = previousRewards
    addon.XPMonitor, quests, grouped = previousXP, previousQuests, previousGroup
end
print("Verified projected level divider, title toggle, drag and manual route controls in both tracker positions")

do
    local previousQuests, previousInventory, previousGroup = quests, inventory, grouped
    local previousObjectives, previousComplete = C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete
    grouped = false
    quests = {{questID=701, title="Collect samples", level=7}}
    local eye = {id=99030, name="Crab Eye", icon=234560, bags=4, bank=0, bagsSlots={}, bankSlots={}}
    local mucus = {id=99031, name="Crawler Mucus", icon=234561, bags=4, bank=2,
        bagsSlots={{bag="Backpack", slot=4, count=4}}, bankSlots={{bag="Main bank", slot=8, count=2}}}
    local letter = {id=99032, name="Courier Letter", icon=234562, bags=1, bank=0, bagsSlots={}, bankSlots={}}
    local group = {title=quests[1].title, items={{item=mucus,count=2}, {item=eye,count=0}, {item=letter,count=0}}}
    inventory = {items={eye,mucus,letter}, pickups={mucus}, byQuest={[701]=group}, bankQuests={[701]=group},
        bagsKnown=true, at=1764520000}
    C_QuestLog.IsComplete = function() return false end
    C_QuestLog.GetQuestObjectives = function()
        return {{type="item", itemID=eye.id, text="4/4 Intact Crab Eye", finished=true},
            {type="item", text="4/8 Crawler Mucus", finished=false}}
    end
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    InitManualDetails({partyQuestSort="log"}, {})
    flush()
    local objectiveRow = currentTracker().rows[1]
    local eyeLabel, mucusLabel = objectiveRow.objectives[1], objectiveRow.objectives[2]
    assert(eyeLabel.text == "4/4 Intact Crab Eye" and eyeLabel.itemIcon
        and eyeLabel.itemIcon.texture.texture == eye.icon, "Put the item icon beside the existing counted objective")
    local mucusIcon = assert(mucusLabel.itemIcon)
    assert(mucusIcon.texture.texture == mucus.icon and mucusIcon.anchors.TOPRIGHT[2] == mucusLabel,
        "Match by exact objective name if the game doesn't provide an item ID")
    assert(mucusLabel.text:find("4/8 Crawler Mucus", 1, true) and mucusLabel.text:find("Withdraw 2", 1, true))
    assert(objectiveRow.itemLines[1].entry.item == letter and not objectiveRow.itemLines[2],
        "Only inventory items without a displayed objective get a separate line")

    mucusIcon.scripts.OnEnter(mucusIcon)
    local tip
    for i = #created, 1, -1 do
        if created[i].name == "QuestLoomItemTooltip" then tip = created[i]; break end
    end
    assert(tip and tip:IsShown() and tip:IsOwned(mucusIcon) and tip.text == "Crawler Mucus")
    assert(tip.lines[2] == "Withdraw 2 for this quest" and tip.lines[4]:find("Bank last seen (2)", 1, true))
    objectiveRow.disclosure.scripts.OnClick(objectiveRow.disclosure)
    flush()
    assert(not eyeLabel.itemIcon:IsShown() and not mucusIcon:IsShown() and not tip:IsShown(),
        "Collapsing an objective also clears its icon and tooltip")
    objectiveRow.disclosure.scripts.OnClick(objectiveRow.disclosure)
    flush()
    assert(mucusIcon:IsShown() and not objectiveRow.itemLines[2])

    quests, inventory, grouped = previousQuests, previousInventory, previousGroup
    C_QuestLog.GetQuestObjectives, C_QuestLog.IsComplete = previousObjectives, previousComplete
end
print("Verified item icons on counted objectives, no repeated names, and preserved bank hover and withdrawal hints")

do
    local leader = { guid = "Test-leader", name = "Test member", color = { .83, .62, 1 } }
    local other = { guid = "Test-other", name = "Northshore Longsurname", color = { .53, .94, .48 } }
    local absent = { guid = "Test-absent", name = "Riverwatch Brightforest", color = { 1, .64, .26 } }
    local partyStop = { kind = "turnIn", questID = 70080, title = "Teammate hand-in", label = "Turn in Teammate hand-in",
        questIDs = {}, questNames = { "Teammate hand-in" }, mapName = "Test zone", pickupCount = 0,
        partyMembers = leader.name, partyMemberDetails = { leader }, partyColor = leader.color }
    local personal = { kind = "objective", questID = 2, title = "Solo quest", label = "Solo quest",
        questIDs = { 2 }, questNames = { "Solo quest" }, mapName = "Test zone", pickupCount = 0,
        partyMembers = other.name, partyMemberDetails = { other }, partyColor = other.color, partyForYou = true }
    local later = { kind = "turnIn", questID = 2, title = "Solo quest", label = "Turn in Solo quest",
        questIDs = {}, questNames = { "Solo quest" }, mapName = "Test zone", pickupCount = 0,
        partyMembers = leader.name, partyMemberDetails = { leader }, partyColor = leader.color }
    local shared = { label = "Shared objective", partyMemberDetails = { leader, other, absent } }
    local configured, preferences, following
    local options = { partyQuestSort = "log", includeDungeonQuests = true, questDifficulty = "red" }
    assert(loadfile("PartyQuestChat.lua"))("QuestLoom", addon)
    assert(loadfile("PartyPlan.lua"))("QuestLoom", addon)
    local partyPlan = addon.PartyPlan
    local zoneClicks = 0
    assert(loadfile("PartyShare.lua"))("QuestLoom", addon)
    addon.PartyShare.StartZone = function() zoneClicks = zoneClicks + 1 end
    addon.PartyShare.Regions = function() return {} end
    addon.PartyShare.OtherDungeons = function() return {} end
    partyPlan.Init(options, noop, noop)
    partyPlan.SettingsChanged = function() configured = true end
    partyPlan.Status = function() return "Plan led by", leader end
    partyPlan.Current = function() return { partyStop, shared } end
    partyPlan.IsLeader = function() return false end
    partyPlan.ControlsLocked = function() return following and options.partyRoute == true end
    partyPlan.LeaderOptions = function() return following and options.partyRoute and preferences or nil end
    assert(loadfile("QuestTracker.lua"))("QuestLoom", addon)
    grouped = true
    quests = { { questID = 2, title = "Solo quest", level = 6 } }
    addon.VendorRoute = {FreeSlots=function() return 7 end}
    InitManualDetails(options, { sortChanged = noop, terrainChanged = noop, gatheringChanged = noop, dungeonsChanged = noop,
        vendorRoutingChanged = noop, autoDungeonFocusChanged = noop })
    local partyTracker = currentTracker()
    local route = { partyStop, personal, later }
    local join = { title = "Join Test member", distance = 145, icon = "crown" }
    addon.Tracker.SetRouteState(true, route, 50, {}, {}, {}, nil, nil, nil, join)
    flush()
    assert(partyTracker.routeDetail.visible and partyTracker.routeDetail.text:find("Join Test member · 145 yd", 1, true))
    assert(not partyTracker.rows[1].header.label.text:find("NOW|r") and partyTracker.routeLabel.text:find("3 stops"))
    addon.Tracker.SetRouteState(true, route, 50, {}, {}, { [partyStop] = 50^2, [personal] = 75^2, [later] = 900^2 })
    flush()
    assert(partyTracker.focusKind == "Party route · Turn in" and partyTracker.focusTitle == partyStop.title)
    assert(partyTracker.routeDetail.text:find("For Test member", 1, true) and not partyTracker.routeDetail.visible)
    assert(not partyTracker.focusID and not partyTracker.skip, "A teammate's hand-in does not become a personal quest")
    local memberLine
    for _, questRow in ipairs(partyTracker.rows) do
        if questRow.header.questID == partyStop.questID then memberLine = questRow.rule.color end
    end
    assert(memberLine and memberLine[1] == leader.color[1] and memberLine[2] == leader.color[2],
        "A tracker row for the teammate's quest uses the incoming leg's color")
    local firstRow, ownRow, laterRow = unpack(partyTracker.rows)
    assert(firstRow.header.label.text:find("NOW|r") and firstRow.header.label.text:find("1.|r", 1, true))
    assert(not firstRow.header.label.text:find("50 yd"))
    assert(firstRow.header.partyOnly and not firstRow.disclosure:IsShown())
    assert(not ownRow.header.partyOnly and ownRow.disclosure:IsShown() and ownRow.header.label.text:find("2.|r", 1, true))
    assert(laterRow.header.partyOnly and laterRow.header.questID == ownRow.header.questID
        and laterRow.header.label.text:find("3.|r", 1, true) and not laterRow.header.label.text:find("900 yd", 1, true))
    for index, legHeader in ipairs({ firstRow.header, laterRow.header }) do
        assert(not legHeader.party:IsShown() and legHeader:GetHeight() == legHeader.label:GetStringHeight(),
            "Teammate stops reserve no extra line for the recipient")
        legHeader.scripts.OnEnter(legHeader)
        assert(GameTooltip:IsOwned(legHeader) and GameTooltip:IsShown() and GameTooltip.text == legHeader.questTitle)
        assert(#GameTooltip.lines == 2 and GameTooltip.lines[1] == "For " .. leader.name)
        assert(GameTooltip.lines[2] == (index == 1 and "50 yd" or "900 yd"))
        legHeader.scripts.OnLeave(legHeader)
        assert(not GameTooltip:IsShown())
    end
    local oldClick, opened = QuestMapFrame_OpenToQuestDetails
    QuestMapFrame_OpenToQuestDetails = function(id) opened = id end
    laterRow.header.scripts.OnClick(laterRow.header, "LeftButton")
    assert(not opened, "A teammate's step never opens the personal quest log")
    ownRow.header.scripts.OnClick(ownRow.header, "LeftButton")
    assert(opened == 2)
    do
        local oldShift, oldShare, sharedID = _G.IsShiftKeyDown, addon.PartyShare
        _G.IsShiftKeyDown = function() return true end
        addon.PartyShare = {
            CanShareWaypoint = function(id) return id == 2 end,
            SendWaypoint = function(id) sharedID = id end,
            CanOpenSingle = function(id) return id == 2 end,
            OpenSingle = function(id) assert(not sharedID); sharedID = id end,
        }
        addon.Tracker.ShareChanged()
        flush()
        assert(ownRow.share:IsShown() and ownRow.share.text == "Share" and ownRow.headerRightInset >= 60)
        assert(not laterRow.share or not laterRow.share:IsShown())
        ownRow.share:Click()
        assert(sharedID == 2)
        addon.PartyShare.CanShareWaypoint = function() return false end
        addon.Tracker.ShareChanged()
        flush()
        assert(not ownRow.share:IsShown() and ownRow.headerRightInset == ownRow.detailRightInset)
        sharedID, opened = nil, nil
        laterRow.header.scripts.OnClick(laterRow.header, "LeftButton")
        ownRow.header.dragged = true
        ownRow.header.scripts.OnClick(ownRow.header, "LeftButton")
        ownRow.header.dragged = nil
        assert(not sharedID and not opened, "Dragging or clicking a teammate's step cannot share a quest")
        GameTooltip.lines = {}
        ownRow.header.scripts.OnEnter(ownRow.header)
        assert(table.concat(GameTooltip.lines, " "):find("Shift-click to open party sharing", 1, true))
        ownRow.header.scripts.OnLeave(ownRow.header)
        ownRow.header.scripts.OnClick(ownRow.header, "LeftButton")
        assert(sharedID == 2 and not opened, "Shift-click targets the accepted quest without opening the map")
        _G.IsShiftKeyDown, addon.PartyShare = oldShift, oldShare
    end
    QuestMapFrame_OpenToQuestDetails = oldClick
    GameTooltip.lines = {}
    addon.Tracker.AddStopEntries(GameTooltip, partyStop, { compact = true, titleShown = true })
    assert(GameTooltip.lines[1] == "For Test member")
    do
        local dropped
        partyTracker.moveWaypoint = function(...) dropped = {...} end
        partyTracker.removeWaypoint = function() error("Dropping a zone row outside must cancel") end
        local previousQuests, previousCursor = quests, GetCursorPosition
        quests = {quests[1], {questID=98001, title="Samophlange", level=6},
            {questID=98002, title="Stolen Silver", level=6}}
        addon.Tracker.SetRouteState(true, {partyStop, personal, later}, 50,
            {[98001]={kind="turnIn", difficultyTier=1, difficulty="yellow", level=6},
             [98002]={kind="objective", difficultyTier=1, difficulty="yellow", level=6}}, {}, {})
        flush()
        local source, target = partyTracker.rows[4], partyTracker.rows[5]
        assert(not source.waypoint and source.zoneEntry.zoneQuestID == 98001)
        local function Drop(on)
            local headerButton = source.header
            partyTracker.scroll.mouseOver = on ~= nil
            if on then
                on.mouseOver = true
                GetCursorPosition = function() return 1, on:GetBottom()+1 end
            end
            headerButton.scripts.OnDragStart(headerButton)
            assert(partyTracker.dragging == headerButton)
            headerButton.scripts.OnDragStop(headerButton)
            if on then on.mouseOver = false end
            flush()
        end
        Drop(nil)
        assert(not dropped)
        Drop(firstRow)
        assert(dropped[1].zoneQuestID == 98001 and dropped[1].kind == "turnIn" and dropped[2] == partyStop and dropped[3])
        dropped = nil
        Drop(target)
        assert(not dropped and source.header.questID == 98002 and target.header.questID == 98001)
        partyTracker.moveWaypoint, partyTracker.removeWaypoint = nil, nil
        GetCursorPosition, quests, partyTracker.scroll.mouseOver = previousCursor, previousQuests, false
        addon.Tracker.SetRouteState(true, route, 50, {}, {}, {})
        flush()
    end
    local pairing = partyTracker.partyPairing
    assert(partyTracker.shareZone:IsShown() and partyTracker.shareZone.anchors.RIGHT[2] == pairing)
    partyTracker.shareZone:Click()
    assert(zoneClicks == 1 and not options.partyRoute)
    assert(pairing:IsShown() and pairing.icon.atlas == "quickjoin-button-friendslist-up")
    assert(pairing.clicks[2] == "RightButtonUp" and pairing.tooltip:find("Right-click", 1, true))
    pairing.scripts.OnClick(pairing, "RightButton")
    assert(context.owner == pairing and not configured and not options.partyRoute)
    local party = context
    local tokens = { [leader.guid] = "party2", [other.guid] = "player" }
    _G.UnitTokenFromGUID = function(id) return tokens[id] end
    local function DrawEntry(text)
        local frame, names, portraits = CreateFrame("Frame"), {}, {}
        frame.fontString = frame:CreateFontString()
        frame.fontString:SetText(text)
        frame.fontString:SetSize(frame.fontString:GetStringWidth(), 20)
        function frame.AttachFontString(owner)
            local label = owner:CreateFontString()
            function label:SetTextToFit(value) self:SetText(value) self:SetWidth(self:GetStringWidth()) end
            names[#names + 1] = label
            return label
        end
        function frame:AttachTexture()
            local portrait = self:CreateTexture()
            portraits[#portraits + 1] = portrait
            return portrait
        end
        local width, height = party.children["#" .. text].initializers[1](frame)
        return names, portraits, width, height
    end
    local leadNames, leadPortraits, _, leadHeight = DrawEntry("Plan led by")
    assert(leadNames[1].text == leader.name and leadPortraits[1].portraitUnit == "party2" and leadHeight == 20)
    local nextNames, nextPortraits, _, nextHeight = DrawEntry("1. Turn in Teammate hand-in")
    assert(nextNames[1].text == leader.name and nextPortraits[1].portraitUnit == "party2" and nextHeight == 40)
    tokens[leader.guid] = "party4"
    local names, portraits, width, height = DrawEntry("2. Shared objective")
    assert(#names == 3 and names[1].textColor[1] == leader.color[1] and names[2].textColor[1] == other.color[1])
    assert(portraits[1].portraitUnit == "party4" and portraits[2].portraitUnit == "player")
    assert(not portraits[3].portraitUnit and portraits[3].texture == "Interface\\Icons\\INV_Misc_QuestionMark")
    assert(width <= 420 and height > nextHeight and portraits[3].anchors.TOPLEFT[5] < portraits[1].anchors.TOPLEFT[5])
    assert(not party.children["Coordinate party route"] and party.children["Copy pairing debug"])
    pairing:Click()
    assert(configured and options.partyRoute)
    local guide = ConfigMenu()["Party & Social"].children["Guide me to the party leader"]
    assert(guide.selected())
    guide.click()
    assert(not guide.selected() and options.partyRoute)
    guide.click()
    assert(guide.selected())
    pairing.scripts.OnClick(pairing, "RightButton")
    assert(options.partyRoute and context.children["Copy pairing debug"].action == partyPlan.ShowDiagnostics)
    assert(not context.children["Planned stops · 40"])
    local savedClock = _G.GetTime
    _G.GetTime = function() return 100 end
    partyPlan.IsLeader = function() return true end
    partyPlan.SetActive(true)
    pairing.scripts.OnClick(pairing, "RightButton")
    local limits = assert(context.children["Planned stops · 40"]).children
    assert(limits["40"].selected() and not limits["41"])
    limits["26"].click()
    assert(options.partyStopLimit == 26 and limits["26"].selected())
    partyPlan.IsLeader = function() return false end
    limits["3"].click()
    assert(options.partyStopLimit == 26, "Old menu callbacks must recheck leadership")
    partyPlan.SetActive(false)
    _G.GetTime = savedClock
    following = true
    preferences = { partyQuestSort = "xp", partyNearbyOnly = true, partyNearbyRange = 2000, stickToRoads = true,
        areas = { [9020] = true }, ignoreGreenPriority = true, recipeProfessions = {},
        includeDungeonQuests = false, questDifficulty = "green" }
    addon.Tracker.PartySettingsChanged()
    flush()
    local controls = Routing()
    local lockedSort = controls["Sort · XP/min"].children["XP per minute"]
    assert(lockedSort.selected() and not lockedSort.enabled())
    partyTracker.strategyButton:Click()
    flush()
    local partyPicker = partyTracker.strategyPicker
    assert(partyPicker.rows.xp.mark.text == "1." and not partyPicker.rows.teammates.enabled)
    partyPicker.rows.teammates:Click()
    assert(not options.sortThen and not preferences.sortThen)
    do
        local can, request = partyPlan.CanCollaborate, partyPlan.RequestStrategies
        local submitted
        partyPlan.CanCollaborate = function() return true end
        partyPlan.RequestStrategies = function(order) submitted = table.concat(order,",") end
        addon.Tracker.PartySettingsChanged()
        assert(partyPicker.rows.teammates.enabled and lockedSort.enabled())
        partyPicker.rows.teammates:Click()
        assert(submitted == "xp,teammates" and not options.sortThen and not preferences.sortThen)
        partyPlan.CanCollaborate, partyPlan.RequestStrategies = can, request
        addon.Tracker.PartySettingsChanged()
        assert(not partyPicker.rows.teammates.enabled and not lockedSort.enabled())
    end
    partyPicker.done:Click()
    partyTracker.strategyButton:Click()
    assert(partyPicker:IsShown() and not partyPicker.rows.teammates.enabled, "The shortcut respects the leader's priorities")
    partyPicker.done:Click()
    preferences.partyQuestSort, preferences.sortThen = "travel", {"xp", "areas", "name", "gold"}
    partyTracker.strategyButton:Click()
    assert(partyPicker.rows.xp.mark.text == "1." and partyPicker.rows.gold.mark.text == "2.")
    assert(not partyPicker.rows.gold.enabled and preferences.partyQuestSort == "travel" and #preferences.sortThen == 4)
    partyPicker.rows.gold.scripts.OnDragStart(partyPicker.rows.gold)
    assert(not partyPicker.dragging, "Followers cannot reorder the leader's priorities")
    partyPicker.done:Click()
    preferences.partyQuestSort, preferences.sortThen = "xp", nil
    assert(not Routing("Area").enabled() and not controls.Nearby.enabled() and controls.Nearby.selected())
    assert(not partyTracker.bagButton.enabled and partyTracker.bagButton.count.text=="7")
    partyTracker.bagButton:Click()
    assert(not options.vendorRouting)
    assert(not partyTracker.recalculate.enabled and not partyTracker.roadButton.enabled
        and not partyTracker.routeToggles.stickToRoads.enabled)
    partyTracker.shareZone:Click()
    assert(zoneClicks == 2 and options.partyRoute, "A follower can share quests without editing the plan")
    assert(partyTracker.roadButton.selectedWash:IsShown())
    assert(not partyTracker.greenButton.enabled and not partyTracker.greenButton.selectedWash:IsShown())
    assert(partyTracker.guildMapButton.enabled, "The guild overlay is personal even on a shared route")
    partyTracker.greenButton:Click()
    assert(not options.ignoreGreenPriority)
    assert(firstRow:IsShown() and ownRow:IsShown() and laterRow:IsShown(), "All numbered party stops survive the local view filters")
    local nearbyRange = Routing()["Nearby range · 2000 yd"].children["2000 yd"]
    assert(nearbyRange.selected() and not nearbyRange.enabled())
    nearbyRange.click()
    assert(options.partyNearbyRange == 1000)
    local difficulty = ConfigMenu().Questing.children["Quest difficulty · Up to green"].children
    assert(difficulty["Up to green"].selected() and not difficulty["Up to green"].enabled())
    difficulty.Automatic.click()
    local questing = ConfigMenu().Questing.children
    local sharedDifficulty = questing["Quest difficulty · Up to green"].children
    local focus = questing["Automatically focus current dungeon"]
    assert(not sharedDifficulty.Automatic.enabled() and not focus.enabled())
    sharedDifficulty.Automatic.click()
    focus.click()
    assert(options.questDifficulty == "red" and options.autoDungeonFocus == nil)
    local dungeons = Routing()["Include dungeon quests"]
    assert(not dungeons.selected() and not dungeons.enabled())
    local road = ConfigMenu().Travel.children["Stick to roads"]
    assert(road.selected() and not road.enabled())
    road.click()
    assert(not options.stickToRoads)
    pairing:Click()
    flush()
    assert(partyTracker.bagButton.enabled)
    addon.VendorRoute = nil
    assert(not options.partyRoute and Routing("Area").enabled() and not partyTracker.roadButton.selectedWash:IsShown())
    assert(ConfigMenu().Questing.children["Quest difficulty · Up to red"].children["Up to red"].enabled())
    grouped = false
    addon.Tracker.PartySettingsChanged()
    assert(not pairing:IsShown() and not partyTracker.shareZone:IsShown())
    addon.PartyShare = nil
end
print("Verified party itinerary portraits, matching member colors, wrapping, and personal quest controls")

do
    local profiles = {
        { name = "Test Mage", tag = "Test_01#1", accountKey = "test_01#1", zone = "Test Forest",
            level = 18, classID = 8, xpText = "75% · 750 / 1000 XP", percent = 75, maximum = 1000,
            skills = { "Alchemy 145/225" }, live = true },
        { name = "Test Smith", tag = "Test_01#1", accountKey = "test_01#1", zone = "Test Town",
            level = 20, xpText = "50% · 500 / 1000 XP", percent = 50, maximum = 1000,
            skills = { "Blacksmithing 150/225" }, displayGoals = { { id = 24, stage = "o" } }, live = false, age = 140 },
    }
    local warrior = { name = "Test Warrior", classID = 1, level = 20 }
    local priest = { name = "Test Priest", classID = 5, level = 19, availableThrough = "Test Main" }
    local guildSettings = {}
    local shared, account, sharingQuests, watching, requests, whisper
    addon.GuildFinder = {
        OwnBattleTag = function() return "Test_02#1" end,
        OwnProfile = function()
            return { name = "Test Player", tag = account and "Test_02#1" or nil, zone = "Test Forest",
                level = 18, xpText = "20% · 200 / 1000 XP", percent = 20, maximum = 1000,
                skills = { "Cooking 35/75" },
                displayGoals = sharingQuests and { { id = 23, stage = "t" } } or {},
                shareStatus = shared and "Sent to guild" or "Live profile off" }
        end,
        Status = function() return "Test Guild", shared, account, sharingQuests end,
        GuildSettings = function() return guildSettings end,
        GuildRoster = noop,
        SetSharing = function(value) shared = value addon.GuildFinderView.Refresh() end,
        SetAccountSharing = function(value) account = value addon.GuildFinderView.Refresh() end,
        SetQuestSharing = function(value) sharingQuests = value addon.GuildFinderView.Refresh() end,
        SetWatching = function(value) watching = value end,
        Request = function() requests = (requests or 0) + 1 end,
        Profiles = function(search)
            if search == "blacksmithing" then return { profiles[2] } end
            assert(search == "")
            return profiles
        end,
        SuggestParties = function(size, search)
            if search ~= "" then return {} end
            local members = size == 2 and { warrior, priest } or { warrior, priest, profiles[1] }
            return { { low = size == 2 and 19 or 18, high = 20, members = members, both = true,
                shared = { { id = 24, count = 2, sameStep = true } } } }
        end,
    }
    _G.ChatFrameUtil = { SendTell = function(name) whisper = name end }
    local seeking = false
    addon.GuildSync = { Seeking = function() return seeking end }
    addon.GuildServices = { Record = noop }
    addon.GuildCrafting = { MaterialRequests = function() return {} end }
    addon.GuildLootView = { Equipment = function() return { unresolved = 15, empty = 2, summary = "0 of 15 equipped items scored" } end,
        Summary = noop, Equipped = noop }
    addon.CharacterStorage = { Characters = function() return {} end }
    addon.GuildProfile = { ServerTime = function() return 1770000000 end, Age = function() return "Today" end }
    for _, module in ipairs({ "GuildParties", "GuildFlags", "GuildOwners", "GuildWorkspace", "GuildPresentation",
        "GuildTalentCatalog", "GuildWire", "GuildTalentView", "GuildTalentGuides", "GuildRoles", "CharacterProgress", "GuildFinderView" }) do assert(loadfile(module .. ".lua"))("QuestLoom", addon) end

    local ui = addon.GuildWorkspace
    ui.Init({})
    currentTracker().guildButton:Click()
    local finderWindow
    for _, widgetFrame in ipairs(created) do
        if widgetFrame.name == "QuestLoomGuildFinder" then finderWindow = widgetFrame end
    end
    assert(finderWindow and finderWindow:IsShown() and watching and requests == 1)
    assert(ui.Current() == "Overview" and finderWindow.movable and finderWindow.title.text=="Guild Info")
    local overview = ui.CurrentModel()
    assert(overview.title == "Today")
    local equipmentReview
    for _, entry in ipairs(overview.rows) do if entry.title == "Review gear" then equipmentReview = entry end end
    assert(equipmentReview and equipmentReview.meta:find("0 of 15 equipped items scored", 1, true))

    ui.Open("Characters")
    local characters = ui.CurrentModel()
    assert(characters.rows[1].title == "You · Test Player" and characters.rows[1].meta:find("Live profile off", 1, true))
    assert(characters.rows[1].right == "20% XP" and characters.rows[1].meter == .2)
    assert(characters.rows[1].hint:find("200 / 1000 XP", 1, true))
    assert(characters.rows[3].right == "75% XP" and characters.rows[3].meter == .75)
    assert(characters.rows[4].right == "50% XP" and characters.rows[4].meter == .50)
    assert(characters.rows[2].title == "Test_01#1")

    local state = ui.State("Characters")
    state.query = "blacksmithing"
    ui.Draw()
    local matching = ui.CurrentModel()
    assert(matching.rows[1].title == "You · Test Player" and matching.rows[#matching.rows].title == "Test Smith")
    matching.rows[#matching.rows].action()
    local requested
    C_QuestLog.RequestLoadQuestByID = function(id) requested = id end
    ui.Draw()
    assert(requested == 24 and ui.CurrentModel().detail.title == "Test Smith")
    ui.Escape()
    assert(not ui.CurrentModel().detail and state.query == "blacksmithing")
    state.query = nil

    ui.Draw()
    for _, entry in ipairs(ui.CurrentModel().rows) do if entry.title == "Test Mage" then entry.action() break end end
    ui.Draw()
    for _, entry in ipairs(ui.CurrentModel().detail.rows) do if entry.title == "Whisper" then entry.action() break end end
    assert(whisper == "Test Mage")
    ui.Escape()
    currentTracker().guildButton:Click()
    assert(not watching and not finderWindow:IsShown())
end
print("Verified QuestLoom opens the unified guild window, preserves search and displays manual contact")
