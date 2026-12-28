local _, addon = ...
local Alignment = {}
addon.GuildAlignment = Alignment
local ui, present = addon.GuildWorkspace, addon.GuildPresentation

local function ValidLevel(level)
    return ui.Plain(level, "number") and level >= 1 and level <= 255 and level % 1 == 0
end

local function Member(row)
    if row.ambiguous then return end
    local snapshot = row.snapshot
    local goals = not row.live and snapshot and snapshot.goals or row.displayGoals
    local level = row.partyLevel or row.level or (snapshot and snapshot.level)
    if not (goals and #goals > 0 and ValidLevel(level)) then return end
    local ids, count = {}, 0
    for _, goal in ipairs(goals) do
        if goal.id and not ids[goal.id] then
            ids[goal.id], count = true, count + 1
        end
    end
    if count == 0 then return end
    local at = snapshot and snapshot.goals == goals and snapshot.times and snapshot.times.active
    local guid = row.identity
    if guid and guid:match("^name:") then guid = nil end
    return { key = row.identity or row.key, name = row.name, guid = guid, classID = row.classID, level = level,
        ids = ids, count = count, source = row.live and "Live" or "Last scan · " .. present.Age(at or row.snapshotAt or row.observedAt) }
end

local function Percent(fraction)
    return math.floor(fraction * 100 + .5) .. "%"
end

local function Summary(point)
    return ("Lv %d · %s level proximity · %s overlap (%d/%d)"):format(point.level, Percent(point.x),
        Percent(point.y), point.shared, point.total)
end

function Alignment.Model(state, roster, records)
    -- Use the full local log even when the player has opted out of sharing.
    local record, guid = addon.CharacterStorage.Current()
    local level = UnitLevel("player")
    if not record or not ValidLevel(level) then return end
    local _, _, classID = UnitClass("player")
    local me = { key = guid, guid = guid, name = addon.CharacterStorage.CharacterName(record), current = true,
        level = level, classID = classID, ids = {}, count = 0, source = "Your quest log" }
    for id in pairs(records) do
        if addon.GuildQuestHistory.IsActive(id) then me.ids[id], me.count = true, me.count + 1 end
    end
    local people, focus, seen = {me}, me, {[guid] = true}
    for _, row in ipairs(roster) do
        local person = Member(row)
        if person and person.key and not seen[person.key] then
            seen[person.key] = true
            people[#people+1] = person
            if person.key == state.compare then focus = person end
        end
    end
    if focus == me then state.compare = nil end
    local points = {}
    for _, person in ipairs(people) do
        if person ~= focus and person.count > 0 and focus.count > 0 then
            local shared = 0
            for id in pairs(person.ids) do if focus.ids[id] then shared = shared + 1 end end
            person.shared, person.total = shared, person.count + focus.count - shared
            person.x = addon.GuildGroups.LevelProximity(person.level, focus.level)
            person.y = shared / person.total
            points[#points+1] = person
        end
    end
    -- Keep the strongest overlap visible when several points occupy a few pixels.
    table.sort(points, function(a, b)
        if a.y ~= b.y then return a.y > b.y end
        if a.x ~= b.x then return a.x > b.x end
        return a.name < b.name
    end)
    local function Choose(key)
        state.compare = key ~= me.key and key or nil
    end
    local function Pick(group)
        local choices = {}
        for _, person in ipairs(group or people) do
            choices[#choices+1] = { value = person.key, checked = person == focus,
                label = person.name .. (person.current and " (you)" or ""),
                meta = (group and Summary(person) or ("Lv %d · %d active quests"):format(person.level, person.count))
                    .. " · " .. person.source }
        end
        ui.Picker("Compare with", choices, Choose)
    end
    return { focus = focus, points = points, hidden = state.hideChart, pick = Pick,
        toggle = function() state.hideChart = not state.hideChart or nil end,
        select = function(group)
            if #group == 1 then Choose(group[1].key) else Pick(group) end
        end }
end

local function Label(parent, text)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetTextColor(.74, .83, .87)
    label:SetWordWrap(false)
    label:SetText(text)
    return label
end

local function HideTip(self)
    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end

local function Hover(self)
    if not GameTooltip or (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    local group = self.group
    if group then
        GameTooltip:SetText(#group == 1 and group[1].name or (#group .. " nearby points"))
        for i = 1, math.min(5, #group) do
            local point = group[i]
            if #group > 1 then GameTooltip:AddLine(point.name, 1, .84, .40) end
            GameTooltip:AddLine(Summary(point), .91, .97, 1)
            GameTooltip:AddLine(point.source, .63, .77, .82)
        end
        GameTooltip:AddLine(#group == 1 and "Click to compare with this character." or "Click to see all and choose a character.", 1, .83, .45)
    else
        local focus = self.chart.model.focus
        GameTooltip:SetText(focus.name .. " · Lv " .. focus.level)
        GameTooltip:AddLine(focus.count .. " active quests · " .. focus.source, .8, .9, 1)
        GameTooltip:AddLine("Level proximity falls to 0% at six levels apart.", 1, 1, 1)
        GameTooltip:AddLine("Overlap is shared quests divided by all distinct quests in both logs.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function Control(chart, template, invoke, action)
    local button = CreateFrame("Button", nil, chart, template)
    button.chart = chart
    button.action = function() action(chart.model, button.group) end
    button:SetScript("OnClick", function(self) HideTip(self) invoke(self) end)
    button:SetScript("OnEnter", Hover)
    button:SetScript("OnLeave", HideTip)
    button:SetScript("OnHide", HideTip)
    return button
end

local function Build(parent, invoke)
    local chart = CreateFrame("Frame", nil, parent)
    local bg = chart:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(.045, .073, .091, 1)
    chart.toggle = Control(chart, nil, invoke, function(model) model.toggle() end)
    chart.toggle:SetPoint("TOPLEFT", 10, -3)
    chart.title = chart.toggle:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    chart.title:SetPoint("LEFT")
    chart.title:SetWordWrap(false)
    chart.picker = Control(chart, "UIPanelButtonTemplate", invoke, function(model) model.pick() end)
    chart.picker:SetPoint("TOPRIGHT", -6, -3)
    chart.plot = CreateFrame("Frame", nil, chart)
    chart.yAxis = Label(chart.plot, "Quest overlap")
    chart.yAxis:SetJustifyH("CENTER")
    chart.yAxis:SetTextColor(1, .82, 0)
    if chart.yAxis.SetRotation then
        chart.yAxis:SetRotation(math.pi / 2)
        chart.yAxis:SetPoint("CENTER", chart.plot, "LEFT", -68, 0)
        chart.inset = 85
    else
        -- Non-wrapping font strings truncate embedded line breaks on some clients.
        chart.yAxis:SetText("Quest")
        chart.yAxis:SetPoint("CENTER", chart.plot, "LEFT", -84, 7)
        local second = Label(chart.plot, "overlap")
        second:SetTextColor(1, .82, 0)
        second:SetPoint("CENTER", chart.plot, "LEFT", -84, -7)
        chart.inset = 115
    end
    chart.grid, chart.pins = {}, {}
    for i = 0, 4 do
        local v, h = chart.plot:CreateTexture(nil, "BACKGROUND"), chart.plot:CreateTexture(nil, "BACKGROUND")
        local opacity = i == 0 and .65 or i % 2 == 0 and .28 or .13
        v:SetColorTexture(.54, .78, .85, opacity)
        h:SetColorTexture(.54, .78, .85, opacity)
        local x = Label(chart.plot, Percent(i/4))
        local y = i % 2 == 0 and Label(chart.plot, Percent(i/4))
        chart.grid[i] = {v = v, h = h, x = x, y = y}
    end
    local axis = Label(chart.plot, "Level proximity")
    axis:SetPoint("TOP", chart.plot, "BOTTOM", 0, -33)
    axis:SetTextColor(1, .82, 0)
    chart.empty = Label(chart, "")
    chart.empty:SetPoint("TOP", 0, -35)
    chart.empty:SetWordWrap(true)
    return chart
end

local function MakePin(chart, invoke)
    local pin = Control(chart, nil, invoke, function(model, group) model.select(group) end)
    pin:SetSize(22, 22)
    local rim = pin:CreateTexture(nil, "BACKGROUND")
    rim:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    rim:SetSize(25, 25)
    rim:SetPoint("CENTER")
    rim:SetVertexColor(.46, .86, .88)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints()
    addon.GuildPortrait.Prepare(pin)
    pin.count = pin:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    pin.count:SetPoint("BOTTOMRIGHT", 4, -3)
    pin.label = Label(pin, "")
    pin.label:SetWidth(90)
    pin.label:SetTextColor(.92, .96, 1)
    return pin
end

-- Group close portraits without moving the anchor off its measured value.
local function Place(points, w, h)
    local groups = {}
    for _, point in ipairs(points) do
        local x, y = math.floor(point.x*w+.5), math.floor(point.y*h+.5)
        local group
        for _, other in ipairs(groups) do
            if (other.x-x)^2 + (other.y-y)^2 < 28^2 then group = other break end
        end
        if not group then
            group = {x=x, y=y}
            groups[#groups+1] = group
        end
        group[#group+1] = point
    end
    return groups
end

local function NameLabel(pin, group, groups, w)
    pin.label:Hide()
    if #group > 1 or #groups > 12 then return end
    local right = group.x < w / 2
    local center = group.x + (right and 63 or -63)
    for _, other in ipairs(groups) do
        if other ~= group and math.abs(other.y-group.y) < 22 and
            (math.abs(other.x-center) < 61 or other.center and math.abs(other.center-center) < 94) then return end
    end
    group.center = center
    pin.label:SetText(group[1].name)
    pin.label:ClearAllPoints()
    pin.label:SetJustifyH(right and "LEFT" or "RIGHT")
    pin.label:SetPoint("CENTER", pin, "CENTER", center-group.x, 0)
    pin.label:Show()
end

function Alignment.Draw(parent, model, left, top, width, available, epoch, invoke)
    local chart = parent.alignment or Build(parent, invoke)
    parent.alignment, chart.model = chart, model
    local collapsed = model.hidden or available < 280 or width < 300
    local plot = not collapsed and #model.points > 0
    local height = collapsed and 30 or plot and math.min(265, math.max(175, math.floor(available * .52))) or 70
    chart:SetPoint("TOPLEFT", left, -top)
    chart:SetSize(width, height)
    chart:Show()
    chart.toggle.epoch, chart.picker.epoch = epoch, epoch
    local buttonWidth = math.min(310, math.floor(width*.52))
    chart.picker:SetSize(buttonWidth, 24)
    chart.picker:SetText("Compare · " .. model.focus.name .. " · Lv " .. model.focus.level)
    chart.toggle:SetSize(width-buttonWidth-24, 24)
    chart.title:SetWidth(width-buttonWidth-24)
    chart.title:SetText((collapsed and "+  " or "-  ") .. "Quest overlap" ..
        (width >= 500 and ("  |cff94b5bf· " .. #model.points .. " compared|r") or ""))
    chart.plot:SetShown(plot)
    chart.empty:SetShown(not collapsed and not plot)
    if not plot then
        chart.empty:SetWidth(width-20)
        chart.empty:SetText(model.focus.count == 0 and "This character has no active quests to compare."
            or "No other active quest lists available. Guildmates can enable Share active quests in Sharing.")
    end
    local inset = chart.inset
    chart.plot:SetPoint("TOPLEFT", inset, -47)
    local w, h = math.floor(width-inset-25), height-98
    local groups = {}
    if plot then
        chart.plot:SetSize(w, h)
        for i = 0, 4 do
            local tick = chart.grid[i]
            local x, y = math.floor(w*i/4+.5), math.floor(h*i/4+.5)
            tick.v:SetSize(1, h)
            tick.v:SetPoint("BOTTOMLEFT", x, 0)
            tick.h:SetSize(w, 1)
            tick.h:SetPoint("BOTTOMLEFT", 0, y)
            tick.x:SetShown(w >= 200 or i % 2 == 0)
            tick.x:SetPoint("TOP", chart.plot, "BOTTOMLEFT", x, -17)
            if tick.y then tick.y:SetPoint("RIGHT", chart.plot, "BOTTOMLEFT", -17, y) end
        end
        groups = Place(model.points, w, h)
    end
    for i, group in ipairs(groups) do
        local pin = chart.pins[i] or MakePin(chart, invoke)
        chart.pins[i], pin.group, pin.epoch = pin, group, epoch
        pin:SetPoint("CENTER", chart.plot, "BOTTOMLEFT", group.x, group.y)
        local first = group[1]
        local unit = first.current and "player" or ui.VisibleUnit(first.guid)
        addon.GuildPortrait.Set(pin, unit, first.guid, first.classID)
        pin.count:SetText(#group > 1 and tostring(#group) or "")
        NameLabel(pin, group, groups, w)
        pin:Show()
        if GameTooltip and GameTooltip:IsOwned(pin) then Hover(pin) end
    end
    for i = #groups+1, #chart.pins do
        chart.pins[i]:Hide()
        chart.pins[i].group = nil
    end
    return height+8
end
