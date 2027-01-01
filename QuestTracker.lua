local _, addon = ...
local QuestLoomRouter = addon.Router
local Tracker = {}
addon.Tracker = Tracker
_G.BINDING_NAME_QUESTLOOM_TOGGLE_HEADER_MAP = "Toggle QuestLoom header map"

local options, panel, returnButton, nativeTracker, hidNative
local nativeAlphaBeforeMask, visibilityQueued
local GetDungeonFocus, routeDungeonFocus
local refreshQueued, rangeTicker, layoutGesture, QueueRefresh
local routeStops, routePriorities = {}, {}
local travelPlan
local partyPortraitVersion, partyRosterVersion = {}, 0
local waypointDistances, routedDistances, objectiveProximity
local itemsPanel, bankOnly, reviewPanel, appearancePanel
local inspector, inspectActions
local sharedWith, requireAll = {}, false
local selectedLocations = {}
local OTHER_LOCATION = "other"
local questDisclosures, bankDisclosures = {}, {}
local WIDTH, TITLE_HEIGHT, LIST_OFFSET = 286, 34, 115
local FOOTER = 15
local MIN_WIDTH, MIN_HEIGHT = 268, LIST_OFFSET + 64
local QUEST_TITLE_INSET, QUEST_DETAIL_INSET = 24, 42
local QUEST_USE_ICON_SIZE, QUEST_RIGHT_INSET = 32, 4
local NEARBY_RANGES = { 250, 500, 750, 1000, 1500, 2000, 3000, 5000 }
local DEFAULT_NEARBY_RANGE = 1000
local DETAIL_RANGE = { default = 100, maximum = 500, step = 5 }
local BAG_AUCTION_MINIMUMS = { 0, 10, 20, 25, 30, 50, 75, 100, 200, 500 }
local METERS_PER_YARD = 0.9144
local IDLE_FADE = { delay = 3, duration = 0.5, alpha = 0.25 }
local ReadyPulse = { duration = 3 }
local PARTY_PORTRAIT_SIZE, PARTY_ROW_GAP, PARTY_MEMBER_GAP = 15, 3, 10
local DEFAULT_BACKGROUND = { r = 0.06, g = 0.10, b = 0.10, opacity = 0 }
local THEME_NAME_LENGTH, THEME_NAME_BYTES = 24, 96
local COLOR_ROLES = {
    { "background", "Background" }, { "accent", "Accent and next stop" },
    { "quest", "Quest titles" }, { "text", "Main text" }, { "detail", "Secondary text" },
    { "levelLine", "Show estimated level-up line" },
    { "complete", "Completed objectives" }, { "pickup", "Pickup notices" }, { "possible", "Possible pickups" },
}
local DEFAULT_PALETTE = {
    levelLine = { 0.10, 0.55, 1 },
    accent = { 1, 206 / 255, 56 / 255 }, quest = { 1, 0.84, 0.50 }, text = { 0.93, 0.95, 0.94 },
    detail = { 0.71, 0.82, 0.80 }, complete = { 0, 227 / 255, 5 / 255 },
    pickup = { 1, 0.78, 0.42 }, possible = { 0.85, 0.72, 1 },
}
local THEMES = {
    { name = "QuestLoom", background = DEFAULT_BACKGROUND, palette = DEFAULT_PALETTE },
    { name = "Hearthlight", background = { r = 0.12, g = 0.075, b = 0.055, opacity = 73 }, palette = {
        levelLine = DEFAULT_PALETTE.levelLine,
        accent = { 1, 0.71, 0.47 }, quest = { 1, 0.88, 0.66 }, text = { 0.99, 0.95, 0.88 },
        detail = { 0.82, 0.75, 0.68 }, complete = { 0.67, 0.88, 0.66 },
        pickup = { 1, 0.79, 0.43 }, possible = { 0.75, 0.81, 1 },
    } },
    { name = "Moonlit", background = { r = 0.055, g = 0.065, b = 0.14, opacity = 76 }, palette = {
        levelLine = DEFAULT_PALETTE.levelLine,
        accent = { 0.68, 0.83, 1 }, quest = { 0.88, 0.82, 1 }, text = { 0.93, 0.95, 1 },
        detail = { 0.68, 0.75, 0.88 }, complete = { 0.56, 0.91, 0.83 },
        pickup = { 1, 0.79, 0.52 }, possible = { 0.91, 0.68, 0.95 },
    } },
}
local SORT_CHOICES = {
    { id = "log", label = "Quest log order", short = "Quest log",
        description = "Follows the order of accepted quests in your quest log." },
    { id = "route", label = "Route order", short = "Route",
        description = "Plans several stops ahead to reduce travel. Favors nearby turn-ins and fits pickups along the way." },
    { id = "distance", label = "Nearest first", short = "Nearest",
        description = "Puts the closest quest waypoints first, even if the whole trip takes longer." },
    { id = "xp", label = "XP per minute", short = "XP/min",
        description = "Compares quest and kill XP with the time to travel, finish objectives and turn in several quests." },
    { id = "gold", label = "Gold per hour", short = "Gold/hr",
        description = "Ranks quests by net gold per hour. Adds cash and the vendor value of rewards, then subtracts quest costs and flight fares." },
    { id = "items", label = "Quest item turn-ins", short = "Items",
        description = "Prioritizes deliveries from your bags, then quests you can finish with a bank pickup. Uses your last personal bank scan." },
    { id = "difficulty", label = "Easiest first", short = "Difficulty",
        description = "Ready hand-ins first, then grey, green, yellow, orange and red. Within each color, favors solo work over groups, elites and bosses. Compares enemy levels, remaining counts and known drop chances." },
    { id = "region", label = "Regional progression", short = "Regional",
        description = "Finish nearby camps before moving toward distant hubs and the next zone. Put this first to keep turn-in priorities local." },
    { id = "teammates", label = "Most teammates", short = "Teammates",
        description = "Puts quests shared by the most party members first. Ties follow quest log order." },
}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function BackgroundValue(value, maxValue, default)
    if not Readable(value) or type(value) ~= "number" or value ~= value then return default end
    return math.max(0, math.min(maxValue, value))
end

local function NormalizeBackground(saved)
    saved = type(saved) == "table" and saved or {}
    return {
        r = BackgroundValue(saved.r, 1, DEFAULT_BACKGROUND.r),
        g = BackgroundValue(saved.g, 1, DEFAULT_BACKGROUND.g),
        b = BackgroundValue(saved.b, 1, DEFAULT_BACKGROUND.b),
        opacity = math.floor(BackgroundValue(saved.opacity, 100, DEFAULT_BACKGROUND.opacity) + 0.5),
    }
end

local function NormalizePalette(saved)
    local palette = {}
    for role, defaults in pairs(DEFAULT_PALETTE) do
        local color = type(saved) == "table" and saved[role]
        color = type(color) == "table" and color or defaults
        palette[role] = {
            BackgroundValue(color[1], 1, defaults[1]), BackgroundValue(color[2], 1, defaults[2]),
            BackgroundValue(color[3], 1, defaults[3]),
        }
    end
    return palette
end

local function ThemeRGB(role, glow)
    local bg = options.trackerBackground
    if role == "background" then return bg.r, bg.g, bg.b end
    local color = options.trackerPalette[role]
    if glow then
        return color[1] + (1 - color[1]) * glow, color[2] + (1 - color[2]) * glow,
            color[3] + (1 - color[3]) * glow
    end
    return color[1], color[2], color[3]
end

local function ColorCode(role, glow)
    local r, g, b = ThemeRGB(role, glow)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function TextColor(widget, role)
    widget:SetTextColor(ThemeRGB(role))
end

local difficultyColors = {
    grey = { key = "trivial", .5, .5, .5 }, green = { key = "standard", .25, .75, .25 },
    yellow = { key = "difficult", 1, 1, 0 }, orange = { key = "verydifficult", 1, .5, .25 },
    red = { key = "impossible", 1, .1, .1 },
}

local function QuestTitleColor(widget, band, fallback)
    local style = difficultyColors[band]
    if not style then TextColor(widget, fallback) return end
    local palette = _G.QuestDifficultyColors or _G.QuestDifficultyColor
    local color = type(palette) == "table" and palette[style.key]
    if color then widget:SetTextColor(color.r, color.g, color.b)
    else widget:SetTextColor(style[1], style[2], style[3]) end
end

local function ThemeText(widget, role)
    panel.themedText[widget] = role
    TextColor(widget, role)
end

local function TextureColor(texture, role, alpha)
    local r, g, b = ThemeRGB(role)
    texture:SetColorTexture(r, g, b, alpha)
end

local function SetTrackerAlpha(self, alpha)
    if self.trackerAlpha ~= alpha then
        self.trackerAlpha = alpha
        self:SetAlpha(alpha)
    end
end

local function ResetIdleFade(self)
    self.fadeElapsed, self.detailsElapsed = 0, 0
    SetTrackerAlpha(self, 1)
end

local UpdateIdleFade

local function HasPendingRemoteDetails(self)
    return not options.trackerCollapsed and not bankOnly and next(self.remoteOpen) ~= nil
end

local function SyncIdleUpdates()
    local update = panel.questHover ~= nil or options.trackerFadeOnIdle == true
        or next(panel.readyPulses) ~= nil or HasPendingRemoteDetails(panel) == true
    if update ~= panel.idleUpdates then
        panel.idleUpdates = update
        panel:SetScript("OnUpdate", update and UpdateIdleFade or nil)
    end
end

function ReadyPulse.Observe(snapshot)
    local previous, readiness = panel.questReadiness, {}
    local reveal
    for _, quest in ipairs(addon.PartyProgress.ActiveQuests(snapshot)) do
        local id = quest.id
        local ready = C_QuestLog.IsComplete(id)
        if Readable(ready) and type(ready) == "boolean" then
            readiness[id] = ready
            if ready and previous[id] == false and panel:IsShown() then
                panel.readyPulses[id], reveal = 0, true
            end
        else
            readiness[id] = previous[id]
        end
    end
    panel.questReadiness = readiness
    for id in pairs(panel.readyPulses) do
        if not readiness[id] then panel.readyPulses[id] = nil end
    end
    if reveal then
        panel.fadeElapsed = 0
        SetTrackerAlpha(panel, 1)
    end
    SyncIdleUpdates()
end

function ReadyPulse.Draw(row, elapsed)
    local glow = elapsed and 0.4 * (1 - math.cos(elapsed * 2 * math.pi))
    if row.readyPrefix then
        row.header.label:SetText(row.readyPrefix .. ColorCode("complete", glow) .. row.readySuffix)
    elseif row.readyObjective then
        row.readyObjective:SetTextColor(ThemeRGB("complete", glow))
    else
        return
    end
    row.readyPulsing = elapsed ~= nil
end

function Tracker.RouteOptions()
    return addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
end

function Tracker.RouteLocked()
    if addon.PartyPlan and addon.PartyPlan.LeaderOptions and addon.PartyPlan.LeaderOptions() then
        return Tracker.partyRouteLock ~= nil
    end
    return Tracker.routeLock ~= nil
end

function Tracker.CanChangeRoute()
    return not addon.PartyPlan or addon.PartyPlan.CanEdit()
end

function Tracker.CanChangeStrategies()
    local plan = addon.PartyPlan
    return Tracker.CanChangeRoute() or (plan and plan.CanCollaborate and plan.CanCollaborate()) or false
end

function Tracker.PartyAreas()
    -- A leader's temporary map preview must not redirect party proposals.
    if not options.trackerAllAreas and not GetDungeonFocus() then
        local area = Tracker.LiveArea()
        if area then return { [area] = true } end
    end
    return {}
end

function Tracker.LiveArea()
    local locations = addon.QuestieLocations
    if not locations then return end
    local active = addon.DungeonRun and addon.DungeonRun.CurrentKey()
    if active then return active end
    if IsInInstance and IsInInstance() then
        if locations.CurrentDungeon then return locations.CurrentDungeon() end
        return
    end
    if C_Map and C_Map.GetBestMapForUnit and locations.RegionMap then
        return locations.RegionMap(C_Map.GetBestMapForUnit("player"))
    end
end

function Tracker.UpdateArea()
    local area = Tracker.LiveArea()
    if area == panel.currentArea then return end
    panel.currentArea, panel.watchDirty = area, true
    panel.localQuestPOIs = nil
    if area and selectedLocations[area] then
        selectedLocations, options.trackerAllAreas = {}, false
        panel.scroll:SetVerticalScroll(0)
    end
end

function Tracker.Previewing()
    return not bankOnly and not GetDungeonFocus() and not Tracker.RouteOptions().areas
        and next(selectedLocations) ~= nil and panel.currentArea ~= nil
end

function Tracker.RouteControl(item, permission)
    if item and item.SetEnabled then item:SetEnabled(permission or Tracker.CanChangeRoute) end
    return item
end

local function IsMouseOverQuestRow(row)
    return row:IsShown() and row:IsMouseOver() and panel.scroll:IsMouseOver()
end

local function EnterQuestRow(row)
    local id = row.header.questID
    if not id or row.header.partyOnly or layoutGesture or panel.dragging or not IsMouseOverQuestRow(row) then return end
    local previous = panel.questHover
    if previous and previous.row == row and previous.questID == id then return end
    panel.questHover = { row = row, questID = id }
    SyncIdleUpdates()
    if not row.detailsExpanded or (previous and previous.row.previewExpanded) then QueueRefresh() end
end

UpdateIdleFade = function(self, elapsed)
    if next(self.readyPulses) then
        for id, time in pairs(self.readyPulses) do
            time = time + elapsed
            self.readyPulses[id] = time < ReadyPulse.duration and time or nil
        end
        if not options.trackerCollapsed then
            for _, row in ipairs(self.rows) do
                local pulse = self.readyPulses[row.header.questID]
                if row:IsShown() and (pulse or row.readyPulsing) then ReadyPulse.Draw(row, pulse) end
            end
        end
        if not next(self.readyPulses) then SyncIdleUpdates() end
    end
    local hover = self.questHover
    if hover and not self.dragging and (hover.row.header.questID ~= hover.questID or not IsMouseOverQuestRow(hover.row)) then
        self.questHover = nil
        if hover.row.previewExpanded then QueueRefresh() end
        SyncIdleUpdates()
    end
    if layoutGesture or self:IsMouseOver() or (self.lootDrawer and self.lootDrawer:IsMouseOver())
        or (appearancePanel and appearancePanel:IsShown()) then
        ResetIdleFade(self)
        return
    end
    if HasPendingRemoteDetails(self) then
        self.detailsElapsed = self.detailsElapsed + elapsed
        if self.detailsElapsed >= IDLE_FADE.delay then
            for id, state in pairs(self.remoteOpen) do
                state.grace, self.remoteOpen[id] = nil, nil
            end
            self.detailsElapsed = 0
            QueueRefresh()
            SyncIdleUpdates()
        end
    end
    if options.trackerFadeOnIdle then
        local fadeDuration = next(self.readyPulses) and 0 or IDLE_FADE.duration
        self.fadeElapsed = math.min(self.fadeElapsed + elapsed, IDLE_FADE.delay + fadeDuration)
        local progress = math.max(0, (self.fadeElapsed - IDLE_FADE.delay) / IDLE_FADE.duration)
        SetTrackerAlpha(self, 1 - (1 - IDLE_FADE.alpha) * progress)
    end
end

local function SetDetailRadius(meters)
    options.trackerDetailRangeMeters = meters
    panel.detailRadiusSq = meters > 0 and (meters / METERS_PER_YARD) ^ 2 or nil
    for _, state in pairs(panel.detailStates) do
        state.near, state.expanded, state.grace = nil, nil, nil
    end
    panel.detailsElapsed = 0
end

local function WithinDetailRange(distanceSq)
    return distanceSq ~= nil and distanceSq <= panel.detailRadiusSq
end

local function NearestDetailDistance(id)
    local candidate = waypointDistances and waypointDistances[id]
    local routed = routedDistances and routedDistances[id]
    local sweep = objectiveProximity and objectiveProximity[id]
    local distance = candidate and routed and math.min(candidate, routed) or candidate or routed
    return distance and sweep and math.min(distance, sweep) or distance or sweep
end

local function DetailDistance(id, pickup, currentObjective, native, readNative)
    local distance = NearestDetailDistance(id)
    -- The game's objective can be near even when our chosen marker is farther
    -- away (for example when the route targets another spawn in the same area).
    if not pickup and (distance == nil or (currentObjective and not WithinDetailRange(distance))) then
        if not native and readNative then native = addon.PartyProgress.QuestDistanceSq(id) end
        if native and (not distance or native < distance) then return native end
    end
    return distance
end

local function QuestDetailsExpanded(id, distanceSq, complete, hasBankItems)
    if bankOnly then return bankDisclosures[id] ~= false, true end
    local state = panel.detailStates[id]
    if not state then
        state = {}
        panel.detailStates[id] = state
    end
    if complete and not state.complete then
        questDisclosures[id], state.near, state.expanded, state.grace = nil, nil, nil, nil
        local hover = panel.questHover
        if hover and hover.questID == id then hover.dismissed = true end
    end
    state.complete = complete
    local choice = questDisclosures[id]
    local near = panel.detailRadiusSq and WithinDetailRange(distanceSq)
    if not panel.detailRadiusSq then
        local automatic = not complete or not not hasBankItems
        if choice ~= nil then return choice, automatic, near end
        return automatic, automatic, near
    end
    if near and not state.near then
        if choice == false then questDisclosures[id], choice = nil, nil end
        state.grace = nil
    elseif not near and state.near and state.expanded and choice == nil then
        state.grace, panel.detailsElapsed = true, 0
    end
    local automatic = near or state.grace == true
    local expanded = choice
    if expanded == nil then expanded = automatic end
    state.near, state.expanded = near, expanded
    if choice == nil and state.grace then panel.remoteOpen[id] = state end
    return expanded, automatic, near
end

-- Route updates already have fresh distances. Only reflow when a visible row
-- crosses the threshold, rather than recollecting the tracker on every tick.
local function DetailRangeChanged(pollNative)
    if bankOnly or not panel.detailRadiusSq then return false end
    for _, row in ipairs(panel.rows) do
        if row:IsShown() then
            local id = row.header.questID
            if NearestDetailDistance(id) ~= nil or row.hadDetailWaypoint or pollNative or row.currentObjective then
                local distanceSq = DetailDistance(id, row.header.pickup, row.currentObjective, nil, true)
                if row.detailsNear ~= WithinDetailRange(distanceSq) then return true end
            end
        end
    end
    return false
end

local function ThemeName(text)
    if type(text) ~= "string" or text:find("[|%c]") then return end
    return text:match("^%s*(.-)%s*$")
end

local function MatchesTheme(theme)
    local bg = options.trackerBackground
    local base = theme.background
    if bg.opacity ~= base.opacity or bg.r ~= base.r or bg.g ~= base.g or bg.b ~= base.b then return false end
    for role, color in pairs(theme.palette) do
        local r, g, b = ThemeRGB(role)
        if r ~= color[1] or g ~= color[2] or b ~= color[3] then return false end
    end
    return true
end

local function CurrentTheme()
    local named = options.trackerSavedThemes[options.trackerSavedTheme]
    if named and MatchesTheme(named) then return named end
    for _, theme in ipairs(THEMES) do
        if MatchesTheme(theme) then return theme end
    end
end

local TrackerText = { min = 80, max = 150, step = 5 }
TrackerText.roles = {
    { "header", "Header / footer" }, { "focus", "Route controls" }, { "zone", "Zone headings" },
    { "quest", "Quest titles" }, { "objective", "Objectives" }, { "detail", "Details" },
    { "party", "Party progress" }, { "transit", "Transport timers" },
}
TrackerText.faces = {
    { "Default" }, { "Friz Quadrata", "Fonts\\FRIZQT__.TTF" }, { "Arial Narrow", "Fonts\\ARIALN.TTF" },
    { "Morpheus", "Fonts\\MORPHEUS.TTF" }, { "Skurri", "Fonts\\skurri.ttf" },
}

function TrackerText.Face(name)
    for _, face in ipairs(TrackerText.faces) do
        if name == face[1] then return face end
    end
    return TrackerText.faces[1]
end

function TrackerText.Normalize(value)
    local percent = BackgroundValue(value, TrackerText.max, 100)
    return math.max(TrackerText.min, math.floor(percent / TrackerText.step + 0.5) * TrackerText.step)
end

function TrackerText.Load(saved)
    options.trackerFonts = {}
    for _, role in ipairs(TrackerText.roles) do
        local style = type(saved) == "table" and saved[role[1]]
        if type(style) ~= "table" then style = {} end
        options.trackerFonts[role[1]] = {
            face = TrackerText.Face(style.face)[1], size = TrackerText.Normalize(style.size),
        }
    end
end

function TrackerText.Apply(label, template, role)
    local style = options.trackerFonts[role]
    addon.WindowLayout.Font(label, template, TrackerText.Face(style.face)[2], style.size)
end

function TrackerText.Style(label, template, role)
    panel.fontGroups[role][label] = template
    TrackerText.Apply(label, template, role)
end

function TrackerText.Refresh(role)
    for key, labels in pairs(panel.fontGroups) do
        if not role or key == role then
            for label, template in pairs(labels) do TrackerText.Apply(label, template, key) end
        end
    end
    if not role or role == "header" then Tracker.LayoutHeader() end
    QueueRefresh()
end

local function ApplyAppearance(refreshRows)
    local bg = options.trackerBackground
    panel:SetBackdropColor(bg.r, bg.g, bg.b, bg.opacity / 100)
    if refreshRows then
        for widget, role in pairs(panel.themedText) do TextColor(widget, role) end
        for _, button in pairs(panel.routeToggles or {}) do TextureColor(button.selectedWash, "accent", .24) end
        if panel.divider then TextureColor(panel.divider, "detail", 0.24) end
        if panel.abandonedDivider then TextureColor(panel.abandonedDivider, "detail", 0.24) end
        QueueRefresh()
    end
    if appearancePanel then
        for _, entry in ipairs(COLOR_ROLES) do
            TextureColor(appearancePanel.colorRows[entry[1]].swatch, entry[1], 1)
        end
        local theme = CurrentTheme()
        appearancePanel.themeButton:SetText(theme and theme.name or "Custom")
        appearancePanel.opacityValue:SetText(bg.opacity == 0 and "0% · Transparent" or (bg.opacity .. "%"))
        if appearancePanel.slider:GetValue() ~= bg.opacity then appearancePanel.slider:SetValue(bg.opacity) end
        appearancePanel.UpdateLayoutControls()
        appearancePanel.textSizeValue:SetText(options.trackerTextSize .. "%")
        if appearancePanel.textSizeSlider:GetValue() ~= options.trackerTextSize then
            appearancePanel.textSizeSlider:SetValue(options.trackerTextSize)
        end
    end
end

local function ApplyTheme(theme)
    options.trackerSavedTheme = theme.key
    options.trackerBackground = NormalizeBackground(theme.background)
    options.trackerPalette = NormalizePalette(theme.palette)
    ApplyAppearance(true)
end

local function SelectTheme(theme)
    if theme ~= options.trackerCustomTheme and not CurrentTheme() then
        options.trackerCustomTheme = { background = NormalizeBackground(options.trackerBackground),
            palette = NormalizePalette(options.trackerPalette) }
    end
    ApplyTheme(theme)
end

local function SaveTheme(frame)
    local name = ThemeName(frame.themeName:GetText())
    if not name or name == "" or #name > THEME_NAME_BYTES then
        frame.themeMessage:SetText("Enter a short name without | or control characters.")
        return
    end
    local key = name:lower()
    for _, theme in ipairs(THEMES) do
        if theme.name:lower() == key then
            frame.themeMessage:SetText("Choose a different name from the built-in themes.")
            return
        end
    end
    if options.trackerSavedThemes[key] then
        frame.themeMessage:SetText("That theme is already saved. Choose a new name.")
        return
    end
    options.trackerSavedThemes[key] = { key = key, name = name,
        background = NormalizeBackground(options.trackerBackground), palette = NormalizePalette(options.trackerPalette) }
    options.trackerSavedTheme = key
    frame.themeName:SetText("")
    frame.themeName:ClearFocus()
    frame.themeMessage:SetText("Saved account-wide. Find it in the Theme menu.")
    ApplyAppearance()
end

local function SavedThemes()
    local themes = {}
    for _, theme in pairs(options.trackerSavedThemes) do themes[#themes + 1] = theme end
    table.sort(themes, function(a, b) return a.key < b.key end)
    return themes
end

local function YardLabel(range)
    return (BreakUpLargeNumbers or tostring)(range) .. " yd"
end

local function NearbyChecked()
    local focused = bankOnly or GetDungeonFocus() or Tracker.Previewing()
    return (not Tracker.CanChangeRoute() or not focused) and Tracker.RouteOptions().partyNearbyOnly == true
end

local function NewText(parent, template)
    local label = parent:CreateFontString(nil, "OVERLAY", template)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(true)
    return label
end

function TrackerText.New(parent, template, role)
    local label = NewText(parent, template)
    if role then TrackerText.Style(label, template, role) else addon.WindowLayout.Font(label, template) end
    return label
end

local function Button(parent, label, width, callback)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 21)
    button:SetText(label)
    button:SetScript("OnClick", callback)
    return button
end

local function AddMenuArrow(button)
    local arrow = button:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    arrow:SetSize(13, 13)
    arrow:SetPoint("RIGHT", button, "RIGHT", -6, 0)
    button.menuArrow = arrow
    local label = button.GetFontString and button:GetFontString()
    if label then
        label:ClearAllPoints()
        label:SetPoint("LEFT", button, "LEFT", 10, 0)
        label:SetPoint("RIGHT", arrow, "LEFT", -4, 0)
        label:SetJustifyH("CENTER")
        label:SetWordWrap(false)
    end
end

local function HideTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function SetControlHint(button, tooltip)
    button.tooltip = tooltip
    if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.tooltip)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
    button:SetScript("OnHide", HideTooltip)
end

local function IconButton(parent, texture, tooltip, callback)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(23, 23)
    button:SetNormalTexture(texture)
    button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    button:SetScript("OnClick", callback)
    SetControlHint(button, tooltip)
    return button
end

local function HeaderButton(parent, label, width, callback)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 22)
    button:SetNormalFontObject(GameFontHighlightSmall)
    button:SetText(label)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.49, 0.81, 0.79, 0.14)
    button:SetScript("OnClick", callback)
    return button
end

local function ThemeButtonText(button, role)
    local label = button.GetFontString and button:GetFontString()
    if label then ThemeText(label, role) end
end

local function UpdateRouteControls()
    local routing = Tracker.RouteOptions()
    for _, button in pairs(panel.routeToggles) do
        local key = button.routeOption
        local enabled = (button.localOnly and options or routing)[key] == true
        if key == "ignoreGreenPriority" then enabled = not enabled end
        if key == "routePaused" then
            enabled = panel.waypointAdvice
            if enabled then button.icon:SetVertexColor(1, .84, .08)
            else button.icon:SetVertexColor(.85, .85, .85) end
            button.symbol:SetText(enabled and "1" or "II")
            button.hint = enabled and "Click to pause routing and hide route pins and trails."
                or "Click to resume routing for this character."
        end
        if key == "routeLock" then
            enabled = Tracker.RouteLocked()
            button.icon:SetTexture(enabled and 525906 or 525908)
            -- Both 32 px lock textures have a 19 × 18 px painted button.
            button.icon:SetTexCoord(6/32, 25/32, 7/32, 25/32)
        end
        button.selectedWash:SetShown(enabled)
        button.icon:SetAlpha(enabled and 1 or .55)
        button.tooltip = button.label .. (enabled and " · On" or " · Off") .. "\n" .. button.hint
    end
end

local function ToggleRoadPreference(actions)
    if not Tracker.CanChangeRoute() then return end
    options.stickToRoads = options.stickToRoads ~= true
    UpdateRouteControls()
    actions.terrainChanged()
end

function Tracker.ToggleGreenPriority(actions)
    if not Tracker.CanChangeRoute() then return end
    options.ignoreGreenPriority = not options.ignoreGreenPriority
    UpdateRouteControls()
    actions.sortChanged()
end

-- Keep both handles reachable when the centered map meets a screen edge.
function Tracker.SizeSummary(width)
    local center = (panel:GetLeft() or 0) - (UIParent:GetLeft() or 0) + panel:GetWidth() / 2
    width = math.min(width, UIParent:GetWidth())
    local offset = math.max(width / 2 - center, math.min(0, UIParent:GetWidth() - center - width / 2))
    panel.summary:SetWidth(width)
    panel.summary:SetPoint("TOP", panel.header, "BOTTOM", offset, 0)
end

-- The last tick follows the whole route. A shorter route must not overwrite a saved count.
function Tracker.LayoutMapRange(map, bottom)
    local slider = map.rangeSlider
    local total = #routeStops
    if total == 0 or not panel.focusTitle then
        if slider then slider:Hide() end
        return bottom
    end
    local function Label()
        local limit = map.stopLimit
        local count = limit == "all" and #routeStops or math.min(limit, #routeStops)
        local label = "Waypoints · " .. (limit == "all" and "All" or count)
        local cityLegs, mapped, pending, reason = 0, 0, false
        for i = 1, count do
            local status = routeStops[i].cityPath
            if status then
                cityLegs = cityLegs + 1
                if status == "mapped" then mapped = mapped + 1
                elseif status == "pending" then pending = true
                else reason = status end
            end
        end
        if cityLegs > 0 then
            local source = reason == "missing" and "Restart WoW for city paths"
                or reason == "off" and "Ground paths off"
                or pending and "Routing…"
                or "ForeverDB " .. mapped .. "/" .. cityLegs
            label = label .. " · " .. source
        end
        if slider.rangeText ~= label then
            slider.rangeText = label
            slider.label:SetText(label)
        end
    end
    if not slider then
        slider = addon.WindowLayout.CreateSlider(panel.summary, 0)
        slider.updateLabel = Label
        map.rangeSlider = slider
        slider:ClearAllPoints()
        slider:SetStepsPerPage(1)
        slider.label = TrackerText.New(slider, "GameFontHighlightSmall", "detail")
        slider.label:SetPoint("RIGHT", slider, "LEFT", -6, 0)
        ThemeText(slider.label, "detail")
        SetControlHint(slider, "Waypoints for this character\nChanges the map display only. The full route stays planned.\nLeft · Hide all trails and keep only minimap tokens\nRight · Entire route\nForeverDB shows how many visible city legs use the city walking map. Hover a pin for its path source.")
        slider:SetScript("OnValueChanged", function(self, value)
            if self.syncing then return end
            value = math.floor(value + .5)
            map.stopLimit = value >= #routeStops and "all" or value
            options.trackerMapStops = map.stopLimit
            Label()
            if Tracker.RedrawRouteMap then Tracker.RedrawRouteMap(map) end
        end)
    end
    map.stopLimit = options.trackerMapStops
    slider.syncing = true
    slider:SetMinMaxValues(0, total)
    slider:SetValue(map.stopLimit == "all" and total or math.min(total, map.stopLimit))
    slider.syncing = nil
    Label()
    slider:SetWidth(math.min(156, panel.summary:GetWidth() * .4))
    slider.label:SetWidth(panel.summary:GetWidth() - slider:GetWidth() - 30)
    local height = math.max(19, math.ceil(slider.label:GetStringHeight()) + 4)
    slider:SetPoint("RIGHT", panel.summary, "TOPRIGHT", -12, -bottom - height / 2)
    slider:Show()
    return bottom + height
end

-- The preview follows the tracker's region, independently of the full map.
function Tracker.LayoutRouteMap(bottom)
    if panel.summaryFolded or options.trackerCollapsed then return bottom end
    local selected = Tracker.RouteOptions().areas or selectedLocations
    local area = next(selected)
    local single = area and not next(selected, area) and area
    -- Party settings can arrive after zoning and still point to the leader's
    -- outdoor turn-ins. They filter the list but must not replace our floor.
    local active = addon.DungeonRun and addon.DungeonRun.CurrentKey()
    local selectedMap = type(single) == "number" or addon.DungeonTiles and addon.DungeonTiles[single]
    local id = active or selectedMap and single or panel.currentArea
    local dungeon = addon.DungeonTiles and addon.DungeonTiles[id] and id
    if dungeon then id = addon.DungeonGuides[dungeon].mapID end
    if type(id) ~= "number" then
        id = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    end
    local map = Tracker.routeMap
    local art = map and map.homeArt
    if not Readable(id) or type(id) ~= "number" then
        art = nil
    elseif not art or art.id ~= id then
        local ok, result = pcall(addon.MapArt, id)
        art = ok and result
    end
    if not art then
        if map then map.viewport:Hide() end
        if map and map.rangeSlider then map.rangeSlider:Hide() end
        Tracker.SizeSummary(panel:GetWidth())
        return bottom
    end
    if not map then
        map = addon.CreateRouteMap(panel.summary)
        map.minimapSettings = options
        Tracker.routeMap = map
        map.sizeButton = IconButton(map.viewport, "Interface\\Buttons\\UI-PlusButton-UP", "Maximize map", function()
            if layoutGesture then return end
            panel.mapMaximized = not panel.mapMaximized
            QueueRefresh()
        end)
        map.sizeButton:SetFrameLevel(map:GetFrameLevel() + 7)
        map.sizeButton:SetPoint("TOPRIGHT", map.viewport, "TOPRIGHT", -4, -4)
        map.showGuild = options.showGuildLocations == true
        map.grips = { Tracker.CreateSummaryGrip(map, true), Tracker.CreateSummaryGrip(map, false) }
    end
    local maxHeight = math.max(80, math.min(UIParent:GetHeight() * .6, UIParent:GetHeight() - bottom - 199))
    map.maxWidth = math.min(UIParent:GetWidth(), maxHeight * art.w / art.h + 24)
    -- The saved width belongs to the large view. Keep it intact when the
    -- tracker is resized or this screen temporarily has less space.
    local width = panel:GetWidth()
    if panel.mapMaximized then
        local custom = options.trackerSummary
        width = custom and custom.width > width and math.min(custom.width, map.maxWidth) or map.maxWidth
    end
    map.sizeButton:SetNormalTexture(panel.mapMaximized and "Interface\\Buttons\\UI-MinusButton-UP" or "Interface\\Buttons\\UI-PlusButton-UP")
    map.sizeButton.tooltip = panel.mapMaximized and "Minimize map" or "Maximize map"
    for _, grip in ipairs(map.grips) do grip:SetShown(panel.mapMaximized == true) end
    local scale = math.min((width - 24) / art.w, maxHeight / art.h)
    Tracker.SizeSummary(math.max(panel:GetWidth(), width))
    bottom = Tracker.LayoutMapRange(map, bottom)
    local changed = map.homeArt ~= art
    local live = not dungeon and id == panel.currentArea
    if changed or map.tileScale ~= scale or map.live ~= live then map:Fit(art, scale, nil, live) end
    if map.dungeonArea ~= dungeon or map.activeDungeon ~= active or changed and map.dungeonView then
        map.dungeonArea, map.activeDungeon = dungeon, active
        map:ShowDungeon(dungeon)
    elseif map.dungeonView and map.dungeonView.viewport:IsShown() and map.dungeonView.tileScale ~= scale then
        map.dungeonView:Fit(map.dungeonView.homeArt, scale)
    end
    map.viewport:SetPoint("TOP", panel.summary, "TOP", 0, -bottom - 4)
    map.viewport:Show()
    map:RefreshMinimap()
    return bottom + 4 + math.ceil(map.viewport:GetHeight())
end

local function UpdateHeaderLayout()
    local titleInset = 36 + (panel.strategyButton and panel.strategyButton:GetWidth() + 4 or 0)
        + (panel.roadButton and panel.roadButton:GetWidth() + 4 or 0)
        + (panel.waypointButton and panel.waypointButton:GetWidth() + 4 or 0)
    panel.routeLabel:SetPoint("TOPLEFT", panel.summary, "TOPLEFT", 12, -5)
    panel.routeLabel:SetPoint("TOPRIGHT", panel.summary, "TOPRIGHT", -titleInset, -5)
    local bottom = math.max(25, math.ceil(panel.routeLabel:GetStringHeight()) + 8)
    panel.routeDetail:SetPoint("TOPLEFT", panel.summary, "TOPLEFT", 12, -bottom - 2)
    panel.routeDetail:SetPoint("TOPRIGHT", panel.summary, "TOPRIGHT", -12, -bottom - 2)
    panel.detailHeight = panel.routeDetail:GetStringHeight()
    if panel.routeDetail:IsShown() then bottom = bottom + 2 + math.ceil(panel.detailHeight) end
    for i = 1, panel.transitCount or 0 do
        local row = panel.transitRows[i]
        row:SetPoint("TOPLEFT", panel.summary, "TOPLEFT", 12, -bottom - 3)
        row:SetPoint("TOPRIGHT", panel.summary, "TOPRIGHT", -12, -bottom - 3)
        local line = math.max(15, math.ceil(math.max(row.label:GetStringHeight(), row.interval:GetStringHeight())) + 3)
        row.timer:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -line)
        row.timer:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -line)
        row.timerHeight = row.timer:GetStringHeight()
        row:SetHeight(line + math.max(16, math.ceil(row.timerHeight) + 4))
        bottom = bottom + row:GetHeight() + 3
    end
    local height = Tracker.LayoutRouteMap(bottom) + 12
    if panel.summaryHeight ~= height then
        panel.summaryHeight = height
        panel.summary:SetHeight(height)
        Tracker.LayoutSections()
    end
end

local function SetBodyHeight(height)
    local listOffset = LIST_OFFSET + (panel.listShift or 0)
    if layoutGesture == "resize" then return math.max(1, panel:GetHeight() - listOffset - FOOTER) end
    local limit = math.max(MIN_HEIGHT, UIParent:GetHeight() - 24)
    local automatic = listOffset + math.min(height, math.max(140, UIParent:GetHeight() * 0.55)) + FOOTER
    local minimum = not panel.summaryFolded and Tracker.routeMap and Tracker.routeMap.viewport:IsShown() and 100 or 32
    local panelHeight = math.min(math.max(options.trackerHeight or automatic, listOffset + FOOTER + minimum), limit)
    panel:SetHeight(panelHeight)
    return panelHeight - listOffset - FOOTER
end

