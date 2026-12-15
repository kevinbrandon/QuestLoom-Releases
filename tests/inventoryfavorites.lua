local events, callbacks, timers, items, locked, popups = {}, {}, {}, {}, {}, {}
local alt, cursor, cursorLocation, inCombat
local now, cleanupTimers = 0, {}
local notices, uses = {}, {}
local voices, errors = {}, {}
local SECRET = "Item-secret"
local function Put(guid, bag, slot, quality)
    items[guid] = { bag = bag, slot = slot, info = { itemID = 101, quality = quality, hasNoValue = false } }
end

local function InSlot(location)
    for guid, item in pairs(items) do
        if item.bag == location.bag and item.slot == location.slot then return guid, item end
    end
end

function issecretvalue(value) return value == SECRET end
function _G.IsAltKeyDown() return alt end
function _G.GetCursorInfo() return cursor end
_G.C_Cursor = { GetCursorItem = function() return cursorLocation end }
function _G.ClearCursor() cursor, cursorLocation = nil, nil end
function _G.print(message) notices[#notices + 1] = message end
function InCombatLockdown() return inCombat end
local function Location(bag, slot)
    return { bag = bag, slot = slot, GetBagAndSlot = function(self) return self.bag, self.slot end }
end
_G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot)
    assert(bag >= 0 and bag <= 5, "Favorite controls belong to carried bags")
    return Location(bag, slot)
