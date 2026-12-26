local _, addon = ...
local Space = {}
addon.LootSpace = Space

local bags = addon.BankWindow
local options, events, looting, queued, opened, watching, fullError
local waiting, dim, shades, pulses = {}, {}, {}, {}
local pulsing
local RECIPE, QUEST = 9, 12
local protectedClasses = {
    [1]=true, [2]=true, [4]=true, -- Containers, weapons and armor
    [RECIPE]=true, [QUEST]=true, [13]=true, -- Recipes, quest items and keys
}

local function Public(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    return Public(value) and type(value) == "number" and value >= 0 and value < math.huge
end

local function Record(value)
    return Public(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Visible(frame)
    return frame and not (frame.IsForbidden and frame:IsForbidden()) and frame:IsVisible()
end

-- Cache per comparison. A missing price is not a zero-copper item.
local function Details(scan, id)
    if scan.items[id] then return scan.items[id] end
    if waiting[id] then return end
    local _, _, quality, _, _, _, _, size, equip, _, price, class, _, binding, _, _, reagent = C_Item.GetItemInfo(id)
    if not (Number(quality) and Number(size) and size > 0 and Number(price) and Number(class)
        and Public(equip) and Public(binding) and Public(reagent)) then
        waiting[id] = true
        return
    end
    if binding == 0 or binding == 2 or binding == 3 then
        local minimum, at = addon.GuildCrafting.Price(id)
        if minimum and at and scan.now >= at and scan.now - at <= 7 * 86400 then price = math.max(price, minimum) end
    end
    local item = { price=price, size=size, quality=quality, equip=equip, class=class, reagent=reagent, room=0 }
    scan.items[id] = item
    return item
end

local function Needed(id, loss)
    local target = options.gatheringMinimums and options.gatheringMinimums[id]
    if not target then return false end
    local carried, stored = addon.Gathering.Counts(id)
    return carried + stored - loss < target
end

local function Eligible(scan, bag, slot, info)
    local id = info.itemID
    -- Dropping another copy of the loot would change the available stack
    -- space and can put the player right back in the same situation.
    if scan.items[id] and scan.items[id].incoming then return end
    if not Public(info.isBound) or info.isBound ~= false or not Public(info.hasNoValue) or info.hasNoValue ~= false
        or not Public(info.hasLoot) or info.hasLoot or not Public(info.isReadable) or info.isReadable
        or scan.quest[id] or Needed(id, info.stackCount) or addon.InventoryFavorites.IsFavorite(bag, slot) then return end
    local quest = C_Container.GetContainerItemQuestInfo(bag, slot)
    if not Public(quest) or (quest and (not Record(quest) or not Public(quest.isQuestItem) or quest.isQuestItem
        or not Public(quest.questID) or (quest.questID and quest.questID ~= 0))) then return end
    local item = Details(scan, id)
    -- Only ordinary sellable gray/white stacks. Protect gear, recipes, quest
    -- starters, containers and keys even when they have a vendor price.
    if not item or item.price <= 0 or item.quality > 1 or item.equip ~= "" or protectedClasses[item.class] then return end
    return item.price * info.stackCount
end

local function InspectBags(scan)
    local best
    for bag = 0, _G.NUM_TOTAL_BAG_FRAMES or NUM_BAG_SLOTS or 4 do
        local size = C_Container.GetContainerNumSlots(bag)
        if not Number(size) then return end
        if size > 0 then
            local free, family = C_Container.GetContainerNumFreeSlots(bag)
            if not Number(free) or not Public(family) then return end
            local reagent = Enum.BagIndex and bag == Enum.BagIndex.ReagentBag
            local general = not reagent and (family == 0 or (bag == 0 and family == nil))
            if free > 0 then
                if general then return end
                for _, loot in ipairs(scan.loot) do
                    local item = loot.item
                    local mask = C_Item.GetItemFamily and C_Item.GetItemFamily(loot.id)
                    if (reagent and item.reagent) or (Number(mask) and Number(family) and _G.bit
                        and _G.bit.band(mask, family) ~= 0) then item.room = math.huge end
                end
            end
            for slot = 1, size do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if Record(info) and Number(info.itemID) and Number(info.stackCount) and info.stackCount > 0
                    and Public(info.isLocked) and info.isLocked == false then
                    local item = scan.items[info.itemID]
                    if item then item.room = item.room + math.max(0, item.size - info.stackCount) end
                    local cost = general and Eligible(scan, bag, slot, info)
                    if cost and (not best or cost < best.cost) then
                        best = { bag=bag, slot=slot, cost=cost }
                    end
                end
            end
        end
    end
    return best
end

local function Assess()
    if addon.VendorRoute.FreeSlots() ~= 0 then return end
    local scan = { items={}, loot={}, quest=addon.QuestItems.Get().questTitlesByItem, now=GetServerTime() }
    local count = GetNumLootItems()
    if not Number(count) then return end
    for slot = 1, count do
        local link = _G.GetLootSlotLink(slot)
        local id = Public(link) and type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then
            local _, _, quantity, currency, _, locked, quest, questID = _G.GetLootSlotInfo(slot)
            if Number(quantity) and quantity > 0 and Public(currency) and not currency and Public(locked) and not locked
                and Public(quest) and Public(questID) then
                local item = Details(scan, id)
                if item then
                    item.incoming = true
                    scan.loot[#scan.loot+1] = { slot=slot, id=id, item=item, count=quantity,
                        important=quest or (questID and questID ~= 0) or scan.quest[id] or Needed(id, 0)
                            or item.quality >= 2 or item.class == RECIPE or item.class == QUEST }
                end
            end
        end
    end
    if #scan.loot == 0 then return end
    local best = InspectBags(scan)
    local blocked, suggest
    for _, loot in ipairs(scan.loot) do
        local item = loot.item
        if loot.count > item.room then
            blocked = true
            if best and loot.count <= item.room + item.size then
                if loot.important or item.price * loot.count > best.cost then suggest = best
                elseif item.price > 0 then dim[loot.slot] = true end
            end
        end
    end
    return blocked, suggest
end

local function Pulse(button)
    if pulsing == button then return end
    if pulsing then
        pulses[pulsing]:Stop()
        pulses[pulsing]:GetParent():Hide()
    end
    pulsing = button
    if addon.BagAuctionHighlights then addon.BagAuctionHighlights.SetLootSuggestion(button) end
    if not button then return end
    if not pulses[button] then
        local glow = button:CreateTexture(nil, "OVERLAY", nil, 7)
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        glow:SetPoint("TOPLEFT", button.icon or button, "TOPLEFT", -13, 13)
        glow:SetPoint("BOTTOMRIGHT", button.icon or button, "BOTTOMRIGHT", 13, -13)
        glow:SetVertexColor(1, .04, .04)
        local group = glow:CreateAnimationGroup()
        group:SetLooping("BOUNCE")
        local fade = group:CreateAnimation("Alpha")
        fade:SetFromAlpha(.25)
        fade:SetToAlpha(1)
        fade:SetDuration(.48)
        fade:SetSmoothing("IN_OUT")
        pulses[button] = group
    end
    pulses[button]:GetParent():Show()
    pulses[button]:Play()
end

local function FindButton(container, target)
    if not Visible(container) then return end
    local items, size = bags.BagSlots(container)
    if not items then return end
    for i = 1, size do
        local button = items[i]
        if Visible(button) then
            local bag, slot = button:GetBagID(), button:GetID()
            if Number(bag) and Number(slot) and bag == target.bag and slot == target.slot then
                target.button = button
                return
            end
        end
    end
end

-- A neutral veil belongs to QuestLoom. Do not change native row alpha,
-- item textures, click handlers or the enabled state of pooled buttons.
local function Shade(row)
    if not Visible(row) or not row.GetElementData then return end
    local data = row:GetElementData()
    if not Record(data) or not Number(data.slotIndex) or not dim[data.slotIndex] then return end
    if not shades[row] then
        local shade = row:CreateTexture(nil, "OVERLAY", nil, 7)
        shade:SetAllPoints()
        shade:SetColorTexture(.13, .13, .13, .65)
        shades[row] = shade
    end
    shades[row]:Show()
end

local function PaintLoot()
    for _, shade in pairs(shades) do shade:Hide() end
    local frame = _G.LootFrame
    if not next(dim) or not Visible(frame) then return end
    local box = frame.ScrollBox
    if box and box.ForEachFrame then
        if watching ~= box and box.RegisterCallback and box.Event and box.Event.OnUpdate then
            box:RegisterCallback(box.Event.OnUpdate, PaintLoot, events)
            watching = box
        end
        box:ForEachFrame(Shade)
    end
end

local function Clear()
    waiting, dim = {}, {}
    Pulse(nil)
    PaintLoot()
end

local function Refresh()
    queued = nil
    if not looting or not options.lootSpaceHints or bags.IsOpening() or InCombatLockdown() then
        Clear()
        return
    end
    waiting, dim = {}, {}
    local blocked, target = Assess()
    local opening = (blocked or fullError) and not opened
    if opening then
        opened = true
        _G.OpenAllBags()
    end
    if target then
        bags.ForEachBag(FindButton, target)
        if opening and not target.button and _G.OpenBag and _G.IsBagOpen and not _G.IsBagOpen(target.bag) then
            _G.OpenBag(target.bag)
            bags.ForEachBag(FindButton, target)
        end
    end
    Pulse(target and target.button)
    PaintLoot()
end

function Space.Queue()
    if looting and not queued then
        queued = true
        C_Timer.After(0, Refresh)
    end
end

function Space.Init(settings)
    if settings.lootSpaceHints == nil then settings.lootSpaceHints = true end
    options = settings
    if events or not (_G.GetLootSlotInfo and _G.GetLootSlotLink and _G.OpenAllBags and C_Container
        and C_Container.GetContainerItemQuestInfo and C_Container.GetContainerItemInfo and C_Item and C_Item.GetItemInfo) then return end
    events = CreateFrame("Frame")
    for _, event in ipairs({ "LOOT_OPENED", "LOOT_CLOSED", "LOOT_SLOT_CHANGED", "LOOT_SLOT_CLEARED",
        "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED",
        "PLAYER_LEAVING_WORLD", "UI_ERROR_MESSAGE",
        "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
        events:RegisterEvent(event)
    end
    events:SetScript("OnEvent", function(_, event, id, result)
        if event == "LOOT_CLOSED" or event == "PLAYER_LEAVING_WORLD" then
            looting = false
            Clear()
            return
        elseif event == "LOOT_OPENED" then
            looting, opened, fullError = true, false, false
        elseif not looting then return
        elseif event == "PLAYER_REGEN_DISABLED" then Clear() return
        elseif event == "UI_ERROR_MESSAGE" then
            if not Public(result) or not result or result ~= _G.ERR_INV_FULL then return end
            fullError = true
        elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
            if not (Number(id) and waiting[id] and Public(result) and result) then return end
        end
        Space.Queue()
    end)
    bags.ListenBagLayout(Space.Queue)
end
