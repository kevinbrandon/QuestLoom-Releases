local _, addon = ...
local router = addon.Router
local Bank = { WorldMarker = {fallback = "Interface\\Icons\\INV_Misc_Bag_10"} }
addon.BankRoute = Bank
local skipped, previous, visiting

-- Keep the last personal banker seen on each map as a fallback when the
-- optional service directory is absent or still indexing.
local function Observe(db, playerPosition)
    if not UnitGUID or not UnitName or not addon.BankWindow.GetPersonalPanel()
        or IsInInstance and IsInInstance() then return end
    local guid, name = UnitGUID("npc"), UnitName("npc")
    if issecretvalue and (issecretvalue(guid) or issecretvalue(name)) then return end
    local key = guid and addon.QuestieLocations.GiverKey(guid)
    local npcID = key and tonumber(key:match("^1:(%d+)$"))
    if not npcID or not name then return end
    local p = playerPosition()
    if not p or not p.x or not p.y or p.x == 0 and p.y == 0 then return end
    db.bankers = db.bankers or {}
    db.bankers[p.mapID] = {mapID=p.mapID, x=p.x, y=p.y, name=name, npcID=npcID}
    return true
end

function Bank.InventoryChanged(state, db, playerPosition)
    local seen = state.bankLive and not visiting and Observe(db, playerPosition)
    visiting = state.bankLive
    -- QuestItems also refreshes for unrelated bag and item data events.
    if not previous and #state.pickups == 0 then return end
    local changes = {}
    for _, item in ipairs(state.pickups) do
        changes[#changes + 1] = item.id .. ":" .. item.pickup .. ":" .. item.name
    end
    for id in pairs(state.bankQuests) do changes[#changes + 1] = "q" .. id end
    table.sort(changes)
    local signature = table.concat(changes, "/")
    if signature == (previous or "") then return seen and signature ~= "" end
    previous, skipped = signature ~= "" and signature or nil, nil
    return true
end

function Bank.Skip(value)
    skipped = value
end

function Bank.Enabled(db)
    return not skipped and db.options.bankRouting
end

-- Resolve reachable bankers before promoting a delivery that depends on one.
function Bank.Sites(start, db, project, ready)
    local sites = {}
    local function Consider(site)
        if start.inRegion and not start.inRegion(site) then return end
        local info = C_Map.GetMapInfo(site.mapID)
        if not info or info.mapType and info.mapType ~= (Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3) then return end
        local point = project(site.mapID, site.x, site.y)
        if not point or not site.name or (point.mapID ~= start.mapID and not
            (start.worldX and point.worldX and point.continentID == start.continentID)) then return end
        sites[#sites+1] = {point=point, site=site}
    end
    for _, site in pairs(db.bankers or {}) do Consider(site) end
    for _, site in ipairs(addon.QuestieLocations.GetTownService("BANKER", nil, ready) or {}) do Consider(site) end
    return sites
end

function Bank.Insert(route, start, db, project, ready, preferItems, sites)
    if not Bank.Enabled(db) then return end
    local inventory = addon.QuestItems.Get()
    if not inventory.bagsKnown or #inventory.pickups == 0 then return end

    local needs, lines, pickups = {}, {}, {}
    for _, item in ipairs(inventory.pickups) do
        local count = addon.QuestItems.PickupCount(item, db.skipped)
        if count > 0 then
            lines[#lines + 1] = "Withdraw " .. count .. " × " .. item.name
            pickups[#pickups + 1] = {id=item.id, count=count}
            for id, quest in pairs(item.quests) do
                if not db.skipped[id] and (quest.collect > 0 or quest.required > item.bags) then needs[id] = true end
            end
        end
    end
    if #lines == 0 then return end

    -- A bank visit can still serve a delivery with no mapped objective.
    local last = #route + 1
    for i, stop in ipairs(route) do
        if stop.continentID and start.continentID and stop.continentID ~= start.continentID then
            last = i
            break
        end
        for _, id in ipairs(stop.questIDs) do
            if needs[id] then last = i break end
        end
        if last == i then break end
    end
    -- When withdrawing enough to finish an objective, visit the bank
    -- after carried deliveries even if the farming site is late or unmapped.
    local first = router.PersonalStopStart(route, start)
    if last == 1 and route[1] and not (route[1].manualNext or route[1].taxiContinuation) then first = 1 end
    last = math.max(first, last)
    local covered = preferItems and inventory.turnIns
    if covered then
        for id in pairs(needs) do
            if covered[id] == "bank" then
                local afterBags = 1
                while route[afterBags] and route[afterBags].itemSource == "bags" do
                    afterBags = afterBags + 1
                end
                first = math.max(first, math.min(last, afterBags))
                last = first
                break
            end
        end
    end
    local best, slot, choice, banker
    for _, candidate in ipairs(sites or Bank.Sites(start, db, project, ready)) do
        local site, point = candidate.site, candidate.point
        local cost, index = router.PersonalStopCost(route, start, point, first, router.Distance, last)
        if not best or cost < best or (cost == best and site.name < banker.name) then
            best, slot, choice, banker = cost, index, point, site
        end
    end
    if not choice then return end
    local info = C_Map.GetMapInfo(choice.mapID)
    choice.kind, choice.npcID = "bank", banker.npcID
    choice.label, choice.title, choice.mapName = banker.name, banker.name, info and info.name or ("Map " .. choice.mapID)
    choice.detail = table.concat(lines, "\n")
    choice.bankItems = pickups
    choice.questIDs, choice.questNames = {}, {banker.name}
    choice.turnInCount, choice.pickupCount, choice.possiblePickupCount = 0, 0, 0
    if covered then
        -- The scanner will rebuild the hand-in when WoW confirms the
        -- withdrawal. Keep mixed stops, manual targets and partial stacks.
        for i = #route, slot, -1 do
            local stop = route[i]
            if stop.kind == "objective" and #stop.questIDs == 1 and needs[stop.questID]
                and covered[stop.questID] == "bank" and not stop.manualNext and not stop.taxiContinuation then
                table.remove(route, i)
            end
        end
    end
    table.insert(route, slot, choice)
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Available(bag, slot, id, count)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not Readable(info) then return false end
    if not id then
        if info ~= nil then return false end
        local present = C_Container.GetContainerItemID(bag, slot)
        return Readable(present) and (present == nil or present == 0)
    end
    return info and not (_G.issecrettable and _G.issecrettable(info))
        and Readable(info.itemID) and info.itemID == id and Readable(info.stackCount) and info.stackCount == count
        and Readable(info.isLocked) and not info.isLocked
end

-- Prefer topping up an existing stack. Never drop onto another item or
-- assume an empty slot in a profession bag accepts a general quest item.
local function Destination(item, carried, amount)
    local limit = C_Item and C_Item.GetItemInfo and select(8, C_Item.GetItemInfo(item.id))
    local partial
    if Readable(limit) and type(limit) == "number" then
        for _, dest in ipairs(item.bagsSlots) do
            if dest.count < limit and Available(dest.bagID, dest.slot, item.id, dest.count) then
                if limit - dest.count >= amount then return dest, amount end
                if not partial or partial.count > dest.count then partial = dest end
            end
        end
    end
    for _, bag in ipairs(carried) do
        local id = bag.bagID
        if id >= 0 and id <= (NUM_BAG_SLOTS or 4) and id ~= (Enum.BagIndex and Enum.BagIndex.ReagentBag) then
            local _, family = C_Container.GetContainerNumFreeSlots(id)
            if Readable(family) and (family == 0 or id == 0 and family == nil) then
                for slot = 1, bag.size do
                    if not bag.items[slot] and Available(id, slot) then
                        bag.items[slot] = true -- reserve even if the client hasn't updated yet
                        return {bagID=id, slot=slot, count=0}, amount
                    end
                end
            end
        end
    end
    if partial then return partial, limit - partial.count end
end

local function Move(id, source, dest, amount)
    if not addon.BankWindow.GetPersonalPanel() or _G.GetCursorInfo() ~= nil
        or not Available(source.bagID, source.slot, id, source.count) then return end
    local ok
    if amount == source.count then
        ok = pcall(C_Container.PickupContainerItem, source.bagID, source.slot)
    elseif C_Container.SplitContainerItem then
        ok = pcall(C_Container.SplitContainerItem, source.bagID, source.slot, amount)
    end
    local kind, held = _G.GetCursorInfo()
    if not ok or not Readable(kind) or kind ~= "item" or not Readable(held) or held ~= id then
        if Readable(kind) and kind == "item" then _G.ClearCursor() end
        return
    end
    if addon.BankWindow.GetPersonalPanel() and Available(dest.bagID, dest.slot, dest.count > 0 and id, dest.count) then
        ok = pcall(C_Container.PickupContainerItem, dest.bagID, dest.slot)
        if ok and _G.GetCursorInfo() == nil then return true end
    end
    -- A rejected drop must not leave our split stack attached to the cursor.
    _G.ClearCursor()
end

function Bank.Withdraw(stop, ignored)
    if not addon.BankWindow.GetPersonalPanel() then return "Open your personal bank to withdraw quest items." end
    if InCombatLockdown and InCombatLockdown() then return "Wait until combat ends to withdraw quest items." end
    if not (_G.GetCursorInfo and _G.ClearCursor and C_Container and C_Container.PickupContainerItem
        and C_Container.GetContainerItemID and C_Container.GetContainerNumFreeSlots) then
        return "This client cannot move bank items."
    end
    if _G.GetCursorInfo() ~= nil then return "Clear your cursor before withdrawing quest items." end
    local items, carried = addon.QuestItems.LiveBankInventory()
    if not items then return "Wait for your personal bank to finish loading." end
    local blocked
    for _, request in ipairs(stop.bankItems) do
        local item = items[request.id]
        local needed = item and math.min(request.count, addon.QuestItems.PickupCount(item, ignored)) or 0
        local index = 1
        while needed > 0 do
            local source = item.bankSlots[index]
            local dest, amount = Destination(item, carried, math.min(needed, source.count))
            if not dest then
                blocked = "Make room in your bags and click the bank pickup again."
                break
            end
            if not Move(item.id, source, dest, amount) then
                addon.QuestItems.RefreshInventory()
                return "Bank transfer interrupted. Check your bags and click again."
            end
            if dest.count == 0 then item.bagsSlots[#item.bagsSlots + 1] = dest end
            dest.count = dest.count + amount
            needed, source.count = needed - amount, source.count - amount
            if source.count == 0 then index = index + 1 end
        end
    end
    addon.QuestItems.RefreshInventory()
    return blocked
end
