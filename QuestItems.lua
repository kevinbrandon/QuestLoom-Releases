local _, addon = ...
local QuestItems = {}
addon.QuestItems = QuestItems

local saved, changed
local bags, bankLive = nil, false
local BankWindow = addon.BankWindow
local pendingBags, pendingBank, queued
local result = { items = {}, pickups = {}, byQuest = {}, questTitlesByItem = {}, bankQuests = {}, abandoned = {}, abandonedCount = 0 }
local waitingNames = {}
local abandonSelection, pendingAbandons = nil, {}
local historyQueued

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function IsNumber(value, minimum)
    return Readable(value) and type(value) == "number" and value >= minimum and value < math.huge
end

local function IsTable(value)
    return Readable(value) and type(value) == "table"
end

local function PublicTable(value)
    return IsTable(value) and not (_G.issecrettable and _G.issecrettable(value))
end

local function Plain(value)
    if not Readable(value) or type(value) ~= "string" then return end
    value = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        :gsub("|H.-|h%[?(.-)%]?|h", "%1"):match("^%s*(.-)%s*$")
    if value ~= "" then return value end
end

local function ItemID(value)
    if not Readable(value) then return end
    if IsNumber(value, 1) then return value end
    if type(value) == "string" then return tonumber(value:match("item:(%d+)")) end
end

local function ItemName(id)
    local getter = C_Item and C_Item.GetItemNameByID
    if getter then return Plain(getter(id)) end
end

local function FillItemInfo(item)
    local getter = C_Item and C_Item.GetItemInfoInstant
    if not getter or (item.icon and item.questItem) then return end
    local icon, class = select(5, getter(item.id))
    if not item.icon and IsNumber(icon, 1) then item.icon = icon end
    local questClass = Enum and Enum.ItemClass and (Enum.ItemClass.Questitem or Enum.ItemClass.Quest)
    item.questItem = item.questItem or (Readable(class) and class == (questClass or 12))
end

local function Time()
    return GetServerTime and GetServerTime() or time()
end

local function ContainerApis()
    return C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo
end

local function ScanContainer(id, label, size, carried)
    if not IsNumber(size, 0) or size > 300 then return end
    local container = { label = label, size = size, items = {} }
    for slot = 1, size do
        local info = C_Container.GetContainerItemInfo(id, slot)
        if not Readable(info) then return end
        if info ~= nil then
            if not IsTable(info) or not IsNumber(info.itemID, 1) or not IsNumber(info.stackCount, 1) then return end
            local item = {
                id = info.itemID,
                count = info.stackCount,
                name = Plain(info.hyperlink) or ItemName(info.itemID),
                icon = IsNumber(info.iconFileID, 1) and info.iconFileID or nil,
                link = Readable(info.hyperlink) and type(info.hyperlink) == "string" and info.hyperlink or nil,
                quality = IsNumber(info.quality, 0) and info.quality or nil,
                favorite = carried and addon.InventoryFavorites and addon.InventoryFavorites.IsFavorite(id, slot) or nil,
            }
            if Readable(info.isBound) and type(info.isBound) == "boolean" then item.bound = info.isBound end
            local getQuest = C_Container.GetContainerItemQuestInfo
            local quest = getQuest and getQuest(id, slot)
            if IsTable(quest) then
                item.questID = ItemID(quest.questID)
                item.questItem = (Readable(quest.isQuestItem) and quest.isQuestItem == true)
                    or item.questID ~= nil or nil
            end
            container.items[slot] = item
        elseif C_Container.GetContainerItemID then
            -- An occupied slot whose details haven't loaded is not an empty slot.
            local itemID = C_Container.GetContainerItemID(id, slot)
            if not Readable(itemID) or (itemID ~= nil and itemID ~= 0) then return end
        end
    end
    return container
end