local function InventoryLocations(slots)
    if #slots == 0 then return "—" end
    local text = {}
    for _, position in ipairs(slots) do
        text[#text + 1] = string.format("%s, slot %d ×%d", position.bag, position.slot, position.count)
    end
    return table.concat(text, "  ·  ")
end

local function InventoryItemName(item)
    return item.icon and ("|T" .. item.icon .. ":12:12|t " .. item.name) or item.name
end

local ItemRows = {objectiveIconSize = 14}
local itemTooltip
local bankBorders, bankBordersQueued = {}
local hoveredBankItem

local function ShowBankBorder(button, pulse, shown)
    pulse:GetParent():SetShown(shown)
    if shown then
        if not pulse:IsPlaying() then pulse:Play() end
    else
        pulse:Stop()
    end
    if addon.BagAuctionHighlights then addon.BagAuctionHighlights.SetBankQuestBorder(button, shown) end
end

local function RefreshBankBorders()
    local inventory = addon.QuestItems and addon.QuestItems.Get()
    local bank = inventory and inventory.bankLive and addon.BankWindow.GetPersonalPanel()
    if not (bank and bank.EnumerateValidItems) then
        for button, pulse in pairs(bankBorders) do ShowBankBorder(button, pulse, false) end
        if not (inventory and inventory.bankLive) then hoveredBankItem = nil end
        return
    end
    local wanted = {}
    if hoveredBankItem then
        wanted[hoveredBankItem] = true
    else
        for _, item in ipairs(inventory.pickups) do wanted[item.id] = true end
    end
    for button in bank:EnumerateValidItems() do
        local info = button.itemInfo
        local id = Readable(info) and info and not (_G.issecrettable and _G.issecrettable(info)) and info.itemID
        local match = Readable(id) and wanted[id]
        local pulse = bankBorders[button]
        if match and not pulse then
            local border = button:CreateTexture(nil, "OVERLAY", nil, 7)
            border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
            border:SetBlendMode("ADD")
            border:SetVertexColor(1, 0.79, 0.16)
            border:SetPoint("CENTER", button)
            border:SetSize(button:GetWidth() * 1.7, button:GetHeight() * 1.7)
            pulse = border:CreateAnimationGroup()
            pulse:SetLooping("BOUNCE")
            local fade = pulse:CreateAnimation("Alpha")
            fade:SetFromAlpha(0.38)
            fade:SetToAlpha(1)
            fade:SetDuration(0.8)
            fade:SetSmoothing("IN_OUT")
            bankBorders[button] = pulse
        end
        if pulse then ShowBankBorder(button, pulse, match == true) end
    end
end

addon.BankWindow.Listen(function()
    if bankBordersQueued then return end
    bankBordersQueued = true
    C_Timer.After(0, function()
        bankBordersQueued = nil
        RefreshBankBorders()
    end)
end)

local function BackpackIconSize(tooltip)
    local settings = _G.ContainerFrameSettingsManager
    local bag = settings and settings:IsUsingCombinedBags() and _G.ContainerFrameCombinedBags or _G.ContainerFrame1
    local button = bag and bag.Items and bag.Items[1]
    local width = button and (button.icon or button):GetWidth() or 0
    -- Forever's stock slot is 37 UI units before the bag has allocated its buttons.
    return (width > 0 and width or 37) * (button or bag or UIParent):GetEffectiveScale() / tooltip:GetEffectiveScale()
end

local function HideItemTooltip(owner)
    if itemTooltip and itemTooltip:IsOwned(owner) then itemTooltip:Hide() end
end

function ItemRows.AttachTooltip(line)
    if line.EnableMouseMotion then line:EnableMouseMotion(true) else line:EnableMouse(true) end
    line:SetScript("OnEnter", function(self)
        local entry, inventory = self.entry, self.inventory
        if not entry or not inventory then return end
        local item = entry.item
        if not itemTooltip then
            itemTooltip = CreateFrame("GameTooltip", "QuestLoomItemTooltip", UIParent, "GameTooltipTemplate")
            itemTooltip:SetFrameStrata("TOOLTIP")
            itemTooltip:SetClampedToScreen(true)
            itemTooltip:HookScript("OnHide", function()
                if hoveredBankItem then
                    hoveredBankItem = nil
                    RefreshBankBorders()
                end
            end)
            itemTooltip.icon = itemTooltip:CreateTexture(nil, "ARTWORK")
            itemTooltip.icon:SetPoint("TOPLEFT", itemTooltip, "TOPLEFT", 9, -9)
        end
        itemTooltip:SetOwner(self, "ANCHOR_LEFT")
        itemTooltip:SetPadding(0, 0, 0, 0)
        itemTooltip:SetText(item.name)
        local prefix = entry.alsoActive ~= nil and "Abandoned quest · " or "Quest · "
        itemTooltip:AddLine(prefix .. self.questTitle, 1, 0.82, 0, true)
        if entry.alsoActive then
            itemTooltip:AddLine("Also used by an active quest.", 1, 0.73, 0.38, true)
        end
        if entry.count > 0 then
            itemTooltip:AddLine("Withdraw " .. entry.count .. " for this quest", 1, 0.73, 0.38, true)
        end
        if entry.shared then
            itemTooltip:AddLine("Withdraw " .. item.pickup .. " total for quests that share this item", 1, 0.73, 0.38, true)
        end
        if inventory.bagsKnown then
            itemTooltip:AddLine("Bags (" .. item.bags .. ")  " .. InventoryLocations(item.bagsSlots), 1, 1, 1, true)
        else
            itemTooltip:AddLine("Bag contents are not available yet.", 0.70, 0.79, 0.77, true)
        end
        if inventory.at then
            local label = inventory.bankLive and "Bank" or "Bank last seen"
            local containers = {}
            for _, location in ipairs(item.bankSlots) do
                if containers[#containers] ~= location.bag then containers[#containers + 1] = location.bag end
            end
            local locations = #containers > 0 and ("  " .. table.concat(containers, " · ")) or ""
            itemTooltip:AddLine(label .. " (" .. item.bank .. ")" .. locations, 1, 1, 1, true)
        else
            itemTooltip:AddLine("Bank not scanned yet.", 0.70, 0.79, 0.77, true)
        end
        itemTooltip.icon:SetTexture(item.icon)
        itemTooltip.icon:SetShown(item.icon ~= nil)
        itemTooltip:Show()
        hoveredBankItem = item.bank > 0 and item.id or nil
        if inventory.bankLive then RefreshBankBorders() end
        if item.icon then
            local size = BackpackIconSize(itemTooltip)
            itemTooltip.icon:SetSize(size, size)
            itemTooltip:SetPadding(0, math.max(0, size + 18 - itemTooltip:GetHeight()), size + 6, 0)
        end
    end)
    line:SetScript("OnLeave", HideItemTooltip)
    line:SetScript("OnHide", HideItemTooltip)
end

function ItemRows.CreateInventoryLine(row)
    local line = CreateFrame("Frame", nil, row)
    line.label = TrackerText.New(line, "GameFontHighlightSmall", "detail")
    line.label:SetPoint("TOPLEFT")
    line.label:SetPoint("TOPRIGHT")
    ItemRows.AttachTooltip(line)
    return line
end

local function PulseBankItem(line, elapsed)
    line.pulseTime = (line.pulseTime + elapsed) % 1.8
    local shade = 0.4 - 0.16 * math.cos(line.pulseTime * 2 * math.pi / 1.8)
    line.label:SetTextColor(1, shade, shade)
end

function ItemRows.BindTooltip(line, entry, inventory, questTitle)
    local refreshTooltip = false
    if (line.entry ~= entry or line.inventory ~= inventory or line.questTitle ~= questTitle) and itemTooltip
        and itemTooltip:IsShown() and itemTooltip:IsOwned(line) then
        refreshTooltip = line.entry and line.entry.item.id == entry.item.id and line.questTitle == questTitle
        if not refreshTooltip then HideItemTooltip(line) end
    end
    line.entry, line.inventory, line.questTitle = entry, inventory, questTitle
    return refreshTooltip
end

function ItemRows.LayoutInventory(owner, entry, inventory, index, height, indent, questTitle)
    local line = owner.itemLines[index] or ItemRows.CreateInventoryLine(owner)
    owner.itemLines[index] = line
    local refreshTooltip = ItemRows.BindTooltip(line, entry, inventory, questTitle)
    local item = entry.item
    local name = item.id == owner.useItemID and item.name or InventoryItemName(item)
    if entry.count > 0 or entry.shared then
        name = entry.count > 0 and ("Withdraw " .. entry.count .. " × " .. name) or ("Shared bank pickup · " .. name)
        if not line.pulseTime then
            line.pulseTime = 0
            PulseBankItem(line, 0)
            line:SetScript("OnUpdate", PulseBankItem)
        end
    else
        if line.pulseTime then
            line:SetScript("OnUpdate", nil)
            line.pulseTime = nil
        end
        TextColor(line.label, "text")
    end
    local counts = inventory.bagsKnown and (item.bags .. " in bags") or "bags unknown"
    if item.bank > 0 then counts = counts .. " · " .. item.bank .. " in bank" end
    if entry.alsoActive then counts = counts .. " · active quest too" end
    line.label:SetText(name .. "  " .. ColorCode("detail") .. "· " .. counts .. "|r")
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", indent, -height)
    line:SetPoint("TOPRIGHT", -(owner.detailRightInset or QUEST_RIGHT_INSET), -height)
    local lineHeight = line.label:GetStringHeight() + 2
    line:SetHeight(lineHeight)
    line:Show()
    if refreshTooltip then line:GetScript("OnEnter")(line) end
    return height + lineHeight
end

local function HideUnusedLines(lines, used)
    for index = used + 1, #lines do lines[index]:Hide() end
end

function ItemRows.HideObjectiveIcon(label)
    local icon = label.itemIcon
    if icon then
        icon:Hide()
        icon.entry, icon.inventory, icon.questTitle = nil, nil, nil
    end
end

function ItemRows.HideUnusedObjectives(row, used)
    for index = used + 1, #row.objectives do
        local label = row.objectives[index]
        ItemRows.HideObjectiveIcon(label)
        label:Hide()
    end
end

function ItemRows.LayoutObjectiveIcon(row, label, entry, inventory, questTitle)
    if not entry then
        ItemRows.HideObjectiveIcon(label)
        return 0
    end
    local icon = label.itemIcon
    if not icon then
        icon = CreateFrame("Frame", nil, row)
        icon:SetSize(ItemRows.objectiveIconSize, ItemRows.objectiveIconSize)
        icon:SetPoint("TOPRIGHT", label, "TOPLEFT", -4, -1)
        icon.texture = icon:CreateTexture(nil, "ARTWORK")
        icon.texture:SetAllPoints(icon)
        ItemRows.AttachTooltip(icon)
        label.itemIcon = icon
    end
    local refreshTooltip = ItemRows.BindTooltip(icon, entry, inventory, questTitle)
    local texture = entry.item.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
    if texture ~= icon.itemTexture then
        icon.itemTexture = texture
        icon.texture:SetTexture(texture)
    end
    icon:Show()
    if refreshTooltip then icon:GetScript("OnEnter")(icon) end
    return ItemRows.objectiveIconSize + 1
end

local function ReadQuestUseItem(quest, complete)
    local index = quest.logIndex
    if bankOnly or quest.partyOnly or quest.pickup or not GetQuestLogSpecialItemInfo or not Readable(index)
        or type(index) ~= "number" or not (index >= 1 and index < math.huge) then return end
    local ok, link, texture, charges, showWhenComplete = pcall(GetQuestLogSpecialItemInfo, index)
    if not ok or not Readable(link) or type(link) ~= "string" or not Readable(texture)
        or type(texture) ~= "number" or not (texture >= 1 and texture < math.huge)
        or (complete and (not Readable(showWhenComplete) or showWhenComplete ~= true)) then return end
    local id = tonumber(link:match("item:(%d+)"))
    if id then return id, link, texture, Readable(charges) and type(charges) == "number" and charges end
end

function ItemRows.IsGlobalCooldown(start, duration)
    local read = C_Spell and C_Spell.GetSpellCooldown or _G.GetSpellCooldown
    if not read or duration > 2 then return false end
    local ok, info, length = pcall(read, 61304)
    if not ok or not Readable(info) then return false end
    if type(info) == "table" then
        if _G.issecrettable and _G.issecrettable(info) then return false end
        info, length = info.startTime, info.duration
    end
    return Readable(info) and Readable(length) and info == start and length == duration
end

function ItemRows.ClearCooldown(button)
    button.expires, button.seconds = nil, nil
    button.shade:Hide()
    button.timer:Hide()
end

function ItemRows.TickCooldown(button)
    if not button.expires then return end
    local seconds = math.ceil(button.expires - GetTime())
    if seconds <= 0 then return ItemRows.ClearCooldown(button) end
    if button.seconds == seconds then return end
    button.seconds = seconds
    local label = seconds >= 600 and (math.ceil(seconds / 60) .. "m")
        or seconds >= 60 and ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
        or tostring(seconds)
    button.timer:SetText(label)
    button.shade:Show()
    button.timer:Show()
end

-- Query the actual secure binding. A quest row may have been recycled
-- while the original item is still bound in combat.
function ItemRows.RefreshCooldown(button)
    local read = C_Container and C_Container.GetItemCooldown or GetItemCooldown
    if not read or not button.itemID then return ItemRows.ClearCooldown(button) end
    local ok, start, duration, enabled = pcall(read, button.itemID)
    if not ok or not Readable(enabled) or (enabled ~= true and enabled ~= 1)
        or not Readable(start) or type(start) ~= "number" or not (start >= 0 and start < math.huge)
        or not Readable(duration) or type(duration) ~= "number" or not (duration > 0 and duration < math.huge)
        or ItemRows.IsGlobalCooldown(start, duration) then
        return ItemRows.ClearCooldown(button)
    end
    button.expires = start + duration
    ItemRows.TickCooldown(button)
end

-- Keep the secure button off the tracker hierarchy so combat lockdown
-- never prevents scrolling or reordering the tracker. The visible button
-- and its bound item stay together until WoW permits another layout.
function ItemRows.SyncUseButton(slot)
    if InCombatLockdown() then return end
    local button, scroll = slot.button, panel.scroll
    if not slot.itemID then
        button:Hide()
        if button.itemLink then
            button:SetAttribute("item", nil)
            button.itemID, button.itemLink, button.questTitle = nil, nil, nil
        end
        return
    end
    if not slot:IsVisible() then button:Hide() return end
    local right, top, bottom = slot:GetRight(), slot:GetTop(), slot:GetBottom()
    local upper, lower = scroll:GetTop(), scroll:GetBottom()
    if not right or not top or not bottom or not upper or not lower or top > upper + .5 or bottom < lower - .5 then
        button:Hide()
        return
    end
    local scale = slot:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if button.slotRight ~= right or button.slotTop ~= top or button.slotScale ~= scale then
        button.slotRight, button.slotTop, button.slotScale = right, top, scale
        button:SetScale(scale)
        button:ClearAllPoints()
        button:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, top)
    end
    if button.itemLink ~= slot.itemLink or button.questTitle ~= slot.questTitle then
        HideTooltip(button)
        button.itemID, button.itemLink, button.questTitle = slot.itemID, slot.itemLink, slot.questTitle
        button:SetAttribute("item", "item:" .. slot.itemID)
        button.icon:SetTexture(slot.textureID)
        if button:IsShown() then ItemRows.RefreshCooldown(button) end
    end
    if button.chargeText ~= slot.chargeText then
        button.chargeText = slot.chargeText
        button.charges:SetText(slot.chargeText)
    end
    local alpha = panel:GetAlpha()
    if button:GetAlpha() ~= alpha then button:SetAlpha(alpha) end
    if not button:IsShown() then button:Show() end
end

function ItemRows.StyleButton(frame)
    frame:SetSize(QUEST_USE_ICON_SIZE, QUEST_USE_ICON_SIZE)
    frame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    local edge = frame:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(0.68, 0.50, 0.24, 1)
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(.06, .94, .06, .94)
    frame.icon = icon
end

local function CreateQuestUseIcon(row)
    local slot = CreateFrame("Frame", nil, row)
    slot:SetSize(QUEST_USE_ICON_SIZE, QUEST_USE_ICON_SIZE)
    slot:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, -1)
    local frame = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    frame:Hide()
    frame:SetFrameLevel(row:GetFrameLevel() + 5)
    frame:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonDown", "RightButtonUp")
    frame:SetAttribute("type1", "item")
    frame:SetAttribute("type2", "item")
    ItemRows.StyleButton(frame)
    frame.shade = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    frame.shade:SetAllPoints(frame.icon)
    frame.shade:SetColorTexture(0, 0, 0, .6)
    frame.timer = NewText(frame, "GameFontHighlightSmall")
    frame.timer:SetWordWrap(false)
    frame.timer:SetPoint("CENTER", 0, 3)
    ItemRows.ClearCooldown(frame)
    frame.charges = NewText(frame, "GameFontHighlightSmall")
    frame.charges:SetPoint("BOTTOMRIGHT", -2, 2)
    frame:SetScript("OnEnter", function(self)
        if not InCombatLockdown() then EnterQuestRow(row) end
        if not self.itemLink then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink(self.itemLink) else GameTooltip:SetText("Quest item") end
        GameTooltip:AddLine("Quest · " .. self.questTitle, 1, 0.82, 0, true)
        GameTooltip:AddLine("Left-click or right-click to use", .6, 1, .6)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", HideTooltip)
    frame:SetScript("OnShow", ItemRows.RefreshCooldown)
    frame:SetScript("OnUpdate", ItemRows.TickCooldown)
    frame:SetScript("OnHide", function(self)
        HideTooltip(self)
        ItemRows.ClearCooldown(self)
    end)
    slot.button, row.useIcon = frame, frame
    slot:SetScript("OnUpdate", ItemRows.SyncUseButton)
    slot:SetScript("OnShow", ItemRows.SyncUseButton)
    slot:SetScript("OnHide", function()
        if not InCombatLockdown() then frame:Hide() end
    end)
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    frame:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_REGEN_ENABLED" then ItemRows.SyncUseButton(slot) end
        if self:IsShown() then ItemRows.RefreshCooldown(self) end
    end)
    return slot
end

-- Animate the artwork only, keeping the click target and row layout fixed.
function ItemRows.PulseSpeaker(icon, elapsed)
    icon.phase = (icon.phase + elapsed) % 1
    local wave = .5 + .5 * math.cos(icon.phase * 2 * math.pi)
    icon:SetAlpha(.55 + .45 * wave)
    icon:SetScale(1 + .18 * wave)
end

function ItemRows.SyncSpeaker(button)
    local icon = button.speaker
    if button.questID and button.questID == addon.SocialReactions.narratingQuest and button:IsShown() then
        if not icon:GetScript("OnUpdate") then
            icon.phase = 0
            ItemRows.PulseSpeaker(icon, 0)
            icon:SetScript("OnUpdate", ItemRows.PulseSpeaker)
        end
    elseif icon:GetScript("OnUpdate") then
        icon:SetScript("OnUpdate", nil)
        icon:SetScale(1)
        icon:SetAlpha(1)
    end
end

function Tracker.RefreshNarration()
    if not panel or not panel.rows then return end
    for _, row in ipairs(panel.rows) do
        if row.narration then ItemRows.SyncSpeaker(row.narration) end
    end
end

function ItemRows.LayoutNarration(row, questID)
    local pack = addon.SocialReactions and addon.SocialReactions.NarrationPack(questID)
    local button = row.narration
    if not pack then
        if button then
            button.questID = nil
            button:Hide()
            ItemRows.SyncSpeaker(button)
        end
        return 0
    end
    if not button then
        button = HeaderButton(row, "", 24, function(self)
            if self.questID and self.questID == row.header.questID then
                ResetIdleFade(panel)
                addon.SocialReactions.ToggleNarration(self.questID)
            end
        end)
        row.narration = button
        local icon = CreateFrame("Frame", nil, button)
        icon:SetSize(20, 18)
        icon:SetPoint("CENTER")
        button.speaker = icon
        -- The game font can return a nonzero width for a missing emoji.
        -- Draw the horn and two sound waves once per reusable button.
        local function Bar(x, y, width, height)
            local bar = icon:CreateTexture(nil, "ARTWORK")
            bar:SetPoint("CENTER", icon, "CENTER", x, y)
            bar:SetSize(width, height)
            bar:SetColorTexture(1, .82, .18, 1)
        end
        Bar(-6, 0, 6, 6)
        Bar(-4, 0, 2, 10)
        Bar(-2, 0, 2, 14)
        Bar(3, 0, 2, 6)
        Bar(8, 0, 2, 8)
        for _, sign in ipairs({-1, 1}) do
            Bar(2, sign * 3, 2, 2)
            Bar(7, sign * 5, 2, 2)
            Bar(5, sign * 7, 2, 2)
        end
        SetControlHint(button, "Play or stop quest narration (Ctrl-click waypoint)")
        button:HookScript("OnEnter", function() EnterQuestRow(row) end)
    end
    button.questID = questID
    button:Show()
    ItemRows.SyncSpeaker(button)
    return button:GetWidth() + 4
end

function Tracker.ShareChanged()
    if panel then QueueRefresh() end
end

function ItemRows.LayoutShare(row, id)
    local share = addon.PartyShare
    if not (id and share and share.CanShareWaypoint and share.CanShareWaypoint(id)) then
        if row.share then row.share:Hide() end
        return 0
    end
    if not row.share then
        row.share = Button(row, "Share", 56, function()
            if row.header.stopNumber and not row.header.pickup and not row.header.partyOnly then
                addon.PartyShare.SendWaypoint(row.header.questID)
            end
        end)
        row.share:SetHeight(18)
        row.share:SetPoint("TOPLEFT", row.header, "TOPRIGHT", 4, 0)
        SetControlHint(row.share, "Share this quest with your party")
        row.share:HookScript("OnEnter", function() EnterQuestRow(row) end)
    end
    row.share:Show()
    return row.share:GetWidth() + 4
end

local function LayoutQuestUseIcon(row, quest, complete, expanded, narrationWidth, shareWidth)
    local id, link, texture, charges
    if expanded then id, link, texture, charges = ReadQuestUseItem(quest, complete) end
    if id and not row.useSlot and not InCombatLockdown() then
        row.useSlot = CreateQuestUseIcon(row)
    end
    local slot = row.useSlot
    if slot then
        slot.itemID, slot.itemLink, slot.questTitle, slot.textureID = id, link, quest.title, texture
        slot.chargeText = charges and charges > 1 and charges < math.huge and tostring(charges) or ""
        slot:SetShown(id ~= nil)
        ItemRows.SyncUseButton(slot)
    end
    local inset = QUEST_RIGHT_INSET + (id and (QUEST_USE_ICON_SIZE + 5) or 0) + narrationWidth
    row.detailRightInset = inset
    local headerInset = inset + math.max(0, shareWidth - narrationWidth)
    if row.headerRightInset ~= headerInset then
        row.header:SetPoint("TOPRIGHT", -headerInset, 0)
        row.headerRightInset = headerInset
    end
    row.useItemID = id
    return id and QUEST_USE_ICON_SIZE + 2 or 0
end

local function PickupAction(pickup)
    if pickup.chainParent then return "Possible follow-up" end
    return pickup.kind == "possiblePickup" and "Possible pickup" or "Pick up quest"
end

local function AddDistanceDetails(header)
    if not header.gameDistanceSq then return end
    local routed = header.routedDistanceSq
    if routed and math.floor(math.sqrt(routed) + 0.5) == math.floor(math.sqrt(header.gameDistanceSq) + 0.5) then return end
    GameTooltip:AddLine(string.format("Game marker distance: %.0f yd", math.sqrt(header.gameDistanceSq)),
        0.72, 0.80, 0.80, true)
end

local function AddQuestHints(canShare)
    if canShare then GameTooltip:AddLine("Shift-click to open party sharing", 0.72, 0.80, 0.80, true) end
    if inspectActions then GameTooltip:AddLine("Right-click to inspect quest", 0.72, 0.80, 0.80, true) end
end

local RouteRows = {}

function RouteRows.Custom()
    if panel.hasPartyRoute then return addon.PartyPlan and addon.PartyPlan.IsCustom and addon.PartyPlan.IsCustom() end
    return Tracker.RouteOptions().customRoute ~= nil
end

-- A session lock also controls row order without changing the saved sort.
function RouteRows.Ordered()
    return not bankOnly and (Tracker.RouteLocked() or RouteRows.Custom() or type(Tracker.RouteOptions().sortThen) == "table")
end

function RouteRows.ClearCustom()
    if panel.hasPartyRoute then
        addon.PartyPlan.SetCustomOrder(nil)
    else
        options.customRoute = nil
    end
end

-- Unnumbered quests are personal rows. Moving one within its zone only
-- affects this tracker. Dropping onto a party waypoint edits the shared plan.
function RouteRows.MoveInZone(source, target, after)
    local ids, at = {}
    for _, row in ipairs(panel.rows) do
        local entry = row.zoneEntry
        if row:IsShown() and entry and entry.zone == source.zone and entry ~= source then
            ids[#ids + 1] = entry.zoneQuestID
            if entry == target then at = #ids + (after and 1 or 0) end
        end
    end
    if not at then return end
    table.insert(ids, at, source.zoneQuestID)
    local ranks = {}
    for i, id in ipairs(ids) do ranks[id] = i end
    panel.zoneRanks = panel.zoneRanks or {}
    panel.zoneRanks[source.zone] = ranks
    QueueRefresh()
end

function RouteRows.OrderZone(group)
    local ranks = panel.zoneRanks and panel.zoneRanks[group.key]
    if not ranks then return end
    local prior = {}
    for i, quest in ipairs(group.quests) do prior[quest] = i end
    table.sort(group.quests, function(a, b)
        local left, right = ranks[a.id] or math.huge, ranks[b.id] or math.huge
        if left == right then return prior[a] < prior[b] end
        return left < right
    end)
end

function RouteRows.Draggable(row)
    if row.zoneEntry then return not bankOnly and panel.hasPartyRoute end
    return row.waypoint and not bankOnly and panel.moveWaypoint and Tracker.CanChangeRoute()
        and not (routeStops[1] and routeStops[1].kind == "corpse")
        and (not panel.hasPartyRoute or row.waypoint.partyMembers)
end

function RouteRows.DragTarget(button, elapsed)
    local line, scroll = panel.dropLine, panel.scroll
    line:Hide()
    if not scroll:IsMouseOver() then
        if not button.dragSource.zoneQuestID and panel.removeWaypoint and not GameTooltip:IsOwned(button) then
            GameTooltip:SetOwner(button, "ANCHOR_CURSOR")
            GameTooltip:SetText("Release to remove from route")
            GameTooltip:AddLine("Recalculate to restore.", .72, .80, .80)
            GameTooltip:Show()
        end
        return
    end
    HideTooltip(button)
    local _, y = GetCursorPosition()
    y = y / scroll:GetEffectiveScale()
    if elapsed then
        local dy = y > scroll:GetTop() - 14 and -1 or y < scroll:GetBottom() + 14 and 1 or 0
        if dy ~= 0 then
            local limit = panel.content:GetHeight() - scroll:GetHeight()
            scroll:SetVerticalScroll(math.max(0, math.min(limit, scroll:GetVerticalScroll() + dy * elapsed * 210)))
        end
    end
    local function Find(rows)
        for i, row in ipairs(rows) do
            local source, target = button.dragSource, row.waypoint or row.zoneEntry
            if row:IsShown() and row:IsMouseOver() and RouteRows.Draggable(row) and target ~= source
                and (not row.zoneEntry or source.zoneQuestID and source.zone == row.zoneEntry.zone)
                and (not source.zoneQuestID or row.zoneEntry or source.kind) then
                local after = y < row:GetTop() - row:GetHeight() / 2
                local edge = after and "BOTTOM" or "TOP"
                local step = after and 1 or -1
                local boundary, cursor = row, i + step
                while row.waypoint and rows[cursor] and rows[cursor]:IsShown() and rows[cursor].waypoint == row.waypoint do
                    boundary, cursor = rows[cursor], cursor + step
                end
                line:ClearAllPoints()
                line:SetPoint("LEFT", boundary, edge .. "LEFT")
                line:SetPoint("RIGHT", boundary, edge .. "RIGHT")
                line:Show()
                return target, after
            end
        end
    end
    local target, after = Find(panel.rows)
    if target then return target, after end
    return Find(panel.taskRows)
end

function RouteRows.EnableDrag(button, row)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnMouseDown", function(self) self.dragged = nil end)
    button:SetScript("OnDragStart", function(self)
        if not RouteRows.Draggable(row) then return end
        self.dragQuestID = row.header and row.header.questID
        HideTooltip(self)
        panel.dragging, self.dragged, self.dragSource = self, true, row.waypoint or row.zoneEntry
        if not panel.dropLine then
            panel.dropLine = panel.content:CreateTexture(nil, "OVERLAY")
            panel.dropLine:SetHeight(2)
            panel.dropLine:Hide()
        end
        TextureColor(panel.dropLine, "accent", 1)
        row:SetAlpha(.5)
        self:SetScript("OnUpdate", RouteRows.DragTarget)
    end)
    local function Finish(self)
        if panel.dragging ~= self then return end
        panel.dragging, self.dragSource, self.dragQuestID = nil, nil, nil
        HideTooltip(self)
        self:SetScript("OnUpdate", nil)
        row:SetAlpha(1)
        panel.dropLine:Hide()
        if panel.refreshAfterDrag then
            panel.refreshAfterDrag = nil
            QueueRefresh()
        end
    end
    button:HookScript("OnHide", Finish)
    button:SetScript("OnDragStop", function(self)
        if panel.dragging ~= self then return end
        local source, id = self.dragSource, self.dragQuestID
        local target, after = RouteRows.DragTarget(self)
        Finish(self)
        if source ~= (row.waypoint or row.zoneEntry) or not RouteRows.Draggable(row) then return end
        if target and target.zoneQuestID then
            RouteRows.MoveInZone(source, target, after)
        elseif target then
            panel.moveWaypoint(source, target, after)
        elseif not source.zoneQuestID and panel.removeWaypoint and not panel.scroll:IsMouseOver() then
            panel.removeWaypoint(source, id)
        end
    end)
    button:HookScript("OnEnter", function(self)
        if panel.dragging then HideTooltip(self)
        elseif row.zoneEntry then
            GameTooltip:AddLine("Drag to reorder quests in this zone.", .72, .80, .80, true)
            if row.zoneEntry.kind and Tracker.CanChangeRoute() then
                GameTooltip:AddLine("Drop on a numbered party stop to add this quest.", .72, .80, .80, true)
            end
            GameTooltip:Show()
        elseif RouteRows.Draggable(row) then
            GameTooltip:AddLine("Drag to reorder waypoints · Custom route", .72, .80, .80, true)
            if panel.removeWaypoint then
                GameTooltip:AddLine("Drag off the list to remove. Recalculate to restore.", .72, .80, .80, true)
            end
            GameTooltip:Show()
        end
    end)
end

function RouteRows.HideUnused(rows, used)
    for i = used + 1, #rows do
        local row = rows[i]
        if row.portraitID then RouteRows.UpdatePortrait(row, nil) end
        row:Hide()
    end
end

function RouteRows.RefreshPortraits(unit)
    addon.MinimapOverlay.RefreshQuestModels(unit)
    for _, rows in ipairs({panel.rows, panel.taskRows}) do
        for _, row in ipairs(rows) do
            if row.portraitID and (not unit or row.portraitUnit == unit) then
                RouteRows.UpdatePortrait(row, row.portraitID, unit ~= nil)
            end
        end
    end
end

function RouteRows.Decorate(row)
    row.focusWash = row:CreateTexture(nil, "BACKGROUND")
    row.focusWash:SetAllPoints(row)
    row.focusWash:Hide()
    row.rule = row:CreateTexture(nil, "ARTWORK")
    row.rule:SetPoint("TOPLEFT")
    row.rule:SetPoint("BOTTOMLEFT")
    row.rule:SetWidth(2)
end

-- Reserve portrait space only in open details.
function RouteRows.LayoutPortrait(row, expanded, questID, top)
    local id = expanded and RouteRows.StopCreature(row.waypoint, questID) or nil
    RouteRows.UpdatePortrait(row, id)
    if not row.portraitReady then return 0, 0 end
    local model = row.stopPortrait
    model:SetPoint("TOPLEFT", row, "TOPLEFT", QUEST_TITLE_INSET, -top)
    return model:GetWidth() + 6, top + model:GetHeight()
end

function RouteRows.TitleHeight(row, label)
    local _, fontSize = label:GetFont()
    local size = math.min(16, fontSize or 12)
    row.disclosure:SetSize(size, size)
    return math.max(size, label:GetStringHeight())
end

function RouteRows.Accent(row, current, color)
    row.focusWash:SetShown(current)
    row.rule:SetWidth(current and 4 or 2)
    if current then TextureColor(row.focusWash, "accent", .18) end
    if color then
        row.rule:SetColorTexture(color[1], color[2], color[3], 1)
    elseif current then
        TextureColor(row.rule, "accent", 1)
    else
        TextureColor(row.rule, "detail", 0.5)
    end
end

function RouteRows.NumberedTitle(title, index, current)
    local prefix = current and ColorCode("accent") .. "NOW|r   " or ""
    return prefix .. string.format("%s%d.|r  %s", ColorCode("accent"), index, title)
end

function RouteRows.DistanceText(distanceSq)
    return distanceSq and string.format("%.0f yd", math.sqrt(distanceSq)) or "Distance unknown"
end

function RouteRows.LayoutDistance(row, height, indent, distanceSq, showUnknown)
    if not distanceSq and not showUnknown then
        if row.distance then row.distance:Hide() end
        return height
    end
    if not row.distance then
        row.distance = TrackerText.New(row, "GameFontHighlightSmall", "objective")
        ThemeText(row.distance, "detail")
    end
    local label = row.distance
    label:SetPoint("TOPLEFT", indent, -height - 2)
    label:SetPoint("TOPRIGHT", -(row.detailRightInset or QUEST_RIGHT_INSET), -height - 2)
    label:SetText(RouteRows.DistanceText(distanceSq))
    label:Show()
    return height + 2 + label:GetStringHeight()
end

local function CreateQuestRow()
    local row = CreateFrame("Frame", nil, panel.content)
    row:SetScript("OnEnter", EnterQuestRow)
    if row.EnableMouseMotion then
        row:EnableMouse(false)
        row:EnableMouseMotion(true)
    else
        row:EnableMouse(true)
    end
    RouteRows.Decorate(row)
    row.header = CreateFrame("Button", nil, row)
    row.header:SetPoint("TOPLEFT", QUEST_TITLE_INSET, 0)
    row.header:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, 0)
    row.detailRightInset = QUEST_RIGHT_INSET
    row.disclosure = IconButton(row, "Interface\\Buttons\\UI-PlusButton-UP", "Keep quest details open", function()
        local id = row.header.questID
        local choices = bankOnly and bankDisclosures or questDisclosures
        if not row.detailsExpanded then
            choices[id] = true
        elseif row.autoExpanded then
            choices[id] = false
        else
            choices[id] = nil
        end
        local hover = panel.questHover
        if hover and hover.row == row and hover.questID == id then hover.dismissed = row.detailsExpanded end
        ResetIdleFade(panel)
        QueueRefresh()
    end)
    row.disclosure:SetSize(16, 16)
    row.disclosure:SetPoint("TOPLEFT", 6, 0)
    row.disclosure:HookScript("OnEnter", function() EnterQuestRow(row) end)
    row.header.label = TrackerText.New(row.header, "GameFontNormal", "quest")
    row.header.label:SetPoint("TOPLEFT")
    row.header.label:SetPoint("TOPRIGHT")
    row.header.party = TrackerText.New(row.header, "GameFontHighlightSmall", "party")
    row.header.partyChips = {}
    row.header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.header:SetScript("OnClick", function(self, button)
        if self.dragged or self.partyOnly then return end
        if button == "LeftButton" and self.stopNumber and IsControlKeyDown and IsControlKeyDown()
            and addon.SocialReactions and addon.SocialReactions.ToggleNarration(self.questID) then return end
        if button == "RightButton" then
            if inspectActions and self.questID then Tracker.ShowQuestInspector(self.questID, self.questTitle) end
        elseif not self.pickup and self.questID then
            if button == "LeftButton" and _G.IsShiftKeyDown and _G.IsShiftKeyDown() and addon.PartyShare then
                addon.PartyShare.OpenSingle(self.questID)
            elseif QuestMapFrame_OpenToQuestDetails then
                QuestMapFrame_OpenToQuestDetails(self.questID)
            end
        end
    end)
    local function AddPartyStop(self)
        local stop = self.partyStop
        if not stop then return end
        local color = stop.partyColor or addon.Gathering.LegColor(nil, stop)
        GameTooltip:AddLine("For " .. stop.partyMembers, color[1], color[2], color[3], true)
    end
    row.header:SetScript("OnEnter", function(self)
        if self.partyOnly then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.questTitle)
            AddPartyStop(self)
            GameTooltip:AddLine(RouteRows.DistanceText(self.routedDistanceSq), .72, .80, .80)
            GameTooltip:Show()
            return
        end
        EnterQuestRow(row)
        if self.pickup then
            local pickup = self.pickup
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(self.questTitle)
            GameTooltip:AddLine(PickupAction(pickup), 1, 0.83, 0.40, true)
            if pickup.pickupReason then GameTooltip:AddLine(pickup.pickupReason, 1, 0.83, 0.40, true) end
            if pickup.pickupGiverName then GameTooltip:AddLine(pickup.pickupGiverName, 1, 1, 1, true) end
            if pickup.pickupHint then GameTooltip:AddLine(pickup.pickupHint, 0.72, 0.80, 0.80, true) end
            if pickup.kind == "possiblePickup" then
                GameTooltip:AddLine("Database location. The offer has not been confirmed in game.", 0.72, 0.80, 0.80, true)
            end
            AddPartyStop(self)
            AddQuestHints()
            GameTooltip:Show()
            return
        end
        if not self.questID or (not IsInGroup() and not self.gameDistanceSq and not inspectActions) then return end
        local canShare = addon.PartyShare and addon.PartyShare.CanOpenSingle(self.questID)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if IsInGroup() and GameTooltip.SetQuestPartyProgress then
            GameTooltip:SetQuestPartyProgress(self.questID)
            if GameTooltip:IsShown() then
                AddPartyStop(self)
                AddDistanceDetails(self)
                AddQuestHints(canShare)
                GameTooltip:Show()
                return
            end
        end
        if self.partyLines or self.gameDistanceSq or inspectActions or self.partyStop or canShare then
            GameTooltip:SetText(self.questTitle)
            for _, line in ipairs(self.partyLines or {}) do GameTooltip:AddLine(line, 1, 1, 1, true) end
            AddPartyStop(self)
            AddDistanceDetails(self)
            AddQuestHints(canShare)
            GameTooltip:Show()
        end
    end)
    row.header:SetScript("OnLeave", HideTooltip)
    row.header:SetScript("OnHide", HideTooltip)
    RouteRows.EnableDrag(row.header, row)
    row.objectives = {}
    row.itemLines = {}
    return row
end

local function CreatePartyChip(header)
    local chip = CreateFrame("Frame", nil, header)
    chip:SetHeight(PARTY_PORTRAIT_SIZE)
    chip.portrait = chip:CreateTexture(nil, "ARTWORK")
    chip.portrait:SetSize(PARTY_PORTRAIT_SIZE, PARTY_PORTRAIT_SIZE)
    chip.portrait:SetPoint("LEFT")
    chip.label = TrackerText.New(chip, "GameFontHighlightSmall", "party")
    chip.label:SetPoint("LEFT", chip.portrait, "RIGHT", 4, 0)
    chip.label:SetPoint("RIGHT", chip, "RIGHT", 0, 0)
    chip.label:SetWordWrap(false)
    return chip
end

local function UpdatePartyPortrait(chip, member)
    local version = partyPortraitVersion[member.unit]
    if chip.unit == member.unit and chip.name == member.name and chip.portraitVersion == version
        and chip.rosterVersion == partyRosterVersion then return end
    chip.unit, chip.name = member.unit, member.name
    chip.portraitVersion, chip.rosterVersion = version, partyRosterVersion
    addon.PartyProgress.DrawPortrait(chip.portrait, member.unit)
end