end }
Enum = { BagIndex = { ReagentBag = 5 }, Vocalerrorsounds = { Itemlocked = 61 } }
_G.C_Sound = { PlayVocalErrorSound = function(id) voices[#voices + 1] = id end }
_G.UIErrorsFrame = { AddMessage = function(_, message) errors[#errors + 1] = message end }
C_Item = {
    DoesItemExist = function(location) return InSlot(location) ~= nil end,
    GetItemGUID = function(location) return InSlot(location) end,
    GetItemLocation = function(guid)
        local item = items[guid]
        return item and Location(item.bag, item.slot)
    end,
    GetItemMaxStackSize = function(location)
        local _, item = InSlot(location)
        return item and item.maxStack or 1
    end,
    IsLocked = function(location) return locked[InSlot(location)] == true end,
    LockItemByGUID = function() error("Favorites must leave items available to UseAction") end,
    UnlockItemByGUID = function() error("Leave other native locks alone") end,
}
C_Container = { GetContainerItemInfo = function(bag, slot)
    local _, item = InSlot({ bag = bag, slot = slot })
    return item and item.info
end, GetContainerNumSlots = function(bag) return bag == 0 and 10 or 0 end }

local function Frame(parent)
    local frame = { shown = true, children = {}, scripts = {}, registered = {}, parent = parent, level = 1 }
    if parent then parent.children[#parent.children + 1] = frame end
    function frame:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function frame:SetShown(shown) self.shown = not not shown end
    function frame:Show() self:SetShown(true) end
    function frame:Hide() self:SetShown(false) end
    function frame:RegisterEvent(event) self.registered[event] = true end
    function frame:SetScript(event, callback) self.scripts[event] = callback end
    function frame:HookScript(event, callback)
        assert(event == "PreClick" and not self.preClick)
        self.preClick = callback
    end
    function frame.SetPoint() end
    function frame:SetAllPoints() self.fullSlot = true end
    function frame.SetSize() end
    function frame:SetFrameLevel(level) self.level = level end
    function frame:GetFrameLevel() return self.level end
    function frame:EnableMouse(enabled) self.mouse = enabled end
    function frame:SetMouseMotionEnabled(enabled) self.motion = enabled end
    function frame:SetPassThroughButtons(...)
        assert(not inCombat, "Click passthrough is restricted in combat")
        self.passThrough = {}
        for _, button in ipairs({ ... }) do self.passThrough[button] = true end
    end
    function frame:RegisterForClicks(...) self.clicks = { ... } end
    function frame:RegisterForDrag(...) self.dragButtons = { ... } end
    function frame.CreateTexture()
        return { SetAllPoints = function() end, SetColorTexture = function() end, SetPoint = function() end,
            SetSize = function() end, SetAtlas = function(self, atlas) self.atlas = atlas end }
    end
    return frame
end

function CreateFrame(kind, name, parent)
    assert(not name)
    local frame = Frame(parent)
    if kind == "Frame" then events = frame else assert(parent and kind == "Button") end
    return frame
end

local function Register(_, event, callback, owner)
    assert(owner == events)
    callbacks[event] = function(...) callback(owner, ...) end
end
_G.EventRegistry = { RegisterCallback = function() error("Observe bag layout after Blizzard finishes") end }
_G.PopupEventManager = { RegisterCallback = Register }
C_Timer = { After = function(delay, callback)
    assert(delay == 0)
    timers[#timers + 1] = callback
end, NewTimer = function(delay, callback)
    local timer = { due = now + delay, callback = callback }
    function timer:Cancel() self.canceled = true end
    cleanupTimers[#cleanupTimers + 1] = timer
    return timer
end }

local function Fire(event, ...)
    assert(events.registered[event], event)
    events.scripts.OnEvent(events, event, ...)
end

local function Flush()
    local pending = timers
    timers = {}
    for _, callback in ipairs(pending) do callback() end
    assert(#timers == 0, "Refreshing should settle")
end

local function Advance(seconds)
    now = now + seconds
    local pending = cleanupTimers
    cleanupTimers = {}
    for _, timer in ipairs(pending) do
        if not timer.canceled then
            if timer.due <= now then timer.callback() else cleanupTimers[#cleanupTimers + 1] = timer end
        end
    end
    Flush()
end

local function Container(addresses)
    local container, buttons = Frame(), {}
    for index, address in ipairs(addresses) do
        local button = Frame(container)
        button.bag, button.slot = unpack(address)
        function button:GetBagID() return self.bag end
        function button:GetID() return self.slot end
        buttons[index] = button
    end
    container.Items, container.size = buttons, #buttons
    function container.EnumerateValidItems() error("Bag slot iteration can initialize native state") end
    return container, buttons
end

local separate, separateSlots = Container({ {0, 1}, {0, 2}, {0, 3} })
local combined, slots = Container({ {0, 1}, {0, 2}, {0, 3}, {0, 4}, {5, 1}, {6, 1}, {-1, 1} })
separate:Hide()
_G.ContainerFrameCombinedBags = combined
_G.ContainerFrameContainer = { ContainerFrames = { separate } }
function _G.ContainerFrameUtil_EnumerateContainerFrames() error("Favorite scans must leave the native bag cache alone") end

MerchantFrame, AuctionHouseFrame = Frame(), Frame()
_G.MerchantSellAllJunkButton = Frame(MerchantFrame)
MerchantFrame:Hide()
AuctionHouseFrame:Hide()
function MerchantFrame_OnSellAllJunkButtonConfirmed() error("A guard must never sell anything") end
function _G.StaticPopup_ForEachShownDialog(callback)
    for _, popup in ipairs(popups) do callback(popup) end
end
function _G.StaticPopup_Hide(which, data)
    assert(data, "Only hide the matching dialog")
    for index, popup in ipairs(popups) do
        if popup.which == which and popup.data == data then
            popup:Hide()
            table.remove(popups, index)
            return
        end
    end
end

local function Popup(which, data)
    local popup = Frame()
    popup.which, popup.data = which, data
    popups[#popups + 1] = popup
    callbacks.PopupOpened(popup)
    return popup
end

local refreshPrices = 0
local bankOpening, bankChange, bagLayout
local addon = { BagAuctionHighlights = { FavoritesChanged = function() refreshPrices = refreshPrices + 1 end } }
assert(loadfile("BankWindow.lua"))("QuestLoom", addon)
addon.BankWindow.IsOpening = function() return bankOpening end
addon.BankWindow.Listen = function(callback) bankChange = callback end
addon.BankWindow.ListenBagLayout = function(callback) bagLayout = callback end
local saved = {}
local function Load()
    assert(loadfile("InventoryFavorites.lua"))("QuestLoom", addon)
    addon.InventoryFavorites.Init(saved)
    Flush()
    return addon.InventoryFavorites
end
local function Alt(down)
    alt = down
    Fire("MODIFIER_STATE_CHANGED", "LALT")
end

local function Star(button)
    for _, child in ipairs(button.children) do
        if child.star then return child end
    end
end

local function Guard(button)
    for _, child in ipairs(button.children) do
        if child.fullSlot and not child.passThrough then return child end
    end
end

local function PickupGuard(button)
    for _, child in ipairs(button.children) do
        if child.fullSlot and child.passThrough then return child end
    end
end

local function UseFromActionBar(guid)
    if not items[guid] or locked[guid] then return false end
    uses[#uses + 1] = guid
    return true
end

local function ClickBag(button, mouseButton)
    for _, child in ipairs(button.children) do
        if child.fullSlot and child:IsVisible() and child.mouse
            and not (child.passThrough and child.passThrough[mouseButton]) then
            child.scripts.OnClick(child, mouseButton)
            return "blocked"
        end
    end
    local guid = InSlot(button)
    if mouseButton == "LeftButton" then return "pickup" end
    assert(not MerchantFrame:IsVisible() and not AuctionHouseFrame:IsVisible(), "A seller click must not reach the native item")
    return UseFromActionBar(guid)
end

local function ClickStar(button)
    local marker = assert(Star(button))
    assert(marker:IsVisible() and marker.mouse)
    marker.scripts.OnClick(marker)
end

local function ClickGuard(button, mouseButton)
    local guard = assert(Guard(button))
    assert(guard:IsVisible() and guard.mouse)
    guard.scripts.OnClick(guard, mouseButton)
end

Put("Item-copy-a", 0, 1, 2)
Put("Item-copy-b", 0, 2, 2)
Put("Item-junk", 0, 3, 0)
Put("Item-reagent", 5, 1, 1)
Put(SECRET, 0, 4, 2)
local favorites = Load()
assert(not Star(slots[1]) and not next(saved.inventoryFavorites))

Alt(true)
assert(Star(slots[1]).star.atlas == "auctionhouse-icon-favorite-off" and Star(slots[5]))
assert(not Star(slots[4]) and not Star(slots[6]) and not Star(slots[7]))
cursor = "item"
ClickStar(slots[1])
assert(not next(saved.inventoryFavorites) and not next(locked))
cursor = nil

locked["Item-copy-b"] = true
ClickStar(slots[2])
assert(not favorites.IsFavorite(0, 2) and locked["Item-copy-b"])
ClickStar(slots[1])
assert(saved.inventoryFavorites["Item-copy-a"] == true and not locked["Item-copy-a"] and refreshPrices == 1)
assert(favorites.IsFavorite(0, 1) and not favorites.IsFavorite(0, 2), "Same item ID is a different copy")
assert(Star(slots[1]).star.atlas == "auctionhouse-icon-favorite")
Alt(false)
assert(Star(slots[1]):IsVisible() and not Star(slots[1]).mouse and not Star(slots[2]):IsVisible())
assert(not Guard(slots[1]) and PickupGuard(slots[1]):IsVisible())
assert(ClickBag(slots[1], "LeftButton") == "blocked", "Keep pickup and drag protection on the favorited copy")
assert(PickupGuard(slots[1]).dragButtons[1] == "LeftButton")
assert(ClickBag(slots[1], "RightButton") and UseFromActionBar("Item-copy-a"))
assert(#uses == 2 and favorites.IsFavorite(0, 1), "Using a favorite through native inputs keeps its star")

MerchantFrame:Show()
Fire("MERCHANT_SHOW")
Flush()
assert(Guard(slots[1]):IsVisible() and Guard(slots[1]).mouse and not Guard(slots[1]).motion)
assert(not Guard(slots[2]), "A favorite must not block a second copy")
assert(not Guard(_G.MerchantSellAllJunkButton))
local chatCount = #notices
ClickGuard(slots[1], "RightButton")
assert(#voices == 1 and voices[1] == Enum.Vocalerrorsounds.Itemlocked and #notices == chatCount)
assert(UseFromActionBar("Item-copy-a"), "The merchant guard covers the bag without locking the action bar")
assert(errors[#errors]:find("gold star", 1, true), "Put the unstar hint in the native error display")
MerchantFrame.selectedTab = 2
ClickGuard(slots[1], "RightButton")
assert(#voices == 1, "Buyback clicks do not attempt a sale")
MerchantFrame.selectedTab = 1
local other = Popup("GENERIC_CONFIRMATION", { callback = function() end })
local bulk = Popup("GENERIC_CONFIRMATION", { callback = MerchantFrame_OnSellAllJunkButtonConfirmed })
Flush()
assert(bulk:IsVisible(), "A favorite of higher quality does not block Sell All Junk")
Alt(true)
ClickStar(slots[3])
assert(not bulk:IsVisible() and other:IsVisible(), "Cancel a pending junk sale if junk is just starred")
assert(Guard(_G.MerchantSellAllJunkButton):IsVisible())
ClickGuard(_G.MerchantSellAllJunkButton, "LeftButton")
assert(#voices == 3 and voices[3] == Enum.Vocalerrorsounds.Itemlocked)
local laterBulk = Popup("GENERIC_CONFIRMATION", { callback = MerchantFrame_OnSellAllJunkButtonConfirmed })
Flush()
assert(not laterBulk:IsVisible() and errors[#errors]:find("Sell All Junk", 1, true))
ClickStar(slots[3])
assert(not Guard(slots[3]):IsVisible() and not PickupGuard(slots[3]):IsVisible())
assert(not Guard(_G.MerchantSellAllJunkButton):IsVisible())

MerchantFrame:Hide()
AuctionHouseFrame:Show()
Fire("MERCHANT_CLOSED")
Fire("AUCTION_HOUSE_SHOW")
Flush()
assert(Guard(slots[1]):IsVisible(), "Prevent native right-click posting as well as merchant sales")
ClickGuard(slots[1], "RightButton")
assert(#voices == 5 and voices[5] == Enum.Vocalerrorsounds.Itemlocked)
AuctionHouseFrame:Hide()
Fire("AUCTION_HOUSE_CLOSED")
Flush()
assert(not Guard(slots[1]):IsVisible())
assert(PickupGuard(slots[1]):IsVisible() and ClickBag(slots[1], "RightButton"))

local keep = Popup("DELETE_GOOD_ITEM_GAMEPAD", { itemGUID = "Item-copy-a" })
local unrelated = Popup("DELETE_GOOD_ITEM_GAMEPAD", { itemGUID = "Item-copy-b" })
Flush()
assert(not keep:IsVisible() and unrelated:IsVisible(), "Cancel the exact favorite destroy confirmation")
assert(#voices == 5, "The sale cue plays only on blocked sales")
cursor, cursorLocation = "item", Location(0, 1)
local cursorDelete = Popup("DELETE_ITEM", nil)
Flush()
assert(not cursorDelete:IsVisible() and not cursor, "Return an exact favorite to its bag if a cursor delete is attempted")
cursor, cursorLocation = "item", Location(0, 2)
local otherCursorDelete = Popup("DELETE_ITEM", nil)
Flush()
assert(otherCursorDelete:IsVisible() and cursor, "Leave a different copy and its delete confirmation alone")
otherCursorDelete:Hide()
_G.ClearCursor()

MerchantFrame:Show()
Fire("MERCHANT_SHOW")
Flush()
cursor, cursorLocation = "item", Location(0, 1)
Fire("CURSOR_UPDATE")
Flush()
assert(not cursor and #voices == 6, "Return a favorite caught on the cursor at a seller")
MerchantFrame:Hide()
Fire("MERCHANT_CLOSED")
Flush()

-- Bag-button pools and item slots can both change between renders.
items["Item-copy-a"].slot, items["Item-copy-b"].slot = 2, 1
ClickStar(slots[1])
assert(favorites.IsFavorite(0, 2) and not favorites.IsFavorite(0, 1), "Reject a click against a recycled slot")
combined:Hide()
separate:Show()
inCombat = true
bagLayout()
Fire("USE_COMBINED_BAGS_CHANGED")
assert(#timers == 1)
Flush()
assert(not Star(slots[1]):IsVisible() and Star(separateSlots[2]).star.atlas == "auctionhouse-icon-favorite")
assert(not PickupGuard(separateSlots[2]) and ClickBag(separateSlots[2], "RightButton"), "Native usage works for bags first opened in combat")

bankOpening = true
inCombat = false
Fire("PLAYER_REGEN_ENABLED")
Flush()
assert(not PickupGuard(separateSlots[2]), "Defer guard changes during a bank open")
bankOpening = false
bankChange()
Flush()
assert(PickupGuard(separateSlots[2]):IsVisible() and ClickBag(separateSlots[2], "LeftButton") == "blocked")
Fire("PLAYER_LOGOUT")
assert(not locked["Item-copy-a"] and saved.inventoryFavorites["Item-copy-a"] and locked["Item-copy-b"])
separate, separateSlots = Container({ {0, 1}, {0, 2}, {0, 3} })
_G.ContainerFrameCombinedBags = nil
_G.ContainerFrameContainer.ContainerFrames = { separate }
favorites = Load()
assert(PickupGuard(separateSlots[2]):IsVisible() and favorites.IsFavorite(0, 2), "Restore favorite protection after reload")
ClickStar(separateSlots[2])
assert(not next(saved.inventoryFavorites) and not locked["Item-copy-a"] and locked["Item-copy-b"])

-- The native sort receives the genuine button click and preserves both favorites and other native locks.
Fire("PLAYER_LOGOUT")
combined, slots = Container({ {0, 1}, {0, 2}, {0, 3}, {0, 4}, {0, 5}, {0, 6} })
_G.ContainerFrameCombinedBags = combined
_G.ContainerFrameContainer.ContainerFrames = {}
MerchantFrame = Frame()
MerchantFrame:Hide()
_G.MerchantSellAllJunkButton = Frame(MerchantFrame)
local sortButton = Frame(combined)
_G.BagItemAutoSortButton = sortButton
local sortCalls = 0
local function NativeSort()
    sortCalls = sortCalls + 1
    assert(not locked["Item-copy-a"] and not locked["Item-stack-source"], "Favorite items stay available to the sort")
    assert(locked["Item-copy-b"], "Sorting must not release an unrelated native lock")
    local starredSlot = slots[items["Item-copy-a"].slot]
    assert((Guard(starredSlot) and Guard(starredSlot):IsVisible()) or PickupGuard(starredSlot):IsVisible(),
        "Keep bag click protection during sorting")
    if sortCalls == 1 then
        items["Item-copy-b"].slot, items["Item-copy-a"].slot = 2, 1
        items["Item-stack-source"] = nil
        items["Item-stack-recipient"].info.stackCount = 12
        Fire("ITEM_LOCK_CHANGED")
        Fire("BAG_UPDATE", 0)
    end
end
sortButton:SetScript("OnClick", NativeSort)
local function ClickCleanup()
    assert(sortButton.scripts.OnClick == NativeSort and not next(sortButton.children))
    sortButton.preClick(sortButton, "LeftButton", false)
    sortButton.scripts.OnClick(sortButton, "LeftButton", false)
end
local function PutStack(guid, slot, count)
    Put(guid, 0, slot, 0)
    items[guid].info.itemID, items[guid].info.stackCount, items[guid].maxStack = 102, count, 20
end
items[SECRET] = nil
PutStack("Item-stack-source", 4, 3)
PutStack("Item-stack-recipient", 5, 9)
PutStack("Item-stack-unrelated", 6, 10)
favorites = Load()
ClickStar(slots[2])
ClickStar(slots[4])
Alt(false)
MerchantFrame:Show()
Fire("MERCHANT_SHOW")
Flush()
ClickCleanup()
Flush()
assert(sortCalls == 1 and not locked["Item-copy-a"] and not locked["Item-stack-recipient"])
assert(Guard(slots[1]):IsVisible() and Guard(slots[5]):IsVisible(), "Follow moved and merging favorites during the sort")
assert(not Guard(slots[2]):IsVisible() and not Guard(slots[4]):IsVisible())
assert(Guard(_G.MerchantSellAllJunkButton):IsVisible(), "Keep bulk sale protection during a junk stack merge")
assert(Star(slots[1]):IsVisible() and not Star(slots[2]):IsVisible() and not Star(slots[5]):IsVisible())

Fire("BAG_UPDATE_DELAYED")
Advance(.2)
assert(Guard(slots[1]):IsVisible() and favorites.IsFavorite(0, 1), "Protect the favorite at the new location")
assert(Guard(slots[5]):IsVisible() and favorites.IsFavorite(0, 5), "Protect the merged stack")
assert(not favorites.IsFavorite(0, 6) and not saved.inventoryFavorites["Item-stack-source"])
assert(Guard(_G.MerchantSellAllJunkButton):IsVisible())
MerchantFrame:Hide()
Fire("MERCHANT_CLOSED")
Flush()
assert(not Guard(slots[1]):IsVisible() and Star(slots[5]):IsVisible())
assert(PickupGuard(slots[1]):IsVisible() and PickupGuard(slots[5]):IsVisible())
assert(ClickBag(slots[5], "RightButton"), "The merged stack stays usable")

-- An already sorted bag may raise no inventory event. A second press restarts the grace period.
ClickCleanup()
Advance(1)
ClickCleanup()
Fire("BAG_UPDATE_DELAYED")
Advance(1.1)
assert(sortCalls == 3 and PickupGuard(slots[1]):IsVisible())
Advance(1)
assert(PickupGuard(slots[1]):IsVisible() and PickupGuard(slots[5]):IsVisible(), "Keep protections even after a no-op sort")

io.write("Verified action-bar and bag use, exact favorites, native cleanup, stack merges, deletion, and sale guards with locked-item audio\n")
