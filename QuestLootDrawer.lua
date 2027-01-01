local _, addon = ...
local Drawer = {}
addon.QuestLootDrawer = Drawer

local WIDTH, HEIGHT, ROW = 342, 440, 20
local RATE_WIDTH, PORTRAIT_SIZE = 66, 44
local MAP_INSET, GUIDE_SPACE, MIN_GUIDE_HEIGHT = 47, 274, 340
local AUCTION_PAGE = 40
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
    addon.WindowLayout.Font(label, font)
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

local function UpgradeText(pick, metric)
    local change = pick.bothHands and "Replaces both hands"
        or pick.previous and ("Replaces " .. pick.previous.name) or "Empty slot"
    local color = pick.gain < 0 and "|cffff9878" or "|cff91f5bf"
    return ("%s%s · %+g %s|r · %s"):format(color, pick.slot, pick.gain, metric:lower(), change)
end

local function RateText(item)
    if not item.chanceLabel then return "Drop chance not recorded" end
    local source = item.rateSource or (item.classic and "Classic reference" or "Recorded chance")
    local sample = item.sample and (" · " .. item.sample .. " samples") or ""
    return source .. " · " .. item.chanceLabel .. sample
end

local function UpgradeTip(pick)
    GameTooltip:AddLine(pick.comparison, .86, .9, .9, true)
    for i = 2, math.min(4, #(pick.sources or EMPTY)) do
        local other = pick.sources[i]
        local rate = other.drop.rateSource and RateText(other.drop) or other.drop.chanceLabel or "Unknown rate"
        GameTooltip:AddLine("Also from " .. other.unit.name .. " · " .. rate,
            .68, .77, .78, true)
    end
    if pick.actionHint then GameTooltip:AddLine(pick.actionHint, .57, .96, .75, true) end
    local price = pick.item.auction
    if price then
        local age = price.hours == 0 and "<1h" or price.hours .. "h"
        GameTooltip:AddLine("AH base-item buyout · " .. addon.QuestGold.Coins(price.cost) .. " · " .. age .. " ago"
            .. (price.affordable and " · affordable" or " · over budget"), .93, .8, .45, true)
    end
end

local function CreateRow(content, hoverUnit)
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
        if self.mapUnit then hoverUnit(self, true) end
        local item = self.lootItem
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        local previous = self.upgrade and self.upgrade.previous
        if previous and previous.link and IsControlKeyDown and IsControlKeyDown() then
            GameTooltip:SetHyperlink(previous.link)
            GameTooltip:AddLine("Currently equipped", .57, .96, .75)
            GameTooltip:Show()
            return
        end
        GameTooltip:SetHyperlink(item.auctionLink or ("item:" .. item.id))
        GameTooltip:AddLine(item.source, .68, .77, .78, true)
        if not item.reward and not item.auctionLink and not item.crafters then GameTooltip:AddLine(RateText(item), .68, .77, .78, true) end
        if self.upgrade then UpgradeTip(self.upgrade) end
        if previous and previous.link then
            GameTooltip:AddLine("Hold Ctrl while hovering to see equipped gear", .68, .77, .78, true)
        end
        GameTooltip:Show()
        if self.upgrade and _G.GameTooltip_ShowCompareItem then pcall(_G.GameTooltip_ShowCompareItem, GameTooltip) end
    end)
    local function HideTip(self)
        if self.mapUnit then hoverUnit(self, false) end
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    row:SetScript("OnLeave", HideTip)
    row:SetScript("OnHide", HideTip)
    if addon.GuildLootView then
        row:SetScript("OnMouseUp", function(self, button)
            local item = self.lootItem
            if not item then return end
            local link = item.auctionLink or ("item:" .. item.id)
            if button == "RightButton" then addon.GuildLootView.Show(link, true, self.guildDungeon)
            elseif _G.IsShiftKeyDown and _G.IsShiftKeyDown() then addon.GuildLootView.InsertLink(link, true, self.guildDungeon) end
        end)
    end
    return row
end

local function PreparePortrait(model)
    model:SetAllPoints()
end

local function PortraitChanged(owner)
    owner.fallback:SetShown(not owner.portraitReady)
end

-- An item search can expand hundreds of sources. Only keep models for
-- headings inside the scroll viewport, and reuse them as the list moves.
local function UpdatePortraits(frame)
    local scroll, pool = frame.scroll, frame.portraits
    local top, used = scroll:GetVerticalScroll(), 0
    local bottom = top + scroll:GetHeight()
    for _, row in ipairs(frame.portraitRows) do
        if row.portraitTop >= bottom then break end
        if row.portraitTop + row:GetHeight() > top then
            used = used + 1
            local owner = pool[used]
            if not owner then
                owner = CreateFrame("Frame", nil, frame.content)
                owner:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
                owner:EnableMouse(false)
                owner.fallback = owner:CreateTexture(nil, "ARTWORK")
                owner.fallback:SetAllPoints()
                owner.fallback:SetTexture(addon.MonsterIcons.sword)
                pool[used] = owner
            end
            owner:SetPoint("LEFT", row, "LEFT", 3, 0)
            owner:Show()
            addon.MonsterIcons.BindModel(owner, row.creatureID, false, PreparePortrait, PortraitChanged)
        end
    end
    for i = used + 1, #pool do
        addon.MonsterIcons.BindModel(pool[i], nil, false, PreparePortrait, PortraitChanged)
        pool[i]:Hide()
    end
end

local function LayoutLootRow(row, item, portrait)
    if item and not item.auctionLink and not item.crafters then
        if not row.rate then
            row.rate = Label(row, "GameFontHighlightSmall")
            row.rate:SetJustifyH("RIGHT")
            row.rate:SetPoint("RIGHT", -3, 0)
        end
        if not row.lootLayout then
            row.label:ClearAllPoints()
            row.label:SetPoint("LEFT", 3, 0)
            row.rate:Show()
            row.lootLayout = true
        end
        row.label:SetPoint("RIGHT", -math.ceil(RATE_WIDTH * addon.WindowLayout.scale), 0)
        row.rate:SetText(item.reward and "Reward" or item.chanceLabel or "—")
        if item.chanceLabel then row.rate:SetTextColor(.93, .95, .95)
        else row.rate:SetTextColor(.68, .77, .78) end
    elseif row.lootLayout then
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", 3, 0)
        row.label:SetPoint("RIGHT", -3, 0)
        row.rate:Hide()
        row.lootLayout = false
    end
    if portrait ~= row.hasPortrait then
        row.hasPortrait = portrait
        row.label:SetPoint("LEFT", portrait and PORTRAIT_SIZE + 9 or 3, 0)
    end
end

