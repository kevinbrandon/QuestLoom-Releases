local _, addon = ...
local Drawer = {}
addon.QuestLootDrawer = Drawer

local WIDTH, HEIGHT, ROW = 342, 440, 20
local RATE_WIDTH = 66
local EMPTY = {}
local ranks = {[1] = "Elite", [2] = "Rare elite", [3] = "Boss", [4] = "Rare"}
local qualities = {[0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary"}
local rankOrder = {0, 1, 4, 2, 3}
local liveRanks = {elite = 1, rareelite = 2, worldboss = 3, rare = 4}
local nearbyEvents = {
    NAME_PLATE_UNIT_ADDED = true, NAME_PLATE_UNIT_REMOVED = true,
    PLAYER_TARGET_CHANGED = true, UPDATE_MOUSEOVER_UNIT = true, PLAYER_REGEN_ENABLED = true,
}

local function Set(...)
    local result = {}
    for index = 1, select("#", ...) do result[select(index, ...)] = true end
    return result
end

-- Show the armor a class normally wears, including the higher armor
-- proficiency it can train later. Weapon choices use Forever's proficiencies.
-- https://forevermastery.com/en/guides/wow-forever-weapon-masters
local classOrder = {"WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"}
local classRules = {
    WARRIOR = {name="Warrior", armor=Set(3,4,6), weapons=Set(0,1,2,3,4,5,6,7,8,10,13,15,16,18)},
    PALADIN = {name="Paladin", armor=Set(3,4,6,7), weapons=Set(0,1,4,5,6,7,8)},
    HUNTER = {name="Hunter", armor=Set(2,3), weapons=Set(0,1,2,3,6,7,8,10,13,15,16,18)},
    ROGUE = {name="Rogue", armor=Set(2), weapons=Set(0,2,3,4,7,13,15,16,18)},
    PRIEST = {name="Priest", armor=Set(1), weapons=Set(4,10,15,19)},
    SHAMAN = {name="Shaman", armor=Set(2,3,6,9), weapons=Set(0,1,4,5,10,13,15)},
    MAGE = {name="Mage", armor=Set(1), weapons=Set(7,10,15,19)},
    WARLOCK = {name="Warlock", armor=Set(1), weapons=Set(7,10,15,19)},
    DRUID = {name="Druid", armor=Set(2,8), weapons=Set(4,5,6,10,13,15)},
}
local weaponTypes = Set(0,1,2,3,4,5,6,7,8,10,13,15,16,18,19)
local armorTypes = Set(1,2,3,4,6,7,8,9)

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function ClassName(token)
    return (_G.LOCALIZED_CLASS_NAMES_MALE or EMPTY)[token] or classRules[token].name
end

-- 0 = non-gear, 1 = universal gear, 10+ = weapon, 40+ = armor.
-- Unknown item data stays visible until the client identifies the item.
local function ReadGearType(id)
    if not C_Item then return end
    local slot, kind, subtype
    if C_Item.GetItemInfoInstant then
        local _, _, _, equip, _, category, subcategory = C_Item.GetItemInfoInstant(id)
        slot, kind, subtype = equip, category, subcategory
    elseif C_Item.GetItemInfo then
        local _, _, _, _, _, _, _, _, equip, _, _, category, subcategory = C_Item.GetItemInfo(id)
        slot, kind, subtype = equip, category, subcategory
    end
    if not Readable(kind) or type(kind) ~= "number" then return end
    if (kind == 2 or kind == 4) and (not Readable(subtype) or type(subtype) ~= "number") then return end
    if kind == 2 then return weaponTypes[subtype] and 10 + subtype or 1 end
    if kind == 4 then
        if not Readable(slot) or type(slot) ~= "string" then return end
        if slot == "INVTYPE_CLOAK" or slot == "INVTYPE_BODY" or slot == "INVTYPE_TABARD" then return 1 end
        return armorTypes[subtype] and 40 + subtype or 1
    end
    return 0
end

local function ReadClassLimit(id)
    local format = _G.ITEM_CLASSES_ALLOWED
    if type(format) ~= "string" or not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return true end
    local prefix, suffix = format:match("^(.-)%%s(.*)$")
    if not prefix then prefix, suffix = format:match("^(.-)%%1%$s(.*)$") end
    if not prefix then return true end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    local lines = ok and Readable(data) and type(data) == "table" and data.lines
    if not Readable(lines) or type(lines) ~= "table" or #lines == 0 then return end
    local femaleNames = _G.LOCALIZED_CLASS_NAMES_FEMALE or EMPTY
    for _, line in ipairs(lines) do
        local value, args
        if Readable(line) and type(line) == "table" then value, args = line.leftText, line.args end
        if Readable(value) and value == nil and Readable(args) and type(args) == "table" then
            for _, arg in ipairs(args) do
                if Readable(arg) and type(arg) == "table" and Readable(arg.field) and arg.field == "leftText" then
                    value = arg.stringVal
                    break
                end
            end
        end
        if Readable(value) and type(value) == "string" then
            value = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if value:sub(1, #prefix) == prefix and (suffix == "" or value:sub(-#suffix) == suffix) then
                local names = {}
                local list = value:sub(#prefix + 1, #value - #suffix):gsub("、", ","):gsub("，", ",")
                for name in list:gmatch("[^,]+") do names[name:match("^%s*(.-)%s*$")] = true end
                local allowed = {}
                for _, token in ipairs(classOrder) do
                    if names[ClassName(token)] or names[femaleNames[token]] then allowed[token] = true end
                end
                -- Leave unknown formats alone instead of hiding a valid drop.
                if next(allowed) then return allowed end
            end
        end
    end
    return true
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

local function NearbyUnits(locations, catalog)
    if not (UnitClassification and (UnitCreatureID or UnitGUID)) then return EMPTY, EMPTY end
    local units, seen = {}, {}
    local function Add(token)
        if not Readable(token) or type(token) ~= "string" then return end
        local classification = UnitClassification(token)
        local rank = Readable(classification) and liveRanks[classification]
        if not rank then return end
        local id = UnitCreatureID and UnitCreatureID(token)
        if not Readable(id) then return end
        if (not id or id == 0) and UnitGUID then
            local guid = UnitGUID(token)
            if not Readable(guid) or type(guid) ~= "string" or guid:sub(1, 9) ~= "Creature-" then return end
            local giver = locations.GiverKey(guid)
            id = giver and tonumber(giver:match("^1:(%d+)$"))
        end
        if type(id) ~= "number" or id <= 0 then return end
        local key = "npc:" .. id
        if seen[key] then return end
        local visible = not UnitIsVisible or UnitIsVisible(token)
        local reaction = UnitReaction and UnitReaction(token, "player")
        if not Readable(visible) or not visible or not Readable(reaction)
            or (type(reaction) == "number" and reaction > 4) then return end
        local unit = catalog[id]
        if not unit then
            local name = UnitName and UnitName(token)
            local level = UnitLevel and UnitLevel(token)
            name = Readable(name) and type(name) == "string" and name ~= "" and name or nil
            level = Readable(level) and type(level) == "number" and level > 0 and level or nil
            unit = locations.ObservedLootUnit(id, name, rank, level)
            catalog[id] = unit
        end
        seen[key], units[#units + 1] = true, unit
    end
    Add("target")
    Add("mouseover")
    local plates = C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlates()
    if Readable(plates) and type(plates) == "table" then
        for _, plate in ipairs(plates) do
            if Readable(plate) and (not plate.IsForbidden or not plate:IsForbidden()) then
                local token = plate.GetUnit and plate:GetUnit()
                if Readable(token) and not token then token = plate.namePlateUnitToken end
                if Readable(token) and not token then token = plate.unitToken end
                Add(token)
            end
        end
    end
    return units, seen
end

local function ChanceText(chance)
    if chance == nil then return end
    local percent = chance * 100
    if percent > 0 and percent < .01 then return "<0.01%" end
    if percent < 100 and percent > 99.99 then return ">99.99%" end
    return (string.format("%.2f", percent):gsub("%.?0+$", "")) .. "%"
end

local function UnitItems(locations, unit, loot)
    local items = {}
    local source = "From " .. unit.name
    for id, rate in pairs(loot or unit.questItems) do
        local item = type(rate) == "table" and rate or {}
        item.id, item.name, item.source = id, locations.LootItemName(id), source
        item.required, item.chanceLabel = unit.questItems[id] == true, ChanceText(item.chance)
        items[#items + 1] = item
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
    row.lootLayout, row.rate = false, false
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(.43, .70, .66, .12)
    row:SetScript("OnEnter", function(self)
        local item = self.lootItem
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink("item:" .. item.id)
        GameTooltip:AddLine(item.source, .68, .77, .78, true)
        local rate = item.chanceLabel and ((item.classic and "Classic reference · " or "Recorded chance · ") .. item.chanceLabel)
            or "Drop chance not recorded"
        GameTooltip:AddLine(rate, .68, .77, .78, true)
        GameTooltip:Show()
    end)
    local function HideTip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    row:SetScript("OnLeave", HideTip)
    row:SetScript("OnHide", HideTip)
    if addon.GuildLootView then
        row:SetScript("OnMouseUp", function(self, button)
            local item = self.lootItem
            if not item then return end
            if button == "RightButton" then addon.GuildLootView.Show("item:" .. item.id, true, self.guildDungeon)
            elseif _G.IsShiftKeyDown and _G.IsShiftKeyDown() then addon.GuildLootView.InsertLink("item:" .. item.id, true, self.guildDungeon) end
        end)
    end
    return row
end

local function LayoutLootRow(row, item)
    if item then
        if not row.rate then
            row.rate = Label(row, "GameFontHighlightSmall")
            row.rate:SetJustifyH("RIGHT")
            row.rate:SetPoint("RIGHT", -3, 0)
        end
        if not row.lootLayout then
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", 3, 0)
            row.label:SetPoint("RIGHT", -RATE_WIDTH, 0)
            row.rate:Show()
            row.lootLayout = true
        end
        row.rate:SetText(item.chanceLabel or "—")
        if item.chanceLabel then row.rate:SetTextColor(.93, .95, .95)
        else row.rate:SetTextColor(.68, .77, .78) end
    elseif row.lootLayout then
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", 3, 0)
        row.label:SetPoint("RIGHT", -3, 0)
        row.rate:Hide()
        row.lootLayout = false
    end
end

function Drawer.Attach(owner, keepVisible, options)
    local locations = addon.QuestieLocations
    local controller = {}
    local frame, model, dungeon, dungeonName, dungeonMap, areaMap, areaName
    local questID, questName, questAction
    local models, rows = {}, {}
    local nearby, nearbyCatalog = {units = EMPTY}, {}
    local nearbyScan, nearbyRefresh
    local mode, left = "area", true
    local Refresh, Render, LoadNearbyDrops
    local itemQualities, pendingData, qualityColors = {}, {}, {}
    local gearTypes, classLimits = {}, {}
    local dataQueue, filterRefreshQueued
    local qualityFilter, rankFilter
    local classChoice = options and options.lootClassFilter
    if classChoice ~= "all" and not classRules[classChoice] then classChoice = "player" end
    local playerClass, playerClassName, classFilter

    local function RefreshFilteredSoon()
        if filterRefreshQueued then return end
        filterRefreshQueued = true
        C_Timer.After(.05, function()
            filterRefreshQueued = nil
            if qualityFilter or classFilter then Render() end
        end)
    end

    local function ResolveClassLimit(id)
        if classLimits[id] ~= false then return end
        local limit = ReadClassLimit(id)
        if limit then classLimits[id] = limit end
        return type(limit) == "table"
    end

    local function QueueItemData(id)
        if pendingData[id] then return end
        if not dataQueue then
            local queue, cursor = {}, 1
            dataQueue = queue
            local function Batch()
                if dataQueue ~= queue then return end
                local last = math.min(cursor + 11, #queue)
                for index = cursor, last do
                    local itemID = queue[index]
                    if pendingData[itemID] then
                        if ResolveClassLimit(itemID) and classFilter then RefreshFilteredSoon() end
                        if (itemQualities[itemID] == false or gearTypes[itemID] == false or classLimits[itemID] == false)
                            and C_Item and C_Item.RequestLoadItemDataByID then
                            C_Item.RequestLoadItemDataByID(itemID)
                        else
                            pendingData[itemID] = nil
                        end
                    end
                end
                cursor = last + 1
                if cursor <= #queue then C_Timer.After(.05, Batch) else dataQueue = nil end
            end
            C_Timer.After(0, Batch)
        end
        pendingData[id] = true
        dataQueue[#dataQueue + 1] = id
    end

    local function ItemQuality(id)
        if itemQualities[id] == nil then
            itemQualities[id] = ReadQuality(id) or false
            if itemQualities[id] == false and C_Item and C_Item.RequestLoadItemDataByID then QueueItemData(id) end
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

    local function MatchesClass(item)
        if not classFilter or item.required then return true end
        local id, rule = item.id, classRules[classFilter]
        local kind = gearTypes[id]
        if kind == nil then
            kind = ReadGearType(id) or false
            gearTypes[id] = kind
            if not kind and C_Item and C_Item.RequestLoadItemDataByID then QueueItemData(id) end
        end
        if kind and ((kind >= 40 and not rule.armor[kind - 40])
            or (kind >= 10 and kind < 40 and not rule.weapons[kind - 10])) then
            return false
        end
        local limits = classLimits[id]
        if limits == nil and _G.ITEM_CLASSES_ALLOWED and C_TooltipInfo and C_TooltipInfo.GetItemByID then
            classLimits[id] = false
            QueueItemData(id)
        end
        return type(limits) ~= "table" or limits[classFilter] == true
    end

    local function ItemDataReady(id, success)
        if not Readable(id) or type(id) ~= "number" or not Readable(success) then return end
        local needsQuality, needsType = itemQualities[id] == false, gearTypes[id] == false
        if not (needsQuality or needsType or classLimits[id] == false) then return end
        local wasPending = pendingData[id]
        pendingData[id] = nil
        local quality, kind, restricted
        if success ~= false then
            if needsQuality then
                quality = ReadQuality(id)
                itemQualities[id] = quality or false
            end
            if needsType then
                kind = ReadGearType(id)
                gearTypes[id] = kind or false
            end
            restricted = ResolveClassLimit(id)
        end
        if (qualityFilter and needsQuality and (quality or wasPending)) or (classFilter and (kind or restricted)) then
            RefreshFilteredSoon()
            return
        end
        if not quality then return end
        -- With no quality filter only the label changes, so leave the scroll alone.
        for _, row in ipairs(rows) do
            if row:IsShown() and row.itemID == id then row.label:SetText(ItemText(row.lootItem)) end
        end
    end

    local function FilterChanged()
        for _, entry in pairs(models) do entry.filteredExpanded = nil end
        nearby.filteredExpanded = nil
        frame.scroll:SetVerticalScroll(0)
        Render()
    end

    local function UpdateClassFilter()
        if UnitClass then
            local name, token = UnitClass("player")
            playerClassName = Readable(name) and type(name) == "string" and name or nil
            playerClass = Readable(token) and type(token) == "string" and token or nil
        end
        local selected = classChoice == "player" and playerClass or classChoice
        classFilter = classRules[selected] and selected or nil
        local name = classFilter and (classChoice == "player" and playerClassName or ClassName(classFilter))
        frame.classPicker:SetText(name and ("Class · " .. name) or "All classes")
    end

    local function ClassMenu(button)
        MenuUtil.CreateContextMenu(button, function(_, menu)
            local function Choose(label, value)
                menu:CreateRadio(label, function() return classChoice == value end, function()
                    classChoice = value
                    if options then options.lootClassFilter = value ~= "player" and value or nil end
                    UpdateClassFilter()
                    FilterChanged()
                end)
            end
            menu:CreateTitle("Loot class")
            Choose(playerClassName and ("My class (" .. playerClassName .. ")") or "My class", "player")
            Choose("All classes", "all")
            menu:CreateDivider()
            for _, token in ipairs(classOrder) do
                if token ~= playerClass then Choose(ClassName(token), token) end
            end
        end)
    end

    local function RarityMenu(button)
        MenuUtil.CreateContextMenu(button, function(_, menu)
            local function Apply(key, value)
                if key == "quality" then qualityFilter = value else rankFilter = value end
                frame.rarity:SetText(qualityFilter and rankFilter and "Rarity · 2"
                    or (qualityFilter or rankFilter) and "Rarity · 1" or "Rarity")
                FilterChanged()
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
        frame.area:SetEnabled(mode ~= "area")
        frame.area:SetShown(dungeon == nil)
        frame.dungeon:SetEnabled(mode ~= "dungeon")
        frame.dungeon:SetShown(dungeon ~= nil)
        local showNearby = not dungeon and #nearby.units > 0
        frame.footer:SetText((model.available or showNearby) and "Estimated drop rates · — means unrecorded" or "")
        local query = (frame.search:GetText() or ""):lower():match("^%s*(.-)%s*$")
        frame.hint:SetShown(query == "")
        local used, height = 0, 2
        local function Line(text, style, inset, action, item, wrap)
            used = used + 1
            local row = rows[used]
            if not row then row = CreateRow(frame.content) rows[used] = row end
            local itemID = item and item.id
            if GameTooltip:IsOwned(row) and row.lootItem ~= item then GameTooltip:Hide() end
            row.itemID, row.lootItem = itemID, item
            row.guildDungeon = mode == "dungeon" and dungeon or nil
            row:SetScript("OnClick", action)
            row:EnableMouse(action ~= nil or itemID ~= nil)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", inset or 0, -height)
            row:SetPoint("TOPRIGHT", frame.content, "TOPRIGHT", 0, -height)
            LayoutLootRow(row, item)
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
        local loading = model.loading or (showNearby and nearbyScan ~= nil)
        local notice = model.notice or (loading and "Looking up recorded drops…")
        if notice then Line(notice, "muted", 0, nil, nil, true) end
        local hits, waiting = 0, false
        local areaClassFilter = mode == "area" and classFilter
        local expansion = (qualityFilter or rankFilter) and "filteredExpanded" or "expanded"
        local function Match(item, nameMatch)
            if (not nameMatch and not item.name:lower():find(query, 1, true)) or not MatchesClass(item) then return false end
            if not qualityFilter or MatchesQuality(ItemQuality(item.id)) then return true end
            if pendingData[item.id] then waiting = true end
        end
        local function UnitLines(entry, section, exclude)
            local filterSources = qualityFilter or (areaClassFilter and entry == model)
            for _, unit in ipairs(entry.units or EMPTY) do
                if (not exclude or not exclude[unit.key])
                    and (rankFilter == nil or (unit.kind == 1 and unit.rank == rankFilter)) then
                    local items = unit.items or EMPTY
                    local nameMatch = query == "" or unit.name:lower():find(query, 1, true)
                    local matches = 0
                    if filterSources or not nameMatch then
                        for _, item in ipairs(items) do
                            if Match(item, nameMatch) then
                                matches = matches + 1
                                if not qualityFilter then break end
                            end
                        end
                    end
                    if matches > 0 or (not filterSources and nameMatch) then
                        if section then
                            Line(section, "heading")
                            section = nil
                        end
                        hits = hits + 1
                        if (entry == nearby or expansion == "filteredExpanded") and entry[expansion] == nil
                            and unit.searchLoot then
                            entry[expansion] = unit.key
                        end
                        local expanded = entry[expansion] == unit.key or (not nameMatch and matches > 0)
                        local switch
                        if unit.searchLoot then
                            switch = function()
                                entry[expansion] = entry[expansion] ~= unit.key and unit.key or false
                                Render()
                            end
                        end
                        local count = qualityFilter and ("  ·  " .. matches .. (matches == 1 and " drop" or " drops")) or ""
                        local prefix = switch and (expanded and "-  " or "+  ") or ""
                        Line(prefix .. UnitLabel(unit) .. count, "heading", 0, switch)
                        if expanded and unit.searchLoot then
                            if #items == 0 then
                                if not entry.loading and (entry ~= nearby or unit.items) then
                                    local unavailable = entry.lootAvailable == false or unit.lootAvailable == false
                                    Line(unavailable and "Loot data unavailable." or "No drops recorded for this unit.", "muted", 16)
                                end
                            else
                                local before = used
                                for _, item in ipairs(items) do
                                    if Match(item, nameMatch) then Line(nil, nil, 16, nil, item) end
                                end
                                if used == before and classFilter then
                                    Line("No recorded drops match this class.", "muted", 16)
                                end
                            end
                        end
                    end
                end
            end
        end
        if showNearby then
            UnitLines(nearby, "Nearby rares and elites", model.unitKeys)
        end
        UnitLines(model, hits > 0 and (mode == "area" and "Area sources" or "Quest sources"))
        if waiting then frame.footer:SetText("Checking item quality…") end
        if hits == 0 and (qualityFilter or rankFilter or areaClassFilter or query ~= "") and not loading and not model.notice then
            Line(waiting and "Checking item quality…" or "No matching creatures or drops.", "muted")
        end
        local viewHeight = frame.scroll:GetHeight()
        frame.content:SetHeight(math.max(viewHeight, height))
        frame.scroll:SetVerticalScroll(math.min(frame.scroll:GetVerticalScroll(), math.max(0, height - viewHeight)))
        for i = used + 1, #rows do rows[i]:Hide() end
    end

    local function StartDrops(entry)
        local units = entry.units
        if not units or #units == 0 then return end
        local area = entry.mode == "area"
        entry.unitKeys = {}
        for _, unit in ipairs(units) do
            entry.unitKeys[unit.key] = true
            if not area then
                unit.items = UnitItems(locations, unit)
                if entry.expanded == nil and unit.searchLoot then entry.expanded = unit.key end
            end
        end
        if area then entry.units = EMPTY end
        local function Active() return frame:IsShown() and model == entry end
        entry.loading = true
        if not locations.ScanUnitDrops(units, Active, function(loot)
            if not Active() then return end
            if area then
                local sources, keys = {}, {}
                for _, unit in ipairs(units) do
                    local items = loot[unit.key]
                    if items and next(items) then
                        unit.items = UnitItems(locations, unit, items)
                        sources[#sources + 1], keys[unit.key] = unit, true
                    end
                end
                entry.units, entry.unitKeys = sources, keys
                if #sources == 0 then entry.notice = "No drops are recorded for this area."
                else entry.expanded = sources[1].key end
            else
                for _, unit in ipairs(units) do unit.items = UnitItems(locations, unit, loot[unit.key]) end
            end
            entry.loading, entry.lootAvailable = false, true
            if area then LoadNearbyDrops() end
            Render()
        end) then
            entry.loading, entry.lootAvailable = false, false
            if area then
                entry.notice = "Recorded loot is unavailable for this area."
                entry.unitKeys = nil
                LoadNearbyDrops()
            end
        end
    end

    LoadNearbyDrops = function()
        if nearbyScan or #nearby.units == 0 then return end
        local questSources = model and model.unitKeys or EMPTY
        local missing = {}
        for _, unit in ipairs(nearby.units) do
            if not unit.items and not questSources[unit.key] then missing[#missing + 1] = unit end
        end
        if #missing == 0 then return end
        nearbyScan = missing
        local function Active()
            return nearbyScan == missing and not dungeon and frame:IsShown()
        end
        if not locations.ScanUnitDrops(missing, Active, function(loot)
            if not Active() then return end
            nearbyScan = nil
            for _, unit in ipairs(missing) do unit.items = UnitItems(locations, unit, loot[unit.key]) end
            LoadNearbyDrops()
            Render()
        end) then
            nearbyScan = nil
            for _, unit in ipairs(missing) do unit.items, unit.lootAvailable = EMPTY, false end
        end
    end

    local function UpdateNearby()
        if dungeon or not frame:IsShown() then return end
        local units, seen = NearbyUnits(locations, nearbyCatalog)
        local changed = #units ~= #nearby.units
        if not changed then
            for index, unit in ipairs(units) do
                if unit ~= nearby.units[index] then changed = true break end
            end
        end
        if not changed then return end
        nearby.units = units
        if #units == 0 or (nearby.expanded and not seen[nearby.expanded]) then nearby.expanded = nil end
        if #units == 0 or (nearby.filteredExpanded and not seen[nearby.filteredExpanded]) then
            nearby.filteredExpanded = nil
        end
        LoadNearbyDrops()
        Render()
    end

    local function QueueNearbyUpdate()
        if nearbyRefresh or dungeon then return end
        -- Let Blizzard finish attaching or removing the nameplate's unit token.
        local function Update()
            if nearbyRefresh ~= Update then return end
            nearbyRefresh = nil
            UpdateNearby()
        end
        nearbyRefresh = Update
        C_Timer.After(0, Update)
    end

    local function ClearNearby()
        nearby, nearbyCatalog = {units = EMPTY}, {}
        nearbyScan, nearbyRefresh = nil, nil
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
        if mode ~= "quest" then
            local inDungeon = mode == "dungeon"
            local key = inDungeon and dungeon or areaMap
            if cached and cached.key == key then
                Use(cached)
            else
                local scope = inDungeon and "dungeon" or "area"
                local title = inDungeon and dungeonName or areaName or "Area loot"
                local entry = {mode=mode, key=key, title=title, lines=EMPTY, loading=key ~= nil,
                    notice=key and ("Finding loot sources recorded in this " .. scope .. "…") or "Your current area is unavailable."}
                Use(entry)
                local function Active() return frame:IsShown() and model == entry end
                local function Loaded(units)
                    if not Active() then return end
                    entry.loading, entry.available, entry.units = false, true, units
                    entry.notice = #units == 0 and ("No loot sources are mapped to this " .. scope .. " in QuestieDB.") or nil
                    StartDrops(entry)
                    Render()
                end
                local scanning
                if inDungeon then scanning = locations.ScanDungeonLootUnits(key, dungeonMap, Active, Loaded)
                elseif key then scanning = locations.ScanAreaLootUnits(key, Active, Loaded) end
                if key and not scanning then
                    entry.loading, entry.notice = false,
                        (inDungeon and "Dungeon" or "Area") .. " loot requires QuestieDB for Forever."
                end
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
        if not dungeon then LoadNearbyDrops() end
        Render()
    end

    local function UpdateLocation(onOpen)
        local key = locations.CurrentDungeon()
        local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        map = Readable(map) and type(map) == "number" and map or nil
        local priorArea = areaMap
        areaMap, areaName = nil, nil
        if not key then areaMap, areaName = locations.RegionMap(map) end
        if not key then map = nil end
        if key == dungeon and map and (not dungeonMap or (key and key:match("^instance:"))) and dungeonMap ~= map then
            models.dungeon = nil
        end
        dungeonMap = map or (key == dungeon and dungeonMap) or nil
        if key ~= dungeon or onOpen then
            dungeon, dungeonName = key, locations.DungeonLabel(key)
            mode = key and "dungeon" or "area"
            if frame then frame.search:SetText(""); frame.scroll:SetVerticalScroll(0) end
        elseif priorArea ~= areaMap and mode == "area" then
            frame.scroll:SetVerticalScroll(0)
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
        frame.area = Button(frame, "Area", 78, function() SelectMode("area") end)
        frame.area:SetPoint("LEFT", frame.quest, "RIGHT", 5, 0)
        frame.dungeon = Button(frame, "Dungeon", 78, function() SelectMode("dungeon") end)
        frame.dungeon:SetPoint("LEFT", frame.quest, "RIGHT", 5, 0)
        frame.classPicker = Button(frame, "Class", 124, ClassMenu)
        frame.classPicker:SetPoint("TOPRIGHT", -12, -39)
        frame.rarity = Button(frame, "Rarity", 80, RarityMenu)
        frame.rarity:SetPoint("TOPRIGHT", -12, -69)
        local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        frame.search = search
        search:SetPoint("TOPLEFT", 13, -69)
        search:SetPoint("TOPRIGHT", -100, -69)
        search:SetHeight(23)
        search:SetAutoFocus(false)
        search:SetMaxLetters(80)
        frame.hint = Label(search, "GameFontDisableSmall")
        frame.hint:SetPoint("LEFT", 7, 0)
        frame.hint:SetText("Filter creatures, objects or drops")
        search:SetScript("OnTextChanged", function(_, user)
            if user then
                if model then model.filteredExpanded = nil end
                nearby.filteredExpanded = nil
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
            ClearNearby()
            dataQueue, pendingData = nil, {}
            gearTypes, classLimits = {}, {}
            for id, quality in pairs(itemQualities) do if quality == false then itemQualities[id] = nil end end
        end)
        frame:SetScript("OnEvent", function(_, event, name, success)
            if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
                ItemDataReady(name, success)
                return
            end
            if nearbyEvents[event] then QueueNearbyUpdate() return end
            if event == "ADDON_LOADED" and name ~= "QuestieDB" then return end
            local zoneChanged = event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA"
            if zoneChanged then
                ClearNearby()
                UpdateClassFilter()
                UpdateLocation()
                if mode == "dungeon" and model and model.key == dungeon and models.dungeon == model then return end
            elseif event == "ADDON_LOADED" then
                models = {}
                ClearNearby()
            elseif mode ~= "quest" then return end
            Refresh()
            if zoneChanged or event == "ADDON_LOADED" then UpdateNearby() end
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
        UpdateClassFilter()
        UpdateLocation(true)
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
        for event in pairs(nearbyEvents) do pcall(frame.RegisterEvent, frame, event) end
        Refresh()
        UpdateNearby()
    end
    return controller
end
