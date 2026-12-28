local _, addon = ...
local View = {}
addon.CharacterInventoryView = View

local storage = addon.CharacterStorage
local frame, selected, tabPage = nil, nil, 1
local TITLE = "Characters · Bank, bags and mail"
local SLOT, GAP, TAB_WIDTH = 34, 5, 113
local RECIPE_HEIGHT = 19
local LIGHT = { .82, .86, .85 }
local GOLD = { 1, .83, .31 }
local LINK = { .65, .83, 1 }
local WHITE = "Interface\\Buttons\\WHITE8X8"
local Render

local function Text(parent, template, color)
    local text = parent:CreateFontString(nil, "OVERLAY", template)
    addon.WindowLayout.Font(text, template)
    text:SetJustifyH("LEFT")
    text:SetTextColor(unpack(color or LIGHT))
    return text
end

local function Button(parent, label, width, callback)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 23)
    button:SetText(label)
    button:SetScript("OnClick", callback)
    return button
end

local function HideTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function CharacterTitle(record)
    local name = storage.CharacterName(record)
    return record.realm and record.realm ~= "" and (name .. " · " .. record.realm) or name
end

local function ItemTooltip(button)
    local item = button.item
    if not item then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(item.link or ("item:" .. item.id))
    if item.count > 1 then GameTooltip:AddLine("Stack of " .. item.count, .75, .82, .83) end
    if item.favorite then GameTooltip:AddLine("Favorite", 1, .81, .30) end
    if frame.character.realm == frame.currentRealm then
        addon.BagAuctionHighlights.AddSnapshotPrices(GameTooltip, item, frame.character.faction)
    elseif frame.character.realm and frame.character.realm ~= "" then
        GameTooltip:AddLine("Auction data is for your current realm.", .75, .82, .83, true)
    end
    GameTooltip:Show()
end

local function CreateSlot(parent)
    local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
    button:SetSize(SLOT, SLOT)
    button:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    button:SetBackdropColor(.14, .13, .11, .95)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 2, -2)
    button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    button.icon:SetTexCoord(.07, .93, .07, .93)
    button.count = Text(button, "NumberFontNormal", {1,1,1})
    button.count:SetPoint("BOTTOMRIGHT", -3, 2)
    button.star = button:CreateTexture(nil, "OVERLAY")
    button.star:SetPoint("TOPLEFT", 2, -2)
    button.star:SetSize(12, 12)
    button.star:SetAtlas("auctionhouse-icon-favorite")
    button:SetScript("OnEnter", ItemTooltip)
    button:SetScript("OnLeave", HideTooltip)
    return button
end

local function DrawSlot(button, item)
    button.item = item
    local quality = item and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[item.quality]
    if quality and item.quality > 1 then button:SetBackdropBorderColor(quality.r, quality.g, quality.b)
    else button:SetBackdropBorderColor(.40, .36, .28) end
    button.icon:SetTexture(item and (item.icon or "Interface\\Icons\\INV_Misc_QuestionMark") or nil)
    button.count:SetText(item and item.count > 1 and item.count or "")
    button.star:SetShown(item and item.favorite == true or false)
    button:EnableMouse(item ~= nil)
    button:Show()
    if GameTooltip:IsOwned(button) then
        if item then ItemTooltip(button) else GameTooltip:Hide() end
    end
end

function View.RefreshAuction()
    if not frame or not frame:IsShown() or not frame.character then return end
    local highlights = addon.BagAuctionHighlights
    local record = frame.character
    local cache = record.realm == frame.currentRealm and highlights.PriceContext(record.faction) or nil
    for _, button in ipairs(frame.slots) do highlights.ShowSnapshot(button, button.item, cache) end
end

local function SlotCount(container)
    if container.size then return container.size end
    -- A bank saved by an earlier QuestLoom version may only have filled slots.
    local last = 0
    for slot in pairs(container.items or {}) do
        if type(slot) == "number" then last = math.max(last, slot) end
    end
    return last
end