function Drawer.Attach(owner, keepVisible, options)
    local locations = addon.QuestieLocations
    local availability, noblegarden = addon.LootAvailability, false
    local controller = {}
    local frame, model, dungeon, dungeonName, dungeonMap, areaMap, areaName
    local questID, questName, questAction
    local guideOpen, guideMap, openUnit, hoverRow, previewKey, pickupGuide
    local dungeonLog
    local mapSettings, mapExpanded, sizing = options or {}, false
    local previewUnit, previewVisible
    local models, rows = {}, {}
    local nearby, nearbyCatalog = {units = EMPTY}, {}
    local nearbyScan, nearbyRefresh
    local mode, left = "area", true
    local Refresh, Render, LoadNearbyDrops
    local itemQualities, pendingData, qualityColors = {}, {}, {}
    local gearTypes, classLimits = {}, {}
    local dataQueue, filterRefreshQueued
    local qualityFilter, rankFilter
    local gear, upgrades, metric = addon.GearPlanner, false, "Item level"
    local gearSource, overrides, suggest, protectedLoadout = nil, {}, true, nil
    local craftScan, craftScope = nil, "all"
    local auctionScan, auctionProvider, affordableOnly, showPurchase
    local waypoints, visiblePicks = addon.GearRoute, {}
    local routeMessage
    local gearItems, equipmentPending, showStats = {}, {}, false
    local classChoice = options and options.lootClassFilter
    if classChoice ~= "all" and not classRules[classChoice] then classChoice = "player" end
    local playerClass, playerClassName, classFilter

    local function RefreshFilteredSoon()
        if filterRefreshQueued then return end
        filterRefreshQueued = true
        -- Coalesce large zone scans instead of rebuilding the loadout for every batch.
        C_Timer.After(upgrades and dataQueue and .2 or .05, function()
            filterRefreshQueued = nil
            if upgrades or qualityFilter or classFilter or mode == "dungeon" then Render() end
        end)
    end

    local function ResolveClassLimit(id)
        if classLimits[id] ~= false then return end
        local limit = ReadClassLimit(id)
        if limit then classLimits[id] = limit end
        return type(limit) == "table"
    end

    -- Use the existing bounded item queue. A shared drop only needs one
    -- native item/stat lookup per comparison, even across many creatures.
    local function ResolveGear(id)
        if gearItems[id] ~= false or not (C_Item and C_Item.GetItemInfo) then return end
        if C_Item.IsItemDataCachedByID then
            local cached = C_Item.IsItemDataCachedByID(id)
            if not Readable(cached) or not cached then return end
        end
        local item = gear.ReadItem(id, id, metric)
        if item and (not item.loc or item.score ~= nil) then
            gearItems[id] = item
            return true
        end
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
                        if ResolveGear(itemID) then RefreshFilteredSoon() end
                        if (itemQualities[itemID] == false or gearTypes[itemID] == false or classLimits[itemID] == false
                            or gearItems[itemID] == false or equipmentPending[itemID])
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

    local function ItemText(item, pick)
        local quality = item.quality or ItemQuality(item.id)
        if quality and qualityColors[quality] == nil then qualityColors[quality] = LootColor(quality) or false end
        local text = LootLabel(item, quality and qualityColors[quality])
        if item.auctionLink then return text .. "  ·  " .. item.priceLabel .. "\n" .. pick.comparison end
        if item.crafters then return text .. "  ·  " .. item.crafters .. "\n" .. pick.comparison end
        if pick and waypoints.Selected(item.id) then text = "|cff91f5bf[Route]|r " .. text end
        return pick and (text .. "\n" .. pick.comparison) or text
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
        local needsGear = gearItems[id] == false or equipmentPending[id]
        if not (needsQuality or needsType or classLimits[id] == false or needsGear) then return end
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
            if needsGear then ResolveGear(id) end
        end
        if needsGear or (qualityFilter and needsQuality and (quality or wasPending)) or (classFilter and (kind or restricted)) then
            RefreshFilteredSoon()
            return
        end
        if not quality then return end
        -- With no quality filter only the label changes, so leave the scroll alone.
        for _, row in ipairs(rows) do
            if row:IsShown() and row.itemID == id then row.label:SetText(ItemText(row.lootItem, row.upgrade)) end
        end
    end

    local function FilterChanged()
        if auctionScan then auctionScan.limit = AUCTION_PAGE end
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
        local selected = upgrades and "player" or classChoice
        if selected == "player" then selected = playerClass end
        classFilter = classRules[selected] and selected or nil
        local name = classFilter and (classFilter == playerClass and playerClassName or ClassName(classFilter))
        frame.classPicker:SetText(name and ("Class · " .. name) or "All classes")
        frame.classPicker:SetEnabled(not upgrades)
    end

    local function SetNotes(plan)
        local notes, sets = {}, {}
        if plan.previewSetSwaps then
            notes[1] = "|cffffc176Set swap preview · Item stats only|r"
            notes[2] = "Set effects are not scored. These swaps are not upgrade recommendations."
            for id, count in pairs(plan.setLosses) do
                sets[#sets + 1] = gear.SetLabel(id) .. " · " .. plan.sets[id] .. " to " .. count .. " pieces"
            end
        else
            for id, count in pairs(plan.sets) do
                sets[#sets + 1] = "Keeping " .. gear.SetLabel(id) .. " · " .. count .. " pieces"
            end
        end
        table.sort(sets)
        for _, text in ipairs(sets) do notes[#notes + 1] = text end
        if #notes > 0 then return table.concat(notes, "\n") .. "\n\n" end
        return ""
    end

    local function RestoreGearSetProtection()
        if not protectedLoadout then return end
        overrides, suggest = protectedLoadout.overrides, protectedLoadout.suggest
        protectedLoadout = nil
    end

    local function LoadoutMenu(button)
        if not frame.plan then return end
        local function Reset(useSuggested)
            overrides, suggest = {}, useSuggested
            Render()
        end
        addon.CreateContextMenu(button, function(_, menu)
            menu:CreateButton("Use suggested gear", function() Reset(true) end)
            menu:CreateButton("Start from equipped gear", function() Reset(false) end)
            if protectedLoadout or next(frame.plan.sets) then
                menu:CreateButton(protectedLoadout and "Keep equipped sets" or "Preview set swaps (item stats only)", function()
                    if protectedLoadout then RestoreGearSetProtection()
                    else
                        protectedLoadout = {overrides = overrides, suggest = suggest}
                        overrides, suggest = {}, true
                    end
                    frame.scroll:SetVerticalScroll(0)
                    Render()
                end)
            end
            menu:CreateDivider()
            for _, entry in ipairs(gear.slots) do
                local slot = entry[1]
                local slotOptions = frame.plan.bySlot[slot] or {}
                if #slotOptions > 0 or overrides[slot] then
                    local sub = menu:CreateButton(entry[2])
                    if sub.SetScrollMode then sub:SetScrollMode(360) end
                    local function IsSelected(id) return overrides[slot] == id end
                    local function Select(id)
                        local plan = frame.plan
                        local old, previous = overrides[slot], plan.blocked
                        overrides[slot] = id
                        local blocked = gear.ApplyLoadout(plan, overrides, suggest)
                        local reason = blocked[slot]
                        for other, problem in pairs(blocked) do
                            if not previous[other] then reason = problem end
                        end
                        if reason then
                            overrides[slot] = old
                        end
                        Render()
                        if reason then frame.footer:SetText(entry[2] .. " · " .. reason) end
                    end
                    sub:CreateRadio("Use loadout default", IsSelected, Select)
                    sub:CreateRadio("Keep equipped", IsSelected, Select, 0)
                    local worn = frame.plan.equipped[slot]
                    if frame.plan.previewSetSwaps or not worn or not frame.plan.sets[worn.setID] then
                        sub:CreateRadio("Leave empty", IsSelected, Select, -1)
                    end
                    for _, option in ipairs(slotOptions) do
                        local item = option.item
                        local choice = sub:CreateRadio(item.name .. ("  (%+g)"):format(option.gain), IsSelected, Select, item.id)
                        if choice.SetTooltip then
                            choice:SetTooltip(function(tooltip) tooltip:SetHyperlink(item.link or ("item:" .. item.id)) end)
                        end
                    end
                end
            end
        end)
    end

    local function SetUpgrades(enabled, comparison)
        auctionScan, craftScan = nil, nil
        if not enabled then
            RestoreGearSetProtection()
            gearSource, frame.plan = nil, nil
        end
        routeMessage = nil
        upgrades, metric = enabled, comparison or metric
        gearItems, equipmentPending = {}, {}
        frame.upgrades:SetText(enabled and "All drops" or "Find upgrades")
        frame.upgrades:ClearAllPoints()
        frame.upgrades:SetWidth(enabled and 84 or 112)
        if enabled then frame.upgrades:SetPoint("TOPRIGHT", -36, -7)
        else frame.upgrades:SetPoint("TOPLEFT", 10, -99) end
        frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", enabled and -126 or -34, -12)
        frame.dragHeader:SetPoint("TOPRIGHT", frame, "TOPRIGHT", enabled and -124 or -36, 0)
        frame.compare:SetText(metric .. "…")
        UpdateClassFilter()
        FilterChanged()
    end

    local function ComparisonMenu(button)
        addon.CreateContextMenu(button, function(_, menu)
            menu:CreateTitle("Find upgrades by")
            for _, name in ipairs(gear.metrics) do
                menu:CreateRadio(name, function() return metric == name end, function() SetUpgrades(true, name) end)
            end
        end)
    end

    local function ClassMenu(button)
        addon.CreateContextMenu(button, function(_, menu)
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
        addon.CreateContextMenu(button, function(_, menu)
            local function Apply(key, value)
                if key == "quality" then qualityFilter = value else rankFilter = value end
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
            if gearSource == "auction" or gearSource == "professions" then return end
            menu:CreateDivider()
            menu:CreateTitle("Creature rank")
            Rank("All creature ranks")
            for _, rank in ipairs(rankOrder) do Rank(ranks[rank] or "Normal", rank) end
        end)
    end

    local function Anchors(offset)
        if not frame or frame.dragHeader.detached then return end
        local edge, attach = left and "TOPRIGHT" or "TOPLEFT", left and "TOPLEFT" or "TOPRIGHT"
        local sign = left and -1 or 1
        frame:ClearAllPoints()
        frame:SetPoint(edge, owner, attach, sign * (4 - (offset or 0)), -33)
    end

    function controller.Place(_)
        local x, right = owner:GetLeft(), owner:GetRight()
        local uiLeft, uiRight = UIParent:GetLeft(), UIParent:GetRight()
        if x and right and uiLeft and uiRight then
            left = x - uiLeft >= (frame and frame:GetWidth() or WIDTH) + 8 or x - uiLeft >= uiRight - right
        end
        Anchors()
    end

    function controller.IsMouseOver(_)
        return frame and frame:IsShown() and (sizing ~= nil or frame.dragHeader.moving or frame:IsMouseOver())
    end

    local function SelectMode(selected)
        if selected == "dungeon" and not dungeon or mode == selected and not gearSource then return end
        if gearSource then
            RestoreGearSetProtection()
            gearSource, frame.plan, auctionScan, craftScan = nil, nil, nil, nil
        end
        mode = selected
        frame.search:SetText("")
        frame.scroll:SetVerticalScroll(0)
        Refresh()
    end

    local function MatchesRank(unit)
        return rankFilter == nil or (unit.kind == 1 and unit.rank == rankFilter)
    end

    local function DropSources(query, match, showNearby)
        local byItem, seen = {}, {}
        local function Include(units, exclude)
            for _, unit in ipairs(units or EMPTY) do
                if unit.searchLoot and not exclude[unit.key] and MatchesRank(unit)
                    and not availability.Egg(unit.kind, unit.id) and not availability.BetaSource(unit.kind, unit.id) then
                    local nameMatch = query == "" or unit.name:lower():find(query, 1, true)
                    for _, drop in ipairs(unit.items or EMPTY) do
                        local id = drop.id
                        if gearTypes[id] == nil then gearTypes[id] = ReadGearType(id) or false end
                        if gearTypes[id] ~= 0 and drop.chance ~= 0 and availability.GearItem(id) and match(drop, nameMatch) then
                            if gearItems[id] == nil then
                                gearItems[id] = false
                                QueueItemData(id)
                            end
                            local sources = byItem[id] or {}
                            byItem[id] = sources
                            sources[#sources+1] = {kind="drop", unit=unit, drop=drop, nearby=seen[unit.key] == true}
                        end
                    end
                end
            end
        end
        if showNearby then
            for _, unit in ipairs(nearby.units) do seen[unit.key] = true end
            Include(nearby.units, model.unitKeys or EMPTY)
        end
        Include(model.units, EMPTY)
        return byItem
    end

    local function Stats(line, plan, label)
        local toggle = (showStats and "-  " or "+  ") .. label .. (showStats and " · Hide stats" or " · Show stats")
        line(toggle, "heading", 0, function()
            showStats = not showStats
            Render()
        end)
        if showStats then
            for _, text in ipairs(addon.Tracker.GearStatLines(plan)) do
                line(text, "muted", 12, nil, nil, true)
            end
        end
    end

    local function AddWaypoints(picks)
        local region = not gearSource and mode == "area" and areaMap or nil
        local message = waypoints.Add(picks, region, dungeon, metric)
        routeMessage = message
        Render()
        C_Timer.After(4, function()
            if routeMessage == message then routeMessage = nil Render() end
        end)
    end

    local function WaypointMenu(button)
        addon.CreateContextMenu(button, function(_, menu)
            if menu.SetScrollMode then menu:SetScrollMode(350) end
            local adding = {}
            for _, pick in ipairs(visiblePicks) do
                if not waypoints.Selected(pick.item.id) then adding[#adding+1] = pick end
            end
            if #adding > 0 then
                menu:CreateButton("Add all shown (" .. #adding .. ")", function() AddWaypoints(adding) end)
                menu:CreateDivider()
                for _, pick in ipairs(adding) do
                    menu:CreateButton("Add " .. pick.item.name, function() AddWaypoints({pick}) end)
                end
            end
            local selected = waypoints.List()
            if #selected > 0 then
                menu:CreateTitle("Selected gear")
                for _, item in ipairs(selected) do
                    menu:CreateButton("Remove " .. item.name, function() waypoints.Remove({item}) end)
                end
                menu:CreateButton("Clear gear waypoints", function() waypoints.Remove(selected) end)
            elseif #adding == 0 then
                menu:CreateTitle("No upgrades to route")
            end
        end)
    end

    local function ModifiedClick(button)
        return (button and button ~= "LeftButton") or (_G.IsShiftKeyDown and _G.IsShiftKeyDown())
            or (IsControlKeyDown and IsControlKeyDown())
    end

    local function CraftAction(pick, item)
        local source, mail = pick.source, addon.CharacterMail
        if source.current then
            pick.actionHint = "Click to open the crafting recipe"
            return function(_, button)
                if not ModifiedClick(button) then addon.ProfessionKnowledge.OpenRecipe(source.spell) end
            end
        end
        local request = mail.CraftRequest(item.id)
        if request then
            item.crafters = "|cff91f5bfQueued for " .. request.address .. "|r"
            pick.actionHint = "Click to cancel the queued mail request"
        else
            pick.actionHint = #source.addresses > 1 and "Click to choose a crafter and queue mail"
                or "Click to queue a mail request for " .. source.addresses[1]
        end
        return function(row, button)
            if ModifiedClick(button) then return end
            if request then mail.CancelCraftRequest(request)
            elseif #source.addresses == 1 then
                mail.QueueCraftRequest(item.id, item.name, source.addresses[1])
            else
                addon.CreateContextMenu(row, function(_, menu)
                    if menu.SetScrollMode then menu:SetScrollMode(350) end
                    menu:CreateTitle("Request " .. item.name .. " by mail")
                    for i, address in ipairs(source.addresses) do
                        menu:CreateButton(source.labels[i], function()
                            mail.QueueCraftRequest(item.id, item.name, address)
                        end)
                    end
                end)
            end
        end
    end

    local function UpgradeRow(line, plan, pick, item)
        pick.bothHands = pick.item.loc == "2HWEAPON" and plan.equipped[17] ~= nil
        pick.comparison = UpgradeText(pick, metric)
        local action
        if pick.item.owned then
            pick.comparison = pick.comparison .. " · Already owned"
        elseif item.crafters then
            action = CraftAction(pick, item)
        elseif not plan.previewSetSwaps then
            visiblePicks[#visiblePicks + 1] = pick
            pick.actionHint = waypoints.Selected(item.id) and "Click to remove waypoint" or "Click to add waypoint"
            action = function(_, button)
                if ModifiedClick(button) then return end
                if waypoints.Selected(item.id) then waypoints.Remove({item})
                else AddWaypoints({pick}) end
            end
        end
        line(nil, nil, 12, action, item, true, pick)
    end

    local sourceLabels = {reward="Quest reward", choice="Reward choice", possible="Possible reward", drop="Drop"}
    local function DrawQuestGear(line, query)
        local state = locations.PrepareGear(RefreshFilteredSoon)
        local rate = locations.DropLookup()
        local plan = gear.Build(addon.Tracker.GearQuests(), metric, frame.requests, overrides, suggest, protectedLoadout ~= nil)
        frame.plan = plan
        local label = plan.previewSetSwaps and "Set swap preview" or next(overrides) and "Custom loadout"
            or suggest and "Suggested set" or "Equipped gear"
        Stats(line, plan, label)
        local notes = SetNotes(plan)
        if notes ~= "" then line(notes, "muted", 0, nil, nil, true) end
        local count = 0
        for _, slot in ipairs(gear.slots) do
            local pick = plan.chosen[slot[1]]
            if pick then
                local source = pick.source
                local title = source.quest.title or ("Quest " .. source.quest.id)
                local description = sourceLabels[source.kind] .. (source.mob and (" from " .. source.mob) or "") .. " · " .. title
                if query == "" or (description .. " " .. pick.item.name .. " " .. slot[2]):lower():find(query, 1, true) then
                    pick.slot, pick.previous = slot[2], plan.equipped[slot[1]]
                    line(description, "heading", 0, nil, nil, true)
                    local item = {id=pick.item.id, name=pick.item.name, source=description, reward=source.kind ~= "drop"}
                    if not item.reward and source.npcID then
                        local details = rate(1, source.npcID, item.id)
                        if details then
                            item.chanceLabel, item.classic = ChanceText(details.chance), details.classic
                            item.rateSource, item.sample = details.rateSource, details.sample
                            source.drop = item
                        end
                    end
                    UpgradeRow(line, plan, pick, item)
                    count = count + 1
                end
            end
            if plan.blocked[slot[1]] then line(slot[2] .. " · " .. plan.blocked[slot[1]], "muted", 0, nil, nil, true) end
        end
        if count == 0 then
            line(query ~= "" and "No matching gear." or #plan.options > 0 and "No upgrades selected. Check Loadout."
                or "No quest upgrades found.", "muted", 0, nil, nil, true)
        end
        if state == "loading" then line("Indexing drop sources…", "muted")
        elseif state ~= "ready" then line("Enable QuestieDB or ForeverDB for drop sources.", "muted") end
        local status = next(plan.pending) and "Some gear data unavailable" or "Click an item to toggle its waypoint"
        frame.footer:SetText(plan.previewSetSwaps and "Preview only · Waypoints unavailable"
            or count .. (count == 1 and " upgrade · " or " upgrades · ") .. status)
    end

    local function AuctionChanged()
        if gearSource == "auction" then
            auctionScan = nil
            RefreshFilteredSoon()
        end
    end

    local function StartAuctions()
        local db = addon.AuctionMarket or _G.AuctionDB
        if db and db.Listen and db ~= auctionProvider then
            auctionProvider = db
            for _, event in ipairs({"LOGIN", "SCAN_DATA", "SCAN_LINKS", "HISTORY_MERGED"}) do
                db:Listen(event, AuctionChanged)
            end
        end
        local scan, message = gear.AuctionScan()
        if not scan then return message end
        auctionScan = scan
        scan.limit = AUCTION_PAGE
        local cursor = 1
        local function Batch()
            if auctionScan ~= scan then return end
            local last = math.min(cursor + 119, #scan.ids)
            local limit = #scan.items + 12
            local requested = 0
            while cursor <= last and #scan.items < limit and requested < 12 do
                local id = scan.ids[cursor]
                cursor = cursor + 1
                gear.ReadAuction(scan, id, metric)
                if scan.pending[id] and C_Item.RequestLoadItemDataByID then
                    requested = requested + 1
                    C_Item.RequestLoadItemDataByID(id)
                end
            end
            if cursor <= #scan.ids then C_Timer.After(.01, Batch)
            else
                scan.ready = true
                RefreshFilteredSoon()
            end
        end
        C_Timer.After(0, Batch)
    end

    local function DrawAuctions(line, query)
        if not auctionScan then
            local message = StartAuctions()
            if message then
                line(message, "muted", 0, nil, nil, true)
                frame.footer:SetText("")
                return
            end
        end
        local scan = auctionScan
        local minutes = math.floor((GetServerTime() - scan.timestamp) / 60)
        local age = minutes < 1 and "<1 min" or minutes < 60 and minutes .. " min" or math.floor(minutes / 60) .. "h"
        local source = scan.house .. (scan.shared and " AH · Peer scan " or " AH · Scanned ") .. age .. " ago"
        line(source, "heading", 0, nil, nil, true)
        if not scan.ready then frame.footer:SetText("Checking auction gear…") return end
        if not scan.picks then
            scan.picks, scan.equipment, scan.market = gear.AuctionUpgrades(scan, metric)
            scan.purchase = nil
            for id in pairs(scan.equipment) do
                if not equipmentPending[id] then equipmentPending[id] = true QueueItemData(id) end
            end
        end
        local money = GetMoney and GetMoney()
        if not Readable(money) or type(money) ~= "number" then money = nil end
        local function Matches(item, slot)
            return (not qualityFilter or MatchesQuality(item.quality))
                and (query == "" or (item.name .. " " .. slot):lower():find(query, 1, true))
        end
        local pending = next(scan.pending) or next(scan.equipment) or scan.incomplete
        local plan = scan.purchase
        if money and (not plan or plan.budget ~= money or scan.query ~= query or scan.quality ~= qualityFilter) then
            plan = gear.BestPurchase(scan.market, money, Matches)
            scan.purchase, scan.query, scan.quality = plan, query, qualityFilter
        end
        local coins = addon.QuestGold.Coins
        local shopping = money and plan and #plan.picks > 0 and showPurchase
        if not money then
            line("Gold unavailable for loadout planning.", "muted", 0, nil, nil, true)
        elseif #plan.picks > 0 then
            local label = (shopping and "-  " or "+  ") .. "Best loadout · " .. #plan.picks
                .. (#plan.picks == 1 and " item · " or " items · ") .. coins(plan.cost)
            local gain = metric == "Item level" and "total item level" or metric:lower()
            line(label .. ("\n+%g %s · %s left"):format(plan.gain, gain, coins(money-plan.cost)), "heading", 0, function()
                showPurchase = not showPurchase
                frame.scroll:SetVerticalScroll(0)
                Render()
            end, nil, true)
        elseif not pending and #scan.picks > 0 then
            line("No matching loadout within " .. coins(money) .. ".", "muted", 0, nil, nil, true)
        end
        local count = 0
        for _, pick in ipairs(shopping and plan.picks or scan.picks) do
            local item = pick.item
            local affordable = money and item.buyout <= money
            if shopping or (not affordableOnly or affordable) and Matches(item, pick.slot) then
                count = count + 1
                if count <= scan.limit then
                    local price = coins(item.buyout)
                    if money and not affordable then price = "|cffff9878" .. price .. " · over budget|r" end
                    pick.comparison = UpgradeText(pick, metric)
                    line(nil, nil, 0, nil, {id=item.id, name=item.name, quality=item.quality, priceLabel=price,
                        auctionLink=gear.ItemLink(item), source=source .. " · Buyout " .. price}, true, pick)
                end
            end
        end
        if count > scan.limit then
            line("Show more upgrades (" .. (count - scan.limit) .. " remaining)", "heading", 0, function()
                scan.limit = scan.limit + AUCTION_PAGE
                Render()
            end)
        end
        if shopping then Stats(line, plan, "Loadout") end
        if count == 0 then
            line(pending and "Some item data is unavailable." or "No wearable upgrades match these filters for "
                .. metric:lower() .. ".", "muted", 0, nil, nil, true)
        end
        local countLabel = shopping and ("Buy " .. #plan.picks .. " · " .. coins(plan.cost) .. " · ")
            or count .. (count == 1 and " upgrade · " or " upgrades · ")
        frame.footer:SetText(countLabel
            .. (pending and "Some gear data unavailable" or "Verify prices at the auction house"))
    end

    local function CheckEquipment(plan, sources)
        for id in pairs(equipmentPending) do
            if not plan.pending[id] then equipmentPending[id] = nil end
        end
        for id in pairs(plan.pending) do
            if not sources[id] and not equipmentPending[id] then
                equipmentPending[id] = true
                QueueItemData(id)
            end
        end
    end

    local function StartCrafts(prior)
        local scan, index = {outputs={}, previous=prior}, 1
        craftScan = scan
        local recipes
        local function Batch()
            if craftScan ~= scan then return end
            recipes = recipes or gear.KnownCrafts(craftScope)
            for i = index, math.min(index + 23, #recipes) do
                local entry = recipes[i]
                local id = addon.ProfessionKnowledge.RecipeOutput(entry.spell, entry.recipe)
                if id and availability.GearItem(id) and ReadGearType(id) ~= 0 then
                    local sources = scan.outputs[id] or {}
                    scan.outputs[id] = sources
                    sources[#sources+1] = {kind="craft", spell=entry.spell, profession=entry.profession,
                        current=entry.current, labels=entry.names, addresses=entry.addresses, names=table.concat(entry.names, ", ")}
                    if gearItems[id] == nil then
                        gearItems[id] = false
                        QueueItemData(id)
                    end
                end
            end
            index = index + 24
            if index <= #recipes then C_Timer.After(.01, Batch) return end
            scan.ready, scan.empty, scan.previous = true, #recipes == 0, nil
            RefreshFilteredSoon()
        end
        C_Timer.After(0, Batch)
        return scan
    end

    local function DrawCrafts(line, query)
        local scan = craftScan or StartCrafts()
        scan = scan.previous or scan
        if not scan.ready then
            line("Checking known recipes…", "muted")
            frame.footer:SetText("")
            return
        end
        local matches, pending = {}, false
        for id, sources in pairs(scan.outputs) do
            local item = gearItems[id]
            if not item then pending = true
            elseif not qualityFilter or MatchesQuality(item.quality) then
                local tradeable = item.bind == 0 or item.bind == 2 or item.bind == 3
                for _, source in ipairs(sources) do
                    local names = tradeable and source.names or source.current and "You"
                    if names and (query == "" or item.name:lower():find(query, 1, true)
                        or source.profession:lower():find(query, 1, true) or names:lower():find(query, 1, true)) then
                        source.label = names
                        source.short = tradeable and #source.labels > 2 and (source.labels[1] .. " +" .. (#source.labels-1)) or names
                        -- Prefer a matching recipe the player can open and craft.
                        if not matches[id] or source.current then matches[id] = {source} end
                        if source.current then break end
                    end
                end
            end
        end
        local plan = gear.BuildCrafts(matches, gearItems, metric)
        if not plan then
            line("Equipment comparisons are unavailable.", "muted")
            frame.footer:SetText("")
            return
        end
        CheckEquipment(plan, matches)
        local picks = {}
        for _, slot in ipairs(gear.slots) do
            local pick = plan.chosen[slot[1]]
            if pick then
                pick.slot, pick.previous = slot[2], plan.equipped[slot[1]]
                picks[#picks+1] = pick
            end
        end
        table.sort(picks, function(a, b)
            if a.source.profession ~= b.source.profession then return a.source.profession < b.source.profession end
            if a.gain ~= b.gain then return a.gain > b.gain end
            return a.slot < b.slot
        end)
        if #picks > 0 then Stats(line, plan, "Suggested set") end
        local heading
        for _, pick in ipairs(picks) do
            local item, source = pick.item, pick.source
            if heading ~= source.profession then
                heading = source.profession
                line(heading, "heading", 0, nil, nil, true)
            end
            UpgradeRow(line, plan, pick, {id=item.id, name=item.name, quality=item.quality,
                crafters=source.short, source=heading .. " · " .. source.label})
        end
        pending = pending or next(plan.pending)
        if #picks == 0 then
            line(scan.empty and "Open your profession windows to scan learned recipes."
                or pending and "Waiting for equipment details."
                or "No wearable crafted upgrades match these filters for " .. metric:lower() .. ".",
                "muted", 0, nil, nil, true)
        end
        frame.footer:SetText(#picks .. (#picks == 1 and " upgrade · " or " upgrades · ")
            .. (pending and (dataQueue and "Checking gear…" or "Some gear data unavailable") or "Learned recipes"))
    end

    -- Guild pages arrive in bursts. Keep the current rows visible during
    -- a background refresh and cancel it when switching views.
    function controller.RefreshCrafters()
        local scan = craftScan
        if not scan or scan.queued or craftScope ~= "all" then return end
        scan.queued = true
        local function RefreshShared()
            if scan ~= craftScan then return end
            if not scan.ready then C_Timer.After(.5, RefreshShared) return end
            StartCrafts(scan)
        end
        C_Timer.After(1, RefreshShared)
    end

    if addon.CharacterMail then
        addon.CharacterMail.Listen(function(kind)
            if kind == "craftRequests" and gearSource == "professions" then Render() end
        end)
    end

    if addon.CharacterStorage and addon.CharacterStorage.Listen then
        addon.CharacterStorage.Listen(function(kind)
            if kind == "professions" and gearSource == "professions" then
                craftScan = nil
                RefreshFilteredSoon()
            end
        end)
    end

    local function DrawUpgrades(line, sources, loading, waiting)
        local plan = gear.BuildDrops(sources, gearItems, metric)
        if not plan then
            line("Equipment comparisons are unavailable.", "muted")
            return
        end
        CheckEquipment(plan, sources)
        if #plan.targets > 0 then Stats(line, plan, "Suggested set") end
        local count = 0
        for _, target in ipairs(plan.targets) do
            local label = UnitLabel(target.unit)
            line(target.nearby and ("Nearby · " .. label) or label, "heading", 0, nil, nil, true)
            for _, pick in ipairs(target.picks) do
                count = count + 1
                UpgradeRow(line, plan, pick, pick.source.drop)
            end
        end
        local pending = waiting or next(plan.pending)
        local status = pending and (dataQueue and "Checking gear…" or "Some gear data unavailable")
            or "— means unrecorded rate"
        frame.footer:SetText(count .. (count == 1 and " upgrade · " or " upgrades · ") .. status)
        if count == 0 and not loading and not model.notice then
            line(pending and "Waiting for equipment details."
                or "No wearable upgrades match these filters for " .. metric:lower() .. ".", "muted", 0, nil, nil, true)
        end
    end

    -- Leave space for the controls and a scrollable section of the enemy list.
    -- The guide uses the same 3:2 bounds for the entrance and interior pages.
    local function ExpandedSize(width, height, maxW, maxH)
        if maxH < MIN_GUIDE_HEIGHT then return width, height end
        local compact = math.min(width - MAP_INSET, (height - GUIDE_SPACE) * 1.5)
        local limit = math.min(maxW - MAP_INSET, (maxH - GUIDE_SPACE) * 1.5)
        local saved = mapSettings.dungeonMapWidth
        local default = math.min(limit, math.max(compact + 24, UIParent:GetHeight() * .6 * 1.5))
        local window = frame.dragHeader.resizeTarget
        local custom = type(window.width) == "number" and type(window.height) == "number"
        local minimum = custom and (MIN_GUIDE_HEIGHT - GUIDE_SPACE) * 1.5 or compact + 24
        guideMap.minSize, guideMap.maxSize = math.min(minimum, limit), limit
        local size = type(saved) == "number" and (custom or saved > compact) and math.min(saved, limit) or default
        if custom then
            -- The outer grip sets the available space. Leave extra height for loot.
            width = math.min(maxW, math.max(WIDTH, window.width))
            height = math.min(maxH, math.max(MIN_GUIDE_HEIGHT, window.height))
            size = math.min(math.max(size, guideMap.minSize), width - MAP_INSET, (height - GUIDE_SPACE) * 1.5)
        end
        guideMap.largeWidth = size
        return math.max(width, size + MAP_INSET), math.max(height, size / 1.5 + GUIDE_SPACE)
    end

    local function MapGrip(flip)
        local grip = addon.WindowLayout.ResizeGrip(guideMap, flip)
        grip:SetFrameLevel(guideMap.canvas:GetFrameLevel() + 6)
        grip:SetPoint(flip and "BOTTOMLEFT" or "BOTTOMRIGHT")
        grip:RegisterForClicks("RightButtonUp")
        grip:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Drag to resize the larger map. Right-click to reset its size.")
            GameTooltip:Show()
        end)
        local function Leave()
            if GameTooltip:IsOwned(grip) then GameTooltip:Hide() end
        end
        grip:SetScript("OnLeave", Leave)
        grip:SetScript("OnClick", function()
            if sizing then return end
            mapSettings.dungeonMapWidth, mapExpanded = nil, false
            Render()
        end)
        grip:SetScript("OnDragStart", function(self)
            if sizing or not mapExpanded then return end
            Leave()
            sizing = self
            local x, y = GetCursorPosition()
            local scale, width = guideMap:GetEffectiveScale(), guideMap.largeWidth
            self:SetScript("OnUpdate", function()
                local u, v = GetCursorPosition()
                local dx, dy = (u - x) * (flip and -1 or 1), (y - v) * 1.5
                local size = width + (math.abs(dx) > math.abs(dy) and dx or dy) / scale
                size = math.min(guideMap.maxSize, math.max(guideMap.minSize, size))
                if size == guideMap.largeWidth then return end
                mapSettings.dungeonMapWidth = size
                local window = frame.dragHeader.resizeTarget
                if type(window.width) == "number" and type(window.height) == "number" then
                    window.width = math.max(window.width, size + MAP_INSET)
                    window.height = math.max(window.height, size / 1.5 + GUIDE_SPACE)
                end
                -- Resize only the map during the drag. Rewrap loot rows on release.
                local w = addon.WindowLayout.Fit(frame, WIDTH, 650, ExpandedSize)
                guideMap:Display(dungeon, addon.DungeonGuides[dungeon], dungeonMap, size, size / 1.5, model.mapUnits)
                frame.scroll:SetPoint("TOPLEFT", guideMap, "BOTTOM", 10 - w/2, -5)
            end)
        end)
        local function Finish(self)
            if sizing ~= self then return end
            self:SetScript("OnUpdate", nil)
            sizing = nil
            Render()
        end
        grip:SetScript("OnMouseUp", Finish)
        grip:SetScript("OnDragStop", Finish)
        grip:SetScript("OnHide", function(self)
            Leave()
            if sizing == self then self:SetScript("OnUpdate", nil) sizing = nil end
        end)
        return grip
    end

    local function ToggleGuide()
        guideOpen = not guideOpen
        frame.scroll:SetVerticalScroll(0)
        Render()
    end

    local function NextMap()
        model.detail = nil
        guideMap.NextPage()
        Render()
    end

    local function HoverUnit(row, enter)
        if enter then
            hoverRow = row
        elseif hoverRow == row then hoverRow = nil
        else return end
        if guideMap and guideMap:IsShown() then
            guideMap:SetSources(model.detail and model.detail.site.unit or openUnit, hoverRow and hoverRow.mapUnit,
                nil, mapExpanded and previewUnit)
            if enter and guideMap.HasSites(row.mapUnit) then
                previewUnit = row.mapUnit ~= openUnit and row.mapUnit or nil
            end
        end
    end

    local function RefreshPickups()
        if pickupGuide == dungeon and mode == "dungeon" and not upgrades then RefreshFilteredSoon() end
    end

    local function DrawPickups(Line)
        local pickups, key = addon.DungeonPickups, dungeon
        local open = pickupGuide == key
        Line((open and "-  " or "+  ") .. "Quest pickups  ·  Waypoints", "heading", 0, function()
            if open then pickupGuide = nil else pickupGuide = key end
            Render()
        end)
        if not open then return end
        local offers, notice, marked, party = pickups.List(key, RefreshPickups)
        local adding = {}
        for _, offer in ipairs(offers) do
            if not offer.selected then adding[#adding + 1] = offer end
        end
        local function Change(entries, add)
            pickups.Set(key, entries, add)
            Render()
        end
        if notice then Line(notice, "muted", 10, nil, nil, true) end
        if #adding > 0 and not party then
            Line("Add all pickup waypoints (" .. #adding .. ")", "heading", 10, function() Change(adding, true) end)
        end
        if #marked > 0 then
            Line("Clear pickup waypoints (" .. #marked .. ")", "heading", 10, function() Change(marked, false) end)
        end
        for _, offer in ipairs(offers) do
            local toggle
            if offer.selected or not party then toggle = function() Change({offer}, not offer.selected) end end
            local prefix = offer.selected and "|cff91f5bf[Selected]|r " or party and "" or "+  "
            local giver = offer.pickupGiverName and (offer.pickupGiverName .. "  ·  ") or ""
            local where = ("%s%s  ·  %.1f, %.1f"):format(giver, offer.mapName, 100*offer.x, 100*offer.y)
            local status = offer.filtered and "  ·  Difficulty filter" or offer.outside and "  ·  Outside region" or ""
            Line(prefix .. offer.title .. status, nil, 10, toggle, nil, true)
            Line(where, "muted", 24, toggle, nil, true)
        end
    end

    local function DrawGuide(guide, Line)
        -- Loot scans redraw repeatedly. Read the log once until a quest or roster change.
        if not dungeonLog or dungeonLog.key ~= dungeon then
            local quests, canOffer = addon.PartyShare.DungeonQuests(dungeon)
            dungeonLog = {key = dungeon, quests = quests, canOffer = canOffer}
            for _, quest in ipairs(quests) do
                quest.status = addon.PartyProgress.PlayerStatus(quest.id)
            end
        end
        local quests = dungeonLog.quests
        local header = Line("Your quests (" .. #quests .. ")", "quests", 0, nil, nil, true)
        header.share:SetEnabled(dungeonLog.canOffer)
        if #quests == 0 then Line("No quests for this dungeon in your log.", "muted", 10, nil, nil, true) end
        for _, quest in ipairs(quests) do
            local color = quest.status == "Ready to turn in" and "|cff68e88b" or "|cffadc5c7"
            Line(quest.title .. "  ·  " .. color .. quest.status .. "|r", nil, 10, nil, nil, true)
        end
        DrawPickups(Line)
        Line((guideOpen and "-  " or "+  ") .. "Map & strategy  ·  Lv " .. guide.levels, "heading", 0, ToggleGuide)
        if not guideOpen then return end
        Line(("%s  ·  %.1f, %.1f"):format(guide.zone, guide.x, guide.y))
        if not (guideMap and guideMap:IsShown()) and _G.OpenWorldMap then
            Line("Open zone map", "heading", 0, function() _G.OpenWorldMap(guide.mapID) end)
        end
        Line(guide.approach, "muted", 0, nil, nil, true)
        Line("Strategy", "heading")
        Line(guide.strategy, nil, 0, nil, nil, true)
    end

    local function DrawLoot(Line, query)
        local showNearby = not dungeon and #nearby.units > 0
        frame.footer:SetText((model.available or showNearby) and "Estimated drop rates · — means unrecorded" or "")
        if #model.lines > 0 and query == "" then
            Line("Remaining objectives", "heading")
            for _, line in ipairs(model.lines) do Line(line, "muted", 5, nil, nil, true) end
        end
        local loading = model.loading or (showNearby and nearbyScan ~= nil)
        local notice = model.notice or (loading and "Looking up recorded drops…")
        if notice then Line(notice, "muted", 0, nil, nil, true) end
        local hits, waiting = 0, false
        local areaClassFilter = mode == "area" and classFilter
        local expansion = (qualityFilter or rankFilter) and "filteredExpanded" or "expanded"
        local function Match(item, nameMatch)
            if not noblegarden and availability.HolidayOutfit(item.id) and not item.required then return false end
            if (not nameMatch and not item.name:lower():find(query, 1, true)) or not MatchesClass(item) then return false end
            if not qualityFilter or MatchesQuality(ItemQuality(item.id)) then return true end
            if pendingData[item.id] then waiting = true end
        end
        local function UnitLines(entry, section, exclude)
            local eggShown = false
            local filterSources = qualityFilter or (areaClassFilter and entry == model)
            for _, unit in ipairs(entry.units or EMPTY) do
                local egg = availability.Egg(unit.kind, unit.id)
                if (not egg or noblegarden and not eggShown) and (not exclude or not exclude[unit.key]) and MatchesRank(unit) then
                    if egg then eggShown = true end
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
                                Render(unit)
                            end
                        end
                        local count = qualityFilter and ("  ·  " .. matches .. (matches == 1 and " drop" or " drops")) or ""
                        local prefix = switch and (expanded and "-  " or "+  ") or ""
                        local portrait = expanded and switch and unit.kind == 1
                        local heading = Line(prefix .. UnitLabel(unit) .. count, portrait and "creature" or "heading", 0, switch)
                        if portrait then heading.creatureID = unit.id end
                        if guideMap and guideMap:IsShown() then
                            heading.mapUnit = unit
                            if unit == previewUnit then previewVisible = true end
                            heading:EnableMouse(true)
                            if frame.scroll:IsMouseOver() and heading:IsMouseOver() then hoverRow = heading end
                            if entry[expansion] == unit.key then openUnit = unit end
                        end
                        if expanded and unit.searchLoot then
                            local seconds = unit.kind == 1 and addon.ForeverProvider and addon.ForeverProvider.Respawn(unit.id)
                            if seconds then Line("ForeverDB · Estimated respawn " .. seconds .. "s", "muted", 16) end
                            if #items == 0 then
                                if not entry.loading and (entry ~= nearby or unit.items) then
                                    local unavailable = entry.lootAvailable == false or unit.lootAvailable == false
                                    Line(unavailable and "Loot data unavailable." or "No drops recorded for this unit.", "muted", 16)
                                end
                            else
                                local matched = false
                                for _, item in ipairs(items) do
                                    if Match(item, nameMatch) then matched = true Line(nil, nil, 16, nil, item) end
                                end
                                if not matched and classFilter then
                                    Line("No recorded drops match this class.", "muted", 16)
                                end
                            end
                        end
                    end
                end
            end
        end
        if upgrades then
            local sources = DropSources(query, Match, showNearby)
            DrawUpgrades(Line, sources, loading, waiting)
        else
            if showNearby then UnitLines(nearby, "Nearby rares and elites", model.unitKeys) end
            UnitLines(model, hits > 0 and (mode == "area" and "Area sources" or "Quest sources"))
            if waiting then frame.footer:SetText("Checking item quality…") end
            if hits == 0 and not notice and (mode == "area" or qualityFilter or rankFilter or query ~= "") then
                Line(waiting and "Checking item quality…" or "No matching creatures or drops.", "muted")
            end
        end
    end

    local function InspectSite(site)
        local entry, unit = model, site.unit
        local detail = {site=site}
        entry.detail = detail
        frame.scroll:SetVerticalScroll(0)
        for _, source in ipairs(entry.units or EMPTY) do
            if source.key == unit.key and source.items then detail.items = source.items break end
        end
        local function Active()
            return frame:IsShown() and model == entry and entry.detail == detail
        end
        if not detail.items and not locations.ScanUnitDrops({unit}, Active, function(loot)
            if not Active() then return end
            detail.items = UnitItems(locations, unit, loot[unit.key])
            Render()
        end) then detail.items = EMPTY end
        Render(unit)
    end

    Render = function(clicked)
        if not frame or not frame:IsShown() or not (gearSource or model) then return end
        visiblePicks = {}
        local auctions = gearSource == "auction"
        local professions = gearSource == "professions"
        frame.title:SetText(professions and "Profession upgrades" or auctions and "Auction House upgrades" or gearSource and "Quest gear" or model.title)
        frame.hint:SetText(professions and "Filter gear, professions or crafters" or auctions and "Filter items or slots" or gearSource and "Filter quests, sources or gear"
            or "Filter creatures, objects or drops")
        frame.rarity:SetShown(gearSource ~= "quests")
        local rank = not auctions and not professions and rankFilter
        frame.rarity:SetText(qualityFilter and rank and "Rarity · 2"
            or (qualityFilter or rank) and "Rarity · 1" or "Rarity")
        frame.loadout:SetShown(gearSource == "quests")
        frame.classPicker:SetShown(not upgrades)
        frame.picker:SetShown(not upgrades)
        frame.questGear:SetEnabled(gearSource ~= "quests")
        frame.questGear:ClearAllPoints()
        if upgrades then frame.questGear:SetPoint("RIGHT", frame.auction, "LEFT", -4, 0)
        else frame.questGear:SetPoint("TOPRIGHT", -12, -99) end
        frame.questGear:SetWidth(upgrades and 82 or 99)
        frame.auction:SetShown(upgrades)
        frame.auction:SetEnabled(not auctions)
        frame.budget:SetShown(auctions)
        frame.professions:SetShown(upgrades)
        frame.professions:SetEnabled(not professions)
        frame.crafters:SetShown(professions)
        frame.waypoints:SetShown(upgrades and not auctions and not professions)
        frame.waypoints:SetEnabled(not protectedLoadout)
        frame.quest:SetEnabled(gearSource ~= nil or mode ~= "quest")
        frame.area:SetEnabled(gearSource ~= nil or mode ~= "area")
        frame.area:SetShown(dungeon == nil or (previewKey ~= nil and not upgrades))
        frame.dungeon:SetText(upgrades and "Dungeon" or "Local")
        frame.dungeon:SetEnabled(gearSource ~= nil or mode ~= "dungeon")
        frame.dungeon:SetShown(dungeon ~= nil and (not previewKey or upgrades))
        local query = (frame.search:GetText() or ""):lower():match("^%s*(.-)%s*$")
        frame.hint:SetShown(query == "")
        local used, height = 0, 2
        frame.portraitRows = {}
        local function Line(text, style, inset, action, item, wrap, pick)
            used = used + 1
            local row = rows[used]
            if not row then row = CreateRow(frame.content, HoverUnit) rows[used] = row end
            row.mapUnit = nil
            local itemID = item and item.id
            if GameTooltip:IsOwned(row) and (row.lootItem ~= item or row.upgrade and not pick) then GameTooltip:Hide() end
            row.itemID, row.lootItem, row.upgrade = itemID, item, pick or false
            row.guildDungeon = not gearSource and mode == "dungeon" and dungeon or nil
            row:SetScript("OnClick", action)
            row:EnableMouse(action ~= nil or itemID ~= nil)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", frame.content, "TOPLEFT", inset or 0, -height)
            row:SetPoint("TOPRIGHT", frame.content, "TOPRIGHT", 0, -height)
            local portrait = style == "creature"
            if row.share then
                row.share:Hide()
                row.label:SetPoint("RIGHT", -3, 0)
            end
            LayoutLootRow(row, item, portrait)
            if style == "quests" then
                if not row.share then
                    row.share = Button(row, "Share", 74, function() addon.PartyShare.StartDungeon(dungeon) end)
                    row.share:SetPoint("RIGHT", -3, 0)
                end
                row.label:SetPoint("RIGHT", -82, 0)
                row.share:Show()
            end
            local multiline = portrait or wrap == true or addon.WindowLayout.scale > 1
            row.label:SetWordWrap(multiline)
            row.label:SetText(item and ItemText(item, pick) or text)
            if portrait or style == "heading" or style == "quests" then row.label:SetTextColor(.96, .80, .45)
            elseif style == "muted" then row.label:SetTextColor(.68, .77, .78)
            else row.label:SetTextColor(.93, .95, .95) end
            local rowHeight = multiline and math.max(ROW, row.label:GetStringHeight() + 5) or ROW
            if style == "quests" then rowHeight = math.max(rowHeight, 27) end
            if portrait then
                rowHeight = math.max(rowHeight, PORTRAIT_SIZE + 4)
                row.portraitTop = height
                frame.portraitRows[#frame.portraitRows + 1] = row
            end
            row:SetHeight(rowHeight)
            row:Show()
            height = height + rowHeight
            return row
        end
        openUnit, hoverRow, previewVisible = nil, nil, nil
        local guide = mode == "dungeon" and addon.DungeonGuides and addon.DungeonGuides[dungeon]
        local showGuide = guide and not upgrades and not gearSource
        if not showGuide or not guideOpen then mapExpanded = false end
        if mapExpanded and type(mapSettings.dungeonWindow) ~= "table" then mapSettings.dungeonWindow = {} end
        frame.dragHeader.resizeTarget = mapExpanded and mapSettings.dungeonWindow or nil
        frame.dragHeader.minH = mapExpanded and MIN_GUIDE_HEIGHT or 240
        local width = addon.WindowLayout.Fit(frame, WIDTH, showGuide and guideOpen and 650 or HEIGHT,
            mapExpanded and ExpandedSize)
        frame.content:SetWidth(width - 41)
        local mapHeight, multiple
        if showGuide and guideOpen and frame:GetHeight() >= MIN_GUIDE_HEIGHT then
            if not guideMap then
                guideMap = addon.CreateDungeonMap(frame, mapSettings)
                guideMap.inspect = InspectSite
                guideMap:SetPoint("TOP", frame, "TOP", 0, -151)
                guideMap.caption = frame.mapTitle
                guideMap.canvas.toggleSize = function()
                    if sizing or frame.dragHeader.moving then return end
                    mapExpanded = not mapExpanded
                    Render()
                end
                guideMap.grips = {MapGrip(true), MapGrip(false)}
            end
            guideMap.expanded = mapExpanded
            for _, grip in ipairs(guideMap.grips) do grip:SetShown(mapExpanded) end
            local large = mapExpanded and guideMap.largeWidth
            mapHeight, multiple = guideMap:Display(dungeon, guide, dungeonMap, large or width - MAP_INSET,
                large and large / 1.5 or math.min(width * .67, frame:GetHeight() - GUIDE_SPACE), model.mapUnits)
        end
        if guideMap and not mapHeight then guideMap:Hide() end
        frame.nextMap:SetShown(multiple == true)
        frame.mapTitle:SetShown(mapHeight ~= nil)
        -- Floors can change height on wheel or hover without rebuilding the list.
        if mapHeight then frame.scroll:SetPoint("TOPLEFT", guideMap, "BOTTOM", 10 - width/2, -5)
        else frame.scroll:SetPoint("TOPLEFT", 10, -130) end
        if clicked and model and model.detail and clicked ~= model.detail.site.unit then model.detail = nil end
        local detail = mapHeight and model.detail
        if detail then
            local site = detail.site
            local title = (site.chest and "Chest" or site.boss and "Boss" or "Creature") .. " · " .. site.label
            local row = Line("−  " .. title, site.chest and "heading" or "creature", 0, function()
                model.detail = nil
                Render()
            end)
            row.creatureID = site.npcID
            Line(("Possible spawn · %.1f, %.1f"):format(site.x*100,site.y*100), "muted", 12)
            if not detail.items then Line("Looking up recorded drops…", "muted", 12)
            elseif #detail.items == 0 then Line("No recorded loot available.", "muted", 12)
            else
                for _, item in ipairs(detail.items) do Line(nil, nil, 12, nil, item) end
            end
        end
        if showGuide and query == "" then
            DrawGuide(guide, Line)
            if guideOpen or (model.notice and not model.loading) then
                Line("Featured drops  ·  Hover for source", "heading")
                for _, item in ipairs(guide.drops) do Line(nil, nil, 6, nil, item, true) end
                if guideOpen then
                    local offset = height + ROW
                    Line("Browse drops by enemy  >", "heading", 0, function() frame.scroll:SetVerticalScroll(offset) end)
                end
            end
        end
        if auctions then DrawAuctions(Line, query)
        elseif professions then DrawCrafts(Line, query)
        elseif gearSource then DrawQuestGear(Line, query)
        else DrawLoot(Line, query) end
        if upgrades and routeMessage then frame.footer:SetText(routeMessage) end
        local viewHeight = frame.scroll:GetHeight()
        frame.content:SetHeight(math.max(viewHeight, height))
        frame.scroll:SetVerticalScroll(math.min(frame.scroll:GetVerticalScroll(), math.max(0, height - viewHeight)))
        for i = used + 1, #rows do rows[i]:Hide() end
        UpdatePortraits(frame)
        -- Remember the preview across the trip from the enemy list to the map.
        -- Clear it on a deliberate row toggle or when filtering out that enemy.
        if not previewVisible or clicked or not mapHeight then previewUnit = nil end
        if mapHeight then
            guideMap:SetSources(detail and detail.site.unit or openUnit, hoverRow and hoverRow.mapUnit, clicked,
                mapExpanded and previewUnit)
        elseif showGuide and guideOpen and frame:GetHeight() < MIN_GUIDE_HEIGHT then
            frame.footer:SetText("Make the window taller to see the map.")
        end
    end

    local function StartDrops(entry)
        local units = entry.units
        if not units or #units == 0 then return end
        local area = entry.mode == "area"
        local browse = area or entry.mode == "dungeon"
        entry.unitKeys = {}
        for _, unit in ipairs(units) do
            entry.unitKeys[unit.key] = true
            if not browse then
                unit.items = UnitItems(locations, unit)
                if entry.expanded == nil and unit.searchLoot then entry.expanded = unit.key end
            end
        end
        if browse then entry.units = EMPTY end
        local function Active() return frame:IsShown() and model == entry end
        entry.loading = true
        if not locations.ScanUnitDrops(units, Active, function(loot)
            if not Active() then return end
            if browse then
                local sources, keys = {}, {}
                for _, unit in ipairs(units) do
                    local items = loot[unit.key]
                    if items and next(items) then
                        unit.items = UnitItems(locations, unit, items)
                        sources[#sources + 1], keys[unit.key] = unit, true
                    end
                end
                entry.units, entry.unitKeys = sources, keys
                if #sources == 0 then entry.notice = "No drops are recorded for this " .. entry.mode .. "."
                else entry.expanded = sources[1].key end
            else
                for _, unit in ipairs(units) do unit.items = UnitItems(locations, unit, loot[unit.key]) end
            end
            entry.loading, entry.lootAvailable = false, true
            if area then LoadNearbyDrops() end
            Render()
        end) then
            entry.loading, entry.lootAvailable = false, false
            if browse then
                entry.notice = "Recorded loot is unavailable for this " .. entry.mode .. "."
                entry.unitKeys = nil
                if area then LoadNearbyDrops() end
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
        if gearSource or dungeon or mode == "creature" or not frame:IsShown() then return end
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
        if upgrades and model ~= entry then gearItems, equipmentPending = {}, {} end
        model, models[entry.mode] = entry, entry
    end

    Refresh = function()
        if not frame or not frame:IsShown() then return end
        if gearSource then Render() return end
        local cached = models[mode]
        if mode == "creature" then
            Render()
            return
        elseif mode ~= "quest" then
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
                    if inDungeon then entry.mapUnits = units end
                    entry.loading, entry.available, entry.units = false, true, units
                    entry.notice = #units == 0 and ("No loot sources are mapped to this " .. scope .. " in the database.") or nil
                    StartDrops(entry)
                    Render()
                end
                local scanning
                if inDungeon then scanning = locations.ScanDungeonLootUnits(key, dungeonMap, Active, Loaded)
                elseif key then scanning = locations.ScanAreaLootUnits(key, Active, Loaded) end
                if key and not scanning then
                    entry.loading, entry.notice = false,
                        (inDungeon and "Dungeon" or "Area") .. " loot requires QuestieDB or ForeverDB."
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
                elseif not units then entry.notice = "Creature and drop details require QuestieDB or ForeverDB."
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

    local function UpdateLocation(onOpen, preview)
        local current = locations.CurrentDungeon()
        previewKey = preview and preview ~= current and preview or nil
        local key = preview or current
        local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        map = Readable(map) and type(map) == "number" and map or nil
        local priorArea = areaMap
        areaMap, areaName = nil, nil
        if not key then areaMap, areaName = locations.RegionMap(map) end
        if not key or key ~= current then map = nil end
        if key == dungeon and map and (not dungeonMap or (key and key:match("^instance:"))) and dungeonMap ~= map then
            models.dungeon = nil
        end
        dungeonMap = map or (key == dungeon and dungeonMap) or nil
        if key ~= dungeon or onOpen then
            if not preview then guideOpen = false end
            dungeon, dungeonName = key, locations.DungeonLabel(key)
            mode = key and "dungeon" or "area"
            if frame then frame.search:SetText(""); frame.scroll:SetVerticalScroll(0) end
        elseif priorArea ~= areaMap and mode == "area" then
            frame.scroll:SetVerticalScroll(0)
        end
    end

    local function CloseDrawer(self)
        dungeonLog = nil
        self.portraitRows = {}
        UpdatePortraits(self)
        mapExpanded, previewUnit = false, nil
        self:SetScript("OnUpdate", nil)
        self:UnregisterAllEvents()
        RestoreGearSetProtection()
        frame.plan, frame.requests, visiblePicks, routeMessage = nil, nil, {}, nil
        if gearSource then SetUpgrades(false) end
        if model and model.loading then models[model.mode] = nil end
        if model then model.detail = nil end
        model = nil
        ClearNearby()
        dataQueue, pendingData = nil, {}
        gearTypes, classLimits = {}, {}
        gearItems, equipmentPending = {}, {}
        for id, quality in pairs(itemQualities) do if quality == false then itemQualities[id] = nil end end
    end

    local function Build()
        frame = CreateFrame("Frame", "QuestLoomLootDrawer", owner, "BackdropTemplate")
        frame:Hide()
        frame.dragHeader = addon.DragWindow(frame, "LootDrawer", 36, 36, function()
            mapSettings.dungeonMapWidth, mapSettings.dungeonWindow, mapExpanded = nil, nil, false
            controller:Place()
        end)
        addon.WindowLayout.Resizable(frame, WIDTH, 240, Render)
        local grip = frame.dragHeader.grip
        grip:SetSize(20, 20)
        grip:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("Drag to resize the entire window.")
            GameTooltip:Show()
        end)
        grip:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        addon.WindowLayout.Fit(frame, WIDTH, HEIGHT)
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
        frame.quest = Button(frame, "Quest", 56, function() SelectMode("quest") end)
        frame.quest:SetPoint("TOPLEFT", 10, -39)
        frame.area = Button(frame, "Area", 64, function()
            if previewKey then
                UpdateLocation(true)
                Refresh()
                UpdateNearby()
            else SelectMode("area") end
        end)
        frame.area:SetPoint("LEFT", frame.quest, "RIGHT", 3, 0)
        frame.dungeon = Button(frame, "Dungeon", 64, function() SelectMode("dungeon") end)
        frame.dungeon:SetPoint("LEFT", frame.quest, "RIGHT", 3, 0)
        frame.picker = Button(frame, "Dungeons", 81, function(button)
            addon.CreateContextMenu(button, function(_, menu)
                if menu.SetScrollMode then menu:SetScrollMode(390) end
                for _, group in ipairs(locations.DungeonGroups) do
                    menu:CreateTitle(group.name)
                    for _, row in ipairs(group.entries) do
                        local key = row.key
                        local guide = addon.DungeonGuides[key]
                        menu:CreateButton(row[1] .. "  ·  Lv " .. guide.levels, function()
                            controller:ShowDungeon(key, true)
                        end)
                    end
                end
            end)
        end)
        frame.picker:SetPoint("LEFT", frame.quest, "RIGHT", 70, 0)
        frame.nextMap = Button(frame, "Next map", 84, NextMap)
        frame.nextMap:SetPoint("TOPRIGHT", -12, -127)
        frame.mapTitle = Label(frame, "GameFontHighlightSmall")
        frame.mapTitle:SetPoint("TOPLEFT", 12, -132)
        frame.mapTitle:SetPoint("TOPRIGHT", -100, -132)
        frame.mapTitle:SetWordWrap(false)
        frame.classPicker = Button(frame, "Class", 110, ClassMenu)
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
        frame.hint:SetPoint("RIGHT", -5, 0)
        frame.hint:SetWordWrap(false)
        frame.hint:SetText("Filter creatures, objects or drops")
        search:SetScript("OnTextChanged", function(_, user)
            if user then
                if auctionScan then auctionScan.limit = AUCTION_PAGE end
                if not gearSource and mode == "creature" then
                    mode = dungeon and "dungeon" or "area"
                    frame.scroll:SetVerticalScroll(0)
                    Refresh()
                    UpdateNearby()
                    return
                end
                if model then model.filteredExpanded = nil end
                nearby.filteredExpanded = nil
                frame.scroll:SetVerticalScroll(0)
                Render()
            end
        end)
        search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        frame.upgrades = Button(frame, "Find upgrades", 112, function()
            local leaving = gearSource
            SetUpgrades(not upgrades)
            if leaving then frame.search:SetText("") Refresh() UpdateNearby() end
        end)
        frame.upgrades:SetPoint("TOPLEFT", 10, -99)
        frame.compare = Button(frame, "Item level…", 99, ComparisonMenu)
        frame.compare:SetPoint("TOPLEFT", 127, -99)
        frame.professions = Button(frame, "Professions", 112, function()
            RestoreGearSetProtection()
            gearSource, frame.plan = "professions", nil
            frame.search:SetText("")
            SetUpgrades(true)
        end)
        frame.professions:SetPoint("TOPLEFT", 10, -99)
        frame.crafters = Button(frame, "Crafters…", 99, function(button)
            addon.CreateContextMenu(button, function(_, menu)
                local function Option(label, value)
                    menu:CreateRadio(label, function() return craftScope == value end, function()
                        craftScope, craftScan = value, nil
                        frame.crafters:SetText(value == "all" and "Crafters…" or value == "player" and "Me only…" or "Account…")
                        FilterChanged()
                    end)
                end
                menu:CreateTitle("Known recipes")
                Option("Me, my alts and guildmates", "all")
                Option("Me and my alts", "account")
                Option("Only me", "player")
                local requests = addon.CharacterMail.CraftRequests()
                if #requests > 0 then
                    if menu.SetScrollMode then menu:SetScrollMode(350) end
                    menu:CreateTitle("Cancel queued mail")
                    for _, request in ipairs(requests) do
                        menu:CreateButton(request.name .. " · " .. request.address, function()
                            addon.CharacterMail.CancelCraftRequest(request)
                        end)
                    end
                end
            end)
        end)
        frame.crafters:SetPoint("TOPRIGHT", -12, -99)
        frame.questGear = Button(frame, "Quest gear", 99, function() controller:ShowQuestGear() end)
        frame.questGear:SetPoint("TOPRIGHT", -12, -99)
        frame.auction = Button(frame, "Auction House", 104, function()
            RestoreGearSetProtection()
            gearSource, frame.plan = "auction", nil
            showPurchase = false
            frame.search:SetText("")
            SetUpgrades(true)
        end)
        frame.auction:SetPoint("TOPRIGHT", -12, -39)
        frame.budget = Button(frame, "All prices…", 99, function(button)
            addon.CreateContextMenu(button, function(_, menu)
                local function Option(label, value)
                    menu:CreateRadio(label, function() return affordableOnly == value end, function()
                        affordableOnly = value
                        frame.budget:SetText(value and "Affordable…" or "All prices…")
                        FilterChanged()
                    end)
                end
                menu:CreateTitle("Buyout price")
                Option("All prices", nil)
                Option("Affordable only", true)
            end)
        end)
        frame.budget:SetPoint("TOPRIGHT", -12, -99)
        frame.loadout = Button(frame, "Loadout…", 82, LoadoutMenu)
        frame.loadout:SetPoint("TOPRIGHT", -12, -69)
        frame.waypoints = Button(frame, "Waypoints…", 99, WaypointMenu)
        frame.waypoints:SetPoint("TOPRIGHT", -12, -99)
        local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
        frame.scroll = scroll
        scroll:SetPoint("TOPLEFT", 10, -130)
        scroll:SetPoint("BOTTOMRIGHT", -31, 27)
        frame.content = CreateFrame("Frame", nil, scroll)
        frame.content:SetSize(WIDTH - 41, 1)
        frame.portraits, frame.portraitRows = {}, {}
        scroll:SetScrollChild(frame.content)
        scroll:HookScript("OnVerticalScroll", function() UpdatePortraits(frame) end)
        frame.footer = Label(frame, "GameFontDisableSmall")
        frame.footer:SetPoint("BOTTOMLEFT", 12, 10)
        frame.footer:SetPoint("BOTTOMRIGHT", -20, 10)
        frame.footer:SetWordWrap(false)
        frame:SetScript("OnHide", CloseDrawer)
        frame:SetScript("OnEvent", function(_, event, name, success)
            if event == "CALENDAR_UPDATE_EVENT_LIST" then
                local active = availability.NoblegardenActive()
                if active ~= noblegarden then noblegarden = active Render() end
                return
            end
            if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
                local scan = auctionScan
                if scan and Readable(name) and scan.pending[name] then
                    scan.pending[name] = nil
                    if Readable(success) and success ~= false then gear.ReadAuction(scan, name, metric)
                    else scan.incomplete = true end
                    scan.picks = nil
                    if scan.ready then RefreshFilteredSoon() end
                end
                if scan and scan.equipment and Readable(name) and scan.equipment[name] then scan.picks = nil end
                if gearSource == "quests" and frame.plan and Readable(name) and frame.plan.pending[name] then RefreshFilteredSoon() end
                ItemDataReady(name, success)
                return
            end
            if nearbyEvents[event] then QueueNearbyUpdate() return end
            if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP"
                or event == "BAG_UPDATE_DELAYED" or event == "PLAYER_MONEY" then
                if auctionScan and event ~= "PLAYER_MONEY" then auctionScan.picks = nil end
                if upgrades then RefreshFilteredSoon()
                elseif event == "PLAYER_LEVEL_UP" or event == "BAG_UPDATE_DELAYED" then RefreshPickups() end
                return
            end
            if event == "ADDON_LOADED" and name == "AuctionDB" then AuctionChanged() return end
            if event == "ADDON_LOADED" and name ~= "QuestieDB" and name ~= "ForeverDB" then return end
            if event == "QUEST_DATA_LOAD_RESULT" and mode == "dungeon" and not gearSource then
                if not dungeonLog or not Readable(name) then return end
                local relevant = false
                for _, quest in ipairs(dungeonLog.quests) do
                    if quest.id == name then relevant = true break end
                end
                if not relevant then return end
            end
            dungeonLog = nil
            if event == "GROUP_ROSTER_UPDATE" then
                if mode == "dungeon" and not upgrades then RefreshFilteredSoon() end
                return
            end
            local zoneChanged = event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA"
            if zoneChanged then
                ClearNearby()
                UpdateClassFilter()
                UpdateLocation()
                if mode == "dungeon" and model and model.key == dungeon and models.dungeon == model then
                    Render()
                    return
                end
            elseif event == "ADDON_LOADED" then
                models = {}
                ClearNearby()
            elseif gearSource then RefreshFilteredSoon() return
            elseif mode ~= "quest" then
                if mode == "dungeon" then RefreshFilteredSoon() end
                return
            end
            Refresh()
            if zoneChanged or event == "ADDON_LOADED" then UpdateNearby() end
        end)
    end

    function controller.SetQuest(_, id, title, action)
        if not id then title, action = nil, nil end
        if questID == id and questName == title and questAction == action then return end
        if not gearSource and questID ~= id and frame and mode == "quest" then
            frame.search:SetText("")
            frame.scroll:SetVerticalScroll(0)
        end
        questID, questName, questAction = id, title, action
        if not gearSource and mode == "quest" then Refresh() end
    end

    function controller.Close(_)
        if frame then frame:Hide() end
    end

    function controller.RefreshWaypoints(_)
        if frame and frame:IsShown() and upgrades then
            routeMessage = nil
            RefreshFilteredSoon()
        end
    end

    function controller:ShowQuestGear()
        gearSource = "quests"
        if not frame then Build() end
        frame.requests = {}
        frame.search:SetText("")
        SetUpgrades(true)
        if not frame:IsShown() then self:Toggle() end
    end

    function controller:ShowDungeon(key, expand)
        if not locations.DungeonLabel(key) then return end
        if not frame then Build() end
        if upgrades then SetUpgrades(false) end
        if guideMap then guideMap:Hide() end
        guideOpen, mapExpanded, previewUnit = expand, false, nil
        qualityFilter, rankFilter = nil, nil
        frame.rarity:SetText("Rarity")
        if frame:IsShown() then
            ClearNearby()
            UpdateLocation(true, key)
            Refresh()
        else self:Toggle(key) end
    end

    function controller:ShowCreature(id)
        if not id then return end
        self:Close()
        if not frame then Build() end
        if upgrades then SetUpgrades(false) end
        qualityFilter, rankFilter = nil, nil
        frame.rarity:SetText("Rarity")
        self:Toggle(nil, locations.ObservedLootUnit(id))
    end

    function controller:Toggle(preview, creature)
        if frame and frame:IsShown() then self:Close() return end
        if not frame then Build() end
        UpdateClassFilter()
        noblegarden = availability.NoblegardenActive()
        UpdateLocation(true, preview)
        if creature then
            mode = "creature"
            frame.search:SetText(creature.name)
        end
        controller:Place()
        frame:Show()
        keepVisible()
        if not frame.dragHeader.detached then
            local elapsed = 0
            Anchors(19)
            frame:SetScript("OnUpdate", function(drawerFrame, dt)
                elapsed = elapsed + dt
                local fraction = math.max(0, 1 - elapsed / .16)
                Anchors(19 * fraction * fraction)
                if fraction == 0 or frame.dragHeader.detached then drawerFrame:SetScript("OnUpdate", nil) end
            end)
        end
        for _, event in ipairs({"ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "CALENDAR_UPDATE_EVENT_LIST",
            "QUEST_LOG_UPDATE", "QUEST_DATA_LOAD_RESULT", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "GROUP_ROSTER_UPDATE",
            "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "PLAYER_MONEY",
            "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED"}) do
            pcall(frame.RegisterEvent, frame, event)
        end
        for event in pairs(nearbyEvents) do pcall(frame.RegisterEvent, frame, event) end
        if creature then
            -- Look up this exact NPC even when the player is in another zone.
            Use({mode=mode, title=dungeonName or areaName or "Creature loot", lines=EMPTY,
                units={creature}, available=true})
            StartDrops(model)
            Render()
        else
            Refresh()
            UpdateNearby()
        end
    end
    return controller
end
