local _, addon = ...
local BankWindow = addon.BankWindow
local Favorites = {}
addon.InventoryFavorites = Favorites

local favorites, events, queued, stopping, cleanup
local markers, saleGuards = {}, {}
local drag
local CLEANUP_TIMEOUT, CLEANUP_SETTLE_TIME = 2, .15
local DELETE_DIALOGS = {
    DELETE_ITEM = true, DELETE_QUEST_ITEM = true,
    DELETE_GOOD_ITEM = true, DELETE_GOOD_QUEST_ITEM = true,
    DELETE_GOOD_ITEM_GAMEPAD = true, DELETE_GOOD_QUEST_ITEM_GAMEPAD = true,
}
local PROTECTED = "Hold Alt and click the gold star to unprotect this item."
local JUNK_PROTECTED = "Sell All Junk is blocked while you carry favorite junk. You can sell other items individually."

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, value = pcall(fn, ...)
    if ok and Readable(value) then return value end
end

local function LastBag()
    return _G.NUM_TOTAL_BAG_FRAMES or (Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag) or NUM_BAG_SLOTS or 4
end

local function IsBagSlot(bag, slot)
    return Readable(bag) and type(bag) == "number" and bag >= 0 and bag <= LastBag()
        and Readable(slot) and type(slot) == "number" and slot >= 1
end

local function IsFavorite(guid)
    return favorites and Readable(guid) and type(guid) == "string" and favorites[guid] == true
end

local function CursorGUID()
    local cursor = _G.C_Cursor
    local location = cursor and Call(cursor.GetCursorItem)
    if PublicTable(location) then return Call(C_Item.GetItemGUID, location) end
end

local function ItemAt(bag, slot)
    if not IsBagSlot(bag, slot) then return end
    local location = _G.ItemLocation:CreateFromBagAndSlot(bag, slot)
    if not Call(C_Item.DoesItemExist, location) then return end
    local guid = Call(C_Item.GetItemGUID, location)
    if type(guid) == "string" and guid ~= "" then return guid, location end
end

function Favorites.IsFavorite(bag, slot)
    if favorites and next(favorites) then return IsFavorite(ItemAt(bag, slot)) end
    return false
end

local function Visible(frame)
    return frame and not (frame.IsForbidden and frame:IsForbidden()) and frame:IsVisible()
end

local function AuctionHouseVisible()
    return Visible(_G.AuctionHouseFrame) or Visible(_G.AuctionFrame)
end

local function Notify(message)
    print("QuestLoom · " .. message)
end

local function ReportBlockedSale(message)
    local sound, voices = _G.C_Sound, Enum and Enum.Vocalerrorsounds
    if sound and voices and voices.Itemlocked then Call(sound.PlayVocalErrorSound, voices.Itemlocked) end

    local errors = _G.UIErrorsFrame
    if errors and errors.AddMessage and not (errors.IsForbidden and errors:IsForbidden()) then
        errors:AddMessage(message, 1, .1, .1)
    else
        Notify(message)
    end
end

local function CarriedSlot(guid)
    local location = Call(C_Item.GetItemLocation, guid)
    if PublicTable(location) and (not location.IsBagAndSlot or Call(location.IsBagAndSlot, location)) then
        local bag, slot = location:GetBagAndSlot()
        if IsBagSlot(bag, slot) then return bag, slot, location end
    end
end

addon.CarriedItemSlot = CarriedSlot

local function StackKey(info)
    if PublicTable(info) and Readable(info.itemID) and type(info.itemID) == "number"
        and Readable(info.isBound) and Readable(info.stackCount) and type(info.stackCount) == "number" then
        return info.itemID .. (info.isBound and ":bound" or "")
    end
end

local function ReadStacks(keys)
    local groups = {}
    if not next(keys) then return groups end
    for bag = 0, LastBag() do
        for slot = 1, Call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            local key = StackKey(info)
            if key and keys[key] then
                local guid = ItemAt(bag, slot)
                if guid then
                    local group = groups[key] or {}
                    groups[key] = group
                    group[guid] = info.stackCount
                end
            end
        end
    end
    return groups
end

local function StackKeyForFavorite(guid)
    local bag, slot, location = CarriedSlot(guid)
    if not bag then return end
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    local key = StackKey(info)
    if key and (info.stackCount > 1 or (Call(C_Item.GetItemMaxStackSize, location) or 0) > 1) then
        return key
    end
end