local function DrawHeading(label, template, color, x, y, width)
    frame.headingCount = frame.headingCount + 1
    local text = frame.headings[frame.headingCount]
    if not text then
        text = Text(frame.content, "GameFontHighlightSmall")
        frame.headings[frame.headingCount] = text
    end
    text:SetFontObject(template)
    addon.WindowLayout.Font(text, template)
    text:SetTextColor(unpack(color))
    text:ClearAllPoints()
    text:SetPoint("TOPLEFT", x, -y)
    text:SetWidth(width)
    text:SetText(label)
    text:Show()
    return text
end

local function DrawSection(snapshot, title, missing, x, y, width, isLive)
    local columns = math.max(1, math.floor((width + GAP) / (SLOT + GAP)))
    local slots = frame.slots
    local function Heading(label, template, color, height)
        local line = DrawHeading(label, template, color, x, y, width)
        y = y + math.max(height, line:GetStringHeight() + 4)
    end
    Heading(title, "GameFontNormalLarge", GOLD, 23)
    local status = snapshot and snapshot.at and (isLive and "Live" or "Last seen " .. date("%b %d at %H:%M", snapshot.at)) or missing
    Heading(status, "GameFontHighlightSmall", LIGHT, snapshot and 22 or 38)
    for _, container in ipairs(snapshot and snapshot.containers or {}) do
        local count = SlotCount(container)
        Heading(container.label, "GameFontHighlight", LIGHT, 19)
        for slot = 1, count do
            frame.slotCount = frame.slotCount + 1
            local button = slots[frame.slotCount]
            if not button then button = CreateSlot(frame.content) slots[frame.slotCount] = button end
            button.slot = slot
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", x + (slot - 1) % columns * (SLOT + GAP),
                -y - math.floor((slot - 1) / columns) * (SLOT + GAP))
            DrawSlot(button, container.items[slot])
        end
        if count > 0 then y = y + math.ceil(count / columns) * (SLOT + GAP) + 12 end
    end
    return y
end

local function SnapshotCounts(snapshot)
    if not snapshot then return end
    local counts = {}
    for _, container in ipairs(snapshot.containers or {}) do
        for _, item in pairs(container.items) do
            local stack = counts[item.id] or { count = 0, name = item.name }
            stack.count = stack.count + item.count
            counts[item.id] = stack
        end
    end
    return counts
end

