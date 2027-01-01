local _, addon = ...
local Config = {}
addon.SettingsPanel = Config

local options, describe, category, panel, content, scroll, button, guildButton
local shortcuts = {}
local tabs, rows, views = {}, {}, {}
local TITLE = "QuestLoom Config"
local navigation, sidebar, search, heading, scope, empty
local requestedTab, activeTab, query = nil, nil, ""
local newSearch
local NAV_WIDTH = 154

-- The same descriptors drive search and the live controls. Custom panels
-- supply terms for their sliders and other controls that have no menu rows.
local terms = {
    ["General"] = "tracker status database foreverdb navigation minimap shortcuts",
    ["Appearance"] = "theme color transparency opacity font text size padding header fade",
    ["Maps & Waypoints"] = "pins minimap map icons waypoint trail highlight target 3d floating arrow hud direction",
    ["Route Planning"] = "strategy sort order region vendor money trainer bank nearby",
    ["Questing"] = "quest difficulty dungeon focus filters auto-open quests",
    ["Travel"] = "flight paths taxi hearthstone boat zeppelin roads",
    ["Gathering"] = "resource minimum mining herbs fishing restore weapons skill detours",
    ["Professions"] = "recipes shopping skill range buy recipients",
    ["Bags & Loot"] = "inventory mail chest treasure lockbox",
    ["Auction House"] = "money prices gold silver profit vendor $ sparkle network sharing",
    ["Voices & Sounds"] = "voice audio narration narrator jokes speech party sound",
    ["Party & Social"] = "party group chat share emotes say",
    ["Advanced"] = "profiler debug scan capture memory guild requests errors foreverdb collector",
    ["Guild"] = "permissions privacy cache relay sync storage retention roster verification retry " ..
        "remember shared guild profiles keep for days pause clear experimental hints indirect unverified " ..
        "details copy report now accept guildmates options allow offer guild-wide sharing",
}
local order = {"General","Appearance","Maps & Waypoints","Route Planning","Questing","Travel",
    "Gathering","Professions","Bags & Loot","Auction House","Voices & Sounds","Party & Social",
    "Guild","Windows","Advanced"}
local rank = {}
for i, name in ipairs(order) do rank[name] = i end

local List = {}
List.__index = List
local function NewList()
    return setmetatable({}, List)
end

