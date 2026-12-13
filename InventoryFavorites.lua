local _, addon = ...
local Favorites = {}
addon.InventoryFavorites = Favorites

local favorites, events, queued, stopping, cleanup
local locks, markers, guards = {}, {}, {}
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

local function Lock(guid, location)
    local locked = Call(C_Item.IsLocked, location)
    if locked ~= false then return locked == true end
    locks[guid] = nil
    if pcall(C_Item.LockItemByGUID, guid) and Call(C_Item.IsLocked, location) == true then
        locks[guid] = true
        return true
    end
    return false
end

local function Unlock(guid)
    if locks[guid] and pcall(C_Item.UnlockItemByGUID, guid) then locks[guid] = nil end
end

local function CarriedSlot(guid)
    local location = Call(C_Item.GetItemLocation, guid)
    if PublicTable(location) then
        local bag, slot = location:GetBagAndSlot()
        if IsBagSlot(bag, slot) then return bag, slot, location end
    end
    return nil, nil, location
end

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

local function ReadFavoriteStacks()
    local keys = {}
    for guid in pairs(favorites) do
        local bag, slot, location = CarriedSlot(guid)
        if bag then
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            local key = StackKey(info)
            if key and (info.stackCount > 1 or (Call(C_Item.GetItemMaxStackSize, location) or 0) > 1) then
                keys[key] = true
            end
        end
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

local function RefreshLocks(atMerchant)
    local hasJunk = false
    for guid in pairs(favorites) do
        local bag, slot, location = CarriedSlot(guid)
        if bag then
            if not cleanup then Lock(guid, location) end
            if atMerchant and not hasJunk then
                local info = Call(C_Container.GetContainerItemInfo, bag, slot)
                if PublicTable(info) and Readable(info.quality) and info.quality == 0 then
                    hasJunk = not Readable(info.hasNoValue) or info.hasNoValue ~= true
                end
            end
        elseif location then
            Unlock(guid)
        end
    end
    for guid in pairs(locks) do
        if not IsFavorite(guid) then Unlock(guid) end
    end
    return hasJunk
end

local function CancelConfirmations(hasJunk)
    if not (next(favorites) and _G.StaticPopup_ForEachShownDialog and _G.StaticPopup_Hide) then return end
    local function Check(dialog)
        if not Visible(dialog) or not Readable(dialog.which) or not PublicTable(dialog.data) then return end
        local which, data = dialog.which, dialog.data
        local message
        if DELETE_DIALOGS[which] and IsFavorite(data.itemGUID) then
            message = PROTECTED
        elseif which == "GENERIC_CONFIRMATION" and hasJunk and Readable(data.callback)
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
        _G.StaticPopup_Hide(match.which, match.data)
        if match.which == "GENERIC_CONFIRMATION" then ReportBlockedSale(match.message)
        else Notify(match.message) end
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
        Unlock(guid)
    else
        if Call(C_Item.IsLocked, location) ~= false or (not cleanup and not Lock(guid, location)) then
            Notify("This item is busy. Try marking it again in a moment.")
            return
        end
        favorites[guid] = true
    end
    Refresh()
    if addon.BagAuctionHighlights then addon.BagAuctionHighlights.FavoritesChanged() end
end

local function HideTooltip(frame)
    if GameTooltip:IsOwned(frame) then GameTooltip:Hide() end
end

local function MakeMarker(button)
    local marker = CreateFrame("Button", nil, button)
    marker:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
    marker:SetFrameLevel(button:GetFrameLevel() + 2)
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
    guards[button] = guard
    return guard
end

local function CouldContainFavorite(guid, bag, slot)
    if not (cleanup and guid and next(cleanup.stacks)) then return false end
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    local group = cleanup.stacks[StackKey(info)]
    return group and info.stackCount > (group[guid] or 0)
end

local function RefreshContainer(container, alt, atSeller, seen)
    if not (Visible(container) and container.EnumerateValidItems) then return end
    for _, button in container:EnumerateValidItems() do
        if Visible(button) then
            local bag, slot = button:GetBagID(), button:GetID()
            local guid, location = ItemAt(bag, slot)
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
            -- Merchant and auction right-click actions can operate on a slot directly.
            local protect = (marked and (cleanup ~= nil or atSeller or Call(C_Item.IsLocked, location) ~= true))
                or CouldContainFavorite(guid, bag, slot)
            local guard = guards[button] or (protect and MakeGuard(button, OnFavoriteClick))
            if guard then guard:SetShown(not not protect) end
            seen[button] = true
        end
    end
