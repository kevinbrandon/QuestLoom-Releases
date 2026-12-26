local _, addon = ...
local Picker = {}
addon.QuestSayPicker = Picker

local WIDTH, GAP = 368, 10
local HEADER, FOOTER = 32, 34
local LIST_TOP, LIST_BOTTOM = HEADER + 25, FOOTER + 7
local LIST_LEFT, LIST_RIGHT, ROW_PADDING = 16, 30, 7
local DEFAULT_FADE_DELAY, MAX_FADE_DELAY, FADE_DURATION = 15, 60, .5
local panel, options, onTimeout
Picker.FadeDelays = { 5, 10, DEFAULT_FADE_DELAY, 20, 30, MAX_FADE_DELAY, 0 }

local function Number(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
end

local function ValidFadeDelay(value)
    return Number(value) and value >= 0 and value <= MAX_FADE_DELAY
end

function Picker.Init(saved, timeout)
    options, onTimeout = saved, timeout
end

function Picker.GetFadeDelay()
    local delay = options and options.sayPickerFadeDelay
    return ValidFadeDelay(delay) and delay or DEFAULT_FADE_DELAY
end

local function ResetFade(frame)
    frame.idleElapsed = 0
    if frame:GetAlpha() ~= 1 then frame:SetAlpha(1) end
end

function Picker.SetFadeDelay(delay)
    if not options or not ValidFadeDelay(delay) then return end
    options.sayPickerFadeDelay = delay
    if panel and panel:IsShown() then ResetFade(panel) end
end

local function Position()
    if panel.dragHeader.detached then return end
    local rootWidth, rootHeight = UIParent:GetSize()
    local x, y = GAP, rootHeight * .4
    local player = _G.PlayerFrame
    if player and not (player.IsForbidden and player:IsForbidden()) and player:IsVisible() then
        local left, bottom, width, height = player:GetRect()
        local scale, rootScale = player:GetEffectiveScale(), UIParent:GetEffectiveScale()
        local rootLeft, rootBottom = UIParent:GetLeft(), UIParent:GetBottom()
        if Number(left) and Number(bottom) and Number(width) and Number(height) and Number(scale)
            and Number(rootScale) and rootScale > 0 and Number(rootLeft) and Number(rootBottom) then
            local ratio = scale / rootScale
            local right = (left + width) * ratio - rootLeft
            local top = (bottom + height) * ratio - rootBottom
            left, bottom = left * ratio - rootLeft, bottom * ratio - rootBottom
            local panelWidth, panelHeight = panel:GetSize()
            y = (top + bottom) / 2
            if rootWidth - right >= panelWidth + GAP then
                x = right + GAP
            elseif left >= panelWidth + GAP then
                x = left - panelWidth - GAP
            else
                x = (left + right - panelWidth) / 2
                y = rootHeight - top >= bottom and top + GAP + panelHeight / 2 or bottom - GAP - panelHeight / 2
            end
        end
    end
    if panel.anchorX == x and panel.anchorY == y then return end
    panel.anchorX, panel.anchorY = x, y
    panel:ClearAllPoints()
    -- Screen coordinates let the panel follow the secure player frame without anchoring to it.
    panel:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x, y)
end