local function ReadFavoriteStacks()
    local keys = {}
    for guid in pairs(favorites) do
        local key = StackKeyForFavorite(guid)
        if key then keys[key] = true end
    end
    return ReadStacks(keys)
end

local function KeepMergedFavorites(before)
    for key, current in pairs(ReadStacks(before)) do
        local previous = before[key]
        local moved = false
        for guid, count in pairs(previous) do
            if IsFavorite(guid) and (current[guid] or 0) < count then
                moved = true
                break
            end
        end
        if moved then
            -- Several stacks can absorb units in one sort. Protect each stack that gained them.
            local merged = false
            for guid, count in pairs(current) do
                if count > (previous[guid] or 0) then
                    favorites[guid] = true
                    merged = true
                end
            end
            if merged then
                for guid in pairs(previous) do
                    if IsFavorite(guid) and not current[guid] and not Call(C_Item.GetItemLocation, guid) then
                        favorites[guid] = nil
                    end
                end
            end
        end
    end
end

local function HasFavoriteJunk()
    for guid in pairs(favorites) do
        local bag, slot = CarriedSlot(guid)
        if bag then
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            if PublicTable(info) and Readable(info.quality) and info.quality == 0
                and (not Readable(info.hasNoValue) or info.hasNoValue ~= true) then return true end
        end
    end
end

local function CancelConfirmations(hasJunk)
    if not (next(favorites) and _G.StaticPopup_ForEachShownDialog and _G.StaticPopup_Hide) then return end
    local function Check(dialog)
        if not Visible(dialog) or not Readable(dialog.which) or not Readable(dialog.data) then return end
        local which, data = dialog.which, dialog.data
        local message
        if DELETE_DIALOGS[which] then
            local guid = PublicTable(data) and data.itemGUID or nil
            if IsFavorite(guid) then message = PROTECTED end
            -- Mouse-driven deletions can omit the GUID from the confirmation.
            if Readable(guid) and guid == nil then
                local cursorGUID = CursorGUID()
                if IsFavorite(cursorGUID) then return { dialog = dialog, cursorGUID = cursorGUID } end
            end
        elseif which == "GENERIC_CONFIRMATION" and hasJunk and PublicTable(data) and Readable(data.callback)
            and _G.MerchantFrame_OnSellAllJunkButtonConfirmed
            and data.callback == _G.MerchantFrame_OnSellAllJunkButtonConfirmed then
            message = JUNK_PROTECTED
        end
        if message then return { which = which, data = data, message = message } end
    end

    -- Hiding a popup changes the native dialog list. Defer those changes until after enumeration.
    local canceled = {}
    _G.StaticPopup_ForEachShownDialog(function(dialog)
        local match = Check(dialog)
        if match then canceled[#canceled + 1] = match end
    end)
    for _, match in ipairs(canceled) do
        if match.cursorGUID then
            if CursorGUID() == match.cursorGUID then
                Call(_G.ClearCursor)
                match.dialog:Hide()
                Notify(PROTECTED)
            end
        else
            _G.StaticPopup_Hide(match.which, match.data)
            if match.which == "GENERIC_CONFIRMATION" then ReportBlockedSale(match.message)
            else Notify(match.message) end
        end
    end
end

local function AltDown()
    return Call(_G.IsAltKeyDown) == true
end

local Refresh

local function Toggle(marker, button)
    if not AltDown() or not Visible(button) then return end
    local guid, location = ItemAt(button:GetBagID(), button:GetID())
    if not guid or guid ~= marker.guid then return end
    if Call(_G.GetCursorInfo) then
        Notify("Clear the cursor before changing a favorite.")
        return
    end
    if IsFavorite(guid) then
        favorites[guid] = nil
    else
        if Call(C_Item.IsLocked, location) ~= false then
            Notify("This item is busy. Try marking it again in a moment.")
            return
        end
        favorites[guid] = true
    end
    Refresh()
    if addon.BagAuctionHighlights then addon.BagAuctionHighlights.FavoritesChanged() end
    if addon.QuestItems then addon.QuestItems.BagMarksChanged() end
    if addon.LootSpace then addon.LootSpace.Queue() end
    if addon.VendorRoute then addon.VendorRoute.InventoryChanged() end
end

local function HideTooltip(frame)
    if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end

local function MakeMarker(button)
    local marker = CreateFrame("Button", nil, button)
    marker:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    -- Keep the star above both the sale guard and Alt-click price graph.
    marker:SetFrameLevel(button:GetFrameLevel() + 3)
    marker:SetSize(15, 15)
    local background = marker:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.06, .07, .08, .9)
    local star = marker:CreateTexture(nil, "ARTWORK")
    star:SetPoint("CENTER")
    star:SetSize(13, 13)
    marker.star = star
    marker:RegisterForClicks("LeftButtonUp")
    marker:SetScript("OnClick", function(self) Toggle(self, button) end)
    marker:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(IsFavorite(self.guid) and "Remove favorite" or "Protect this item")
        GameTooltip:Show()
    end)
    marker:SetScript("OnLeave", HideTooltip)
    marker:SetScript("OnHide", HideTooltip)
    markers[button] = marker
    return marker