end

Refresh = function()
    if stopping then return end
    local alt, atMerchant = AltDown(), Visible(_G.MerchantFrame)
    local atSeller = atMerchant or AuctionHouseVisible()
    local hasJunk = RefreshLocks(atMerchant) or (atMerchant and cleanup and cleanup.hasJunk)
    local seen = {}
    if alt or next(favorites) then
        local enumerate = _G.ContainerFrameUtil_EnumerateContainerFrames
        if enumerate then
            for _, container in enumerate() do RefreshContainer(container, alt, atSeller, seen) end
        else
            RefreshContainer(_G.ContainerFrameCombinedBags, alt, atSeller, seen)
            for i = 1, _G.NUM_CONTAINER_FRAMES or LastBag() + 1 do
                RefreshContainer(_G["ContainerFrame" .. i], alt, atSeller, seen)
            end
        end
    end
    for button, marker in pairs(markers) do
        if not seen[button] then
            marker.guid = nil
            marker:Hide()
        end
    end
    local sellJunk = _G.MerchantSellAllJunkButton
    for button, guard in pairs(guards) do
        if button ~= sellJunk and not seen[button] then guard:Hide() end
    end
    if sellJunk then
        local protect = hasJunk and Visible(sellJunk)
        local guard = guards[sellJunk] or (protect and MakeGuard(sellJunk, OnSellJunkClick))
        if guard then guard:SetShown(not not protect) end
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
end

local function FinishCleanupAfter(delay)
    if cleanup.timer then cleanup.timer:Cancel() end
    cleanup.timer = C_Timer.NewTimer(delay, FinishCleanup)
end

local function BeforeCleanup()
    if stopping or not next(favorites) then return end
    if not cleanup then
        cleanup = { stacks = ReadFavoriteStacks() }
        cleanup.hasJunk = RefreshLocks(true)
    end
    cleanup.changed = nil
    -- Suspend our locks before Blizzard's own OnClick. The slot guards cover input while the sort runs.
    for guid in pairs(locks) do Unlock(guid) end
    FinishCleanupAfter(CLEANUP_TIMEOUT)
    Refresh()
end

function Favorites.Init(saved)
    if events or not (_G.ItemLocation and _G.IsAltKeyDown and C_Item and C_Item.GetItemGUID
        and C_Item.GetItemLocation and C_Item.DoesItemExist and C_Item.IsLocked
        and C_Item.LockItemByGUID and C_Item.UnlockItemByGUID
        and C_Container and C_Container.GetContainerItemInfo) then return end

    if type(saved.inventoryFavorites) ~= "table" then saved.inventoryFavorites = {} end
    favorites = saved.inventoryFavorites
    events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "ITEM_LOCK_CHANGED", "BAG_UPDATE", "BAG_UPDATE_DELAYED",
        "USE_COMBINED_BAGS_CHANGED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "AUCTION_HOUSE_SHOW",
        "AUCTION_HOUSE_CLOSED", "MODIFIER_STATE_CHANGED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, key)
        if event == "PLAYER_LOGOUT" then
            stopping = true
            if cleanup then FinishCleanup() end
            for guid in pairs(locks) do Unlock(guid) end
        elseif event == "MODIFIER_STATE_CHANGED" then
            if key == "LALT" or key == "RALT" then Refresh() end
        elseif event == "BAG_UPDATE" then
            if cleanup and IsBagSlot(key, 1) then
                cleanup.changed = true
                FinishCleanupAfter(CLEANUP_TIMEOUT)
                Queue()
            end
        elseif event == "BAG_UPDATE_DELAYED" and cleanup and cleanup.changed then
            FinishCleanupAfter(CLEANUP_SETTLE_TIME)
        elseif event ~= "ITEM_LOCK_CHANGED" or next(favorites) then
            Queue()
        end
    end)
    local registry = _G.EventRegistry
    if registry and registry.RegisterCallback then
        registry:RegisterCallback("ContainerFrame.OpenBag", Queue, events)
        registry:RegisterCallback("ContainerFrame.CloseBag", Queue, events)
    end
    local popups = _G.PopupEventManager
    if popups and popups.RegisterCallback then popups:RegisterCallback("PopupOpened", Queue, events) end
    local sortButton = _G.BagItemAutoSortButton
    if sortButton and sortButton.HookScript and C_Timer.NewTimer then sortButton:HookScript("PreClick", BeforeCleanup) end
    Queue()
end
