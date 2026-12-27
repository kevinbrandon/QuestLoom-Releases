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

function Bank.Insert(route, start, db, project, ready)
    if skipped or not db.options.bankRouting then return end
    local inventory = addon.QuestItems.Get()
    if not inventory.bagsKnown or #inventory.pickups == 0 then return end

    local needs, lines = {}, {}
    for _, item in ipairs(inventory.pickups) do
        local count = addon.QuestItems.PickupCount(item, db.skipped)
        if count > 0 then
            lines[#lines + 1] = "Withdraw " .. count .. " × " .. item.name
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
    local first = router.PersonalStopStart(route, start)
    if last == 1 and route[1] and not (route[1].manualNext or route[1].taxiContinuation) then first = 1 end
    last = math.max(first, last)
    local best, slot, choice, banker
    local function Consider(site)
        local info = C_Map.GetMapInfo(site.mapID)
        if not info or info.mapType and info.mapType ~= (Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3) then return end
        local point = project(site.mapID, site.x, site.y)
        if not point or not site.name or (point.mapID ~= start.mapID and not
            (start.worldX and point.worldX and point.continentID == start.continentID)) then return end
        local cost, index = router.PersonalStopCost(route, start, point, first, router.Distance, last)
        if not best or cost < best or (cost == best and site.name < banker.name) then
            best, slot, choice, banker = cost, index, point, site
        end
    end
    for _, site in pairs(db.bankers or {}) do Consider(site) end
    for _, site in ipairs(addon.QuestieLocations.GetTownService("BANKER", nil, ready) or {}) do Consider(site) end
    if not choice then return end
    local info = C_Map.GetMapInfo(choice.mapID)
    choice.kind, choice.npcID = "bank", banker.npcID
    choice.label, choice.title, choice.mapName = banker.name, banker.name, info and info.name or ("Map " .. choice.mapID)
    choice.detail = table.concat(lines, "\n")
    choice.questIDs, choice.questNames = {}, {banker.name}
    choice.turnInCount, choice.pickupCount, choice.possiblePickupCount = 0, 0, 0
    table.insert(route, slot, choice)
end