local function Build()
    panel = CreateFrame("Frame", "QuestLoomSayPicker", UIParent, "BackdropTemplate")
    panel:Hide()
    panel:SetFrameStrata("HIGH")
    panel.dragHeader = addon.DragWindow(panel, "SayPicker", HEADER, 0, function()
        panel.anchorX, panel.anchorY = nil, nil
        Position()
    end)
    addon.WindowLayout.Resizable(panel, 240, 142, Picker.Layout)
    panel:EnableMouse(true)
    panel:SetBackdrop({
        bgFile = "Interface\\FrameGeneral\\UI-Background-Rock",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
        tile = true, tileEdge = true, tileSize = 64, edgeSize = 22,
        insets = { left = 7, right = 7, top = 7, bottom = 7 },
    })
    panel:SetBackdropColor(.55, .42, .29)
    panel.rows = {}

    local paper = panel:CreateTexture(nil, "BORDER")
    paper:SetPoint("TOPLEFT", 10, -HEADER)
    paper:SetPoint("BOTTOMRIGHT", -10, FOOTER)
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestBG-Parchment") then
        paper:SetAtlas("QuestBG-Parchment", false)
    else
        paper:SetColorTexture(.91, .77, .55)
    end

    local skip = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    skip:SetPoint("BOTTOMRIGHT", -20, 7)
    skip:SetSize(64, 22)
    skip:SetScript("OnClick", function() panel.dismiss(panel.entry) end)
    panel.skip = skip

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    addon.WindowLayout.Font(title, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 17, -6)
    title:SetPoint("TOPRIGHT", -17, -6)
    title:SetJustifyH("CENTER")
    title:SetWordWrap(false)
    panel.title = title
    local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    addon.WindowLayout.Font(hint, "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", LIST_LEFT + ROW_PADDING, -HEADER - 8)
    hint:SetPoint("TOPRIGHT", -LIST_RIGHT, -HEADER - 8)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    hint:SetTextColor(.34, .21, .09)
    hint:SetShadowColor(0, 0, 0, 0)
    panel.hint = hint

    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", LIST_LEFT, -LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", -LIST_RIGHT, LIST_BOTTOM)
    local content = CreateFrame("Frame", nil, scroll)
    scroll:SetScrollChild(content)
    panel.scroll, panel.content = scroll, content
    local elapsed = 0
    panel:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        if elapsed >= .15 then
            elapsed = 0
            Position()
        end
        local delay = Picker.GetFadeDelay()
        if delay == 0 then return end
        if self.dragHeader.moving or self:IsMouseOver() then
            ResetFade(self)
            return
        end
        self.idleElapsed = self.idleElapsed + delta
        if self.idleElapsed <= delay then return end
        local progress = math.min(1, (self.idleElapsed - delay) / FADE_DURATION)
        self:SetAlpha(1 - progress)
        if progress == 1 then
            self:Hide()
            if onTimeout then onTimeout(self.entry) end
        end
    end)
end

local function Row(index)
    local row = panel.rows[index]
    if row then return row end
    row = CreateFrame("Button", nil, panel.content)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function() panel.choose(panel.entry, index) end)
    local text = row:CreateFontString(nil, "OVERLAY", "QuestFontLeft")
    addon.WindowLayout.Font(text, "QuestFontLeft")
    text:SetPoint("LEFT", ROW_PADDING, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    text:SetSpacing(2)
    text:SetTextColor(.19, .11, .05)
    row.text = text
    panel.rows[index] = row
    return row
end

function Picker.Layout()
    local entry = panel.entry
    if not entry then return end
    local width = math.min(panel.dragHeader.customWidth or WIDTH, UIParent:GetWidth() - 2 * GAP)
    panel.title:SetText(entry.title)
    panel.skip:SetText(entry.example and "Close" or "Skip")
    local contentWidth = width - LIST_LEFT - LIST_RIGHT
    local total = 0
    panel.content:SetWidth(contentWidth)
    for index, choice in ipairs(entry.choices) do
        local row = Row(index)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -total)
        row:SetWidth(contentWidth)
        row.text:SetWidth(contentWidth - 2 * ROW_PADDING)
        row.text:SetText(choice.text)
        row:SetHeight(math.max(25, row.text:GetStringHeight() + 2 * ROW_PADDING))
        total = total + row:GetHeight()
        row:Show()
    end
    for index = #entry.choices + 1, #panel.rows do panel.rows[index]:Hide() end
    panel.content:SetHeight(total)
    addon.WindowLayout.Fit(panel, width, LIST_TOP + LIST_BOTTOM + math.min(total, math.max(96, UIParent:GetHeight() * .45)))
    Position()
end

function Picker.Show(entry, count, choose, dismiss, restart)
    if not panel then Build() end
    local newEntry = panel.entry ~= entry
    if newEntry or restart or not panel:IsShown() then ResetFade(panel) end
    panel.entry, panel.choose, panel.dismiss = entry, choose, dismiss
    Picker.Layout()
    if newEntry then panel.scroll:SetVerticalScroll(0) end
    local waiting = count - (entry.example and 0 or 1)
    panel.hint:SetText(waiting > 0 and ("Choose a line for /say · " .. waiting .. " waiting") or "Choose a line for /say")
    panel:Show()
end

function Picker.Hide()
    if not panel then return end
    panel.entry, panel.choose, panel.dismiss = nil, nil, nil
    panel:Hide()
end
