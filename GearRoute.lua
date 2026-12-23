local _, addon = ...
local router = addon.Router
local GearRoute = {WorldMarker = {fallback = "Interface\\Icons\\INV_Chest_Chain_05"}}
addon.GearRoute = GearRoute

-- Personal, session-only selections. Store a stable spawn, never a live route
-- stop or a reference back into the drawer's (potentially large) loot model.
local targets = {}
local acquired, pending, lastCarried = {}, {}, nil
local position, playerPosition, changed

function GearRoute.Init(mapPoint, player, refresh)
    position, playerPosition, changed = mapPoint, player, refresh
end

function GearRoute.Selected(id)
    return targets[id] ~= nil
end

function GearRoute.List()
    local list = {}
    for _, target in pairs(targets) do list[#list + 1] = target end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

local function PartyRoute()
    return addon.PartyPlan and (addon.PartyPlan.Current() or addon.PartyPlan.ControlsLocked())
end

local function Destination(pick, start, region, dungeon)
    local source, item = pick.source, pick.item
    local target = {id=item.id, name=item.name}
    if source.kind ~= "drop" then
        if not source.quest.order then return end
        target.questID = source.quest.id
        return target
    end
    local unit = source.unit
    local kind, id = unit and unit.kind or 1, unit and unit.id or source.npcID
    if not id or not start then return end
    local nearest = math.huge
    for _, spawn in ipairs(addon.QuestieLocations.GearSpawns(kind, id, region, dungeon)) do
        local point = position(spawn.mapID, spawn.x, spawn.y)
        if point.mapID == start.mapID or point.continentID and point.continentID == start.continentID then
            local distance = router.Distance(start, point)
            if distance < nearest then nearest, target.point = distance, point end
        end
    end
    if not target.point then return end
    target.key = kind .. ":" .. id .. ":" .. target.point.mapID
    target.label, target.dungeon = unit and unit.name or source.mob, dungeon
    target.rate = source.drop and source.drop.chanceLabel
    return target
end

function GearRoute.Add(picks, region, dungeon, metric)
    if PartyRoute() then return "Gear waypoints need a personal route." end
    local start, added, missing = playerPosition(), 0, 0
    for _, pick in ipairs(picks) do
        if not pick.item.owned and not targets[pick.item.id] and addon.LootAvailability.GearItem(pick.item.id) then
            local target = Destination(pick, start, region, dungeon)
            if target then
                target.metric, target.loc, target.score = metric or "Item level", pick.item.loc, pick.item.score
                targets[target.id], added = target, added + 1
            else
                missing = missing + 1
            end
        end
    end
    if added > 0 then changed(true) end
    return added .. " added" .. (missing > 0 and (" · " .. missing .. " without a mapped source") or "")
end

function GearRoute.Remove(items)
    local removed = false
    for _, item in ipairs(items) do
        if targets[item.id] then targets[item.id], removed = nil, true end
    end
    if not next(targets) then acquired, pending, lastCarried = {}, {}, nil end
    if removed then changed(false) end
end

function GearRoute.Update(turnedIn, ownershipOnly)
    if not next(targets) then return end
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    local done, checks, waiting = {}, {}, {}
    local compare = not ownershipOnly and C_Item and C_Item.GetItemInfo and GetInventoryItemID
    for id, target in pairs(targets) do
        local quantity = count and count(id, true)
        if (turnedIn and target.questID == turnedIn)
            or (not (issecretvalue and issecretvalue(quantity)) and type(quantity) == "number" and quantity > 0) then
            done[#done + 1] = target
        elseif compare and target.score then
            local metric = target.metric
            checks[metric] = checks[metric] or addon.GearPlanner.WaypointCheck(metric, waiting, acquired)
            if checks[metric](target) then done[#done + 1] = target end
        end
    end
    GearRoute.Remove(done)
    if compare and next(targets) then
        local previous = pending
        pending = waiting
        for id in pairs(waiting) do
            if not previous[id] and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
        end
    end
end

function GearRoute.ItemLoaded(id, success)
    if not (issecretvalue and (issecretvalue(id) or issecretvalue(success))) and pending[id] and success then
        GearRoute.Update()
    end
end

-- Use the existing bag scan. Compare only newly acquired gear, never bank
-- items, items already carried when planning, or simple bag rearrangements.
local function Carried(bags)
    local items = {}
    for _, bag in ipairs(bags) do
        for _, item in pairs(bag.items) do items[item.link or item.id] = item.id end
    end
    return items
end

function GearRoute.BagsChanged(before, after)
    if not next(targets) then return end
    -- A partial scan has no trustworthy empty slots. Keep the last complete
    -- inventory for the next successful scan and for delayed item events.
    if not after then
        if before then lastCarried = Carried(before) end
        return
    end
    local old = lastCarried or (before and Carried(before))
    lastCarried = nil
    if not old then return end
    local current, added = Carried(after), false
    for ref in pairs(acquired) do if not current[ref] then acquired[ref] = nil end end
    for ref, id in pairs(current) do
        if not old[ref] then
            local loc
            if C_Item and C_Item.GetItemInfoInstant then loc = select(4, C_Item.GetItemInfoInstant(id)) end
            if not (issecretvalue and issecretvalue(loc)) and loc ~= "" then
                acquired[ref], added = id, true
            end
        end
    end
    if added then GearRoute.Update() end
end

local function InsertDrop(route, start, stop, first)
    local index, best = #route + 1, math.huge
    for i = first, #route + 1 do
        local from = i == 1 and start or router.Exit(route[i-1])
        local to = route[i]
        local cost = router.JourneyDistance(from, stop)
        if to then cost = cost + router.JourneyDistance(stop, to) - router.JourneyDistance(from, to) end
        if cost < best then index, best = i, cost end
    end
    table.insert(route, index, stop)
end

function GearRoute.Insert(route, start, dungeon, focus)
    if not next(targets) or not start or PartyRoute() then return end
    local lead = route[1]
    local protectFirst = lead and (lead.manualNext or lead.taxiContinuation or lead.chainTravelSaved
        or lead.vendorHandIns or lead.vendorFree == 0 or router.UrgentTurnIn(lead)
        or ((lead.turnInCount or 0) > 0 and router.FindNearbyTurnIn(route, start) == lead))
    local byQuest, drops, groups = {}, {}, {}
    for _, target in ipairs(GearRoute.List()) do
        if target.questID then
            local items = byQuest[target.questID] or {}
            items[#items + 1] = target
            byQuest[target.questID] = items
        elseif target.dungeon == dungeon and (not focus or focus == dungeon) then
            local stop = groups[target.key]
            if not stop then
                local p = target.point
                stop = position(p.mapID, p.x, p.y)
                local info = C_Map.GetMapInfo(p.mapID)
                stop.kind, stop.label, stop.title = "gear", target.label, target.label
                stop.mapName = info and info.name or "Unknown zone"
                stop.questIDs, stop.questNames, stop.gearItems = {}, {target.label}, {}
                stop.turnInCount, stop.pickupCount, stop.possiblePickupCount = 0, 0, 0
                groups[target.key], drops[#drops + 1] = stop, stop
            end
            stop.gearItems[#stop.gearItems + 1] = target
        end
    end
    -- Keep the original quest step, including pickups and turn-ins. Promote
    -- selected quests in their existing relative order behind protected work.
    local first = protectFirst and 2 or 1
    for i, stop in ipairs(route) do
        local function Attach(id)
            if not byQuest[id] then return end
            for _, item in ipairs(byQuest[id]) do
                stop.gearItems = stop.gearItems or {}
                stop.gearItems[#stop.gearItems + 1] = item
            end
            byQuest[id] = nil
        end
        for _, id in ipairs(stop.questIDs) do Attach(id) end
        for _, pickup in ipairs(stop.pickups or {}) do Attach(pickup.questID) end
        if stop.gearItems and i >= first then
            table.remove(route, i)
            table.insert(route, first, stop)
            first = first + 1
        end
    end
    for _, stop in ipairs(drops) do InsertDrop(route, start, stop, protectFirst and 2 or 1) end
end