end

local function OnFavoriteClick()
    local merchant = _G.MerchantFrame
    if (Visible(merchant) and merchant.selectedTab ~= 2) or AuctionHouseVisible() then
        ReportBlockedSale(PROTECTED)
    else
        Notify(PROTECTED)
    end
end

local function OnSellJunkClick()
    ReportBlockedSale(JUNK_PROTECTED)
end

local function MakeGuard(button, onClick)
    local guard = CreateFrame("Button", nil, button)
    guard:SetAllPoints(button)
    guard:SetFrameLevel(button:GetFrameLevel() + 1)
    guard:EnableMouse(true)
    guard:SetMouseMotionEnabled(false)
    guard:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    guard:SetScript("OnClick", onClick)
    guard:RegisterForDrag("LeftButton")
    guard:SetScript("OnDragStart", onClick)
    guard:SetScript("OnReceiveDrag", onClick)
    guard:Hide()
    return guard
end

local function CouldContainFavorite(guid, bag, slot)
    if not (cleanup and guid and next(cleanup.stacks)) then return false end
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    local group = cleanup.stacks[StackKey(info)]
    return group and info.stackCount > (group[guid] or 0)
end

local function RefreshContainer(container, alt, selling, seen)
    if not Visible(container) then return end
    local items, count = BankWindow.BagSlots(container)
    if not items then return end
    for index = 1, count do
        local button = items[index]
        if Visible(button) then
            local bag, slot = button:GetBagID(), button:GetID()
            local guid = ItemAt(bag, slot)
            local marked = IsFavorite(guid)
            local marker = markers[button]
            if guid and (marked or alt) then
                marker = marker or MakeMarker(button)
                marker.guid = guid
                marker.star:SetAtlas(marked and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off")
                marker:EnableMouse(alt)
                marker:Show()
            elseif marker then
                marker.guid = nil
                marker:Hide()
            end
            -- Leave pickup, drag, drop and modified clicks on Blizzard's bag
            -- button. Only cover it where an item could be sold or posted.
            local protect = selling and (marked or CouldContainFavorite(guid, bag, slot))
            local sale = saleGuards[button]
            if protect and not sale then
                sale = MakeGuard(button, OnFavoriteClick)
                saleGuards[button] = sale
            end
            if sale then sale:SetShown(not not protect) end
            seen[button] = true
        end
    end
end

Refresh = function()
    if stopping or BankWindow.IsOpening() then return end
    local alt, atMerchant = AltDown(), Visible(_G.MerchantFrame)
    local selling = atMerchant or AuctionHouseVisible()
    if selling and next(favorites) and IsFavorite(CursorGUID()) then
        Call(_G.ClearCursor)
        ReportBlockedSale(PROTECTED)
    end
    local hasJunk = atMerchant and (HasFavoriteJunk() or (cleanup and cleanup.hasJunk))
    local seen = {}
    if alt or next(favorites) then
        BankWindow.ForEachBag(RefreshContainer, alt, selling, seen)
    end
    for button, marker in pairs(markers) do
        if not seen[button] then
            marker.guid = nil
            marker:Hide()
        end
    end
    local sellJunk = _G.MerchantSellAllJunkButton
    for button, guard in pairs(saleGuards) do
        if button ~= sellJunk and not seen[button] then guard:Hide() end
    end
    if sellJunk then
        local protect = hasJunk and Visible(sellJunk)
        local guard = saleGuards[sellJunk] or (protect and MakeGuard(sellJunk, OnSellJunkClick))
        if guard then
            saleGuards[sellJunk] = guard
            guard:SetShown(not not protect)
        end
    end
    CancelConfirmations(hasJunk)
end

local function Queue()
    if queued or stopping then return end
    queued = true
    C_Timer.After(0, function()
        queued = nil
        Refresh()
    end)
end

local function FinishCleanup()
    cleanup.timer:Cancel()
    local stacks = cleanup.stacks
    cleanup = nil
    KeepMergedFavorites(stacks)
    Refresh()
    if not stopping and addon.BagAuctionHighlights then addon.BagAuctionHighlights.FavoritesChanged() end
    if not stopping and addon.QuestItems then addon.QuestItems.BagMarksChanged() end
    if not stopping and addon.LootSpace then addon.LootSpace.Queue() end
end

local function FinishCleanupAfter(delay)
    if cleanup.timer then cleanup.timer:Cancel() end
    cleanup.timer = C_Timer.NewTimer(delay, FinishCleanup)
end

local function BeforeCleanup()
    if stopping or not next(favorites) then return end
    -- A manual drop may still be settling. Preserve its original counts and
    -- include the other materials that Clean Up Bags can merge.
    cleanup = cleanup or { stacks = {} }
    for key, group in pairs(ReadFavoriteStacks()) do
        cleanup.stacks[key] = cleanup.stacks[key] or group
    end
    cleanup.hasJunk = cleanup.hasJunk or HasFavoriteJunk()
    cleanup.changed = nil
    FinishCleanupAfter(CLEANUP_TIMEOUT)
    Refresh()
end

local function CursorChanged()
    if BankWindow.IsOpening() or not next(favorites) then return end
    local guid = CursorGUID()
    if drag and drag.guid ~= guid then
        -- A drop may consume the original GUID. Reuse the sort reconciliation
        -- after the bag events settle, even if the cursor was held for a while.
        cleanup = cleanup or { stacks = {} }
        cleanup.stacks[drag.key] = cleanup.stacks[drag.key] or drag.before
        cleanup.hasJunk = cleanup.hasJunk or drag.hasJunk
        drag = nil
        FinishCleanupAfter(CLEANUP_SETTLE_TIME)
    end
    if not IsFavorite(guid) then return end
    if Visible(_G.MerchantFrame) or AuctionHouseVisible() then
        Queue()
    elseif not drag and C_Timer.NewTimer then
        local key = StackKeyForFavorite(guid)
        if key then
            local before = ReadStacks({ [key] = true })[key]
            if before and before[guid] then
                drag = { guid = guid, key = key, before = before, hasJunk = HasFavoriteJunk() }
            end
        end
    end
end

function Favorites.Init(saved)
    if events or not (_G.ItemLocation and _G.IsAltKeyDown and C_Item and C_Item.GetItemGUID
        and C_Item.GetItemLocation and C_Item.DoesItemExist and C_Item.IsLocked
        and C_Container and C_Container.GetContainerItemInfo) then return end

    if type(saved.inventoryFavorites) ~= "table" then saved.inventoryFavorites = {} end
    favorites = saved.inventoryFavorites
    events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "ITEM_LOCK_CHANGED", "BAG_UPDATE", "BAG_UPDATE_DELAYED",
        "USE_COMBINED_BAGS_CHANGED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "AUCTION_HOUSE_SHOW",
        "AUCTION_HOUSE_CLOSED", "MODIFIER_STATE_CHANGED", "PLAYER_REGEN_ENABLED", "CURSOR_UPDATE" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, key)
        if event == "PLAYER_LOGOUT" then
            stopping = true
            if cleanup then FinishCleanup() end
        elseif event == "MODIFIER_STATE_CHANGED" then
            if key == "LALT" or key == "RALT" then Refresh() end
        elseif event == "CURSOR_UPDATE" then
            CursorChanged()
        elseif event == "BAG_UPDATE" then
            if cleanup and IsBagSlot(key, 1) then
                cleanup.changed = true
                FinishCleanupAfter(CLEANUP_TIMEOUT)
            end
            if next(favorites) then Queue() end
        elseif event == "BAG_UPDATE_DELAYED" and cleanup and cleanup.changed then
            FinishCleanupAfter(CLEANUP_SETTLE_TIME)
        elseif event ~= "ITEM_LOCK_CHANGED" or next(favorites) then
            Queue()
        end
    end)
    BankWindow.Listen(Queue)
    BankWindow.ListenBagLayout(Queue)
    local popups = _G.PopupEventManager
    if popups and popups.RegisterCallback then popups:RegisterCallback("PopupOpened", Queue, events) end
    local sortButton = _G.BagItemAutoSortButton
    if sortButton and sortButton.HookScript and C_Timer.NewTimer then sortButton:HookScript("PreClick", BeforeCleanup) end
    Queue()
end
