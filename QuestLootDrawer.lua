local _, addon = ...
local Drawer = {}
addon.QuestLootDrawer = Drawer

local WIDTH, HEIGHT, ROW = 342, 440, 20
local EMPTY = {}
local ranks = {[1] = "Elite", [2] = "Rare elite", [3] = "Boss", [4] = "Rare"}
local qualities = {[0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary"}
local rankOrder = {0, 1, 4, 2, 3}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function ReadQuality(id)
    if not C_Item then return end
    local quality
    if C_Item.GetItemQualityByID then quality = C_Item.GetItemQualityByID(id)
    elseif C_Item.GetItemInfo then quality = select(3, C_Item.GetItemInfo(id)) end
    if Readable(quality) and type(quality) == "number" and quality >= 0 then return quality end
end

local function LootColor(quality)
    if not (C_Item and C_Item.GetItemQualityColor) then return end
    local r, g, b = C_Item.GetItemQualityColor(quality)
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
        return string.format("|cff%02x%02x%02x", math.floor(r * 255 + .5),
            math.floor(g * 255 + .5), math.floor(b * 255 + .5))
    end
end

local function LootLabel(item, color)
    local prefix = item.required and "|cff91f5bf[Quest]|r " or ""
    return prefix .. (color and (color .. item.name .. "|r") or item.name)
end

local function Label(parent, font)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetJustifyH("LEFT")
    return label
end

local function Button(parent, label, width, action)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 23)
    button:SetText(label)
    button:SetScript("OnClick", action)
    return button
end

local function QuestLines(id, action)
    if action ~= "objective" or not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return EMPTY, EMPTY end
    local objectives = C_QuestLog.GetQuestObjectives(id)
    if not Readable(objectives) or type(objectives) ~= "table" then return EMPTY, EMPTY end
    local lines = {}
    for _, objective in ipairs(objectives) do
        local text, finished = objective.text, objective.finished
        if Readable(text) and type(text) == "string" and text ~= "" and Readable(finished) and not finished then
            lines[#lines + 1] = text
        end
    end
    return lines, objectives
end

local function UnitSignature(units)
    local parts = {}
    for _, unit in ipairs(units or EMPTY) do
        parts[#parts + 1] = unit.key
        local required = {}
        for id in pairs(unit.questItems) do required[#required + 1] = id end
        table.sort(required)
        parts[#parts + 1] = table.concat(required, ",")
    end
    return table.concat(parts, "/")
end

local function UnitItems(locations, unit, loot)
    local items = {}
    for id in pairs(loot or unit.questItems) do
        items[#items + 1] = { id = id, name = locations.LootItemName(id), required = unit.questItems[id] == true }
    end
    table.sort(items, function(a, b)
        if a.required ~= b.required then return a.required end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return items
end

local function UnitLabel(unit)
    local role = unit.role == "Objective" and ranks[unit.rank] or unit.role or ranks[unit.rank]
    local minimum, maximum = unit.minLevel, unit.maxLevel
    minimum = type(minimum) == "number" and minimum > 0 and minimum or nil
    maximum = type(maximum) == "number" and maximum > 0 and maximum or nil
    local levels = minimum and maximum and minimum < maximum and ("Lv " .. minimum .. "-" .. maximum)
        or (minimum or maximum) and ("Lv " .. (minimum or maximum))
    return unit.name .. (role and ("  ·  " .. role) or "") .. (levels and ("  ·  " .. levels) or "")
end

local function CreateRow(content)
    local row = CreateFrame("Button", nil, content)
    local label = Label(row, "GameFontHighlightSmall")
    label:SetPoint("LEFT", 3, 0)
    label:SetPoint("RIGHT", -3, 0)
    label:SetWordWrap(false)
    row.label = label
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(.43, .70, .66, .12)
    row:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink("item:" .. self.itemID)
        GameTooltip:Show()
    end)
    local function HideTip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    row:SetScript("OnLeave", HideTip)
    row:SetScript("OnHide", HideTip)
    return row
end

function Drawer.Attach(owner, keepVisible)
    local locations = addon.QuestieLocations
    local controller = {}
    local frame, model, dungeon, dungeonName, dungeonMap
    local questID, questName, questAction
    local models, rows = {}, {}
    local mode, left = "quest", true
    local Refresh, Render
    local itemQualities, pendingQualities, qualityColors = {}, {}, {}
    local qualityRequests, qualityRefreshQueued
    local qualityFilter, rankFilter

    local function QueueItemQuality(id)
        if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
        if not qualityRequests then
            local queue, cursor = {}, 1
            qualityRequests = queue
            local function Batch()
                if qualityRequests ~= queue then return end
                local last = math.min(cursor + 11, #queue)
                for index = cursor, last do
                    local itemID = queue[index]
                    if pendingQualities[itemID] then C_Item.RequestLoadItemDataByID(itemID) end
                end
                cursor = last + 1
                if cursor <= #queue then C_Timer.After(.05, Batch) else qualityRequests = nil end
            end
            C_Timer.After(0, Batch)
        end
        pendingQualities[id] = true
        qualityRequests[#qualityRequests + 1] = id
    end

    local function ItemQuality(id)
        if itemQualities[id] == nil then
            itemQualities[id] = ReadQuality(id) or false
            if itemQualities[id] == false then QueueItemQuality(id) end
        end
        return itemQualities[id]
    end

    local function ItemText(item)
        local quality = ItemQuality(item.id)
        if quality and qualityColors[quality] == nil then qualityColors[quality] = LootColor(quality) or false end
        return LootLabel(item, quality and qualityColors[quality])
    end

    local function MatchesQuality(quality)
        if qualityFilter == "rarePlus" then return quality and quality >= 3 end
        return qualityFilter == quality
    end

    local function ItemQualityReady(id, success)
        if not Readable(id) or type(id) ~= "number" or not Readable(success)
            or itemQualities[id] ~= false then return end
        local wasPending = pendingQualities[id]
        local quality = success ~= false and ReadQuality(id)
        pendingQualities[id], itemQualities[id] = nil, quality or false
        if qualityFilter and (quality or wasPending) then
            if not qualityRefreshQueued then
                qualityRefreshQueued = true
                C_Timer.After(.05, function()
                    qualityRefreshQueued = nil
                    if qualityFilter then Render() end
                end)
            end
            return
        end
        if not quality then return end
        -- With no quality filter only the label changes, so leave the scroll alone.
        for _, row in ipairs(rows) do
            if row:IsShown() and row.itemID == id then row.label:SetText(ItemText(row.lootItem)) end
        end
    end

    local function RarityMenu(button)
        MenuUtil.CreateContextMenu(button, function(_, menu)
            local function Apply(key, value)
                if key == "quality" then qualityFilter = value else rankFilter = value end
                frame.rarity:SetText(qualityFilter and rankFilter and "Rarity · 2"
                    or (qualityFilter or rankFilter) and "Rarity · 1" or "Rarity")
                for _, entry in pairs(models) do entry.filteredExpanded = nil end
                frame.scroll:SetVerticalScroll(0)
                Render()
            end
            local function Quality(label, value)
                menu:CreateRadio(label, function() return qualityFilter == value end, function() Apply("quality", value) end)
            end
            local function Rank(label, value)
                menu:CreateRadio(label, function() return rankFilter == value end, function() Apply("rank", value) end)
            end
            menu:CreateTitle("Item quality")
            Quality("All item qualities")
            Quality("Rare or better", "rarePlus")
            for id = 0, #qualities do
                Quality(_G["ITEM_QUALITY" .. id .. "_DESC"] or qualities[id], id)
            end
            menu:CreateDivider()
            menu:CreateTitle("Creature rank")
            Rank("All creature ranks")
            for _, rank in ipairs(rankOrder) do Rank(ranks[rank] or "Normal", rank) end
        end)
    end

    local function Anchors(offset)
        if not frame then return end
        local edge, attach = left and "TOPRIGHT" or "TOPLEFT", left and "TOPLEFT" or "TOPRIGHT"
        local sign = left and -1 or 1
        frame:ClearAllPoints()
        frame:SetPoint(edge, owner, attach, sign * (4 - (offset or 0)), -33)
    end

    function controller.Place(_)
        local x, right = owner:GetLeft(), owner:GetRight()
        local uiLeft, uiRight = UIParent:GetLeft(), UIParent:GetRight()
        if x and right and uiLeft and uiRight then
            left = x - uiLeft >= WIDTH + 8 or x - uiLeft >= uiRight - right
        end
        Anchors()
    end

    function controller.IsMouseOver(_)
        return frame and frame:IsShown() and frame:IsMouseOver()
    end

    local function SelectMode(selected)
        if selected == "dungeon" and not dungeon or mode == selected then return end
        mode = selected
        frame.search:SetText("")
        frame.scroll:SetVerticalScroll(0)
        Refresh()
    end

    Render = function()
        if not frame or not frame:IsShown() or not model then return end
        frame.title:SetText(model.title)
        frame.quest:SetEnabled(mode ~= "quest")
        frame.dungeon:SetEnabled(mode ~= "dungeon")
        frame.dungeon:SetShown(dungeon ~= nil)
        frame.footer:SetText(model.available and "Recorded loot · not a guaranteed or complete loot table" or "")
        local query = (frame.search:GetText() or ""):lower():match("^%s*(.-)%s*$")
        frame.hint:SetShown(query == "")
        local used, height = 0, 2
        local function Line(text, style, inset, action, item, wrap)
            used = used + 1
            local row = rows[used]
            if not row then row = CreateRow(frame.content) rows[used] = row end
            local itemID = item and item.id
            if GameTooltip:IsOwned(row) and row.itemID ~= itemID then GameTooltip:Hide() end
            row.itemID, row.lootItem = itemID, item
            row:SetScript("OnClick", action)
            row:EnableMouse(action ~= nil or itemID ~= nil)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", inset or 0, -height)
            row:SetPoint("TOPRIGHT", frame.content, "TOPRIGHT", 0, -height)
            row.label:SetWordWrap(wrap == true)
            row.label:SetText(item and ItemText(item) or text)
            if style == "heading" then row.label:SetTextColor(.96, .80, .45)
            elseif style == "muted" then row.label:SetTextColor(.68, .77, .78)
            else row.label:SetTextColor(.93, .95, .95) end
            local rowHeight = wrap and math.max(ROW, row.label:GetStringHeight() + 5) or ROW
            row:SetHeight(rowHeight)
            row:Show()
            height = height + rowHeight
        end
        if #model.lines > 0 and query == "" then
            Line("Remaining objectives", "heading")
            for _, line in ipairs(model.lines) do Line(line, "muted", 5, nil, nil, true) end
            height = height + 5
        end
        local notice = model.notice or (model.loading and "Looking up recorded drops…")
        if notice then Line(notice, "muted", 0, nil, nil, true) end
        local hits, waiting = 0, false
        local expansion = (qualityFilter or rankFilter) and "filteredExpanded" or "expanded"
        for _, unit in ipairs(model.units or EMPTY) do
            if rankFilter == nil or (unit.kind == 1 and unit.rank == rankFilter) then
                local items = unit.items or EMPTY
                local nameMatch = query == "" or unit.name:lower():find(query, 1, true)
                local matches = 0
                if qualityFilter or not nameMatch then
                    for _, item in ipairs(items) do
                        if nameMatch or item.name:lower():find(query, 1, true) then
                            if not qualityFilter or MatchesQuality(ItemQuality(item.id)) then matches = matches + 1
                            elseif pendingQualities[item.id] then waiting = true end
                            if not qualityFilter then break end
                        end
                    end
                end
                if matches > 0 or (not qualityFilter and nameMatch) then
                    hits = hits + 1
                    if expansion == "filteredExpanded" and model[expansion] == nil and unit.searchLoot then
                        model[expansion] = unit.key
                    end
                    local expanded = model[expansion] == unit.key or (not nameMatch and matches > 0)
                    local switch
                    if unit.searchLoot then
                        switch = function()
                            model[expansion] = model[expansion] ~= unit.key and unit.key or false
                            Render()
                        end
                    end
                    local count = qualityFilter and ("  ·  " .. matches .. (matches == 1 and " drop" or " drops")) or ""
                    Line((switch and (expanded and "-  " or "+  ") or "") .. UnitLabel(unit) .. count, "heading", 0, switch)
                    if expanded and unit.searchLoot then
                        if #items == 0 then
                            if not model.loading then
                                Line(model.lootAvailable == false and "Loot data unavailable."
                                    or "No drops recorded for this unit.", "muted", 16)
                            end
                        else
                            for _, item in ipairs(items) do
                                if (nameMatch or item.name:lower():find(query, 1, true))
                                    and (not qualityFilter or MatchesQuality(itemQualities[item.id])) then
                                    Line(nil, nil, 16, nil, item)
                                end
                            end
                        end
                    end
                end
            end
        end
        if waiting then frame.footer:SetText("Checking item quality…") end
        if hits == 0 and (qualityFilter or rankFilter or query ~= "") and not model.loading and not model.notice then
            Line(waiting and "Checking item quality…" or "No matching creatures or drops.", "muted")
        end
        local viewHeight = frame.scroll:GetHeight()
        frame.content:SetHeight(math.max(viewHeight, height))
        frame.scroll:SetVerticalScroll(math.min(frame.scroll:GetVerticalScroll(), math.max(0, height - viewHeight)))
        for i = used + 1, #rows do rows[i]:Hide() end
    end

    local function StartDrops(entry)
        if not entry.units or #entry.units == 0 then return end
        for _, unit in ipairs(entry.units) do unit.items = UnitItems(locations, unit) end
        if entry.expanded == nil then
            for _, unit in ipairs(entry.units) do
                if unit.searchLoot then entry.expanded = unit.key break end
            end
        end
        local function Active() return frame:IsShown() and model == entry end
        entry.loading = true
        if not locations.ScanUnitDrops(entry.units, Active, function(loot)
            if not Active() then return end
            for _, unit in ipairs(entry.units) do unit.items = UnitItems(locations, unit, loot[unit.key]) end
            entry.loading, entry.lootAvailable = false, true
            Render()
        end) then
            entry.loading, entry.lootAvailable = false, false
        end
    end

    local function Use(entry)
        if model and model ~= entry and model.loading then
            models[model.mode] = nil -- Its scheduled scan will see that it is no longer current.
        end
        model, models[entry.mode] = entry, entry
    end

    Refresh = function()
        if not frame or not frame:IsShown() then return end
        local cached = models[mode]
        if mode == "dungeon" then
            if cached and cached.key == dungeon then Use(cached); Render(); return end
            local entry = {mode=mode, key=dungeon, title=dungeonName, lines=EMPTY, loading=true,
                notice="Finding creatures recorded in this dungeon…"}
            Use(entry)
            local function Active() return frame:IsShown() and model == entry end
            if not locations.ScanDungeonLootUnits(dungeon, dungeonMap, Active, function(units)
                if not Active() then return end
                entry.loading, entry.available, entry.units = false, true, units
                entry.notice = #units == 0 and "No creatures are mapped to this dungeon in QuestieDB." or nil
                StartDrops(entry)
                Render()
            end) then
                entry.loading, entry.notice = false, "Dungeon creatures and loot require QuestieDB for Forever."
            end
        else
            local lines, native = EMPTY, EMPTY
            if questID then lines, native = QuestLines(questID, questAction) end
            local units = questID and locations.QuestLootUnits(questID, questAction, native)
            local key = questID and (questID .. "/" .. questAction .. "/" .. UnitSignature(units))
            if not cached or cached.key ~= key then
                local entry = {mode=mode, key=key, title=questName or "No current quest", lines=lines,
                    units=units, available=units ~= nil}
                if not questID then entry.notice = "Choose or resume a route to see its next quest here."
                elseif not units then entry.notice = "Creature and drop details require QuestieDB for Forever."
                elseif #units == 0 then entry.notice = "No creatures or objects are recorded for this quest step." end
                Use(entry)
                StartDrops(entry)
            else
                cached.title, cached.lines = questName or "No current quest", lines
                Use(cached)
            end
        end
        Render()
    end

    local function UpdateDungeon(onOpen)
        local key = locations.CurrentDungeon()
        local map = key and C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        map = Readable(map) and type(map) == "number" and map or nil
        if key == dungeon and map and (not dungeonMap or (key and key:match("^instance:"))) and dungeonMap ~= map then
            models.dungeon = nil
        end
        dungeonMap = map or (key == dungeon and dungeonMap) or nil
        if key ~= dungeon or onOpen then
            dungeon, dungeonName = key, locations.DungeonLabel(key)
            mode = key and "dungeon" or "quest"
            if frame then frame.search:SetText(""); frame.scroll:SetVerticalScroll(0) end
        end
    end

    local function Build()
        frame = CreateFrame("Frame", "QuestLoomLootDrawer", owner, "BackdropTemplate")
        frame:Hide()
        frame:SetSize(WIDTH, math.min(HEIGHT, UIParent:GetHeight() - 30))
        frame:SetClampedToScreen(true)
        frame:EnableMouse(true)
        frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8"})
        frame:SetBackdropColor(.037, .060, .073, .97)
        local accent = frame:CreateTexture(nil, "ARTWORK")
        accent:SetPoint("TOPLEFT"); accent:SetPoint("TOPRIGHT"); accent:SetHeight(2)
        accent:SetColorTexture(.54, .84, .82, 1)
        frame.title = Label(frame, "GameFontNormalLarge")
        frame.title:SetPoint("TOPLEFT", 12, -12)
        frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -12)
        frame.title:SetWordWrap(false)
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -3, -3)
        close:SetScript("OnClick", function() controller:Close() end)
        frame.quest = Button(frame, "Current quest", 104, function() SelectMode("quest") end)
        frame.quest:SetPoint("TOPLEFT", 10, -39)
        frame.dungeon = Button(frame, "Dungeon", 78, function() SelectMode("dungeon") end)
        frame.dungeon:SetPoint("LEFT", frame.quest, "RIGHT", 5, 0)
        frame.rarity = Button(frame, "Rarity", 105, RarityMenu)
        frame.rarity:SetPoint("TOPRIGHT", -12, -39)
        local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        frame.search = search
        search:SetPoint("TOPLEFT", 13, -69)
        search:SetPoint("TOPRIGHT", -13, -69)
        search:SetHeight(23)
        search:SetAutoFocus(false)
        search:SetMaxLetters(80)
        frame.hint = Label(search, "GameFontDisableSmall")
        frame.hint:SetPoint("LEFT", 7, 0)
        frame.hint:SetText("Filter creatures, objects or drops")
        search:SetScript("OnTextChanged", function(_, user)
            if user then
                if model then model.filteredExpanded = nil end
                frame.scroll:SetVerticalScroll(0)
                Render()
            end
        end)
        search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        frame.scroll = scroll
        scroll:SetPoint("TOPLEFT", 10, -100)
        scroll:SetPoint("BOTTOMRIGHT", -31, 27)
        frame.content = CreateFrame("Frame", nil, scroll)
        frame.content:SetSize(WIDTH - 41, 1)
        scroll:SetScrollChild(frame.content)
        frame.footer = Label(frame, "GameFontDisableSmall")
        frame.footer:SetPoint("BOTTOMLEFT", 12, 10)
        frame:SetScript("OnHide", function(self)
            self:SetScript("OnUpdate", nil)
            self:UnregisterAllEvents()
            if model and model.loading then models[model.mode] = nil end
            model = nil
            qualityRequests, pendingQualities = nil, {}
            for id, quality in pairs(itemQualities) do if quality == false then itemQualities[id] = nil end end
        end)
        frame:SetScript("OnEvent", function(_, event, name, success)
            if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
                ItemQualityReady(name, success)
                return
            end
            if event == "ADDON_LOADED" and name ~= "QuestieDB" then return end
            if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
                UpdateDungeon()
                if mode == "dungeon" and model and model.key == dungeon and models.dungeon == model then return end
            elseif event == "ADDON_LOADED" then
                models = {}
            elseif mode == "dungeon" then return end
            Refresh()
        end)
    end

    function controller.SetQuest(_, id, title, action)
        if not id then title, action = nil, nil end
        if questID == id and questName == title and questAction == action then return end
        if questID ~= id and frame and mode == "quest" then
            frame.search:SetText("")
            frame.scroll:SetVerticalScroll(0)
        end
        questID, questName, questAction = id, title, action
        if mode == "quest" then Refresh() end
    end

    function controller.Close(_)
        if frame then frame:Hide() end
    end

    function controller:Toggle()
        if frame and frame:IsShown() then self:Close() return end
        if not frame then Build() end
        UpdateDungeon(true)
        controller:Place()
        frame:Show()
        keepVisible()
        local elapsed = 0
        Anchors(19)
        frame:SetScript("OnUpdate", function(drawerFrame, dt)
            elapsed = elapsed + dt
            local fraction = math.max(0, 1 - elapsed / .16)
            Anchors(19 * fraction * fraction)
            if fraction == 0 then drawerFrame:SetScript("OnUpdate", nil) end
        end)
        for _, event in ipairs({"ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
            "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT", "QUEST_TURNED_IN", "QUEST_REMOVED",
            "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED"}) do
            pcall(frame.RegisterEvent, frame, event)
        end
        Refresh()
    end
    return controller
end
