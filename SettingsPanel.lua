local _, addon = ...
local Config = {}
addon.SettingsPanel = Config

local options, describe, category, panel, content, scroll, button
local tabs, rows, views, selected = {}, {}, {}, 1
local ICON = "Interface\\AddOns\\QuestLoom\\QuestLoom.png"
local TITLE = "QuestLoom Config"
local TAB_WIDTH, TAB_HEIGHT, TAB_GAP = 88, 26, 3

-- The tracker supplies setting names and callbacks. The canvas lays out the
-- tabs and direct controls, using native menus only for multi-choice fields.
local List = {}
List.__index = List

local requestedTab, activeTab

local function NewList()
    return setmetatable({}, List)
end

function List:CreateTitle(label) self[#self + 1] = { kind = "title", label = label } end
function List:CreateDivider() self[#self + 1] = { kind = "divider" } end
function List:CreatePanel(label, create) self[#self + 1] = { label = label, create = create } end
function List:CreateButton(label, action, enabled)
    local children = NewList()
    self[#self + 1] = { kind = "button", label = label, action = action, children = children, enabled = enabled }
    return children
end
function List:CreateCheckbox(label, checked, action, data)
    local item = { kind = "checkbox", label = label, checked = checked, action = action, data = data,
        SetEnabled = function(control, enabled) control.enabled = enabled end }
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
                local sub = menu:CreateButton(item.label, activate)
                Populate(sub, item.children, refresh)
            end
            if item.enabled then control:SetEnabled(item.enabled) end
        end
    end
end

local function RefreshButton()
    if button then button:SetShown(options.showMinimapButton ~= false) end
end

local Render
local function MakeRow(index)
    local row = CreateFrame("Frame", nil, content)
    row:SetPoint("TOPLEFT", 3, 0)
    row:SetPoint("RIGHT", content, "RIGHT", -10, 0)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.label:SetPoint("LEFT", 1, 0)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetPoint("LEFT", -3, 0)
    row.check.Text:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.check:SetScript("OnClick", function() Run(row.item, Render) end)
    row.check:SetScript("OnEnter", function(self)
        if not row.item.hint then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(row.item.label)
        GameTooltip:AddLine(row.item.hint, .85, .88, .94, true)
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
        if #item.children > 0 then
            addon.CreateContextMenu(owner, function(_, menu) Populate(menu, item.children, Render) end)
        else Run(item, Render) end
    end)
    rows[index] = row
    return row
end

Render = function()
    RefreshButton()
    if not panel or not panel:IsShown() then return end
    local sections = NewList()
    describe(sections)
    sections:CreatePanel("Profiler", addon.Profiler.CreateDashboard)
    if requestedTab then
        for index, section in ipairs(sections) do
            if section.label == requestedTab then selected = index break end
        end
        requestedTab = nil
        scroll:SetVerticalScroll(0)
    end
    local available = math.max(TAB_WIDTH, panel:GetWidth() - 32)
    local capacity = math.floor((available + TAB_GAP) / (TAB_WIDTH + TAB_GAP))
    local tabRows = math.ceil(#sections / capacity)
    local columns = math.ceil(#sections / tabRows)
    scroll:SetPoint("TOPLEFT", 16, -88 - (tabRows - 1) * (TAB_HEIGHT + TAB_GAP))
    for index, section in ipairs(sections) do
        local tab = tabs[index]
        if not tab then
            tab = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
            tab:SetSize(TAB_WIDTH, TAB_HEIGHT)
            tab:SetScript("OnClick", function()
                selected = index
                scroll:SetVerticalScroll(0)
                Render()
            end)
            tabs[index] = tab
        end
        local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
        tab:SetPoint("TOPLEFT", 16 + column * (TAB_WIDTH + TAB_GAP), -48 - row * (TAB_HEIGHT + TAB_GAP))
        tab:SetText(section.label)
        tab:SetEnabled(index ~= selected)
        tab:Show()
    end
    for index = #sections + 1, #tabs do tabs[index]:Hide() end
    local page = sections[selected]
    activeTab = page and page.label
    for label, view in pairs(views) do
        if not page or page.label ~= label then view:Hide() end
    end
    if page and page.create then
        local view = views[page.label] or page.create(content)
        views[page.label] = view
        for _, row in ipairs(rows) do row:Hide() end
        view:Show()
        content:SetHeight(view:GetHeight())
        return
    end
    local list = page and page.children or {}
    if list.build then list.build(list) end
    local y = 2
    for index, item in ipairs(list) do
        local row = rows[index] or MakeRow(index)
        row.item = item
        row:SetPoint("TOPLEFT", 3, -y)
        row.label:SetShown(item.kind == "title")
        row.check:SetShown(item.kind == "checkbox")
        row.action:SetShown(item.kind == "button")
        if item.kind == "title" then row.label:SetText(item.label)
        elseif item.kind == "checkbox" then
            row.check.Text:SetText(item.label)
            row.check:SetChecked(item.checked(item.data))
            local enabled = not item.enabled or item.enabled()
            row.check:SetEnabled(enabled)
            row.check.Text:SetAlpha(enabled and 1 or .62)
        elseif item.kind == "button" then
            row.action:SetText(item.label)
            row.action:SetEnabled(not item.enabled or item.enabled())
            row.action.menuArrow:SetShown(#item.children > 0)
        end
        local height = item.kind == "divider" and 12 or 30
        if item.create then
            -- Inline editors share the page scroll area with the standard controls.
            local view = views[item.label] or item.create(content)
            views[item.label] = view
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
end

Config.Refresh = Render

function Config.RefreshTab(label)
    if activeTab == label and panel and panel:IsShown() then Render() end
end

function Config.Open(tab)
    if not category then return false end
    requestedTab = type(tab) == "string" and tab or nil
    Settings.OpenToCategory(category:GetID())
    if requestedTab then Render() end
    return true
end

local function PlaceButton(self)
    local angle = math.rad(options.minimapButtonAngle or 154)
    self:ClearAllPoints()
    self:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * (Minimap:GetWidth() / 2 + 9), math.sin(angle) * (Minimap:GetHeight() / 2 + 9))
end

local function MakeButton()
    local b = CreateFrame("Button", "QuestLoomMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(10)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local face = b:CreateTexture(nil, "ARTWORK")
    face:SetSize(20, 20)
    face:SetPoint("CENTER", 1, 0)
    face:SetTexture(ICON)
    face:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    local rim = b:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(53, 53)
    rim:SetPoint("TOPLEFT")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(TITLE)
        GameTooltip:AddLine("Left-click for Config · Ctrl-click to enable window moving", 0.84, 0.88, 0.94)
        GameTooltip:AddLine("Drag to move this minimap button", 0.84, 0.88, 0.94)
        GameTooltip:Show()
    end)
    local function Clear(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end
    b:SetScript("OnLeave", Clear)
    b:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) Clear(self) end)
    b:SetScript("OnClick", function(self, mouseButton)
        Clear(self)
        if mouseButton == "RightButton" or (mouseButton == "LeftButton" and IsControlKeyDown()) then
            if addon.WindowMover then addon.WindowMover.Enable()
            else print("QuestLoom · Restart WoW to load the window mover.") end
        else
            Config.Open()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        Clear(self)
        self:SetScript("OnUpdate", function(owner)
            local mx, my = Minimap:GetCenter()
            if not mx or not my then return end
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            options.minimapButtonAngle = math.deg(math.atan2(y / scale - my, x / scale - mx))
            PlaceButton(owner)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", function() PlaceButton(b) end) end
    PlaceButton(b)
    return b
end

function Config.Init(saved, build)
    options, describe = saved, build
    if panel or not Settings or not Settings.RegisterCanvasLayoutCategory then return end
    if type(options.minimapButtonAngle) ~= "number" or math.abs(options.minimapButtonAngle) > 360 then
        options.minimapButtonAngle = nil
    end
    panel = CreateFrame("Frame")
    panel.name = TITLE
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText(TITLE)
    scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -88)
    scroll:SetPoint("BOTTOMRIGHT", -32, 16)
    content = CreateFrame("Frame", nil, scroll)
    content:SetWidth(610)
    scroll:SetScrollChild(content)
    panel:SetScript("OnShow", Render)
    panel:SetScript("OnSizeChanged", Render)
    panel:SetScript("OnHide", function()
        for _, view in pairs(views) do view:Hide() end
    end)
    category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    if Minimap then button = MakeButton() end
    RefreshButton()
end