local function ScanBags(withIDs)
    if not ContainerApis() then return end
    local indices = Enum and Enum.BagIndex or {}
    local snapshot = {}
    local function Add(id, label)
        local size = C_Container.GetContainerNumSlots(id)
        if not IsNumber(size, id == 0 and 1 or 0) then return false end
        local view = ScanContainer(id, label, size, true)
        if not view then return false end
        if withIDs then view.bagID = id end
        if size > 0 then snapshot[#snapshot + 1] = view end
        return true
    end
    if not Add(indices.Backpack or 0, "Backpack") then return end
    for id = 1, NUM_BAG_SLOTS or 4 do
        if not Add(id, id == indices.ReagentBag and "Reagent bag" or "Bag " .. id) then return end
    end
    if IsNumber(indices.ReagentBag, (NUM_BAG_SLOTS or 4) + 1) then
        if not Add(indices.ReagentBag, "Reagent bag") then return end
    end
    if indices.Keyring then Add(indices.Keyring, "Keyring") end
    return snapshot
end

local function ScanBank(withIDs)
    if not BankWindow.GetFrame() or not ContainerApis() then return end
    local bankType = Enum and Enum.BankType and Enum.BankType.Character
    local bank = C_Bank
    if bankType == nil or not (bank and bank.FetchPurchasedBankTabIDs and bank.FetchNumPurchasedBankTabs) then
        return
    end
    if bank.CanViewBank then
        local viewable = bank.CanViewBank(bankType)
        if not Readable(viewable) or not viewable then return end
    end
    local ids, purchased = bank.FetchPurchasedBankTabIDs(bankType), bank.FetchNumPurchasedBankTabs(bankType)
    if not IsTable(ids) or not IsNumber(purchased, 1) or #ids ~= purchased then return end
    local snapshot, seen = {}, {}
    for index, id in ipairs(ids) do
        if not IsNumber(id, (NUM_BAG_SLOTS or 4) + 1) or seen[id] then return end
        seen[id] = true
        local size = C_Container.GetContainerNumSlots(id)
        if IsNumber(size, 1) then
            local label = index == 1 and "Main bank" or ("Bank bag " .. (index - 1))
            local view = ScanContainer(id, label, size)
            if not view then return end
            if withIDs then view.bagID = id end
            snapshot[#snapshot + 1] = view
        elseif Readable(size) and size == 0 and index > 1 and bank.ShouldUsePlayerBagsInBank
            and bank.BankBagTypeAndIDToInvSlot and GetInventoryItemID then
            -- Forever lets you purchase a slot before equipping a bank bag there.
            local playerBags = bank.ShouldUsePlayerBagsInBank()
            if not Readable(playerBags) or playerBags ~= true then return end
            local slot = bank.BankBagTypeAndIDToInvSlot(bankType, index)
            if not IsNumber(slot, 0) then return end
            local equipped = GetInventoryItemID("player", slot + 1)
            if not Readable(equipped) or equipped ~= nil then return end
        else
            return
        end
    end
    return { at = Time(), containers = snapshot }
end

local function BankSnapshot()
    local snapshot = saved and saved.bank
    if IsTable(snapshot) and IsNumber(snapshot.at, 1) and IsTable(snapshot.containers) then
        return snapshot
    end
end

local function OwnedItems(carried, snapshot)
    local items, names = {}, {}
    snapshot = snapshot or BankSnapshot()
    local function Add(containers, where)
        for order, container in ipairs(containers) do
            for slot, stored in pairs(container.items) do
                local id = stored.id
                local item = items[id]
                if not item then
                    item = { id = id, name = ItemName(id) or stored.name, bags = 0, bank = 0,
                        bagsSlots = {}, bankSlots = {}, quests = {} }
                    items[id] = item
                end
                if stored.questItem or stored.questID then item.questItem = true end
                if not item.icon and IsNumber(stored.icon, 1) then item.icon = stored.icon end
                item.name = item.name or stored.name
                item[where] = item[where] + stored.count
                local locations = item[where .. "Slots"]
                locations[#locations + 1] = { bag = container.label, bagID = container.bagID, slot = slot, count = stored.count, order = order }
            end
        end
    end
    Add(carried or bags or {}, "bags")
    if snapshot then Add(snapshot.containers, "bank") end
    waitingNames = {}
    local function LocationLess(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.slot < b.slot
    end
    for id, item in pairs(items) do
        local name = item.name and item.name:lower()
        if name then names[name] = names[name] == nil and id or false end
        if not name then waitingNames[id] = true end
        FillItemInfo(item)
        table.sort(item.bagsSlots, LocationLess)
        table.sort(item.bankSlots, LocationLess)
    end
    return items, names
end

local function ObjectiveName(text)
    text = Plain(text)
    if not text then return end
    local name = text:match("^%d+%s*/%s*%d+%s+(.+)$")
        or text:match("^(.-)%s*:%s*%d+%s*/%s*%d+$") or text
    return Plain(name)
end

local function ObjectiveKey(text)
    local name = ObjectiveName(text)
    return name and name:lower()
end

function QuestItems.EntryForObjective(group, objective)
    if not (group and group.items and PublicTable(objective)) or not Readable(objective.type)
        or objective.type ~= "item" then return end
    local id = ItemID(objective.itemID)
    local name = not id and ObjectiveKey(objective.text)
    if not id and not name then return end
    local match
    for _, entry in ipairs(group.items) do
        if id then
            if id == entry.item.id then return entry end
        elseif name and ((entry.objectiveNames and entry.objectiveNames[name]) or entry.item.name:lower() == name) then
            if match then return nil end -- Don't merge an ambiguous name.
            match = entry
        end
    end
    return match
end

-- A tracker refresh can check readiness, synchronize watches and build rows
-- in the same callback. Share native log records only for that callback.
function QuestItems.LogInfo(index, snapshot)
    if not snapshot then return C_QuestLog.GetInfo(index) end
    if snapshot[index] == nil then
        local info = C_QuestLog.GetInfo(index)
        snapshot[index] = IsTable(info) and info or false
    end
    return snapshot[index] or nil
end

local function ActiveQuests(snapshot)
    local active = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return active end
    local count = C_QuestLog.GetNumQuestLogEntries()
    if IsTable(count) then count = count.numShownEntries or count.numQuests end
    local header
    for index = 1, IsNumber(count, 0) and count or 0 do
        local info = QuestItems.LogInfo(index, snapshot)
        if IsTable(info) and Readable(info.isHeader) and info.isHeader then
            header = Plain(info.title)
        elseif IsTable(info) and Readable(info.isHeader) and not info.isHeader
            and IsNumber(info.questID, 1) then
            active[info.questID] = { index = index, title = Plain(info.title), header = header }
            saved.knownQuests[info.questID] = header or true
        end
    end
    -- Collapsing a quest log header may hide its child rows from GetInfo.
    -- Keep those known quests only while WoW still says the character is on them.
    local watchCount = C_QuestLog.GetNumQuestWatches and C_QuestLog.GetNumQuestWatches()
    if IsNumber(watchCount, 1) and C_QuestLog.GetQuestIDForQuestWatchIndex then
        for index = 1, watchCount do
            local id = C_QuestLog.GetQuestIDForQuestWatchIndex(index)
            if IsNumber(id, 1) and not saved.knownQuests[id] then saved.knownQuests[id] = true end
        end
    end
    if C_QuestLog.IsOnQuest then
        for id, savedHeader in pairs(saved.knownQuests) do
            if not active[id] and IsNumber(id, 1) then
                local onQuest = C_QuestLog.IsOnQuest(id)
                if Readable(onQuest) and onQuest == true then
                    local index = C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(id)
                    local title = C_QuestLog.GetTitleForQuestID and Plain(C_QuestLog.GetTitleForQuestID(id))
                    active[id] = { index = IsNumber(index, 1) and index or nil, title = title, header = Plain(savedHeader) }
                elseif Readable(onQuest) and onQuest == false and IsNumber(count, 1) then
                    saved.knownQuests[id] = nil
                end
            end
        end
    end
    return active
end

function QuestItems.GetActiveQuests(snapshot)
    if not saved then return end
    if not snapshot then return ActiveQuests() end
    if not snapshot.active then snapshot.active = ActiveQuests(snapshot) end
    return snapshot.active
end

local deliveryVerbs = { bring = true, take = true, deliver = true, give = true, carry = true, ["return"] = true }

local function NamesDelivery(texts, itemName)
    if not IsTable(texts) or not itemName then return false end
    local name = itemName:lower():gsub("^the%s+", "")
    for _, objective in ipairs(texts) do
        local text = Plain(objective)
        if text then
            local verb, object = text:lower():match("^(%a+)%s+(.-)%s+to%s+")
            if deliveryVerbs[verb] and object:gsub("^the%s+", "") == name then
                return true
            end
        end
    end
    return false
end

local function MatchQuestItems(all, names, turnIns)
    local db = addon.QuestieLocations and addon.QuestieLocations.Provider and addon.QuestieLocations.Provider()
    local provider = db and db.Quest
    db = db or LibQuestieDB
    provider = provider or db and db.flavor and db.flavor.name == "Forever"
        and db.RequireContract and db.RequireContract(4) and db.Quest or nil
    local active = ActiveQuests()
    for id, entry in pairs(active) do
        local title = entry.title or ("Quest " .. id)
        local delivery, needsBank, missing
        local function Link(itemID, required, collection, objectiveName)
            local item = all[itemID]
            if not item then return end
            item.questItem = true
            local quest = item.quests[id] or { title = title, required = 0, collect = 0 }
            quest.required = math.max(quest.required, required or 0)
            if collection then
                quest.collect = math.max(quest.collect, required)
                delivery = true
                if item.bags < required then needsBank = true end
                if item.bags + item.bank < required then missing = true end
            end
            if objectiveName and (not item.name or item.name:lower() ~= objectiveName) then
                quest.objectiveNames = quest.objectiveNames or {}
                quest.objectiveNames[objectiveName] = true
            end
            item.quests[id] = quest
        end
        local dbNames = {}
        local metadata = provider and provider.objectives and provider.objectives(id)
        if IsTable(metadata) and IsTable(metadata[3]) then
            for _, objective in ipairs(metadata[3]) do
                local itemID = ItemID(objective[1])
                if itemID and all[itemID] then
                    Link(itemID)
                    local function AddName(value)
                        local name = Plain(value)
                        if name then
                            name = name:lower()
                            if dbNames[name] == nil then dbNames[name] = itemID
                            elseif dbNames[name] ~= itemID then dbNames[name] = false end
                        end
                    end
                    AddName(all[itemID].name)
                    if db.Item and db.Item.name then AddName(db.Item.name(itemID)) end
                    AddName(objective[2])
                end
            end
        end
        local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
        if PublicTable(objectives) then
            for _, objective in ipairs(objectives) do
                if not PublicTable(objective) or not Readable(objective.type) then
                    missing = true
                elseif objective.type == "item" then
                    local name = ObjectiveKey(objective.text)
                    local itemID = ItemID(objective.itemID) or (name and
                        (dbNames[name] == nil and names[name] or dbNames[name]))
                    if itemID and all[itemID] and IsNumber(objective.numRequired, 1) then
                        Link(itemID, objective.numRequired, true, name)
                    else
                        missing = true
                        if itemID then Link(itemID, nil, nil, name) end
                    end
                elseif not Readable(objective.finished) or not objective.finished then
                    missing = true
                end
            end
        end
        local complete = C_QuestLog.IsComplete and C_QuestLog.IsComplete(id)
        if Readable(complete) then
            local required = complete and 0 or 1
            if entry.index and GetQuestLogSpecialItemInfo then
                Link(ItemID(GetQuestLogSpecialItemInfo(entry.index)), required)
            end
            local source = provider and provider.sourceItemId and ItemID(provider.sourceItemId(id))
            if source and all[source] then
                -- Simple deliveries can have only a source item and a written hand-in instruction.
                -- A source item alone could be a keepsake or an already-used tool.
                local courier = IsTable(metadata) and not next(metadata)
                    and provider.objectivesText and NamesDelivery(provider.objectivesText(id), all[source].name)
                Link(source, courier and 1 or nil, courier)
            end
            local sources = provider and provider.requiredSourceItems and provider.requiredSourceItems(id)
            if IsTable(sources) then
                for _, itemID in ipairs(sources) do Link(ItemID(itemID), required) end
            end
            -- A stored stack can finish the last collection objective. The
            -- quest log still decides when the actual turn-in becomes ready.
            if turnIns and delivery and not missing and (complete or needsBank) then
                turnIns[id] = needsBank and "bank" or "bags"
            end
        end
    end
    return active
end

-- Older versions kept explicit itemless abandonments only in this character's history.
local function RestoreAbandons(history)
    if saved.abandonsRestored or not (history and history.Records) then return end
    if not (addon.CharacterStorage and addon.CharacterStorage.Current()) then return end
    for id, quest in pairs(history.Records()) do
        if quest.abandonedAt and not quest.completed and not saved.abandoned[id]
            and quest.abandonedAt > (quest.acceptedAt or 0) and quest.abandonedAt >= (quest.activeAt or 0)
            and not (history.Completion and history.Completion(id)) then
            local title = Plain(quest.title) or C_QuestLog.GetTitleForQuestID and Plain(C_QuestLog.GetTitleForQuestID(id))
            saved.abandoned[id] = { title = title or ("Quest " .. id), items = {} }
        end
    end
    saved.abandonsRestored = true
end

local function CollectAbandoned(all, snapshot)
    local groups, seen, count = {}, {}, 0
    local canPrune = bags and snapshot and (bankLive or BankWindow.Status() == "closed")
    for id, record in pairs(saved.abandoned) do
        local onQuest = C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(id)
        if Readable(onQuest) and onQuest == true then
            saved.abandoned[id] = nil
        elseif Readable(onQuest) and onQuest == false then
            local group = { id = id, title = record.title, items = {} }
            for itemID in pairs(record.items) do
                local item = all[itemID]
                if item then
                    item.name = item.name or ("Item " .. item.id)
                    group.items[#group.items + 1] = { item = item, count = 0, alsoActive = next(item.quests) ~= nil }
                    if not seen[itemID] then
                        seen[itemID] = true
                        count = count + 1
                    end
                elseif canPrune then
                    -- Once an item is gone, don't report a newly acquired copy later.
                    record.items[itemID] = nil
                end
            end
            if #group.items > 0 then
                table.sort(group.items, function(a, b)
                    if a.item.name ~= b.item.name then return a.item.name < b.item.name end
                    return a.item.id < b.item.id
                end)
            end
            groups[#groups + 1] = group
        end
    end
    table.sort(groups, function(a, b)
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    return groups, count
end

-- Turn-ins consume their materials. A quest tool can serve multiple quests.
function QuestItems.PickupCount(item, skipped)
    local collectionCount, reusableCount = 0, 0
    for id, quest in pairs(item.quests) do
        if not skipped or not skipped[id] then
            collectionCount = collectionCount + quest.collect
            if quest.collect == 0 then reusableCount = math.max(reusableCount, quest.required) end
        end
    end
    return math.max(0, math.min(item.bank, math.max(collectionCount, reusableCount) - item.bags))
end

-- Saved slot numbers are only for display. Resolve both sides of a transfer
-- from the open character bank and bags, with transient container IDs.
function QuestItems.LiveBankInventory()
    if not BankWindow.GetPersonalPanel() then return end
    local carried, snapshot = ScanBags(true), ScanBank(true)
    if not carried or not snapshot then return end
    local items, names = OwnedItems(carried, snapshot)
    MatchQuestItems(items, names)
    return items, carried
end

local function SameDeliveries(before, after)
    if not before then return not next(after) end
    for id, source in pairs(after) do
        if before[id] ~= source then return false end
    end
    for id in pairs(before) do
        if not after[id] then return false end
    end
    return true
end

local function BuildResult()
    local all, names = OwnedItems()
    local turnIns = {}
    MatchQuestItems(all, names, bags and turnIns)
    local snapshot = BankSnapshot()
    local nextResult = { turnIns = turnIns, turnInsChanged = not SameDeliveries(result.turnIns, turnIns),
        items = {}, pickups = {}, byQuest = {}, questTitlesByItem = {}, bankQuests = {}, at = snapshot and snapshot.at,
        bankLive = bankLive, bagsKnown = bags ~= nil }
    nextResult.abandoned, nextResult.abandonedCount = CollectAbandoned(all, snapshot)
    for _, item in pairs(all) do
        if item.questItem then
            item.name = item.name or ("Item " .. item.id)
            item.pickup = bags and item.bank > 0 and QuestItems.PickupCount(item) or 0
            local titles = {}
            for id, quest in pairs(item.quests) do
                titles[#titles + 1] = quest.title
                local group = nextResult.byQuest[id] or { title = quest.title, items = {} }
                local take = bags and math.max(0, math.min(item.bank, quest.required - item.bags)) or 0
                -- The same turn-in material can be shared by two active quests
                -- even when the bags hold enough for either quest on its own.
                local shared = take < item.pickup and quest.collect > 0
                group.items[#group.items + 1] = {
                    item = item, count = take, shared = shared, objectiveNames = quest.objectiveNames,
                }
                nextResult.byQuest[id] = group
                if take > 0 or shared then nextResult.bankQuests[id] = group end
            end
            if #titles > 0 then
                table.sort(titles)
                nextResult.questTitlesByItem[item.id] = titles
            end
            nextResult.items[#nextResult.items + 1] = item
            if item.pickup > 0 then nextResult.pickups[#nextResult.pickups + 1] = item end
        end
    end
    local function ItemLess(a, b)
        if (a.pickup > 0) ~= (b.pickup > 0) then return a.pickup > 0 end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end
    table.sort(nextResult.items, ItemLess)
    table.sort(nextResult.pickups, ItemLess)
    for _, group in pairs(nextResult.byQuest) do
        table.sort(group.items, function(a, b)
            local needsA, needsB = a.count > 0 or a.shared, b.count > 0 or b.shared
            if needsA ~= needsB then return needsA end
            if a.item.name ~= b.item.name then return a.item.name < b.item.name end
            return a.item.id < b.item.id
        end)
    end
    result = nextResult
    if changed then changed(result) end
end

local function Queue(scanBags, scanBank)
    pendingBags, pendingBank = pendingBags or scanBags, pendingBank or scanBank
    if queued then return end
    queued = true
    C_Timer.After(0, function()
        queued = nil
        local scannedBags
        if pendingBags and not BankWindow.IsOpening() then
            scannedBags = ScanBags()
            if addon.GearRoute then addon.GearRoute.BagsChanged(bags, scannedBags) end
            bags = scannedBags
        end
        if pendingBank then
            local snapshot = ScanBank()
            bankLive = snapshot ~= nil
            if snapshot then saved.bank = snapshot end
        end
        pendingBags, pendingBank = nil, nil
        for id, record in pairs(pendingAbandons) do
            local onQuest = C_QuestLog.IsOnQuest(id)
            if Readable(onQuest) and onQuest == false then
                saved.abandoned[id] = record
                if addon.GuildQuestHistory then addon.GuildQuestHistory.Abandoned(id) end
                pendingAbandons[id] = nil
            end
        end
        BuildResult()
        if historyQueued and addon.GuildQuestHistory then
            historyQueued = nil
            addon.GuildQuestHistory.Seed()
            addon.GuildQuestHistory.Observe(ActiveQuests())
        end
        if addon.CharacterStorage then
            addon.CharacterStorage.RecordInventory(scannedBags, BankSnapshot())
        end
    end)
end

function QuestItems.BagMarksChanged()
    if saved then Queue(true, false) end
end

function QuestItems.RefreshInventory()
    if saved then Queue(true, true) end
end

local function ObserveAbandons()
    if not (hooksecurefunc and C_QuestLog and C_QuestLog.SetAbandonQuest and C_QuestLog.AbandonQuest
        and C_QuestLog.IsOnQuest) then return end

    hooksecurefunc(C_QuestLog, "SetAbandonQuest", function()
        -- Opening or cancelling the confirmation dialog doesn't mark anything.
        abandonSelection = nil
        local id = C_QuestLog.GetAbandonQuest and C_QuestLog.GetAbandonQuest()
        if not IsNumber(id, 1) then return end
        local onQuest = C_QuestLog.IsOnQuest(id)
        if not Readable(onQuest) or onQuest ~= true then return end
        bags = ScanBags() or bags
        local all, names = OwnedItems()
        local entry = MatchQuestItems(all, names)[id]
        local title = entry and entry.title or C_QuestLog.GetTitleForQuestID and Plain(C_QuestLog.GetTitleForQuestID(id))
        local record = { title = title or ("Quest " .. id), items = {}, start = saved.starts[id] }
        for itemID, item in pairs(all) do
            if item.quests[id] then record.items[itemID] = true end
        end
        local native = C_QuestLog.GetAbandonQuestItems and C_QuestLog.GetAbandonQuestItems()
        if IsTable(native) then
            for _, itemID in ipairs(native) do
                if IsNumber(itemID, 1) and all[itemID] then record.items[itemID] = true end
            end
        end
        abandonSelection = { id = id, record = record }
    end)

    hooksecurefunc(C_QuestLog, "AbandonQuest", function()
        local selection = abandonSelection
        abandonSelection = nil
        if not selection then return end
        local id, record = selection.id, selection.record
        pendingAbandons[id] = record
        Queue(true, BankWindow.GetFrame() ~= nil)
        -- The server may remove the quest after the hook runs. Let the removal
        -- event finish the capture, but don't keep a blocked request forever.
        C_Timer.After(10, function()
            if pendingAbandons[id] == record then pendingAbandons[id] = nil end
        end)
    end)
end

local function ForgetAbandon(id)
    if not IsNumber(id, 1) then return end
    saved.abandoned[id], pendingAbandons[id] = nil, nil
    if abandonSelection and abandonSelection.id == id then abandonSelection = nil end
end

-- Save only the observed pickup, never a later objective or the abandonment location.
function QuestItems.RememberStart(id, offer)
    if not saved then return end
    saved.starts[id] = offer and { mapID = offer.mapID, x = offer.x, y = offer.y,
        giver = offer.pickupGiver, name = offer.pickupGiverName } or nil
end

function QuestItems.Get()
    return result
end

local function AddBagQuestTitles(tooltip, data)
    if tooltip ~= GameTooltip or tooltip:IsForbidden() or not PublicTable(data) or not Readable(data.id) then return end
    local id = ItemID(data.id) or ItemID(data.hyperlink)
    local titles = result.questTitlesByItem[id]
    if not titles then return end
    local info = tooltip:GetPrimaryTooltipInfo()
    if not PublicTable(info) or not Readable(info.getterName) or info.getterName ~= "GetBagItem"
        or not Readable(info.tooltipData) or info.tooltipData ~= data then return end
    local displayed = {}
    local questTitleType = Enum.TooltipDataLineType and Enum.TooltipDataLineType.QuestTitle
    if questTitleType and PublicTable(data.lines) then
        for _, line in ipairs(data.lines) do
            if PublicTable(line) and Readable(line.type) and line.type == questTitleType then
                local title = Plain(line.leftText)
                if title then displayed[title] = true end
            end
        end
    end
    for _, title in ipairs(titles) do
        if not displayed[title] then
            tooltip:AddLine("Quest · " .. title, 1, 0.82, 0, true)
            displayed[title] = true
        end
    end
end

function QuestItems.Init(storage, onChanged)
    saved, changed = storage, onChanged
    if not IsTable(saved.knownQuests) then saved.knownQuests = {} end
    if not IsTable(saved.abandoned) then saved.abandoned = {} end
    if not IsTable(saved.starts) then saved.starts = {} end
    ObserveAbandons()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Item and GameTooltip and GameTooltip.GetPrimaryTooltipInfo then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, AddBagQuestTitles)
    end
    BankWindow.Listen(function(ready)
        if not ready then bankLive = false end
        Queue(true, ready)
    end)
    -- Register here so events cannot fire before the per-character data is ready.
    local frame = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED",
        "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED", "PLAYERBANKBAGSLOTS_CHANGED",
        "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_DATA_LOAD_RESULT",
        "GET_ITEM_INFO_RECEIVED", "ADDON_LOADED" }) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, arg)
        local history = addon.GuildQuestHistory
        if history and (event == "PLAYER_ENTERING_WORLD" or event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED"
            or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN") then historyQueued = true end
        if event == "PLAYER_ENTERING_WORLD" then RestoreAbandons(history) end
        if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_ENTERING_WORLD" then
            Queue(true, true)
        elseif event == "BANK_TABS_CHANGED" or event == "PLAYERBANKSLOTS_CHANGED"
            or event == "PLAYERBANKBAGSLOTS_CHANGED" then
            Queue(false, true)
        elseif event == "QUEST_ACCEPTED" then
            if history then history.Accepted(arg) end
            if IsNumber(arg, 1) then saved.knownQuests[arg] = true end
            ForgetAbandon(arg)
            Queue(false, false)
        elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
            if IsNumber(arg, 1) then saved.knownQuests[arg], saved.starts[arg] = nil, nil end
            if event == "QUEST_TURNED_IN" then
                if history then history.TurnedIn(arg) end
                ForgetAbandon(arg)
            end
            Queue(false, false)
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            if IsNumber(arg, 1) and waitingNames[arg] then Queue(false, false) end
        elseif event ~= "ADDON_LOADED" or arg == "QuestieDB" or arg == "ForeverDB" then
            Queue(false, false)
        end
    end)
    Queue(true, false)
end