local function MaterialLine(material, bags, bank)
    local names, carried, stored = {}, 0, 0
    local seen = {}
    for _, id in ipairs(material.items) do
        local bagStack, bankStack = bags and bags[id], bank and bank[id]
        if not seen[id] then
            local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
            if (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then
                name = material.name or (bagStack and bagStack.name) or (bankStack and bankStack.name) or ("Item " .. id)
            end
            names[#names + 1], seen[id] = name, true
            carried = carried + (bagStack and bagStack.count or 0)
            stored = stored + (bankStack and bankStack.count or 0)
        end
    end
    if material.currency then
        local api = _G.C_CurrencyInfo
        local currency = api and api.GetCurrencyInfo and api.GetCurrencyInfo(material.currency)
        names[#names + 1] = currency and currency.name or ("Currency " .. material.currency)
    end
    local count = table.concat(names, " or ")
    if count == "" then count = material.name end
    local stock = {}
    if #material.items > 0 then
        if bags then stock[#stock+1] = carried .. " in bags" end
        if bank then stock[#stock+1] = stored .. " in bank" end
    end
    return count .. " ×" .. material.quantity, table.concat(stock, " · ")
end

local function AddCraftingDetails(tooltip, details, character)
    local materials, requirements = details.materials, details.requirements
    if materials and #materials > 0 then
        local bags, bank = SnapshotCounts(character.bags), SnapshotCounts(character.bank)
        -- Forever can supply both characters' GUIDs before it supplies a realm name.
        local sameRealm = storage.SameRealm(frame.characterKey, character.realm)
        local unknownRealm = not character.realm or character.realm == "" or not frame.currentRealm or frame.currentRealm == ""
        local faction = sameRealm and character.faction
        local prices, ages, priced = {}, {}, false
        if sameRealm or unknownRealm then
            for i, material in ipairs(materials) do
                if #material.items > 0 then
                    local house
                    prices[i], ages[i], house = addon.BagAuctionHighlights.MaterialBuyout(material.items, faction)
                    if house then priced = true end
                end
            end
        end
        local title = "Materials per craft · " .. storage.CharacterName(character)
        tooltip:AddLine(" ")
        if priced then
            local label = faction and faction ~= "" and "AH min each" or "Current AH min each"
            tooltip:AddDoubleLine(title, label, 1, .83, .31, .6, .9, 1)
        else tooltip:AddLine(title, unpack(GOLD)) end
        for i, material in ipairs(materials) do
            local line, stock = MaterialLine(material, bags, bank)
            if priced and #material.items > 0 then
                tooltip:AddDoubleLine(line, prices[i] or "No buyout", .82, .86, .85, 1, 1, 1)
                if stock ~= "" or ages[i] then
                    tooltip:AddDoubleLine("  " .. stock, ages[i] and (ages[i] .. " ago") or "",
                        .66, .73, .74, .66, .73, .74)
                end
            else
                tooltip:AddLine(line .. (stock ~= "" and " · " .. stock or ""), .82, .86, .85, true)
            end
        end
    end
    if requirements and #requirements > 0 then
        tooltip:AddLine("Requires " .. table.concat(requirements, ", "), .82, .86, .85, true)
    end
end

local function ShowRecipeTooltip(button)
    local spell = "spell:" .. button.recipeID
    local knowledge = addon.ProfessionKnowledge
    local link = knowledge.RecipeLink(button.recipeID, button.recipe)
    local details = knowledge.CraftingDetails(button.recipeID, button.recipe)
    local tooltip = GameTooltip
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    local function ShowLink(value)
        local ok = pcall(tooltip.SetHyperlink, tooltip, value)
        return ok and (not tooltip.NumLines or tooltip:NumLines() > 0)
    end
    local output = details and details.outputID and details.materials and ("item:" .. details.outputID)
    if not (output and ShowLink(output)) and not ShowLink(link) and (link == spell or not ShowLink(spell)) then
        tooltip:SetText(button.recipe.name)
    end
    if details then AddCraftingDetails(tooltip, details, button.character) end
    tooltip:Show()
end

local function DrawRecipe(entry, x, y, width, height)
    frame.recipeCount = frame.recipeCount + 1
    local button = frame.recipeRows[frame.recipeCount]
    if not button then
        button = CreateFrame("Button", nil, frame.content)
        button.label = Text(button, "GameFontHighlight", LINK)
        button.label:SetPoint("LEFT", 4, 0)
        button.label:SetPoint("RIGHT", -4, 0)
        button.label:SetWordWrap(false)
        button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
        button:SetScript("OnEnter", ShowRecipeTooltip)
        button:SetScript("OnLeave", HideTooltip)
        button:SetScript("OnHide", HideTooltip)
        frame.recipeRows[frame.recipeCount] = button
    end
    if button.recipeID ~= entry.id or button.character ~= frame.character or button.recipe.link ~= entry.recipe.link then
        HideTooltip(button)
    end
    button.recipeID, button.recipe, button.character = entry.id, entry.recipe, frame.character
    button.label:SetText(entry.recipe.name)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", frame.content, "TOPLEFT", x, -y)
    button:SetSize(width, height)
    button:Show()
end

local function DrawProfessions(record, width)
    local knowledge, y = addon.ProfessionKnowledge, 0
    local profiles = knowledge.List(record)
    if #profiles == 0 then
        DrawHeading("Open a profession on this character to record its recipes.", "GameFontHighlight", LIGHT, 0, y, width)
        return 28
    end
    local query = (frame.recipeSearch:GetText() or ""):lower():match("^%s*(.-)%s*$")
    local columns = width >= 580 * addon.WindowLayout.scale and 2 or 1
    local rowHeight = math.max(RECIPE_HEIGHT, math.ceil(RECIPE_HEIGHT * addon.WindowLayout.scale))
    local columnWidth = width / columns
    for _, row in ipairs(profiles) do
        local skill, entries, learned = row.skill, {}, 0
        local matchProfession = row.name:lower():find(query, 1, true)
        for id, recipe in pairs(skill.recipes or {}) do
            if recipe.learned then
                learned = learned + 1
                if matchProfession or recipe.name:lower():find(query, 1, true) then
                    entries[#entries + 1] = { id = id, recipe = recipe }
                end
            end
        end
        if matchProfession or #entries > 0 then
            table.sort(entries, function(a, b)
                if a.recipe.name == b.recipe.name then return a.id < b.id end
                return a.recipe.name < b.recipe.name
            end)
            local title = DrawHeading(row.name .. " " .. knowledge.RankLabel(skill), "GameFontNormalLarge", GOLD, 0, y, width)
            y = y + math.max(24, title:GetStringHeight() + 5)
            local count = #entries < learned and (#entries .. " of " .. learned) or learned
            local status = skill.scannedAt and (count .. " learned · Last scanned " .. date("%b %d at %H:%M", skill.scannedAt))
                or "Open this profession to scan its recipe list."
            local line = DrawHeading(status, "GameFontHighlightSmall", LIGHT, 0, y, width)
            y = y + math.max(20, line:GetStringHeight() + 4)
            for index, entry in ipairs(entries) do
                DrawRecipe(entry, (index - 1) % columns * columnWidth + 2,
                    y + math.floor((index - 1) / columns) * rowHeight, columnWidth - 10, rowHeight)
            end
            y = y + math.ceil(#entries / columns) * rowHeight + 16
        end
    end
    if y == 0 then
        DrawHeading("No matching recipes.", "GameFontHighlight", LIGHT, 0, 0, width)
        return 28
    end
    return y
end

local function SetCharacter(entry, resetScroll)
    selected = entry.key
    if resetScroll then frame.scroll:SetVerticalScroll(0) end
    Render()
end

local function DrawTabs(characters, width)
    local perPage = math.max(1, math.floor((width - 70) / (TAB_WIDTH + 3)))
    local pages = math.max(1, math.ceil(#characters / perPage))
    if frame.locateCharacter then
        for i,entry in ipairs(characters) do
            if entry.key == selected then tabPage = math.ceil(i/perPage) break end
        end
        frame.locateCharacter = nil
    end
    tabPage = math.max(1, math.min(pages, tabPage))
    for index = 1, math.max(#frame.tabs, perPage) do
        local entry = index <= perPage and characters[(tabPage - 1) * perPage + index]
        local tab = frame.tabs[index]
        if entry then
            if not tab then
                tab = Button(frame, "", TAB_WIDTH, function(button) SetCharacter(button.entry, true) end)
                tab:SetScript("OnEnter", function(button)
                    local record = button.entry.record
                    GameTooltip:SetOwner(button, "ANCHOR_TOP")
                    GameTooltip:SetText(CharacterTitle(record))
                    GameTooltip:Show()
                end)
                tab:SetScript("OnLeave", HideTooltip)
                frame.tabs[index] = tab
            end
            tab.entry = entry
            tab:SetPoint("TOPLEFT", frame, "TOPLEFT", 15 + (index - 1) * (TAB_WIDTH + 3), -42)
            tab:SetText(entry.record.name)
            tab:SetEnabled(entry.record ~= frame.character)
            tab:Show()
        elseif tab then
            tab:Hide()
        end
    end
    frame.previous:SetShown(pages > 1)
    frame.next:SetShown(pages > 1)
    frame.previous:SetEnabled(tabPage > 1)
    frame.next:SetEnabled(tabPage < pages)
end

Render = function()
    if not frame or not frame:IsShown() then return end
    local characters = storage.Characters()
    local entry = characters[1]
    for _, character in ipairs(characters) do
        if character.key == selected then entry = character break end
    end
    local current = storage.Current()
    local record = entry and entry.record or {}
    frame.character, frame.currentRealm = record, current and current.realm
    frame.characterKey = entry and entry.key
    local panelWidth = addon.WindowLayout.Fit(frame, 790, 543)
    if frame.mailButton then
        local narrow = panelWidth < 455
        frame.mailButton:SetWidth(narrow and 92 or 125)
        if frame.recipes then frame.recipes:SetWidth(narrow and 92 or 125) end
        frame.questItems:SetWidth(narrow and 118 or 152)
        frame.questItems:SetText(narrow and "Quest items" or "Current quest items")
    end
    DrawTabs(characters, panelWidth)
    local nameInset = 14
    if frame.recipeSearch then
        frame.recipeSearch:SetShown(not not frame.showRecipes)
        if frame.showRecipes then
            local searchWidth = math.min(228, panelWidth * .42)
            frame.recipeSearch:SetWidth(searchWidth)
            nameInset = searchWidth + 45
        end
    end
    frame.characterName:SetPoint("TOPRIGHT", -nameInset, -75)
    if entry then
        frame.characterName:SetText(CharacterTitle(record))
    else
        frame.characterName:SetText("Waiting for character data.")
    end
    local width = panelWidth - 44
    frame.content:SetWidth(width)
    frame.slotCount, frame.headingCount, frame.recipeCount = 0, 0, 0
    local height
    if frame.mailButton then frame.mailButton:SetText(frame.showMail and "View inventory" or "View mail") end
    if frame.recipes then frame.recipes:SetText(frame.showRecipes and "View inventory" or "View recipes") end
    if frame.showMail then
        local title = record.mail and record.mail.partial and "Mail · Partial inbox" or "Mail"
        height = DrawSection(addon.CharacterMail.Snapshot(record), title,
            "Open this character's mailbox to confirm the inbox.", 0, 0, width)
    elseif frame.showRecipes then
        height = DrawProfessions(record, width)
    else
        local top = 0
        if entry then
            for _, row in ipairs(addon.CharacterMoney.Rows(record, characters)) do
                local line = DrawHeading(row.title .. "  ·  " .. row.meta, "GameFontHighlight", GOLD, 0, top, width)
                top = top + math.max(16, line:GetStringHeight()) + 4
            end
            top = top + 6
        end
        local sideBySide = width >= 610
        local bankWidth = sideBySide and math.floor(width * .54) - 10 or width
        local inventory = addon.QuestItems and addon.QuestItems.Get()
        local bankHeight = DrawSection(record.bank, "Personal bank", "Open this character's bank to scan it.", 0, top,
            bankWidth, entry and entry.current and inventory and inventory.bankLive)
        local bagHeight = DrawSection(record.bags, "Bags", "Log in on this character to scan their bags.",
            sideBySide and bankWidth + 20 or 0, sideBySide and top or bankHeight + 8,
            sideBySide and width - bankWidth - 20 or width, entry and entry.current and inventory and inventory.bagsKnown)
        height = math.max(bankHeight, bagHeight)
    end
    for index = frame.slotCount + 1, #frame.slots do
        frame.slots[index].item = nil
        frame.slots[index]:Hide()
    end
    for index = frame.headingCount + 1, #frame.headings do frame.headings[index]:Hide() end
    for index = frame.recipeCount + 1, #frame.recipeRows do frame.recipeRows[index]:Hide() end
    frame.content:SetHeight(math.max(1, height))
    frame.scroll:SetVerticalScroll(math.min(frame.scroll:GetVerticalScroll(), math.max(0, height - frame.scroll:GetHeight())))
    View.RefreshAuction()
end

local function CreatePanel()
    frame = CreateFrame("Frame", "QuestLoomCharacterInventory", UIParent, "BackdropTemplate")
    frame:SetFrameStrata("DIALOG")
    frame:SetPoint("CENTER")
    addon.DragWindow(frame, "Inventory", 38, 36)
    addon.WindowLayout.Resizable(frame, 380, 250, Render)
    frame:EnableMouse(true)
    frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    frame:SetBackdropColor(.075, .085, .087, .98)
    frame:SetBackdropBorderColor(.44, .37, .25, 1)
    frame.slots, frame.headings, frame.tabs, frame.recipeRows = {}, {}, {}, {}
    local title = Text(frame, "GameFontNormalLarge", GOLD)
    title:SetPoint("TOPLEFT", 15, -13)
    title:SetPoint("TOPRIGHT", -36, -13)
    title:SetWordWrap(false)
    title:SetText(TITLE)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -1)
    close:SetScript("OnClick", function() frame:Hide() end)

    frame.previous = Button(frame, "<", 23, function() tabPage = tabPage - 1 Render() end)
    frame.next = Button(frame, ">", 23, function() tabPage = tabPage + 1 Render() end)
    frame.next:SetPoint("TOPRIGHT", -15, -42)
    frame.previous:SetPoint("RIGHT", frame.next, "LEFT", -4, 0)
    frame.characterName = Text(frame, "GameFontHighlight")
    frame.characterName:SetPoint("TOPLEFT", 15, -75)
    frame.characterName:SetJustifyV("TOP")
    frame.characterName:SetWordWrap(false)

    frame.scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    frame.scroll:SetPoint("TOPLEFT", 15, -113)
    frame.scroll:SetPoint("BOTTOMRIGHT", -29, 44)
    frame.content = CreateFrame("Frame", nil, frame.scroll)
    frame.content:SetSize(1, 1)
    frame.scroll:SetScrollChild(frame.content)
    local questItems = Button(frame, "Current quest items", 152, function()
        frame:Hide()
        addon.Tracker.ShowQuestItems()
    end)
    frame.questItems = questItems
    questItems:SetPoint("BOTTOMLEFT", 15, 12)
    if addon.ProfessionKnowledge then
        local search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
        frame.recipeSearch = search
        search:SetPoint("TOPRIGHT", -29, -68)
        search:SetHeight(22)
        search:SetAutoFocus(false)
        search:SetMaxLetters(80)
        if search.Instructions then search.Instructions:SetText("Search recipes") end
        search:HookScript("OnTextChanged", function()
            if frame.showRecipes then
                frame.scroll:SetVerticalScroll(0)
                Render()
            end
        end)
        search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        search:Hide()
        local recipes = Button(frame, "View recipes", 125, function()
            frame.showMail = false
            frame.showRecipes = not frame.showRecipes
            if not frame.showRecipes then search:ClearFocus() end
            frame.scroll:SetVerticalScroll(0)
            Render()
        end)
        recipes:SetPoint("BOTTOMRIGHT", -20, 12)
        frame.recipes = recipes
    end
    if addon.CharacterMail then
        frame.mailButton = Button(frame, "View mail", 125, function()
            frame.showRecipes, frame.showMail = false, not frame.showMail
            if frame.recipeSearch then frame.recipeSearch:ClearFocus() end
            frame.scroll:SetVerticalScroll(0)
            Render()
        end)
        if frame.recipes then frame.mailButton:SetPoint("RIGHT",frame.recipes,"LEFT",-6,0)
        else frame.mailButton:SetPoint("BOTTOMRIGHT",-20,12) end
    end
    frame:SetScript("OnHide", function()
        if frame.recipeSearch then frame.recipeSearch:ClearFocus() end
        for _, button in ipairs(frame.recipeRows) do HideTooltip(button) end
        for _, button in ipairs(frame.slots) do
            HideTooltip(button)
            addon.BagAuctionHighlights.ShowSnapshot(button)
        end
    end)
end

function View.Show(character, recipes)
    addon.CharacterMoney.Refresh()
    if not frame then CreatePanel() end
    if not frame:IsShown() then selected, tabPage = nil, 1 end
    if type(character) == "string" then
        selected, tabPage = character, 1
        frame.locateCharacter = true
        frame.showMail = recipes == "mail" and addon.CharacterMail ~= nil
        if frame.recipeSearch and frame.showMail then frame.recipeSearch:ClearFocus() end
        frame.scroll:SetVerticalScroll(0)
        if frame.recipes then
            frame.showRecipes = recipes == true
        end
    end
    frame:Show()
    Render()
    if addon.QuestItems and addon.QuestItems.RefreshInventory then addon.QuestItems.RefreshInventory() end
end

function View.ToggleInventory()
    local current, key = storage.Current()
    if frame and frame:IsShown() and frame.character == current and not frame.showRecipes and not frame.showMail then
        frame:Hide()
        return
    end
    View.Show(key, false)
    frame.scroll:SetVerticalScroll(0)
end

storage.Listen(Render)
if addon.CharacterMail then
    addon.CharacterMail.Listen(function() if frame and frame.showMail then Render() end end)
end
