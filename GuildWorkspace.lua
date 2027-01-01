local _, addon = ...
local UI = {}
addon.GuildWorkspace = UI

local sections = { "Overview", "Characters", "Quests", "Crafting", "Materials", "Macros", "Sharing" }
local views, states = {}, {}
local window, options, active, scope, character, popup, queued, rendered
local generation = 0
local observationRevision, equipmentRevision = 0, 0
local EMPTY = {}
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ROW, PAD, GAP = 32, 16, 8
local METER_MAX, RIGHT_INSET = 82, 5

local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end
UI.Plain = Plain

local function ContentLayout(w, h, hasDetail)
    local desktop = w >= 840 and h >= 432
    local content = w - PAD * 2 - (desktop and 160 + GAP or 0)
    return { width = w, height = h, desktop = desktop, content = content,
        split = hasDetail and content >= 600, top = desktop and 78 or 108 }
end

function UI.Layout(width, height, hasDetail)
    return ContentLayout(math.max(1, math.min(940, width - 32)), math.max(1, math.min(650, height - 32)), hasDetail)
end

function UI.Register(id, model) views[id] = model end

function UI.State(id)
    if not states[id] then states[id] = {} end
    return states[id]
end

function UI.Init(saved)
    options = saved
end

function UI.Current() return active end
function UI.Visible() return window ~= nil and window:IsShown() end

local function ObserveScope()
    local nextScope, nextCharacter
    if addon.GuildFinder and addon.GuildFinder.UIContext then nextScope, nextCharacter = addon.GuildFinder.UIContext() end
    if scope == nextScope and character == nextCharacter then return end
    scope, character = nextScope, nextCharacter
    generation = generation + 1
    -- Keep the active view on the screen with fresh state, never a previous
    -- character's selection, clipboard text, or pending confirmation.
    for _, state in pairs(states) do for key in pairs(state) do state[key] = nil end end
    popup = nil
    if window and window.modal then window.modal.input:ClearFocus() end
end

function UI.Context() return scope, character, generation end
function UI.SyncContext() ObserveScope() end
function UI.InvalidatePreview() observationRevision = observationRevision + 1 end
function UI.ObservationRevision() return observationRevision end
function UI.InvalidateEquipment()
    equipmentRevision = equipmentRevision + 1
    UI.InvalidatePreview()
end
function UI.EquipmentRevision() return equipmentRevision end
function UI.SearchVisible()
    return UI.Visible() and not popup and window.searchPage == active and window.query:IsShown()
end
function UI.HasFocusedSearch()
    return UI.SearchVisible() and window.query:HasFocus()
end
function UI.SetQuery(page, value)
    if UI.Visible() and window.searchPage == page then window.query:SetText(value) end
end
function UI.Suspend()
    if UI.Visible() then window:Hide() end
end
function UI.Model(id) return views[id] and views[id](UI.State(id)) or { rows = {} } end
function UI.CurrentModel() return rendered end

local function Text(parent, template, fixed)
    local text = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    if not fixed then addon.WindowLayout.Font(text, template or "GameFontNormal") end
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

local function Button(parent)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetHeight(24)
    return button
end

local function Highlight(parent)
    local hover = parent:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(.62, .82, 1, .11)
end

local function Accent(parent, vertical)
    local mark = parent:CreateTexture(nil, "ARTWORK")
    mark:SetColorTexture(1, .76, .29, 1)
    mark:SetPoint("BOTTOMLEFT")
    if vertical then mark:SetPoint("TOPLEFT") mark:SetWidth(3)
    else mark:SetPoint("BOTTOMRIGHT") mark:SetHeight(2) end
    return mark
end

local function Chip(parent)
    local button = CreateFrame("Button", nil, parent)
    button:SetHeight(23)
    button.fill = button:CreateTexture(nil, "BACKGROUND")
    button.fill:SetAllPoints()
    button.accent = Accent(button)
    button.caption = Text(button, "GameFontHighlight", true)
    button.caption:SetPoint("CENTER")
    button.caption:SetJustifyH("CENTER")
    Highlight(button)
    return button
end

local function Style(button, label, selected, disabled)
    button.caption:SetWidth(0)
    button.caption:SetText(label)
    button.accent:SetShown(selected and not disabled or false)
    if disabled then
        button.fill:SetColorTexture(.10, .13, .15, 1)
        button.caption:SetTextColor(.55, .59, .61)
    elseif selected then
        button.fill:SetColorTexture(.26, .21, .12, 1)
        button.caption:SetTextColor(1, .85, .46)
    else
        button.fill:SetColorTexture(.14, .20, .24, 1)
        button.caption:SetTextColor(.79, .91, 1)
    end
    button:SetEnabled(not disabled)
    return button.caption:GetStringWidth()
end

-- A guild name alone is insufficient to resolve a live portrait.
local units = { "player", "target", "focus", "party1", "party2", "party3", "party4" }
function UI.VisibleUnit(identity)
    if not (Plain(identity, "string") and identity ~= "" and UnitGUID) then return end
    for _, unit in ipairs(units) do
        local ok, guid = pcall(UnitGUID, unit)
        if ok and Plain(guid, "string") and guid == identity then return unit end
    end
end

local function RowIcon(icon, model)
    icon:SetTexCoord(0, 1, 0, 1)
    icon:SetTexture(nil)
    if model.icon then icon:SetTexture(model.icon) return true end
    local unit = model.selfPortrait and "player" or UI.VisibleUnit(model.portraitGUID)
    if unit and SetPortraitTexture and pcall(SetPortraitTexture, icon, unit) then return true end
    local class = model.classID and addon.GuildParties.Class(model.classID)
    local coords = class and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class.file]
    if not coords then return false end
    icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
    icon:SetTexCoord(unpack(coords))
    return true
end

local function NextField(self)
    local target = self.nextField
    if target and target:IsVisible() then
        self:ClearFocus()
        target:SetFocus()
        target:HighlightText()
    end
end

