local addon, timers, subscriptions = {}, {}, {}
local events, combat, reads = nil, false, 0
local requests, priceReads = {}, {}
local bankPhase, bankChange, bagLayout
assert(loadfile("BankWindow.lua"))("QuestLoom", addon)
addon.BankWindow.IsOpening = function() return bankPhase == "opening" end
addon.BankWindow.GetPersonalPanel = function()
    local bank = _G.BankFrame and _G.BankFrame.BankPanel
    if bankPhase == "ready" and bank and bank.visible and bank.bankType == Enum.BankType.Character then return bank end
end
addon.BankWindow.Listen = function(callback) bankChange = callback end
addon.BankWindow.ListenBagLayout = function(callback) bagLayout = callback end

function InCombatLockdown() return combat end
function CreateFrame(kind)
    assert(kind == "Frame" and not events)
    events = { registered = {}, scripts = {} }
    function events:RegisterEvent(event) self.registered[event] = true end
    function events:SetScript(event, callback) self.scripts[event] = callback end
    return events
end
C_Timer = { After = function(delay, callback) assert(delay == 0); timers[#timers + 1] = callback end }
_G.EventRegistry = { RegisterCallback = function() error("Observe bag layout after Blizzard finishes") end }
local function Fire(event, ...)
    assert(events.registered[event], "Missing event " .. event)
    events.scripts.OnEvent(events, event, ...)
end
local function Flush()
    local run = timers
    timers = {}
    for _, callback in ipairs(run) do callback() end
    assert(#timers == 0, "Refresh must not continuously schedule itself")
end

local vendor = { [101] = 5527, [102] = 100, [103] = 100, [104] = 0, [105] = 100, [107] = 25 }
local bag = {}
local function Put(bagID, slotID, id, count, bound, suffix)
    bag[bagID] = bag[bagID] or {}
    bag[bagID][slotID] = { itemID = id, stackCount = count, isBound = bound or false,
        hyperlink = "item:" .. id .. (suffix and ":" .. suffix or "") }
end
C_Container = { GetContainerItemInfo = function(bagID, slotID)
    reads = reads + 1
    assert(bagID >= 0 and bagID <= 5 and slotID > 0, "Never read bank or keyring items")
    return bag[bagID] and bag[bagID][slotID]
end }
C_Item = {
    GetItemInfo = function(id)
        if vendor[id] ~= nil then return "Item", nil, 1, 1, 1, nil, nil, 20, "", 134400, vendor[id] end
    end,
    RequestLoadItemDataByID = function(id) requests[id] = (requests[id] or 0) + 1 end,
}
Enum = { BagIndex = { ReagentBag = 5 } }

local prices = { [101] = { 500, 3529, 7824, 49 }, [102] = { 500, 75, 100, 1 },
    [103] = { 500, 60, 80, 2 }, [104] = { 500, 10, 20, 2 }, [106] = { 500, 5, 10, 2 },
    [107] = { 500, 1, 2, 1 }, ["101:11"] = { 500, 2400, 5000, 1 },
    ["101:12"] = { 500, 0, 0, 1 }, ["107:12"] = { 500, 30, 50, 2 } }
local playerHouse = "Horde"
local provider = {
    PlayerHouse = function() return playerHouse end,
    LastPrice = function(_, key, house)
        assert(house == playerHouse, "Use the same auction house as the AH tooltip")
        priceReads[key] = (priceReads[key] or 0) + 1
        return prices[key]
    end,
    SuffixKey = function(_, link) return link:match("^item:(%d+:%d+)$") end,
    Listen = function(self, name, callback)
        assert(not subscriptions[name], "Do not repeat AuctionDB subscriptions")
        subscriptions[name] = function(...) callback(self, ...) end
    end,
}

local function Button(container, bagID, slotID)
    local button = { icon = {}, visible = true, bagID = bagID, slotID = slotID, textures = {} }
    function button:IsVisible() return container.visible and self.visible end
    function button:GetBagID() return self.bagID end
    function button:GetID() return self.slotID end
    function button.CreateFontString(owner)
        assert(not owner.sign)
        local sign = {}
        owner.sign = sign
        function sign:SetText(text) self.text = text end
        function sign:SetShown(shown) self.shown = shown end
        function sign.SetPoint() end
        function sign.SetTextColor() end
        function sign.SetShadowColor() end
        function sign.SetShadowOffset() end
        return sign
    end
    function button.CreateTexture(owner, _, layer)
        assert(layer == "OVERLAY")
        local texture = { visible = true }
        owner.textures[#owner.textures + 1] = texture
        function texture.ClearAllPoints() end
        function texture.SetPoint(_, _, relative) assert(relative == button.icon) end
        function texture:SetTexture(path) self.path = path end
        function texture:SetSize(w, h) self.size = { w, h } end
        function texture:SetBlendMode(mode) self.blend = mode end
        function texture:SetVertexColor(...) self.color = { ... } end
        function texture:SetAlpha(value) self.alpha = value end
        function texture:Show() self.visible = true end
        function texture:Hide() self.visible = false end
        function texture.CreateAnimationGroup(region)
            assert(not region.group)
            local group = { animations = {}, plays = 0, texture = region }
            region.group = group
            function group:SetLooping(loop) self.loop = loop end
            function group.CreateAnimation(parent, kind)
                local animation = { kind = kind }
                parent.animations[#parent.animations + 1] = animation
                for _, method in ipairs({ "SetOrder", "SetFromAlpha", "SetToAlpha", "SetDuration", "SetSmoothing",
                    "SetStartDelay", "SetEndDelay", "SetOffset" }) do
                    animation[method] = function(self, ...) self[method .. "Value"] = { ... } end
                end
                return animation
            end
            function group:GetParent() return self.texture end
            function group:Play() self.playing = true; self.plays = self.plays + 1 end
            function group:Stop() self.playing = false end
            return group
        end
        return texture
    end
    return button
end

local function Container(visible, ...)
    local container = { visible = visible, items = {} }
    for i, address in ipairs({ ... }) do container.items[i] = Button(container, unpack(address)) end
    container.Items, container.size = container.items, #container.items
    function container:IsVisible() return self.visible end
    function container.EnumerateValidItems() error("Bag slot iteration can initialize native state") end
    return container
end

local combined = Container(false, {0, 1}, {0, 2}, {0, 3}, {0, 4}, {0, 5}, {0, 6}, {0, 7},
    {0, 8}, {0, 9}, {0, 10}, {0, 11}, {0, 12}, {0, 13}, {5, 1})
local separate = Container(false, {0, 1}, {0, 2})
local bank = Container(true, { -1, 1 }, { 7, 1 })
local containers = { separate, bank }
_G.ContainerFrameCombinedBags = combined
_G.ContainerFrameContainer = { ContainerFrames = containers }
function _G.ContainerFrameUtil_EnumerateContainerFrames() error("Bag discovery must leave the native cache alone") end

Put(0, 1, 101, 20)              -- Median wins even though the minimum loses.
Put(0, 2, 102, 1)               -- A tie is not a win.
Put(0, 3, 103, 2)               -- The vendor pays more.
Put(0, 4, 104, 2)               -- Known zero vendor price.
Put(0, 5, 101, 1, true)         -- Soulbound item with a strong market price.
Put(0, 6, 105, 1)               -- No auction data.
Put(0, 7, 106, 2)               -- Missing vendor price, will load later.
Put(0, 8, 106, 1)
Put(0, 9, 101, 1, false, 11)    -- Exact suffix value loses against vendor.
Put(0, 10, 101, 1, false, 12)   -- Bid-only for this suffix doesn't use the base median.
Put(0, 11, 101, 1, false, 13)   -- Unseen suffix uses the base median.
Put(0, 12, 107, 1, false, 12)   -- Exact suffix wins despite low base median.
Put(5, 1, 101, 4)               -- Includes the reagent bag, but not the bank.

local function GlintCount(button)
    local count = 0
    for index = 2, #button.textures do
        local star = button.textures[index]
        assert(star.visible == star.group.playing)
        if star.visible then count = count + 1 end
    end
    return count
end
local function Lit(button)
    local lit = GlintCount(button) > 0
    local glow = button.textures[1]
    if glow then assert(glow.visible == glow.group.playing) end
    return lit or (glow ~= nil and glow.visible)
end
local function ExpectLit(container, ...)
    local expected = {}
    for _, index in ipairs({ ... }) do expected[index] = true end
    for i, button in ipairs(container.items) do assert(Lit(button) == (expected[i] or false), "Slot " .. i) end
end

assert(loadfile("BagAuctionHighlights.lua"))("QuestLoom", addon)
local highlights, saved = addon.BagAuctionHighlights, { bagAuctionListingHours = 2, bagAuctionMinPercent = 0 }
highlights.Init(saved)
assert(not events and #timers == 0 and reads == 0, "Inactive without AuctionDB")
assert(not highlights.MaterialBuyout({102}, "Horde"))
_G.AuctionDB = provider
highlights.ProviderLoaded()
Flush()
assert(reads == 0 and not events.scripts.OnUpdate, "Closed player bags need no slot reads or per-frame polling")
do
    provider.Money = function(_, value) return value .. "c" end
    provider.Age = function(_, at) if at == 500 then return "4d" end end
    local each, age = highlights.MaterialBuyout({102}, "Horde")
    assert(each == "75c" and age == "4d", "Use the last minimum buyout, not the median")
    prices[105] = {500, 0, 100, 2}
    local missing, _, source = highlights.MaterialBuyout({105, 999}, "Horde")
    assert(not missing and source == "Horde")
    assert(highlights.MaterialBuyout({102}, nil) == "75c", "Missing faction uses the current AH")
    assert(highlights.MaterialBuyout({102, 105, 103}, "Horde") == "from 60c")
    prices[105], provider.Money, provider.Age = nil, nil, nil
end

combined.visible = true
combined.size = nil
bagLayout()
Fire("BAG_UPDATE_DELAYED")
assert(#timers == 1, "Open and item update should share one deferred scan")
Flush()
assert(reads == 0 and combined.size == nil, "Wait for the game to initialize the bag size")
combined.size = #combined.Items - 1
bagLayout()
Flush()
ExpectLit(combined, 1, 4, 11, 12)
combined.size = #combined.Items
bagLayout()
Flush()
ExpectLit(combined, 1, 4, 11, 12, 14)
assert(priceReads[101] == 2 and requests[106] == 1 and next(requests) == 106)
local border = combined.items[1].textures
assert(#border == 2 and border[1].blend == "ADD" and border[1].group.loop == "BOUNCE")
assert(border[1].path:find("ActionButton-Border", 1, true) and border[1].color[2] > border[1].color[3])
for i = 2, #border do
    assert(border[i].path:find("star4", 1, true) and border[i].group.loop == "REPEAT")
    assert(border[i].group.animations[3].kind == "Translation")
end
Fire("ITEM_DATA_LOAD_RESULT", 999, true)
assert(#timers == 0)
Fire("BAG_UPDATE_DELAYED")
Flush()
assert(requests[106] == 1 and border[1].group.plays == 1, "Do not request or restart unchanged slots")
vendor[106] = 8
Fire("ITEM_DATA_LOAD_RESULT", 106, true)
Flush()
ExpectLit(combined, 1, 4, 7, 8, 11, 12, 14)

-- Scans and suffix updates can flip matches without touching the bags.
prices["101:13"] = { 501, 150, 250, 1 }
subscriptions.SCAN_LINKS()
Flush()
ExpectLit(combined, 1, 4, 7, 8, 12, 14)
bag[0][1] = nil
Fire("BAG_UPDATE_DELAYED")
Flush()
ExpectLit(combined, 4, 7, 8, 12, 14)
Put(0, 2, 101, 1)
-- A pooled combined-bag button can be assigned to a different slot.
combined.items[1].slotID, combined.items[2].slotID = 2, 1
Fire("BAG_UPDATE_DELAYED")
Flush()
ExpectLit(combined, 1, 4, 7, 8, 12, 14)
assert(#combined.items[1].textures == 2 and border[1].group.plays == 2)

combined.visible, separate.visible = false, true
bagLayout()
Fire("USE_COMBINED_BAGS_CHANGED")
Flush()
ExpectLit(combined)
ExpectLit(separate, 2)
combat = true
Fire("PLAYER_REGEN_DISABLED")
Flush()
ExpectLit(separate)
combat = false
Fire("PLAYER_REGEN_ENABLED")
Flush()
ExpectLit(separate, 2)

highlights.SetEnabled(false)
assert(saved.bagAuctionHighlights == false)
ExpectLit(separate)
subscriptions.SCAN_DATA()
Fire("BAG_UPDATE_DELAYED")
assert(#timers == 0)
highlights.SetEnabled(true)
Flush()
ExpectLit(separate, 2)
separate.visible = false
bagLayout()
Flush()
ExpectLit(separate)

local premiumBags = Container(true, {1, 1}, {1, 2}, {1, 3}, {1, 4}, {1, 5}, {1, 6}, {1, 7}, {1, 8})
containers[#containers + 1] = premiumBags
vendor[108], prices[108] = 4, { 500, 4, 5, 1517 }
vendor[109], prices[109] = 4, { 500, 2, 3, 2 }
vendor[110], prices[110] = 100, { 500, 120, 142, 2 }
vendor[111], prices[111] = 100, { 500, 120, 141, 2 }
vendor[112], prices[112] = 75, { 500, 110, 128, 2 }
vendor[113], prices[113] = 75, { 500, 110, 126, 2 }
Put(1, 1, 108, 20) -- 80c for the stack, but 4c vendor each and 5c AH each.
Put(1, 2, 108, 1)
Put(1, 3, 109, 2) -- A genuinely below-vendor AH median.
Put(1, 4, 110, 1) -- Exactly 30% higher after the 2-hour deposit and cut.
Put(1, 5, 111, 1) -- Just below 30% after costs.
Put(1, 6, 104, 1) -- A known zero vendor price still allows a positive net.
Put(1, 7, 112, 1) -- 128c less the 6c cut and 45c 24-hour deposit leaves 77c.
Put(1, 8, 113, 1) -- 126c less the same cut and deposit ties the vendor at 75c.
bagLayout()
Flush()
assert(highlights.GetMinimumPercent() == 0)
ExpectLit(premiumBags, 1, 4, 5, 6, 7, 8) -- Single fish ties at 4c after the 1c minimum deposit.
highlights.SetMinimumPercent(25)
Flush()
ExpectLit(premiumBags, 4, 5, 6, 7, 8)
highlights.SetMinimumPercent(30)
assert(saved.bagAuctionMinPercent == 30 and #timers == 1)
Flush()
ExpectLit(premiumBags, 4, 6, 7, 8)

highlights.Init({ bagAuctionMinPercent = saved.bagAuctionMinPercent, bagAuctionListingHours = saved.bagAuctionListingHours })
Flush()
assert(highlights.GetMinimumPercent() == 30 and highlights.GetListingHours() == 2)
ExpectLit(premiumBags, 4, 6, 7, 8)
highlights.SetEnabled(false)
highlights.SetMinimumPercent(0)
assert(#timers == 0)
ExpectLit(premiumBags)
highlights.SetEnabled(true)
Flush()
ExpectLit(premiumBags, 1, 4, 5, 6, 7, 8)
local costsSaved = {}
highlights.Init(costsSaved)
Flush()
assert(highlights.GetListingHours() == 24, "Default to the 24-hour deposit when no preference is saved")
assert(highlights.GetMinimumPercent() == 50 and costsSaved.bagAuctionMinPercent == nil)
assert(highlights.GetSparkleIntensity() == 100, "Existing characters get the standard effect")
ExpectLit(premiumBags, 6)
highlights.SetMinimumPercent(0)
Flush()
ExpectLit(premiumBags, 6, 7)
highlights.SetListingHours(8)
Flush()
assert(costsSaved.bagAuctionListingHours == 8)
ExpectLit(premiumBags, 4, 5, 6, 7, 8) -- 20 fish would net 79c against 80c from the vendor.
playerHouse = "Neutral"
subscriptions.SCAN_DATA()
Flush()
ExpectLit(premiumBags, 6) -- Blackwater uses the higher deposit and cut.
playerHouse = "Horde"
highlights.SetListingHours(2)
Flush()
ExpectLit(premiumBags, 1, 4, 5, 6, 7, 8)

local panel = Container(false, {6, 1}, {7, 2}, {7, 3}, {6, 4})
local slots = panel.items
local activeSlots = { [slots[1]] = true, [slots[2]] = true, [slots[3]] = true, [slots[4]] = true }
local bankReads = 0
Enum.BankType = { Character = 0, Account = 1 }
panel.bankType = Enum.BankType.Character
function panel:GetActiveBankType() return self.bankType end
function panel.EnumerateValidItems()
    bankReads = bankReads + 1
    return pairs(activeSlots)
end
function panel.GenerateItemSlotsForSelectedTab() end
function panel.RefreshAllItemsForSelectedTab() end
function panel.HookScript() error("Auction highlights must not hook native bank scripts") end
_G.hooksecurefunc = function() error("Auction highlights must not hook native bank methods") end
_G.BankFrame = { BankPanel = panel }
for _, button in ipairs(slots) do
    button.GetBankTabID, button.GetContainerSlotID = button.GetBagID, button.GetID
end

Put(6, 1, 108, 20)              -- 25% gross, but below a 30% premium even before costs.
Put(7, 2, 107, 1, false, 12)    -- Variant-specific quote is a win, unlike its base quote.
Put(7, 3, 110, 1, true)         -- Bound items cannot qualify.
Put(6, 4, 110, 1)               -- Exactly 30% above vendor after the 2-hour costs.
for _, button in ipairs(slots) do button.itemInfo = bag[button.bagID][button.slotID] end
Fire("BANK_TABS_CHANGED")
Flush()
assert(bankReads == 0 and not slots[2].textures[1])

panel.visible, bankPhase = true, "opening"
local beforeOpen = reads
Fire("BANK_TABS_CHANGED")
bagLayout()
Flush()
assert(reads == beforeOpen and bankReads == 0 and not next(slots[2].textures))
bankPhase = "ready"
bankChange()
assert(#timers == 1)
Flush()
ExpectLit(panel, 1, 2, 4)
highlights.SetMinimumPercent(30)
Flush()
ExpectLit(panel, 2, 4)
ExpectLit(premiumBags, 4, 6, 7, 8)
highlights.SetListingHours(24)
Flush()
ExpectLit(panel, 2)
ExpectLit(premiumBags, 6)
highlights.SetListingHours(2)
Flush()
ExpectLit(panel, 2, 4)

-- A quest withdrawal takes over the border, but leaves the auction stars.
local glow, star = slots[2].textures[1], slots[2].textures[2]
highlights.SetBankQuestBorder(slots[2], true)
assert(not glow.visible and not glow.group.playing and star.visible and star.group.playing)
Fire("BAG_UPDATE_DELAYED")
Flush()
assert(not glow.visible and star.visible)
highlights.SetBankQuestBorder(slots[2], false)
assert(glow.visible and glow.group.playing and star.group.plays == 1)

-- Changing page can recycle slots and remove others without a bag event.
slots[2].itemInfo, slots[3].itemInfo = bag[6][1], bag[7][2]
activeSlots[slots[4]] = nil
bankChange()
Flush()
ExpectLit(panel, 3)
slots[3].itemInfo = nil
Fire("BAG_UPDATE_DELAYED")
Flush()
ExpectLit(panel)
slots[3].itemInfo = bag[7][2]
Fire("PLAYERBANKSLOTS_CHANGED")
Flush()
ExpectLit(panel, 3)

panel.bankType = Enum.BankType.Account
local beforeAccount = bankReads
bankChange()
Flush()
ExpectLit(panel)
assert(bankReads == beforeAccount)
panel.bankType = Enum.BankType.Character
bankChange()
Flush()
ExpectLit(panel, 3)
highlights.SetEnabled(false)
ExpectLit(panel)
ExpectLit(premiumBags)
highlights.SetBankQuestBorder(slots[3], true)
highlights.SetEnabled(true)
Flush()
assert(not slots[3].textures[1].visible and slots[3].textures[2].group.playing)
panel.visible, bankPhase = false, "closed"
bankChange()
Flush()
ExpectLit(panel)
ExpectLit(premiumBags, 4, 6, 7, 8)

local variantBags = Container(true, {2, 1}, {2, 2})
containers[#containers + 1] = variantBags
local market = { 500, 2050, 2500, 54 }
local expensiveVariant = { 500, 12000, 12000, 1 }
vendor[114], prices[114] = 1969, market
prices["114:15"], prices["114:16"] = expensiveVariant, { 500, 1400, 1400, 1 }
Put(2, 1, 114, 1, false, 15)
Put(2, 2, 114, 1, false, 16)
local auctionSettings = {}
highlights.Init(auctionSettings)
Flush()
ExpectLit(variantBags) -- One costly suffix listing should not beat the broader market.
market[3] = 5000
subscriptions.SCAN_DATA()
Flush()
ExpectLit(variantBags, 1) -- A profitable base median cannot raise a cheaper variant's quote.
local thinVariantAlpha = variantBags.items[1].textures[2].color[4]
prices[114] = nil
subscriptions.SCAN_DATA()
Flush()
ExpectLit(variantBags) -- A lone variant with no other market quote is insufficient.
market[3], expensiveVariant[4], prices[114] = 2500, 2, market
subscriptions.SCAN_LINKS()
Flush()
ExpectLit(variantBags, 1) -- More than one unit avoids the existing one-unit cap.
assert(variantBags.items[1].textures[2].color[4] > thinVariantAlpha, "A lone suffix quote also uses a conservative minimum")

do
    local day = 86400
    local today = 100 * day
    local now = today + 3600
    function GetServerTime() return now end

    local eggshells, rareItem = 115, 116
    local function Daily(age, minimum, median)
        return { today - age * day, minimum, median, 32, 2 }
    end
    local eggHistory = { Daily(12, 8, 11), Daily(6, 6, 9), Daily(1, 7, 10) }
    local rareHistory = {
        Daily(14, 11800000, 13600000), Daily(5, 12000000, 14000000), Daily(1, 12100000, 14200000),
    }
    local histories = {
        Horde = { [eggshells] = eggHistory, ["116:17"] = rareHistory,
            [rareItem] = { Daily(14, 45000, 50000), Daily(5, 40000, 55000), Daily(2, 45000, 53000) } },
        Neutral = { [eggshells] = {
            Daily(12, 240000, 1190000), Daily(6, 255000, 1250000), Daily(1, 250000, 1250000),
        } },
    }
    local historyReads = {}
    function provider.DailyHistory(_, key, house)
        assert(house == playerHouse, "Read history from the house that supplied the quote")
        historyReads[key] = (historyReads[key] or 0) + 1
        return histories[house][key]
    end

    premiumBags.visible, variantBags.visible = false, false
    local marketBags = Container(true, {3, 1}, {3, 2})
    containers[#containers + 1] = marketBags
    vendor[eggshells], prices[eggshells] = 4, { now, 7, 10, 9 }
    vendor[rareItem], prices["116:17"] = 25000, { now, 12000000, 14000000, 9 }
    Put(3, 1, eggshells, 20)
    Put(3, 2, rareItem, 1, false, 17)
    Put(6, 1, eggshells, 2)
    Put(7, 2, rareItem, 1, false, 17)
    slots[1].itemInfo, slots[2].itemInfo, slots[3].itemInfo = bag[6][1], bag[7][2], nil
    panel.visible, bankPhase = true, "ready"
    bankChange()
    Flush()
    ExpectLit(marketBags, 1, 2)
    ExpectLit(panel, 1, 2)

    -- Cracked Egg Shells vendor for 4c. AHDB sees only nine units with a 25g
    -- minimum and a 125g median. The date's rollup contains this same spike.
    local spike = { now, 250000, 1250000, 9 }
    prices[eggshells] = spike
    eggHistory[#eggHistory + 1] = { now, 250000, 1250000, 9, 1 }
    historyReads = {}
    subscriptions.SCAN_DATA()
    Flush()
    ExpectLit(marketBags, 2)
    ExpectLit(panel, 2)
    assert(historyReads[eggshells] == 1 and historyReads["116:17"] == 1 and not historyReads[rareItem],
        "Check each used price once across bags and bank and keep suffix history separate")

    -- A high median alone does not establish the outlier.
    spike[2] = 7
    subscriptions.SCAN_DATA()
    Flush()
    ExpectLit(marketBags, 1, 2)
    ExpectLit(panel, 1, 2)

    -- The same high prices on a deeper scan retain the usual cost checks.
    spike[2], spike[4] = 250000, 80
    subscriptions.SCAN_TOTALS()
    Flush()
    ExpectLit(marketBags, 1, 2)

    -- Twenty units can still be one stack. Use the correct house's history.
    spike[4] = 20
    playerHouse = "Neutral"
    subscriptions.SCAN_DATA()
    Flush()
    ExpectLit(marketBags, 1, 2)
    ExpectLit(panel, 1, 2)

    -- Two eligible historical days are insufficient. Exclude old dates,
    -- duplicates, bid-only points and the quote's own day from the baseline.
    playerHouse = "Horde"
    histories.Horde[eggshells] = { Daily(31, 7, 10), Daily(6, 6, 9), Daily(1, 7, 10), Daily(1, 7, 10),
        Daily(2, 0, 0), { now - 60, 7, 10, 12, 1 }, eggHistory[#eggHistory] }
    subscriptions.HISTORY_MERGED()
    Flush()
    ExpectLit(marketBags, 1, 2)
    ExpectLit(panel, 1, 2)
    histories.Horde[eggshells] = eggHistory
    subscriptions.HISTORY_MERGED()
    Flush()
    ExpectLit(marketBags, 2)
    ExpectLit(panel, 2)

    -- Favoriting one carried copy leaves other copies eligible for the price effect.
    addon.InventoryFavorites = { IsFavorite = function(bagID, slotID) return bagID == 3 and slotID == 2 end }
    highlights.FavoritesChanged()
    Flush()
    ExpectLit(marketBags)
    ExpectLit(panel, 2)
    addon.InventoryFavorites = nil
    highlights.FavoritesChanged()
    Flush()
    ExpectLit(marketBags, 2)
end

do
    local spreadBags = Container(true, {4, 1}, {4, 2}, {4, 3}, {4, 4}, {4, 5}, {4, 6})
    containers[#containers + 1] = spreadBags
    vendor[117], prices[117] = 100, { 500, 272, 20000, 42 } -- 99c at the minimum after cut and deposit.
    vendor[118], prices[118] = 100, { 500, 273, 20000, 42 } -- 1s even with a much higher median.
    vendor[119], prices[119] = 0, { 500, 105, 1200, 42 }
    vendor[120], prices[120] = 0, { 500, 106, 1200, 42 }
    vendor[121], prices[121] = 100, { 500, 800, 1200, 42 }
    for i = 1, 4 do Put(4, i, 116 + i, 1) end
    Put(4, 5, 121, 20)
    Put(4, 6, 121, 1)
    slots[1].itemInfo = bag[4][2]
    local snapshot = Button({ visible = true }, 0, 1)
    local savedItem = { id = 118, count = 1, bound = false }
    addon.CharacterInventoryView = { RefreshAuction = function()
        highlights.ShowSnapshot(snapshot, savedItem, highlights.PriceContext())
    end }
    subscriptions.SCAN_DATA()
    Flush()
    ExpectLit(spreadBags, 1, 2, 3, 4, 5, 6)
    local weakButton, strongButton = spreadBags.items[1], spreadBags.items[2]
    local weak, strong = weakButton.textures[2], strongButton.textures[2]
    local function ExpectStrongCount(count)
        assert(GlintCount(strongButton) == count and GlintCount(slots[1]) == count and GlintCount(snapshot) == count,
            "Use the same amount in bags, the personal bank and saved inventory")
    end
    assert(GlintCount(weakButton) == 1, "A stack earning 99c at the lowest buyout gets the quiet effect")
    ExpectStrongCount(4)
    assert(GlintCount(spreadBags.items[3]) == 1 and GlintCount(spreadBags.items[4]) == 4, "Reserve a deposit on zero-vendor items")
    assert(GlintCount(spreadBags.items[5]) == 9 and GlintCount(spreadBags.items[6]) == 4, "Use profit for the whole stack")
    assert(strong.color[4] > weak.color[4] and strong.size[1] > weak.size[1], "A higher minimum gives brighter, larger glints")
    assert(spreadBags.items[4].textures[2].color[4] > spreadBags.items[3].textures[2].color[4], "Scale zero-vendor items too")
    local brightness = strong.color[4]
    assert(slots[1].textures[2].color[4] == brightness and snapshot.textures[2].color[4] == brightness)
    highlights.SetBankQuestBorder(slots[1], true)
    prices[118][3] = 25000
    subscriptions.SCAN_DATA()
    Flush()
    assert(strong.color[4] == brightness, "The minimum determines glint strength")
    ExpectStrongCount(4)
    local bagPlays, bankPlays, snapshotPlays = strong.group.plays, slots[1].textures[2].group.plays, snapshot.textures[2].group.plays
    local extra = strongButton.textures[5]
    prices[118][2] = 100
    subscriptions.SCAN_DATA()
    Flush()
    assert(Lit(strongButton) and strong.color[4] < weak.color[4])
    ExpectStrongCount(1)
    assert(not extra.visible, "A smaller premium stops the extra animations")
    assert(slots[1].textures[2].color[4] == strong.color[4] and snapshot.textures[2].color[4] == strong.color[4])
    assert(strong.group.plays == bagPlays and slots[1].textures[2].group.plays == bankPlays
        and snapshot.textures[2].group.plays == snapshotPlays, "Updating strength does not restart active glints")
    assert(not slots[1].textures[1].visible and slots[1].textures[2].visible, "The quest border keeps priority")

    prices[118][2] = 10693 -- 99s 99c after the sale cut and reserved deposit.
    subscriptions.SCAN_DATA()
    Flush()
    ExpectStrongCount(4)
    prices[118][2] = 10694 -- Exactly 1g net.
    subscriptions.SCAN_DATA()
    Flush()
    ExpectStrongCount(9)
    assert(strongButton.textures[5] == extra and extra.visible and strong.group.plays == bagPlays,
        "Growing the effect reuses hidden glints without restarting the others")
    local function Period(texture)
        local fadeIn, fadeOut = unpack(texture.group.animations)
        return fadeIn.SetStartDelayValue[1] + fadeIn.SetDurationValue[1]
            + fadeOut.SetDurationValue[1] + fadeOut.SetEndDelayValue[1]
    end
    for index = 2, #strongButton.textures do
        assert(math.abs(Period(strongButton.textures[index]) - Period(strong)) < 1e-8, "Keep the twinkle period steady")
    end

    highlights.SetProfitSparkles("silver", 6)
    highlights.SetProfitSparkles("gold", 2)
    assert(auctionSettings.bagAuctionSilverSparkles == 6 and auctionSettings.bagAuctionGoldSparkles == 2 and #timers == 1)
    Flush()
    ExpectStrongCount(2)
    assert(GlintCount(spreadBags.items[4]) == 6 and GlintCount(weakButton) == 1, "Gold uses its own setting even when silver is higher")

    local standardAlpha, standardSize = strong.color[4], strong.size[1]
    highlights.SetSparkleIntensity(25)
    assert(auctionSettings.bagAuctionSparkleIntensity == 25 and #timers == 1)
    Flush()
    ExpectLit(spreadBags, 1, 2, 3, 4, 5, 6)
    ExpectStrongCount(2)
    assert(strong.color[4] < standardAlpha and strong.size[1] < standardSize)
    assert(not slots[1].textures[1].visible, "Changing sparkle intensity keeps the quest border visible")
    highlights.SetSparkleIntensity(25)
    highlights.SetSparkleIntensity(200)
    assert(#timers == 0 and highlights.GetSparkleIntensity() == 25)
    highlights.Init({ bagAuctionSparkleIntensity = auctionSettings.bagAuctionSparkleIntensity,
        bagAuctionSilverSparkles = auctionSettings.bagAuctionSilverSparkles,
        bagAuctionGoldSparkles = auctionSettings.bagAuctionGoldSparkles })
    Flush()
    assert(highlights.GetSparkleIntensity() == 25 and highlights.GetProfitSparkles("silver") == 6)
    ExpectStrongCount(2)

    highlights.SetSparkleIntensity(150)
    Flush()
    ExpectLit(spreadBags, 1, 2, 3, 4, 5, 6)
    ExpectStrongCount(2)
    assert(GlintCount(spreadBags.items[4]) == 6, "Brightness and size leave the configured sparkle amount alone")
    assert(strong.color[4] > standardAlpha and strong.size[1] > standardSize)
    assert(strong.group.plays == bagPlays and slots[1].textures[2].group.plays == bankPlays
        and snapshot.textures[2].group.plays == snapshotPlays, "Changing intensity keeps active glints running")
    highlights.SetProfitSparkles("gold", 0)
    Flush()
    ExpectStrongCount(0)
    assert(Lit(strongButton) and Lit(snapshot) and not Lit(slots[1]), "Glow only respects the quest border")
    highlights.SetProfitSparkles("gold", 10)
    assert(highlights.GetProfitSparkles("gold") == 0 and #timers == 0)
    highlights.ShowSnapshot(snapshot)
    assert(not Lit(snapshot), "Hiding a snapshot also stops its glow")
    highlights.SetLootSuggestion(strongButton)
    Flush()
    assert(not Lit(strongButton), "A red loot suggestion takes precedence over gold sparkles")
    highlights.SetLootSuggestion(nil)
    Flush()
    assert(Lit(strongButton), "Restore auction highlights when the loot suggestion ends")
end

print("Verified auction costs, silver and gold profit sparkles in all inventory views, saved appearance, and thin-scan outliers")

do
    panel.visible, bankPhase = false, "closed"
    local merchantBags = Container(true, {0,1}, {0,2}, {0,3}, {0,4}, {0,5}, {0,6}, {0,7}, {0,8}, {0,9}, {0,10})
    _G.ContainerFrameCombinedBags = merchantBags
    _G.ContainerFrameContainer.ContainerFrames = {}
    local now = GetServerTime()
    for i=1,10 do
        Put(0, i, 200+i, 2)
        bag[0][i].hasNoValue, bag[0][i].isLocked = false, false
        if i < 9 then prices[200+i] = {now, 101, 105, 5} end
    end
    C_Item.GetItemInfo = function(id)
        return "Item", nil, id == 210 and 0 or 1, 1, 1, nil, nil, 20, "", 1, 100, id == 207 and 9 or 15
    end
    C_Container.GetContainerItemQuestInfo = function(_, slot) return {isQuestItem=slot==3} end
    addon.QuestItems = {Get=function() return {questTitlesByItem={[204]=true}} end}
    addon.InventoryFavorites = {IsFavorite=function(_, slot) return slot == 5 end}
    addon.Gathering = {Counts=function() return 2,0 end}
    prices[202][3] = 110 -- Some gain, below the auction sparkle threshold.
    prices[206][1] = now - 8*86400
    local settings = {bagAuctionHighlights=false, gatheringMinimums={[208]=1}}
    highlights.Init(settings)
    highlights.SetEnabled(false)
    Fire("MERCHANT_SHOW")
    Flush()
    ExpectLit(merchantBags)
    settings.bagVendorHighlights = true
    highlights.VendorChanged()
    Flush()
    ExpectLit(merchantBags, 1, 10)
    local button = merchantBags.items[1]
    assert(button.sign.text == "$" and button.sign.shown and GlintCount(button)==2 and not button.textures[1].visible)
    bag[0][1].isLocked = true
    Fire("BAG_UPDATE_DELAYED")
    Flush()
    assert(not button.sign.shown and not Lit(button))
    bag[0][1].isLocked = false
    highlights.SetEnabled(true)
    prices[201] = {now, 900, 1000, 5}
    Flush()
    assert(not button.sign.shown and Lit(button) and button.textures[1].visible, "Reused slots switch back to auction glow")
    Fire("MERCHANT_CLOSED")
    Flush()
    ExpectLit(merchantBags, 1)
    assert(not merchantBags.items[10].sign.shown)
    Fire("MERCHANT_SHOW")
    Flush()
    assert(merchantBags.items[10].sign.shown)
    settings.bagVendorHighlights = false
    highlights.VendorChanged()
    Flush()
    ExpectLit(merchantBags, 1)
    _G.AuctionDB, events = nil, nil
    settings.bagVendorHighlights = true
    assert(loadfile("BagAuctionHighlights.lua"))("QuestLoom", addon)
    merchantBags.items[10] = Button(merchantBags, 0, 10)
    addon.BagAuctionHighlights.Init(settings)
    Fire("MERCHANT_SHOW")
    Flush()
    assert(merchantBags.items[10].sign.shown, "Gray junk works without AuctionDB")
    Fire("MERCHANT_CLOSED")
    Flush()
    assert(not merchantBags.items[10].sign.shown and not Lit(merchantBags.items[10]))
end
print("Verified merchant-only vendor signs, sale safeguards and independent auction effects")
