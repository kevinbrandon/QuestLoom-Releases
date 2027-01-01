-- Synthetic accounts use underscores and a single digit to avoid real BattleTags.
local frames = {}
date = os.date
local widget = {}
function widget:SetPoint(...) self.anchor = { ... } end
function widget:ClearAllPoints() self.anchor = nil end
function widget:SetSize(w, h) self.w, self.h = w, h end
function widget:SetWidth(w) self.w = w end
function widget:SetHeight(h) self.h = h end
function widget:GetWidth() return self.w or 1 end
function widget:GetHeight() return self.h or 1 end
function widget:SetRotation(angle) self.rotation = angle end
function widget:SetText(text) self.text = text end
function widget:GetText() return self.text or "" end
function widget:GetStringWidth() return #(self.text or "") * 6 end
function widget:SetScript(key, callback) self.scripts[key] = callback end
function widget:HookScript(key, callback)
    local before = self.scripts[key]
    self.scripts[key] = function(...) if before then before(...) end callback(...) end
end
function widget:SetShown(shown)
    if self.shown == shown then return end
    self.shown = shown
    local callback = self.scripts[shown and "OnShow" or "OnHide"]
    if callback then callback(self) end
end
function widget:Show() self:SetShown(true) end
function widget:Hide() self:SetShown(false) end
function widget:IsShown() return self.shown end
function widget:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function widget:SetFocus() self.focus = true end
function widget:SetMultiLine(value) self.multiLine = value end
function widget:HighlightText() self.highlighted = self.text end
function widget:HasFocus() return self.focus end
function widget:ClearFocus() self.focus = false end
function widget:SetEnabled(enabled) self.enabled = enabled end
function widget:SetTexture(image) self.image = image end
function widget:SetTexCoord(...) self.coords = {...} end
function widget:GetThumbTexture() self.thumb = self.thumb or self:CreateTexture() return self.thumb end
function widget:SetMinMaxValues(low, high) self.low, self.high = low, high end
function widget:SetValue(value)
    self.value = self.low and math.min(self.high, math.max(self.low, value)) or value
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, self.value) end
end
function widget:GetValue() return self.value end
function widget:SetVerticalScroll(value)
    self.offset = value
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self, value) end
end
function widget:GetVerticalScroll() return self.offset or 0 end
function widget.GetFrameLevel() return 1 end
function widget:SetMovable(value) self.movable = value end
function widget:StartMoving() assert(self.movable) self.dragging = true end
function widget:StartSizing(corner) assert(corner=="BOTTOMRIGHT") self.dragging = true end
function widget:StopMovingOrSizing() self.dragging = nil end
local function Noop() end
function CreateFrame(kind, name, parent, template)
    local frame = setmetatable({ kind = kind, name = name, parent = parent, template = template, scripts = {}, shown = true },
        { __index = function(_, key) return widget[key] or ((key:match("^Set") or key:match("^Enable")
            or key == "RegisterForDrag" or key == "HighlightText") and Noop or nil) end })
    frames[#frames + 1] = frame
    return frame
end
function widget:CreateFontString() return CreateFrame("Text", nil, self) end
function widget:CreateLine() return CreateFrame("Line", nil, self) end
function widget:SetStartPoint(...) self.start = {...} end
function widget:SetEndPoint(...) self.finish = {...} end
function widget:SetAtlas(name) self.atlas = name end
function widget:SetDesaturated(value) self.dim = value end
function widget:CreateTexture() return CreateFrame("Texture", nil, self) end
UIParent = CreateFrame("Frame")
UIParent:SetSize(1280, 720)
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function Tick()
    local pending = timers
    timers = {}
    for _, callback in ipairs(pending) do callback() end
end

local addon = {}
local function Load(files) for _, name in ipairs(files) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end end
Load({ "GearPlanner", "GuildParties", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildQuestCatalog", "GuildQuestHistory", "GuildQuestCoverage",
    "GuildServices", "GuildTalentCatalog", "GuildBuildReader", "GuildOwners", "GuildGroups", "GuildSync", "GuildProfile", "GuildCrafting",
    "WindowMover", "GuildWorkspace", "GuildPresentation", "GuildMacros", "GuildWire" })
local time, bankOpen, sent, watching = 1767225600 + 103 * 86400, false, 0, nil
local scope, player = "Fixture Guild", "Fixture-Self"
GetServerTime = function() return time end
GetTime = function() return 100 end
UnitRace = function() return "Undead", "Scourge", 5 end
UnitFactionGroup = function() return "Horde" end
UnitClass = function() return "Mage", "MAGE", 8 end
UnitLevel = function() return 33 end
GetInventoryItemID = function(_, slot) if slot ~= 2 and slot ~= 17 then return 290000 + slot end end
_G.GetInventoryItemLink = function() return nil end
C_Map = { GetMapInfo = function(id) return { name = id == 1421 and "Silverpine Forest" or "Fixture District " .. id } end }
C_QuestLog = { GetTitleForQuestID = function(id) return id == 451 and "A Recipe For Death" or "Fixture quest " .. id end }
_G.C_Spell = { GetSpellName = function(id) return id == 2963 and "Bolt of Linen Cloth" or "Fixture recipe " .. id end }
_G.C_Reputation = { GetFactionDataByID = function() return { reaction = 5 } end }
C_Item = {
    GetItemInfo = function(ref)
        if tostring(ref):find("6682", 1, true) then return "Fixture Mage Robe", ref, 3, 31, 26, nil, nil, nil, "INVTYPE_CHEST", 1234, nil, nil, nil, 2 end
        return "Linen Cloth", ref, 1, 1, 1, nil, nil, nil, "", 123, 12, nil, nil, 0
    end,
    GetItemStats = function() return { ITEM_MOD_INTELLECT_SHORT = 11, ITEM_MOD_STAMINA_SHORT = 4,
        ITEM_MOD_HEALING_DONE_SHORT = 20, ITEM_MOD_SPELL_POWER_SHORT = 7 } end,
    GetItemNameByID = function(id) return id == 2589 and "Linen Cloth" or "Fixture item" end,
}
local function Containers(count) return { at = time, containers = { { items = { { id = 2589, count = count } } } } } end
local recipe = { name = "Bolt of Linen Cloth", learned = true, crafting = {
    outputID = 2996, yieldMin = 1, yieldMax = 1, materials = { { items = { 2589 }, quantity = 2 } },
} }
local record = { name = "Fixture Mage of the Long Unicode Realm · Έλενα", bags = Containers(1), bank = Containers(5),
    professions = { [197] = { name = "Tailoring", rank = 80, recipes = { [2963] = recipe } } },
    guildServiceHistory = { version = 1, guilds = { [scope] = { at = time, level = 33, rested = 15,
        xp = 50, xpMax = 100, hearthName = "The Sepulcher", free = 0, map = 1421 } } } }
addon.CharacterStorage = { Current = function() return record, player end,
    CharacterName = function(row) return row.name end, Characters = function() return { { record = record, key = player, current = true } } end }
assert(loadfile("ProfessionKnowledge.lua"))("QuestLoom", addon)
addon.ProfessionKnowledge = {
    List = function() return { { id = 197, name = "Tailoring", skill = record.professions[197] } } end,
    RankLabel = function() return "80/150" end, SkillLabel = function() return "Tailoring" end,
    RecipeLink = function() return "spell:2963" end,
    RecipeOutput = addon.ProfessionKnowledge.RecipeOutput,
}
addon.QuestItems = { Get = function() return { bankLive = bankOpen } end, GetActiveQuests = function() return {} end }
addon.QuestGold = { Coins = function(copper) return tostring(copper) end }
addon.Tracker = { ShowGear = Noop, ShowQuestReview = Noop }
local saved, prefs = {}, {}
addon.CharacterMoney = { Rows = function(character, characters)
    assert(character == record and characters[1].record == record)
    return { { title = "On hand · 1|Tcoin|t" }, { title = "Account total · 1|Tcoin|t" },
        { title = "Guild bank · Fixture Guild · 3|Tcoin|t" } }
end }
local offline = { observedAt = time, blocks = {}, source = "Direct",
    revision = 1, level = 33, combo = addon.GuildManifest.Combo("Scourge", 5, "Horde", 8),
    gear = { 63, 63, 63, 0, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63, 63 },
    talents = { 63, 63, 63 }, professions = { { id = 15, skill = 511 }, { id = 15, skill = 511 } },
    tree = 0, flags = 0, zone = 0 }
local roster = {
    { key = "offline", identity = "Fixture-A", name = "Fixture offline alt Äñe", level = 33, zone = "Silverpine Forest",
        classID = 8, snapshot = offline, skills = {}, xpText = "XP unavailable", availableThrough = "Linked owner" },
    { key = "roster", identity = "Fixture-B", name = "Fixture roster only", level = 33, zone = "Zone unknown",
        classID = 1, fromRoster = true, skills = {}, xpText = "XP unavailable" },
    { key = "leveling", identity = "Fixture-C", name = "Fixture leveling guildmate", level = 34, zone = "Silverpine Forest",
        map = 1421, classID = 3, live = true, availableNow = true, skills = {} },
}
local own = { key = "self", name = record.name, level = 33, classID = 8, displayGoals = {}, skills = {},
    xpText = "50% · 50 / 100 XP", zone = "Silverpine Forest", shareStatus = "Live profile off" }
addon.GuildFinder = {
    UIContext = function() return scope, player end,
    GuildRoster = function() return scope, {} end, GuildSettings = function() return saved end,
    Status = function() return scope, saved.live end,
    OwnProfile = function() return own end, Profiles = function() return roster end, SuggestParties = function() return {}, false, roster end,
    Request = Noop, SetWatching = function(value) watching = value end, ObservedQuestOffer = Noop,
}
Load({ "GuildTalentView", "GuildTalentGuides", "GuildLootView", "GuildPortrait", "GuildAlignment", "GuildQuestsView", "GuildSharingView", "GuildServiceView", "GuildRoles", "CharacterProgress", "GuildFinderView" })
local ui = addon.GuildWorkspace
ui.Init(prefs)
local insertLink
_G.ChatFrameUtil = {InsertLink = Noop}
hooksecurefunc = function(owner, key, fn)
    assert(owner == _G.ChatFrameUtil and key == "InsertLink")
    insertLink = fn
end
addon.GuildLootView.Init(prefs)
hooksecurefunc = nil

local function Find(rows, text)
    for _, row in ipairs(rows or {}) do if row.title == text or row.label == text then return row end end
end
local function Action(rows, text)
    local entry = assert(Find(rows, text), "Missing action " .. text)
    entry.action()
    ui.Draw()
end
local function Window(name)
    for _, frame in ipairs(frames) do if frame.name == name then return frame end end
end

prefs.guildView = "Loot"
ui.Open()
assert(ui.Current() == "Overview" and watching and prefs.guildView == "Overview")
do
    local window = Window("QuestLoomGuildFinder")
    window.navigation.Macros.scripts.OnClick()
    local modal, state = window.modal, ui.State("Macros")
    assert(ui.Current()=="Macros" and state.class==8 and #ui.CurrentModel().rows==12)
    Action(ui.CurrentModel().controls, "Mage")
    Action(modal.list.rows, "Warrior")
    assert(Find(ui.CurrentModel().rows, "Taunt") and not Find(ui.CurrentModel().rows, "Emergency Blink"))
    Action(ui.CurrentModel().controls, "All uses")
    Action(modal.list.rows, "Tanking")
    assert(#ui.CurrentModel().rows==3)
    Action(ui.CurrentModel().rows, "Sunder Armor")
    local function CopyMacro(detail)
        for _, row in ipairs(detail.rows) do
            if row.button=="Copy macro" then row.action() return end
        end
        error("Missing Copy macro button")
    end
    CopyMacro(ui.CurrentModel().detail)
    local input = modal.input
    local expected = "#showtooltip\n/startattack [harm,nodead]\n/cast [harm,nodead] Sunder Armor"
    assert(input:IsVisible() and input.multiLine and input:HasFocus() and input.highlighted==expected)
    ui.Draw()
    assert(input:GetText()==expected)
    ui.Escape()
    ui.Escape()
    Action(ui.CurrentModel().controls, "Warrior")
    Action(modal.list.rows, "All classes")
    Action(ui.CurrentModel().controls, "Tanking")
    Action(modal.list.rows, "All uses")
    local rows, seen = ui.CurrentModel().rows, {}
    assert(#rows==76)
    for _, row in ipairs(rows) do
        assert(not seen[row.key])
        seen[row.key] = true
        row.action()
        local detail = ui.Model("Macros").detail
        assert(detail.title==row.title)
        CopyMacro(detail)
        local text = input:GetText()
        assert(#text<=255 and text:match("^#showtooltip\n/") and text==input.highlighted)
        assert(not text:find("/run") and not text:find("/script"))
        ui.Escape()
    end
    ui.Escape()
    window.query:SetFocus()
    window.query:SetText("FORTITUDE")
    window.query.scripts.OnEnterPressed(window.query)
    assert(#ui.CurrentModel().rows==1 and ui.CurrentModel().rows[1].classID==5)
    Action(ui.CurrentModel().controls, "How to set up")
    assert(modal:IsShown() and not input:IsShown() and not input.multiLine)
    ui.Escape()
    ui.Clear(state)
    ui.Open("Overview")
end
local today = ui.CurrentModel()
for _, id in ipairs({"Find Group", "Loot", "Reputation"}) do
    assert(not Window("QuestLoomGuildFinder").navigation[id])
end
assert(not Window("QuestLoomGuildFinder").navigation["Find Group"] and not Find(today.rows, "Find a group") and Find(today.rows, "My alts"))
assert(Find(today.rows, "Review gear").meta:find("0 of 15 equipped items scored", 1, true))
Action(today.rows, "Review gear")
local equipment = ui.CurrentModel()
assert(equipment.title == "Equipped gear" and #equipment.rows == 18)
local resultsList
for _, frame in ipairs(frames) do
    if frame.parent == Window("QuestLoomGuildFinder") and frame.kind == "ScrollFrame" and frame:IsShown() then resultsList = frame break end
end
assert(resultsList)
resultsList.scripts.OnMouseWheel(resultsList, -2)
local offset = resultsList:GetVerticalScroll()
assert(offset > 0)
ui.Draw()
assert(resultsList:GetVerticalScroll() == offset, "A visible refresh retains the scroll anchor")
do
    local window, state = Window("QuestLoomGuildFinder"), ui.State("Loot")
    local link = "|cff0070dd|Hitem:6682:0:0:0:0:0:0|h[Fixture Mage Robe]|h|r"
    local focused, modified = nil, true
    _G.GetCurrentKeyBoardFocus = function() return focused end
    _G.IsModifiedClick = function(key) return modified and key == "CHATLINK" end
    insertLink(link)
    assert(not state.query, "Equipped does not capture links")
    Action(equipment.controls, "Find recipients")
    assert(not window.query:HasFocus() and ui.CurrentModel().search:find("Shift-click a bag", 1, true))
    focused = CreateFrame("EditBox")
    insertLink(link)
    assert(not state.query, "Leave links intended for chat alone")
    focused, modified = nil, false
    insertLink(link)
    assert(not state.query, "Ignore programmatic links")
    modified = true
    Action(ui.CurrentModel().controls, "Now")
    insertLink(link)
    assert(not state.query, "A picker blocks the background search")
    ui.Escape()
    insertLink(link)
    assert(window.query:GetText() == link and state.query == link and not window.query:HasFocus())
    assert(Find(ui.CurrentModel().rows, "Fixture Mage Robe"), "Shift-click evaluates the exact link immediately")
    _G.GetCurrentKeyBoardFocus, _G.IsModifiedClick = nil, nil
    window.query:SetFocus()
    insertLink("item:6682")
    assert(state.query == "item:6682", "Explicitly focused insertion remains available")
    window.query:ClearFocus()
end
assert(addon.GuildLootView.InsertLink("item:6682:0:0:0:0:0:0", true))
local recipient = assert(Find(ui.CurrentModel().rows, roster[1].name))
assert(recipient.right == "Clear score upgrade")
recipient.action()
ui.Draw()
assert(ui.CurrentModel().detail.title == roster[1].name)
Action(ui.CurrentModel().detail.rows, "Copy name")
ui.Escape()
assert(ui.CurrentModel().detail)
ui.Escape()
assert(not ui.CurrentModel().detail)
do
    local oldItem, oldTip = C_Item.GetItemInfo, C_TooltipInfo
    local oldKnowledge, oldSkills = addon.ProfessionKnowledge, offline.professions
    assert(loadfile("ProfessionKnowledge.lua"))("QuestLoom", addon)
    C_Item.GetItemInfo = function(ref)
        if ref == "item:90001" then return "Pattern: Bolt of Linen Cloth",ref,2,10,0,nil,nil,1,"",123,0,9,2,0 end
        return oldItem(ref)
    end
    C_TooltipInfo = {GetItemByID=function()
        return {lines={{args={{field="leftText",stringVal="Requires Tailoring (75)"}}}}}
    end}
    offline.professions, offline.recipes = {{id=9,skill=100}}, {[2963]=197}
    roster[2].rosterRanks, roster[3].skillRanks = {Tailoring=100}, {[197]=80}
    assert(addon.GuildLootView.InsertLink("item:90001", false))
    local list = ui.CurrentModel()
    assert(list.title == "Recipe recipients" and #list.rows == 3 and not Find(list.rows,roster[1].name))
    assert(Find(list.rows,roster[2].name).right == "Ask first")
    roster[3].snapshot = {revision=1, professions={{id=9,skill=80}}, recipes={[2964]=197}}
    ui.Draw()
    list = ui.CurrentModel()
    assert(Find(list.rows,roster[3].name).right == "Can learn now")
    roster[3].snapshot = nil
    Find(list.rows,roster[3].name).action()
    ui.Draw()
    assert(ui.CurrentModel().detail.title == roster[3].name)
    assert(Find(ui.CurrentModel().detail.rows, "Copy name"))
    ui.Escape()
    addon.ProfessionKnowledge, offline.professions, offline.recipes = oldKnowledge, oldSkills, nil
    roster[2].rosterRanks, roster[3].skillRanks = nil,nil
    C_Item.GetItemInfo, C_TooltipInfo = oldItem, oldTip
    addon.GuildLootView.InsertLink("item:6682:0:0:0:0:0:0", true)
end
ui.Open("Characters")
assert(Find(ui.CurrentModel().rows, "Fixture roster only"))
assert(not Window("QuestLoomGuildFinder").navigation["My Characters"])
do
    local pool = Window("QuestLoomGuildFinder").list.pool
    local originalInset = pool[2].icon.anchor[2]
    local offsets = {TANK=.1, HEALER=.2, DAMAGER=.3}
    _G.GetTexCoordsForRole = function(role) return offsets[role],.5,0,1 end
    _G.GetTexCoordsForRoleSmallCircle = function(role) return offsets[role]+.5,1,0,1 end
    saved.planFlags = 4
    local me = "You · " .. own.name
    Action(ui.CurrentModel().rows, me)
    local bar = Window("QuestLoomGuildFinder").details.pool[2].roles
    assert(bar.model.saved == saved)
    _G.GetTexCoordsForRole = nil
    local other = CreateFrame("Frame")
    addon.GuildRoles.Draw(other, {roles={mask=32}}, 320, Noop)
    for i,role in ipairs({"TANK","HEALER","DAMAGER"}) do
        local full, small = bar.buttons[i].icon, other.roles.buttons[i].icon
        assert(full.image == "Interface\\LFGFrame\\UI-LFG-ICON-ROLES" and full.coords[1] == offsets[role])
        assert(small.image == "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES" and small.coords[1] == offsets[role]+.5)
        assert(bar.buttons[i].box:IsShown() and not bar.buttons[i].check:IsShown())
    end
    _G.GetTexCoordsForRoleSmallCircle = nil
    bar.buttons[1].scripts.OnClick()
    bar.buttons[3].scripts.OnClick()
    assert(saved.planFlags == 44 and bar.buttons[1].check:IsShown())
    bar.buttons[1].scripts.OnClick()
    assert(saved.planFlags == 12)
    Action(ui.CurrentModel().rows, me)
    assert(not ui.CurrentModel().detail)
    saved.planFlags = nil
    roster[1].tag, roster[1].ownerAlias = "Test_01#1", "Owner character"
    roster[3].tag = "test_01#1"
    roster[3].skills = {"Mining 110/150", "Engineering 93/150"}
    ui.Draw()
    local rows = ui.CurrentModel().rows
    assert(rows[1].selfPortrait and rows[2].title == "Test_01#1")
    assert(rows[1].meta:find(" · Tailoring 80/150", 1, true))
    assert(rows[4].wrap and rows[4].meta:find(" · Mining 110/150, Engineering 93/150", 1, true))
    assert(not rows[6].wrap and not rows[6].meta:find("Tailoring", 1, true))
    assert(rows[3].title == roster[1].name and rows[4].title == roster[3].name)
    assert(rows[5].title == "Other characters" and rows[6].title == roster[2].name)
    assert(rows[2].indent > 0 and rows[3].indent > rows[2].indent)
    assert(pool[3].icon.anchor[2] > pool[2].primary.anchor[2])
    assert(pool[3].primary.anchor[2] == pool[3].secondary.anchor[2])
    roster[1].tag, roster[1].ownerAlias, roster[3].tag = nil, nil, nil
    roster[3].skills = {}
    ui.Draw()
    assert(#ui.CurrentModel().rows == 4 and pool[3].icon.anchor[2] == originalInset)
end
do
    local storage, finder = addon.CharacterStorage, addon.GuildFinder
    local characters, guildRoster, money = storage.Characters, finder.GuildRoster, addon.CharacterMoney.Rows
    local alt = {name = roster[1].name, guildServiceHistory={version=1, guilds={
        [scope]={at=time, xp=0, xpMax=900, free=4, rested=30, level=33, hearthName="Brill"} }}}
    local other = {name = "Outside Guild", professions = record.professions}
    storage.Characters = function()
        return {{key=player, current=true, record=record}, {key="Fixture-A", record=alt}, {key="Other", record=other}}
    end
    finder.GuildRoster = function() return scope, {offline=roster[1]} end
    addon.CharacterMoney.Rows = function(character, all)
        assert(#all == 3)
        return {{title="Wallet of " .. character.name}}
    end
    roster[3].xp, roster[3].maximum = 25, 100
    ui.Draw()
    local rows = ui.CurrentModel().rows
    assert(Find(rows, alt.name).meter == 0 and Find(rows, alt.name).right == "0% XP")
    assert(Find(rows, roster[3].name).meter == .25 and Find(rows, roster[3].name).right == "25% XP")
    assert(Find(rows, roster[2].name).meter == nil and not Find(rows, other.name))
    Action(rows, alt.name)
    local details = ui.CurrentModel().detail.rows
    assert(Find(details,"150% rested · 4 free bag slots") and Find(details,"Hearthstone · Brill"))
    assert(Find(details,"View bank and bags") and Find(details,"View recipes") and Find(details,"Copy name"))
    assert(Find(details,"Wallet of " .. alt.name))
    assert(not details[1].roles.saved)
    Action(ui.CurrentModel().rows, alt.name)
    assert(not ui.CurrentModel().detail and not ui.State("Characters").selected)
    local oldName = roster[2].name
    roster[2].name = alt.name
    ui.State("Characters").selected = roster[2].identity
    ui.Draw()
    assert(not Find(ui.CurrentModel().detail.rows, "View bank and bags"), "A matching name cannot expose local tools")
    roster[2].snapshot = {times={progress=time}, gear={}, talents={}, professions={}, progress={
        gold={{at=time-2,value=1},{at=time,value=20000}},
        xp={{at=time,level=33,xp=15,maximum=100,value=33.15}},
        [197]={{at=time,value=102}}}}
    ui.Draw()
    local detail = ui.CurrentModel().detail.rows
    assert(Find(detail,"Progress over time").right:match("Shared"))
    assert(Find(detail,"Gold · 2g 0s 0c").trend and Find(detail,"Experience · Lv 33 · 15 / 100 XP"))
    assert(Find(detail,"Tailoring · 102") and not Find(detail,"View bank and bags"))
    roster[2].snapshot = nil
    ui.Draw()
    assert(not Find(ui.CurrentModel().detail.rows,"Progress over time"))
    roster[2].name = oldName
    roster[3].xp, roster[3].maximum = 0, 0
    ui.Draw()
    assert(Find(ui.CurrentModel().rows, roster[3].name).right == "Max level")
    Action(ui.CurrentModel().controls, "My alts")
    rows = ui.CurrentModel().rows
    assert(Find(rows, other.name) and Find(rows, alt.name) and not Find(rows, oldName))
    assert(Find(rows, other.name).meta:find(" · Tailoring 80/150", 1, true))
    Action(rows, other.name)
    assert(Find(ui.CurrentModel().detail.rows, "Wallet of " .. other.name))
    local inventory, opened = addon.CharacterInventoryView, {}
    addon.CharacterInventoryView = {Show=function(key, recipes) opened[key] = recipes end}
    Action(ui.CurrentModel().detail.rows, "View bank and bags")
    assert(opened.Other == false)
    ui.Open("Overview")
    Action(ui.CurrentModel().rows, alt.name)
    assert(ui.Current()=="Characters" and ui.CurrentModel().detail.title == alt.name)
    Action(ui.CurrentModel().detail.rows, "View recipes")
    assert(opened["Fixture-A"] == true)
    addon.CharacterInventoryView = inventory
    roster[3].xp, roster[3].maximum = nil, nil
    storage.Characters, finder.GuildRoster, addon.CharacterMoney.Rows = characters, guildRoster, money
    prefs.guildView = "My Characters"
    ui.Clear(ui.State("Characters"))
    ui.Open()
    assert(ui.Current()=="Characters" and ui.State("Characters").mine and prefs.guildView=="Characters")
    Action(ui.CurrentModel().controls,"My alts")
end
do
    local first, other = roster[1], roster[3]
    local label = addon.ProfessionKnowledge.SkillLabel
    addon.ProfessionKnowledge.SkillLabel = function(id)
        return ({[165]="Leatherworking", [185]="Cooking", [197]="Tailoring"})[id]
    end
    first.rosterSkills = {"Leatherworking 161", "Skinning 262", "Cooking 101/150"}
    other.snapshot = { recipes={[2963]=197}, professions={}, observedAt=time }
    Action(ui.CurrentModel().rows, first.name)
    assert(Find(ui.CurrentModel().rows, first.name).meta:find("Leatherworking 161, Skinning 262, Cooking 101/150", 1, true))
    assert(Find(ui.CurrentModel().detail.rows, "No recipes shared"))
    offline.recipes, offline.recipeTimes = {[3766]=165,[3753]=165,[2538]=185}, {[3753]=time-120}
    ui.Draw()
    local professions = ui.CurrentModel().detail.rows
    assert(Find(professions,"3 shared recipes").button=="View recipes")
    assert(Find(professions,"Leatherworking 161").button=="2 recipes")
    assert(Find(professions,"Cooking 101/150").button=="1 recipe")
    assert(not Find(professions,"Skinning 262").button)
    Action(professions,"Leatherworking 161")
    local book = ui.CurrentModel()
    assert(book.title=="Recipes · "..first.name and #book.rows==2)
    assert(book.rows[1].key==3753 and book.rows[1].link=="spell:3753" and book.rows[1].meta=="Leatherworking · 2 min ago")
    Action(book.rows,book.rows[1].title)
    assert(Find(ui.CurrentModel().detail.rows,first.name) and not Find(ui.CurrentModel().detail.rows,other.name))
    offline.unverified = true
    ui.Draw()
    assert(Find(ui.CurrentModel().detail.rows,first.name).meta:find("unverified"))
    offline.unverified = nil
    ui.Escape()
    addon.GuildServiceView.InsertLink("spell:2963")
    assert(Find(ui.CurrentModel().rows,"No shared recipes match."), "No unrelated local, linked or guild recipes")
    Action(ui.CurrentModel().controls,"Clear filters")
    assert(#ui.CurrentModel().rows==3 and Find(ui.CurrentModel().controls,"All professions"))
    ui.Escape()
    assert(ui.Current()=="Characters" and ui.CurrentModel().detail.title==first.name)
    Action(ui.CurrentModel().detail.rows,"3 shared recipes")
    assert(#ui.CurrentModel().rows==3)
    local spells, trades = C_Spell, _G.C_TradeSkillUI
    C_Spell = nil
    _G.C_TradeSkillUI = {GetRecipeInfo=function(id) if id==3753 then return {name="Handstitched Leather Belt"} end end}
    ui.Draw()
    assert(Find(ui.CurrentModel().rows,"Handstitched Leather Belt") and Find(ui.CurrentModel().rows,"Recipe #3766"))
    C_Spell, _G.C_TradeSkillUI = spells, trades
    addon.GuildServiceView.InsertLink("2538")
    assert(#ui.CurrentModel().rows==1 and ui.CurrentModel().rows[1].key==2538)
    offline.recipes[2538] = nil
    ui.Draw()
    assert(Find(ui.CurrentModel().rows,"No shared recipes match."))
    offline.recipes, offline.recipeTimes = nil,nil
    ui.Draw()
    assert(Find(ui.CurrentModel().rows,"Recipes no longer available"))
    Action(ui.CurrentModel().controls,"Back to character")
    assert(Find(ui.CurrentModel().detail.rows,"No recipes shared"))
    first.rosterSkills, other.snapshot, addon.ProfessionKnowledge.SkillLabel = nil,nil,label
    ui.Escape()
end
do
    local window = Window("QuestLoomGuildFinder")
    local list, details = window.list.frame, window.details.frame
    local oldCount, oldXP = #roster, own.xpText
    for i = 1, 30 do
        roster[#roster + 1] = {name = "Member " .. i, identity = "member-" .. i, classID = 8, skills = own.skills}
        if i <= 12 then own.skills[i] = "Skill " .. i end
    end
    own.snapshot = {builds = {}, trees = {{5, 3, 2}, {2, 3, 5}}, ranks = {}, times = {}, source = "Direct"}
    for i = 1, 8 do own.displayGoals[i] = { id = i } end
    ui.Draw()
    Action(ui.CurrentModel().rows, "You · " .. own.name)
    list:SetVerticalScroll(165)
    details:SetVerticalScroll(75)
    assert(not ui.State("Characters").detailAnchor.key, "Reading a line without a result key")
    record.guildServiceHistory.guilds[scope].xp = 64
    ui.Refresh()
    details.scripts.OnMouseWheel(details, -1)
    local reading = details:GetVerticalScroll()
    Tick()
    assert(details:GetVerticalScroll() == reading, "A queued update must respect scrolling after the update was queued")
    assert(list:GetVerticalScroll() == 165 and Find(ui.CurrentModel().detail.rows, "64% · 64 / 100 XP"))
    assert(ui.CurrentModel().rows[1].meter == .64)
    record.guildServiceHistory.guilds[scope].xp = 50
    local member = table.remove(roster, 1)
    ui.Refresh()
    Tick()
    assert(list:GetVerticalScroll() == 133 and details:GetVerticalScroll() == reading,
        "Moving the roster must keep the same member in view without moving the details")
    table.remove(roster, 4)
    ui.Refresh()
    Tick()
    assert(list:GetVerticalScroll() == 133, "Losing the top member preserves the previous scroll depth")
    local function ScrollTo(pane, key)
        for i, row in ipairs(pane.rows) do
            if row.key == key then
                local position = pane.offsets[i] + 5
                assert(position <= pane.range)
                pane.frame:SetVerticalScroll(position)
                return position
            end
        end
        error("Missing scroll target " .. key)
    end
    UIParent:SetSize(1280, 370)
    ui.Draw()
    ScrollTo(window.list, "member-8")
    local talent = ScrollTo(window.details, "build:1:tree:2")
    own.snapshot.trees[1][2] = 4
    table.insert(own.skills, "New profession")
    ui.Refresh()
    Tick()
    assert(details:GetVerticalScroll() == talent + 32, "Keep the same talent tree in view as profile sections arrive")
    Action(ui.CurrentModel().rows, "Member 10")
    assert(details:GetVerticalScroll() == 0 and window.list.anchor.key == "member-8" and window.list.anchor.offset == 5,
        "Wrapped profession descriptions keep the same character in view")
    UIParent:SetSize(560, 350)
    ui.Draw()
    Action(ui.CurrentModel().rows, "You · " .. own.name)
    local priorQuest = ScrollTo(window.list, "goal:1")
    ScrollTo(window.list, "goal:2")
    table.remove(own.displayGoals, 1)
    ui.Refresh()
    Tick()
    assert(list:GetVerticalScroll() == priorQuest and ui.State("Characters").detailAnchor.key == "goal:2",
        "Compact details follow the quest ID even with duplicate labels")
    ui.Escape()
    assert(window.list.anchor.key == "member-8" and window.list.anchor.offset == 5, "Back restores the separate roster position")
    UIParent:SetSize(1280, 720)
    table.insert(roster, 1, member)
    while #roster > oldCount do table.remove(roster) end
    own.skills, own.xpText, own.snapshot, own.displayGoals = {}, oldXP, nil, {}
    ui.Draw()
    assert(list:GetVerticalScroll() == 0, "A shorter list clamps its scroll position")
end
-- Reconstruct a guildmate's scanned 22/0/2 Mage build from the wire payload.
do
    local spells = C_Spell
    C_Spell = {
        GetSpellName = function(id) return "Talent "..id end,
        GetSpellTexture = function(id) return id end,
        GetSpellDescription = function() return "Spell details" end,
    }
    C_Texture = {GetAtlasInfo = function(name) return name == "talent-background-mage" and {} end}
    GameTooltip = CreateFrame("Frame")
    function GameTooltip:SetOwner(owner) self.owner = owner end
    function GameTooltip:IsOwned(owner) return self.owner == owner end
    function GameTooltip:AddLine(line) self.lines[#self.lines+1] = line end
    GameTooltip.lines = {}
    local function Ranks(class, group, points)
        local trees = {}
        for t, tree in ipairs(addon.GuildTalentCatalog[class]) do
            trees[t] = {}
            for i, n in ipairs(tree) do
                trees[t][i] = {n.row,n.col,points[t] and points[t][i] or 0,n.max}
            end
        end
        local packed = addon.GuildWire.Ranks(class, trees)
        return addon.GuildWire.Parse("ranks", string.char(class,group)..packed)
    end
    local primary = Ranks(8,1,{{2,5,0,0,0,5,2,0,0,1,0,1,3,1,1,1},{},{0,0,2}})
    local secondary = Ranks(8,2,{{},{3},{}})
    local view = addon.GuildTalentView
    assert(not view.Read(8,1,secondary) and not view.Read(1,1,primary))
    assert(not view.Read(8,1,{class=8,group=1,trees={{}}}))
    local snapshot = {builds={},trees={{22,0,2}},ranks={},times={},source="Direct",active=1}
    own.snapshot = snapshot
    Action(ui.CurrentModel().rows, "You · "..own.name)
    assert(not Find(ui.CurrentModel().detail.rows, "Inspect talents"), "Totals cannot reveal individual ranks")
    local modal = Window("QuestLoomGuildFinder").modal
    Action(ui.CurrentModel().detail.rows, "Icy Veins builds")
    assert(modal.title:GetText():find("Level 60 PvE") and #modal.list.rows==3)
    Action(modal.list.rows, "Frost · AoE")
    local level = modal.talentBar.level
    assert(level:IsVisible() and level.slider:GetValue()==33 and level.hint:GetText():find("Next"))
    assert(modal.talentBar.labels[3]:GetText()=="Frost  24")
    level.slider:SetValue(9)
    assert(level.hint:GetText():find("First point") and modal.talentBar.labels[3]:GetText()=="Frost  0")
    level.plus.scripts.OnClick()
    assert(level.slider:GetValue()==10 and modal.talentBar.labels[3]:GetText()=="Frost  1")
    level.slider:SetValue(60)
    assert(not level.plus.enabled and modal.talentBar.labels[3]:GetText()=="Frost  33")
    assert(not level.hint:GetText():find("Next"))
    assert(not modal.talentGrid.nodes[1].model.meta:find("Shared"), "No inferred individual ranks")
    ui.Escape()
    snapshot.ranks[1] = primary
    ui.Draw()
    Action(ui.CurrentModel().detail.rows, "Inspect talents")
    local bar, grid = modal.talentBar, modal.talentGrid
    assert(not level:IsVisible())
    assert(modal:IsShown() and modal.title:GetText():find("Active at scan") and not modal.list.frame:IsShown())
    assert(grid:IsShown() and grid.focus == 0 and grid.art.atlas == "talent-background-mage")
    assert(bar.groups[1].enabled and not bar.groups[2].enabled)
    assert(bar.labels[1]:GetText()=="Arcane  22" and bar.labels[3]:GetText()=="Frost  2")
    for i=1,3 do assert(bar.labels[i]:IsShown() and not bar.trees[i]:IsShown()) end
    assert(bar.status:GetText():find("24 points") and bar.toggle.caption:GetText()=="List")
    local first, empty, child = grid.nodes[1], grid.nodes[3], grid.nodes[13]
    assert(first.count:GetText()=="2" and not first.scripts.OnClick and first.icon.image == 6057)
    assert(empty.icon.dim and not empty.badge:IsShown() and not first.icon.dim)
    assert(grid.nodes[12].count:GetText()=="1" and grid.nodes[12].model.max==2)
    assert(grid.nodes[6].x == child.x and child.y > grid.nodes[6].y)
    assert(grid.edges[1][1].start[3] == child.x and grid.edges[1][1].finish[4] > -child.y)
    child.scripts.OnEnter(child)
    assert(GameTooltip:GetText()=="Talent 18462" and table.concat(GameTooltip.lines," "):find("Requires Talent 11213"))
    assert(GameTooltip.lines[1]:find("Rank 3/3") and GameTooltip.lines[2]=="Spell details")
    child.scripts.OnLeave(child)
    assert(not GameTooltip:IsShown())
    local frameCount = #frames
    ui.Draw()
    assert(#frames==frameCount, "Live refresh reuses the grid")
    bar.guides.scripts.OnClick()
    assert(not grid:IsShown() and not bar.labels[1]:IsShown() and not bar.toggle:IsShown())
    assert(modal.list.rows[1].meta=="Arcane 32 · Fire 16 · Frost 3" and bar.guides.caption:GetText()=="Back")
    bar.guides.scripts.OnClick()
    assert(grid:IsShown() and bar.status:GetText():find("24 points"))
    bar.guides.scripts.OnClick()
    Action(modal.list.rows, "Arcane · Fire")
    assert(level.slider:GetValue()==33 and grid.nodes[1].model.meta=="Level 33 target 0/2 · Shared 2/2")
    level.minus.scripts.OnClick()
    ui.Draw()
    assert(level.slider:GetValue()==32 and bar.labels[1]:GetText()=="Arcane  23")
    level.slider:SetValue(60)
    assert(modal.title:GetText():find("Level 60 PvE") and not modal.title:GetText():find("Active at scan"))
    assert(grid.nodes[1].model.meta=="Level 60 target 0/2 · Shared 2/2")
    assert(bar.labels[1]:GetText()=="Arcane  32" and bar.labels[2]:GetText()=="Fire  16")
    assert(not bar.groups[1].accent:IsShown() and bar.guides.accent:IsShown())
    level.slider:SetValue(33)
    bar.toggle.scripts.OnClick()
    assert(modal.list.rows[1].right=="Shared 2 · Target 0")
    assert(bar.trees[1]:IsShown() and bar.trees[1].accent:IsShown() and not bar.labels[1]:IsShown())
    level.slider:SetValue(42)
    local firePick = view.AtLevel(view.Guides(8)[1],42).pick
    assert(bar.trees[2].accent:IsShown() and modal.list.rows[firePick.index].selected)
    assert(modal.list.rows[firePick.index].meta:find("Level 42 pick"))
    bar.groups[1].scripts.OnClick()
    assert(not level:IsVisible() and not grid:IsShown() and modal.list.rows[1].right=="2/2")
    bar.trees[2].scripts.OnClick()
    assert(modal.list.rows[1].right=="0/5")
    bar.toggle.scripts.OnClick()
    assert(grid:IsShown() and not modal.list.frame:IsShown())
    snapshot.ranks[2] = secondary
    ui.Draw()
    assert(bar.groups[2].enabled)
    bar.groups[2].scripts.OnClick()
    assert(bar.labels[2]:GetText()=="Fire  3" and not modal.title:GetText():find("Active at scan"))
    UIParent:SetSize(560,350)
    ui.Draw()
    assert(grid.focus==2 and grid.nodes[1].tree==2 and grid.nodes[1].count:GetText()=="3")
    assert(not grid.art:IsShown() and not grid.nodes[#secondary.trees[2]+1]:IsShown())
    bar.trees[3].scripts.OnClick()
    assert(grid.focus==3 and grid.nodes[1].tree==3)
    bar.guides.scripts.OnClick()
    Action(modal.list.rows, "Fire · Arcane")
    assert(grid.focus==2 and grid.nodes[1].model.meta=="Level 33 target 5/5 · Shared 3/5")
    level.slider:SetValue(42)
    assert(grid.focus==1 and grid.nodes[view.AtLevel(view.Guides(8)[2],42).pick.index].model.selected)
    snapshot.ranks[2] = nil
    ui.Draw()
    assert(not modal:IsShown(), "Withdrawn ranks close inspection")
    Action(ui.CurrentModel().detail.rows, "Inspect talents")
    assert(grid.focus==1 and bar.trees[1]:IsShown() and not bar.labels[1]:IsShown())
    bar.trees[3].scripts.OnClick()
    assert(grid.focus==3 and grid.nodes[3].count:GetText()=="2")
    ui.Escape()
    assert(not modal:IsShown() and ui.CurrentModel().detail)
    ui.Popup("Ordinary popup", {{title="An ordinary list"}})
    assert(not grid:IsShown() and not bar:IsShown() and modal.list.frame:IsShown())
    ui.Escape()
    C_Texture, C_Spell, GameTooltip = nil, nil, nil
    local expected = { [1]=3,[2]=3,[3]=3,[4]=2,[5]=3,[7]=3,[8]=3,[9]=2,[11]=1 }
    for class, trees in pairs(addon.GuildTalentCatalog) do
        local guides = view.Guides(class)
        assert(#guides==expected[class], "Missing or invalid guide for class "..class)
        for _, guide in ipairs(guides) do
            assert(guide.class==class and guide.totals[1]+guide.totals[2]+guide.totals[3]==51)
            local prior = view.AtLevel(guide,1)
            assert(not prior.pick and prior.upcoming)
            for lvl=10,60 do
                local preview = view.AtLevel(guide,lvl)
                local pick = preview.pick
                assert(pick==prior.upcoming and preview.totals[1]+preview.totals[2]+preview.totals[3]==lvl-9)
                for t, ranks in ipairs(preview.ranks) do
                    for index, rank in ipairs(ranks) do
                        local delta = t==pick.tree and index==pick.index and 1 or 0
                        assert(rank==prior.ranks[t][index]+delta and rank<=guide.ranks[t][index])
                    end
                end
                prior = preview
            end
            assert(prior.key==guide.key and not prior.upcoming)
            local decoded = addon.GuildWire.Parse("ranks", string.char(class,1)..guide.key)
            assert(view.Read(class,1,decoded).key==guide.key)
        end
        local build = view.Read(class,1,Ranks(class,1,{}))
        view.Draw(modal,build,1,860,420,Noop,Noop)
        local nodes, edges = 0, 0
        for t, tree in ipairs(trees) do
            for _, node in ipairs(tree) do
                nodes = nodes+1
                if node.parent>0 then edges = edges+1 end
                local b = grid.nodes[nodes]
                assert(b.tree==t and b.model.spell==node.spell and b.model.title=="Talent name unavailable")
                assert(b.x>b.w/2 and b.x<860-b.w/2 and b.y>b.h/2 and b.y<420-b.h/2)
            end
        end
        for i, edge in ipairs(grid.edges) do assert(edge[1]:IsShown()==(i<=edges)) end
        for i, node in ipairs(grid.nodes) do assert(node:IsShown()==(i<=nodes)) end
        assert(not grid.art:IsShown())
    end
    UIParent:SetSize(1280,720)
    C_Spell, own.snapshot = spells, nil
end
addon.GuildFinderView.ShowAlts()
assert(ui.Current() == "Characters" and ui.State("Characters").mine)
local alt = assert(Find(ui.CurrentModel().rows, record.name))
assert(alt.meta:find("0 free bag slots", 1, true) and alt.right == "50% XP")
alt.action()
ui.Draw()
assert(Find(ui.CurrentModel().detail.rows, "On hand · 1|Tcoin|t"))
assert(Find(ui.CurrentModel().detail.rows, "Account total · 1|Tcoin|t"))
assert(Find(ui.CurrentModel().detail.rows, "Guild bank · Fixture Guild · 3|Tcoin|t"))
assert(Find(ui.CurrentModel().detail.rows, "Hearthstone · The Sepulcher"))
assert(Find(ui.CurrentModel().detail.rows, "Guild opportunities").meta == "Guildmate leveling in the last seen zone")
do
    local window = Window("QuestLoomGuildFinder")
    local function CheckXP(row)
        assert(row.meter:IsShown() and row.track:IsShown())
        local barLeft = row.w + row.meter.anchor[2] - row.meter.w
        local labelLeft = row.w + row.right.anchor[2] - row.right.w
        for _, text in ipairs({row.primary, row.secondary}) do
            assert(text.anchor[2] + text.w + 8 <= math.min(barLeft, labelLeft),
                "Character text must stop before the XP column")
        end
    end
    for _, width in ipairs({872, 1280}) do
        UIParent:SetSize(width, 720)
        ui.Draw()
        CheckXP(window.list.pool[1])
        CheckXP(window.details.pool[4])
    end
    UIParent:SetSize(560, 350)
    ui.Draw()
    CheckXP(window.list.pool[3])
    UIParent:SetSize(1280, 720)
    ui.Draw()
end
do
    local history = addon.CharacterProgress
    local oldLevel, oldXP, oldMax, savedTime = UnitLevel, UnitXP, UnitXPMax, time
    local level, xp = 33, 93
    UnitLevel = function() return level end
    UnitXP = function() return xp end
    UnitXPMax = function() return 100 end
    history.ObserveXP()
    history.Record(record,"gold",25000,time)
    history.Record(record,197,79,time)
    ui.Draw()
    local first = Find(ui.CurrentModel().detail.rows,"Gold · 2g 50s 0c")
    assert(first.meta:find("First observation") and not first.trend)
    time, xp = time+5, 3
    history.ObserveXP()
    assert(#record.progressHistory.xp == 1, "Do not graph a level rollover as lost XP")
    level = 34
    history.ObserveXP()
    history.Record(record,197,80,time)
    history.Record(record,"gold",5000,time)
    history.Record(record,"gold",4500,time)
    time = time+30
    history.Record(record,"gold",14000,time)
    history.Record(record,"gold",14000,time+2)
    ui.Draw()
    local rows = ui.CurrentModel().detail.rows
    assert(Find(rows,"Experience · Lv 34 · 3 / 100 XP").trend.points[2].value == 34.03)
    assert(Find(rows,"Tailoring · 80").trend.points[1].value == 79)
    local gold = Find(rows,"Gold · 1g 40s 0c")
    assert(#gold.trend.points == 3 and gold.trend.points[2].value == 4500)
    local list = Window("QuestLoomGuildFinder").details
    list.frame:SetVerticalScroll(list.range)
    local painted
    for _, frame in ipairs(list.pool) do
        if frame.drawn == gold then painted = frame.graph end
    end
    assert(painted and painted:IsVisible() and #painted.lines == 2)
    assert(painted.high.text == "2.50g" and painted.low.text == "45.00s")
    list.frame:SetVerticalScroll(0)
    assert(not painted:IsVisible(), "Clear a chart when recycling its row")
    local synthetic = {}
    for i=1,500 do history.Record(synthetic,"gold",i,i) end
    local series = synthetic.progressHistory.gold
    assert(#series <= 120 and series[1].value == 1 and series[#series].value == 500)
    for i=2,#series do assert(series[i].at > series[i-1].at) end
    UnitLevel, UnitXP, UnitXPMax, time = oldLevel, oldXP, oldMax, savedTime
    record.progressHistory = nil
    ui.Draw()
    assert(not Find(ui.CurrentModel().detail.rows,gold.title))
end
ui.Open("Crafting")
do
    local previous, info = _G.AuctionDB, C_Item.GetItemInfo
    _G.AuctionDB = nil
    Action(ui.CurrentModel().controls, "What I can sell")
    assert(Find(ui.CurrentModel().rows, "Auction prices unavailable"))
    local recipes = record.professions[197].recipes
    local house, refreshed = "Horde"
    local prices = { [2589] = 50, [2996] = 70, [3000] = 100, [3001] = 100, [3002] = 50, [3003] = 0 }
    local reads = {}
    _G.AuctionDB = {
        PlayerHouse = function() return house end,
        LastPrice = function(_, id, faction)
            assert(faction == house)
            reads[id] = (reads[id] or 0) + 1
            if prices[id] then return { time - (id == 2589 and 180 or 60), prices[id] } end
        end,
        Listen = function(_, event, callback) assert(event == "SCAN_DATA") refreshed = callback end,
    }
    C_Item.GetItemInfo = function(id)
        if id == 3001 then return "Bound", nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 1 end
        return info(id)
    end
    local function AddProduct(id, name)
        recipes[id] = { learned = true, name = name, crafting = { outputID = id, yieldMin = 2, yieldMax = 3,
            materials = { { items = { 2996, 2589 }, quantity = 1 } } } }
    end
    AddProduct(3000, "Pair")
    AddProduct(3001, "Bound")
    AddProduct(3002, "Unknown cost")
    AddProduct(3003, "No buyout")
    recipes[3002].crafting.materials[1].items = { 999 }
    recipes[3004] = { learned = false, name = "Unlearned", crafting = recipe.crafting }
    local savedMaps, locations, pinned = addon.MinimapServices, addon.QuestieLocations
    addon.MinimapServices = { RecipeWaypoint = function() return pinned end, SetRecipeWaypoint = function(source) pinned = source end }
    addon.QuestieLocations = { RecipeSources = function(spell, skill)
        assert(spell == 3004 and skill == 197)
        return { { id = 4000, name = "Pattern", sources = {
            { label = "Quest · Sew it", point = { mapID = 1421, x = .5, y = .42 } },
        } } }
    end }
    prices[4000] = 500
    ui.Draw()
    local rows = ui.CurrentModel().rows
    assert(#rows == 6 and rows[1].heading and rows[2].title == "Pair" and rows[2].right:find("+140", 1, true))
    assert(rows[2].meta:find("3 min ago") and reads[2589] == 1 and reads[2996] == 1)
    assert(rows[3].title == recipe.name and rows[3].right:find("-33", 1, true))
    assert(rows[5].right == "No estimate" and rows[6].meta:find("No recent reagent buyout"))
    assert(rows[4].meta:find("Unlearned") and rows[4].right == rows[3].right and not reads[4000])
    Action(rows, "Unlearned")
    local sourceRows = ui.CurrentModel().detail.rows
    assert(Find(sourceRows, "Pattern").right == "500" and Find(sourceRows, "Pattern").meta:find("AH buyout"))
    assert(Find(sourceRows, "Waypoint").meta:find("Silverpine Forest"))
    Action(sourceRows, "Waypoint")
    assert(pinned.spell == 3004 and pinned.y == .42)
    Action(ui.CurrentModel().controls, "Clear waypoint")
    assert(not pinned)
    Action(ui.CurrentModel().controls, "Learned only")
    assert(#ui.CurrentModel().rows == 5 and not ui.CurrentModel().detail)
    Action(ui.CurrentModel().controls, "Learned only")
    addon.MinimapServices, addon.QuestieLocations = savedMaps, locations
    Action(ui.CurrentModel().rows, "Pair")
    local detail = ui.CurrentModel().detail.rows
    assert(Find(detail, "Sale value").right == "200" and Find(detail, "Auction cut (5%)").right == "-10")
    assert(Find(detail, "All materials").right == "-50" and Find(detail, "Estimated profit per craft").right:find("+140", 1, true))
    Action(detail, "Include bank")
    Action(ui.CurrentModel().controls, "Craftable only")
    assert(#ui.CurrentModel().rows == 4 and Find(ui.CurrentModel().rows, recipe.name).right:find("-33", 1, true))
    house = "Neutral"
    refreshed()
    Tick()
    assert(Find(ui.CurrentModel().detail.rows, "Auction cut (15%)").right == "-30")
    assert(ui.CurrentModel().rows[2].right:find("+120", 1, true))
    Action(ui.CurrentModel().controls, "Clear filters")
    assert(ui.CurrentModel().title == "What I can sell" and #ui.CurrentModel().rows == 6)
    local evaluate = addon.GuildCrafting.SaleEstimate
    local market = addon.GuildCrafting.SaleContext()
    local pair = recipes[3000].crafting
    market.now = time + 7 * 86400
    assert(not evaluate(pair, market).profit)
    pair.materials[1].currency = 10
    assert(not evaluate(pair, addon.GuildCrafting.SaleContext()).profit)
    for id = 3000, 3004 do recipes[id] = nil end
    _G.AuctionDB, C_Item.GetItemInfo = previous, info
    Action(ui.CurrentModel().controls, "What I can make")
end
do
    local instant, trades = C_Item.GetItemInfoInstant, _G.C_TradeSkillUI
    offline.recipes = {[3753]=165, [3766]=165, [2963]=197}
    _G.C_TradeSkillUI = {GetRecipeItemLink=function(id) if id ~= 2963 then return "item:6682" end end}
    C_Item.GetItemInfoInstant = function(id)
        if id == 6682 then return id, "Armor", "Leather" end
        return id, "Trade Goods", "Cloth"
    end
    Action(ui.CurrentModel().controls, "Find a crafter")
    local rows = ui.CurrentModel().rows
    assert(rows[1].heading and rows[1].title == "–  Armor · Leather" and rows[1].right == "2 recipes")
    assert(rows[2].indent == 24 and rows[2].key == 3753 and rows[3].key == 3766)
    assert(rows[4].heading and rows[5].key == 2963)
    Action(rows, rows[2].title)
    Action(ui.CurrentModel().rows, rows[1].title)
    assert(not ui.CurrentModel().detail and #ui.CurrentModel().rows == 3)
    addon.GuildServiceView.InsertLink("3753")
    assert(ui.CurrentModel().rows[2].key == 3753)
    addon.GuildServiceView.InsertLink("")
    assert(#ui.CurrentModel().rows == 3)
    Action(ui.CurrentModel().controls,"What I can make")
    offline.recipes, C_Item.GetItemInfoInstant, _G.C_TradeSkillUI = nil, instant, trades
end
do
    local knowledge = addon.ProfessionKnowledge
    local list = knowledge.List
    knowledge.List = function()
        local skills = list()
        skills[2] = { id = 129, name = "First Aid", skill = { recipes = {
            [100] = { name = "Anti-Venom", learned = true },
            [101] = { name = "Linen Bandage", learned = true, crafting = {
                materials = { { items = { 2589 }, quantity = 1 } },
            } },
            [102] = { name = "Unlearned", learned = false },
        } } }
        return skills
    end
    ui.Draw()
    local rows = ui.CurrentModel().rows
    assert(#rows == 5 and rows[1].heading and rows[1].title:find("First Aid · 80/150"))
    assert(rows[1].right == "1 of 2 craftable" and rows[4].title:find("Tailoring"))
    assert(rows[2].title == "Linen Bandage" and rows[2].right:find("1 craftable"))
    assert(rows[2].link and not rows[2].meta and not rows[2].icon)
    assert(rows[3].hint == "Scan needed" and not rows[5].right and rows[5].hint == "Missing reagents")
    local pool = Window("QuestLoomGuildFinder").list.pool
    assert(pool[2].primary.anchor[2] > pool[1].primary.anchor[2] and pool[2].h < pool[1].h)
    Action(rows, rows[2].title)
    Action(ui.CurrentModel().rows, rows[1].title)
    assert(#ui.CurrentModel().rows == 3 and not ui.CurrentModel().detail)
    assert(pool[2].primary.anchor[2] == pool[1].primary.anchor[2], "Reused headings must lose recipe indentation")
    addon.GuildServiceView.InsertLink("bandage")
    assert(#ui.CurrentModel().rows == 2 and ui.CurrentModel().rows[2].key == 101)
    addon.GuildServiceView.InsertLink("")
    assert(#ui.CurrentModel().rows == 3)
    Action(ui.CurrentModel().controls, "Craftable only")
    assert(#ui.CurrentModel().rows == 2 and ui.CurrentModel().rows[2].key == 101)
    knowledge.List = list
    Action(ui.CurrentModel().controls, "Clear filters")
end
Action(ui.CurrentModel().rows, recipe.name)
assert(Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "1 missing")
do
    local toggle = Window("QuestLoomGuildFinder").details.pool[3]
    assert(toggle.check:IsVisible() and toggle.check.enabled, "Bank checkbox should work away from the bank")
    assert(toggle.drawn.title == "Include bank" and toggle.drawn.meta:find("Last bank scan"))
    toggle.check.scripts.OnClick(toggle.check)
    assert(toggle.drawn.checked and Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "0 missing")
    toggle.scripts.OnClick(toggle)
    assert(not toggle.drawn.checked and Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "1 missing")
    local snapshot = record.bank
    record.bank = nil
    ui.Draw()
    assert(toggle.check.enabled and toggle.drawn.meta:find("Open your personal bank"))
    toggle.check.scripts.OnClick(toggle.check)
    assert(toggle.drawn.checked and Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "1 missing")
    bankOpen, record.bank = true, snapshot
    ui.Draw()
    assert(toggle.drawn.checked and toggle.drawn.meta:find("Live bank"))
end
assert(Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "0 missing")
assert(ui.CurrentModel().rows[1].right == "1 of 1 craftable" and ui.CurrentModel().rows[2].right:find("3 craftable"))
local searchInput, quantityInput
for _, frame in ipairs(frames) do
    if frame.kind == "EditBox" and frame:IsVisible() then
        if frame.template == "SearchBoxTemplate" then searchInput = frame end
        if frame.w == 37 then quantityInput = frame end
    end
end
assert(searchInput and quantityInput)
searchInput:SetFocus()
searchInput.scripts.OnTabPressed(searchInput)
assert(quantityInput:HasFocus() and not searchInput:HasFocus())
quantityInput:SetText("2")
quantityInput.scripts.OnEnterPressed(quantityInput)
bankOpen = false
ui.Refresh()
Tick()
assert(Find(ui.CurrentModel().detail.rows, "Include bank").meta:find("Last bank scan"))
assert(Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "0 missing")
Action(ui.CurrentModel().detail.rows, "Include bank")
assert(Find(ui.CurrentModel().detail.rows, "Linen Cloth").right == "3 missing" and ui.State("Crafting").count == 2)
local stockPlan = addon.GuildCrafting.Plan(recipe.crafting, 2, addon.GuildCrafting.Sources(record, false))
local delta = addon.GuildCrafting.ShoppingDelta(saved, 2963, stockPlan.deficits)
addon.GuildCrafting.AcceptDelta(saved, delta)
addon.GuildCrafting.AcceptDelta(saved, delta)
assert(#addon.GuildCrafting.ShoppingDelta(saved, 2963, stockPlan.deficits) == 0)
assert(saved.shopping["recipe:2963:2589"].quantity == 3)

-- Forever returns a class specialization named Mage. Its talent headings
-- belong to three separate trait groups, whose currency order can differ.
_G.C_SpecializationInfo = { GetSpecializationInfo = function() return 1482, "Mage", nil, nil, nil, nil, 0 end }
local active, staged = 12, false
local headers = { { groupID = 42, displayName = "Arcane" }, { groupID = 8, displayName = "Fire" },
    { groupID = 27, displayName = "Frost" } }
local points = { [42] = 22, [8] = 0, [27] = 2 }
_G.C_ClassTalents = { GetActiveConfigID = function() return active end }
_G.C_Traits = {
    GetConfigInfo = function(config) assert(config == active) return { treeIDs = { 501 } } end,
    GetGroupDisplayInfoByTreeID = function(tree) assert(tree == 501) return headers end,
    ConfigHasStagedChanges = function(config) assert(config == active) return staged end,
    GetGroupCurrencyInfo = function(config, ids)
        assert(config == active and table.concat(ids, ",") == "42,8,27")
        local result = {}
        for _, id in ipairs({ 8, 27, 42 }) do
            result[#result + 1] = { traitNodeGroupID = id, currencyInfos = { { spent = points[id] } } }
        end
        return result
    end,
}
assert(addon.GuildPresentation.Build(8, 1) == "Arcane")
local specs, traits = _G.C_SpecializationInfo, _G.C_Traits
local tab = 1
specs.GetActiveSpecGroup = function() return tab end
specs.GetCombatConfigIDForSpecGroup = function(group) return group + 11 end
_G.C_ClassTalents.GetActiveConfigID = function() return 999 end
local function ProposedTalents() return table.concat(addon.GuildServices.Talents(), ",") end
assert(ProposedTalents() == "22,0,2")
local currencies = traits.GetGroupCurrencyInfo
traits.GetGroupCurrencyInfo = function()
    return {
        { traitNodeGroupID = 42, currencyInfos = { { spent = 0 } } },
        { traitNodeGroupID = 8, currencyInfos = { { spent = 0 } } },
        { traitNodeGroupID = 27, currencyInfos = { { spent = 0 } } },
    }
end
traits.GetTreeNodes = function(tree) assert(tree == 501) return { 101, 102, 103, 104 } end
local nodes = {
    [101] = { groupIDs = { 900, 42 }, ranksPurchased = 4 },
    [102] = { groupIDs = { 42 }, ranksPurchased = 1 },
    [103] = { groupIDs = { 8 }, ranksPurchased = 0, activeRank = 1 },
    [104] = { groupIDs = { 27 }, ranksPurchased = 2 },
}
traits.GetNodeInfo = function(config, id) assert(config == active) return nodes[id] end
ui.Draw()
assert(ProposedTalents() == "5,0,2", "Use purchased ranks when all currency totals are zero")
traits.GetGroupCurrencyInfo = nil
assert(table.concat(addon.GuildServices.Talents(), ",") == "5,0,2")
nodes[101].groupIDs = { 42, 8 }
assert(table.concat(addon.GuildServices.Talents(), ",") == "63,63,63", "Never double-count ambiguous ranks")
traits.GetTreeNodes, traits.GetNodeInfo, traits.GetGroupCurrencyInfo = nil, nil, currencies
ui.Draw()
assert(ProposedTalents() == "22,0,2")
staged = true
assert(ProposedTalents() == "63,63,63", "Unapplied changes stay out of the public draft")
staged, active, tab, points[42], points[8] = false, 13, 2, 1, 21
ui.Draw()
assert(ProposedTalents() == "1,21,2")
points[8] = nil
assert(ProposedTalents() == "1,63,2", "Missing group data must not become zero")
specs.GetActiveSpecGroup = nil
_G.C_ClassTalents.GetActiveConfigID = function() return active end
active = nil
assert(ProposedTalents() == "63,63,63")
active, headers[1].displayName, points[8] = 12, "Arcanes", 21
assert(ProposedTalents() == "1,21,2")
assert(addon.GuildPresentation.Build(8, 1) == "Arcanes" and addon.GuildPresentation.Build(1, 1) == "Arms")
ui.Open("Reputation")
Action(ui.CurrentModel().rows, "Argent Dawn")
Action(ui.CurrentModel().detail.rows, "Track this faction")
assert(saved.reputationTargets[529])

for _, page in ipairs({ "Overview", "Characters", "Quests", "Loot", "Crafting", "Materials", "Reputation",
    "Sharing" }) do ui.Open(page) assert(#ui.CurrentModel().rows > 0 and ui.Current() == page) end
offline.times = {active=time-100,materials=time-200}
offline.goals = {{id=451, stage="o"}}
offline.coverage = {facts={[7]=true}}
offline.blocks.F = {quests={451}}
assert(addon.GuildQuestsView.Evidence(7,roster[1])=="Completed at scan")
local quests = ui.State("Quests")
quests.grey, quests.mode = true, "Shared"
addon.GuildQuestsView.Show(451)
assert(Find(ui.CurrentModel().detail.rows, roster[1].name).meta:find("at scan"))
do
    local chart = Window("QuestLoomGuildFinder").alignment
    assert(chart.empty:IsShown() and not chart.plot:IsShown())
    addon.GuildQuestHistory.Observe({ [451]={}, [452]={} })
    local peer = roster[3]
    peer.displayGoals, peer.level = {{id=451},{id=452},{id=451}}, 33
    roster[4] = {key="far", name="Far", level=39, live=true, displayGoals={{id=999}}}
    roster[5] = {key="near", name="Near", level=36, live=true, displayGoals={{id=451},{id=453}}}
    local old = _G.GetPlayerInfoByGUID
    _G.GetPlayerInfoByGUID = function() return "Hunter", "HUNTER", "Orc", "Orc", 2 end
    ui.Draw()
    local plot = ui.CurrentModel().alignment
    assert(plot.focus.current and #plot.points == 4 and chart.plot:IsShown())
    assert(chart.yAxis:GetText() == "Quest overlap" and chart.yAxis:IsVisible())
    assert(chart.yAxis.rotation == math.pi / 2 and chart.yAxis.anchor[1] == "CENTER")
    assert(chart.yAxis.anchor[4] < chart.grid[2].y.anchor[4] and chart.yAxis.anchor[5] == 0)
    local heading = chart.title:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    assert(heading == "-  Quest overlap  · 4 compared", "The comparison count must not show raw color codes")
    assert(plot.points[1].x == 1 and plot.points[1].y == 1 and plot.points[1].count == 2)
    assert(plot.points[2].source:find("Last scan") and plot.points[2].y == .5)
    assert(plot.points[3].x == .5 and plot.points[3].y == 1/3)
    assert(plot.points[4].x == 0 and plot.points[4].y == 0)
    local first = chart.pins[1]
    assert(first.icon.image:find("Orc_Male") and first.anchor[4] == chart.plot:GetWidth() and first.anchor[5] == chart.plot:GetHeight())
    first.scripts.OnClick(first)
    assert(chart.model.focus.name == peer.name and chart.model.points[1].current)
    chart.picker.scripts.OnClick(chart.picker)
    local modal = Window("QuestLoomGuildFinder").modal
    assert(modal:IsShown())
    ui.Escape()
    roster[5].level, roster[5].displayGoals = 39, {{id=998}}
    ui.Draw()
    assert(chart.pins[3].count.text == "2" and not chart.pins[4]:IsShown())
    chart.pins[3].scripts.OnClick(chart.pins[3])
    assert(modal:IsShown())
    ui.Escape()
    chart.toggle.scripts.OnClick(chart.toggle)
    assert(not chart.plot:IsShown() and not first:IsShown())
    chart.toggle.scripts.OnClick(chart.toggle)
    assert(chart.plot:IsShown())
    peer.displayGoals, peer.level, roster[4], roster[5] = nil, 34, nil, nil
    _G.GetPlayerInfoByGUID = old
    addon.GuildQuestHistory.Observe({})
    ui.Draw()
    assert(chart.model.focus.current and not chart.plot:IsShown() and not quests.compare)
end
do
    roster[1].partyAccount, roster[1].tag = "account:one", "Fixture_One"
    roster[3].partyAccount = "account:one"
    roster[4] = {key="alt",name="My fixture alt",alt=true}
    roster[5] = {key="unknown",name="Ambiguous fixture",ambiguous=true,partyAccount="account:one"}
    ui.Draw()
    local rows = ui.CurrentModel().detail.rows
    assert(Find(rows, "My characters").right == "1" and Find(rows, "Other characters").right == "2")
    local header = Find(rows, "Fixture_One")
    assert(header.right == "2" and header.heading)
    for i, row in ipairs(rows) do
        if row == header then
            assert(rows[i+1].title == roster[1].name and rows[i+2].title == roster[3].name)
            assert(rows[i+1].indent > header.indent and rows[i+2].indent == rows[i+1].indent)
        end
    end
    roster[1].partyAccount, roster[1].tag, roster[3].partyAccount, roster[4], roster[5] = nil, nil, nil, nil, nil
    ui.Draw()
end
Action(ui.CurrentModel().detail.rows,"Pin quest")
assert(saved.questPins[451])
quests.selected, quests.mode = nil,"Pinned"
ui.Draw()
assert(Find(ui.CurrentModel().rows,"A Recipe For Death"))
local materials = ui.State("Materials")
materials.mine = true
ui.Open("Materials")
for i=1,3 do
    materials.item,materials.quantity = addon.GuildManifest.latest.materials[i],127+i
    ui.Draw()
    Action(ui.CurrentModel().detail.rows,"Save request")
end
assert(#saved.materialRequests==3 and saved.requestsAt==time)
offline.blocks.E = {priority=3,requests={{id=1,quantity=127}}}
local request = addon.GuildCrafting.MaterialRequests(roster)[1]
assert(request.quantity==127 and not request.capped and request.at==time-200)
-- Exercise the real saved-scan adapter with the window closed. No guild traffic is required.
Load({"GuildCache","GuildCapture","GuildTransport","GuildConsent","GuildExchange","GuildRelay",
    "GuildCompare","GuildPermissions","GuildOutfit"})
local X=addon.GuildExchange
local account={}
addon.CharacterStorage.Account=function() return account end
local clubID
addon.GuildRoster={ClubID=function() return clubID end}
addon.GuildFinder.PrivateQuestGoals=function() return {{id=451,stage="o"}} end
local me={name=record.name,identity=player,level=33,current=true,classID=8}
local scan=record.professions[197]
scan.scannedAt=time-100
scan.recipePageScan={at=time-100,learned={[2963]=true,[2964]=false}}
X.Init(Noop)
specs.GetActiveSpecGroup=function() return tab end
tab,points[42],points[8]=1,22,0
local attempts = 0
addon.GuildFinder.RosterStatus = function() return "Roster check "..attempts,"Local check","Player ID" end
addon.GuildFinder.RetryRoster = function() attempts = attempts+1 end
local oldRoster = addon.GuildFinder.GuildRoster
addon.GuildFinder.GuildRoster = function() return scope,{me} end
_G.GetRealmName = nil
X.Roster(scope,{me},true)
assert(not X.Current())
ui.Open("Sharing")
Action(ui.CurrentModel().controls,"Character data")
local pending = "Character sharing is waiting for roster verification"
assert(Find(ui.CurrentModel().rows,pending).meta:find("realm"))
assert(not Find(ui.CurrentModel().controls,"Audience preview"))
Action(ui.CurrentModel().rows,pending)
assert(Find(ui.CurrentModel().rows,"Roster check 1"))
local report = ui.CurrentModel().rows[2]
assert(report.button=="Copy report")
report.action()
local reportText = Window("QuestLoomGuildFinder").modal.input:GetText()
assert(reportText:find("realm") and not reportText:find(player,1,true))
ui.Escape()
Action(ui.CurrentModel().controls,"Character data")
-- The club becomes available while both realm names remain unavailable.
clubID=777
addon.CharacterProgress.Record(record,"gold",32500,time)
X.Tick()
addon.GuildFinder.GuildRoster = oldRoster
local engine=assert(X.Current())
assert(not engine.scanError and next(engine.inventory))
for _,offer in pairs(engine.inventory) do
    assert(offer.subject==player and offer.origin==player and offer.audience=="D")
end
local observed=assert(X.Snapshot(me))
assert(observed.progress.gold[1].value == 32500)
addon.CharacterProgress.Record(record,"gold",30000,time)
X.Tick()
assert(X.Snapshot(me).progress.gold[1].value == 32500)
engine.nextProgress = GetTime()
X.Tick()
assert(X.Snapshot(me).progress.gold[1].value == 30000)
assert(observed.trees[1] and table.concat(observed.trees[1],",")=="22,0,2")
assert(observed.recipes[2963]==197 and not observed.recipes[2964] and observed.recipeTimes[2963]==time-100)
assert(observed.goals[1].id==451 and observed.blocks.E.requests[3].quantity==130)
assert(observed.builds[1].gear[1]==63 and observed.builds[1].gear[2]==0 and not observed.builds[2])
tab,active,points[42],points[8],time=2,13,1,21,time+10
X.Mark("gear")
X.Scan()
observed=X.Snapshot(me)
assert(observed.active==2 and observed.builds[1].observedAt==time-10 and observed.builds[2].observedAt==time)
assert(observed.trees[1][1]==22 and observed.trees[2][2]==21)
local copy={guildScan={dictionary=addon.GuildWire.dictionary,combo=record.guildScan.combo,
    sections={gear=record.guildScan.sections.gear,recipes={[1]={at="broken"}},exact=false}}}
local clean=addon.GuildCapture.Saved(copy,time)
assert(clean.builds[1].at==time-10 and clean.builds[2].at==time and not clean.sections.exact and not next(clean.sections.recipes))
ui.Open("Sharing")
assert(Find(ui.CurrentModel().rows,"Both equipment scores").button=="Retained")
assert(Find(ui.CurrentModel().rows,"Character progress").button=="Retained")
do
    local window = Window("QuestLoomGuildFinder")
    local C, W = addon.GuildConsent, addon.GuildWire
    local function Row(title) return assert(Find(ui.CurrentModel().rows,title),title) end
    assert(window.title:GetText()=="Guild Info" and not window.navigation.Settings and not rawget(window,"status"))
    assert(not Find(ui.CurrentModel().controls,"Apply changes") and not Find(ui.CurrentModel().controls,"Undo"))
    local function Cycle(title,expected)
        Action(ui.CurrentModel().rows,title)
        assert(not window.modal:IsShown() and Row(title).button==expected,title)
    end
    local all,recipes,checks = "All categories","Learned recipes","Answer live item checks"
    assert(Row(all).button=="Retained" and Row("Consumables and skill-up materials").button=="Retained")
    Cycle("Consumables and skill-up materials","Private")
    assert(Row(all).button=="Mixed")
    Cycle("Consumables and skill-up materials","Session only")
    Cycle("Consumables and skill-up materials","Retained")
    assert(Row(all).button=="Retained" and Row(checks).button=="Session only")
    assert(Row("Exact equipped items").button=="Retained" and Row("Dressing Room set").button=="Import set")
    Cycle(all,"Private")
    assert(not next(engine.inventory))
    -- Exercise the actual recycled row button, including repaint after a click.
    for _,line in ipairs(window.list.pool) do
        if line.drawn and line.drawn.title==all then
            assert(line.action:IsShown() and line.action.enabled)
            line.action.scripts.OnClick(line.action)
            break
        end
    end
    assert(Row(all).button=="Session only" and Row(checks).button=="Session only")
    assert(Row(recipes).button=="Session only" and not saved.grants[player].recipes.retain)
    assert(Row("Dressing Room set").button=="Import set")
    Cycle(all,"Retained")
    assert(Row(checks).button=="Session only" and Row(recipes).button=="Retained")
    Cycle(all,"Private")
    Tick()
    assert(not saved.grants[player] and not next(engine.inventory))
    Cycle(checks,"Session only")
    Cycle(checks,"Private")
    Cycle(recipes,"Session only")
    _G.IsShiftKeyDown = function() return true end
    Cycle(recipes,"Private")
    _G.IsShiftKeyDown = nil
    Tick()
    assert(not saved.grants[player] and not next(engine.inventory))
    Cycle(recipes,"Session only")
    assert(Row(all).button=="Mixed")
    Cycle(recipes,"Retained")
    assert(saved.grants[player].recipes.retain and not next(engine.inventory))
    X.Scan()
    assert(not next(engine.inventory),"A scan during rapid cycling must not publish an intermediate choice")
    Tick()
    assert(C.Audience(saved,player,"recipes")=="D" and next(engine.inventory))
    assert(Find(ui.CurrentModel().rows,recipes))
    Cycle(recipes,"Private")
    assert(not saved.grants[player] and not next(engine.inventory))
    Cycle(recipes,"Session only")
    local grant = saved.grants[player].recipes
    local scans, original = 0, X.Scan
    X.Scan = function() scans=scans+1 original() end
    Cycle(all,"Session only")
    assert(scans==1 and saved.grants[player].recipes==grant,"Keep unchanged grants in a bulk save")
    Cycle(all,"Retained")
    assert(scans==2 and not next(engine.inventory))
    Tick()
    for _,key in ipairs(W.order) do
        if key=="outfit" or key=="training" then assert(not saved.grants[player][key])
        else assert(C.Audience(saved,player,key)==(key=="compare" and "S" or "D"),key) end
    end
    assert(Row(all).button=="Retained")
    Cycle(all,"Private")
    assert(not saved.grants[player] and not next(engine.inventory))
    assert(saved.revoked[player..":recipes"])
    X.Scan = original

    -- Opted-in forwarding stays separate from all three direct settings.
    saved.sendRelay,saved.allowHints=true,true
    ui.Draw()
    assert(not Find(ui.CurrentModel().rows,"Forward Exact equipped items"))
    Action(ui.CurrentModel().rows,"Forward Level and class")
    assert(Row("Level and class").button=="Guild-wide")
    Tick()
    assert(C.Audience(saved,player,"basic")=="U")
    Cycle(all,"Session only")
    Tick()
    assert(C.Audience(saved,player,"basic")=="S" and not Row("Forward Level and class").checked)
    saved.sendRelay,saved.allowHints=nil,nil

    local altID="Fixture-Alt"
    engine.members[altID]={name="Another character",identity=altID,alt=true}
    ui.Draw()
    Action(ui.CurrentModel().rows,me.name)
    Action(window.modal.list.rows,"Another character")
    assert(Row(all).button=="Private" and Row("Dressing Room set").disabled)
    assert(C.Unconfigured(saved,altID))
    _G.IsShiftKeyDown = function() return true end
    Cycle(all,"Private")
    _G.IsShiftKeyDown = nil
    assert(not C.Unconfigured(saved,altID) and not saved.grants[altID])
    local stale = Row(all).action
    engine.members[altID]=nil
    stale()
    assert(not saved.grants[altID] and C.Audience(saved,player,"recipes")=="S")
    ui.Draw()
    stale()
    assert(Row(all).button=="Session only" and not saved.grants[altID])
    engine.members[altID]={name="Another character",identity=altID,alt=true}
    ui.Draw()
    Action(ui.CurrentModel().rows,me.name)
    Action(window.modal.list.rows,"Another character")
    Cycle(all,"Session only")
    Cycle(all,"Retained")
    assert(saved.grants[altID].recipes.retain)
    Action(ui.CurrentModel().rows,"Another character")
    Action(window.modal.list.rows,me.name)
    assert(Row(all).button=="Session only")
    Tick()
    Action(ui.CurrentModel().rows,me.name)
    assert(Find(window.modal.list.rows,"Another character").meta=="Sharing configured")
    Action(window.modal.list.rows,"Another character")
    assert(Row(all).button=="Retained")
    assert(C.Audience(saved,altID,"recipes")=="D" and C.Audience(saved,player,"recipes")=="S")
    Cycle(all,"Private")
    assert(not saved.grants[altID] and saved.grants[player])
    -- Existing choices made while playing the alt are visible here. A new
    -- sender requires an explicit link before it may send them.
    local altPrefs = {}
    C.Init(altPrefs,time)
    C.Bind(altPrefs,account,engine.scope,altID,time)
    C.Set(altPrefs,altID,altID,"recipes","Direct",true,time)
    ui.Draw()
    assert(Row(recipes).button=="Retained" and not saved.grants[altID])
    Action(ui.CurrentModel().rows,"Share from here")
    assert(not saved.grants[altID])
    Action(window.modal.list.rows,"Link and share")
    assert(C.Audience(saved,altID,"recipes")=="D" and not Find(ui.CurrentModel().rows,"Share from here"))
    Action(ui.CurrentModel().rows,"Withdraw character")
    Action(window.modal.list.rows,"Withdraw")
    assert(not C.Choices(saved)[altID] and not saved.grants[altID])
    engine.members[altID]=nil
    ui.Draw()
    Cycle(all,"Retained")
    Cycle(all,"Private")
    Tick()
    assert(not next(saved.grants) and not next(engine.inventory))
end
Action(ui.CurrentModel().controls,"Live profile")
assert(Find(ui.CurrentModel().rows,"Share my guild profile"))
assert(not table.concat(addon.GuildPermissions.Report(engine)):find(player,1,true))
assert(not saved.forward and not saved.accept and not saved.sendRelay and not saved.hints)
do
    local configTab
    addon.SettingsPanel = {Open=function(label) configTab=label return true end}
    Action(ui.CurrentModel().controls,"Character data")
    Action(ui.CurrentModel().rows,"Sync settings")
    assert(configTab=="Guild" and not ui.Visible())
    ui.Open("Sharing")
    Action(ui.CurrentModel().controls,"Live profile")
end
local window = assert(Window("QuestLoomGuildFinder"))
do
    local outfit = addon.GuildOutfit
    local raw = "0,100001,100001,100002,100003,100004,0,100005,100006,100007,100008,100009,100010,-1,0,0,0,0"
    local command = "/customset v1 "..raw
    assert(outfit.Parse(command)==raw and outfit.Parse(" "..command.." ")==raw)
    for _,invalid in ipairs({command.."\n/run bad",command.."|T",command..",0",command:sub(1,-3),
        "/customset v2 "..raw,"/run "..raw,raw,"/customset v1 "..raw:gsub("%-1","-2"),
        command:gsub("100001","2147483648"), command:gsub("100001",""),
        (command:gsub("100001","001"))}) do
        assert(not outfit.Parse(invalid))
    end
    local native,called
    _G.SlashCmdList = {CUSTOMSET=function(value) called=value end}
    _G.SLASH_CUSTOMSET1 = "/customset"
    _G.InCombatLockdown = function() return true end
    outfit.Preview(raw)
    assert(not called and window.modal:IsShown())
    ui.Escape()
    _G.InCombatLockdown = nil
    _G.GetInventoryItemLink = function() return "item:6682" end
    _G.DressUpItemLink = function(link) native=link end
    ui.Open("Loot")
    Action(ui.CurrentModel().controls,"Dressing Room")
    Action(ui.CurrentModel().rows,"Open Dressing Room")
    assert(native=="item:6682" and not ui.Visible())
    _G.GetInventoryItemLink = function() end
    ui.Open("Loot")
    local function Paste(text)
        Action(ui.CurrentModel().rows,"Paste custom set")
        local input=window.modal.input
        input:SetText(text)
        input.scripts.OnTextChanged(input,true)
        Action(window.modal.list.rows,"Review set")
    end
    Paste(command.."|Hbad")
    assert(ui.State("Loot").error and not saved.outfit)
    Paste(command)
    assert(not called and not saved.outfit and not next(engine.inventory))
    Action(ui.CurrentModel().rows,"Preview set")
    assert(called=="v1 "..raw and not ui.Visible())
    ui.Open("Loot")
    _G.SLASH_CUSTOMSET1 = nil
    called=nil
    Action(ui.CurrentModel().rows,"Preview set")
    assert(not called and window.modal.input:GetText()==command)
    ui.Escape()
    Action(ui.CurrentModel().rows,"Save privately")
    assert(saved.outfit.raw==raw and X.Snapshot(me).outfit==raw and not next(engine.inventory))
    Action(ui.CurrentModel().rows,"Set sharing")
    assert(#window.modal.list.rows==3)
    Action(window.modal.list.rows,"Direct · session only")
    assert(not next(engine.inventory))
    Action(window.modal.list.rows,"Allow sharing")
    local _,offer = next(engine.inventory)
    assert(offer.section=="outfit" and offer.audience=="S")
    -- A bulk edit only grants the look the player reviewed.
    ui.Open("Sharing")
    Action(ui.CurrentModel().controls,"Character data")
    Action(ui.CurrentModel().rows,"All categories")
    Action(ui.CurrentModel().rows,"All categories")
    assert(Find(ui.CurrentModel().rows,"Dressing Room set").button=="Retained")
    local oldLook = Find(ui.CurrentModel().rows,"Dressing Room set").action
    assert(saved.grants[player].outfit.retain)
    ui.Open("Loot")
    local replacement = command:gsub("100001","123")
    Paste(replacement)
    Action(ui.CurrentModel().rows,"Save privately")
    assert(saved.outfit.raw==raw)
    Action(window.modal.list.rows,"Replace")
    assert(saved.outfit.raw==outfit.Parse(replacement) and not saved.grants[player].outfit)
    oldLook()
    Tick()
    assert(not saved.grants[player].outfit)
    ui.Open("Sharing")
    assert(Find(ui.CurrentModel().rows,"Dressing Room set").button=="Private")
    Action(ui.CurrentModel().rows,"All categories")
    Action(ui.CurrentModel().rows,"All categories")
    Action(ui.CurrentModel().rows,"All categories")
    assert(not saved.grants[player])
    Action(ui.CurrentModel().rows,"Dressing Room set")
    assert(saved.grants[player].outfit.outfit==saved.outfit.raw)
    Action(ui.CurrentModel().controls,"Live profile")
    ui.Open("Loot")
    Action(ui.CurrentModel().rows,"Remove set")
    Action(window.modal.list.rows,"Remove")
    assert(not saved.outfit and not X.Snapshot(me).outfit)
    _G.SlashCmdList=nil
    local live="Fixture-A"
    _G.UnitGUID=function(unit) if unit=="target" then return live end end
    function widget:SetUnit(unit) self.unit=unit end
    function widget:TryOn(link) self.tried=link end
    local rows={}
    outfit.Character(rows,{name="Guildmate",identity=live,snapshot={outfit=raw,times={outfit=time},
        exact={{at=time,value={[4]="item:6682",[5]="?",[6]=false}}}}})
    Action(rows,"View character")
    local actor=window.modal.actor
    assert(actor.unit=="target")
    live="Different"
    actor.scripts.OnUpdate(actor,1)
    assert(not window.modal:IsShown())
    Action(rows,"Try primary gear")
    assert(actor.unit=="player" and actor.tried=="item:6682")
    ui.Escape()
    function widget.TryOn() return false end
    Action(rows,"Try primary gear")
    assert(window.modal.list.rows[1].title=="Model unavailable" and window.modal.list.rows[2].link=="item:6682")
    ui.Escape()
    Action(rows,"Copy set")
    assert(window.modal.input:GetText()==command)
    ui.Escape()
    rows={}
    outfit.Character(rows,{name="Guildmate",snapshot={unverified=true,outfit=raw}})
    assert(#rows==0)
    _G.UnitGUID=nil
end
for _,page in ipairs({"Characters", "Quests", "Crafting"}) do
    ui.Open(page)
    local state = ui.State(page)
    local before = ui.Controls(ui.CurrentModel(),state)
    local filter = before[#before]
    assert(filter.label:find("^Filters") and not Find(before,"Clear filters"))
    filter.action()
    ui.Draw()
    local after = ui.Controls(ui.CurrentModel(),state)
    assert(#after == #ui.CurrentModel().controls+1 and Find(after,"Clear filters"))
    assert(after[#before+1].newLine)
    state.filtersOpen = nil
end
assert(window.navigation.Crafting.mark:IsShown() and not window.navigation.Overview.mark:IsShown())
_G.UnitGUID = function(unit) if unit == "target" then return "Fixture-A" end end
assert(ui.VisibleUnit("Fixture-A") == "target" and not ui.VisibleUnit("Fixture-B"))
_G.UnitGUID = nil
for _, case in ipairs({ { 1024, 768, 1.8 }, { 1280, 720, 1.38 }, { 1920, 1080, 1 }, { 1024, 768, 1 } }) do
    local width, height = case[1] / case[3], case[2] / case[3]
    UIParent:SetSize(width, height)
    ui.Open("Sharing")
    Action(ui.CurrentModel().controls,"Character data")
    local dataLayout = ui.Layout(width,height,false)
    assert(window.list.height > 64)
    for _,control in ipairs(window.toolbar) do
        if control:IsShown() then assert(control.anchor[2]+control.w <= dataLayout.width) end
    end
    local first = window.list.pool[2]
    assert(first.drawn.title=="All categories" and first.action:IsShown())
    local buttonWidth = first.action.w
    for _,label in ipairs({"Session only","Retained","Private"}) do
        first.action.scripts.OnClick(first.action)
        assert(first.action.caption:GetText()==label and first.action.w==buttonWidth and not window.modal:IsShown())
    end
    Action(ui.CurrentModel().controls,"Live profile")
    ui.Open("Characters")
    local layout = ui.Layout(width, height, true)
    assert(window.w == layout.width and window.h == layout.height and window.w <= width - 32 and window.h <= height - 32)
    for _, node in ipairs(frames) do
        if node.parent == window and node.kind == "ScrollFrame" and node:IsShown() then
            assert(node.anchor[2] + node.w <= layout.width, "Results stay in the guild window")
        end
    end
end
for _, frame in ipairs(frames) do
    if frame.parent == window and frame.scripts.OnDragStart then
        frame.scripts.OnDragStart()
        assert(window.dragging)
        if frame.kind == "Button" then window:SetSize(490, 410) end
        frame.scripts.OnDragStop()
        assert(not window.dragging)
        if frame.kind == "Button" then
            ui.Open("Characters")
            assert(window.w == 490 and window.h == 410 and window.section:IsShown())
            addon.WindowLayout.SetTextSize(150)
            assert(window.list.pool[1].h > 32, "Larger fonts grow guild rows")
            addon.WindowLayout.SetTextSize(100)
            window.title.parent.reset()
            assert(window.w == 940 and not window.section:IsShown())
        end
    end
end
for _ = 1, 3 do ui.Open("Characters") ui.Close() end
local allocated = #frames
for _ = 1, 15 do ui.Open("Characters") ui.Close() end
assert(#frames == allocated and not watching)
ui.Open()
assert(ui.Current() == "Characters", "Last ordinary view is kept")
do
    ui.Close()
    local originalRequest, newTicker = addon.GuildFinder.Request, C_Timer.NewTicker
    local requests, activeTicker = 0, nil
    addon.GuildFinder.Request = function()
        assert(watching)
        requests = requests + 1
        ui.Refresh()
    end
    C_Timer.NewTicker = function(seconds, callback)
        assert(seconds == 30 and not activeTicker)
        activeTicker = callback
        return {Cancel=function() assert(activeTicker == callback) activeTicker = nil end}
    end
    ui.Open("Overview")
    assert(requests == 1 and activeTicker)
    local first = activeTicker
    for _,section in ipairs({"Overview","Characters","Sharing"}) do
        ui.Open(section)
        assert(not Find(ui.CurrentModel().controls,"Refresh"),section)
    end
    Action(ui.CurrentModel().controls,"Character data")
    assert(activeTicker == first and requests == 1 and window.list.range >= 32)
    local list = window.list.frame
    list:SetVerticalScroll(32)
    local offsetBefore = list:GetVerticalScroll()
    first()
    Tick()
    first()
    Tick()
    assert(requests == 3 and ui.Current() == "Sharing" and list:GetVerticalScroll() == offsetBefore)
    Action(ui.CurrentModel().controls,"Live profile")
    ui.Close()
    assert(not activeTicker)
    first()
    assert(requests == 3)
    ui.Open("Overview")
    first()
    assert(requests == 4 and activeTicker and activeTicker ~= first)
    activeTicker()
    assert(requests == 5)
    window:Hide()
    assert(not activeTicker)
    addon.GuildFinder.Request, C_Timer.NewTicker = originalRequest, newTicker
end
assert(sent == 0, "No UI navigation, preview, or editing writes to the guild")
print("Verified seven guild sections, class macros and direct tools, clean offline loot, 17-slot review, responsive layout, bank-sensitive crafting, and automatic sharing choices")
local capture = os.getenv("QUESTLOOM_GUILD_FIXTURE")
if capture then
    local output = assert(io.open(capture, "w"))
    local function Field(value) return (tostring(value or ""):gsub("[%c]+", " ")) end
    local function Export(id, width, height, key)
        UIParent:SetSize(width, height)
        ui.Open(id)
        local model = ui.CurrentModel()
        local layout = ui.Layout(width, height, model.detail ~= nil)
        output:write(("VIEW\t%s\t%s\t%d\t%d\t%s\n"):format(key or id, Field(model.title), layout.width, layout.height,
            layout.desktop and "sidebar" or "dropdown"))
        if model.search then output:write("SEARCH\t" .. model.search .. "\n") end
        for _, control in ipairs(ui.Controls(model,ui.State(id))) do
            output:write("CONTROL\t" .. Field(control.label) .. "\t" .. Field(control.selected) .. "\n")
        end
        for _, row in ipairs(model.rows) do
            output:write(table.concat({ "ROW", Field(row.title), Field(row.meta), Field(row.right or row.checked ~= nil and (row.checked and "On" or "Off")), Field(row.button), Field(row.heading), Field(row.meter) }, "\t") .. "\n")
        end
    end
    scope = "Fixture Guild"
    Export("Overview", 1280, 720)
    Export("Sharing",1920,1080)
    Action(ui.CurrentModel().controls,"Character data")
    Export("Sharing",1024/1.25,768/1.25,"Character data")
    ui.Clear(ui.State("Characters"))
    roster[3].xp, roster[3].maximum = 75, 100
    Export("Characters",1280/1.15,720/1.15)
    addon.GuildLootView.Equipped()
    Export("Loot", 640, 590)
    addon.GuildOutfit.Open()
    Export("Loot",1280,720,"Outfit")
    output:close()
end