function List:CreateTitle(label) self[#self + 1] = { kind = "title", label = label } end
function List:CreateDivider() self[#self + 1] = { kind = "divider" } end
function List:CreatePanel(label, create) self[#self + 1] = { label = label, create = create } end
function List:CreateButton(label, action, enabled)
    local children = NewList()
    local item = {kind = "button", label = label, action = action, children = children, enabled = enabled}
    self[#self + 1] = item
    function children.SetEnabled(_, fn) item.enabled = fn end
    return children
end
function List:CreateCheckbox(label, checked, action, data)
    local item = { kind = "checkbox", label = label, checked = checked, action = action, data = data,
        SetEnabled = function(control, enabled) control.enabled = enabled end,
        SetTooltip = function(control, tooltip) control.tooltip = tooltip end,
        SetSelectionIgnored = function(control) control.ignoreSelection = true end }
    self[#self + 1] = item
    return item
end
function List:CreateRadio(label, checked, action, data)
    local item = self:CreateCheckbox(label, checked, action, data)
    item.kind = "radio"
    return item
end

local function Run(item, refresh)
    if item.action then item.action(item.data) end
    refresh()
end

local function Populate(menu, list, refresh)
    for _, item in ipairs(list) do
        if item.kind == "title" then menu:CreateTitle(item.label)
        elseif item.kind == "divider" then menu:CreateDivider()
        else
            local activate = item.action and function() Run(item, refresh) end
            local control
            if item.kind == "checkbox" then
                control = menu:CreateCheckbox(item.label, function() return item.checked(item.data) end, activate)
            elseif item.kind == "radio" then
                control = menu:CreateRadio(item.label, function() return item.checked(item.data) end, activate)
            else
                control = menu:CreateButton(item.label, activate)
                Populate(control, item.children, refresh)
            end
            if item.enabled then control:SetEnabled(item.enabled) end
            if item.tooltip and control.SetTooltip then control:SetTooltip(item.tooltip) end
            if item.ignoreSelection then control:SetSelectionIgnored() end
        end
    end
end

function Config.GuildOnMinimap()
    return guildButton ~= nil and options.guildInfoOnMinimap ~= false
end

local function RefreshButton()
    local mover = addon.WindowMover
    local visible = not (mover and mover.MinimapEmbedded and mover.MinimapEmbedded())
    if button then button:SetShown(visible and options.showMinimapButton ~= false) end
    if guildButton then guildButton:SetShown(visible and Config.GuildOnMinimap()) end
    for _, shortcut in ipairs(shortcuts) do
        shortcut:SetShown(visible and options[shortcut.setting] ~= false)
    end
end
Config.RefreshLaunchers = RefreshButton

local Render
local function MakeRow(index)
    local row = CreateFrame("Frame", nil, content)
    row:SetPoint("TOPLEFT", 3, 0)
    row:SetPoint("RIGHT", content, "RIGHT", -10, 0)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.label:SetPoint("LEFT", 1, 0)
    row.match = row:CreateTexture(nil, "BACKGROUND")
    row.match:SetAllPoints()
    row.match:SetColorTexture(.95,.68,.08,.13)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetPoint("LEFT", -3, 0)
    row.check.Text:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.check:SetScript("OnClick", function() Run(row.item, Render) end)
    row.check:SetScript("OnEnter", function(self)
        if not row.item.hint and not row.item.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if row.item.tooltip then row.item.tooltip(GameTooltip)
        else
            GameTooltip:SetText(row.item.label)
            GameTooltip:AddLine(row.item.hint, .85, .88, .94, true)
        end
        GameTooltip:Show()
    end)
    local function Clear(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
    row.check:SetScript("OnLeave", Clear)
    row.check:SetScript("OnHide", Clear)
    row.action = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.action:SetSize(360, 24)
    row.action:SetPoint("LEFT")
    local arrow = row.action:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    arrow:SetSize(13, 13)
    arrow:SetPoint("RIGHT", row.action, "RIGHT", -8, 0)
    row.action.menuArrow = arrow
    row.action:SetScript("OnClick", function(owner)
        local item = row.item
        if item.children.native then
            addon.CreateContextMenu(owner, item.children.native)
        elseif #item.children > 0 then
            addon.CreateContextMenu(owner, function(_, menu) Populate(menu, item.children, Render) end)
        else Run(item, Render) end
    end)
    rows[index] = row
    return row
end

local function SearchText(list, words)
    for _, item in ipairs(list or {}) do
        words[#words+1] = item.label
        words[#words+1] = item.hint
        if item.children then SearchText(item.children, words) end
    end
end

local function Matches(text)
    text = text:lower()
    for word in query:gmatch("%S+") do
        if not text:find(word, 1, true) then return false end
    end
    return true
end

local editorTerms = {
    ["Auto-open quests"]="distance range expand details meters manual only",
    ["Waypoint trail"]="dots size spacing opacity pulse color",
    ["Quest locations"]="area opacity icon size monster portrait sword",
    ["Resources"]="mining herbalism fishing restore weapons skill minimum",
    ["Profiler"]="performance memory capture requests auto-reply scan debug",
    ["$ profit threshold"]="money silver gold",
}
local function MatchPage(page)
    if query == "" then return 1 end
    local words = {page.label, terms[page.label] or ""}
    -- Prefer category names and aliases over incidental references in status text.
    local score = Matches(table.concat(words, " ")) and 3 or 0
    local list = page.children
    -- Search lazy pages by their aliases. Only opening one should read live data.
    for _, item in ipairs(list or {}) do
        local termsForRow = {item.label or "", editorTerms[item.label] or ""}
        if item.children then SearchText(item.children, termsForRow) end
        local text = table.concat(termsForRow, " ")
        words[#words+1] = text
        if Matches(text) then
            item.match = true
            score = math.max(score, item.kind == "title" and 1 or 2)
        end
    end
    if score > 0 then return score end
    return Matches(table.concat(words, " ")) and 1 or 0
end

local function SelectPage(name)
    requestedTab = name
    search:ClearFocus()
    Render()
end

function Config.Sections(build)
    local sections = NewList()
    build(sections)
    for index, section in ipairs(sections) do section.rank = rank[section.label] or 100 + index end
    table.sort(sections, function(a,b) return a.rank < b.rank end)
    return sections
end

Render = function()
    RefreshButton()
    if not panel or not panel:IsShown() then return end
    local sections = Config.Sections(describe)
    local wanted = requestedTab or (not newSearch and activeTab)
    local count, page, best = 0, nil, 0
    for _, section in ipairs(sections) do
        local score = MatchPage(section)
        if score > 0 then
            if section.label == wanted then score = 4 end
            if score > best then page, best = section, score end
            count = count + 1
            local tab = tabs[count]
            if not tab then
                tab = CreateFrame("Button", nil, navigation, "UIPanelButtonTemplate")
                tab:SetSize(NAV_WIDTH, 26)
                tab:SetPoint("TOPLEFT", 0, -(count-1)*28)
                tab:SetScript("OnClick", function(self) SelectPage(self.category) end)
                tabs[count] = tab
            end
            tab.category = section.label
            tab:SetText(section.label)
            tab:Show()
        end
    end
    for i = count+1, #tabs do tabs[i]:Hide() end
    navigation:SetHeight(math.max(1, count*28))
    local label = page and page.label
    local jump = newSearch or requestedTab or label ~= activeTab
    newSearch = nil
    if jump then scroll:SetVerticalScroll(0) end
    activeTab, requestedTab = label, nil
    for i=1,count do tabs[i]:SetEnabled(tabs[i].category ~= label) end
    empty:SetShown(not page)
    heading:SetText(label or "No matches")
    scope:SetText(label and (label == "Guild" and "Guild and account" or
        label == "Advanced" and "Diagnostics" or "Account unless marked") or "")
    local width = label == "Advanced" and 610 or 464
    content:SetWidth(width)
    scroll:SetScale(math.min(1, math.max(0.5, (panel:GetWidth()-226)/width)))
    local list = page and page.children or {}
    if list.build then
        list.build(list)
        if query ~= "" then MatchPage(page) end
    end
    for key, view in pairs(views) do
        if key ~= label then view:Hide() end
    end
    if page and page.create then
        local view = views[label] or page.create(content)
        views[label] = view
        for _, row in ipairs(rows) do row:Hide() end
        view:Show()
        content:SetHeight(view:GetHeight())
        return
    end
    local y, firstResult = 2, nil
    for index, item in ipairs(list) do
        local row = rows[index] or MakeRow(index)
        row.item = item
        if item.match and not firstResult then firstResult = y end
        row:SetPoint("TOPLEFT", 3, -y)
        row.match:SetShown(item.match == true)
        row.label:SetShown(item.kind == "title")
        row.check:SetShown(item.kind == "checkbox")
        row.action:SetShown(item.kind == "button")
        if item.kind == "title" then
            row.label:SetWidth(width-20)
            row.label:SetJustifyH("LEFT")
            row.label:SetText(item.label)
        elseif item.kind == "checkbox" then
            row.check.Text:SetWidth(width-58)
            row.check.Text:SetJustifyH("LEFT")
            row.check.Text:SetText(item.label)
            row.check:SetHitRectInsets(0, -math.min(width-55, row.check.Text:GetStringWidth() or 0), 0, 0)
            row.check:SetChecked(item.checked(item.data))
            local enabled = not item.enabled or item.enabled()
            row.check:SetEnabled(enabled)
            row.check.Text:SetAlpha(enabled and 1 or .62)
        elseif item.kind == "button" then
            row.action:SetText(item.label)
            row.action:SetEnabled(not item.enabled or item.enabled())
            row.action.menuArrow:SetShown(#item.children > 0 or item.children.native ~= nil)
        end
        local height = item.kind == "divider" and 12 or 30
        if item.kind == "title" then height = math.max(height, (row.label:GetStringHeight() or 0) + 10) end
        if item.kind == "checkbox" then height = math.max(height, (row.check.Text:GetStringHeight() or 0) + 8) end
        if item.create then
            -- Inline editors share the page scroll area with the standard controls.
            local view = views[item.label] or item.create(content)
            views[item.label] = view
            view.settingsOffset = y
            view:SetPoint("TOPLEFT", 3, -y)
            view:Show()
            height = view:GetHeight()
        end
        row:SetHeight(height)
        row:SetShown(not item.create)
        y = y + height
    end
    for index = #list + 1, #rows do rows[index]:Hide() end
    content:SetHeight(y + 10)
    if jump and firstResult then
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        scroll:SetVerticalScroll(math.min(math.max(0, firstResult-36), scroll:GetVerticalScrollRange() or 0))
    end
end

function Config.Editor(name)
    return views[name]
end

Config.Refresh = Render

function Config.RefreshTab(label)
    if activeTab == label and panel and panel:IsShown() then Render() end
end

function Config.Open(tab)
    if not category then return false end
    if tab and query ~= "" then search:SetText("") end
    requestedTab = type(tab) == "string" and tab or nil
    Settings.OpenToCategory(category:GetID())
    if requestedTab then Render() end
    return true
end

Config.Launcher = {
    icon = "Interface\\AddOns\\QuestLoom\\QuestLoom.png",
    title = TITLE,
    hint = "Left-click for Config · Ctrl-click to enable window moving",
    click = function(mouseButton)
        if mouseButton == "RightButton" or (mouseButton == "LeftButton" and IsControlKeyDown()) then
            if addon.WindowMover then addon.WindowMover.Enable()
            else print("QuestLoom · Restart WoW to load the window mover.") end
        else
            Config.Open()
        end
    end,
}

local function PlaceButton(self)
    local angle = math.rad(options[self.angleKey] or self.defaultAngle)
    self:ClearAllPoints()
    self:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * (Minimap:GetWidth() / 2 + 9), math.sin(angle) * (Minimap:GetHeight() / 2 + 9))
end

local function MakeButton(name, key, angle, icon, title, hint, click)
    local saved = options[key]
    local validAngle = type(saved) == "number" and math.abs(saved) <= 360
    if not validAngle then options[key] = nil end
    local b = CreateFrame("Button", name, Minimap)
    b.angleKey, b.defaultAngle = key, angle
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(10)
    b:RegisterForClicks("LeftButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local face = b:CreateTexture(nil, "ARTWORK")
    face:SetSize(20, 20)
    face:SetPoint("CENTER", 1, 0)
    face:SetTexture(icon)
    face:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(53, 53)
    rim:SetPoint("TOPLEFT")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(type(hint) == "function" and hint() or hint, 0.84, 0.88, 0.94)
        GameTooltip:AddLine("Drag to move this minimap button", 0.84, 0.88, 0.94)
        GameTooltip:Show()
    end)
    local function Clear(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
    b:SetScript("OnLeave", Clear)
    b:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) Clear(self) end)
    b:SetScript("OnClick", function(self, mouseButton)
        Clear(self)
        click(mouseButton)
    end)
    b:SetScript("OnDragStart", function(self)
        Clear(self)
        self:SetScript("OnUpdate", function(owner)
            local mx, my = Minimap:GetCenter()
            if not mx or not my then return end
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            options[key] = math.deg(math.atan2(y / scale - my, x / scale - mx))
            PlaceButton(owner)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", function() PlaceButton(b) end) end
    PlaceButton(b)
    return b
end

-- Only unplaced launchers move to make room. Respect positions set by dragging.
local function Shortcut(source, name, setting, angle, icon, title, hint)
    local key = name:lower() .. "MinimapButtonAngle"
    local function Free(candidate, other)
        local placed = options[other.angleKey] or other.defaultAngle
        return math.abs((candidate - placed + 180) % 360 - 180) >= 26
    end
    for i = 0, 11 do
        local candidate = (angle + 30*i) % 360
        local clear = Free(candidate, button) and (not guildButton or Free(candidate, guildButton))
        for _, other in ipairs(shortcuts) do clear = clear and Free(candidate, other) end
        if clear then angle = candidate break end
    end
    local launcher = MakeButton("QuestLoom" .. name .. "MinimapButton", key, angle, icon, title, hint,
        function(mouseButton) source:GetScript("OnClick")(source, mouseButton) end)
    source.launcher, launcher.setting = launcher, setting
    shortcuts[#shortcuts+1] = launcher
    return launcher
end

function Config.Init(saved, build, tracker)
    options, describe = saved, build
    if panel or not Settings or not Settings.RegisterCanvasLayoutCategory then return end
    panel = CreateFrame("Frame")
    panel.name = TITLE
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(TITLE)
    search = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    search:SetAutoFocus(false)
    search:SetMaxLetters(64)
    search:SetSize(180, 23)
    search:SetPoint("TOPRIGHT", -76, -10)
    local prompt = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    prompt:SetPoint("LEFT", 4, 0)
    prompt:SetText("Search settings")
    search:SetScript("OnTextChanged", function(self)
        query = self:GetText():lower():match("^%s*(.-)%s*$")
        newSearch = query ~= ""
        prompt:SetShown(query == "")
        sidebar:SetVerticalScroll(0)
        scroll:SetVerticalScroll(0)
        Render()
    end)
    search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    local clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    clear:SetPoint("TOPRIGHT", -14, -9)
    clear:SetSize(54, 24)
    clear:SetText("Clear ×")
    clear:SetScript("OnClick", function() search:SetText("") search:ClearFocus() end)
    sidebar = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    sidebar:SetPoint("TOPLEFT", 12, -51)
    sidebar:SetPoint("BOTTOMLEFT", 12, 12)
    sidebar:SetWidth(NAV_WIDTH)
    navigation = CreateFrame("Frame", nil, sidebar)
    navigation:SetSize(NAV_WIDTH, 1)
    sidebar:SetScrollChild(navigation)
    heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 198, -52)
    scope = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scope:SetPoint("TOPRIGHT", -34, -56)
    empty = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    empty:SetPoint("TOPLEFT", 198, -85)
    empty:SetText("Try a shorter search or clear the filter.")
    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", 194, -78)
    body:SetPoint("BOTTOMRIGHT", -32, 16)
    scroll = CreateFrame("ScrollFrame", nil, body, "UIPanelScrollFrameTemplate")
    scroll:SetAllPoints(body)
    content = CreateFrame("Frame", nil, scroll)
    content:SetWidth(450)
    scroll:SetScrollChild(content)
    panel:SetScript("OnShow", Render)
    panel:SetScript("OnSizeChanged", Render)
    panel:SetScript("OnHide", function()
        search:ClearFocus()
        for _, view in pairs(views) do view:Hide() end
    end)
    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    if Minimap then
        local config = Config.Launcher
        button = MakeButton("QuestLoomMinimapButton", "minimapButtonAngle", 154,
            config.icon, config.title, config.hint, config.click)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        if addon.GuildFinderView then
            -- Start clear of an existing Config button, even if it was moved.
            local angle = (options.minimapButtonAngle or 154) % 360
            local start = math.abs(angle - 185) < 25 and 154 or 185
            guildButton = MakeButton("QuestLoomGuildMinimapButton", "guildMinimapButtonAngle", start,
                "Interface\\Icons\\INV_Shirt_GuildTabard_01", "Guild Info", "Click to open or close Guild Info",
                addon.GuildFinderView.Toggle)
        end
        if tracker and tracker.lootButton then
            Shortcut(tracker.lootButton, "Loot", "lootOnMinimap", 215, "Interface\\Icons\\INV_Chest_Chain_04",
                "Area, quest and dungeon loot", "Click to open or close the loot drawer")
        end
        if tracker and tracker.bankButton then
            local bank = tracker.bankButton
            local launcher = Shortcut(bank, "Bank", "bankOnMinimap", 245, "Interface\\Icons\\INV_Misc_Coin_01",
                "Characters bank and inventories", function()
                    return "Click for bank and bags\n" .. (bank.tooltip:match("\n(.*)") or "")
                end)
            launcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            launcher.count = launcher:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
            launcher.count:SetPoint("BOTTOMRIGHT", 0, 0)
            launcher.count:SetText(bank.count:GetText() or "")
        end
    end
    RefreshButton()
end