local function FocusOrder()
    local fields = {}
    if popup then
        if window.modal.input:IsShown() then fields[1] = window.modal.input end
    else
        if window.query:IsShown() then fields[1] = window.query end
        for _, list in ipairs({ window.list, window.details }) do
            if list.frame:IsShown() then
                for _, input in ipairs(list.fields or EMPTY) do fields[#fields + 1] = input end
            end
        end
    end
    for i, input in ipairs(fields) do input.nextField = fields[i % #fields + 1] end
end

local function Input(parent)
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    input:SetAutoFocus(false)
    input:SetHeight(23)
    input:SetFontObject("ChatFontNormal")
    input:SetMaxLetters(1024)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() UI.Escape() end)
    input:SetScript("OnTabPressed", NextField)
    input:SetScript("OnHide", function(self) self:ClearFocus() end)
    return input
end

local function HideTip(owner)
    if GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function Tip(owner, model)
    if not (GameTooltip and model) or (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if model.link and GameTooltip.SetHyperlink then
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, model.link)
        if not ok then GameTooltip:SetText(model.title or "") end
    else GameTooltip:SetText(model.title or "") end
    if model.meta and model.meta ~= "" then GameTooltip:AddLine(model.meta, .77, .84, .87, true) end
    if model.right and model.right ~= "" then GameTooltip:AddLine(model.right, .88, .88, .88, true) end
    if model.hint then GameTooltip:AddLine(model.hint, 1, .83, .45, true) end
    GameTooltip:Show()
end

local function Invoke(control)
    ObserveScope()
    if not (control and control.epoch == generation and control.action and not control.disabled) then
        UI.Refresh()
        return
    end
    control.action()
    UI.Draw()
end

local function MakeLine(list)
    local row = CreateFrame("Button", nil, list.content)
    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.primary = Text(row)
    row.primary:SetJustifyV("TOP")
    row.secondary = Text(row, "GameFontHighlightSmall")
    row.secondary:SetJustifyV("TOP")
    row.right = Text(row, "GameFontHighlightSmall")
    row.right:SetJustifyH("RIGHT")
    row.meter = CreateFrame("StatusBar", nil, row)
    row.meter:SetHeight(4)
    row.meter:SetPoint("BOTTOMRIGHT", -RIGHT_INSET, 5)
    row.meter:SetStatusBarTexture(WHITE)
    row.meter:SetStatusBarColor(.57, .40, .87, 1)
    row.meter:SetMinMaxValues(0, 1)
    row.track = row:CreateTexture(nil, "ARTWORK")
    row.track:SetAllPoints(row.meter)
    row.track:SetColorTexture(.19, .23, .27, 1)
    row.secondary:SetTextColor(.74, .81, .84)
    row.right:SetTextColor(.76, .86, .91)
    Highlight(row)
    row.action = Chip(row)
    row.action:SetScript("OnEnter", function(self) Tip(self, row.drawn) end)
    row.action:SetScript("OnLeave", HideTip)
    row.action:SetScript("OnClick", function() Invoke(row.drawn) end)
    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(23, 23)
    row.check:SetPoint("RIGHT", -4, 0)
    row.check:SetScript("OnClick", function() Invoke(row.drawn) end)
    row.check:SetScript("OnEnter", function(self) Tip(self, row.drawn) end)
    row.check:SetScript("OnLeave", HideTip)
    row.minus, row.plus = Button(row), Button(row)
    row.minus:SetText("−")
    row.plus:SetText("+")
    for _, button in ipairs({ row.minus, row.plus }) do button:SetSize(27, 22) end
    row.minus:SetPoint("RIGHT", row, "RIGHT", -72, 0)
    row.plus:SetPoint("RIGHT", row, "RIGHT", -1, 0)
    row.quantity = Input(row)
    row.quantity:SetNumeric(true)
    row.quantity:SetMaxLetters(5)
    row.quantity:SetWidth(37)
    row.quantity:SetPoint("RIGHT", row, "RIGHT", -31, 0)
    row.quantity:SetScript("OnEnterPressed", function(self)
        local model = row.drawn
        local value = tonumber(self:GetText())
        if self:HasFocus() and model and model.setCount and value then
            self:ClearFocus()
            Invoke({ epoch = model.epoch, action = function() model.setCount(value) end, disabled = model.disabled })
        end
    end)
    row.minus:SetScript("OnClick", function()
        Invoke(row.drawn and { epoch = row.drawn.epoch, action = function() row.drawn.step(-1) end })
    end)
    row.plus:SetScript("OnClick", function()
        Invoke(row.drawn and { epoch = row.drawn.epoch, action = function() row.drawn.step(1) end })
    end)
    row:SetScript("OnClick", function() Invoke(row.drawn) end)
    row:SetScript("OnEnter", function(self) Tip(self, self.drawn) end)
    row:SetScript("OnLeave", HideTip)
    row:SetScript("OnHide", function(self) self.drawn = nil HideTip(self) end)
    return row
end

local function AtOffset(offsets, value)
    local low, high = 1, #offsets
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if offsets[middle] <= value then low = middle else high = middle - 1 end
    end
    return low
end

local body, gold = { .92, .94, .95 }, { 1, .81, .38 }
local function Paint(list, position)
    local rows, offsets = list.rows or EMPTY, list.offsets or EMPTY
    local first = AtOffset(offsets, position)
    local shown = 0
    list.fields = {}
    for index = first, #rows do
        local model = rows[index]
        local y = offsets[index]
        if y >= position + list.height then break end
        shown = shown + 1
        local row = list.pool[shown]
        if not row then row = MakeLine(list) list.pool[shown] = row end
        if row.drawn ~= model then
            HideTip(row)
            HideTip(row.check)
            HideTip(row.action)
            if not row.drawn or row.drawn.key ~= model.key then row.quantity:ClearFocus() end
        end
        row.drawn = model
        model.epoch = generation
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetSize(list.width, offsets[index + 1] - y)
        local r, g, b = unpack(model.color or (model.heading or model.selected) and gold or body)
        row.primary:SetTextColor(r, g, b)
        row.primary:SetText(model.title or "")
        row.secondary:SetText(model.meta or "")
        local hasIcon = RowIcon(row.icon, model)
        row.icon:SetPoint("LEFT", 5 + (model.indent or 0), 0)
        row.icon:SetShown(hasIcon)
        local left = (hasIcon and 35 or 6) + (model.indent or 0)
        local buttonWidth = model.button and math.min(math.max(80, list.width * .58),
            math.max(model.buttonWidth or 62, 18 + Style(row.action, model.button, model.buttonSelected,
                model.disabled or not model.action))) or 0
        local duplicateAction = model.title == model.button
        row.primary:SetShown(not duplicateAction)
        row.primary:SetPoint("TOPLEFT", left, model.meta and -2 or model.compact and -6 or -8)
        row.right:SetText(model.right or "")
        local rightWidth = model.right and math.min(list.width * .45, math.max(51, row.right:GetStringWidth() + GAP)) or 7
        local right = model.step and 103 or model.checked ~= nil and 35 or buttonWidth > 0 and buttonWidth + GAP or rightWidth
        local hasMeter = model.meter ~= nil
        row.track:SetShown(hasMeter)
        row.meter:SetShown(hasMeter)
        if hasMeter then
            -- Reserve the full XP column even when the percentage is shorter than the bar.
            local meterWidth = math.min(METER_MAX, math.floor(list.width * .18))
            row.meter:SetWidth(meterWidth)
            row.meter:SetValue(math.max(0, math.min(1, model.meter)))
            right = math.max(rightWidth, meterWidth) + RIGHT_INSET + GAP
        end
        row.primary:SetWidth(math.max(20, list.width - left - right))
        row.primary:SetWordWrap(model.wrap == true and not model.meta)
        local extra = math.max(0, math.ceil(14 * (addon.WindowLayout.scale - 1)))
        row.secondary:SetPoint("TOPLEFT", left, duplicateAction and -8 or -17 - extra)
        row.secondary:SetWidth(math.max(20, list.width - left - right))
        row.secondary:SetWordWrap(model.wrap == true)
        row.right:SetWidth(math.max(1, model.step and 39 or rightWidth))
        row.right:SetShown(model.setCount == nil)
        row.right:ClearAllPoints()
        row.right:SetPoint("RIGHT", model.step and -31 or -RIGHT_INSET, hasMeter and 3 or 0)
        row.action:ClearAllPoints()
        if duplicateAction and not model.meta then row.action:SetPoint("LEFT", 6, 0)
        else row.action:SetPoint("RIGHT", -4, 0) end
        row.action:SetWidth(math.max(1, buttonWidth))
        row.action.caption:SetWidth(math.max(1, buttonWidth - 8))
        row.action:SetShown(model.button ~= nil)
        row.check:SetChecked(model.checked == true)
        row.check:SetEnabled(model.action ~= nil and not model.disabled)
        row.check:SetShown(model.checked ~= nil)
        row.minus:SetShown(model.step ~= nil)
        row.plus:SetShown(model.step ~= nil)
        row.minus:SetEnabled(not model.disabled and not model.atMin)
        row.plus:SetEnabled(not model.disabled and not model.atMax)
        row.quantity:SetShown(model.setCount ~= nil and not model.disabled)
        if model.setCount and not model.disabled then
            if not row.quantity:HasFocus() then row.quantity:SetText(tostring(model.count)) end
            list.fields[#list.fields + 1] = row.quantity
        end
        if model.selected then row.background:SetColorTexture(.31, .25, .12, .85)
        elseif model.heading then row.background:SetColorTexture(.19, .17, .12, .85)
        else row.background:SetColorTexture(.38, .51, .60, index % 2 == 0 and .105 or .035) end
        if model.roles then addon.GuildRoles.Draw(row, model, list.width, Invoke)
        elseif row.roles then row.roles:Hide() end
        if model.trend then addon.CharacterProgress.Draw(row, model.trend, list.width)
        elseif row.graph then row.graph:Hide() end
        row:EnableMouse(true)
        row:Show()
    end
    for i = shown + 1, #list.pool do list.pool[i]:Hide() end
    local firstRow = rows[first]
    if list.anchor then
        -- Detail text often has no key, and a roster entry can disappear.
        -- Save the latest scroll position even while a refresh is queued.
        list.anchor.position = position
        list.anchor.key, list.anchor.offset = firstRow and firstRow.key, firstRow and position - offsets[first] or 0
    end
end

local function ScrollList(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    local list = { frame = scroll, content = content, pool = {}, measure = Text(content) }
    list.measure:SetWordWrap(true)
    list.measure:Hide()
    scroll:HookScript("OnVerticalScroll", function(_, position)
        if not list.binding then Paint(list, position) FocusOrder() end
    end)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local position = math.max(0, math.min(list.range or 0, self:GetVerticalScroll() - delta * ROW * 2))
        self:SetVerticalScroll(position)
    end)
    return list
end

local function BindList(list, rows, x, y, width, height, anchor)
    local scroll, offsets, at = list.frame, {}, 0
    local previous = anchor and anchor.position or 0
    local pos, nearest = previous, math.huge
    rows = rows or EMPTY
    list.binding, list.rows, list.anchor = true, rows, anchor
    list.width, list.height = math.max(1, width - 18), math.max(1, height)
    local extra = math.max(0, math.ceil(14 * (addon.WindowLayout.scale - 1)))
    for i, model in ipairs(rows) do
        offsets[i] = at
        local rowHeight = (model.height or (model.compact and 26 or ROW)) + (model.meta and 2 or 1) * extra
        if model.wrap then
            local text = model.meta or model.title or ""
            local hasIcon = model.icon or model.selfPortrait or model.portraitGUID or model.classID
            local left = (hasIcon and 35 or 6) + (model.indent or 0)
            local right = model.meter ~= nil and METER_MAX + RIGHT_INSET + GAP
                or model.button and 182 or model.checked ~= nil and 35 or model.right and 90 or 7
            local measureWidth = math.max(20, list.width - left - right)
            local measure = list.measure
            measure:SetWidth(measureWidth)
            local template = model.meta and "GameFontHighlightSmall" or "GameFontNormal"
            if measure.measuredFont ~= template then
                measure:SetFontObject(template)
                addon.WindowLayout.Font(measure, template)
                measure.measuredFont = template
            end
            measure:SetText(text)
            local nativeHeight = measure.GetStringHeight and measure:GetStringHeight()
            local estimated = math.ceil(#text * 6 / measureWidth) * 13
            local textHeight = math.min(104 * math.max(1, addon.WindowLayout.scale), math.max(nativeHeight or 0, estimated))
            rowHeight = math.max(rowHeight, textHeight + (model.meta and 20 + extra or 13))
        end
        if anchor and anchor.key and model.key == anchor.key then
            -- Action labels can repeat. Prefer the occurrence closest to the reader.
            local candidate = at + math.min(anchor.offset or 0, rowHeight - 1)
            local distance = math.abs(candidate - previous)
            if distance < nearest then pos, nearest = candidate, distance end
        end
        at = at + rowHeight
    end
    offsets[#rows + 1] = at
    list.offsets, list.range = offsets, math.max(0, at - list.height)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", x, -y)
    scroll:SetSize(list.width, list.height)
    list.content:SetSize(list.width, math.max(1, at))
    if scroll.ScrollBar then scroll.ScrollBar:SetShown(list.range > 0) end
    pos = math.max(0, math.min(list.range, pos))
    if scroll:GetVerticalScroll() ~= pos then scroll:SetVerticalScroll(pos) end
    list.binding = false
    scroll:Show()
    Paint(list, pos)
end

local function Dismiss()
    popup = nil
    if window then window.modal.input:ClearFocus() window.modal:Hide() window.shield:Hide() end
end

function UI.Popup(title, rows, isCurrent)
    if window then window.query:ClearFocus() end
    popup = { title = title, rows = rows, epoch = generation, anchor = {}, isCurrent = isCurrent }
    UI.Draw()
end

function UI.Confirm(title, description, label, accept, isCurrent)
    UI.Popup(title, {
        { title = description, wrap = true },
        { title = label, button = label, action = function() Dismiss() accept() end },
        { title = "Cancel", button = "Cancel", action = Dismiss },
    }, isCurrent)
end

function UI.Copy(title, value)
    if not Plain(value, "string") then return end
    popup = { title = title, copy = value, epoch = generation }
    UI.Draw()
    window.modal.input:SetFocus()
    window.modal.input:HighlightText()
end

function UI.EditText(title, value, label, save)
    popup = { title = title, editable = value or "", epoch = generation, anchor = {} }
    popup.rows = { { title = label, button = label, action = function()
        local entered = popup.editable
        Dismiss()
        save(entered)
    end } }
    UI.Draw()
    window.modal.input:SetFocus()
end

function UI.Picker(title, choices, select, acceptLink)
    local rows = {}
    if window then window.query:ClearFocus() end
    popup = { title = title, choices = rows, epoch = generation, anchor = {}, query = "", acceptLink = acceptLink }
    for i, choice in ipairs(choices) do
        rows[i] = { key = i, title = choice.label, icon = choice.icon, meta = choice.meta,
            link = choice.link, selected = choice.checked, right = choice.checked and "Selected" or nil, disabled = choice.disabled,
            action = function() Dismiss() select(choice.value) end }
    end
    UI.Draw()
end

function UI.PickerLink(link)
    if not (popup and popup.acceptLink and window and window.modal.input:HasFocus()) then return false end
    if popup.acceptLink(link) then Dismiss() UI.Draw() end
    return true
end

-- Use a single reusable model inside the existing modal. No inspection
-- requests, saved character images or changes to the player's equipment.
function UI.PreviewUnit(title, unit, guid, links)
    local function Current()
        if unit == "player" then return true end
        if not guid or UI.VisibleUnit(guid) ~= unit then return false end
        if not _G.UnitIsVisible then return true end
        local ok, visible = pcall(_G.UnitIsVisible,unit)
        return ok and Plain(visible,"boolean") and visible
    end
    local function Unavailable()
        UI.Popup(title, {{title="Model unavailable",meta="Try again with the character nearby and selected.",wrap=true}})
    end
    if not Current() then Unavailable() return end
    local modal = window.modal
    if not modal.actor then
        local ok, actor = pcall(CreateFrame,"DressUpModel",nil,modal)
        if not ok or not actor then ok,actor = pcall(CreateFrame,"PlayerModel",nil,modal) end
        if not ok or not actor then Unavailable() return end
        modal.actor = actor
        actor:SetPoint("TOPLEFT",12,-39)
        actor:SetPoint("BOTTOMRIGHT",-12,12)
        actor:EnableMouse(true)
        actor:SetScript("OnMouseDown",function(self)
            if _G.GetCursorPosition then self.dragX = _G.GetCursorPosition() end
        end)
        actor:SetScript("OnMouseUp",function(self) self.dragX = nil end)
        actor:SetScript("OnUpdate",function(self,elapsed)
            if self.dragX and self.SetFacing then
                local x = _G.GetCursorPosition()
                self.angle,self.dragX = self.angle+(x-self.dragX)*.012,x
                self:SetFacing(self.angle)
            end
            self.check = (self.check or 0)+elapsed
            if self.check > .25 then
                self.check = 0
                if popup and popup.actor and not popup.isCurrent() then Dismiss() end
            end
        end)
        actor:SetScript("OnHide",function(self)
            self.dragX = nil
            if self.ClearModel then self:ClearModel() end
        end)
    end
    local actor = modal.actor
    UI.Popup(title.." · Drag to rotate",{},Current)
    if not popup then return end
    popup.actor = true
    UI.Draw()
    actor.angle = 0
    local ok = pcall(function()
        assert(actor:SetUnit(unit) ~= false)
        if actor.SetFacing then actor:SetFacing(0) end
        if links then
            local shown = 0
            for _,link in ipairs(links) do
                local loaded,result = pcall(actor.TryOn,actor,link)
                if loaded and result ~= false then shown = shown+1 end
            end
            assert(shown > 0)
        end
    end)
    if not ok then
        if links then
            local rows = {{title="Model unavailable",meta="Hover over a shared item for its details."}}
            for _,link in ipairs(links) do
                local name,icon = addon.GuildPresentation.Item(addon.GuildGear.ItemID(link))
                rows[#rows+1] = {title=name,icon=icon,link=link}
            end
            UI.Popup(title,rows)
        else Unavailable() end
    end
end

function UI.InspectTalents(group)
    if active ~= "Characters" then return end
    window.query:ClearFocus()
    popup = { epoch = generation, group = group, choosing = group == 0,
        anchor = {}, selection = UI.State(active).selected }
    UI.Draw()
end

local DrawTalents

local function LevelControls(bar, modal)
    local controls = CreateFrame("Frame", nil, bar)
    controls:SetPoint("TOPLEFT", 0, -30)
    controls.label = Text(controls, "GameFontNormal", true)
    controls.label:SetPoint("TOPLEFT", 2, -5)
    controls.hint = Text(controls, "GameFontHighlightSmall", true)
    local slider = addon.WindowLayout.CreateSlider(controls, 4)
    controls.slider = slider
    slider:ClearAllPoints()
    slider:SetPoint("TOPLEFT", 96, -4)
    slider:SetMinMaxValues(1, 60)
    slider:SetStepsPerPage(1)
    slider:SetScript("OnValueChanged", function(_, value)
        local level = math.floor(value + .5)
        if not popup or not popup.guide or popup.choosing or popup.level == level then return end
        popup.level, popup.tree, popup.anchor = level, nil, {}
        DrawTalents(modal, rendered.detail, modal:GetWidth()-24, modal:GetHeight()-114)
    end)
    local function Step(delta)
        local button = Chip(controls)
        button:SetWidth(22)
        button:SetScript("OnClick", function() slider:SetValue(popup.level + delta) end)
        Style(button, delta < 0 and "-" or "+")
        return button
    end
    controls.minus, controls.plus = Step(-1), Step(1)
    controls.minus:SetPoint("RIGHT", slider, "LEFT", -4, 0)
    controls.plus:SetPoint("LEFT", slider, "RIGHT", 4, 0)
    return controls
end

local function ShowLevel(controls, build, width)
    local stacked = width < 770
    local height = stacked and 50 or 30
    controls:SetSize(width, height)
    controls.slider:SetWidth(stacked and math.max(40, width-124) or 180)
    if controls.slider:GetValue() ~= build.level then controls.slider:SetValue(build.level) end
    controls.label:SetText("Level " .. build.level)
    controls.minus:SetEnabled(build.level > 1)
    controls.plus:SetEnabled(build.level < 60)
    controls.hint:SetPoint("TOPLEFT", stacked and 2 or 314, stacked and -29 or -5)
    controls.hint:SetWidth(stacked and width-4 or width-316)
    controls.hint:SetText(addon.GuildTalentView.LevelHint(build))
    return height
end

local function TalentBar(modal)
    local bar = CreateFrame("Frame", nil, modal)
    modal.talentBar = bar
    bar:SetPoint("TOPLEFT", 12, -36)
    bar:SetHeight(62)
    local function Control(field, value)
        local button = Chip(bar)
        button:SetScript("OnClick", function()
            if not popup or not popup.group then return end
            if field == "group" then
                popup.group, popup.guide, popup.tree, popup.choosing = value, nil, nil, false
            elseif field == "tree" then popup.tree = value
            elseif field == "list" then
                popup.list = not popup.list
                if popup.list and popup.guide then popup.tree = nil end
            elseif field == "guides" then popup.choosing = not popup.choosing end
            popup.anchor = {}
            UI.Draw()
        end)
        return button
    end
    bar.groups = { Control("group",1), Control("group",2) }
    bar.guides = Control("guides")
    bar.toggle = Control("list")
    bar.toggle:SetPoint("TOPRIGHT")
    bar.toggle:SetWidth(72)
    bar.status = Text(bar, "GameFontHighlightSmall")
    bar.status:SetPoint("TOPLEFT", 332, -5)
    bar.level = LevelControls(bar, modal)
    bar.trees, bar.labels = {}, {}
    for i=1,3 do
        bar.trees[i] = Control("tree",i)
        bar.labels[i] = Text(bar)
        bar.labels[i]:SetJustifyH("CENTER")
    end
    return bar
end

local function ChooseGuide(modal, guides, width, height)
    local rows = {}
    for i, guide in ipairs(guides) do
        local distribution = {}
        for tree, points in ipairs(guide.totals) do
            distribution[tree] = addon.GuildPresentation.Build(guide.class, tree).." "..points
        end
        rows[i] = { key=i, title=guide.name, meta=table.concat(distribution, " · "),
            selected=popup.guide == i, action=function()
                popup.guide, popup.choosing, popup.tree, popup.anchor = i, false, nil, {}
                local level = UnitLevel("player")
                popup.level = Plain(level, "number") and level > 0 and math.min(60, level) or 60
            end }
    end
    if modal.talentGrid then modal.talentGrid:Hide() end
    BindList(modal.list, rows, 12, 72, width, height+30, popup.anchor)
end

DrawTalents = function(modal, detail, width, height)
    local view = addon.GuildTalentView
    local talents = detail and detail.talents
    local shared = talents and talents[popup.group]
    if not talents or UI.State(active).selected ~= popup.selection
        or (popup.group ~= 0 and not shared) then Dismiss() return end
    local guide = talents.guides[popup.guide]
    local build = guide or shared
    if (popup.choosing and #talents.guides == 0) or (not popup.choosing and not build) then Dismiss() return end
    local bar = modal.talentBar or TalentBar(modal)
    bar:Show()
    bar:SetWidth(width)
    local compact = width < 410
    local step = compact and 74 or 100
    for index, button in ipairs(bar.groups) do
        button:SetPoint("TOPLEFT", (index-1)*step, 0)
        button:SetWidth(step-6)
        local label = index == 1 and "Primary" or "Secondary"
        if compact then label = "Spec "..index end
        Style(button, label, not popup.choosing and not guide and index == popup.group, not talents[index])
    end
    bar.guides:SetPoint("TOPLEFT", 2*step, 0)
    bar.guides:SetWidth(compact and 84 or 116)
    bar.guides:SetShown(#talents.guides > 0)
    Style(bar.guides, popup.choosing and build and "Back" or "Icy Veins", guide ~= nil or popup.choosing,
        popup.choosing and not build)
    Style(bar.toggle, popup.list and "Tree" or "List")
    bar.toggle:SetShown(not popup.choosing)
    bar.status:SetShown(not popup.choosing and width >= 580)
    bar.level:SetShown(guide ~= nil and not popup.choosing)
    local tabs = popup.list or not view.Wide(width)
    for i=1,3 do
        bar.labels[i]:SetShown(not popup.choosing and not tabs)
        bar.trees[i]:SetShown(not popup.choosing and tabs)
    end
    if popup.choosing then
        local class = addon.GuildPresentation.Class(talents.guides[1].class)
        modal.title:SetText("Icy Veins · "..class.." · Level 60 PvE builds")
        ChooseGuide(modal, talents.guides, width, height)
        return
    end
    local extra = 0
    if guide then
        build = view.AtLevel(guide, popup.level)
        extra = ShowLevel(bar.level, build, width)
        modal.title:SetText("Icy Veins · Level "..build.level.." PvE · "..guide.name)
        bar.status:SetText(shared and (popup.group == 1 and "Compared with Primary" or "Compared with Secondary")
            or (math.max(0, build.level-9) .. " points · Read only"))
    else
        local activeScan = talents.active == popup.group and " · Active at scan" or ""
        modal.title:SetText(detail.title .. " · Talents" .. activeScan)
        bar.status:SetText(("%d points · Read only"):format(build.totals[1]+build.totals[2]+build.totals[3]))
    end
    bar:SetHeight(62 + extra)
    height = height - extra
    local pick = build.pick or build.upcoming
    if not popup.tree and pick then
        popup.tree = pick.tree
        popup.anchor = {key=pick.index, offset=-ROW}
    end
    popup.tree = popup.tree or view.MainTree(build)
    local tabWidth = math.floor(width/3)
    for i=1,3 do
        local label = addon.GuildPresentation.Build(build.class,i).."  "..build.totals[i]
        if tabs then
            local button = bar.trees[i]
            button:SetPoint("TOPLEFT", (i-1)*tabWidth, -32 - extra)
            button:SetSize(tabWidth-2, 27)
            Style(button, label, i == popup.tree)
            button.caption:SetWidth(tabWidth-8)
        else
            local heading = bar.labels[i]
            heading:SetPoint("TOPLEFT", (i-1)*tabWidth, -38 - extra)
            heading:SetWidth(tabWidth)
            heading:SetText(label)
        end
    end
    local compare = guide and shared
    if popup.list then
        if modal.talentGrid then modal.talentGrid:Hide() end
        BindList(modal.list, view.List(build, popup.tree, compare), 12, 102 + extra, width, height, popup.anchor)
    else
        modal.list.frame:Hide()
        view.Draw(modal, build, popup.tree, width, height, Tip, HideTip, compare, 102 + extra)
    end
end

local function DrawPopup(layout)
    local modal = window.modal
    if not popup or popup.epoch ~= generation then modal:Hide() window.shield:Hide() return end
    local width = math.min(590, layout.width - 32)
    local multiline = popup.copy and popup.copy:find("\n", 1, true) ~= nil
    local h = popup.copy and (multiline and math.min(222, layout.height - 40) or 116) or math.min(404, layout.height - 70)
    if popup.group then
        width, h = math.min(904, layout.width - 16), math.min(552, layout.height - 16)
    end
    width, h = addon.WindowLayout.Fit(modal, width, h)
    modal.title:SetWidth(width - 52)
    modal.title:SetText(popup.title or "")
    modal.input:SetShown(popup.copy ~= nil or popup.choices ~= nil or popup.editable ~= nil)
    modal.input:SetMultiLine(popup.editable ~= nil or multiline == true)
    modal.input:SetHeight(multiline and h - 56 or popup.editable ~= nil and 100 or 23)
    modal.input:SetMaxLetters((popup.copy or popup.editable) and 20000 or 1024)
    modal.input:SetWidth(width - 38)
    if modal.actor then modal.actor:SetShown(popup.actor == true) end
    if not popup.group then
        if modal.talentBar then modal.talentBar:Hide() end
        if modal.talentGrid then modal.talentGrid:Hide() end
    end
    if popup.group then
        DrawTalents(modal, rendered.detail, width-24, h-114)
        if not popup then return end
    elseif popup.actor then
        modal.list.frame:Hide()
    elseif popup.copy then
        -- A roster refresh must not clear the user's text selection.
        if modal.input:GetText() ~= popup.copy then modal.input:SetText(popup.copy) end
        modal.list.frame:Hide()
    else
        local rows = popup.rows or popup.choices
        local y = 47
        if popup.editable ~= nil then
            if not modal.input:HasFocus() then modal.input:SetText(popup.editable) end
            y = 149
        elseif popup.choices then
            y = 75
            if not modal.input:HasFocus() then modal.input:SetText(popup.query) end
            local query = popup.query:lower()
            rows = {}
            for _, row in ipairs(popup.choices) do
                if (row.title .. " " .. (row.meta or "")):lower():find(query, 1, true) then rows[#rows + 1] = row end
            end
            if #rows == 0 then rows[1] = { title = "No choices match." } end
        end
        BindList(modal.list, rows, 14, y, width - 28, h - y - 12, popup.anchor)
    end
    window.shield:Show()
    modal:Show()
end

function UI.Close()
    if UI.Visible() then window:Hide() end
end

function UI.Escape()
    if popup then Dismiss()
    elseif rendered and (rendered.detail or rendered.back) and active then
        local state = UI.State(active)
        if rendered.back then rendered.back() else state.returned, state.selected = state.selected, nil end
        UI.Draw()
    else UI.Close() end
end

local function Build()
    window = CreateFrame("Frame", "QuestLoomGuildFinder", UIParent, "BackdropTemplate")
    window:SetPoint("CENTER")
    window:EnableMouse(true)
    window:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    window:SetBackdropColor(.064, .084, .101, 1)
    window:SetBackdropBorderColor(.44, .37, .25, 1)
    local header = addon.DragWindow(window, "Guild", 38, 36)
    addon.WindowLayout.Resizable(window, 430, 350, UI.Draw)
    window.title = Text(header, "GameFontNormalLarge")
    window.portrait = header:CreateTexture(nil, "ARTWORK")
    window.portrait:SetSize(44, 44)
    window.portrait:SetPoint("TOPLEFT", PAD, -13)
    window.title:SetPoint("TOPLEFT", PAD + 54, -15)
    window.title:SetText("Guild Info")
    window.guild = Text(header, "GameFontHighlight")
    window.guild:SetPoint("TOPRIGHT", -7, -16)
    window.guild:SetJustifyH("RIGHT")
    header:SetScript("OnEnter", function(self)
        Tip(self, { title = window.guild:GetText(), meta = window.character:GetText() })
    end)
    header:SetScript("OnLeave", HideTip)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -1)
    close:SetScript("OnClick", UI.Close)
    window.character = Text(window, "GameFontHighlightSmall")
    window.character:SetPoint("TOPLEFT", PAD + 54, -42)
    window.character:SetTextColor(.75, .83, .87)
    window.divider = window:CreateTexture(nil, "ARTWORK")
    window.divider:SetColorTexture(.44, .37, .25, 1)
    window.divider:SetPoint("TOPLEFT", PAD, -70)
    window.divider:SetPoint("TOPRIGHT", -PAD, -70)
    window.divider:SetHeight(1)
    local icons = { "INV_Misc_Book_09", "INV_Misc_Book_11", "INV_Scroll_03",
        "Trade_BlackSmithing", "INV_Fabric_Linen_01",
        "INV_Misc_Note_01", "INV_Letter_15" }
    window.navigation = {}
    for index, id in ipairs(sections) do
        local nav = CreateFrame("Button", nil, window)
        local gap = index >= 7 and 24 or index >= 4 and 12 or 0
        nav:SetPoint("TOPLEFT", PAD, -78 - (index - 1) * 28 - gap)
        nav:SetSize(156, 27)
        nav.icon = nav:CreateTexture(nil, "ARTWORK")
        nav.icon:SetSize(17, 17)
        nav.icon:SetPoint("LEFT", 9, 0)
        nav.icon:SetTexture("Interface\\Icons\\" .. icons[index])
        Highlight(nav)
        nav.background = nav:CreateTexture(nil, "BACKGROUND")
        nav.background:SetAllPoints()
        nav.label = Text(nav)
        nav.label:SetPoint("LEFT", 33, 0)
        nav.label:SetPoint("RIGHT", -2, 0)
        nav.label:SetText(id)
        nav.mark = Accent(nav, true)
        nav:SetScript("OnClick", function() UI.Open(id) end)
        window.navigation[id] = nav
    end
    window.section = Chip(window)
    window.section:SetPoint("TOPLEFT", PAD, -78)
    window.section:SetScript("OnClick", function()
        local choices = {}
        for _, id in ipairs(sections) do choices[#choices + 1] = { label = id, value = id, checked = active == id } end
        UI.Picker("Choose a section", choices, UI.Open)
    end)
    window.heading = Text(window, "GameFontNormalLarge")
    window.query = CreateFrame("EditBox", nil, window, "SearchBoxTemplate")
    window.query:SetAutoFocus(false)
    window.query:SetHeight(23)
    window.query:SetMaxLetters(1024)
    window.query:SetScript("OnEscapePressed", function(self) self:ClearFocus() UI.Escape() end)
    window.query:SetScript("OnHide", function(self) self:ClearFocus() end)
    window.query:HookScript("OnTextChanged", function(self, user)
        if user and not window.detailOnly and window.searchPage then UI.State(window.searchPage).typed = self:GetText() end
    end)
    window.query:SetScript("OnTabPressed", NextField)
    window.query:SetScript("OnEnterPressed", function(self)
        if self:HasFocus() and window.searchPage == active then
            local state = UI.State(active)
            state.query, state.selected, state.returned = self:GetText(), nil, nil
            state.anchor = {}
            UI.Draw()
        end
    end)
    window.toolbar = {}
    window.list = ScrollList(window)
    window.details = ScrollList(window)
    local shield = CreateFrame("Frame", nil, window)
    window.shield = shield
    shield:SetAllPoints()
    shield:SetFrameLevel(window:GetFrameLevel() + 24)
    shield:EnableMouse(true)
    local dim = shield:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, .40)
    shield:Hide()
    local modal = CreateFrame("Frame", nil, window, "BackdropTemplate")
    window.modal = modal
    modal:SetPoint("CENTER")
    modal:SetFrameLevel(window:GetFrameLevel() + 25)
    addon.DragWindow(modal, "GuildDialog", 36, 36)
    addon.WindowLayout.Resizable(modal, 350, 260, UI.Draw)
    modal:EnableMouse(true)
    modal:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    modal:SetBackdropColor(.075, .085, .087, 1)
    modal:SetBackdropBorderColor(.63, .50, .27, 1)
    modal.title = Text(modal, "GameFontNormalLarge")
    modal.title:SetPoint("TOPLEFT", PAD, -12)
    local dismiss = CreateFrame("Button", nil, modal, "UIPanelCloseButton")
    dismiss:SetPoint("TOPRIGHT", -2, -1)
    dismiss:SetScript("OnClick", Dismiss)
    modal.input = Input(modal)
    modal.input:SetPoint("TOPLEFT", 20, -40)
    modal.input:SetScript("OnTextChanged", function(self, user)
        if not (user and popup) then return end
        if popup.copy then self:SetText(popup.copy)
        elseif popup.editable ~= nil then popup.editable = self:GetText()
        elseif popup.choices then popup.query, popup.anchor = self:GetText(), {} UI.Draw() end
    end)
    modal.input:SetScript("OnEnterPressed", function(self) if self:HasFocus() then UI.PickerLink(self:GetText()) end end)
    modal.list = ScrollList(modal)
    modal:Hide()
    window:EnableKeyboard(true)
    if window.SetPropagateKeyboardInput then window:SetPropagateKeyboardInput(true) end
    window:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown and InCombatLockdown() then return end
        local escape = key == "ESCAPE"
        if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not escape) end
        if escape then UI.Escape() end
    end)
    -- Request fresh roster and live profiles while the window is visible.
    -- Navigation redraws the window without restarting this timer.
    local refreshTicker
    window:SetScript("OnShow", function(self)
        if self.SetPropagateKeyboardInput and (not InCombatLockdown or not InCombatLockdown()) then self:SetPropagateKeyboardInput(true) end
        addon.GuildFinder.SetWatching(true)
        if not refreshTicker and C_Timer and C_Timer.NewTicker then
            local ticker
            ticker = C_Timer.NewTicker(30, function()
                if refreshTicker == ticker then addon.GuildFinder.Request() end
            end)
            refreshTicker = ticker
        end
    end)
    window:SetScript("OnHide", function()
        if refreshTicker then
            refreshTicker:Cancel()
            refreshTicker = nil
        end
        Dismiss()
        window.query:ClearFocus()
        addon.GuildFinder.SetWatching(false)
    end)
    window:Hide()
end

-- Keep primary actions in place when the filter shelf opens.
function UI.Controls(model, state)
    local main, filters, labels = {}, {}, {}
    for _, control in ipairs(model.controls or EMPTY) do
        if control.filter then
            filters[#filters + 1] = control
            if control.selected then labels[#labels + 1] = control.label end
        else main[#main + 1] = control end
    end
    if #filters > 0 then
        main[#main + 1] = { label = (state.filtersOpen and "Hide filters" or "Filters") ..
            (#labels > 0 and " (" .. #labels .. ")" or ""), selected = state.filtersOpen or #labels > 0,
            hint = #labels > 0 and table.concat(labels, " · ") or "Narrow the results or clear your filters.",
            action = function() state.filtersOpen = not state.filtersOpen end }
        if state.filtersOpen then
            filters[1].newLine = true
            for _, filter in ipairs(filters) do main[#main + 1] = filter end
        end
    end
    return main
end

local function Toolbar(controls, left, top, width)
    local x, y = left, top
    for i, control in ipairs(controls) do
        local button = window.toolbar[i]
        if not button then
            button = Chip(window)
            button:SetScript("OnClick", function(self) Invoke(self.control) end)
            button:SetScript("OnEnter", function(self)
                if self.control and self.control.hint then Tip(self, { title = self.control.label, hint = self.control.hint }) end
            end)
            button:SetScript("OnLeave", HideTip)
            window.toolbar[i] = button
        end
        control.epoch = generation
        button.control = control
        local measured = Style(button, control.label, control.selected, control.disabled)
        local w = math.min(width, math.max(65, math.ceil(measured) + 23))
        if x > left and (control.newLine or x + w > left + width) then x, y = left, y + 27 end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", x, -y)
        button:SetWidth(w)
        button.caption:SetWidth(w - 8)
        button:Show()
        x = x + w + GAP
    end
    for i = #controls + 1, #window.toolbar do window.toolbar[i]:Hide() end
    return #controls > 0 and y + 29 or top
end

function UI.Draw()
    if not UI.Visible() then return end
    ObserveScope()
    if popup and popup.isCurrent and not popup.isCurrent() then Dismiss() end
    local state = UI.State(active)
    local model = UI.Model(active)
    rendered = model
    if not state.selected and state.returned then
        for _, row in ipairs(model.rows or EMPTY) do if row.key == state.returned then row.selected = true end end
    end
    local size = UI.Layout(UIParent:GetWidth(), UIParent:GetHeight(), model.detail ~= nil)
    local w, h = addon.WindowLayout.Fit(window, size.width, size.height)
    if w ~= size.width or h ~= size.height then size = ContentLayout(w, h, model.detail ~= nil) end
    local finder = addon.GuildFinder
    local guild = finder.Status()
    local own = finder.Header and finder.Header() or nil
    if not window.portraitGUID or window.portraitGUID ~= character then
        local shown = RowIcon(window.portrait, { selfPortrait = true })
        window.portrait:SetShown(shown)
        window.portraitGUID = shown and character
    end
    window.guild:SetWidth(math.max(40, size.width - 300))
    window.guild:SetText(guild or "")
    window.character:SetWidth(math.max(35, size.width - 96))
    window.character:SetText(own or "")
    for _, id in ipairs(sections) do
        local nav, selected = window.navigation[id], id == active
        nav:SetShown(size.desktop)
        nav.mark:SetShown(selected)
        nav.background:SetColorTexture(.33, .27, .10, selected and .77 or 0)
        nav.label:SetTextColor(unpack(selected and gold or body))
        nav.icon:SetAlpha(selected and 1 or .78)
    end
    window.section:SetWidth(math.min(245, size.content))
    Style(window.section, "Section · " .. active, true)
    window.section:SetShown(not size.desktop)
    local x = PAD + (size.desktop and 168 or 0)
    window.detailOnly = model.detail ~= nil and not size.split
    window.heading:SetPoint("TOPLEFT", x, -size.top)
    window.heading:SetWidth(size.content)
    window.heading:SetText(window.detailOnly and model.detail.title or model.title or active)
    local y = size.top + 28
    local controls = {}
    if window.detailOnly then
        controls[1] = { label = "Back to results", action = UI.Escape }
    else
        if window.searchPage ~= active then window.query:ClearFocus() end
        if model.search then
            window.query:ClearAllPoints()
            local inline = size.content >= 510
            local searchWidth = math.max(1, math.min(400, inline and size.content * .55 or size.content - 12))
            if inline then window.heading:SetWidth(size.content - searchWidth - 22) end
            window.query:SetPoint("TOPRIGHT", -PAD - 5, inline and -size.top or -y)
            window.query:SetWidth(searchWidth)
            if window.searchPage ~= active or not window.query:HasFocus() then
                window.query:SetText(state.typed or state.query or "")
            end
            window.query.tooltip = model.search
            if window.query.Instructions then window.query.Instructions:SetText(model.search) end
            if not inline then y = y + 27 end
        end
        controls = UI.Controls(model, state)
    end
    window.searchPage = model.search and not window.detailOnly and active or nil
    window.query:SetShown(window.searchPage ~= nil)
    y = Toolbar(controls, x, y, size.content)
    if model.alignment and not window.detailOnly then
        y = y + addon.GuildAlignment.Draw(window, model.alignment, x, y, size.content, size.height - y - PAD, generation, Invoke)
    elseif window.alignment then
        window.alignment:Hide()
    end
    local height = size.height - y - PAD
    local subtitle = model.detail and model.detail.title
    if model.detail and (not state.detailAnchor or state.detailAnchor.selection ~= state.selected) then
        state.detailAnchor = { selection = state.selected }
    end
    if window.detailOnly then
        window.details.frame:Hide()
        BindList(window.list, model.detail.rows, x, y, size.content, height, state.detailAnchor)
    elseif size.split then
        local left = math.floor((size.content - GAP) * .44)
        local detailRows = { { key = "detail-title", title = subtitle or "Details", wrap = true } }
        for _, row in ipairs(model.detail.rows or EMPTY) do detailRows[#detailRows + 1] = row end
        state.anchor = state.anchor or {}
        BindList(window.list, model.rows, x, y, left, height, state.anchor)
        BindList(window.details, detailRows, x + left + GAP, y, size.content - left - GAP, height, state.detailAnchor)
    else
        window.details.frame:Hide()
        state.anchor = state.anchor or {}
        BindList(window.list, model.rows, x, y, size.content, height, state.anchor)
    end
    DrawPopup(size)
    FocusOrder()
end

function UI.Refresh()
    if not UI.Visible() or queued then return end
    queued = true
    C_Timer.After(.12, function()
        queued = nil
        UI.Draw()
    end)
end

function UI.Open(id, fromConfig)
    ObserveScope()
    local first = not UI.Visible()
    if not window then Build() end
    local savedView = options and options.guildView
    if first and not id and savedView == "My Characters" then
        savedView = "Characters"
        UI.State(savedView).mine = true
    end
    if first then window:SetFrameStrata(fromConfig == true and "FULLSCREEN_DIALOG" or "DIALOG") end
    if fromConfig == true then window:SetFrameStrata("FULLSCREEN_DIALOG") end
    -- Direct links can open tools that are no longer navigation destinations.
    if savedView == "Loot" or savedView == "Reputation" then savedView = "Overview" end
    local nextView = views[id] and id or (not first and active) or (views[savedView] and savedView) or "Overview"
    if first or nextView ~= active then UI.InvalidatePreview() end
    active = nextView
    if options then options.guildView = active end
    popup = nil
    window:Show()
    if first then addon.GuildFinder.Request() end
    UI.Draw()
end

function UI.Clear(state, defaults)
    for key in pairs(state) do state[key] = nil end
    for key, value in pairs(defaults or EMPTY) do state[key] = value end
    if window and window.searchPage and states[window.searchPage] == state then window.query:SetText(state.query or "") end
end