local function LayoutParty(row, members, headerHeight)
    local header = row.header
    local prefix, chips = header.party, header.partyChips
    if not members or #members == 0 then
        prefix:Hide()
        HideUnusedLines(chips, 0)
        return headerHeight
    end
    local top = headerHeight + 3
    local width = header:GetWidth()
    local detailIndent = QUEST_DETAIL_INSET - QUEST_TITLE_INSET
    prefix:ClearAllPoints()
    prefix:SetPoint("TOPLEFT", header, "TOPLEFT", detailIndent, -top - 1)
    prefix:SetText("Party")
    TextColor(prefix, "detail")
    prefix:Show()
    local indent = detailIndent + math.ceil(prefix:GetStringWidth()) + 7
    local lineHeight = math.max(PARTY_PORTRAIT_SIZE, math.ceil(prefix:GetStringHeight()) + 1)
    local x, y = indent, top
    for index, member in ipairs(members) do
        local chip = chips[index] or CreatePartyChip(header)
        chips[index] = chip
        local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[member.classFile]
        if color then
            -- Lift the darker class colors enough to read on the tracker background.
            chip.label:SetTextColor(0.24 + 0.76 * color.r, 0.24 + 0.76 * color.g, 0.24 + 0.76 * color.b)
        else
            TextColor(chip.label, "detail")
        end
        local role = (member.state == "ready" or member.state == "done") and "complete" or "text"
        chip.label:SetText(member.name .. "  " .. ColorCode(role) .. (member.state == "ready" and "Ready" or member.summary) .. "|r")
        local nameWidth = chip.label.GetUnboundedStringWidth and chip.label:GetUnboundedStringWidth() or chip.label:GetStringWidth()
        local chipWidth = math.min(width - indent, PARTY_PORTRAIT_SIZE + 4 + math.ceil(nameWidth))
        if x > indent and x + chipWidth > width then
            x, y = indent, y + lineHeight + PARTY_ROW_GAP
        end
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", header, "TOPLEFT", x, -y)
        chip:SetWidth(chipWidth)
        chip:SetHeight(lineHeight)
        UpdatePartyPortrait(chip, member)
        chip:Show()
        x = x + chipWidth + PARTY_MEMBER_GAP
    end
    HideUnusedLines(chips, #members)
    return y + lineHeight
end

local function LayoutQuest(row, quest, stopNumber, inventory, partyStop)
    local pickup, partyOnly = quest.pickup, quest.partyOnly
    if row.header.questID ~= quest.id or row.header.pickup ~= pickup or row.header.partyOnly ~= partyOnly then
        HideTooltip(row.header)
    end
    row.header.questID, row.header.stopNumber = quest.id, stopNumber
    row.header.pickup = pickup
    row.header.partyStop, row.header.partyOnly = partyStop, partyOnly
    row.header.questTitle, row.header.partyLines = quest.title, quest.partyLines
    local waypointDistance = routedDistances and (partyStop and routedDistances[partyStop]
        or row.waypoint and row.waypoint.objectiveIndex and routedDistances[row.waypoint]
        or not partyOnly and stopNumber and routedDistances[quest.id])
    local displayDistance = (not stopNumber and quest.distanceSq) or waypointDistance
    row.header.routedDistanceSq = waypointDistance
    row.header.gameDistanceSq = stopNumber and not partyOnly and not pickup and addon.PartyProgress.QuestDistanceSq(quest.id) or nil
    local title = quest.title
    if quest.level and quest.level > 0 then title = string.format("[%d] %s", quest.level, title) end
    local current = not panel.joining and stopNumber == 1 and (partyOnly or quest.id == panel.focusID)
    if stopNumber then title = RouteRows.NumberedTitle(title, stopNumber, current) end
    local complete = not partyOnly and not pickup and C_QuestLog.IsComplete(quest.id)
    complete = Readable(complete) and complete
    local detailDistance, hadWaypoint
    local currentObjective = current and not partyOnly and not complete and not pickup
    if panel.detailRadiusSq and not bankOnly and not partyOnly then
        hadWaypoint = NearestDetailDistance(quest.id) ~= nil
        local native = row.header.gameDistanceSq or not stopNumber and quest.distanceSq
        detailDistance = DetailDistance(quest.id, pickup, currentObjective, native, not stopNumber)
    end
    local expanded, automatic, near
    if not partyOnly then
        expanded, automatic, near = QuestDetailsExpanded(quest.id, detailDistance, complete,
            inventory and inventory.bankQuests[quest.id])
    end
    row.detailsNear, row.hadDetailWaypoint, row.currentObjective = near, hadWaypoint, currentObjective
    local hover = panel.questHover
    local preview = not partyOnly and not expanded and hover and hover.row == row
        and hover.questID == quest.id and not hover.dismissed
    local collapsed = not (expanded or preview)
    if row.detailsExpanded ~= expanded then
        row.disclosure:SetNormalTexture(expanded and "Interface\\Buttons\\UI-MinusButton-UP" or "Interface\\Buttons\\UI-PlusButton-UP")
        row.disclosure.tooltip = expanded and "Hide quest details" or "Keep quest details open"
    end
    row.disclosure:SetShown(not partyOnly)
    row.detailsExpanded, row.autoExpanded = expanded, automatic
    row.previewExpanded, row.collapsed = preview, collapsed
    local narrationWidth = ItemRows.LayoutNarration(row, not collapsed and stopNumber and quest.id)
    local shareWidth = ItemRows.LayoutShare(row, not bankOnly and not pickup and not partyOnly and stopNumber and quest.id)
    local iconHeight = LayoutQuestUseIcon(row, quest, complete, expanded, narrationWidth, shareWidth)
    row.readyPrefix, row.readySuffix, row.readyObjective, row.readyPulsing = nil, nil, nil, nil
    local pulse = panel.readyPulses[quest.id]
    local risk = complete and (quest.nearGrey or QuestLoomRouter.UrgentTurnIn(quest)) and " · Near grey" or ""
    if collapsed and complete then
        row.readyPrefix = title .. "  "
        title = "Ready" .. risk .. "|r"
        for _, member in ipairs(quest.sharedMembers or {}) do
            if member.state == "working" then
                title = title .. "  " .. ColorCode("detail") .. "Party in progress|r"
                break
            end
        end
    elseif collapsed and pickup then
        title = title .. "  " .. ColorCode(pickup.kind == "possiblePickup" and "possible" or "pickup") .. PickupAction(pickup) .. "|r"
    end
    local inSearchArea = currentObjective and panel.inSearchArea
    if inSearchArea then
        title = title .. "  " .. ColorCode("detail") .. "In search area|r"
    end
    if row.readyPrefix then
        row.readySuffix = title
        ReadyPulse.Draw(row, pulse)
    else
        row.header.label:SetText(title)
    end
    local headerHeight = RouteRows.TitleHeight(row, row.header.label)
    if shareWidth > 0 then headerHeight = math.max(headerHeight, row.share:GetHeight()) end
    headerHeight = LayoutParty(row, not collapsed and quest.sharedMembers, headerHeight)
    row.header:SetHeight(headerHeight)

    local partyColor = partyStop and (partyStop.partyColor or addon.Gathering.LegColor(nil, partyStop))
    RouteRows.Accent(row, current, partyColor)
    QuestTitleColor(row.header.label, quest.difficulty, current and "accent" or "quest")

    local used, height = 0, headerHeight
    if current and not partyOnly and panel.focusMembers and #panel.focusMembers > 0 then
        local progress = panel.partyProgress
        progress:ClearAllPoints()
        progress:SetPoint("TOPLEFT", row.header, "BOTTOMLEFT", 0, -3)
        progress:SetPoint("TOPRIGHT", row.header, "BOTTOMRIGHT", 0, -3)
        panel.hasPartySummary = true
        height = height + 3 + math.ceil(progress:GetStringHeight())
    end
    if narrationWidth > 0 then
        row.narration:SetPoint("TOPLEFT", row, "TOPRIGHT", -row.detailRightInset + 4, -height - 2)
        iconHeight = math.max(iconHeight, height + 2 + row.narration:GetHeight())
    end
    local portraitWidth, portraitBottom = RouteRows.LayoutPortrait(row, not collapsed, quest.id, height + 3)
    if collapsed then
        if row.distance then row.distance:Hide() end
        ItemRows.HideUnusedObjectives(row, 0)
        HideUnusedLines(row.itemLines, 0)
        row:SetHeight(height)
        return height
    end
    local owner = quest.sharedMembers and "You · " or ""
    local group = inventory and inventory.byQuest[quest.id]
    local entryForObjective = addon.QuestItems and addon.QuestItems.EntryForObjective
    local mergedEntries
    local function AddObjective(text, role, entry)
        height = height + (used == 0 and 3 or 2)
        if entry then
            if entry.count > 0 then
                text = text .. "  " .. ColorCode("pickup") .. "· Withdraw " .. entry.count .. "|r"
            elseif entry.shared then
                text = text .. "  " .. ColorCode("pickup") .. "· Shared bank pickup|r"
            end
            mergedEntries = mergedEntries or {}
            mergedEntries[entry] = true
        end
        used = used + 1
        local label = row.objectives[used]
        if not label then
            label = NewText(row, "GameFontHighlight")
            row.objectives[used] = label
        end
        local font = (pickup or role == "detail") and "GameFontHighlightSmall" or "GameFontHighlight"
        if label.objectiveFont ~= font then
            label:SetFontObject(font)
            TrackerText.Style(label, font, "objective")
            label.objectiveFont = font
        end
        label:ClearAllPoints()
        local indent = QUEST_DETAIL_INSET
        if portraitWidth > 0 then
            indent = QUEST_TITLE_INSET + portraitWidth + (entry and ItemRows.objectiveIconSize + 4 or 0)
        end
        label:SetPoint("TOPLEFT", indent, -height)
        label:SetPoint("TOPRIGHT", -row.detailRightInset, -height)
        label:SetText(text)
        TextColor(label, role or "text")
        label:Show()
        local itemHeight = ItemRows.LayoutObjectiveIcon(row, label, entry, inventory, group and group.title or quest.title)
        height = height + math.max(label:GetStringHeight(), itemHeight)
    end

    if pickup then
        local action = PickupAction(pickup)
        local color = ColorCode(pickup.kind == "possiblePickup" and "possible" or "pickup")
        AddObjective(color .. action .. "|r" .. (pickup.pickupGiverName and (" · " .. pickup.pickupGiverName) or ""))
        if pickup.pickupReason then AddObjective(pickup.pickupReason, "detail") end
        if pickup.pickupHint then AddObjective(pickup.pickupHint, "detail") end
    elseif complete then
        AddObjective(owner .. "Ready to turn in" .. risk, "complete")
        row.readyObjective = row.objectives[used]
        local point = routePriorities and routePriorities[quest.id] or row.waypoint
        if point and point.floorHint then AddObjective(point.floorHint, "detail") end
        if pulse then ReadyPulse.Draw(row, pulse) end
    else
        local objectives = C_QuestLog.GetQuestObjectives(quest.id)
        if Readable(objectives) and type(objectives) == "table" then
            local classify = addon.QuestieLocations and addon.QuestieLocations.ObjectiveAction
            local numbers = not bankOnly and panel.objectiveNumbers and panel.objectiveNumbers[quest.id]
            for index, objective in ipairs(objectives) do
                local text, finished = objective.text, objective.finished
                if Readable(text) and type(text) == "string" and text ~= "" then
                    local entry = group and entryForObjective and entryForObjective(group, objective)
                    local role = Readable(finished) and finished and "complete" or nil
                    local action = classify and classify(objective.type, text)
                    if action then
                        local icon = addon.MinimapOverlay.ObjectiveIcons[action]
                        text = "|T" .. icon.fallback .. ":0|t " .. text
                    end
                    if numbers and numbers[index] and not role then
                        text = ColorCode("accent") .. "#" .. numbers[index] .. "|r " .. text
                    end
                    AddObjective((used == 0 and owner or "") .. text, role, entry)
                end
            end
        end
        if used == 0 then AddObjective(owner .. "In progress") end
    end
    if quest.estimate then
        AddObjective(QuestLoomRouter.EstimateLabel(quest.estimate), "detail")
    end
    ItemRows.HideUnusedObjectives(row, used)

    local indent = portraitWidth > 0 and QUEST_TITLE_INSET + portraitWidth or QUEST_DETAIL_INSET
    height = RouteRows.LayoutDistance(row, height, indent, not inSearchArea and displayDistance,
        not inSearchArea and (quest.dungeonContext or stopNumber))
    local usedItems = 0
    local entries = group and group.items
    if entries then
        for _, entry in ipairs(entries) do
            if not mergedEntries or not mergedEntries[entry] then
                if usedItems == 0 then height = height + 2 end
                usedItems = usedItems + 1
                height = ItemRows.LayoutInventory(row, entry, inventory, usedItems, height, QUEST_DETAIL_INSET + portraitWidth, group.title)
            end
        end
    end
    HideUnusedLines(row.itemLines, usedItems)
    height = math.max(height, iconHeight, portraitBottom)
    row:SetHeight(height)
    return height
end

local function LayoutAbandoned(inventory, offset, width, partyFiltered)
    local section = panel.abandoned
    if bankOnly or GetDungeonFocus() or next(Tracker.RouteOptions().areas or selectedLocations) or partyFiltered or not inventory then
        section:Hide()
        return offset
    end
    section:ClearAllPoints()
    section:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
    section:SetWidth(width)
    local expanded = options.abandonedItemsExpanded
    local groups = inventory.abandoned
    local count = inventory.abandonedCount or 0
    section.header.label:SetText((expanded and "−  " or "+  ") .. "Abandoned quests · " .. (groups and #groups or 0)
        .. "  ·  " .. count .. (count == 1 and " item" or " items"))
    section.message:Hide()
    local height, usedTitles, usedItems = math.max(24, math.ceil(section.header.label:GetStringHeight()) + 6), 0, 0
    section.header:SetHeight(height - 2)
    local empty = expanded and (not groups or #groups == 0)
    section.empty:SetShown(empty == true)
    if empty then
        section.empty:SetPoint("TOPLEFT", 8, -height)
        section.empty:SetPoint("TOPRIGHT", -4, -height)
        height = height + section.empty:GetStringHeight() + 4
    elseif expanded then
        for _, group in ipairs(groups) do
            usedTitles = usedTitles + 1
            local title, button = section.titles[usedTitles], section.buttons[usedTitles]
            if not title then
                title = TrackerText.New(section, "GameFontNormalSmall", "quest")
                button = Button(section, "", 112, function(self)
                    if not Tracker.CanChangeRoute() then return end
                    section.messageID = self.questID
                    if self.chosen then
                        section.actions.makeNext(self.questID, false)
                        section.error = nil
                    else
                        section.error = section.actions.restartQuest(self.questID)
                    end
                    QueueRefresh()
                end)
                section.titles[usedTitles], section.buttons[usedTitles] = title, button
            end
            button.questID = group.id
            button.chosen = routeStops[1] and routeStops[1].manualQuestID == group.id
            button:SetText(button.chosen and "Clear next" or "Add waypoint")
            button:SetEnabled(Tracker.CanChangeRoute())
            button:ClearAllPoints()
            button:SetPoint("TOPRIGHT", -4, -height)
            button:Show()
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", 8, -height - 4)
            title:SetPoint("TOPRIGHT", button, "TOPLEFT", -6, -4)
            title:SetText(group.title)
            TextColor(title, "quest")
            title:Show()
            height = height + math.max(21, title:GetStringHeight() + 4) + 3
            if section.messageID == group.id and section.error then
                section.message:ClearAllPoints()
                section.message:SetPoint("TOPLEFT", 8, -height)
                section.message:SetPoint("TOPRIGHT", -4, -height)
                section.message:SetText(section.error)
                section.message:Show()
                height = height + section.message:GetStringHeight() + 3
            end
            for _, entry in ipairs(group.items) do
                usedItems = usedItems + 1
                height = ItemRows.LayoutInventory(section, entry, inventory, usedItems, height, 14, group.title)
            end
            height = height + 5
        end
    end
    HideUnusedLines(section.titles, usedTitles)
    HideUnusedLines(section.buttons, usedTitles)
    HideUnusedLines(section.itemLines, usedItems)
    section:SetHeight(height)
    section:Show()
    return offset + height
end

function RouteRows.RecipeCounts(recipe)
    local loot = addon.GuildLootView
    local result = loot and loot.WaypointLearners and loot.WaypointLearners(recipe.id, QueueRefresh)
    if not result then return "Checking learners..." end
    if not result.recipe then return "Learning requirements unknown" end
    local personal = addon.ProfessionRoutes.ReadyCount(recipe, result.recipe)
    return ("Can learn now · Guildmates %d · Yours %d"):format(result.guild, personal)
end

function RouteRows.RecipeIcon(stop)
    local recipes = stop.recipeItems
    local icon = addon.ProfessionRoutes.ItemIcon(stop)
    -- A zero texture height follows the title font, including at compact sizes.
    return "|T" .. icon .. ":0|t" .. (#recipes > 1 and (" ×" .. #recipes) or "") .. (stop.recipeSeenAt and "" or "?")
end

-- A merchant or gathering node has no quest ID. Keep its controls and hover
-- details separate from quest log actions, item buttons and party progress.
function RouteRows.CreateTask()
    local row = CreateFrame("Button", nil, panel.content)
    RouteRows.Decorate(row)
    row.label = TrackerText.New(row, "GameFontNormal", "quest")
    row.label:SetPoint("TOPLEFT", QUEST_TITLE_INSET, 0)
    row.label:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, 0)
    row.detail = TrackerText.New(row, "GameFontHighlightSmall", "objective")
    row.detail:SetPoint("TOPRIGHT", row.label, "BOTTOMRIGHT", 0, -4)
    ThemeText(row.detail, "text")
    row.gearLines = {}
    local function Toggle()
        row.open = not row.expanded
        ResetIdleFade(panel)
        QueueRefresh()
    end
    row.disclosure = IconButton(row, "Interface\\Buttons\\UI-PlusButton-UP", "Show task details", Toggle)
    row.disclosure:SetSize(16, 16)
    row.disclosure:SetPoint("TOPLEFT", 6, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if self.dragged then return end
        if button == "RightButton" then
            if self.stop.mapKey then Tracker.RemoveMapWaypoint(self.stop) end
        else Toggle() end
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(self.stop.label)
        Tracker.AddStopEntries(GameTooltip, self.stop, { titleShown = true })
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnHide", HideTooltip)
    RouteRows.EnableDrag(row, row)
    return row
end

function RouteRows.GearLine(item)
    return item.name .. (item.rate and (" · " .. item.rate) or "")
end

-- Each drop needs its own hit area, including when a long name wraps.
function RouteRows.CreateGearLine(row)
    local line = CreateFrame("Button", nil, row)
    line.label = TrackerText.New(line, "GameFontHighlightSmall", "objective")
    line.label:SetPoint("TOPLEFT")
    line.label:SetPoint("TOPRIGHT")
    ThemeText(line.label, "text")
    line:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    line:SetScript("OnClick", row:GetScript("OnClick"))
    line:SetScript("OnEnter", function(self)
        local item = self.item
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink("item:" .. item.id)
        GameTooltip:AddLine("From " .. row.stop.label .. (item.rate and (" · " .. item.rate) or ""), .68, .77, .78, true)
        GameTooltip:Show()
        if _G.GameTooltip_ShowCompareItem then pcall(_G.GameTooltip_ShowCompareItem, GameTooltip) end
    end)
    line:SetScript("OnLeave", HideTooltip)
    line:SetScript("OnHide", HideTooltip)
    return line
end

function RouteRows.LayoutBankButton(row)
    local bank = row.stop.kind == "bank" and panel.withdrawBank ~= nil
    local button = row.bankPickup
    if bank and not button then
        button = CreateFrame("Button", nil, row)
        row.bankPickup = button
        ItemRows.StyleButton(button)
        button.icon:SetTexture(addon.BankRoute.WorldMarker.fallback)
        button:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, -1)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Bank pickup")
            GameTooltip:AddLine(row.stop.detail, 1, 1, 1, true)
            if addon.BankWindow.GetPersonalPanel() then
                GameTooltip:AddLine("Click to withdraw the listed quest items.", .6, 1, .6, true)
            else
                GameTooltip:AddLine("Open your personal bank to withdraw these items.", 1, .8, .4, true)
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", HideTooltip)
        button:SetScript("OnHide", HideTooltip)
        button:SetScript("OnClick", function(self)
            HideTooltip(self)
            if row.stop.kind == "bank" then panel.withdrawBank(row.stop) end
        end)
    end
    if button then
        button:SetShown(bank)
        if bank then button.icon:SetDesaturated(not addon.BankWindow.GetPersonalPanel()) end
        row.label:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET - (bank and QUEST_USE_ICON_SIZE + 5 or 0), 0)
    end
    return bank and QUEST_USE_ICON_SIZE + 2 or 0
end

function RouteRows.LayoutTask(row, entry)
    local stop, current = entry.task, not panel.joining and entry.stopIndex == 1
    local key = stop.mapKey or stop.nodeKey or (stop.kind .. ":" .. stop.mapID .. ":" .. (stop.vendorGiver or stop.label))
    if row.stop ~= stop then HideTooltip(row) end
    if row.key ~= key then row.key, row.open = key, nil end
    row.stop = stop
    local buttonHeight = RouteRows.LayoutBankButton(row)
    local expanded = row.open == true or (row.open == nil and current)
    local style = addon.Gathering.Styles[stop.profession]
    RouteRows.Accent(row, current, style)
    if style then row.label:SetTextColor(style[1], style[2], style[3])
    else TextColor(row.label, current and "accent" or "quest") end
    local action = stop.kind == "book" and "Library book" or stop.kind == "vendor" and "Sell items"
        or stop.mapKey and "Map pin"
        or stop.kind == "corpse" and "Recover"
        or stop.kind == "bank" and "Bank pickup"
        or stop.kind == "trainer" and "Train" or stop.kind == "gear" and "Farm gear" or style and "Gather" or ""
    if stop.recipeItems and #stop.recipeItems > 0 then
        local buy = RouteRows.RecipeIcon(stop)
        action = action == "" and buy or action .. " · " .. buy
    end
    local label = stop.label
    if stop.mapIcon then label = "|T" .. stop.mapIcon .. ":14:14|t " .. label end
    local title = RouteRows.NumberedTitle(label .. " · " .. action, entry.stopIndex, current)
    row.label:SetText(title)
    local height = RouteRows.TitleHeight(row, row.label)
    row.disclosure:SetNormalTexture(expanded and "Interface\\Buttons\\UI-MinusButton-UP" or "Interface\\Buttons\\UI-PlusButton-UP")
    row.disclosure.tooltip = expanded and "Hide task details" or "Show task details"
    row.expanded = expanded
    local portraitWidth, portraitBottom = RouteRows.LayoutPortrait(row, expanded, nil, height + 4)
    local used = 0
    row.detail:SetShown(expanded and stop.kind ~= "gear")
    if expanded and stop.kind == "gear" then
        height = height + 4
        for i, item in ipairs(stop.gearItems) do
            local line = row.gearLines[i] or RouteRows.CreateGearLine(row)
            row.gearLines[i], used = line, i
            if line.item and line.item.id ~= item.id then HideTooltip(line) end
            line.item = item
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", QUEST_TITLE_INSET + portraitWidth, -height)
            line:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, -height)
            line.label:SetText(RouteRows.GearLine(item))
            local size = line.label:GetStringHeight() + (i < #stop.gearItems and 2 or 0)
            line:SetHeight(size)
            line:Show()
            height = height + size
        end
    elseif expanded then
        local lines = {}
        if stop.kind == "vendor" then lines[#lines + 1] = QuestLoomRouter.StopReason(stop) end
        if stop.detail then lines[#lines + 1] = stop.detail end
        for _, recipe in ipairs(stop.recipeItems or {}) do
            lines[#lines + 1] = recipe.name .. "\n    " .. RouteRows.RecipeCounts(recipe)
        end
        row.detail:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", portraitWidth, -4)
        row.detail:SetText(table.concat(lines, "\n"))
        height = height + 4 + row.detail:GetStringHeight()
    end
    HideUnusedLines(row.gearLines, used)
    height = RouteRows.LayoutDistance(row, height, QUEST_TITLE_INSET + portraitWidth, expanded and entry.distanceSq, expanded)
    height = math.max(height, portraitBottom, buttonHeight)
    row:SetHeight(height)
    return height
end

function RouteRows.Merge(quests, routePositions, nearbyOnly, focus)
    if bankOnly then return quests end
    local routing = Tracker.RouteOptions()
    local rangeSq = routing.partyNearbyRange ^ 2
    local extras, known = {}, {}
    for _, quest in ipairs(quests) do known[quest.id] = true end
    for index, stop in ipairs(routeStops) do
        if stop.mapKey or stop.kind == "gear" or not focus and (stop.kind == "book" or stop.kind == "vendor" or stop.kind == "recipe"
            or stop.kind == "trainer" or stop.kind == "bank" or stop.profession) then
            local distanceSq = routedDistances and routedDistances[stop]
            if not nearbyOnly or (index == 1 and stop.kind == "bank") or (distanceSq and distanceSq <= rangeSq) then
                extras[#extras + 1] = { task = stop, stopIndex = index, distanceSq = distanceSq }
            end
        end
        for _, pickup in ipairs(stop.pickups or {}) do
            local id = pickup.questID
            local accepted = C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(id)
            local distanceSq = waypointDistances and waypointDistances[id]
            if not known[id] and Readable(accepted) and not accepted
                and QuestLoomRouter.WithinDifficulty(pickup.difficulty, routing.questDifficulty)
                and (not nearbyOnly or (distanceSq and distanceSq <= rangeSq)) then
                extras[#extras + 1] = { id = id, title = pickup.title, pickup = pickup, distanceSq = distanceSq,
                    level = pickup.level, difficulty = pickup.difficulty, stopIndex = index }
                known[id] = true
            end
        end
    end
    if #extras == 0 then return quests end
    local merged, nextExtra = {}, 1
    for _, quest in ipairs(quests) do
        while extras[nextExtra] and extras[nextExtra].stopIndex < (routePositions[quest.id] or math.huge) do
            merged[#merged + 1], nextExtra = extras[nextExtra], nextExtra + 1
        end
        merged[#merged + 1] = quest
    end
    for index = nextExtra, #extras do merged[#merged + 1] = extras[index] end
    return merged
end

function Tracker.QuestArea(id, header, point, index, focus, cache, viewedMap)
    local stop = routeStops[index]
    local mapID = stop and stop.mapID or point and point.mapID
    return addon.QuestieLocations.QuestListLocation(id, header, mapID, focus, cache, viewedMap)
end

-- The Blizzard checkboxes follow the actual player, including while browsing
-- another region or with the tracker collapsed. Never use a browsed map here.
function Tracker.SyncWatches(positions, snapshot)
    local area, log, locations = panel.currentArea, C_QuestLog, addon.QuestieLocations
    if not area or not options.trackerEnabled or addon.AurasRestricted() then return end
    panel.watchDirty = nil
    if not (log.AddQuestWatch and log.RemoveQuestWatch and log.GetNumQuestWatches
        and log.GetQuestIDForQuestWatchIndex) then return end
    local active = addon.QuestItems.GetActiveQuests(snapshot)
    if not active or not next(active) then return end
    local count = log.GetNumQuestWatches()
    if not Readable(count) or type(count) ~= "number" then return end
    local regionName
    if type(area) == "number" then
        local _, name = locations.RegionMap(area)
        if not name then return end
        regionName = name
    end
    local watched, desired = {}, {}
    for i = 1, count do
        local id = log.GetQuestIDForQuestWatchIndex(i)
        if not Readable(id) or type(id) ~= "number" or id <= 0 then return end
        watched[id] = true
    end
    for id, entry in pairs(active) do
        local info = entry.index and addon.QuestItems.LogInfo(entry.index, snapshot)
        if not info or (Readable(info.isHidden) and not info.isHidden) then
            if type(area) == "string" then
                local stop = routeStops[positions[id]] or (routePriorities and routePriorities[id])
                desired[id] = locations.MatchesDungeon(area, id, entry.header, stop and stop.mapID)
            elseif entry.header then
                -- Blizzard groups quests by their log heading. A local objective
                -- or turn-in can belong to an entirely different region.
                desired[id] = entry.header == regionName
            else
                desired[id] = locations.QuestRegionMap(id) == area
            end
        end
    end
    -- Free slots first. Leave matching watches intact to avoid event loops.
    for id in pairs(watched) do
        if active[id] and not desired[id] then pcall(log.RemoveQuestWatch, id) end
    end
    for id, match in pairs(desired) do
        if match and not watched[id] then pcall(log.AddQuestWatch, id) end
    end
end

local function GroupQuestLocations(quests, routePositions, focus)
    local locations = addon.QuestieLocations
    local grouped, byKey = {}, {}
    local spawnCache = {previous = panel.locationSources, sources = {},
        previousGroups = panel.locationGroups, groups = {}}
    local runs = RouteRows.Ordered() and {} or nil
    local viewedMaps, sourceMap
    if locations and locations.ViewedQuestMaps then
        viewedMaps, sourceMap = locations.ViewedQuestMaps(panel.currentArea)
    end
    -- Closing the world map can clear its POIs before the local context is
    -- restored. Keep only local markers for the same stage of active quests.
    local fresh = sourceMap and sourceMap == panel.currentArea and next(viewedMaps) ~= nil
    local previous, localPOIs = panel.localQuestPOIs, {}
    for _, quest in ipairs(quests) do
        local key, name
        if quest.task then
            if locations and locations.RegionMap then key, name = locations.RegionMap(quest.task.mapID) end
            key, name = key or quest.task.mapID, name or quest.task.mapName
        elseif locations and locations.QuestListLocation then
            local point = quest.pickup or (routePriorities and routePriorities[quest.id])
            local id = quest.id
            local viewed = viewedMaps and viewedMaps[id]
            if not quest.pickup then
                local ready = panel.questReadiness[id] == true
                if fresh and viewed == panel.currentArea then
                    localPOIs[id] = ready
                elseif not fresh and viewed == nil and previous and previous[id] == ready then
                    viewed, localPOIs[id] = panel.currentArea, ready
                end
            end
            key, name = Tracker.QuestArea(id, quest.header, point, routePositions[id], focus, spawnCache, viewed)
            if point and point.returnRegion and point.returnRegion == panel.currentArea
                and routePositions[id] and not next(selectedLocations) and not options.trackerAllAreas then
                key, name = locations.RegionMap(point.returnRegion)
            end
        end
        key, name = key or OTHER_LOCATION, name or "Other quests"
        local group = byKey[key]
        if not group then
            group = { key = key, name = name, quests = {} }
            grouped[#grouped + 1], byKey[key] = group, group
        end
        group.quests[#group.quests + 1] = quest
        -- Keep a single area menu entry, but allow a custom route to return
        -- to a region without pulling later stops ahead of earlier ones.
        if runs then
            local run = runs[#runs]
            if not run or run.key ~= key then
                run = { key = key, name = name, quests = {} }
                runs[#runs + 1] = run
            end
            run.quests[#run.quests + 1] = quest
        end
    end
    panel.locationSources, panel.localQuestPOIs = spawnCache.sources, localPOIs
    panel.locationGroups = spawnCache.groups
    local sharedAreas = Tracker.RouteOptions().areas
    local selected, names = sharedAreas or selectedLocations, {}
    for key in pairs(selected) do
        local name = byKey[key] and byKey[key].name
        if not name and (sharedAreas or panel.currentArea or bankOnly or focus) then
            if type(key) == "number" then
                local _, region
                if locations and locations.RegionMap then _, region = locations.RegionMap(key) end
                name = region or ("Map " .. key)
            else
                name = key == OTHER_LOCATION and "Other quests" or locations and locations.DungeonLabel(key) or key
            end
        end
        if name then names[#names + 1] = name
        elseif not sharedAreas then selected[key] = nil end
    end
    local current = not sharedAreas and not options.trackerAllAreas and not next(selected)
    if bankOnly or focus then selected = {}
    elseif current and panel.currentArea then selected = { [panel.currentArea] = true } end
    local showLocations = #grouped > 1 or (#grouped == 1 and grouped[1].key ~= OTHER_LOCATION)
    panel.areaGroups = grouped
    panel.areaLabel = current and "Current Region" or #names == 0 and "All areas"
        or #names == 1 and names[1] or #names .. " areas"
    return runs or grouped, next(selected) and selected or nil, showLocations
end

local function LayoutLocationHeader(index, title, offset)
    local header = panel.locationHeaders[index]
    if not header then
        header = CreateFrame("Frame", nil, panel.content)
        local label = TrackerText.New(header, "GameFontNormal", "zone")
        label:SetPoint("TOPLEFT", header, "TOPLEFT", 3, -1)
        label:SetPoint("TOPRIGHT", header, "TOPRIGHT", -3, -1)
        ThemeText(label, "accent")
        header.label = label

        local divider = header:CreateTexture(nil, "ARTWORK")
        divider:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 3)
        divider:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", 0, 3)
        divider:SetHeight(1)
        header.divider = divider
        panel.locationHeaders[index] = header
    end
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
    header:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -offset)
    header.label:SetText(title)
    local height = math.ceil(header.label:GetStringHeight()) + 10
    header:SetHeight(height)
    TextureColor(header.divider, "accent", .42)
    header:Show()
    return offset + height
end

local PARTY_STATES = {
    { "ready", "ready" }, { "done", "objectives done" }, { "working", "in progress" },
    { "shared", "on quest" }, { "absent", "off quest" }, { "offline", "offline" }, { "unknown", "unknown" },
}

local function UpdatePartySummary(statuses)
    if statuses then
        local online
        for _, member in ipairs(statuses) do
            if member.state ~= "offline" then online = true break end
        end
        if not online then statuses = nil end
    end
    panel.focusMembers = statuses
    panel.hasPartySummary = false
    if not statuses or #statuses == 0 then
        panel.partyProgress:Hide()
        panel.partyDetails:Hide()
        return
    end
    local you = "You · " .. addon.PartyProgress.PlayerStatus(panel.focusID)
    local party
    if #statuses == 1 then
        local member = statuses[1]
        party = member.name .. " · " .. (member.state == "shared" and "Progress unavailable" or member.summary)
    else
        local counts, parts = {}, {}
        for _, member in ipairs(statuses) do counts[member.state] = (counts[member.state] or 0) + 1 end
        for _, state in ipairs(PARTY_STATES) do
            if counts[state[1]] then parts[#parts + 1] = counts[state[1]] .. " " .. state[2] end
        end
        party = "Party · " .. table.concat(parts, ", ")
    end
    panel.partyProgress:SetText(you .. "    " .. party)
end

function Tracker.ExpandedQuests()
    if panel and panel:IsShown() and not options.trackerCollapsed then return panel.expandedQuests end
end

function Tracker.HoveredQuest()
    local hover = panel and panel.questHover
    if hover and not hover.dismissed and not bankOnly and hover.row.header.questID == hover.questID then
        return hover.questID
    end
end

function Tracker.ExpandedStops()
    if panel and panel:IsShown() and not options.trackerCollapsed then return panel.expandedStops end
end

-- Priorities contain the individual accepted quests at merged waypoints.
-- Credit each quest's projected work and hand-in once, in route order.
function RouteRows.LevelStop(positions)
    local remaining = panel.xpState.remaining
    if not options.trackerLevelLine or bankOnly or not remaining or remaining <= 0 then return end
    for index, stop in ipairs(routeStops) do
        if not stop.partyMembers or stop.partyForYou then
            for _, id in ipairs(stop.questIDs) do
                local quest = routePriorities and routePriorities[id]
                if positions[id] == index and quest and (quest.kind == "turnIn" or quest.kind == "objective") then
                    local reward = quest.estimate and quest.estimate.xp
                    if not reward then
                        local kills = quest.spawnPlan and quest.spawnPlan.killXP or 0
                        reward = (QuestLoomRouter.RewardXP(id) or 0) + kills
                    end
                    remaining = remaining - reward
                    if remaining <= 0 then return index end
                end
            end
        end
    end
end

if addon.Profiler then
    ReadyPulse.Observe = addon.Profiler.Wrap("Check tracker readiness", ReadyPulse.Observe)
    GroupQuestLocations = addon.Profiler.Wrap("Group tracker locations", GroupQuestLocations)
    Tracker.SyncWatches = addon.Profiler.Wrap("Sync tracker watches", Tracker.SyncWatches)
end

local function Refresh(snapshot)
    if not panel or not panel:IsShown() then return end
    -- Keep the visible drop targets stable until release. The router checks
    -- both stops against the latest plan before applying the move.
    if panel.dragging then
        panel.refreshAfterDrag = true
        return
    end
    Tracker.UpdateArea()
    if options.trackerCollapsed and not panel.watchDirty then return end
    local routePositions, hasPartyRoute = {}, false
    for index, stop in ipairs(routeStops) do
        for _, id in ipairs(stop.questIDs) do routePositions[id] = routePositions[id] or index end
        if stop.partyMembers then hasPartyRoute = true end
    end
    panel.hasPartyRoute = hasPartyRoute
    if not hasPartyRoute then panel.zoneRanks = nil end
    snapshot = snapshot or {}
    if panel.watchDirty then Tracker.SyncWatches(routePositions, snapshot) end
    if options.trackerCollapsed then return end
    for id in pairs(panel.remoteOpen) do panel.remoteOpen[id] = nil end
    local routing = Tracker.RouteOptions()
    local inventory = addon.QuestItems and addon.QuestItems.Get()
    local focus = GetDungeonFocus()
    local regional = not bankOnly and not focus and panel.currentArea ~= nil
    local preview = Tracker.Previewing()
    local nearbyOnly = not bankOnly and not focus and not preview and routing.partyNearbyOnly
    local quests, members, statuses = addon.PartyProgress.Collect(routing.partyQuestSort, nearbyOnly,
        routePositions, routePriorities, bankOnly and inventory and inventory.bankQuests or nil,
        waypointDistances, routing.partyNearbyRange, focus, sharedWith, requireAll,
        (routing.completionist and not bankOnly) or RouteRows.Ordered(),
        panel.focusAccepted and panel.focusID, not bankOnly and routing.questDifficulty or nil, regional, snapshot)
    -- A skipped quest remains in the game log and may still be watched.
    if panel.isSkipped and not bankOnly then
        for i = #quests, 1, -1 do
            local id = quests[i].id
            if not routePositions[id] and panel.isSkipped(id) then table.remove(quests, i) end
        end
    end
    UpdatePartySummary(statuses)
    UpdateHeaderLayout()
    local partyFiltered = #members > 0
    if not partyFiltered and (not hasPartyRoute or bankOnly) then
        quests = RouteRows.Merge(quests, routePositions, nearbyOnly and not regional, focus)
    end
    local groups, areas, showLocations = GroupQuestLocations(quests, routePositions, focus)
    local width = panel:GetWidth() - 38
    panel.content:SetWidth(width)
    local offset = 0
    panel.bankMode:SetShown(bankOnly == true)
    if bankOnly then offset = panel.bankMode:GetStringHeight() + 8 end
    panel.dungeonMode:SetShown(focus ~= nil)
    if focus then
        panel.dungeonMode:ClearAllPoints()
        panel.dungeonMode:SetPoint("TOPLEFT", 2, -offset)
        panel.dungeonMode:SetText(addon.QuestieLocations.DungeonLabel(focus))
        offset = offset + 24
    end
    local partyLabel
    panel.partyMode:SetShown(partyFiltered)
    if partyFiltered then
        panel.partyMode:ClearAllPoints()
        panel.partyMode:SetPoint("TOPLEFT", 2, -offset)
        panel.partyMode:SetPoint("TOPRIGHT", -3, -offset)
        partyLabel = #members == 1 and members[1].name
            or ((requireAll and "all " or "any of ") .. #members .. " selected")
        panel.partyMode:SetText("With " .. partyLabel .. "  ·  Clear")
        offset = offset + 22
    end
    local top = offset
    local usedRows, usedTasks, usedHeaders = 0, 0, 0
    local expanded, count, changed = {}, 0, false
    local levelStop = RouteRows.LevelStop(routePositions)
    panel.expandedStops = {}
    local levelY
    panel.levelLine:Hide()
    local function DrawRow(quest, index, partyStop, zone)
        if levelY and index ~= levelStop then
            offset = math.max(offset, levelY + 2)
        end
        local row
        if quest.task then
            usedTasks = usedTasks + 1
            row = panel.taskRows[usedTasks] or RouteRows.CreateTask()
            panel.taskRows[usedTasks] = row
        else
            usedRows = usedRows + 1
            row = panel.rows[usedRows] or CreateQuestRow()
            panel.rows[usedRows] = row
        end
        row.waypoint = routeStops[index]
        row.zoneEntry = nil
        if zone and hasPartyRoute and not bankOnly and not index and quest.id and not quest.pickup then
            local candidate = routePriorities and routePriorities[quest.id]
            row.zoneEntry = {zoneQuestID = quest.id, zone = zone, kind = candidate and candidate.kind}
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -offset)
        row:SetWidth(width)
        local height = quest.task and RouteRows.LayoutTask(row, quest)
            or LayoutQuest(row, quest, index, inventory, partyStop)
        if index and index == panel.hearthAfter and (row.expanded or row.detailsExpanded) then
            if not row.hearthHint then
                row.hearthHint = TrackerText.New(row, "GameFontHighlightSmall", "objective")
                ThemeText(row.hearthHint, "accent")
            end
            local hint = row.hearthHint
            hint:SetPoint("TOPLEFT", QUEST_TITLE_INSET, -height - 2)
            hint:SetPoint("TOPRIGHT", -QUEST_RIGHT_INSET, -height - 2)
            hint:SetText("|TInterface\\Icons\\INV_Misc_Rune_01:14:14|t to " .. panel.hearthName .. " after completing")
            hint:Show()
            height = height + 2 + math.max(14, hint:GetStringHeight())
            row:SetHeight(height)
        elseif row.hearthHint then
            row.hearthHint:Hide()
        end
        if row.waypoint and (quest.task and row.expanded or quest.pickup and row.detailsExpanded) then
            panel.expandedStops[row.waypoint] = true
        end
        -- Temporary header previews don't change the shared map selection.
        if not quest.task and row.detailsExpanded and not quest.pickup and not expanded[quest.id] then
            expanded[quest.id], count = true, count + 1
            if not panel.expandedQuests or not panel.expandedQuests[quest.id] then changed = true end
        end
        if levelStop and index == levelStop then
            -- Keep the divider after the last visible row sharing this waypoint.
            levelY = offset + height + math.max(0, math.floor((options.trackerQuestPadding - 2) / 2))
        end
        offset = offset + height + options.trackerQuestPadding
        row:Show()
    end
    local inItinerary = {}
    -- The route can start across a map boundary, or the game's distance may
    -- refer to a different farming site. Keep that stop in Current Region
    -- without changing Blizzard watches or an explicit region preview.
    local body = routeStops[1]
    if body and body.kind == "corpse" and not bankOnly then
        DrawRow({task = body, stopIndex = 1, distanceSq = routedDistances and routedDistances[body]}, 1)
    end
    local currentRegion = regional and not partyFiltered and not hasPartyRoute and not routing.areas
        and not options.trackerAllAreas and not next(selectedLocations)
    local first = currentRegion and routeStops[1]
    if first then
        local active, localRow, current
        for _, group in ipairs(groups) do
            if group.key == panel.currentArea then current = current or group end
            for _, entry in ipairs(group.quests) do
                if entry.task == first or entry.id and entry.id == panel.focusID then
                    active, localRow = entry, group.key == panel.currentArea
                    break
                end
            end
            if active and current then break end
        end
        if not active and panel.focusAccepted and panel.focusID then
            local point = routePriorities and routePriorities[panel.focusID] or first
            active = {id = panel.focusID, title = point.title or point.label or first.label,
                level = point.level, difficulty = panel.focusDifficulty}
        end
        if active and not localRow then
            -- Put the exception inside the current heading. The original group
            -- stays available for previews and is filtered out of this view.
            if not current then
                local area = panel.currentArea
                local info = type(area) == "number" and C_Map.GetMapInfo(area)
                local name = info and info.name or addon.QuestieLocations.DungeonLabel(area) or tostring(area)
                current = {key = area, name = name, quests = {}}
                groups[#groups + 1] = current
                showLocations = true
            end
            table.insert(current.quests, 1, active)
        end
    end
    if hasPartyRoute and not bankOnly then
        local personal = {}
        for _, quest in ipairs(quests) do personal[quest.id] = quest end
        usedHeaders = usedHeaders + 1
        offset = LayoutLocationHeader(usedHeaders, "Party route", offset)
        for index, stop in ipairs(routeStops) do
            if stop.partyMembers then
                local id = stop.questID
                local quest
                if stop.partyForYou then
                    local pickup = stop.pickups and stop.pickups[1]
                    local candidate = pickup or routePriorities and routePriorities[id]
                    quest = not pickup and personal[id] or {
                        id = id, title = stop.title, pickup = pickup,
                        level = candidate and candidate.level, difficulty = candidate and candidate.difficulty,
                    }
                    inItinerary[id] = true
                else
                    quest = { id = id, title = stop.label, partyOnly = true }
                end
                DrawRow(quest, index, stop)
            end
        end
    end
    for _, group in ipairs(groups) do
        if not areas or areas[group.key] then
            local headed
            if hasPartyRoute and not bankOnly then RouteRows.OrderZone(group) end
            for _, quest in ipairs(group.quests) do
                local inRange = first and (quest.task == first or quest.id and quest.id == panel.focusID)
                    or not nearbyOnly or not regional or quest.dungeonContext
                    or (quest.distanceSq and quest.distanceSq <= routing.partyNearbyRange ^ 2)
                if inRange and (quest.task or not inItinerary[quest.id]) then
                    if showLocations and not headed then
                        usedHeaders = usedHeaders + 1
                        offset = LayoutLocationHeader(usedHeaders, preview and ("Preview · " .. group.name) or group.name, offset)
                        headed = true
                    end
                    local index = quest.task and quest.stopIndex or routePositions[quest.id]
                    local stop = routeStops[index]
                    DrawRow(quest, index, stop and stop.partyMembers and stop, group.key)
                end
            end
        end
    end
    if levelY then
        local line = panel.levelLine
        line:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -levelY)
        line:SetPoint("TOPRIGHT", panel.content, "TOPRIGHT", 0, -levelY)
        TextureColor(line, "levelLine", 1)
        line:Show()
    end
    -- Keep the snapshot stable on redraw so the minimap can reuse spawn coordinates.
    if changed or count ~= panel.expandedCount then
        panel.expandedQuests, panel.expandedCount = count > 0 and expanded or nil, count
    end
    SyncIdleUpdates()
    local displayed = usedRows + usedTasks
    if displayed > 0 then offset = offset - options.trackerQuestPadding + 8 end
    if levelY then offset = math.max(offset, levelY + 4) end
    panel.partyProgress:SetShown(panel.hasPartySummary)
    panel.partyDetails:SetShown(panel.hasPartySummary)
    RouteRows.HideUnused(panel.taskRows, usedTasks)
    RouteRows.HideUnused(panel.rows, usedRows)
    HideUnusedLines(panel.locationHeaders, usedHeaders)
    panel.empty:SetText(partyLabel and ("No quests confirmed with " .. partyLabel .. " in this view.")
        or bankOnly and "No bank pickups to show." or routing.questDifficulty and "No quests match the current filters."
        or focus and "No matching active quests for this dungeon."
        or areas and "No matching quests in the selected areas."
        or routing.partyNearbyOnly
        and ("No active quests with a known location within " .. YardLabel(routing.partyNearbyRange) .. ".")
        or "Track a quest in the quest log to see it here.")
    panel.empty:SetShown(displayed == 0)
    panel.empty:ClearAllPoints()
    panel.empty:SetPoint("TOPLEFT", 2, -top - 2)
    panel.empty:SetPoint("TOPRIGHT", -3, -top - 2)
    if displayed == 0 then offset = top + math.max(28, panel.empty:GetStringHeight() + 8) end
    offset = LayoutAbandoned(inventory, offset, width, partyFiltered)
    local bodyHeight = SetBodyHeight(math.max(offset, 32))
    panel.listHeight = bodyHeight
    panel.content:SetHeight(math.max(offset, bodyHeight))
    local scroll = panel.scroll
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, offset - bodyHeight)))
end

if addon.Profiler then Refresh = addon.Profiler.Wrap("Refresh tracker rows", Refresh) end

local function RefreshList()
    panel.scroll:SetVerticalScroll(0)
    Refresh()
end

local function ClearPartyFilter()
    sharedWith, requireAll = {}, false
    RefreshList()
end

local function PartyFilterMenu(menu)
    local members = addon.PartyProgress.Roster()
    if #members == 0 then return end
    menu:CreateDivider()
    local filter = menu:CreateButton("Shared with")
    local counts = {}
    for _, member in ipairs(members) do counts[member.name] = (counts[member.name] or 0) + 1 end
    local function IsSelected(key) return sharedWith[key] == true end
    local function Toggle(key)
        sharedWith[key] = not sharedWith[key] or nil
        RefreshList()
    end
    for _, member in ipairs(members) do
        local label = counts[member.name] > 1 and member.key or member.name
        filter:CreateCheckbox(label, IsSelected, Toggle, member.key):SetSelectionIgnored()
    end
    filter:CreateDivider()
    filter:CreateCheckbox("Require all selected", function() return requireAll end, function()
        requireAll = not requireAll
        RefreshList()
    end):SetSelectionIgnored()
    filter:CreateButton("Clear selection", ClearPartyFilter)
end

local function UpdatePartyRoster()
    partyRosterVersion = partyRosterVersion + 1
    local members = addon.PartyProgress.Roster()
    for key in pairs(sharedWith) do
        local member = addon.PartyProgress.FindMember(members, key)
        if not member or member.offline then sharedWith[key] = nil end
    end
    if not next(sharedWith) then requireAll = false end
    Tracker.PartySettingsChanged()
end

QueueRefresh = function(checkReadiness)
    if checkReadiness == true then panel.questReadinessQueued = true end
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = false
        local snapshot = {}
        if panel.questCountDirty then Tracker.UpdateQuestCount() end
        if panel.questReadinessQueued then
            panel.questReadinessQueued = nil
            ReadyPulse.Observe(snapshot)
        end
        Refresh(snapshot)
    end)
end

local function RefreshItemsPanel(state)
    if not itemsPanel or not itemsPanel:IsShown() then return end
    if state.bankLive then
        itemsPanel.status:SetText("Personal bank is open. Locations update as you move items.")
    elseif state.at then
        itemsPanel.status:SetText("Personal bank last scanned " .. date("%b %d at %H:%M", state.at) .. ".")
    else
        itemsPanel.status:SetText("Visit a banker once so QuestLoom can remember what’s stored there.")
    end
    local lines = {}
    if not state.bagsKnown then lines[#lines + 1] = "Bag contents are not ready yet.\n" end
    if #state.items == 0 then
        lines[#lines + 1] = "No quest items found in your bags or last bank scan."
    end
    for _, item in ipairs(state.items) do
        local action = item.pickup > 0 and ("|cffffbb61Withdraw " .. item.pickup .. " × |r") or ""
        lines[#lines + 1] = action .. "|cffffdf8a" .. InventoryItemName(item) .. "|r"
        local quests = state.questTitlesByItem[item.id]
        if quests then
            lines[#lines + 1] = "|cffadbfbd" .. table.concat(quests, "  ·  ") .. "|r"
        end
        lines[#lines + 1] = state.bagsKnown
            and string.format("Bags (%d)  %s", item.bags, InventoryLocations(item.bagsSlots))
            or "Bags  Not available"
        local bankLabel = state.bankLive and "Bank" or "Bank last seen"
        lines[#lines + 1] = state.at and string.format("%s (%d)  %s\n",
            bankLabel, item.bank, InventoryLocations(item.bankSlots)) or "Bank  Not scanned\n"
    end
    itemsPanel.text:SetText(table.concat(lines, "\n"))
    local scroll = itemsPanel.scroll
    local height = math.max(scroll:GetHeight(), itemsPanel.text:GetStringHeight() + 4)
    itemsPanel.content:SetHeight(height)
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, height - scroll:GetHeight())))
end

local function CreateDetailsPanel(heading, width, height, refresh, rightInset, minHeight)
    local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetFrameStrata("DIALOG")
    local function Center() frame:SetPoint("CENTER", UIParent, "CENTER", -80, 10) end
    Center()
    addon.DragWindow(frame, heading, 36, rightInset or 36, Center)
    local function LayoutPanel()
        local w = addon.WindowLayout.Fit(frame, width, height)
        if frame.content then frame.content:SetWidth(w - 42) end
    end
    addon.WindowLayout.Resizable(frame, rightInset and 550 or 370, minHeight or 230, function()
        LayoutPanel()
        if frame:IsShown() then refresh() end
    end)
    frame:SetScript("OnShow", LayoutPanel)
    frame:EnableMouse(true)
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    frame:SetBackdropColor(0.06, 0.10, 0.10, 0.96)
    local title = TrackerText.New(frame, "GameFontHighlightLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText(heading)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -1, 0)
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.status = TrackerText.New(frame, "GameFontHighlightSmall")
    frame.status:SetTextColor(0.70, 0.79, 0.77)
    frame.status:SetPoint("TOPLEFT", 14, -39)
    frame.status:SetPoint("TOPRIGHT", -15, -39)
    frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    frame.scroll:SetPoint("TOPLEFT", frame.status, "BOTTOMLEFT", 0, -12)
    frame.scroll:SetPoint("BOTTOMRIGHT", -28, 18)
    frame.content = CreateFrame("Frame", nil, frame.scroll)
    frame.content:SetSize(width - 42, 1)
    LayoutPanel()
    frame.scroll:SetScrollChild(frame.content)
    frame.text = TrackerText.New(frame.content, "GameFontHighlightSmall")
    frame.text:SetPoint("TOPLEFT")
    frame.text:SetPoint("TOPRIGHT")
    frame.text:SetSpacing(3)
    return frame
end

local function RefreshInspector()
    if not inspector or not inspector:IsShown() then return end
    local info = inspectActions.inspectQuest(inspector.questID) or {}
    local lines = {
        info.target or "No target on the current route",
        info.location or "Location unavailable",
        "Source: " .. (info.source or "Unavailable"),
        "Why: " .. (info.reason or "Not on the current route"),
    }
    if info.selection then lines[#lines + 1] = info.selection end
    local zones = info.zones
    local zoneButton = inspector.zoneButton
    zoneButton:SetShown(zones ~= nil)
    local mapHeight = addon.LayoutInspectorMap(inspector, info, options.questIconSize, options.questIconOpacity)
    inspector.scroll:SetPoint("TOPLEFT", inspector.status, "BOTTOMLEFT", 0, -12 - mapHeight)
    inspector.scroll:SetPoint("BOTTOMRIGHT", -28, zones and 76 or 46)
    if zones then
        local selection = info.prefer and "Game marker" or "Automatic"
        lines[#lines + 1] = "\n|cff8ff1d7Objective zones|r"
        for _, zone in ipairs(zones) do
            if info.zone == zone.mapID and not zone.blocked then selection = zone.name end
            local target = (zone.label or "Objective") .. (zone.ranked and " · Ranked" or "")
            local distance = zone.remote and "Travel required" or string.format("%.0f yd", zone.distance)
            local drop = zone.chance and string.format(" · %.0f%% drop", zone.chance * 100) or ""
            lines[#lines + 1] = zone.name .. " · " .. target .. drop .. " · " .. distance
                .. (zone.blocked and " · Outside difficulty limit" or "")
        end
        zoneButton:SetText("Objective zone · " .. selection)
        zoneButton:SetEnabled(Tracker.CanChangeRoute())
        zoneButton.details = info
    end
    lines[#lines + 1] = "\n|cff8ff1d7Other locations|r"
    if info.alternatives and #info.alternatives > 0 then
        for _, value in ipairs(info.alternatives) do lines[#lines + 1] = value end
    else
        lines[#lines + 1] = "No credible alternative available."
    end
    lines[#lines + 1] = "\n|cff8ff1d7Known prerequisite links|r"
    if info.prerequisites and #info.prerequisites > 0 then
        for index = 1, math.min(6, #info.prerequisites) do lines[#lines + 1] = info.prerequisites[index] end
        if #info.prerequisites > 6 then lines[#lines + 1] = "+" .. (#info.prerequisites - 6) .. " more links" end
    else
        lines[#lines + 1] = info.prerequisites and "None listed in the database." or "Information unavailable."
    end
    inspector.text:SetText(table.concat(lines, "\n"))
    local scroll = inspector.scroll
    local height = math.max(scroll:GetHeight(), inspector.text:GetStringHeight() + 4)
    inspector.content:SetHeight(height)
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), math.max(0, height - scroll:GetHeight())))
    inspector.prefer:SetText(info.prefer and "Clear game marker preference" or "Prefer game marker")
    inspector.prefer:SetEnabled(Tracker.CanChangeRoute() and (info.canPrefer or info.prefer == true))
    inspector.prefer.selected = info.prefer
    inspector.next:SetText(info.manual and "Clear next stop" or "Make next stop")
    inspector.next:SetEnabled(Tracker.CanChangeRoute() and (info.canMakeNext or info.manual == true))
    inspector.next.selected = info.manual
end

function Tracker.ShowQuestInspector(questID, title)
    if not inspectActions then return end
    if not inspector then
        local frame = CreateDetailsPanel("Inspect quest", 454, 586, RefreshInspector, nil, 376)
        frame.zoneButton = Button(frame, "", 320, function(owner)
            local info, id = owner.details, frame.questID
            addon.CreateContextMenu(owner, function(_, menu)
                local function Choose(mapID)
                    if not Tracker.CanChangeRoute() or id ~= frame.questID then return end
                    inspectActions.selectZone(id, mapID)
                    RefreshInspector()
                end
                menu:CreateRadio("Automatic", function() return not info.zone and not info.prefer end, Choose, false)
                for _, zone in ipairs(info.zones) do
                    local item = menu:CreateRadio(zone.name, function(mapID) return info.zone == mapID end, Choose, zone.mapID)
                    if zone.blocked then item:SetEnabled(false) end
                end
            end)
        end)
        frame.zoneButton:SetPoint("BOTTOMLEFT", 14, 43)
        frame.zoneButton:SetPoint("BOTTOMRIGHT", -19, 43)
        AddMenuArrow(frame.zoneButton)
        frame.prefer = Button(frame, "", 190, function(self)
            inspectActions.preferGameMarker(frame.questID, not self.selected)
            RefreshInspector()
        end)
        frame.prefer:SetPoint("BOTTOMLEFT", 14, 13)
        SetControlHint(frame.prefer, "Use the game's waypoint when available. Saved for this character.")
        frame.next = Button(frame, "", 136, function(self)
            inspectActions.makeNext(frame.questID, not self.selected)
            RefreshInspector()
        end)
        frame.next:SetPoint("BOTTOMRIGHT", -19, 13)
        SetControlHint(frame.next, "Move this quest's current stop to the front. Clear it here or skip the stop.")
        inspector = frame
    end
    inspector.questID = questID
    if inspector.questMap then inspector.questMap.questID = nil end
    inspector.status:SetText(title or ("Quest " .. questID))
    inspector:Show()
    inspector.scroll:SetVerticalScroll(0)
    RefreshInspector()
end

function Tracker.ShowQuestItems()
    if not addon.QuestItems then
        print("QuestLoom: Restart WoW to load the quest-item tracker.")
        return
    end
    itemsPanel = itemsPanel or CreateDetailsPanel("Quest items", 422, 376, function()
        RefreshItemsPanel(addon.QuestItems.Get())
    end)
    itemsPanel:Show()
    RefreshItemsPanel(addon.QuestItems.Get())
end

local function ReviewActiveQuests()
    local items = addon.QuestItems
    local inventoryLog = items and items.GetActiveQuests and items.GetActiveQuests()
    local active = {}
    if inventoryLog and next(inventoryLog) then
        for id, entry in pairs(inventoryLog) do
            local info = entry.index and C_QuestLog.GetInfo(entry.index)
            if not info or not Readable(info.questID) or info.questID ~= id then info = nil end
            if not info or not info.isHidden then
                active[#active + 1] = { id = id, info = info, title = entry.title, header = entry.header }
            end
        end
    else
        active = addon.PartyProgress.ActiveQuests()
    end
    return active
end

function Tracker.GearQuests()
    local byID, list = {}, {}
    for _, quest in ipairs(ReviewActiveQuests()) do
        quest.active = true
        byID[quest.id], list[#list + 1] = quest, quest
    end
    local function Include(id, title, index)
        if not id then return end
        local quest = byID[id]
        if not quest then
            quest = { id=id, title=title }
            byID[id], list[#list + 1] = quest, quest
        end
        quest.order = quest.order or index
    end
    for index, stop in ipairs(routeStops) do
        for i, id in ipairs(stop.questIDs or {}) do
            Include(id, stop.questNames and stop.questNames[i] or stop.label, index)
        end
        for _, pickup in ipairs(stop.pickups or {}) do Include(pickup.questID, pickup.label, index) end
    end
    return list
end

function Tracker.GearStatLines(plan)
    local gear = addon.GearPlanner
    local before, beforeKnown = gear.LoadoutStats(plan.equipped)
    local after, afterKnown = gear.LoadoutStats(plan.projected)
    local lines = { "|cff8ff1d7Item stats   ·   Equipped to planned|r" }
    if not beforeKnown or not afterKnown then lines[#lines + 1] = "Some item stats are unavailable." end
    local seen = {}
    local function Add(key, name)
        seen[key] = true
        local old, new = before[key] or 0, after[key] or 0
        local delta = ""
        if beforeKnown and afterKnown and old ~= new then
            delta = (new > old and "  |cff88de9a(+" or "  |cffff9785(") .. (new-old) .. ")|r"
        end
        lines[#lines + 1] = name .. "   " .. (beforeKnown and old or "?") .. "   to   "
            .. (afterKnown and new or "?") .. delta
    end
    for i = 2, #gear.metrics do
        local name = gear.metrics[i]
        Add("ITEM_MOD_" .. name:upper() .. "_SHORT", name)
    end
    local extra = {}
    for _, totals in ipairs({before, after}) do
        for key in pairs(totals) do
            if not seen[key] then seen[key] = true; extra[#extra + 1] = key end
        end
    end
    table.sort(extra)
    for _, key in ipairs(extra) do
        local name = _G[key] or key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):lower():gsub("_", " ")
        Add(key, name)
    end
    lines[#lines + 1] = "\nTotals cover item attributes. Buffs, procs and set bonuses are excluded."
    return lines
end

function Tracker.ShowGear()
    Tracker.Show()
    if panel.lootDrawer then panel.lootDrawer:ShowQuestGear() end
end

function Tracker.RefreshCrafters()
    if panel and panel.lootDrawer then panel.lootDrawer:RefreshCrafters() end
end

function Tracker.RefreshGearWaypoints()
    if panel and panel.lootDrawer then panel.lootDrawer:RefreshWaypoints() end
end

local function ReviewStatus(quest, inventory, shared)
    local id = quest.id
    if C_QuestLog.CanAbandonQuest then
        local allowed = C_QuestLog.CanAbandonQuest(id)
        if not Readable(allowed) or not allowed then return "Abandon unavailable" end
    end
    if shared and (shared[id] or 0) > 0 then return "Shared with a party member" end
    local first = routeStops[1]
    if first and first.manualQuestID == id then return "Chosen as your next quest" end
    local risk, target, targetID, relation = addon.QuestieLocations.QuestChainRisk(id, quest.header)
    if risk == "class" or risk == "profession" or risk == "dungeon" then
        local kind = risk == "class" and "Class quest" or risk == "profession" and "Profession quest" or "Dungeon or raid quest"
        if id == targetID then return kind end
        if relation == "ancestor" then return kind .. " line · " .. target end
        return kind .. " ahead · " .. target
    end
    if addon.IsDungeonQuest(quest.info or { questID = id, title = quest.title }) then
        return "Dungeon quest"
    end
    local complete = C_QuestLog.IsComplete(id)
    if not Readable(complete) then return "Completion status unavailable" end
    if complete then return "Ready to turn in" end
    local _, progressed = QuestLoomRouter.ObjectiveWork(id)
    local possessions = inventory and inventory.byQuest and inventory.byQuest[id]
    if progressed or (possessions and possessions.items and #possessions.items > 0) then
        return "Progress or quest items already collected"
    end
    if risk == "chain" then return "Has a follow-up or leads to another quest" end
    if risk ~= "standalone" then return "Quest line could not be verified" end
    if progressed == nil then return "Objective progress unavailable" end
end

local RefreshQuestReview

local function ReviewCandidateClicked(button)
    local id = button.questID
    if not id then return end
    -- Refresh can recycle this button. Act only on the quest the player clicked.
    for _, quest in ipairs(RefreshQuestReview() or {}) do
        if quest.id == id then
            if InCombatLockdown() then
                print("QuestLoom: Try abandoning " .. quest.title .. " after combat.")
                return
            end
            local visible = _G.StaticPopup_Visible
            if visible and (visible("ABANDON_QUEST") or visible("ABANDON_QUEST_WITH_ITEMS")) then return end
            local confirm = _G.QuestMapQuestOptions_AbandonQuest
            if confirm and pcall(confirm, id) then return end
            if addon.OpenQuestActions(id) then reviewPanel:Hide()
            else print("QuestLoom: Open " .. quest.title .. " in your quest log to abandon it.") end
            return
        end
    end
end

local function LayoutReviewCandidates(candidates, offset)
    for index, quest in ipairs(candidates) do
        local row = reviewPanel.rows[index]
        if not row then
            row = CreateFrame("Frame", nil, reviewPanel.content)
            reviewPanel.rows[index] = row
            row.action = Button(row, "Abandon…", 84, ReviewCandidateClicked)
            row.action:SetPoint("TOPRIGHT")
            row.label = TrackerText.New(row, "GameFontHighlightSmall")
            row.label:SetPoint("TOPLEFT", 0, -3)
            row.label:SetPoint("TOPRIGHT", row.action, "TOPLEFT", -8, -3)
        end
        row:SetPoint("TOPLEFT", 0, -offset)
        row:SetPoint("TOPRIGHT", 0, -offset)
        row.action.questID = quest.id
        local xp = quest.xp and ((BreakUpLargeNumbers or tostring)(quest.xp) .. " XP") or "XP unknown"
        local region = addon.QuestieLocations.QuestReviewRegion(quest.id) or "Region unknown"
        row.label:SetText("|cffffd580" .. quest.title .. "|r\n" .. region .. "  ·  " .. xp)
        row:Show()
        local height = math.max(row.action:GetHeight(), row.label:GetStringHeight() + 6)
        row:SetHeight(height)
        offset = offset + height + 4
    end
    for index = #candidates + 1, #reviewPanel.rows do
        local row = reviewPanel.rows[index]
        row.action.questID = nil
        row:Hide()
    end
    return offset
end

-- The first numeric result includes headings. The quest total also covers
-- accepted quests hidden by collapsed headings or tracker filters.
function Tracker.QuestLogUsage()
    local shown, total = C_QuestLog.GetNumQuestLogEntries()
    if Readable(shown) and type(shown) == "table" then total = shown.numQuests end
    local capacity = C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept()
    if not Readable(total) or type(total) ~= "number" or total < 0 then total = nil end
    if not Readable(capacity) or type(capacity) ~= "number" or capacity <= 0 then capacity = nil end
    return total, capacity
end

RefreshQuestReview = function()
    if not reviewPanel or not reviewPanel:IsShown() then return end
    local state = addon.QuestieLocations.PrepareQuestReview(RefreshQuestReview)
    local lines, candidates, keep = {}, {}, {}
    local keepLines = {}
    if state == "loading" then
        reviewPanel.status:SetText("Checking class and dungeon quest lines…")
    elseif state == "unavailable" then
        reviewPanel.status:SetText("Enable QuestieDB or ForeverDB to check prerequisites. No quests will be recommended without it.")
    else
        reviewPanel.status:SetText("Suggestions use known quest links. Review rewards and requirements before abandoning.")
    end
    if state ~= "loading" then
        local inventory = addon.QuestItems and addon.QuestItems.Get()
        local active = ReviewActiveQuests()
        local checks = {}
        for _, quest in ipairs(active) do checks[#checks + 1] = { questID = quest.id } end
        local shared = addon.PartyProgress.SharedCounts(checks)
        local total, maxQuests = Tracker.QuestLogUsage()
        if total and maxQuests then
            lines[#lines + 1] = ("Quest log · %d of %d slots used\n"):format(total, maxQuests)
        end
        if state == "ready" and total and total > #active then
            lines[#lines + 1] = "|cffadbfbdExpand quest log categories to include any quests not seen yet.|r\n"
        end
        for _, quest in ipairs(active) do
            quest.title = quest.title or "Quest " .. quest.id
            quest.reason = ReviewStatus(quest, inventory, shared)
            if quest.reason then
                keep[#keep + 1] = quest
            else
                quest.xp = QuestLoomRouter.RewardXP(quest.id)
                candidates[#candidates + 1] = quest
            end
        end
        local function ByName(a, b)
            if a.title ~= b.title then return a.title:lower() < b.title:lower() end
            return a.id < b.id
        end
        table.sort(keep, ByName)
        table.sort(candidates, function(a, b)
            -- Keep this ordering stable when opening the review in any route mode.
            local ax, bx = a.xp or math.huge, b.xp or math.huge
            if ax ~= bx then return ax < bx end
            return ByName(a, b)
        end)
        lines[#lines + 1] = "|cff8ff1d7Consider abandoning  ·  " .. #candidates .. "|r"
        if #candidates == 0 then
            lines[#lines + 1] = "No recommended candidates."
        else
            lines[#lines + 1] = "No recorded progress or known follow-ups. Lowest reward XP first."
        end
        if #keep > 0 then
            keepLines[#keepLines + 1] = "|cff8ff1d7Keep or check manually  ·  " .. #keep .. "|r"
            for _, quest in ipairs(keep) do
                keepLines[#keepLines + 1] = "  |cffffd580" .. quest.title .. "|r\n    " .. quest.reason
            end
        end
    end
    reviewPanel.text:SetText(table.concat(lines, "\n"))
    local offset = LayoutReviewCandidates(candidates, reviewPanel.text:GetStringHeight() + 6)
    local footer = reviewPanel.keepText
    footer:SetShown(#keepLines > 0)
    if #keepLines > 0 then
        offset = offset + 5
        footer:SetPoint("TOPLEFT", 0, -offset)
        footer:SetPoint("TOPRIGHT", 0, -offset)
        footer:SetText(table.concat(keepLines, "\n"))
        offset = offset + footer:GetStringHeight()
    end
    local scroll = reviewPanel.scroll
    local height = math.max(scroll:GetHeight(), offset + 4)
    reviewPanel.content:SetHeight(height)
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), height - scroll:GetHeight()))
    return candidates
end

function Tracker.ShowQuestReview()
    if not reviewPanel then
        reviewPanel = CreateDetailsPanel("Abandon advisor", 455, 430, RefreshQuestReview)
        reviewPanel:SetFrameStrata("HIGH")
        reviewPanel.rows = {}
        reviewPanel.keepText = TrackerText.New(reviewPanel.content, "GameFontHighlightSmall")
        reviewPanel.keepText:SetSpacing(3)
    end
    reviewPanel:Show()
    reviewPanel.scroll:SetVerticalScroll(0)
    RefreshQuestReview()
end

function Tracker.UpdateBagControl()
    local bag = panel.bagButton
    if not bag then return end
    local free = addon.VendorRoute.FreeSlots()
    local enabled = Tracker.RouteOptions().vendorRouting == true
    local count = free and tostring(free) or "?"
    bag.count:SetText(count)
    if free == 0 then bag.count:SetTextColor(1, .25, .2) else bag.count:SetTextColor(1, .9, .36) end
    bag:GetNormalTexture():SetDesaturated(not enabled)
    bag:SetEnabled(Tracker.CanChangeRoute())
    bag.tooltip = "Free bag slots · " .. count .. "\nVendor stops for bag space · " .. (enabled and "On" or "Off")
        .. (Tracker.CanChangeRoute() and "\nClick to toggle vendor waypoints when bags are filling up."
            or "\nThe party leader controls vendor waypoints.")
end

local function UpdateBankControl(state)
    local count = #state.pickups
    local badge = not bankOnly and count > 0 and tostring(count) or ""
    panel.bankButton.count:SetText(badge)
    if panel.bankButton.launcher then panel.bankButton.launcher.count:SetText(badge) end
    panel.bankButton.tooltip = "Characters bank and inventories\nBank pickups · " .. count
        .. (bankOnly and "\nRight-click to return to the normal quest list."
            or "\nRight-click to show only quests with bank pickups.")
end

local function ToggleBankView(self)
    bankOnly = not bankOnly
    panel.questHover = nil
    HideTooltip(self)
    if itemsPanel then itemsPanel:Hide() end
    UpdateBankControl(addon.QuestItems.Get())
    panel.scroll:SetVerticalScroll(0)
    Tracker.SetCollapsed(false)
end

local function SetDungeonFocus(key, actions)
    if not Tracker.CanChangeRoute() then return end
    if key == "all" then key = nil end
    if actions.dungeonFocusChanged then actions.dungeonFocusChanged(key)
    else options.dungeonFocus = key end
    if bankOnly then
        ToggleBankView(panel.bankButton)
    else
        panel.scroll:SetVerticalScroll(0)
        Refresh()
    end
end

local function AddDungeonEntries(menu, selected, selectDungeon)
    local locations = addon.QuestieLocations
    local current = locations.CurrentDungeon()
    if current then
        Tracker.RouteControl(menu:CreateButton("Current dungeon · " .. locations.DungeonLabel(current),
            function() selectDungeon(current) end))
        menu:CreateDivider()
    end
    for _, group in ipairs(locations.DungeonGroups) do
        local category = menu:CreateButton(group.name)
        for _, row in ipairs(group.entries) do
            local key = row.key
            local guide = addon.DungeonGuides and addon.DungeonGuides[key]
            local label = guide and (row[1] .. "  ·  Lv " .. guide.levels) or row[1]
            Tracker.RouteControl(category:CreateRadio(label, selected, selectDungeon, key))
        end
    end
end

function Tracker.DescribeAutoFocus(menu, actions)
    if not actions.autoDungeonFocusChanged then return end
    Tracker.RouteControl(menu:CreateCheckbox("Automatically focus current dungeon",
        function() return Tracker.RouteOptions().autoDungeonFocus ~= false end,
        function()
            if not Tracker.CanChangeRoute() then return end
            options.autoDungeonFocus = options.autoDungeonFocus == false
            actions.autoDungeonFocusChanged()
            Refresh()
        end))
end

local function AddDungeonChoices(menu, actions, separateFocus)
    local function Selected(key) return (GetDungeonFocus() or "all") == key end
    local function Select(key) SetDungeonFocus(key, actions) end
    if not separateFocus and actions.autoDungeonFocusChanged then
        Tracker.DescribeAutoFocus(menu, actions)
        menu:CreateDivider()
    end
    Tracker.RouteControl(menu:CreateRadio("All quests", Selected, Select, "all"))
    AddDungeonEntries(menu, Selected, Select)
end

local function AddShareFilter(filter, share)
    filter:SetScrollMode(math.min(360, UIParent:GetHeight() * .5))
    filter:CreateTitle("Share filter")
    local function Toggle(key)
        share.ToggleFilter(key)
        addon.SettingsPanel.RefreshTab("Party & Social")
    end
    filter:CreateCheckbox("Current region", share.FilterSelected, Toggle, "currentRegion")
    filter:CreateCheckbox("All quests", share.FilterSelected, Toggle)
    local regions = share.Regions()
    if #regions > 0 then
        filter:CreateDivider()
        filter:CreateTitle("Regions")
        for _, region in ipairs(regions) do
            filter:CreateCheckbox(region.name, share.FilterSelected, Toggle, region.id)
        end
    end
    local locations = addon.QuestieLocations
    for _, group in ipairs(locations.DungeonGroups) do
        filter:CreateDivider()
        filter:CreateTitle(group.name)
        for _, dungeon in ipairs(group.entries) do
            filter:CreateCheckbox(dungeon[1], share.FilterSelected, Toggle, dungeon.key)
        end
    end
    local other = share.OtherDungeons()
    if #other > 0 then
        filter:CreateDivider()
        filter:CreateTitle("Other dungeons")
        for _, key in ipairs(other) do
            filter:CreateCheckbox(locations.DungeonLabel(key), share.FilterSelected, Toggle, key)
        end
    end
end

function Tracker.InventoryChanged(state)
    RefreshBankBorders()
    if not panel then return end
    UpdateBankControl(state)
    RefreshItemsPanel(state)
    RefreshQuestReview()
    QueueRefresh()
end

local function SavePosition()
    local left, right, top = panel:GetLeft(), panel:GetRight(), panel:GetTop()
    local uiLeft, uiRight, uiTop = UIParent:GetLeft(), UIParent:GetRight(), UIParent:GetTop()
    if not (left and right and top and uiLeft and uiRight and uiTop) then return end
    local onRight = left + right > uiLeft + uiRight
    local point = (options.trackerFooter and "BOTTOM" or "TOP") .. (onRight and "RIGHT" or "LEFT")
    local x, y = onRight and (right - uiRight) or (left - uiLeft), top - uiTop
    if options.trackerFooter then y = y + UIParent:GetHeight() - panel:GetHeight() end
    panel:ClearAllPoints()
    panel:SetPoint(point, UIParent, point, x, y)
    options.trackerPosition = { point, point, x, y }
end

-- The list goes above the footer or below the header and its summary.
-- In either position the summary opens directly below the question mark.
function Tracker.LayoutSections()
    local footer = options.trackerFooter
    local expanded = not options.trackerCollapsed and not panel.summaryFolded
    local height = expanded and panel.summaryHeight or 0
    local below = footer and (TITLE_HEIGHT + height) or 0
    panel.summary:SetShown(expanded)
    panel.collapse.tooltip = options.trackerCollapsed and "Expand quest tracker"
        or expanded and "Hide route controls\nClick the + or − on the map to switch sizes. Drag a lower corner to resize the larger map."
            .. "\nClick terrain or an icon to add a waypoint. Right-click a waypoint to remove it.\nScroll to zoom, drag to pan, right-click terrain to reset."
            .. "\nCtrl-left-click to zoom in or Ctrl-right-click to zoom out."
        or "Show route controls"
    panel.listShift = TITLE_HEIGHT + height - LIST_OFFSET
    panel.header:ClearAllPoints()
    if footer then
        panel.header:SetPoint("BOTTOMLEFT", 0, height)
        panel.header:SetPoint("BOTTOMRIGHT", 0, height)
    else
        panel.header:SetPoint("TOPLEFT")
        panel.header:SetPoint("TOPRIGHT")
    end
    panel.body:SetPoint("TOPLEFT", 0, footer and 0 or -TITLE_HEIGHT)
    panel.body:SetPoint("BOTTOMRIGHT", 0, FOOTER + below)
    panel.scroll:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 10, footer and 0 or -height)
    panel.divider:SetShown(not footer)
    panel.resizeGrips[1]:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 1, below + 1)
    panel.resizeGrips[2]:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -1, below + 1)
end

function Tracker.PlaceBar(footer)
    local changed = options.trackerFooter ~= footer
    options.trackerFooter = footer
    if changed then SavePosition() end
    Tracker.LayoutSections()
end

local function FinishLayoutGesture()
    local gesture = layoutGesture
    if not gesture then return end
    layoutGesture = nil
    if gesture == panel.summarySizer then
        panel.summarySizer = nil
        gesture:SetScript("OnUpdate", nil)
        QueueRefresh()
        return
    end
    panel:StopMovingOrSizing()
    panel:SetUserPlaced(false)
    if gesture == "resize" then
        if panel.resizeWidth ~= panel:GetWidth() then panel.mapMaximized = false end
        panel.resizeWidth = nil
        options.trackerWidth = panel:GetWidth()
        options.trackerHeight = panel:GetHeight()
        QueueRefresh()
    end
    SavePosition()
    if panel.mapMaximized then QueueRefresh() end
    if panel.lootDrawer then panel.lootDrawer:Place() end
end

function Tracker.ResetPosition()
    if not panel then return end
    FinishLayoutGesture()
    options.trackerPosition, options.trackerWidth, options.trackerHeight = nil, nil, nil
    options.trackerSummary, options.headerInset, panel.mapMaximized = nil, nil, false
    panel:SetWidth(WIDTH)
    QueueRefresh()
    panel:ClearAllPoints()
    panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -300)
    if options.trackerFooter then SavePosition() end
    if panel.lootDrawer then panel.lootDrawer:Place() end
end

local function UpdateResizeBounds()
    local maxWidth = math.max(MIN_WIDTH, math.min(580, UIParent:GetWidth() - 24))
    local maxHeight = math.max(MIN_HEIGHT, UIParent:GetHeight() - 24)
    panel:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, maxWidth, maxHeight)
    return maxWidth
end

local function NativeTrackerAvailable()
    return nativeTracker and not (nativeTracker.IsForbidden and nativeTracker:IsForbidden())
end

local function NativeIsShown()
    if not NativeTrackerAvailable() then return false end
    local shown = nativeTracker:IsShown()
    return Readable(shown) and shown == true
end

local function ReadNativeAlpha()
    if not NativeTrackerAvailable() or not nativeTracker.GetAlpha or not nativeTracker.SetAlpha then return end
    local ok, alpha = pcall(nativeTracker.GetAlpha, nativeTracker)
    if ok and Readable(alpha) and type(alpha) == "number" and alpha >= 0 and alpha <= 1 then return alpha end
end

-- Mask without changing Blizzard's managed frame layout while auras are secret.
local function MaskNativeTracker()
    local alpha = ReadNativeAlpha()
    if alpha and alpha > 0 and pcall(nativeTracker.SetAlpha, nativeTracker, 0) then
        nativeAlphaBeforeMask = alpha
    end
end

local function RestoreNativeAlpha()
    if nativeAlphaBeforeMask == nil then return end
    local alpha = ReadNativeAlpha()
    if alpha == nil then return end
    -- Only undo our mask. If Blizzard or another addon already supplied an
    -- opacity after we masked it, leave that result alone.
    if alpha ~= 0 or pcall(nativeTracker.SetAlpha, nativeTracker, nativeAlphaBeforeMask) then
        nativeAlphaBeforeMask = nil
    end
end

local function ApplyVisibility()
    if not panel then return end
    local enabled = options.trackerEnabled
    local restricted = addon.AurasRestricted()
    if enabled then
        MaskNativeTracker()
        if not restricted and NativeIsShown() then
            local ok = pcall(nativeTracker.Hide, nativeTracker)
            hidNative = hidNative or (ok and not NativeIsShown())
        end
    else
        RestoreNativeAlpha()
        if not restricted and hidNative and NativeTrackerAvailable() then
            local ok = NativeIsShown() or pcall(nativeTracker.Show, nativeTracker)
            if ok then hidNative = false end
        end
    end
    -- Keep an available tracker if the player requests Blizzard's while
    -- it still needs a protected Show.
    local waitingForNative = not enabled and (nativeAlphaBeforeMask ~= nil
        or (restricted and hidNative and not NativeIsShown()))
    panel:SetShown(enabled or waitingForNative)
    returnButton:SetShown(not enabled and not panel:IsShown())
    QueueRefresh()
end

local function QueueVisibility()
    if visibilityQueued then return end
    visibilityQueued = true
    C_Timer.After(0, function()
        visibilityQueued = nil
        ApplyVisibility()
    end)
end

local function WatchNativeTracker()
    if nativeTracker or not ObjectiveTrackerFrame then return end
    nativeTracker = ObjectiveTrackerFrame
    local function NativeVisibilityChanged()
        if options.trackerEnabled or hidNative or nativeAlphaBeforeMask ~= nil then QueueVisibility() end
    end
    -- Leave Blizzard's Show/Hide call stack before changing the native tracker.
    nativeTracker:HookScript("OnShow", NativeVisibilityChanged)
    nativeTracker:HookScript("OnHide", NativeVisibilityChanged)
end

function Tracker.SetEnabled(enabled)
    options.trackerEnabled = enabled
    WatchNativeTracker()
    ApplyVisibility()
end

function Tracker.IsEnabled()
    return options.trackerEnabled
end

local function HubTime(seconds)
    if seconds < 60 then return string.format("~%d sec", math.floor(seconds + 0.5)) end
    return string.format("~%.1f min", seconds / 60)
end

function Tracker.AddStopEntries(tooltip, stop, view)
    local compact = view and view.compact
    local first = view and view.titleShown and 2 or 1
    local limit = compact and 2 or 6
    local names = stop.questNames
    if first == 2 then
        if stop.fieldStep then tooltip:AddLine(stop.label, 1, 1, 1, true) end
        if stop.targetLabel then tooltip:AddLine(stop.targetLabel, 1, 1, 1, true) end
    end
    for index = first, math.min(#names, limit) do tooltip:AddLine(names[index], 1, 1, 1, true) end
    if #names > limit then tooltip:AddLine("+" .. (#names - limit) .. " more", 0.72, 0.80, 0.80) end
    if stop.partyMembers then
        local color = stop.partyColor
        local label = "For " .. stop.partyMembers
        if color then tooltip:AddLine(label, color[1], color[2], color[3], true)
        else tooltip:AddLine(label, .72, .92, .89, true) end
    end
    if stop.mapKey or stop.kind == "book" or stop.kind == "trainer" or stop.kind == "bank" then
        tooltip:AddLine(stop.mapName .. " · " .. stop.detail, .72, .90, .86, true)
        if stop.training then
            for i=1,math.min(#stop.training,limit) do
                local offer = stop.training[i]
                tooltip:AddLine((offer.check and "Check · " or "") .. offer.name, .95, .84, .56, true)
            end
            if #stop.training > limit then tooltip:AddLine("+" .. (#stop.training-limit) .. " more") end
        end
    end
    for _, item in ipairs(stop.gearItems or {}) do
        tooltip:AddLine("Gear · " .. RouteRows.GearLine(item), .57, .96, .75, true)
    end
    if stop.kind == "vendor" then
        tooltip:AddLine(QuestLoomRouter.StopReason(stop), 0.72, 0.80, 0.80, true)
        if stop.vendorHandIns then
            tooltip:AddLine(string.format("Sell and turn in %d %s here · saves %s",
                stop.vendorHandIns, stop.vendorHandIns == 1 and "quest" or "quests",
                HubTime(stop.vendorHubSavings)), 0.72, 0.80, 0.80, true)
        elseif stop.vendorExtraSeconds then
            tooltip:AddLine(stop.vendorExtraSeconds < 3 and "Vendor on your route"
                or (HubTime(stop.vendorExtraSeconds) .. " extra travel"), 0.72, 0.80, 0.80, true)
        end
        if not compact then
            tooltip:AddLine(stop.possibleVendor and "Recorded vendor location" or "Merchant seen here", 0.72, 0.80, 0.80, true)
        end
    end
    if stop.recipeItems then
        local visible = compact and 2 or 8
        for index = 1, math.min(visible, #stop.recipeItems) do
            local recipe = stop.recipeItems[index]
            tooltip:AddLine(recipe.name, 1, .89, .70, true)
            if not compact then
                tooltip:AddLine(RouteRows.RecipeCounts(recipe), .72, .80, .80, true)
            end
            if not compact and (recipe.price or recipe.extended) then
                local detail = recipe.price and addon.QuestGold.Coins(recipe.price) or ""
                if recipe.extended then detail = (detail ~= "" and detail .. " + " or "") .. "merchant trade cost" end
                if (recipe.quantity or 0) > 1 then detail = detail .. " for " .. recipe.quantity end
                if (recipe.stock or 0) > 0 then detail = detail .. " · " .. recipe.stock .. " last seen in stock" end
                tooltip:AddLine(detail, .72, .80, .80)
            end
        end
        if #stop.recipeItems > visible then
            tooltip:AddLine("+" .. (#stop.recipeItems - visible) .. " more recipes", .72, .80, .80)
        end
        if not compact then
            tooltip:AddLine(stop.recipeSeenAt and ("Merchant last checked " .. date("%b %d at %H:%M", stop.recipeSeenAt))
                or "Recorded seller · check stock and price at the merchant", .72, .80, .80, true)
            if stop.recipeExtraSeconds then
                tooltip:AddLine(stop.recipeExtraSeconds < 3 and "Along your route"
                    or (HubTime(stop.recipeExtraSeconds) .. " extra travel"), .72, .80, .80)
            end
        end
    end
    if stop.pickupGiverName then
        tooltip:AddLine(stop.pickupGiverName, 0.95, 0.83, 0.53, true)
    end
    if stop.chainParent then tooltip:AddLine(stop.pickupReason, 1, .83, .40, true) end
    if stop.pickupHint then tooltip:AddLine(stop.pickupHint, 0.72, 0.80, 0.80, true) end
    if not compact and stop.greyReason then
        tooltip:AddLine("Kept on route · " .. stop.greyReason, 0.72, 0.80, 0.80, true)
    end
    if stop.floorHint and stop.floorHint ~= stop.pickupHint then
        tooltip:AddLine(stop.floorHint, 0.72, 0.80, 0.80, true)
    end
    if stop.estimate then
        tooltip:AddLine(QuestLoomRouter.EstimateLabel(stop.estimate, compact), 0.60, 0.80, 0.77, true)
        if not compact and stop.estimate.gold then
            tooltip:AddLine("Counts quest cash and vendor value, including the most valuable reward choice.", 0.75, 0.83, 0.81, true)
            if (stop.estimate.fare or 0) > 0 then
                tooltip:AddLine("Flight fare deducted · " .. addon.QuestGold.Coins(stop.estimate.fare), 0.75, 0.83, 0.81, true)
            end
        end
    end
    local routePlan, hub = stop.xpRoutePlan, stop.completionBeforeHub or stop.completionHub
    if compact then
        if routePlan and (routePlan.travelSaved or 0) >= 5 then
            tooltip:AddLine(string.format("%s less travel across %d quests", HubTime(routePlan.travelSaved), routePlan.count),
                0.66, 0.91, 0.86, true)
        end
        if stop.estimate or routePlan or hub or stop.xpQuick or stop.onWaySaving or stop.completionTravel or stop.terrainHint
            or stop.greyReason or stop.sharedPickupTargets or stop.spawnPlan or stop.kind == "vendor" or stop.recipeItems
            or #names > limit then
            tooltip:AddLine("Hold Shift for details", 0.67, 0.74, 0.73)
        end
        return
    end
    if hub then
        local line = "Pickup hub"
        if stop.completionBeforeHub then
            local action = (stop.turnInCount or 0) > 0 and "Hand in here before " or "Finish this objective before "
            line = action .. hub.title
        end
        tooltip:AddLine(string.format("%s · %d confirmed, %d possible pickups nearby", line, hub.confirmed, hub.possible),
            0.72, 0.80, 0.80, true)
    end
    local travel = stop.completionTravel
    if stop.onWaySaving then
        tooltip:AddLine("Doing this objective now saves " .. HubTime(stop.onWaySaving) .. " of travel on this route.",
            0.72, 0.80, 0.80, true)
    end
    if travel then
        tooltip:AddLine("Saves " .. HubTime(travel.seconds) .. " of estimated travel vs. visiting " .. travel.title .. " first.",
            0.72, 0.80, 0.80, true)
    end
    if routePlan then
        local format = BreakUpLargeNumbers or tostring
        tooltip:AddLine(string.format("%d quests · ~%s XP in %s", routePlan.count, format(math.floor(routePlan.xp + 0.5)),
            HubTime(routePlan.seconds)), 1, 0.83, 0.40, true)
        if (routePlan.travelSaved or 0) >= 5 then
            tooltip:AddLine("Saves " .. HubTime(routePlan.travelSaved) .. " of estimated travel across these quests.",
                0.66, 0.91, 0.86, true)
        end
    end
    local quick = stop.xpQuick
    if quick then
        tooltip:AddLine((quick.unlock and "Likely unlocks " or "Confirmed pickup nearby · ") .. quick.title,
            1, 0.83, 0.40, true)
        tooltip:AddLine("Hand in now and finish that delivery in " .. HubTime(quick.seconds)
            .. " · First planned hand-in in " .. HubTime(quick.firstPayout), 0.74, 0.80, 0.78, true)
        if quick.unlock then tooltip:AddLine("A possible follow-up still needs confirmation from the quest giver.", 0.66, 0.91, 0.86, true) end
    end
    if stop.terrainHint then
        tooltip:AddLine(stop.terrainHint, 0.72, 0.80, 0.80, true)
    end
    if stop.sharedPickupTargets then
        tooltip:AddLine("Shares quest targets with an upcoming stop.", 0.60, 0.80, 0.77, true)
    end
    local plan = stop.spawnPlan
    if plan then
        local text = string.format("~%.0f kills · %d known spots on first pass · %d modeled %s",
            plan.kills, plan.locations, plan.passes, plan.passes == 1 and "pass" or "passes")
        tooltip:AddLine(text, 0.60, 0.80, 0.77, true)
        if plan.firstDrops > 0 then
            tooltip:AddLine(string.format("~%.1f expected quest drops on first pass%s", plan.firstDrops,
                plan.assumedDrops and " (uses a 25% rate where unknown)" or ""), 0.75, 0.83, 0.81, true)
        end
        local format = BreakUpLargeNumbers or tostring
        local questXP = stop.estimate and stop.estimate.questXP
        tooltip:AddLine((questXP and (format(questXP) .. " quest XP + ") or "") .. "~" .. format(plan.killXP)
            .. " kill XP. Spawn availability is estimated.", 0.75, 0.83, 0.81, true)
    end
end

local function XPTime(seconds)
    seconds = math.floor(seconds)
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function XPNumber(number)
    return (BreakUpLargeNumbers or tostring)(math.floor(number + 0.5))
end

local function LevelETA(seconds)
    if seconds < 60 then return "<1 min" end
    local minutes = math.ceil(seconds / 60)
    if minutes < 60 then return string.format("~%d min", minutes) end
    local hours = math.floor(minutes / 60)
    if hours < 24 then
        return minutes % 60 > 0 and string.format("~%dh %02dm", hours, minutes % 60) or string.format("~%dh", hours)
    end
    local days = math.floor(hours / 24)
    return hours % 24 > 0 and string.format("~%dd %dh", days, hours % 24) or string.format("~%dd", days)
end

local xpStatus = {
    tracking = "Tracking", idle = "Idle", paused = "Paused", afk = "AFK", loading = "Loading",
    dead = "Dead", unavailable = "Unavailable",
}

function Tracker.SetXPState(waypoint, status, target, last, forecast)
    if not panel then return end
    local state = panel.xpState
    state.waypoint, state.status, state.target, state.last, state.forecast = waypoint, status, target, last, forecast
    local remaining = status ~= "paused" and status ~= "loading" and forecast and forecast.remaining or nil
    if state.remaining ~= remaining then
        state.remaining = remaining
        if options.trackerLevelLine then QueueRefresh() end
    end
end

local function XPDetails(self)
    if not self.status then return end
    local waypoint = self.waypoint
    local rate = addon.XPMonitor.Rate(waypoint)
    GameTooltip:AddLine(rate and ("Actual " .. XPNumber(rate) .. " XP/min") or "Measured XP for this waypoint",
        1, 0.83, 0.40, true)
    if waypoint then
        GameTooltip:AddLine(XPNumber(waypoint.xp) .. " XP in " .. XPTime(waypoint.seconds) .. " active time · "
            .. xpStatus[self.status], 0.66, 0.91, 0.86, true)
    else
        GameTooltip:AddLine("No waypoint is being timed.", 0.66, 0.91, 0.86, true)
    end
    GameTooltip:AddLine("Each new waypoint starts at zero. The clock holds while dead, idle, or paused.",
        0.74, 0.80, 0.78, true)
    if waypoint and waypoint.seconds < addon.XPMonitor.RateSeconds then
        GameTooltip:AddLine("XP/min appears after 15 seconds of active time.", 0.74, 0.80, 0.78, true)
    end
    local forecast = self.forecast
    if forecast then
        local detail = XPNumber(forecast.remaining) .. " XP to level " .. forecast.level
        if forecast.seconds then detail = detail .. " · " .. LevelETA(forecast.seconds) .. " of active play at this pace" end
        GameTooltip:AddLine(detail, 0.66, 0.91, 0.86, true)
    end
    if self.target then GameTooltip:AddLine("Checking the route estimate for " .. self.target .. ".", 0.74, 0.80, 0.78, true) end
    local last = self.last
    if last then
        GameTooltip:AddLine("Last check · " .. last.title, 1, 0.83, 0.40, true)
        GameTooltip:AddLine(XPNumber(last.xp * 60 / last.seconds) .. " actual vs "
            .. XPNumber(last.estimatedXP * 60 / last.estimatedSeconds) .. " estimated XP/min", 1, 1, 1, true)
        GameTooltip:AddLine(XPNumber(last.xp) .. " XP in " .. XPTime(last.seconds) .. " vs "
            .. XPNumber(last.estimatedXP) .. " XP in ~" .. XPTime(last.estimatedSeconds), 0.74, 0.80, 0.78, true)
        GameTooltip:AddLine("Actual includes any rested, exploration, or other XP earned during the run.",
            0.74, 0.80, 0.78, true)
    else
        GameTooltip:AddLine("Finish a rated quest while it remains your next stop to check its estimate.",
            0.74, 0.80, 0.78, true)
    end
end

local function Fare(copper)
    if copper == 0 then return "free" end
    if _G.GetCoinTextureString then return _G.GetCoinTextureString(copper) end
    return copper .. " copper"
end

local function TravelDetail(plan)
    local to = plan.to and (plan.to.name:match("^[^,]+") or plan.to.name)
    if plan.index > 1 then return QuestLoomRouter.TravelAfter(plan) end
    if plan.kind == "flight" then
        local nextStep = (plan.hops or 1) > 1 and " · then transfer"
            or plan.nextTravel and (" · " .. QuestLoomRouter.TravelAfter(plan.nextTravel))
            or (plan.walkAfter or 0) > 0 and " · then walk" or ""
        return "Fly to " .. to .. nextStep
    end
    if to then return "Hearth to " .. plan.name .. " · fly to " .. to end
    return "Hearth to " .. plan.name .. " · saves " .. HubTime(plan.savings)
end

local function AddFlightExit(plan)
    if plan.hops and plan.hops > 1 then
        GameTooltip:AddLine("Transfer at " .. plan.to.name .. " to reach " .. plan.finalTo.name .. " · "
            .. plan.hops .. " tickets, " .. Fare(plan.fare) .. " total.", 0.72, 0.80, 0.80, true)
    end
    if (plan.walkAfter or 0) > 0 then
        local stop = routeStops[plan.index]
        local target = stop and stop.mapName
        target = target and target ~= "Unknown zone" and (" in " .. target) or ""
        GameTooltip:AddLine("From " .. (plan.finalTo or plan.to).name .. ", continue on foot to stop #"
            .. plan.index .. target .. " · " .. HubTime(plan.walkAfter) .. " walking.", 0.72, 0.80, 0.80, true)
    end
end

local function AddTravelDetails(plan)
    local when = plan.index == 1 and "Before this stop" or "After stop #" .. (plan.index - 1)
    if plan.kind ~= "flight" then
        GameTooltip:AddLine(when .. ", hearth to " .. plan.name .. ".", 1, 0.83, 0.40, true)
        when = "After hearthing"
    end
    if plan.from then
        GameTooltip:AddLine(when .. ", visit the flight master at " .. plan.from.name .. " and select " .. plan.to.name
            .. " (" .. Fare(plan.firstFare or plan.fare) .. ").", 1, 0.83, 0.40, true)
        AddFlightExit(plan)
        GameTooltip:AddLine(plan.estimated and "Flight time includes an estimate for an unmeasured route."
            or "Flight time is based on your recorded trips.", 0.72, 0.80, 0.80, true)
    end
    GameTooltip:AddLine("Travel to stop #" .. plan.index .. " takes " .. HubTime(plan.via) .. " vs. " .. HubTime(plan.walk)
        .. " on foot.", 0.72, 0.80, 0.80, true)
end

-- Grouped stops may contain several quests. A manually chosen member owns
-- the focus title, row highlight, and party comparison together.
local function FocusAtStop(stop)
    if stop.mapKey then return nil, "Current stop · Map pin", stop.label end
    if stop.kind == "corpse" then return nil, "Current stop · Recover", stop.label end
    if stop.partyMembers then
        local id = stop.partyForYou and stop.questID or nil
        local action = stop.kind == "turnIn" and "Turn in" or stop.kind == "pickup" and "Pick up" or "Objective"
        return id, "Party route · " .. action, stop.title, id and stop.kind ~= "pickup", nil, id and stop.kind
    end
    if stop.kind == "trainer" then return nil, "Current stop · " .. (stop.trainerLabel or "Class trainer"), stop.label end
    if stop.kind == "bank" then return nil, "Current stop · Bank pickup", stop.label end
    if stop.kind == "vendor" then return nil, "Current stop · Vendor", stop.label end
    if stop.kind == "book" then return nil, "Current stop · Library book", stop.label end
    if stop.kind == "gear" then return nil, "Current stop · Farm gear", stop.label end
    if stop.kind == "recipe" then return nil, "Current stop · Buy recipes", stop.label end
    if stop.profession then return nil, "Current stop · Gather", stop.label end
    local id = stop.manualQuestID or stop.questID or stop.questIDs[1]
    for _, pickup in ipairs(stop.pickups or {}) do
        if pickup.questID == id then
            return id, "Current stop · " .. PickupAction(pickup), pickup.title, false, pickup.difficulty, "pickup"
        end
    end
    local title = stop.title or stop.label
    local action = stop.fieldStep and (stop.fieldStep.collect and "Collect item" or "Use item") or (stop.kind == "turnIn" and "Turn in")
    if stop.manualQuestID and id ~= (stop.questID or stop.questIDs[1]) then
        local name = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
        if Readable(name) and type(name) == "string" then title = name
        else
            for index, memberID in ipairs(stop.questIDs) do
                if memberID == id then title = stop.questNames[index] or title break end
            end
        end
        local ready = C_QuestLog.IsComplete(id)
        action = Readable(ready) and ready and "Turn in" or nil
    end
    local candidate = routePriorities and routePriorities[id]
    return id, action and ("Current quest · " .. action) or "Current quest", title, true,
        candidate and candidate.difficulty or (id == stop.questID and stop.difficulty),
        action == "Turn in" and "turnIn" or "objective"
end

function Tracker.UpdateRecipeAlert()
    local button = panel.recipeAlert
    if not button then return end
    local on, unlocked = options.recipeWaypoints ~= false, Tracker.CanChangeRoute()
    local count, vendor, distance = addon.ProfessionRoutes.Nearby(button.player)
    button:GetNormalTexture():SetDesaturated(not on)
    button.count:SetText(count > 0 and tostring(count) or "")
    button.tooltip = "Recipe waypoints · " .. (on and "On" or "Off")
        .. "\nPossible recipes within " .. YardLabel(options.recipeAlertDistance) .. " · " .. count
        .. (vendor and ("\nNearest · " .. vendor .. " · " .. YardLabel(distance)) or "")
        .. (unlocked and "\nLeft-click to toggle waypoints." or "\nThe party leader controls this route.")
        .. "\nRight-click for profession settings."
end

function RouteRows.StopCreature(stop, id)
    if not stop then return end
    local point = stop
    if id then
        if id ~= (stop.questID or stop.questIDs[1]) then point = routePriorities and routePriorities[id] end
        for _, pickup in ipairs(stop.pickups or {}) do
            if pickup.questID == id then point = pickup break end
        end
        if not point then return end
    end
    -- A grouped waypoint may contain a vendor, pickups and active quests.
    -- Resolve the action for this row, including secondary quests at the same stop.
    local kind, key = point.kind
    if kind == "vendor" or kind == "recipe" then
        key = point.vendorGiver
    elseif kind == "turnIn" then
        key = point.turnInGiver
    elseif kind == "pickup" or kind == "possiblePickup" then
        kind = "pickup"
        key = point.pickupGiver
    elseif kind == "gear" or kind == "trainer" or kind == "bank" then
        return point.npcID
    elseif kind == "objective" and not point.fieldStep then
        -- The sweep entry identifies the actual farming target, even when
        -- several different enemies can drop the requested item.
        local enemy = point.spawnPlan and point.spawnPlan.npcID or point.npcID
        if enemy then return enemy end
    else
        return
    end
    if type(key) == "string" then return tonumber(key:match("^1:(%d+)$")) end
    local locations = addon.QuestieLocations
    if not id or not locations or not locations.QuestNPC then return end
    if point.questPortrait == nil then point.questPortrait = locations.QuestNPC(id, kind, point) or false end
    if point.questPortrait then return point.questPortrait end
end

function RouteRows.PreparePortrait(frame, owner)
    frame:SetSize(36, 36)
    frame:SetScript("OnEnter", function(self)
        if not owner.portraitReady then return end
        local locations = addon.QuestieLocations
        local name = locations and locations.CreatureName and locations.CreatureName(owner.portraitID)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(name or "Waypoint NPC")
        GameTooltip:AddLine("Click to view drops", .72, .80, .80)
        GameTooltip:Show()
    end)
    frame:SetScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" or not owner.portraitReady or not panel.lootDrawer then return end
        HideTooltip(self)
        panel.lootDrawer:ShowCreature(owner.portraitID)
    end)
    frame:SetScript("OnLeave", HideTooltip)
    frame:SetScript("OnHide", HideTooltip)
end

function RouteRows.PortraitChanged(row)
    if row.portraitReady then row.stopPortrait:EnableMouse(true) end
    QueueRefresh()
end

function RouteRows.UpdatePortrait(owner, id, force)
    addon.MonsterIcons.BindModel(owner, id, force, RouteRows.PreparePortrait, RouteRows.PortraitChanged)
end

function Tracker.SetRouteState(enabled, stops, distance, priorities, distances, numberedDistances, travel, proximity, player, join)
    Tracker.PartySettingsChanged()
    if panel.waypointButton and panel.waypointAdvice ~= enabled then
        panel.waypointAdvice = enabled
        UpdateRouteControls()
    end
    if panel.recipeAlert then
        panel.recipeAlert.player = enabled and player or nil
        Tracker.UpdateRecipeAlert()
    end
    routePriorities, waypointDistances, routedDistances = priorities, distances, numberedDistances
    travelPlan, objectiveProximity = enabled and travel, enabled and proximity or nil
    local after, destination = QuestLoomRouter.HearthDeparture(travelPlan)
    if after ~= panel.hearthAfter or destination ~= panel.hearthName then
        panel.hearthAfter, panel.hearthName = after, destination
        QueueRefresh()
    end
    local focus = GetDungeonFocus()
    local inSearchArea = enabled and stops[1] and stops[1].inSearchArea or nil
    local joining = join and true or nil
    if panel.joining ~= joining then
        panel.joining = joining
        QueueRefresh()
    end
    local activeDungeon = addon.DungeonRun and addon.DungeonRun.CurrentKey()
    if routeStops ~= stops or routeDungeonFocus ~= focus or panel.inSearchArea ~= inSearchArea
        or panel.activeDungeon ~= activeDungeon then
        panel.activeDungeon = activeDungeon
        panel.objectiveNumbers = {}
        for index, waypoint in ipairs(stops) do
            if waypoint.objectiveIndex and (not waypoint.partyMembers or waypoint.partyForYou) then
                local numbers = panel.objectiveNumbers[waypoint.questID] or {}
                numbers[waypoint.objectiveIndex] = index
                panel.objectiveNumbers[waypoint.questID] = numbers
            end
        end
        panel.watchDirty = true
        panel.inSearchArea = inSearchArea
        routeStops, routeDungeonFocus = stops, focus
        RefreshInspector()
        QueueRefresh()
    elseif panel:IsShown() and not options.trackerCollapsed and not refreshQueued and DetailRangeChanged() then
        QueueRefresh()
    end
    -- Searches can finish without replacing the route table.
    local slider = Tracker.routeMap and Tracker.routeMap.rangeSlider
    if enabled and slider and slider:IsShown() then slider.updateLabel() end
    local stop = enabled and stops[1] or nil
    if stop then
        local id, kind, title, accepted, difficulty, lootAction = FocusAtStop(stop)
        panel.focusDifficulty = difficulty
        if id ~= panel.focusID or accepted ~= panel.focusAccepted then UpdatePartySummary(nil) end
        panel.focusID, panel.focusAccepted = id, accepted
        if panel.lootDrawer then panel.lootDrawer:SetQuest(id, title, lootAction) end
        panel.focusKind = kind
        local possible = stop.possiblePickupCount
        if accepted and stop.pickupCount > 0 and stop.pickupCount < #stop.questNames then
            local confirmed = stop.pickupCount - possible
            if confirmed > 0 then title = title .. " +" .. confirmed .. (confirmed == 1 and " pickup" or " pickups") end
            if possible > 0 then title = title .. " +" .. possible .. (possible == 1 and " possible pickup" or " possible pickups") end
        elseif #stop.questIDs > 1 then
            title = title .. " +" .. (#stop.questIDs - 1) .. " more"
        end
        panel.focusTitle = title
        local label = RouteRows.Custom() and "Custom route" or "Route"
        panel.routeLabel:SetText(label .. " · " .. #stops .. (#stops == 1 and " stop" or " stops"))
        if inSearchArea then
            panel.routeDetail:SetText("In search area" .. (stop.targetLabel and " · " .. stop.targetLabel or ""))
        elseif travelPlan and travelPlan.index <= 2 then
            local detail = travelPlan.index == 1 and stop.vendorHandIns and travelPlan.kind == "hearth"
                and string.format("Hearth to %s · %d %s", travelPlan.name, stop.vendorHandIns,
                    stop.vendorHandIns == 1 and "turn-in" or "turn-ins")
            panel.routeDetail:SetText(detail or TravelDetail(travelPlan))
        else
            local reason = stop.partyMembers and ("For " .. stop.partyMembers)
                or stop.approachHint or stop.fieldStep and id == stop.questID and stop.fieldStep.label
                or stop.gearItems and stop.kind ~= "gear" and ("Gear · " .. stop.gearItems[1].name)
                or QuestLoomRouter.StopReason(stop, Tracker.RouteOptions().partyQuestSort, Tracker.RouteOptions().completionist)
            panel.routeDetail:SetText(reason
                .. (distance and string.format("  ·  %.0f yd", distance) or ""))
        end
    else
        panel.focusID, panel.focusAccepted = nil, nil
        if panel.lootDrawer then panel.lootDrawer:SetQuest() end
        UpdatePartySummary(nil)
        panel.focusTitle, panel.focusKind, panel.focusDifficulty = nil, nil, nil
        local floor = activeDungeon or focus
        panel.routeLabel:SetText(enabled and (floor and addon.DungeonTiles and addon.DungeonTiles[floor]
            and "Dungeon map · Click to place a waypoint" or focus and "No waypoints for this dungeon" or "No quest waypoints")
            or "Route paused")
        panel.routeDetail:SetText("")
    end
    -- Keep navigation instructions visible, with the quest and its rationale on the row and tooltip.
    if join then
        if not stop then panel.routeLabel:SetText("Party route") end
        panel.routeDetail:SetText(string.format("|T%s:16|t %s · %.0f yd · Only you", join.icon, join.title, join.distance))
    end
    local travelVisible = not not (join or stop and not inSearchArea and travelPlan and travelPlan.index <= 2)
    if panel.routeDetail:IsShown() ~= travelVisible then
        panel.routeDetail:SetShown(travelVisible)
        QueueRefresh()
    elseif travelVisible and not refreshQueued and panel.detailHeight ~= panel.routeDetail:GetStringHeight() then
        QueueRefresh()
    end
end

local function UpdateResizeGrips()
    local expanded = not options.trackerCollapsed
    panel.resizeGrips[1]:SetShown(expanded and not not IsControlKeyDown())
    panel.resizeGrips[2]:SetShown(expanded)
end

-- Reflow only when a timer wraps, a dock changes or the number of rows changes.
function Tracker.SetTransitRows(docks)
    if not panel then return end
    panel.transitRows = panel.transitRows or {}
    local rows = panel.transitRows
    local reflow = false
    for i, dock in ipairs(docks) do
        local row = rows[i]
        if not row then
            row = CreateFrame("Button", nil, panel.summary)
            rows[i] = row
            row:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            row.interval = TrackerText.New(row, "GameFontHighlightSmall", "transit")
            row.interval:SetPoint("TOPRIGHT")
            ThemeText(row.interval, "detail")
            row.label = TrackerText.New(row, "GameFontHighlightSmall", "transit")
            row.label:SetPoint("TOPLEFT")
            row.label:SetPoint("TOPRIGHT", row.interval, "TOPLEFT", -5, 0)
            ThemeText(row.label, "text")
            row.timer = TrackerText.New(row, "GameFontHighlightSmall", "transit")
            row:SetScript("OnEnter", function(self)
                local stop = self.dock
                if not stop then return end
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetText(stop.name .. " to " .. stop.destination)
                GameTooltip:AddLine("Runs about every " .. stop.interval)
                if stop.source then
                    GameTooltip:AddLine("Estimated timing · " .. stop.source .. (stop.observed and " · " .. stop.observed or ""))
                    if stop.approximate then GameTooltip:AddLine("Approximate third-party timing.", 1,.8,.35) end
                    if stop.stale then GameTooltip:AddLine("The schedule may have shifted since this observation.", 1, .8, .35, true) end
                    GameTooltip:AddLine("Shift-click on arrival to correct the timer.")
                else
                    if stop.conflict then GameTooltip:AddLine("Reports disagree. Waiting for a new sighting.", 1,.8,.35) end
                    GameTooltip:AddLine("Watching for dock calls and rides by you or your group.")
                    if options.transitSharing then GameTooltip:AddLine("Also checking guild and group timings.") end
                    GameTooltip:AddLine("You can also click the row on arrival.")
                end
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", HideTooltip)
            row:SetScript("OnHide", HideTooltip)
            row:SetScript("OnClick", function(self)
                if self.dock and (not self.dock.source or _G.IsShiftKeyDown()) then
                    addon.Transit.Mark(self.dock)
                end
            end)
        end
        if row.dock ~= dock or row.source ~= dock.source then
            HideTooltip(row)
            row.dock, row.source = dock, dock.source
            row.label:SetText(dock.label)
            row.interval:SetText("Every ~" .. dock.interval)
            reflow = true
        end
        row.timer:SetText(dock.status)
        if row.timerHeight ~= row.timer:GetStringHeight() then reflow = true end
        ThemeText(row.timer, dock.docked and "complete" or dock.source and "accent" or "detail")
        row:Show()
    end
    for i = #docks + 1, panel.transitCount or 0 do
        rows[i]:Hide()
        rows[i].dock, rows[i].source = nil, nil
    end
    if panel.transitCount ~= #docks then
        panel.transitCount = #docks
        QueueRefresh()
    elseif reflow and not refreshQueued then
        local oldShift = panel.listShift
        UpdateHeaderLayout()
        if panel.listShift ~= oldShift then QueueRefresh() end
    end
end

function Tracker.SetCollapsed(collapsed)
    FinishLayoutGesture()
    options.trackerCollapsed = collapsed
    Tracker.LayoutSections()
    panel.body:SetShown(not collapsed)
    if collapsed and panel.lootDrawer then panel.lootDrawer:Close() end
    Tracker.LayoutHeader()
    UpdateResizeGrips()
    if collapsed then
        panel.questHover = nil
        panel:SetHeight(TITLE_HEIGHT)
        SyncIdleUpdates()
    else
        ResetIdleFade(panel)
        Refresh()
    end
end

function Tracker.Show()
    Tracker.SetCollapsed(false)
    if not options.trackerEnabled then Tracker.SetEnabled(true) end
end

function Tracker.Toggle()
    if options.trackerEnabled and not options.trackerCollapsed then
        Tracker.SetCollapsed(true)
    else
        Tracker.Show()
    end
end

function Tracker.ResizeHandle(parent, flip, hint)
    local grip = addon.WindowLayout.ResizeGrip(parent, flip)
    grip:SetFrameLevel(math.max(panel.scroll:GetFrameLevel(), parent:GetFrameLevel()) + 5)
    SetControlHint(grip, hint)
    return grip
end

function Tracker.CreateSummaryGrip(map, flip)
    local view = map.viewport
    local grip = Tracker.ResizeHandle(view, flip, "Drag to set the larger map size. Right-click to reset it and return to tracker width.")
    grip:SetFrameLevel(map:GetFrameLevel() + 7)
    grip:SetPoint(flip and "BOTTOMLEFT" or "BOTTOMRIGHT")
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnClick", function()
        if layoutGesture then return end
        options.trackerSummary, panel.mapMaximized = nil, false
        QueueRefresh()
    end)
    grip:SetScript("OnDragStart", function(self)
        if layoutGesture or options.trackerCollapsed or panel.summaryFolded or not panel.mapMaximized then return end
        HideTooltip(self)
        layoutGesture, panel.summarySizer, panel.ctrlMove = self, self, false
        local x, y = GetCursorPosition()
        local scale = view:GetEffectiveScale()
        local width = view:GetWidth() + 24
        local aspect = map.homeArt.w / map.homeArt.h
        local center = (panel:GetLeft() or 0) - (UIParent:GetLeft() or 0) + panel:GetWidth() / 2
        local opposite = flip and UIParent:GetWidth() - center or center
        local radius = math.max(width / 2, width - opposite)
        self:SetScript("OnUpdate", function()
            local u, v = GetCursorPosition()
            local dx, dy = (u - x) * (flip and -1 or 1) / scale, (y - v) * aspect / scale
            -- Both edges move until the opposite edge reaches the screen.
            local reach = radius + dx
            local horizontal = reach + math.min(reach, opposite)
            local size = math.abs(horizontal - width) > math.abs(dy) and horizontal or width + dy
            size = math.min(map.maxWidth, math.max(panel:GetWidth() + 24, size))
            if options.trackerSummary and options.trackerSummary.width == size then return end
            options.trackerSummary = {width = size}
            UpdateHeaderLayout()
            SetBodyHeight(panel.content:GetHeight())
        end)
    end)
    local function EndResize()
        if layoutGesture == grip then FinishLayoutGesture() end
    end
    grip:SetScript("OnDragStop", EndResize)
    grip:SetScript("OnMouseUp", EndResize)
    grip:HookScript("OnHide", EndResize)
    return grip
end

local function CreateResizeGrip(corner, flip)
    local grip = Tracker.ResizeHandle(panel, flip, flip and "Ctrl-drag to resize QuestLoom" or "Drag to resize QuestLoom")
    grip:SetScript("OnDragStart", function(self)
        if (flip and not IsControlKeyDown()) or options.trackerCollapsed or layoutGesture then return end
        HideTooltip(self)
        panel.ctrlMove = IsControlKeyDown()
        panel.resizeWidth = panel:GetWidth()
        layoutGesture = "resize"
        panel:StartSizing(corner)
    end)
    local function EndResize()
        if layoutGesture == "resize" then FinishLayoutGesture() end
    end
    grip:SetScript("OnDragStop", EndResize)
    grip:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then EndResize() end end)
    return grip
end

local function AddFocusPartyDetails()
    for _, member in ipairs(panel.focusMembers or {}) do
        GameTooltip:AddLine(member.name .. " · " .. member.detail, 1, 1, 1, true)
    end
end

local function CreateListControls(parent, actions)
    local tools = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    tools:SetFrameStrata("FULLSCREEN_DIALOG")
    tools:Hide()
    panel.routeTools = tools
    local refresh = IconButton(tools, "Interface\\Buttons\\UI-RotationRight-Button-Up",
        "Recalculate route and restore removed waypoints\nCtrl-click to clear the custom route and resume the previous sort.",
        function()
            if not Tracker.CanChangeRoute() then return end
            if IsControlKeyDown() and RouteRows.Custom() then RouteRows.ClearCustom() end
            actions.rebuild()
        end)
    refresh:SetPoint("TOPRIGHT", -9, -8)
    panel.recalculate = refresh
    panel.routeToggles = {}
    local anchor = refresh
    local function RouteToggle(key, texture, label, hint, toggle, localOnly, shortcut)
        local container = (localOnly or shortcut) and parent or tools
        local button = HeaderButton(container, "", 23, function(self)
            HideTooltip(self)
            toggle(actions)
        end)
        if anchor:GetParent() ~= container then button:SetPoint("TOPRIGHT", -9, -4)
        else button:SetPoint("RIGHT", anchor, "LEFT", -4, 0) end
        button.icon = button:CreateTexture(nil, "ARTWORK")
        if key == "routeLock" then
            button.icon:SetAllPoints(button)
        else
            button.icon:SetPoint("CENTER")
            button.icon:SetSize(16, 16)
        end
        button.icon:SetTexture(texture)
        button.selectedWash = button:CreateTexture(nil, "BACKGROUND")
        button.selectedWash:SetAllPoints(button)
        TextureColor(button.selectedWash, "accent", .24)
        SetControlHint(button, "")
        button.label, button.hint, button.localOnly = label, hint, localOnly
        button.routeOption = key
        panel.routeToggles[shortcut or key], anchor = button, button
        return button
    end
    if actions.toggleRouteLock then
        RouteToggle("routeLock", 525908, "Lock route",
            "Keep unfinished stops in order this session. Accepted chain quests fit along the route. Progress, sales and recipes still update.\nParty members can move waypoints and edit strategy only while unlocked. The leader can still edit the plan.",
            function()
                if not Tracker.CanChangeRoute() then return end
                actions.toggleRouteLock()
                UpdateRouteControls()
            end)
    end
    local function Roads(shortcut)
        if not actions.terrainChanged or not addon.Terrain then return end
        return RouteToggle("stickToRoads", "Interface\\Icons\\INV_Misc_Map_01", "Stick to roads",
            "Prefer mapped roads and recorded paths when walking.", ToggleRoadPreference, false, shortcut)
    end
    Roads()
    if actions.sortChanged then
        panel.greenButton = RouteToggle("ignoreGreenPriority", "Interface\\Icons\\INV_Misc_Note_05",
            "Prioritize green turn-ins", "On · Do ready green quests near the grey cutoff first.\nOff · Move a solo objective first only when it saves travel time.",
            Tracker.ToggleGreenPriority)
    end
    panel.guildMapButton = RouteToggle("showGuildLocations", "Interface\\Icons\\INV_Shirt_GuildTabard_01",
        "Online guildmates", "Hover a portrait for names.\nFor remote positions, guildmates can enable Share my map position\nin Guild Info > Sharing > Live profile.",
        function()
            options.showGuildLocations = not options.showGuildLocations
            UpdateRouteControls()
            local map = Tracker.routeMap
            if map then
                map.showGuild = options.showGuildLocations
                map:RefreshGuild()
            end
        end, true)
    if actions.sortChanged then
        local button = IconButton(parent, "Interface\\AddOns\\QuestLoom\\Strategy", "Routing Strategy", function(self)
            HideTooltip(self)
            Tracker.OpenStrategyPicker(actions)
        end)
        button:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
        button:GetNormalTexture():SetTexCoord(6/64, 53/64, 2/64, 49/64)
        panel.strategyButton, anchor = button, button
    end
    panel.roadButton = Roads("roadShortcut")
    if actions.toggleWaypointAdvice then
        local button = RouteToggle("routePaused", "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
            "Waypoint advice", "", actions.toggleWaypointAdvice, true)
        button.symbol = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        button.symbol:SetPoint("CENTER")
        button.symbol:SetTextColor(0, 0, 0, 1)
        button.symbol:SetShadowOffset(0, 0)
        panel.waypointButton, panel.waypointAdvice = button, not options.routePaused
    end
    UpdateRouteControls()

    panel.partyProgress = TrackerText.New(panel.content, "GameFontHighlightSmall", "party")
    ThemeText(panel.partyProgress, "text")
    panel.partyProgress:Hide()
    panel.partyDetails = CreateFrame("Frame", nil, panel.content)
    panel.partyDetails:SetAllPoints(panel.partyProgress)
    panel.partyDetails:EnableMouse(true)
    panel.partyDetails:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(panel.focusTitle)
        AddFocusPartyDetails()
        GameTooltip:Show()
    end)
    panel.partyDetails:SetScript("OnLeave", HideTooltip)
    panel.partyDetails:SetScript("OnHide", HideTooltip)
    panel.partyDetails:Hide()
    panel.routeLabel = TrackerText.New(parent, "GameFontNormalLarge", "focus")
    ThemeText(panel.routeLabel, "accent")
    panel.routeLabel:SetJustifyV("TOP")
    local nextStopDetails = CreateFrame("Frame", nil, parent)
    nextStopDetails:SetAllPoints(panel.routeLabel)
    nextStopDetails:EnableMouse(true)
    nextStopDetails:SetScript("OnMouseUp", function(_, button)
        local stop = routeStops[1]
        if button == "RightButton" and stop and stop.mapKey then
            Tracker.RemoveMapWaypoint(stop)
        elseif button == "RightButton" and stop and stop.manualQuestID then
            Tracker.ShowQuestInspector(stop.manualQuestID)
        end
    end)
    nextStopDetails:SetScript("OnEnter", function(self)
        local stop = routeStops[1]
        if not stop then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(panel.focusTitle)
        GameTooltip:AddLine(panel.focusKind .. (stop.mapName and " · " .. stop.mapName or ""), .72, .80, .80)
        if not stop.partyMembers then GameTooltip:AddLine(panel.routeDetail:GetText(), 1, 0.83, 0.40, true) end
        local leg = travelPlan
        while leg do
            AddTravelDetails(leg)
            leg = leg.nextTravel
        end
        AddFocusPartyDetails()
        if stop.mapKey then
            if stop.ownerName then GameTooltip:AddLine("Placed by " .. stop.ownerName, 1, .84, .08) end
            if not stop.pinID or addon.PartyWaypoints.CanDelete(stop) then
                GameTooltip:AddLine("Right-click to remove this waypoint.", .72, .80, .80)
            end
        elseif stop.manualNext then
            GameTooltip:AddLine("Right-click to clear or inspect this next-stop override.", 0.72, 0.80, 0.80, true)
        end
        local routing = Tracker.RouteOptions()
        if routing.completionist then
            local reason = routing.partyQuestSort == "xp" and "XP per minute compares travel and work even when a turn-in is ready."
                or "Completionist starts with ready turn-ins and started quests, then checks whether doing nearby accepted work first saves travel."
            GameTooltip:AddLine(reason,
                0.72, 0.80, 0.80, true)
        end
        Tracker.AddStopEntries(GameTooltip, stop)
        local following = routeStops[2]
        if stop.pickupCount and stop.pickupCount > 0 and following and following.pickupCount
            and following.pickupCount > 0 then
            GameTooltip:AddLine("Then: " .. (following.pickupGiverName or following.label)
                .. (following.pickupHint and (" · " .. following.pickupHint) or ""), 0.60, 0.80, 0.77, true)
        end
        if stop.estimate then
            if stop.estimate.travelSeconds and stop.estimate.seconds then
                GameTooltip:AddLine(HubTime(stop.estimate.travelSeconds) .. " travel · "
                    .. HubTime(stop.estimate.seconds - stop.estimate.travelSeconds) .. " quest work and hand-in",
                    0.72, 0.80, 0.80, true)
            end
            local description = stop.spawnPlan and "Time includes local sweeping, combat, repeat passes and turn-in travel."
                or "Quest reward only. Time uses running distance and typical objective pace."
            GameTooltip:AddLine(description, 0.70, 0.76, 0.74, true)
            if stop.estimate.terrain then GameTooltip:AddLine(stop.estimate.terrain, 0.72, 0.80, 0.80, true) end
        end
        GameTooltip:Show()
    end)
    nextStopDetails:SetScript("OnLeave", HideTooltip)
    nextStopDetails:SetScript("OnHide", HideTooltip)
    panel.routeDetail = TrackerText.New(parent, "GameFontHighlightSmall", "detail")
    panel.routeDetail:SetPoint("TOPLEFT", 12, -32)
    panel.routeDetail:SetPoint("TOPRIGHT", -12, -32)
    ThemeText(panel.routeDetail, "detail")
    panel.routeDetail:Hide()

    local divider = parent:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("BOTTOMLEFT", 10, 5)
    divider:SetPoint("BOTTOMRIGHT", -10, 5)
    divider:SetHeight(1)
    panel.divider = divider
    TextureColor(divider, "detail", 0.24)
end

-- Older party leaders can still send retired strategies. Keep their itinerary
-- intact while limiting local saves and the picker to the available choices.
function Tracker.AvailableStrategies(settings)
    local order = QuestLoomRouter.Strategies(settings)
    local count = #order
    for i = count, 1, -1 do
        local available = false
        for _, choice in ipairs(SORT_CHOICES) do
            if choice.id == order[i] then available = true break end
        end
        if not available then table.remove(order, i) end
    end
    return order, #order < count
end

function Tracker.ApplyStrategies(actions, order)
    if not Tracker.CanChangeStrategies() or #order == 0 then return end
    if not Tracker.CanChangeRoute() then return addon.PartyPlan.RequestStrategies(order) end
    if addon.PartyPlan and addon.PartyPlan.UsePersonalStrategies then addon.PartyPlan.UsePersonalStrategies() end
    RouteRows.ClearCustom()
    QuestLoomRouter.SetStrategies(options, order)
    actions.sortChanged()
    RefreshList()
end

-- Four cascading menus can fold back over the tracker options. Keep the
-- priority editor independent of Blizzard's pooled menu frames and let the
-- player make several adjustments without reopening the options each time.
function Tracker.OpenStrategyPicker(actions)
    local picker = panel.strategyPicker
    if not picker then
        picker = panel.routeTools
        panel.strategyPicker = picker
        picker:SetSize(296, 96 + #SORT_CHOICES * 26)
        local function Dock()
            picker:SetPoint("TOPRIGHT", panel, "TOPLEFT", -6, 0)
        end
        Dock()
        picker.dragHeader = addon.DragWindow(picker, "StrategyPicker", 50, 120, Dock)
        picker:EnableMouse(true)
        picker:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        picker:SetBackdropColor(.035, .04, .05, 1)
        picker:SetBackdropBorderColor(.65, .48, .19, 1)
        local heading = NewText(picker, "GameFontNormalLarge")
        heading:SetPoint("TOPLEFT", 12, -12)
        heading:SetText("Routing Strategy")
        picker.hint = NewText(picker, "GameFontHighlightSmall")
        picker.hint:SetPoint("TOPLEFT", 12, -35)
        picker.done = Button(picker, "Done", 76, function() picker:Hide() end)
        picker.done:SetPoint("BOTTOMRIGHT", -10, 9)
        picker:SetScript("OnEvent", function(self)
            if self:IsShown() and not self:IsMouseOver() then self:Hide() end
        end)
        picker:RegisterEvent("GLOBAL_MOUSE_DOWN")

        -- Preserve the slots of inactive strategies. Only the enabled subset
        -- goes to the router and the party, in the order shown here.
        local function Slots(active, editable)
            local saved = editable and options.strategyOrder
            if type(saved) == "table" and #saved <= #SORT_CHOICES then
                local seen, count, index = {}, 0, 1
                for _, id in ipairs(saved) do
                    if not picker.rows[id] or seen[id] then break end
                    seen[id], count = true, count + 1
                    if id == active[index] then index = index + 1 end
                end
                if count == #saved and index > #active then
                    local slots = {unpack(saved)}
                    for _, choice in ipairs(SORT_CHOICES) do
                        if not seen[choice.id] then slots[#slots+1] = choice.id end
                    end
                    return slots
                end
            end
            local slots, used = {}, {}
            for i, id in ipairs(active) do slots[i], used[id] = id, true end
            for _, choice in ipairs(SORT_CHOICES) do
                if not used[choice.id] then slots[#slots+1] = choice.id end
            end
            return slots
        end

        local function Change(id, destination)
            if not Tracker.CanChangeStrategies() then return end
            local active = Tracker.AvailableStrategies(Tracker.RouteOptions())
            if table.concat(active, ",") ~= picker.orderKey then
                picker:Refresh()
                return
            end
            local slots = picker.order
            if destination then
                table.remove(slots, picker.rows[id].position)
                table.insert(slots, destination, id)
            end
            local order = {}
            for _, key in ipairs(slots) do
                local enabled = picker.rows[key].rank ~= nil
                if not destination and key == id then enabled = not enabled end
                if enabled then order[#order+1] = key end
            end
            if #order == 0 then return end
            if Tracker.CanChangeRoute() then options.strategyOrder = slots end
            if table.concat(order, ",") ~= picker.orderKey then Tracker.ApplyStrategies(picker.actions, order) end
            picker:Refresh()
        end

        local line = picker:CreateTexture(nil, "OVERLAY")
        picker.dropLine = line
        line:SetSize(274, 2)
        line:SetColorTexture(1, .82, 0, 1)
        line:Hide()
        local function DropTarget(self)
            line:Hide()
            for rank, id in ipairs(picker.order) do
                local target = picker.rows[id]
                if target ~= self and target:IsMouseOver(2, -2, 0, 0) then
                    local after = rank > self.position
                    line:ClearAllPoints()
                    line:SetPoint("CENTER", target, after and "BOTTOM" or "TOP", 0, after and -2 or 2)
                    line:Show()
                    return rank
                end
            end
        end
        local function CancelDrag()
            local row = picker.dragging
            if not row then return end
            picker.dragging = nil
            row:SetScript("OnUpdate", nil)
            row:SetAlpha(1)
            line:Hide()
        end
        picker:SetScript("OnHide", CancelDrag)
        local function StartDrag(self)
            self.dragged = true
            if not Tracker.CanChangeStrategies() then return end
            HideTooltip(self)
            picker.dragging = self
            self:SetAlpha(.5)
            self:SetScript("OnUpdate", DropTarget)
        end
        local function FinishDrag(self)
            if picker.dragging ~= self then return end
            local destination = DropTarget(self)
            CancelDrag()
            if destination then Change(picker.order[self.position], destination) end
        end
        picker.rows = {}
        for _, choice in ipairs(SORT_CHOICES) do
            local id = choice.id
            local row = HeaderButton(picker, "", 274, function(self)
                if not self.dragged then Change(id) end
            end)
            picker.rows[id] = row
            row:RegisterForDrag("LeftButton")
            row:SetScript("OnMouseDown", function(self) self.dragged = nil end)
            row:SetScript("OnDragStart", StartDrag)
            row:SetScript("OnDragStop", FinishDrag)
            row.mark = NewText(row, "GameFontNormal")
            row.mark:SetPoint("LEFT", 6, 0)
            row.label = NewText(row, "GameFontHighlight")
            row.label:SetPoint("LEFT", 32, 0)
            row.label:SetText(choice.label)
            row.check = row:CreateTexture(nil, "ARTWORK")
            row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            row.check:SetSize(21, 21)
            row.check:SetPoint("RIGHT", -4, 0)
            row.active = row:CreateTexture(nil, "BACKGROUND")
            row.active:SetAllPoints()
            row.active:SetColorTexture(.42, .31, .07, .56)
            SetControlHint(row, choice.description)
        end
        function picker:Refresh()
            local editable = Tracker.CanChangeStrategies()
            local order, legacy = Tracker.AvailableStrategies(Tracker.RouteOptions())
            local key = table.concat(order, ",")
            if not editable or self.orderKey ~= key then CancelDrag() end
            self.order, self.orderKey = Slots(order, Tracker.CanChangeRoute()), key
            self.hint:SetText(editable and "Click to toggle. Drag to set priority."
                or legacy and "Leader also uses retired strategies." or "Party leader’s priorities")
            local ranks = {}
            for rank, id in ipairs(order) do ranks[id] = rank end
            for position, id in ipairs(self.order) do
                local row, rank = self.rows[id], ranks[id]
                row.position, row.rank = position, rank
                row:SetPoint("TOPLEFT", 11, -54 - (position - 1) * 26)
                row.mark:SetText(rank and (rank .. ".") or "")
                row.active:SetShown(rank ~= nil)
                row.check:SetShown(rank ~= nil)
                row.label:SetAlpha(rank and 1 or .72)
                row:SetEnabled(editable)
            end
        end
    end
    picker.actions = actions
    picker:Refresh()
    picker:Show()
end

local function DescribeSort(menu, actions)
    local function Describe(item, title, description)
        if item.SetTooltip then
            item:SetTooltip(function(tooltip)
                tooltip:SetText(title)
                tooltip:AddLine(description, 1, 1, 1, true)
            end)
        end
    end
    local function IsSelected(choice)
        local routing = Tracker.RouteOptions()
        return not RouteRows.Custom() and not routing.sortThen and routing.partyQuestSort == choice
    end
    local function Select(choice) Tracker.ApplyStrategies(actions, {choice}) end
    -- The tracker editor can be hidden behind Settings or disabled entirely.
    -- Allow editing the same ordered list directly in the open menu.
    local order = Tracker.AvailableStrategies(Tracker.RouteOptions())
    local labels = {}
    for _, choice in ipairs(SORT_CHOICES) do labels[choice.id] = choice.label end
    menu:CreateTitle("Priorities · Each breaks ties above it")
    for index, id in ipairs(order) do
        local priority = Tracker.RouteControl(menu:CreateButton(index .. ". " .. labels[id]), Tracker.CanChangeStrategies)
        local function Move(offset)
            local updated = {unpack(order)}
            table.remove(updated, index)
            if offset then table.insert(updated, index + offset, id) end
            Tracker.ApplyStrategies(actions, updated)
        end
        if index > 1 then priority:CreateButton("Move up", function() Move(-1) end) end
        if index < #order then priority:CreateButton("Move down", function() Move(1) end) end
        if #order > 1 then priority:CreateButton("Remove priority", function() Move() end)
        else priority:CreateTitle("Choose another strategy below") end
    end
    if #order < #SORT_CHOICES then
        local add = Tracker.RouteControl(menu:CreateButton("Add priority"), Tracker.CanChangeStrategies)
        for _, choice in ipairs(SORT_CHOICES) do
            if not QuestLoomRouter.UsesSort(Tracker.RouteOptions(), choice.id) then
                add:CreateButton(choice.label, function()
                    local updated = {unpack(order)}
                    updated[#updated + 1] = choice.id
                    Tracker.ApplyStrategies(actions, updated)
                end)
            end
        end
    end
    menu:CreateTitle("Use one strategy")
    if RouteRows.Custom() then menu:CreateTitle("Custom route · choose a sort to reset") end
    for _, choice in ipairs(SORT_CHOICES) do
        local item = Tracker.RouteControl(menu:CreateRadio(choice.label, IsSelected, Select, choice.id), Tracker.CanChangeStrategies)
        Describe(item, choice.label, choice.description)
    end
    menu:CreateDivider()
    local completionist = Tracker.RouteControl(menu:CreateCheckbox("Completionist",
        function() return Tracker.RouteOptions().completionist == true end, function()
            if not Tracker.CanChangeRoute() then return end
            options.completionist = not options.completionist
            actions.sortChanged()
            RefreshList()
        end))
    completionist:SetSelectionIgnored()
    Describe(completionist, "Completionist",
        "Favors ready turn-ins, then quests with progress. Keeps your sort and may move nearby work up to save a trip.")
    PartyFilterMenu(menu)
end

local function DescribeAreas(menu, actions)
    local function Selected(key) return (Tracker.RouteOptions().areas or selectedLocations)[key] == true end
    local function Toggle(key)
        if not Tracker.CanChangeRoute() then return end
        selectedLocations[key] = not selectedLocations[key] or nil
        local first = next(selectedLocations)
        if first and first == panel.currentArea and not next(selectedLocations, first) then
            local wasAll = options.trackerAllAreas
            selectedLocations, options.trackerAllAreas = {}, false
            if wasAll then actions.sortChanged() end
        end
        RefreshList()
    end
    local function Current()
        return not Tracker.RouteOptions().areas and not options.trackerAllAreas and not next(selectedLocations)
    end
    local function All()
        local shared = Tracker.RouteOptions().areas
        if shared then return not next(shared) end
        return options.trackerAllAreas and not next(selectedLocations)
    end
    menu:CreateCheckbox("Current Region", Current, function()
        if not Tracker.CanChangeRoute() then return end
        selectedLocations, options.trackerAllAreas = {}, false
        actions.sortChanged()
        RefreshList()
    end)
    menu:CreateCheckbox("All areas", All, function()
        if not Tracker.CanChangeRoute() then return end
        selectedLocations, options.trackerAllAreas = {}, true
        actions.sortChanged()
        RefreshList()
    end)
    local regions, dungeons, other = {}, {}, nil
    for _, group in ipairs(panel.areaGroups or {}) do
        if group.key == OTHER_LOCATION then other = group
        else
            local choices = type(group.key) == "number" and regions or dungeons
            choices[#choices + 1] = group
        end
    end
    local function AddChoices(title, choices)
        if #choices == 0 then return end
        table.sort(choices, function(a, b)
            if a.name == b.name then return a.key < b.key end
            return a.name < b.name
        end)
        menu:CreateDivider()
        menu:CreateTitle(title)
        for _, group in ipairs(choices) do menu:CreateCheckbox(group.name, Selected, Toggle, group.key) end
    end
    AddChoices("Regions", regions)
    AddChoices("Dungeons", dungeons)
    if other then
        menu:CreateDivider()
        menu:CreateCheckbox(other.name, Selected, Toggle, other.key)
    end
end

local function ChooseNearby(actions, range)
    if not Tracker.CanChangeRoute() then return end
    options.partyNearbyOnly = range ~= nil or not NearbyChecked()
    if range then options.partyNearbyRange = range end
    if Tracker.Previewing() then
        local wasAll = options.trackerAllAreas
        selectedLocations, options.trackerAllAreas = {}, false
        if wasAll then actions.sortChanged() end
    end
    if GetDungeonFocus() then
        SetDungeonFocus(nil, actions)
    elseif bankOnly then
        ToggleBankView(panel.bankButton)
    else
        RefreshList()
    end
end

local function PickColor(picker, previousR, previousG, previousB, Change)
    if not picker then return end
    local function Preview() Change(picker:GetColorRGB()) end
    local function Cancel()
        Change(previousR, previousG, previousB)
    end
    if picker.SetupColorPickerAndShow then
        picker:SetupColorPickerAndShow({ r = previousR, g = previousG, b = previousB,
            hasOpacity = false, swatchFunc = Preview, cancelFunc = Cancel })
    elseif picker.SetColorRGB and picker.GetColorRGB then
        picker:Hide()
        picker.func, picker.opacityFunc, picker.cancelFunc = nil, nil, nil
        picker.hasOpacity = false
        picker.previousValues = { previousR, previousG, previousB }
        picker:SetColorRGB(previousR, previousG, previousB)
        picker.func, picker.cancelFunc = Preview, Cancel
        picker:Show()
    end
end

local function ChooseThemeColor(role)
    local previousR, previousG, previousB = ThemeRGB(role)
    local store = role == "background" and options.trackerBackground or options.trackerPalette
    local function Change(r, g, b)
        local current = role == "background" and options.trackerBackground or options.trackerPalette
        if store ~= current then return end
        r, g, b = BackgroundValue(r, 1, previousR), BackgroundValue(g, 1, previousG), BackgroundValue(b, 1, previousB)
        if role == "background" then
            store.r, store.g, store.b = r, g, b
        else
            store[role] = { r, g, b }
        end
        ApplyAppearance(role ~= "background")
    end
    PickColor(ColorPickerFrame, previousR, previousG, previousB, Change)
end

function Tracker.CreateQuestLocationEditor(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:Hide()
    frame:SetSize(420, 232)
    local function Label(text, x, y, template)
        local label = NewText(frame, template or "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, -y)
        label:SetText(text)
        return label
    end
    Label("Quest map icons", 14, 8, "GameFontNormal")
    local function UpdateStyle()
        frame.monster:SetText(options.monsterIcon == "sword" and "Sword" or "Creature portrait")
    end
    local function SelectStyle(style)
        options.monsterIcon = style
        addon.MonsterIcons.SetStyle(style)
        UpdateStyle()
    end
    Label("Monsters", 151, 9)
    frame.monster = Button(frame, "", 146, function(owner)
        addon.CreateContextMenu(owner, function(_, menu)
            local function Selected(style) return options.monsterIcon == style end
            menu:CreateRadio("Creature portrait", Selected, SelectStyle, "portrait")
            menu:CreateRadio("Sword", Selected, SelectStyle, "sword")
        end)
    end)
    frame.monster:SetPoint("TOPLEFT", 214, -4)
    AddMenuArrow(frame.monster)
    SetControlHint(frame.monster, "Choose spawn group icons. Single map targets use animated models.")
    frame.ResetMonster = function() SelectStyle("portrait") end
    UpdateStyle()
    local preview = frame:CreateTexture(nil, "ARTWORK")
    preview:SetPoint("TOPRIGHT", -14, -1)
    addon.MinimapOverlay.StyleQuestIcon(preview, "loot")
    local function Slider(title, key, suffix, offset, minimum, maximum)
        Label(title, 14, offset)
        local value = Label("", 370, offset)
        local slider = addon.WindowLayout.CreateSlider(frame, offset + 15)
        slider:SetMinMaxValues(minimum, maximum)
        local function Apply(_, n)
            options[key] = math.floor(n + .5)
            value:SetText(options[key] .. suffix)
            preview:SetSize(options.questIconSize, options.questIconSize)
            preview:SetAlpha(options.questIconOpacity / 100)
        end
        slider:SetScript("OnValueChanged", Apply)
        Apply(slider, options[key])
        return slider
    end
    frame.size = Slider("Icon size", "questIconSize", " px", 39, 8, 32)
    frame.opacity = Slider("Icon opacity", "questIconOpacity", "%", 81, 0, 100)
    Label("Tracker map, world map, minimap and Hearthstone bind advice.", 14, 122)
    local areaLabel = Label("", 14, 155, "GameFontNormal")
    frame.areaColors = {}
    local function SelectAreaColor(name)
        options.questAreaColor = name
        areaLabel:SetText("Quest area · " .. name)
        for color, button in pairs(frame.areaColors) do
            button.selected:SetShown(color == name)
        end
    end
    for index, name in ipairs(addon.QuestAreaColors) do
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(24, 24)
        button:SetPoint("TOPRIGHT", -14 - (#addon.QuestAreaColors - index) * 27, -150)
        button.selected = button:CreateTexture(nil, "BACKGROUND")
        button.selected:SetAllPoints()
        button.selected:SetColorTexture(1, .82, .18, 1)
        local swatch = button:CreateTexture(nil, "ARTWORK")
        swatch:SetPoint("TOPLEFT", 3, -3)
        swatch:SetPoint("BOTTOMRIGHT", -3, 3)
        if name == "Blue" then swatch:SetColorTexture(.16, .34, 1, 1)
        else swatch:SetTexture(addon.QuestAreaTextures[name]) end
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        SetControlHint(button, name .. " · Quest area on the tracker and world maps")
        button:SetScript("OnClick", function() SelectAreaColor(name) end)
        frame.areaColors[name] = button
    end
    frame.areaOpacity = Slider("Quest area opacity", "questAreaOpacity", "%", 183, 0, 100)
    frame.ResetArea = function()
        SelectAreaColor("Blue")
        frame.areaOpacity:SetValue(50)
    end
    frame:SetScript("OnShow", function()
        UpdateStyle()
        SelectAreaColor(options.questAreaColor)
        frame.areaOpacity:SetValue(options.questAreaOpacity)
        frame.size:SetValue(options.questIconSize)
        frame.opacity:SetValue(options.questIconOpacity)
    end)
    return frame
end

function Tracker.CreateSliderEditor(parent, title, maximum, step, getValue, setValue, formatValue, help)
    local frame = CreateFrame("Frame", nil, parent)
    frame:Hide()
    frame:SetSize(440, 68)
    local label = NewText(frame, "GameFontNormal")
    label:SetPoint("TOPLEFT", 14, -6)
    label:SetText(title)
    local value = NewText(frame, "GameFontHighlightSmall")
    value:SetPoint("TOPRIGHT", -14, -7)
    local slider = addon.WindowLayout.CreateSlider(frame, 26)
    frame.slider = slider
    slider:SetMinMaxValues(0, maximum)
    slider:SetValueStep(step)
    local function Update(_, amount)
        setValue(amount)
        value:SetText(formatValue(getValue()))
    end
    slider:SetScript("OnValueChanged", Update)
    local hint = NewText(frame, "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -48)
    hint:SetText(help)
    frame:SetScript("OnShow", function()
        slider:SetValue(getValue())
        value:SetText(formatValue(getValue()))
    end)
    return frame
end

function Tracker.CreateRangeEditor(parent, title, key, setRange, help)
    return Tracker.CreateSliderEditor(parent, title, 500, 5, function() return options[key] end,
        setRange, function(yards) return yards == 0 and "Off" or YardLabel(yards) end, help)
end

function Tracker.CreateGatheringEditor(parent)
    local gathering = addon.Gathering
    local frame = CreateFrame("Frame", nil, parent)
    frame:Hide()
    frame:SetPoint("TOPLEFT")
    frame:SetWidth(440)
    local function Label(x, y, template)
        local label = NewText(frame, template or "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, -y)
        return label
    end

    local enabled = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    enabled:SetPoint("TOPLEFT", 8, 0)
    enabled:SetHitRectInsets(0, -180, 0, 0)
    enabled:SetScript("OnClick", function(self) options.gatheringPins = self:GetChecked() == true end)
    Label(42, 9, "GameFontNormal"):SetText("Show gathering areas")
    frame.enabled = enabled

    Label(14, 40, "GameFontNormal"):SetText("Estimated skill-up chance")
    local threshold = Label(310, 41)
    frame.slider = addon.WindowLayout.CreateSlider(frame, 60)
    local function SetChance(_, value)
        gathering.SetThreshold(value)
        local percent = options.gatheringThreshold
        threshold:SetText(percent == 100 and "Minimums only" or "Above " .. percent .. "%")
    end
    frame.slider:SetScript("OnValueChanged", SetChance)
    Label(14, 82):SetText("0% · Any skill gain")
    Label(348, 82):SetText("100% · Stock only")

    Label(14, 111, "GameFontNormal"):SetText("Default minimum")
    local minimumValue = Label(310, 112)
    frame.minimumSlider = addon.WindowLayout.CreateSlider(frame, 131)
    Label(14, 153):SetText("Sets every resource across learned professions. 0 clears all.")
    Label(14, 170):SetText("Below a minimum, harvestable nodes show at any skill-up chance.")
    local minimumHint = Label(14, 187)
    local source = Label(14, 204)
    source:SetTextColor(.70, .80, .78)
    local restore = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    restore:SetPoint("TOPLEFT", 8, -224)
    restore:SetHitRectInsets(0, -365, 0, 0)
    restore:SetScript("OnClick", function(self) addon.FishingWeapons.SetEnabled(self:GetChecked() == true) end)
    SetControlHint(restore, "Each cast resets the distance. Changing weapons yourself cancels the swap.")
    Label(42, 233, "GameFontNormal"):SetText("Restore weapons after fishing (over 50 yd away)")
    frame.restore = restore
    local tableTop = 307
    local headers = {}
    for _, column in ipairs({{14, "Resource"}, {206, "Owned"}, {274, "Minimum"}, {363, "Need"}}) do
        local header = Label(column[1], tableTop, "GameFontNormal")
        header:SetText(column[2])
        headers[#headers + 1] = header
    end
    local rankHeader = Label(154, tableTop, "GameFontNormal")
    rankHeader:SetText("Rank")
    local message = Label(14, tableTop)
    message:SetText("Learn Herbalism, Mining or Fishing to set resource minimums.")

    local function RefreshCount(row)
        local bags, bank = gathering.Counts(row.id)
        local total = bags + bank
        -- Preview the typed minimum while keeping Escape reversible.
        local target = tonumber(row.field:GetText()) or 0
        row.owned:SetText(tostring(total))
        row.need:SetText(target == 0 and "—" or total >= target and "|cff75dd90Met|r" or
            "|cffffcc55" .. (target - total) .. "|r")
    end
    local function AddRow(item, index)
        local y = tableTop + 26 + 28 * (index - 1)
        local row = { id = item.id, label = Label(14, y), owned = Label(206, y), need = Label(363, y) }
        row.label:SetText(item.name)
        if item.required then
            row.required = item.required
            row.rank = Label(154, y)
            row.rank:SetText(tostring(item.required))
        end
        local field = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        row.field = field
        field:SetPoint("TOPLEFT", 281, -y + 6)
        field:SetSize(60, 23)
        field:SetAutoFocus(false)
        field:SetNumeric(true)
        field:SetMaxLetters(6)
        function row.Restore() field:SetText(tostring(options.gatheringMinimums[item.id] or 0)) end
        local function Save()
            gathering.SetMinimum(item.id, tonumber(field:GetText()))
            row.Restore()
            RefreshCount(row)
        end
        field:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        field:HookScript("OnTextChanged", function() RefreshCount(row) end)
        field:SetScript("OnEditFocusLost", Save)
        field:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        field:SetScript("OnEscapePressed", function(self) row.Restore() self:ClearFocus() end)
        field:SetScript("OnHide", function(self) if self:HasFocus() then self:ClearFocus() end end)
        return row
    end

    frame.rows, frame.tabs = {}, {}
    local function RefreshCounts()
        source:SetText(gathering.HasBankScan() and "Owned includes bags and the last personal bank scan." or
            "Counting bags only. Open your personal bank to include its contents.")
        for _, row in ipairs(frame.rows[frame.selected] or {}) do RefreshCount(row) end
    end
    local function Select(kind)
        if not gathering.Rank(kind) then kind = nil end
        local column = 0
        for _, key in ipairs(gathering.Types) do
            local tab, rank = frame.tabs[key], gathering.Rank(key)
            tab:SetShown(rank ~= nil)
            if rank then
                kind = kind or key
                tab:SetPoint("TOPLEFT", 14 + column * 139, 37 - tableTop)
                tab:SetText(gathering.Styles[key].name .. " · " .. rank)
                tab:SetEnabled(key ~= kind)
                column = column + 1
            end
        end
        frame.selected = kind
        -- Keep the complete catalog editable. Skill and water requirements
        -- restrict minimap highlights, never the list of saved targets.
        if kind and not frame.rows[kind] then
            local rows = {}
            for index, item in ipairs(gathering.Items[kind]) do rows[index] = AddRow(item, index) end
            frame.rows[kind] = rows
        end
        for key, rows in pairs(frame.rows) do
            for _, row in ipairs(rows) do
                local show = key == kind
                if row.rank then
                    row.rank:SetShown(show)
                    if show then
                        if gathering.CanHarvest(key, row.required) then
                            row.rank:SetTextColor(.70, .80, .78)
                        else
                            row.rank:SetTextColor(1, .53, .28)
                        end
                    end
                end
                row.label:SetShown(show)
                row.owned:SetShown(show)
                row.need:SetShown(show)
                row.field:SetShown(show)
                if show and not row.field:HasFocus() then row.Restore() end
            end
        end
        for _, header in ipairs(headers) do header:SetShown(kind ~= nil) end
        minimumHint:SetText(kind == "fish" and "Open water uses your recorded catches. Set 0 to clear a minimum." or
            "Edit any row to override the default. Set 0 to clear a minimum.")
        rankHeader:SetShown(kind == "herb" or kind == "ore")
        message:SetShown(kind == nil)
        frame.minimumSlider:EnableMouse(kind ~= nil)
        frame:SetHeight(tableTop + 29 + 28 * (kind and #frame.rows[kind] or 0))
        parent:SetHeight((frame.settingsOffset or 0) + frame:GetHeight())
        RefreshCounts()
    end
    for _, kind in ipairs(gathering.Types) do
        frame.tabs[kind] = Button(frame, "", 134, function() Select(kind) end)
    end
    local function ShowMinimum()
        minimumValue:SetText(options.gatheringDefaultMinimum .. " each")
    end
    frame.minimumSlider:SetScript("OnValueChanged", function(_, value)
        if not gathering.SetDefaultMinimum(value) then return end
        ShowMinimum()
        -- Restoring the visible fields also updates Need via OnTextChanged.
        for _, row in ipairs(frame.rows[frame.selected] or {}) do row.Restore() end
    end)
    frame:SetScript("OnShow", function()
        enabled:SetChecked(options.gatheringPins)
        restore:SetChecked(options.restoreFishingWeapons == true)
        frame.minimumSlider:SetValue(options.gatheringDefaultMinimum)
        ShowMinimum()
        frame.slider:SetValue(options.gatheringThreshold)
        SetChance(nil, options.gatheringThreshold)
        Select(frame.selected)
    end)
    addon.CharacterStorage.Listen(function(kind)
        if not frame:IsShown() then return end
        if kind == "inventory" then RefreshCounts()
        elseif kind == "professions" then Select(frame.selected) end
    end)
    return frame
end

function TrackerText.CreateControls(frame)
    local selected = TrackerText.roles[4]
    local function Label(text, x, y)
        local label = NewText(frame, "GameFontNormal")
        label:SetPoint("TOPLEFT", x, -y)
        label:SetText(text)
    end
    local function Dropdown(x, y, width, choices, current, selectChoice)
        local button = Button(frame, "", width, function(owner)
            addon.CreateContextMenu(owner, function(_, menu)
                for _, choice in ipairs(choices) do
                    menu:CreateRadio(choice[2], function(value) return current() == value end,
                        function(value)
                            selectChoice(value)
                            frame.UpdateLayoutControls()
                        end, choice[1])
                end
            end)
        end)
        button:SetPoint("TOPLEFT", x, -y)
        AddMenuArrow(button)
        return button
    end
    Label("Header position", 14, 176)
    frame.positionButton = Dropdown(224, 171, 182, { { "top", "Top" }, { "bottom", "Bottom (footer)" } },
        function() return options.trackerFooter and "bottom" or "top" end,
        function(value) Tracker.PlaceBar(value == "bottom") end)

    Label("Padding between quests", 14, 201)
    frame.paddingValue = NewText(frame, "GameFontHighlightSmall")
    frame.paddingValue:SetPoint("TOPRIGHT", -14, -202)
    frame.paddingSlider = addon.WindowLayout.CreateSlider(frame, 219)
    frame.paddingSlider:SetMinMaxValues(0, 24)
    frame.paddingSlider:SetStepsPerPage(2)
    frame.paddingSlider:SetScript("OnValueChanged", function(_, value)
        local gap = math.floor(value + .5)
        if gap == options.trackerQuestPadding then return end
        options.trackerQuestPadding = gap
        frame.paddingValue:SetText(gap .. " px")
        QueueRefresh()
    end)

    Label("Tracker element", 14, 246)
    Label("Font", 224, 246)
    frame.elementButton = Dropdown(14, 263, 196, TrackerText.roles, function() return selected[1] end,
        function(key)
            for _, role in ipairs(TrackerText.roles) do
                if role[1] == key then selected = role break end
            end
        end)
    local faces = {}
    for _, face in ipairs(TrackerText.faces) do faces[#faces + 1] = { face[1], face[1] } end
    frame.fontButton = Dropdown(224, 263, 182, faces, function() return options.trackerFonts[selected[1]].face end,
        function(name)
            options.trackerFonts[selected[1]].face = name
            TrackerText.Refresh(selected[1])
        end)
    Label("Element size · relative to all windows", 14, 291)
    frame.elementSizeValue = NewText(frame, "GameFontHighlightSmall")
    frame.elementSizeValue:SetPoint("TOPRIGHT", -14, -292)
    local slider = addon.WindowLayout.CreateSlider(frame, 309)
    frame.elementSizeSlider = slider
    slider:SetMinMaxValues(TrackerText.min, TrackerText.max)
    slider:SetValueStep(TrackerText.step)
    slider:SetStepsPerPage(2)
    slider:SetScript("OnValueChanged", function(_, value)
        local style = options.trackerFonts[selected[1]]
        local size = TrackerText.Normalize(value)
        if style.size == size then return end
        style.size = size
        frame.elementSizeValue:SetText(size .. "%")
        TrackerText.Refresh(selected[1])
    end)
    function frame.UpdateLayoutControls()
        frame.levelLine:SetChecked(options.trackerLevelLine)
        frame.positionButton:SetText(options.trackerFooter and "Bottom (footer)" or "Top")
        frame.paddingValue:SetText(options.trackerQuestPadding .. " px")
        frame.paddingSlider:SetValue(options.trackerQuestPadding)
        local style = options.trackerFonts[selected[1]]
        frame.elementButton:SetText(selected[2])
        frame.fontButton:SetText(style.face)
        frame.elementSizeValue:SetText(style.size .. "%")
        slider:SetValue(style.size)
    end
end

function Tracker.CreateTrailEditor(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(420, 185)
    local function Label(owner, text, x, y, font)
        local label = NewText(owner, font or "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", x, -y)
        label:SetText(text)
        return label
    end
    Label(frame, "Waypoint trail", 14, 6, "GameFontNormal")
    local color = CreateFrame("Button", nil, frame)
    color:SetPoint("TOPRIGHT", -14, -2)
    color:SetSize(108, 22)
    Label(color, "Dot color", 0, 5)
    local swatch = color:CreateTexture(nil, "ARTWORK")
    swatch:SetSize(30, 18)
    swatch:SetPoint("RIGHT")
    local function SetColor(r, g, b)
        options.trailColor = {r, g, b}
        swatch:SetColorTexture(r, g, b, 1)
    end
    color:SetScript("OnClick", function()
        local rgb = options.trailColor
        PickColor(ColorPickerFrame, rgb[1], rgb[2], rgb[3], SetColor)
    end)
    SetControlHint(color, "Change route dots on all three maps. Gathering and party colors stay distinct.")
    frame.color = color

    local function Slider(title, key, y, minimum, maximum)
        Label(frame, title, 14, y)
        local value = Label(frame, "", 370, y)
        local slider = addon.WindowLayout.CreateSlider(frame, y + 15)
        slider:SetMinMaxValues(minimum, maximum)
        slider:SetScript("OnValueChanged", function(_, n)
            options[key] = math.floor(n + .5)
            value:SetText(options[key] .. "%")
        end)
        slider:SetValue(options[key])
        value:SetText(options[key] .. "%")
        return slider
    end
    frame.size = Slider("Dot size", "trailSize", 32, 50, 250)
    frame.spacing = Slider("Dot spacing", "trailSpacing", 74, 50, 250)
    frame.opacity = Slider("Trail opacity", "trailOpacity", 116, 0, 100)
    local pulse = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    pulse:SetSize(21, 21)
    pulse:SetPoint("TOPLEFT", 12, -156)
    local label = Label(pulse, "Pulse trail dots", 24, 5)
    pulse:SetHitRectInsets(0, -label:GetStringWidth()-5, 0, 0)
    pulse:SetScript("OnClick", function() options.trailPulse = pulse:GetChecked() == true end)
    frame.pulse = pulse
    frame.Reset = function()
        SetColor(unpack(addon.Gathering.QuestColor))
        frame.size:SetValue(100)
        frame.spacing:SetValue(100)
        frame.opacity:SetValue(100)
        options.trailPulse = true
        pulse:SetChecked(true)
    end
    local reset = Button(frame, "Reset trail", 100, frame.Reset)
    reset:SetPoint("TOPRIGHT", -14, -155)
    local rgb = options.trailColor
    swatch:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
    pulse:SetChecked(options.trailPulse)
    return frame
end

function Tracker.CreateAppearanceEditor(parent)
    if appearancePanel then return appearancePanel end
    local frame = CreateFrame("Frame", nil, parent)
    frame:Hide()
    frame:SetSize(420, 696)
    frame:SetPoint("TOPLEFT")
    appearancePanel = frame

    local title = NewText(frame, "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -4)
    title:SetText("QuestLoom appearance")
    local preview = NewText(frame, "GameFontHighlightSmall")
    preview:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    preview:SetText("Changes preview immediately and apply to all your characters.")

    local themeLabel = NewText(frame, "GameFontNormal")
    themeLabel:SetPoint("TOPLEFT", 14, -44)
    themeLabel:SetText("Theme")
    frame.themeButton = Button(frame, "", 182, function(owner)
        addon.CreateContextMenu(owner, function(_, menu)
            menu:CreateTitle("Tracker themes")
            for _, theme in ipairs(THEMES) do
                menu:CreateRadio(theme.name, function(value) return CurrentTheme() == value end, SelectTheme, theme)
            end
            local saved = SavedThemes()
            if #saved > 0 then
                menu:CreateTitle("Saved themes")
                for _, theme in ipairs(saved) do
                    menu:CreateRadio(theme.name, function(value) return CurrentTheme() == value end, SelectTheme, theme)
                end
                local remove = menu:CreateButton("Remove saved theme")
                for _, theme in ipairs(saved) do
                    remove:CreateButton(theme.name, function()
                        options.trackerSavedThemes[theme.key] = nil
                        if options.trackerSavedTheme == theme.key then options.trackerSavedTheme = nil end
                        frame.themeMessage:SetText("Saved theme removed. Current colors were kept.")
                        ApplyAppearance()
                    end)
                end
            end
            if options.trackerCustomTheme and CurrentTheme() then
                menu:CreateButton("Restore custom theme", function() SelectTheme(options.trackerCustomTheme) end)
            end
        end)
    end)
    frame.themeButton:SetPoint("TOPRIGHT", -14, -39)
    AddMenuArrow(frame.themeButton)

    local opacityLabel = NewText(frame, "GameFontNormal")
    opacityLabel:SetPoint("TOPLEFT", 14, -77)
    opacityLabel:SetText("Background opacity")
    frame.opacityValue = NewText(frame, "GameFontHighlightSmall")
    frame.opacityValue:SetPoint("TOPRIGHT", -14, -78)
    frame.opacityValue:SetJustifyH("RIGHT")
    local slider = addon.WindowLayout.CreateSlider(frame, 95)
    slider:SetScript("OnValueChanged", function(_, value)
        local opacity = math.floor(BackgroundValue(value, 100, DEFAULT_BACKGROUND.opacity) + 0.5)
        if options.trackerBackground.opacity == opacity then return end
        options.trackerBackground.opacity = opacity
        ApplyAppearance()
    end)
    frame.slider = slider

    local sizeLabel = NewText(frame, "GameFontNormal")
    sizeLabel:SetPoint("TOPLEFT", 14, -125)
    sizeLabel:SetText("Text size · All QuestLoom windows")
    frame.textSizeValue = NewText(frame, "GameFontHighlightSmall")
    frame.textSizeValue:SetPoint("TOPRIGHT", -14, -126)
    local sizeSlider = addon.WindowLayout.CreateSlider(frame, 143)
    frame.textSizeSlider = sizeSlider
    sizeSlider:SetMinMaxValues(TrackerText.min, TrackerText.max)
    sizeSlider:SetValueStep(TrackerText.step)
    sizeSlider:SetStepsPerPage(2)
    sizeSlider:SetScript("OnValueChanged", function(_, value)
        local size = TrackerText.Normalize(value)
        if options.trackerTextSize == size then return end
        options.trackerTextSize = size
        addon.WindowLayout.SetTextSize(size)
        Tracker.LayoutHeader()
        ApplyAppearance()
        QueueRefresh()
    end)

    TrackerText.CreateControls(frame)

    local colors = CreateFrame("Frame", nil, frame)
    colors:SetPoint("TOPLEFT", 0, -352)
    colors:SetSize(420, 276)
    local function ExpandColors(open)
        colors:SetShown(open)
        frame.colorsButton:SetText(open and "Hide colors and saved themes" or "Edit colors and save a theme")
        frame.fade:SetPoint("TOPLEFT", 12, open and -630 or -364)
        frame:SetHeight(open and 696 or 430)
        parent:SetHeight(frame:GetHeight())
        if not open then frame.themeName:ClearFocus() end
    end
    frame.colorsButton = Button(frame, "", 240, function() ExpandColors(not colors:IsShown()) end)
    frame.colorsButton:SetPoint("TOPLEFT", 10, -328)
    frame.colorRows = {}
    for index, entry in ipairs(COLOR_ROLES) do
        local role = entry[1]
        local row = CreateFrame("Button", nil, colors)
        row:SetPoint("TOPLEFT", 12, -23 * (index - 1))
        row:SetPoint("TOPRIGHT", -12, -23 * (index - 1))
        row:SetHeight(22)
        row:SetScript("OnClick", function() ChooseThemeColor(role) end)
        local label = NewText(row, "GameFontHighlightSmall")
        label:SetPoint("LEFT", role == "levelLine" and 24 or 3, 0)
        label:SetText(entry[2])
        if role == "levelLine" then
            local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
            check:SetSize(21, 21)
            check:SetPoint("LEFT")
            check:SetHitRectInsets(0, -label:GetStringWidth() - 5, 0, 0)
            SetControlHint(check, "Mark the waypoint where estimated quest and kill XP reach your next level.")
            check:SetScript("OnClick", function(self)
                options.trackerLevelLine = self:GetChecked() == true
                QueueRefresh()
            end)
            frame.levelLine = check
        end
        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(0.49, 0.81, 0.79, 0.14)
        local border = row:CreateTexture(nil, "ARTWORK", nil, -1)
        border:SetSize(30, 18)
        border:SetPoint("RIGHT", -3, 0)
        border:SetColorTexture(0.58, 0.64, 0.64, 1)
        row.swatch = row:CreateTexture(nil, "ARTWORK")
        row.swatch:SetPoint("TOPLEFT", border, "TOPLEFT", 1, -1)
        row.swatch:SetPoint("BOTTOMRIGHT", border, "BOTTOMRIGHT", -1, 1)
        frame.colorRows[role] = row
        if role == "background" then
            SetControlHint(row, "This color shows when background opacity is above 0%.")
        end
    end

    local nameLabel = NewText(colors, "GameFontHighlightSmall")
    nameLabel:SetPoint("TOPLEFT", 14, -216)
    nameLabel:SetText("Save these colors as a local theme")
    frame.themeName = CreateFrame("EditBox", nil, colors, "InputBoxTemplate")
    frame.themeName:SetAutoFocus(false)
    frame.themeName:SetMaxLetters(THEME_NAME_LENGTH)
    frame.themeName:SetSize(275, 22)
    frame.themeName:SetPoint("TOPLEFT", 20, -231)
    frame.themeName:SetScript("OnEnterPressed", function() SaveTheme(frame) end)
    frame.themeName:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    frame.themeName:SetScript("OnTextChanged", function()
        frame.themeMessage:SetText("Themes are shared across your account.")
    end)
    frame.saveTheme = Button(colors, "Save theme", 90, function() SaveTheme(frame) end)
    frame.saveTheme:SetPoint("TOPRIGHT", -14, -231)
    frame.themeMessage = NewText(colors, "GameFontHighlightSmall")
    frame.themeMessage:SetPoint("TOPLEFT", 14, -258)
    frame.themeMessage:SetPoint("TOPRIGHT", -14, -258)
    frame.themeMessage:SetTextColor(0.70, 0.80, 0.78)
    frame.themeMessage:SetText("Themes are shared across your account.")
    frame:SetScript("OnHide", function()
        frame.themeName:ClearFocus()
        ResetIdleFade(panel)
    end)

    local fade = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    fade:SetSize(21, 21)
    fade:SetPoint("TOPLEFT", 12, -630)
    local fadeLabel = NewText(fade, "GameFontHighlightSmall")
    fadeLabel:SetPoint("LEFT", fade, "RIGHT", 3, 0)
    fadeLabel:SetText("Fade tracker when not hovered")
    fade:SetHitRectInsets(0, -fadeLabel:GetStringWidth() - 5, 0, 0)
    SetControlHint(fade, "Dim the whole tracker after 3 seconds outside it. Hover to restore it.")
    local function UpdateFadeSetting()
        options.trackerFadeOnIdle = fade:GetChecked() == true
        ResetIdleFade(panel)
        SyncIdleUpdates()
    end
    fade:SetScript("OnClick", UpdateFadeSetting)
    frame.fade = fade
    ExpandColors(false)

    local reset = Button(frame, "Reset to default", 112, function()
        Tracker.PlaceBar(false)
        options.trackerQuestPadding = 8
        options.trackerLevelLine = true
        TrackerText.Load()
        TrackerText.Refresh()
        sizeSlider:SetValue(100)
        ApplyTheme(THEMES[1])
        fade:SetChecked(true)
        UpdateFadeSetting()
    end)
    reset:SetPoint("BOTTOMLEFT", 14, 10)
    frame:SetScript("OnShow", function()
        ApplyAppearance()
        fade:SetChecked(options.trackerFadeOnIdle == true)
        ResetIdleFade(panel)
    end)
    return frame
end

local function ToggleOption(parent, label, key, changed, shared, hint)
    local item = parent:CreateCheckbox(label, function()
        return (shared and Tracker.RouteOptions() or options)[key] == true
    end, function()
        if shared and not Tracker.CanChangeRoute() then return end
        options[key] = not options[key]
        if changed then changed() end
        if key == "vendorRouting" then Tracker.UpdateBagControl() end
    end)
    if shared then Tracker.RouteControl(item) end
    if hint and item.SetTooltip then
        item:SetTooltip(function(tooltip)
            tooltip:SetText(label)
            tooltip:AddLine(hint, 1, 1, 1, true)
        end)
    end
    return item
end

local function AddCompletionVoice(parent, voice, chat)
    if not voice then return end
    parent:CreateCheckbox("Play Quest Complete sound", voice.SoundEnabled, voice.ToggleSound)
    local sounds = parent:CreateButton("Completion sound · " .. voice.GetSound().label)
    for _, sound in ipairs(voice.Sounds) do
        sounds:CreateRadio(sound.label, function(id) return voice.GetSound().id == id end, voice.SetSound, sound.id)
    end
    if voice.PendingCount() > 0 then chat:CreateButton("Say quest completion", voice.SayNext) end
    local mode = voice.GetMode()
    local modes = chat:CreateButton("Completion chat (/say) · " .. mode:gsub("^%l", string.upper))
    for _, choice in ipairs(voice.Modes) do
        modes:CreateRadio(choice.label, function(value) return voice.GetMode() == value end, voice.SetMode, choice.id)
    end
    if mode ~= "off" then
        modes:CreateButton("Say a sample", voice.SaySample)
    end
end

function Tracker.AddTargetNameplateSetting(minimap)
    local cvars, radial = _G.C_CVar, "nameplateTargetRadialPosition"
    if not (cvars and cvars.GetCVar and cvars.SetCVar) then return end
    local function Mode()
        local ok, value = pcall(cvars.GetCVar, radial)
        -- Leave WoW's broader all-combat nameplate mode alone.
        if ok and (value == "0" or value == "1") then return value end
    end
    if not Mode() then return end
    local control = minimap:CreateCheckbox("Keep target nameplate at screen edge (WoW)",
        function() return Mode() == "1" end, function()
            if InCombatLockdown() then
                print("QuestLoom: Change the target nameplate setting after combat.")
                return
            end
            local current = Mode()
            if not current then return end
            local desired = current == "0" and "1" or "0"
            if not pcall(cvars.SetCVar, radial, desired) or Mode() ~= desired then
                print("QuestLoom: WoW could not change the target nameplate setting.")
            end
        end)
    control.hint = "Moves WoW’s target nameplate to the screen edge when possible. This setting also applies when QuestLoom is off."
end

function Tracker.DetailRangeLabel(meters)
    return meters > 0 and (meters .. " m") or "Manual only"
end

function Tracker.CreateDetailRangeEditor(parent)
    local range = DETAIL_RANGE
    return Tracker.CreateSliderEditor(parent, "Auto-open quests", range.maximum, range.step,
        function() return options.trackerDetailRangeMeters end,
        function(value)
            local meters = math.floor(value / range.step + .5) * range.step
            if meters == options.trackerDetailRangeMeters then return end
            SetDetailRadius(meters)
            QueueRefresh()
        end, Tracker.DetailRangeLabel, "Expand tracker details within this distance. Set to 0 for manual only.")
end

function Tracker.DescribeDifficulty(menu, actions)
    Tracker.DescribeAutoFocus(menu, actions)
    if addon.QuestieLocations and addon.QuestieLocations.DungeonGroups then
        local dungeon = addon.QuestieLocations.DungeonLabel(GetDungeonFocus())
        AddDungeonChoices(menu:CreateButton("Dungeon filter" .. (dungeon and (" · " .. dungeon) or "")), actions, true)
    end

    local function DifficultyLabel(band) return band == "automatic" and "Automatic" or ("Up to " .. band) end
    local function CurrentDifficulty() return Tracker.RouteOptions().questDifficulty or "automatic" end
    local function IsDifficulty(band) return CurrentDifficulty() == band end
    local function SelectDifficulty(band)
        if not Tracker.CanChangeRoute() then return end
        options.questDifficulty = band ~= "automatic" and band or nil
        if actions.difficultyChanged then actions.difficultyChanged() end
        panel.scroll:SetVerticalScroll(0)
        Refresh()
    end
    local difficulty = menu:CreateButton("Quest difficulty · " .. DifficultyLabel(CurrentDifficulty()))
    Tracker.RouteControl(difficulty:CreateRadio("Automatic", IsDifficulty, SelectDifficulty, "automatic"))
    for _, band in ipairs(QuestLoomRouter.DifficultyBands) do
        Tracker.RouteControl(difficulty:CreateRadio(DifficultyLabel(band), IsDifficulty, SelectDifficulty, band))
    end
end

function Tracker.DescribeRoute(routing, actions)
    routing:CreateTitle("Strategy and area")
    local order, legacy = Tracker.AvailableStrategies(Tracker.RouteOptions())
    local label = "Party leader"
    if not legacy then
        for _, choice in ipairs(SORT_CHOICES) do
            if choice.id == order[1] then label = choice.short or choice.label break end
        end
        if #order > 1 then label = label .. " + " .. (#order - 1) end
    end
    DescribeSort(routing:CreateButton("Sort · " .. (RouteRows.Custom() and "Custom" or label)), actions)
    DescribeAreas(Tracker.RouteControl(routing:CreateButton("Area · " .. (panel.areaLabel or "Current Region"))), actions)
    Tracker.RouteControl(routing:CreateCheckbox("Nearby", NearbyChecked, function() ChooseNearby(actions) end))
    local ranges = routing:CreateButton("Nearby range · " .. YardLabel(Tracker.RouteOptions().partyNearbyRange))
    for _, range in ipairs(NEARBY_RANGES) do
        Tracker.RouteControl(ranges:CreateRadio(YardLabel(range),
            function(value) return Tracker.RouteOptions().partyNearbyRange == value end,
            function(value) ChooseNearby(actions, value) end, range))
    end
    routing:CreateDivider()
    routing:CreateTitle("Route planning")
    Tracker.RouteControl(routing:CreateCheckbox("Prioritize green turn-ins",
        function() return not Tracker.RouteOptions().ignoreGreenPriority end,
        function() Tracker.ToggleGreenPriority(actions) end))
    ToggleOption(routing, "Class and companion trainers", "classTrainerRouting", actions.sortChanged)
    ToggleOption(routing, "Bank stops for quest items", "bankRouting", actions.sortChanged)
    ToggleOption(routing, "Include dungeon quests", "includeDungeonQuests", actions.dungeonsChanged, true,
        "Route accepted dungeon quests. Eligible dungeon pickups still appear when this is off.")
    if actions.vendorRoutingChanged then
        ToggleOption(routing, "Vendor stops for bag space", "vendorRouting", actions.vendorRoutingChanged, true,
            "Suggest a seller only when the stop adds at most 10 seconds to an existing route, even with full bags.")
    end
    if actions.hearthstoneBindChanged then
        ToggleOption(routing, "Suggest an inn to bind at", "hearthstoneBindSuggestions", actions.hearthstoneBindChanged, true)
    end
    if actions.showFlights then routing:CreateButton("Show learned flight paths", actions.showFlights) end
    routing:CreateDivider()
    routing:CreateTitle("Map display")
    ToggleOption(routing, "Keep quest area highlights", "keepQuestAreaHighlights", nil, true)
end

function Tracker.DescribeSharing(sharing)
    ToggleOption(sharing, "Announce completions and reply with progress", "partyQuestChat", function()
        addon.PartyQuestChat.SetEnabled(options.partyQuestChat)
    end)
    ToggleOption(sharing, "Auto-queue newly accepted quests", "autoQueuePartyShares")
end

function Tracker.ScopeChoice(page, group, label)
    local storage = addon.CharacterStorage
    if not storage or not storage.Overridden then return end
    local function Personal() return storage.Overridden(group) end
    local item = page:CreateCheckbox("Customize " .. label .. " for this character", Personal,
        function() storage.ToggleOverride(group) end)
    item.hint = "Start with account values. Uncheck to discard the override and use the account settings again."
    page:CreateTitle(label .. " · " .. (Personal() and "Character" or "Account"))
end

function Tracker.ResetChoice(page, label, restore, shared)
    local confirm = page:CreateButton("Reset " .. label .. "…")
    if shared then Tracker.RouteControl(confirm) end
    confirm:CreateButton("Restore defaults for " .. label, function()
        if not shared or Tracker.CanChangeRoute() then restore() end
    end)
end

local function DescribeConfig(menu, actions)
    local general = menu:CreateButton("General")
    local maps = menu:CreateButton("Maps & Waypoints")
    local routes = menu:CreateButton("Route Planning")
    local bags = menu:CreateButton("Bags & Loot")
    local audio = menu:CreateButton("Voices & Sounds")
    local advanced = menu:CreateButton("Advanced")
    local pack = addon.SocialReactions and addon.SocialReactions.VoicePack()
    local locations = addon.QuestieLocations
    local market = addon.AuctionMarket
    local guild = addon.GuildFinder and addon.GuildFinder.GuildSettings and addon.GuildFinder.GuildSettings()
    local plan = addon.PartyPlan
    local nav = _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded and _G.C_AddOns.IsAddOnLoaded("ForeverDB_Nav")
    general:CreateTitle("Current setup")
    general:CreateCheckbox("Use the QuestLoom tracker", Tracker.IsEnabled,
        function() Tracker.SetEnabled(not Tracker.IsEnabled()) end)
    general:CreateTitle("Quest database · " .. (locations and locations.Source or
        (locations and locations.HasProvider and locations.HasProvider() and "QuestieDB" or "Game markers")))
    general:CreateTitle("Navigation · " .. (nav and "ForeverDB Nav loaded" or "Built-in paths"))
    general:CreateTitle("QuestLoom Voices · " .. (pack and "Loaded" or "Unavailable"))
    general:CreateTitle("Auction Network · " .. (market and market.Sharing and market.Sharing() and "Active"
        or options.auctionNetwork and "Unavailable" or "Off"))
    general:CreateTitle("Guild sync · " .. (not guild and "Unavailable" or guild.paused and "Paused" or "Enabled"))
    general:CreateTitle("Party route · " .. (plan and plan.Status and plan.Status() or "Off"))
    general:CreateTitle("Minimap shortcuts · Account")
    Tracker.ResetChoice(general, "shortcuts", function()
        options.showMinimapButton, options.bankOnMinimap = true, true
        options.lootOnMinimap, options.guildInfoOnMinimap = true, true
        Tracker.LayoutHeader()
    end)
    general:CreateCheckbox("Show QuestLoom minimap button",
        function() return options.showMinimapButton ~= false end,
        function() options.showMinimapButton = options.showMinimapButton == false end)
    if addon.GuildFinderView then
        local shortcut = general:CreateCheckbox("Show Guild Info on the minimap",
            function() return options.guildInfoOnMinimap ~= false end,
            function()
                options.guildInfoOnMinimap = options.guildInfoOnMinimap == false
                Tracker.LayoutHeader()
            end)
        shortcut.hint = "Turn this off to put the Guild Info button back in the tracker header."
    end
    local function Launcher(key, label)
        local item = general:CreateCheckbox("Show " .. label .. " on the minimap",
            function() return options[key] ~= false end,
            function()
                options[key] = options[key] == false
                Tracker.LayoutHeader()
            end)
        item.hint = "Turn this off to put the shortcut back in the tracker header."
    end
    if panel.lootButton then Launcher("lootOnMinimap", "loot") end
    Launcher("bankOnMinimap", "bank and bags")
    maps:CreateTitle("Navigation")
    local arrow = ToggleOption(maps, "Show 3D waypoint arrow", "waypointArrow", function()
        if not addon.WaypointArrow and options.waypointArrow then
            print("QuestLoom · Restart WoW to load the new waypoint arrow.")
        end
    end)
    arrow.hint = "Drag the arrow to move it. Green means straight ahead, yellow means turn and red means turn around. It tilts for known changes in height."
    maps:CreateButton("Reset arrow position", function()
        if addon.WaypointArrow then addon.WaypointArrow.Reset(options) end
    end)
    maps:CreateTitle("Map visibility")
    local limit = options.trackerMapStops
    local waypointCount = maps:CreateButton("Visible waypoints · " .. (limit == "all" and "All" or limit) .. " · Character")
    for _, count in ipairs({0, 1, 2, 3, 4, 5, 6, 8, 10, 15, 20, "all"}) do
        waypointCount:CreateRadio(count == "all" and "All" or tostring(count),
            function(value) return options.trackerMapStops == value end,
            function(value)
                options.trackerMapStops = value
                if Tracker.routeMap then
                    Tracker.routeMap.stopLimit = value
                    Tracker.LayoutHeader()
                    if Tracker.RedrawRouteMap then Tracker.RedrawRouteMap(Tracker.routeMap) end
                end
            end, count)
    end
    if panel.guildMapButton then
        maps:CreateCheckbox("Show online guildmates", function() return options.showGuildLocations == true end,
            function() panel.guildMapButton:Click() end)
    end
    if addon.WindowMover then
        local hideMap = maps:CreateCheckbox("Hide minimap",
            function() return options.hideMinimap == true end,
            function()
                addon.WindowMover.SetMinimapHidden(not options.hideMinimap)
                Tracker.LayoutHeader()
            end)
        hideMap.hint = "Hides the WoW minimap and puts Config and other shortcuts in the tracker header. Changes during combat wait until combat ends."
        local function RefreshInset()
            if Tracker.routeMap then Tracker.routeMap:RefreshMinimap() end
        end
        local function Embed(label, key, hint)
            local embed = maps:CreateCheckbox(label, function() return options[key] ~= false end, function()
                options[key] = options[key] == false
                RefreshInset()
            end)
            embed.hint = hint
        end
        Embed("Embed minimap outdoors", "embedOutdoorMinimap",
            "Show your live minimap in the expanded header. Drag it to move it or drag the lower-right grip to resize.")
        Embed("Embed minimap in dungeons", "embedDungeonMinimap",
            "Overlay the minimap on the active dungeon map when aligned. Estimates use the movable inset.")
        local square = ToggleOption(maps, "Square minimap inset", "squareMinimapInset", RefreshInset)
        square.hint = "Show the corners of the live inset. Scroll over the inset to zoom it independently of the header map."
    end
    maps:CreateCheckbox("Show waypoints on the world map",
        function() return options.worldMapWaypoints ~= false end,
        function() options.worldMapWaypoints = options.worldMapWaypoints == false end)
    ToggleOption(maps, "Show quest pickup and turn-in pins", "minimapInterests", actions.minimapChanged)
    ToggleOption(maps, "Show current target", "minimapTarget")
    Tracker.AddTargetNameplateSetting(maps)
    maps:CreateDivider()
    maps:CreatePanel("Quest locations", Tracker.CreateQuestLocationEditor)
    maps:CreateDivider()
    maps:CreateTitle("Services on the minimap, tracker and world map")
    if addon.MinimapServices then
        for _, kind in ipairs(addon.MinimapServices.Kinds) do
            maps:CreateCheckbox(kind.label, function(key) return options.minimapServices[key] == true end,
                function(key)
                    options.minimapServices[key] = not options.minimapServices[key]
                    addon.MinimapServices.Invalidate()
                end, kind.key)
        end
        maps:CreateTitle("ForeverDB or QuestieDB adds mailboxes, trainers, inns, banks, repairs and auction houses")
    end

    maps:CreatePanel("Waypoint trail", Tracker.CreateTrailEditor)
    Tracker.ResetChoice(maps, "map icons and trail", function()
        local icons = addon.SettingsPanel.Editor("Quest locations")
        icons.ResetMonster()
        icons.ResetArea()
        icons.size:SetValue(14)
        icons.opacity:SetValue(85)
        addon.SettingsPanel.Editor("Waypoint trail").Reset()
    end)
    local gathering = menu:CreateButton("Gathering")
    ToggleOption(gathering, "Add gathering detours", "gatheringDetours", actions.gatheringChanged, true)
    ToggleOption(gathering, "Hide unconfirmed gathering sites on the header map", "hidePossibleGathering", nil, nil,
        "Keep live markers and recent minimap sightings. Hover a yellow dot on the WoW minimap to confirm a matching site.")
    Tracker.ResetChoice(gathering, "resource visibility", function()
        options.gatheringPins, options.hidePossibleGathering = true, false
        addon.Gathering.SetThreshold(25)
    end)
    gathering:CreatePanel("Resources", Tracker.CreateGatheringEditor)
    if not Tracker.CanChangeRoute() then
        for _, page in ipairs({routes, gathering}) do page:CreateTitle("Party leader controls shared routing settings.") end
    end
    if actions.toggleWaypointAdvice then
        routes:CreateCheckbox("Enable waypoint advice · Character", function() return not options.routePaused end,
            actions.toggleWaypointAdvice)
    end
    Tracker.DescribeRoute(routes, actions)
    Tracker.ResetChoice(routes, "suggested stops", function()
        options.vendorRouting, options.bankRouting, options.classTrainerRouting = true, true, true
        options.includeDungeonQuests, options.ignoreGreenPriority = true, false
        if actions.vendorRoutingChanged then actions.vendorRoutingChanged() end
        if actions.dungeonsChanged then actions.dungeonsChanged() end
        if actions.sortChanged then actions.sortChanged() end
        Tracker.UpdateBagControl()
        UpdateRouteControls()
    end, true)
    if actions.resetXP then
        general:CreateTitle("XP tracking · Character")
        ToggleOption(general, "Pause XP timer", "xpPaused", actions.pauseXP)
        general:CreateButton("Reset XP meter", actions.resetXP)
    end
    menu:CreatePanel("Appearance", Tracker.CreateAppearanceEditor)
    if addon.GuildServiceView then addon.GuildServiceView.DescribeConfig(menu, options, bags) end

    local mover, bagHighlights = addon.WindowMover, addon.BagAuctionHighlights
    if mover then
        local windows = menu:CreateButton("Windows")
        windows:CreateTitle("Drag QuestLoom windows by their titles.")
        windows:CreateTitle("Drag the lower-right corner to resize. Reset restores sizes and positions.")
        windows:CreateTitle("Blizzard windows")
        windows:CreateCheckbox("Enable movable windows",
            function() return options.movableWindows == true end,
            function() mover.SetEnabled(options.movableWindows ~= true) end)
        windows:CreateTitle("Ctrl-drag a window title, the buff arrow or a debuff icon.")
        windows:CreateTitle("Positions are saved account-wide. Use the map in windowed mode.")
        windows:CreateButton("Reset window positions", mover.ResetPositions)
    end
    if addon.CharacterMail then
        local mail = bags:CreateButton("Mail expiration warning")
        mail:CreateTitle("Warn for all characters on this account")
        for _, hours in ipairs({0,1,6,12,24,48,72,168,336}) do
            local label = hours == 0 and "Off" or hours == 1 and "1 hour" or hours == 24 and "1 day"
                or hours < 24 and hours.." hours" or (hours/24).." days"
            mail:CreateRadio(label, function(value) return addon.CharacterMail.Hours() == value end,
                function(value) addon.CharacterMail.SetHours(value) end, hours)
        end
    end
    if addon.LootSpace then
        bags:CreateTitle("Looting")
        ToggleOption(bags, "Open full bags and highlight suggested swaps", "lootSpaceHints", addon.LootSpace.Queue)
    end
    Tracker.ResetChoice(bags, "treasure and mail alerts", function()
        addon.Gathering.SetTreasureRange(100)
        options.treasureSound = true
        if addon.CharacterMail then addon.CharacterMail.SetHours(72) end
    end)
    if bagHighlights then
        local auctions = menu:CreateButton("Auction House")
        if addon.AuctionMarket then addon.AuctionMarket.Menu(auctions) end
        auctions:CreateTitle("Bags and personal bank")
        local function Sparkles() return options.bagAuctionHighlights ~= false end
        if not Sparkles() then auctions:CreateTitle("Enable sparkles to adjust their appearance.") end
        auctions:CreateCheckbox("Sparkle when auction beats vendor",
            function() return options.bagAuctionHighlights ~= false end,
            function() bagHighlights.SetEnabled(options.bagAuctionHighlights == false) end)
        ToggleOption(auctions, "Show $ on profitable auction items", "bagAuctionDollars", bagHighlights.SettingsChanged, nil,
            "Mark stacks that beat your profit threshold at the lowest buyout after the auction cut, one deposit and vendor value.")
        auctions:CreatePanel("$ profit threshold", function(parent)
            return Tracker.CreateSliderEditor(parent, "Show $ above this stack profit", bagHighlights.MaxDollarStep, 1,
                bagHighlights.GetDollarStep, bagHighlights.SetDollarStep,
                function() return addon.QuestGold.CoinIcons(bagHighlights.DollarThreshold()) end,
                "Uses the lowest buyout after costs. Zero marks any profit.")
        end)
        for _, tier in ipairs({ "silver", "gold" }) do
            local count = bagHighlights.GetProfitSparkles(tier)
            local amount = count == 0 and "Glow only" or tostring(count)
            local profit = auctions:CreateButton("Sparkles at 1 " .. tier .. "+ profit · " .. amount)
            profit:SetEnabled(Sparkles)
            for sparkles = 0, bagHighlights.MaxSparkles do
                local label = sparkles == 0 and "Glow only" or sparkles .. (sparkles == 1 and " sparkle" or " sparkles")
                profit:CreateRadio(label, function(value) return bagHighlights.GetProfitSparkles(tier) == value end,
                    function(value) bagHighlights.SetProfitSparkles(tier, value) end, sparkles)
            end
        end
        local intensity = auctions:CreateButton("Sparkle intensity · " .. bagHighlights.GetSparkleIntensity() .. "%")
        intensity:SetEnabled(Sparkles)
        for _, percent in ipairs(bagHighlights.SparkleIntensities) do
            intensity:CreateRadio(percent .. "%", function(value) return bagHighlights.GetSparkleIntensity() == value end,
                bagHighlights.SetSparkleIntensity, percent)
        end
        local minimum = auctions:CreateButton("Minimum above vendor · " .. bagHighlights.GetMinimumPercent() .. "%")
        for _, percent in ipairs(BAG_AUCTION_MINIMUMS) do
            minimum:CreateRadio(percent == 0 and "0% (any higher price)" or (percent .. "%"),
                function(value) return bagHighlights.GetMinimumPercent() == value end,
                bagHighlights.SetMinimumPercent, percent)
        end
        local duration = auctions:CreateButton("Listing duration · " .. bagHighlights.GetListingHours() .. " h")
        for _, hours in ipairs(bagHighlights.ListingHours) do
            duration:CreateRadio(hours .. " hours", function(value) return bagHighlights.GetListingHours() == value end,
                bagHighlights.SetListingHours, hours)
        end
        auctions:CreateTitle("Compares the same quantity after the sale cut and one deposit.")
        auctions:CreateTitle("Sparkle amounts use the lowest buyout for the stack.")
        auctions:CreateTitle("The deposit is returned if the auction sells.")
        Tracker.ResetChoice(auctions, "auction highlights", bagHighlights.Reset)
    end

    local travel = menu:CreateButton("Travel")
    travel:CreateTitle(Tracker.CanChangeRoute() and "Travel and path learning" or "Party leader controls route choices.")
    if addon.Transit then
        ToggleOption(travel, "Boat and zeppelin timers", "transitTimers", addon.Transit.SettingsChanged)
        local function Timers() return options.transitTimers == true end
        if not Timers() then travel:CreateTitle("Enable timers to send or receive reports.") end
        ToggleOption(travel, "Share timers with guild and group", "transitSharing", addon.Transit.SettingsChanged):SetEnabled(Timers)
        ToggleOption(travel, "Listen for DockWatch and ForeverTransport reports", "transitPeers", addon.Transit.SettingsChanged):SetEnabled(Timers)
    end
    ToggleOption(travel, "Suggest when to hearth", "hearthstoneRouting", actions.hearthstoneChanged, true)
    ToggleOption(travel, "Use flight paths", "flightRouting", actions.flightsChanged, true)
    if actions.terrainChanged and addon.Terrain then
        Tracker.RouteControl(travel:CreateCheckbox("Stick to roads",
            function() return Tracker.RouteOptions().stickToRoads == true end,
            function() ToggleRoadPreference(actions) end))
        ToggleOption(travel, "Use mapped and learned ground paths", "terrainRouting", actions.terrainChanged, true)
        ToggleOption(travel, "Learn from my ground travel", "terrainLearn", actions.terrainChanged)
    end
    Tracker.ResetChoice(travel, "travel routes", function()
        options.hearthstoneRouting, options.flightRouting = true, true
        options.stickToRoads, options.terrainRouting = false, true
        if actions.hearthstoneChanged then actions.hearthstoneChanged() end
        if actions.flightsChanged then actions.flightsChanged() end
        if actions.terrainChanged then actions.terrainChanged() end
        UpdateRouteControls()
    end, true)
    if addon.ProfessionRoutes then addon.ProfessionRoutes.Describe(menu) end

    local quests = menu:CreateButton("Questing")
    quests:CreatePanel("Auto-open quests", Tracker.CreateDetailRangeEditor)
    quests:CreateTitle("Quest filters")
    if not Tracker.CanChangeRoute() then quests:CreateTitle("Party leader controls shared quest filters.") end
    Tracker.DescribeDifficulty(quests, actions)
    quests:CreateButton("Abandon advisor", Tracker.ShowQuestReview)
    quests:CreateDivider()
    Tracker.ScopeChoice(quests, "dialogs", "Quest dialogs")
    quests:CreateTitle("Hold Shift to handle a dialog yourself")
    ToggleOption(quests, "Auto-accept quests", "autoAcceptQuests")
    ToggleOption(quests, "Auto-turn in completed quests", "autoTurnInQuests")
    quests:CreateTitle("Choose rewards and confirm payments yourself")
    Tracker.ResetChoice(quests, "quest dialogs", function()
        options.autoAcceptQuests, options.autoTurnInQuests = false, false
    end)
    bags:CreateDivider()
    bags:CreatePanel("Lockboxes and treasure chests", function(parent)
        return Tracker.CreateRangeEditor(parent, "Lockboxes and treasure chests", "treasureRange",
            addon.Gathering.SetTreasureRange, "0 hides pins. Database locations are possible spawns.")
    end)
    ToggleOption(bags, "Play a lockpick sound when in range", "treasureSound")
    if addon.LibraryBooks then
        quests:CreateDivider()
        quests:CreateCheckbox("Auto-add books on zone entry", addon.LibraryBooks.AutoEnabled, function()
            addon.LibraryBooks.SetAuto(not addon.LibraryBooks.AutoEnabled())
        end)
        quests:CreatePanel("Library books", function(parent)
            return Tracker.CreateRangeEditor(parent, "Library books", "bookAlertRange",
                addon.LibraryBooks.SetAlertRange, "Only missing books trigger alerts. No waypoint needed.")
        end)
        ToggleOption(quests, "Play a page-turn sound when in range", "bookAlertSound")
    end

    local social = menu:CreateButton("Party & Social")
    if plan and plan.SettingsChanged then
        ToggleOption(social, "Party route", "partyRoute", function()
            plan.SettingsChanged()
            Tracker.PartySettingsChanged()
        end)
        local guide = social:CreateCheckbox("Guide me to the party leader",
            function() return options.guideToLeader ~= false end,
            function() options.guideToLeader = options.guideToLeader == false end)
        guide.hint = "In Party route, show a personal waypoint beyond 80 yards. Resume party directions within 30 yards."
    end
    if addon.PartyShare then
        local share = addon.PartyShare
        local count = share.Count()
        social:CreateTitle("Quest sharing" .. (count > 0 and (" · " .. count .. " queued") or ""))
        Tracker.DescribeSharing(social)
        social:CreateButton("Share filter · " .. share.FilterLabel()).native = function(_, root)
            AddShareFilter(root, share)
        end
        social:CreateButton("Share missing quests", share.StartAll)
        social:CreateButton("Resume sharing", share.OpenNext)
        social:CreateButton("Clear queue", share.Clear)
    end
    social:CreateTitle("Emotes and reactions")
    if addon.ForeverProvider then addon.ForeverProvider.CollectorMenu(advanced) end
    if addon.QuestDialogs and addon.QuestDialogs.Report then
        advanced:CreateButton("Narration diagnostics", function()
            addon.ShowCopyableReport("QuestLoom narration", addon.QuestDialogs.Report(options))
        end)
    end
    if addon.AuctionScan and addon.AuctionScan.Report then
        advanced:CreateButton("Auction scan diagnostics", function()
            addon.ShowCopyableReport("QuestLoom auction scan", addon.AuctionScan.Report())
        end)
    end
    if addon.ActionLog then advanced:CreateButton("Blocked actions", addon.ActionLog.Show) end
    if addon.Profiler and addon.Profiler.CreateDashboard then
        advanced:CreateTitle("Profiler")
        advanced:CreatePanel("Profiler", addon.Profiler.CreateDashboard)
    end
    ToggleOption(social, "Auto-thank players for buffs", "autoThankBuffs", addon.BuffThanks and addon.BuffThanks.SettingsChanged)
    social:CreateTitle("Thanks go to the caster by name when available")
    social:CreateTitle("Select the caster if prompted, then click the buff")
    ToggleOption(social, "Dance on level up", "danceOnLevelUp")
    if addon.SocialReactions then
        local questing = audio
        questing:CreateTitle(pack and "QuestLoom Voices · Loaded" or "Install or enable QuestLoom Voices to hear recordings")
        Tracker.ScopeChoice(questing, "narration", "Private narration")
        ToggleOption(questing, "Narrate when opening a quest offer", "narrateQuestOffers", nil, nil,
            "Read only the quest you open after the NPC greeting. Choosing another quest switches the reading. Offers bypass proximity timers and start the offer delay for that quest.")
        ToggleOption(questing, "Narrate near quest objectives", "autoNarrateQuests", nil, nil,
            "Requires QuestLoom Voices. Approach an accepted quest's waypoint or objective area to listen. Pickups stay silent. Replay requires both the delay and departure distance for that quest. Manual playback leaves both timers unchanged.")
        local function Range() return addon.SocialReactions.NarrationRange() end
        local distance = questing:CreateButton("Play within · " .. Range() .. " yd")
        for _, yards in ipairs({10, 25, 50, 75, 100, 150, 200, 300, 400, 500}) do
            distance:CreateRadio(yards .. " yd", function(value) return Range() == value end,
                function(value) options.narrationYards = value end, yards)
        end
        distance:SetEnabled(function() return options.autoNarrateQuests == true end)
        if not options.autoNarrateQuests then questing:CreateTitle("Turn on objective narration to adjust distance and timers.") end
        questing:CreateTitle("Manual playback ignores timers. Pickups stay silent.")
        addon.SocialReactions.DescribeTimers(questing, options)
        Tracker.ResetChoice(questing, "narration", function()
            options.autoNarrateQuests, options.narrateQuestOffers = false, false
            options.narrationYards, options.narrationDeparture = 100, 600
            options.offerDelayMinutes, options.narrationMinutes = 30, 60
        end)
        questing:CreateTitle("Character jokes · Account")
        local voice = addon.QuestCompletionVoice
        if voice and voice.ToggleJokes then
            questing:CreateCheckbox("Play quest completion jokes", voice.JokesEnabled, voice.ToggleJokes)
        end
    end
    local reactionsChanged = addon.SocialReactions and addon.SocialReactions.SettingsChanged
    local fishing = ToggleOption(audio, "Play a private joke after fishing", "fishingPoleJokes", reactionsChanged, nil,
        "Requires QuestLoom Voices and Restore weapons after fishing in Gathering. Only you hear the joke after the swap.")
    fishing:SetEnabled(function() return options.restoreFishingWeapons == true end)
    if not options.restoreFishingWeapons then
        audio:CreateButton("Set up weapon restoration in Gathering", function() addon.SettingsPanel.Open("Gathering") end)
    end
    ToggleOption(audio, "Play a private Aspect of the Cheetah joke", "cheetahJokes", reactionsChanged, nil,
        "Requires QuestLoom Voices. Play a joke for you after fighting three or more enemies with Cheetah active.")
    if pack and type(pack.Menu) == "function" then pack.Menu(audio) end
    audio:CreateTitle("Completion sounds · Account")
    AddCompletionVoice(audio, addon.QuestCompletionVoice, social)
    local emotes = {CLAP = "Clap", CHEER = "Cheer", RANDOM = "Random"}
    local reactions = social:CreateButton("Nearby level-ups · " .. (emotes[options.nearbyLevelEmote] or "Off"))
    local function Selected(value) return (options.nearbyLevelEmote or false) == value end
    local function Select(value)
        options.nearbyLevelEmote = value or nil
        if addon.BuffThanks then addon.BuffThanks.SettingsChanged() end
    end
    reactions:CreateTitle("Directed at the player who leveled up")
    reactions:CreateRadio("Off", Selected, Select, false)
    reactions:CreateRadio(emotes.CLAP, Selected, Select, "CLAP")
    reactions:CreateRadio(emotes.CHEER, Selected, Select, "CHEER")
    reactions:CreateRadio(emotes.RANDOM, Selected, Select, "RANDOM")
    Tracker.ResetChoice(social, "social reactions", function()
        options.autoThankBuffs, options.danceOnLevelUp = false, false
        Select(false)
    end)
end

function Tracker.LayoutHeader()
    local edge
    local mover = addon.WindowMover
    local headerButtons = options.hideMinimap or (mover and mover.MinimapEmbedded and mover.MinimapEmbedded())
    local gap = panel:GetWidth() < 300 and 1 or 3
    local function Place(button)
        button:SetPoint("RIGHT", edge or panel.header, edge and "LEFT" or "RIGHT", edge and -gap or -8, 0)
        edge = button
    end
    if panel.configButton then
        panel.configButton:SetShown(headerButtons == true)
        if headerButtons then Place(panel.configButton) end
    end
    if panel.bagButton then Place(panel.bagButton) end
    if panel.recipeAlert then Place(panel.recipeAlert) end
    if panel.mailAlert and panel.mailAlert:IsShown() then Place(panel.mailAlert) end
    local config = addon.SettingsPanel
    for i = #panel.shortcuts, 1, -1 do
        local button = panel.shortcuts[i]
        local onMap = button == panel.guildButton and config and config.GuildOnMinimap and config.GuildOnMinimap()
        if button.launcher then onMap = options[button.launcher.setting] ~= false end
        local visible = (headerButtons or not onMap) and (button == panel.bankButton or not options.trackerCollapsed)
        button:SetShown(visible)
        if visible then Place(button) end
    end
    if panel.partyPairing and panel.partyPairing:IsShown() then
        Place(panel.partyPairing)
        if panel.shareZone then Place(panel.shareZone) end
    end
    panel.title:SetPoint("RIGHT", edge or panel.header, edge and "LEFT" or "RIGHT", edge and -3 or -8, 0)
    panel.title:SetFontObject("GameFontNormal")
    TrackerText.Apply(panel.title, "GameFontNormal", "header")
    if panel.title.IsTruncated and (panel.title:IsTruncated() or panel.title:GetStringHeight() > 24) then
        panel.title:SetFontObject("GameFontNormalSmall")
        local path = TrackerText.Face(options.trackerFonts.header.face)[2]
        addon.WindowLayout.Font(panel.title, "GameFontNormalSmall", path, 100 / addon.WindowLayout.scale)
        if path and panel.title:IsTruncated() then
            addon.WindowLayout.Font(panel.title, "GameFontNormalSmall", nil, 100 / addon.WindowLayout.scale)
        end
    end
    TextColor(panel.title, "accent")
end

function Tracker.UpdateMailAlert()
    local button = panel and panel.mailAlert
    if not button then return end
    local warnings = addon.CharacterMail.Warnings()
    local visible = #warnings > 0
    local changed = button:IsShown() ~= visible
    button:SetShown(visible)
    button.count:SetText(visible and #warnings or "")
    button.earliest = visible and warnings[1].entry.key or nil
    local lines = {"Mail expiring soon"}
    for i,warning in ipairs(warnings) do
        if i > 8 then lines[#lines+1] = "And "..(#warnings-8).." more" break end
        local record, message = warning.entry.record,warning.message
        local first = message.items[1]
        local content = first and (first.name or ("Item "..first.id)) or (message.money > 0 and "Money" or "Letter")
        if first and first.count > 1 then content = content.." ×"..first.count end
        if #message.items > 1 then content = content.." +"..(#message.items-1) end
        local realm = record.realm and record.realm ~= "" and " · "..record.realm or ""
        lines[#lines+1] = addon.CharacterStorage.CharacterName(record)..realm.." · "..content.." · "
            ..(message.sent and "~" or "")..warning.remaining
    end
    lines[#lines+1] = "Click to view the earliest expiry."
    button.tooltip = table.concat(lines,"\n")
    if changed then Tracker.LayoutHeader() end
end

function Tracker.UpdateQuestCount()
    panel.questCountDirty = nil
    local total, capacity = Tracker.QuestLogUsage()
    if not total and C_QuestLog.GetNumQuestWatches then
        local watched = C_QuestLog.GetNumQuestWatches()
        if Readable(watched) and type(watched) == "number" then total = watched end
    end
    local label = ("Quest Loom: %s/%s"):format(total or "?", capacity or "?")
    if panel.title:GetText() ~= label then
        panel.title:SetText(label)
        Tracker.LayoutHeader()
    end
end

function Tracker.PartySettingsChanged()
    local plan = addon.PartyPlan
    if not panel or not panel.partyPairing or not panel.recalculate or not plan then return end
    if panel.strategyPicker and panel.strategyPicker:IsShown() then panel.strategyPicker:Refresh() end
    local button = panel.partyPairing
    local grouped = addon.PartyQuestChat.PartyChannel() ~= nil
    local selected = options.partyRoute == true
    local locked = not plan.CanEdit()
    local settings = plan.LeaderOptions()
    button:SetShown(grouped)
    if panel.shareZone then panel.shareZone:SetShown(grouped) end
    Tracker.LayoutHeader()
    button.selectedWash:SetShown(selected)
    button.icon:SetAlpha(selected and 1 or .72)
    local status, leader = plan.Status()
    button.tooltip = "Party quest pairing · " .. (selected and "On" or "Off")
        .. (status and ("\n" .. status .. (leader and (" " .. leader.name) or "")) or "")
        .. (locked and not settings and "\nWaiting for the leader's route settings." or "")
        .. "\nLeft-click to toggle pairing."
        .. (selected and plan.IsLeader() and "\nRight-click to set planned stops or view the itinerary."
            or "\nRight-click for the itinerary and pairing report.")
    if panel.partyControlsLocked == locked and panel.partySettings == settings then return end
    panel.partyControlsLocked, panel.partySettings = locked, settings
    Tracker.UpdateBagControl()
    for _, control in ipairs({ panel.recalculate, panel.dungeonMode }) do
        control:SetEnabled(not locked)
        control:SetAlpha(locked and .62 or 1)
    end
    panel.recalculate:GetNormalTexture():SetDesaturated(locked)
    for _, toggle in pairs(panel.routeToggles) do
        local disabled = locked and not toggle.localOnly
        toggle:SetEnabled(not disabled)
        toggle:SetAlpha(disabled and .62 or 1)
        toggle.icon:SetDesaturated(disabled)
    end
    UpdateRouteControls()
    if addon.SettingsPanel and addon.SettingsPanel.Refresh then addon.SettingsPanel.Refresh() end
    RefreshInspector()
    QueueRefresh()
end

local function CreatePanel(actions)
    panel = CreateFrame("Frame", "QuestLoomTracker", UIParent, "BackdropTemplate")
    -- The map's terrain, pins and wheel catcher span dozens of frame levels.
    -- Keep their common parent (including its backdrop) below the native HUD.
    local minimap = _G.Minimap
    local strata = minimap and minimap.GetFrameStrata and minimap:GetFrameStrata()
    panel:SetFrameStrata((strata == "LOW" or strata == "BACKGROUND") and "BACKGROUND" or "LOW")
    panel.summaryFolded = true
    panel.themedText = {}
    panel.xpState = {}
    panel.fontGroups = {}
    for _, role in ipairs(TrackerText.roles) do panel.fontGroups[role[1]] = {} end
    panel.detailStates, panel.remoteOpen = {}, {}
    panel.questReadiness, panel.readyPulses = {}, {}
    local meters = options.trackerDetailRangeMeters
    if type(meters) ~= "number" or meters < 0 or meters > DETAIL_RANGE.maximum or meters % DETAIL_RANGE.step ~= 0 then
        meters = DETAIL_RANGE.default
    end
    SetDetailRadius(meters)
    panel:Hide()
    if panel.SetDontSavePosition then panel:SetDontSavePosition(true) end
    local maxWidth = UpdateResizeBounds()
    panel:SetSize(math.min(options.trackerWidth or WIDTH, maxWidth), LIST_OFFSET + 32 + FOOTER)
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:SetResizable(true)
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    ApplyAppearance()
    local position = options.trackerPosition
    if position then
        panel:SetPoint(position[1], UIParent, position[2], position[3], position[4])
    else
        panel:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -300)
    end
    local header = CreateFrame("Button", nil, panel)
    panel.header = header
    header:SetHeight(TITLE_HEIGHT)
    header:SetFrameLevel(panel:GetFrameLevel() + 3)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:RegisterForClicks("LeftButtonUp")
    header:SetScript("OnMouseDown", function(self) self.dragged = nil end)
    header:SetScript("OnClick", function(self)
        if self.dragged then return end
        HideTooltip(self)
        Tracker.Toggle()
    end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(options.trackerCollapsed and "Click to expand QuestLoom" or "Click to collapse QuestLoom")
        GameTooltip:AddLine("Drag to move QuestLoom. Drag the lower-right corner to resize.", .74, .80, .78, true)
        if Tracker.RouteOptions().partyQuestSort == "xp" then XPDetails(panel.xpState) end
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", HideTooltip)
    header:SetScript("OnHide", HideTooltip)
    header:SetScript("OnDragStart", function(self)
        if layoutGesture then return end
        self.dragged = true
        HideTooltip(self)
        panel.ctrlMove = IsControlKeyDown()
        layoutGesture = "move"
        panel:StartMoving()
    end)
    local function EndMove()
        if layoutGesture == "move" then FinishLayoutGesture() end
    end
    header:SetScript("OnDragStop", EndMove)
    header:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then EndMove() end end)
    function panel:ToggleHeaderMap()
        HideTooltip(self.collapse)
        if options.trackerCollapsed or not options.trackerEnabled then
            self.summaryFolded = false
            Tracker.Show()
            return
        end
        if self.summarySizer then FinishLayoutGesture() end
        self.summaryFolded = not self.summaryFolded
        Tracker.LayoutSections()
        Refresh()
    end
    panel.collapse = IconButton(header, "Interface\\GossipFrame\\ActiveQuestIcon", "Hide route controls", function()
        panel:ToggleHeaderMap()
    end)
    panel.collapse:SetSize(19, 19)
    panel.collapse:SetPoint("LEFT", 6, 0)
    local title = NewText(header, "GameFontNormal")
    panel.title = title
    title:SetPoint("LEFT", panel.collapse, "RIGHT", 1, 0)
    title:SetWordWrap(false)
    ThemeText(title, "accent")
    if addon.PartyPlan then
        local party = HeaderButton(header, "", 18, function(self, button)
            if not addon.PartyQuestChat.PartyChannel() then return end
            HideTooltip(self)
            if button == "RightButton" then
                addon.CreateContextMenu(self, addon.PartyPlan.Describe)
                return
            end
            options.partyRoute = not options.partyRoute
            addon.PartyPlan.SettingsChanged()
            Tracker.PartySettingsChanged()
        end)
        party:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        party.selectedWash = party:CreateTexture(nil, "BACKGROUND")
        party.selectedWash:SetAllPoints()
        TextureColor(party.selectedWash, "accent", .27)
        party.icon = party:CreateTexture(nil, "ARTWORK")
        party.icon:SetSize(18, 18)
        party.icon:SetPoint("CENTER")
        party.icon:SetAtlas("quickjoin-button-friendslist-up")
        SetControlHint(party, "")
        party:Hide()
        panel.partyPairing = party
        if addon.PartyShare then
            local share = IconButton(header, "Interface\\Icons\\INV_Scroll_03",
                "Share current zone quests\nOpen quests an online party member is missing. Click Share for each offer.",
                function(self)
                    HideTooltip(self)
                    addon.PartyShare.StartZone()
                end)
            share:SetSize(18, 18)
            share:Hide()
            panel.shareZone = share
        end
    end
    local shortcuts = {}
    panel.shortcuts = shortcuts
    local function Shortcut(texture, tooltip, open)
        local button = IconButton(header, texture, tooltip, function(self)
            HideTooltip(self)
            open()
        end)
        button:SetSize(18, 18)
        shortcuts[#shortcuts + 1] = button
        return button
    end
    if addon.QuestLootDrawer then
        panel.lootDrawer = addon.QuestLootDrawer.Attach(panel, function() ResetIdleFade(panel) end, options)
        panel.lootButton = Shortcut("Interface\\Icons\\INV_Chest_Chain_04", "Area, quest and dungeon loot", function()
            panel.lootDrawer:Toggle()
        end)
    end
    local bank = IconButton(header, "Interface\\Icons\\INV_Misc_Coin_01", "Characters bank and inventories", function(self, button)
        if button == "RightButton" or not addon.CharacterInventoryView then
            ToggleBankView(self)
        else
            HideTooltip(self)
            addon.CharacterInventoryView.ToggleInventory()
        end
    end)
    bank:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bank:SetSize(18, 18)
    bank.count = NewText(bank, "NumberFontNormalSmall")
    bank.count:SetPoint("BOTTOMRIGHT", 1, -2)
    panel.bankButton = bank
    shortcuts[#shortcuts + 1] = bank
    if addon.GuildFinderView then
        panel.guildButton = Shortcut("Interface\\Icons\\INV_Shirt_GuildTabard_01", "Guild Info", function()
            addon.GuildFinderView.Toggle()
        end)
    end

    local config = addon.SettingsPanel and addon.SettingsPanel.Launcher
    if config then
        local button = IconButton(header, config.icon, config.title .. "\n" .. config.hint, function(self, mouseButton)
            HideTooltip(self)
            config.click(mouseButton)
        end)
        button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        button:SetSize(18, 18)
        panel.configButton = button
    end
    if addon.VendorRoute and actions.vendorRoutingChanged then
        local bag = IconButton(header, "Interface\\Icons\\INV_Misc_Bag_10", "", function(self)
            if not Tracker.CanChangeRoute() then return end
            HideTooltip(self)
            options.vendorRouting = not options.vendorRouting
            actions.vendorRoutingChanged()
            Tracker.UpdateBagControl()
            if addon.SettingsPanel and addon.SettingsPanel.RefreshTab then addon.SettingsPanel.RefreshTab("Route Planning") end
        end)
        bag:SetSize(18, 18)
        bag.count = NewText(bag, "NumberFontNormalSmall")
        bag.count:SetPoint("BOTTOMRIGHT", 1, -2)
        panel.bagButton = bag
        Tracker.UpdateBagControl()
    end
    if addon.ProfessionRoutes then
        local recipes = IconButton(header, addon.ProfessionRoutes.WorldMarker.fallback, "", function(self, button)
            HideTooltip(self)
            if button == "RightButton" then
                addon.SettingsPanel.Open("Professions")
            elseif Tracker.CanChangeRoute() then
                addon.ProfessionRoutes.ToggleWaypoints()
                Tracker.UpdateRecipeAlert()
            end
        end)
        recipes:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        recipes:SetSize(18, 18)
        recipes.count = NewText(recipes, "NumberFontNormalSmall")
        recipes.count:SetPoint("BOTTOMRIGHT", 1, -2)
        panel.recipeAlert = recipes
        Tracker.UpdateRecipeAlert()
    end
    if addon.CharacterMail then
        local alert = IconButton(header, "Interface\\Icons\\INV_Letter_15", "", function(self)
            HideTooltip(self)
            if self.earliest then addon.CharacterInventoryView.Show(self.earliest,"mail") end
        end)
        alert:SetSize(18,18)
        alert.count = NewText(alert, "NumberFontNormalSmall")
        alert.count:SetPoint("BOTTOMRIGHT",1,-2)
        alert.count:SetTextColor(1,.35,.12)
        panel.mailAlert = alert
        addon.CharacterMail.Listen(Tracker.UpdateMailAlert)
        Tracker.UpdateMailAlert()
    end
    header:HookScript("OnSizeChanged", Tracker.LayoutHeader)
    Tracker.UpdateQuestCount()

    returnButton = Button(UIParent, "QuestLoom", 90, function() Tracker.SetEnabled(true) end)
    returnButton:SetPoint("TOPRIGHT", panel, "TOPLEFT", -6, -4)
    returnButton:SetClampedToScreen(true)
    returnButton:Hide()

    panel.body = CreateFrame("Frame", nil, panel)
    panel.moveWaypoint, panel.removeWaypoint = actions.moveWaypoint, actions.skip
    panel.withdrawBank = actions.withdrawBank
    panel.isSkipped = actions.isSkipped
    local scroll = CreateFrame("ScrollFrame", nil, panel.body, "UIPanelScrollFrameTemplate")
    panel.scroll = scroll
    scroll:SetPoint("TOPLEFT", 10, TITLE_HEIGHT - LIST_OFFSET)
    scroll:SetPoint("BOTTOMRIGHT", -28, 0)
    panel.content = CreateFrame("Frame", nil, scroll)
    panel.content:SetSize(panel:GetWidth() - 38, 1)
    scroll:SetScrollChild(panel.content)
    panel.levelLine = panel.content:CreateTexture(nil, "ARTWORK")
    panel.levelLine:SetHeight(2)
    panel.levelLine:Hide()
    panel.bankMode = TrackerText.New(panel.content, "GameFontNormalSmall", "detail")
    panel.bankMode:SetPoint("TOPLEFT", 2, -2)
    panel.bankMode:SetPoint("TOPRIGHT", -3, -2)
    panel.bankMode:SetText("Bank pickups only")
    ThemeText(panel.bankMode, "pickup")
    panel.bankMode:Hide()
    panel.dungeonMode = HeaderButton(panel.content, "", WIDTH - 38, function(self)
        HideTooltip(self)
        addon.CreateContextMenu(self, function(_, menu)
            menu:CreateTitle("Dungeon filter")
            AddDungeonChoices(menu, actions)
        end)
    end)
    panel.dungeonMode:SetNormalFontObject(GameFontNormalSmall)
    AddMenuArrow(panel.dungeonMode)
    ThemeButtonText(panel.dungeonMode, "quest")
    SetControlHint(panel.dungeonMode, "Change or clear the dungeon filter")
    panel.dungeonMode:Hide()
    panel.partyMode = HeaderButton(panel.content, "", WIDTH - 38, function(self)
        HideTooltip(self)
        ClearPartyFilter()
    end)
    ThemeButtonText(panel.partyMode, "accent")
    SetControlHint(panel.partyMode, "Clear the party quest filter. The route is unchanged.")
    panel.partyMode:Hide()
    panel.empty = TrackerText.New(panel.content, "GameFontHighlightSmall", "detail")
    panel.empty:SetPoint("TOPLEFT", 2, -2)
    panel.empty:SetPoint("TOPRIGHT", -3, -2)
    panel.empty:SetText("Track a quest in the quest log to see it here.")
    ThemeText(panel.empty, "detail")
    panel.rows, panel.taskRows, panel.locationHeaders = {}, {}, {}
    local abandoned = CreateFrame("Frame", nil, panel.content)
    panel.abandoned = abandoned
    abandoned.titles, abandoned.buttons, abandoned.itemLines = {}, {}, {}
    abandoned.actions = actions
    abandoned.message = TrackerText.New(abandoned, "GameFontHighlightSmall", "detail")
    ThemeText(abandoned.message, "detail")
    abandoned.header = HeaderButton(abandoned, "", WIDTH - 38, function()
        options.abandonedItemsExpanded = not options.abandonedItemsExpanded
        Refresh()
    end)
    abandoned.header:SetPoint("TOPLEFT")
    abandoned.header:SetPoint("TOPRIGHT")
    abandoned.header.label = TrackerText.New(abandoned.header, "GameFontHighlightSmall", "detail")
    abandoned.header.label:SetPoint("LEFT", 5, 0)
    abandoned.header.label:SetPoint("RIGHT", -5, 0)
    ThemeText(abandoned.header.label, "detail")
    local divider = abandoned.header:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT")
    divider:SetPoint("TOPRIGHT")
    divider:SetHeight(1)
    panel.abandonedDivider = divider
    TextureColor(divider, "detail", 0.24)
    abandoned.empty = TrackerText.New(abandoned, "GameFontHighlightSmall", "detail")
    abandoned.empty:SetText("No abandoned quests recorded for this character.")
    ThemeText(abandoned.empty, "detail")
    abandoned:Hide()
    panel.summary = CreateFrame("Frame", nil, panel)
    panel.summary:SetPoint("TOP", header, "BOTTOM")
    panel.summary:SetWidth(panel:GetWidth())
    panel:HookScript("OnSizeChanged", function()
        if layoutGesture ~= "resize" then return end
        if panel.resizeWidth ~= panel:GetWidth() then panel.mapMaximized = false end
        if not panel.summaryFolded then UpdateHeaderLayout() end
    end)
    CreateListControls(panel.summary, actions)
    panel.resizeGrips = { CreateResizeGrip("BOTTOMLEFT", true), CreateResizeGrip("BOTTOMRIGHT") }
    Tracker.PartySettingsChanged()
    UpdateHeaderLayout()
    Tracker.SetCollapsed(options.trackerCollapsed)
end

function Tracker.Init(savedOptions, actions)
    Tracker.routeMap = nil
    sharedWith, requireAll, selectedLocations = {}, false, {}
    questDisclosures, bankDisclosures = {}, {}
    inspectActions = actions.inspectQuest and actions or nil
    options = savedOptions
    GetDungeonFocus = actions.getDungeonFocus or function() return options.dungeonFocus end
    options.trackerBackground = NormalizeBackground(options.trackerBackground)
    local color = type(options.trailColor) == "table" and options.trailColor or {}
    options.trailColor = {}
    for i, value in ipairs(addon.Gathering.QuestColor) do
        options.trailColor[i] = BackgroundValue(color[i], 1, value)
    end
    options.trailSize = math.max(50, math.floor(BackgroundValue(options.trailSize, 250, 100) + .5))
    options.trailSpacing = math.max(50, math.floor(BackgroundValue(options.trailSpacing, 250, 100) + .5))
    options.trailOpacity = math.floor(BackgroundValue(options.trailOpacity, 100, 100) + .5)
    options.trailPulse = options.trailPulse ~= false
    options.questIconSize = options.questIconSize or 14
    options.questIconOpacity = options.questIconOpacity or 85
    if not addon.QuestAreaTextures[options.questAreaColor] then options.questAreaColor = "Blue" end
    options.questAreaOpacity = math.floor(BackgroundValue(options.questAreaOpacity, 100, 50) + .5)
    options.monsterIcon = options.monsterIcon == "sword" and "sword" or "portrait"
    addon.MonsterIcons.SetStyle(options.monsterIcon)
    options.trackerTextSize = TrackerText.Normalize(options.trackerTextSize)
    options.trackerQuestPadding = math.floor(BackgroundValue(options.trackerQuestPadding, 24, 8) + .5)
    options.trackerFooter = options.trackerFooter == true
    options.trackerLevelLine = options.trackerLevelLine ~= false
    TrackerText.Load(options.trackerFonts)
    addon.WindowLayout.SetTextSize(options.trackerTextSize)
    options.trackerPalette = NormalizePalette(options.trackerPalette)
    if options.trackerFadeOnIdle == nil then options.trackerFadeOnIdle = true end
    local savedThemes = {}
    if type(options.trackerSavedThemes) == "table" then
        for key, theme in pairs(options.trackerSavedThemes) do
            local name = type(theme) == "table" and ThemeName(theme.name)
            if name and name ~= "" and #name <= THEME_NAME_BYTES and key == name:lower() then
                savedThemes[key] = { key = key, name = name, background = NormalizeBackground(theme.background),
                    palette = NormalizePalette(theme.palette) }
            end
        end
    end
    options.trackerSavedThemes = savedThemes
    if not savedThemes[options.trackerSavedTheme] then options.trackerSavedTheme = nil end
    local validRange
    for _, range in ipairs(NEARBY_RANGES) do
        if options.partyNearbyRange == range then validRange = true break end
    end
    if not validRange then options.partyNearbyRange = DEFAULT_NEARBY_RANGE end
    options.sharePartyProgress, options.trackerLocked = nil, nil
    options.trackerWidth = type(options.trackerWidth) == "number" and options.trackerWidth >= MIN_WIDTH
        and options.trackerWidth or nil
    options.trackerHeight = type(options.trackerHeight) == "number" and options.trackerHeight >= MIN_HEIGHT
        and options.trackerHeight or nil
    local size = options.trackerSummary
    options.trackerMapStops = QuestLoomRouter.NormalizeTrailLegs(options.trackerMapStops)
    if type(size) == "table" and type(size.width) == "number" and size.width >= 144 and size.width < math.huge then
        size.offset = nil
    else options.trackerSummary = nil end
    if options.trackerEnabled == nil then options.trackerEnabled = true end
    local order = Tracker.AvailableStrategies(options)
    if #order == 0 or (options.partyQuestSort == nil and options.sortThen == nil) then
        order = {"items", "route", "xp", "distance"}
        -- Keep Most teammates unchecked above the numbered priorities.
        -- The picker appends the remaining inactive choices in menu order.
        options.strategyOrder = {"teammates", unpack(order)}
    end
    QuestLoomRouter.SetStrategies(options, order)
    CreatePanel(actions)
    if addon.SettingsPanel then
        addon.SettingsPanel.Init(options, function(menu) DescribeConfig(menu, actions) end, panel)
        Tracker.LayoutHeader()
    end
    ResetIdleFade(panel)
    ReadyPulse.Observe()
    panel:SetScript("OnShow", function()
        panel.watchDirty = true
        Tracker.UpdateQuestCount()
        UpdateResizeGrips()
        ResetIdleFade(panel)
        if panel.lootDrawer then panel.lootDrawer:Place() end
        rangeTicker = C_Timer.NewTicker(3, function()
            if not options.trackerCollapsed and (IsInGroup() or options.partyNearbyOnly
                or options.partyQuestSort == "distance" or #routeStops > 0 or DetailRangeChanged(true)) then QueueRefresh() end
        end)
    end)
    panel:SetScript("OnHide", function()
        FinishLayoutGesture()
        panel.questHover = nil
        panel.readyPulses = {}
        ResetIdleFade(panel)
        SyncIdleUpdates()
        if panel.lootDrawer then panel.lootDrawer:Close() end
        if inspector then inspector:Hide() end
        if panel.strategyPicker then panel.strategyPicker:Hide() end
        if rangeTicker then rangeTicker:Cancel() end
        rangeTicker = nil
    end)
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
        "ADDON_RESTRICTION_STATE_CHANGED", "QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_WATCH_UPDATE",
        "QUEST_DATA_LOAD_RESULT", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED",
        "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "MODIFIER_STATE_CHANGED", "PLAYER_LEVEL_UP",
        "GROUP_ROSTER_UPDATE", "UNIT_CONNECTION", "PARTY_LEADER_CHANGED", "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "ZONE_CHANGED_NEW_AREA",
        "ZONE_CHANGED_INDOORS", "ZONE_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_TARGET_CHANGED",
        "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "GOSSIP_SHOW", "GOSSIP_CLOSED",
        "QUEST_GREETING", "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_FINISHED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, name)
        -- Restriction predicates can be transitional inside the notification.
        -- Recheck next frame and retry any still-dirty watches via ApplyVisibility.
        if event == "ADDON_RESTRICTION_STATE_CHANGED" then return QueueVisibility() end
        if event == "BAG_UPDATE_DELAYED" then Tracker.UpdateBagControl() return end
        if event == "PLAYER_TARGET_CHANGED" or ((event == "UNIT_PORTRAIT_UPDATE" or event == "UNIT_MODEL_CHANGED")
            and Readable(name) and name == "target") then addon.MonsterIcons.TargetChanged() end
        if event == "PLAYER_TARGET_CHANGED" or event == "MERCHANT_SHOW" or event == "MERCHANT_CLOSED"
            or event == "TRAINER_SHOW" or event == "TRAINER_CLOSED"
            or event == "GOSSIP_SHOW" or event == "GOSSIP_CLOSED" or event == "QUEST_GREETING"
            or event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" or event == "QUEST_FINISHED" then
            RouteRows.RefreshPortraits()
            return
        end
        if event == "PLAYER_ENTERING_WORLD" then Tracker.UpdateBagControl() end
        if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" or event == "QUEST_LOG_UPDATE"
            or event == "QUEST_WATCH_LIST_CHANGED" or event == "QUEST_WATCH_UPDATE" or event == "QUEST_ACCEPTED"
            or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" or event == "QUEST_DATA_LOAD_RESULT"
            or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED" then
            panel.watchDirty = true
        end
        if event == "ADDON_LOADED" then
            if name ~= "Blizzard_ObjectiveTracker" then return end
            WatchNativeTracker()
            ApplyVisibility()
        elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then
            if event == "PLAYER_ENTERING_WORLD" then UpdatePartyRoster() panel.questCountDirty = true end
            WatchNativeTracker()
            QueueVisibility()
            QueueRefresh(true)
        elseif event == "PLAYER_REGEN_DISABLED" then
            if options.trackerEnabled then MaskNativeTracker() end
        elseif event == "MODIFIER_STATE_CHANGED" then
            if name == "LCTRL" or name == "RCTRL" then
                if not IsControlKeyDown() and panel.ctrlMove then FinishLayoutGesture() end
                UpdateResizeGrips()
            end
        elseif event == "GROUP_ROSTER_UPDATE" or event == "UNIT_CONNECTION" or event == "PARTY_LEADER_CHANGED" then
            UpdatePartyRoster()
            QueueRefresh()
        elseif event == "UNIT_PORTRAIT_UPDATE" or event == "UNIT_MODEL_CHANGED" then
            if Readable(name) and (name == "npc" or name == "target") then RouteRows.RefreshPortraits(name) end
            if Readable(name) and type(name) == "string" and name:match("^party[1-4]$") then
                partyPortraitVersion[name] = (partyPortraitVersion[name] or 0) + 1
                QueueRefresh()
            end
        elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            FinishLayoutGesture()
            panel:SetWidth(math.min(options.trackerWidth or WIDTH, UpdateResizeBounds()))
            addon.WindowLayout.Refresh()
            if panel.lootDrawer then panel.lootDrawer:Place() end
            QueueRefresh()
        else
            if event == "QUEST_DATA_LOAD_RESULT" then panel.locationGroups = nil end
            if event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED"
                or event == "QUEST_TURNED_IN" or event == "QUEST_WATCH_LIST_CHANGED" then panel.questCountDirty = true end
            if options.trackerEnabled and (event == "QUEST_WATCH_LIST_CHANGED" or event == "QUEST_WATCH_UPDATE"
                or event == "PLAYER_LEVEL_UP") then QueueVisibility() end
            if (event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED") and Readable(name) and type(name) == "number" then
                if panel.localQuestPOIs then panel.localQuestPOIs[name] = nil end
                questDisclosures[name], bankDisclosures[name] = nil, nil
                panel.detailStates[name], panel.remoteOpen[name] = nil, nil
                panel.questReadiness[name], panel.readyPulses[name] = nil, nil
            end
            if event == "QUEST_ACCEPTED" and Readable(name) and type(name) == "number" then
                panel.questReadiness[name] = false
            end
            QueueRefresh(event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_UPDATE" or event == "QUEST_ACCEPTED"
                or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" or event == "QUEST_DATA_LOAD_RESULT")
            if event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED"
                or event == "QUEST_DATA_LOAD_RESULT" then
                RefreshQuestReview()
            end
        end
    end)
    WatchNativeTracker()
    ApplyVisibility()
end
