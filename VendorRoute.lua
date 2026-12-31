local _, addon = ...
local Vendor = {}
addon.VendorRoute = Vendor
Vendor.WorldMarker = { fallback = "Interface\\Icons\\INV_Misc_Coin_01" }

local LOOKAHEAD_STOPS = 5
local KILLS_PER_SLOT = 5
local VENDORS_PER_LEG = 6
local VISIT_YARDS = 40
local EVENT_VISIT_LIFETIME = 20 * 60
local LOOKAHEAD_HAND_INS, MIN_HUB_SAVINGS = 7, 20
local EMPTY = {}
local router = addon.Router
local sites, eventSites, options, project, changed
local forecast, skippedAt
local nearbySale, nearbyRecipe

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Coordinates(mapID, x, y)
    return type(mapID) == "number" and mapID > 0 and type(x) == "number" and type(y) == "number"
        and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (x ~= 0 or y ~= 0)
end

local function Mapped(point)
    return point and point.continentID ~= nil and point.worldX ~= nil and point.worldY ~= nil
end

local function SameSpace(a, b)
    return Mapped(a) and Mapped(b) and a.continentID == b.continentID
end

function Vendor.Init(saved, settings, mapPosition, onChanged)
    if type(saved.vendorLocations) ~= "table" then saved.vendorLocations = {} end
    if settings.vendorRouting == nil then settings.vendorRouting = true end
    sites, options, project, changed = saved.vendorLocations, settings, mapPosition, onChanged
    eventSites = {}
    forecast, skippedAt = nil, nil
    nearbySale, nearbyRecipe = nil, nil
end

local function GeneralBags()
    local container = C_Container
    if not (container and container.GetContainerNumFreeSlots and container.GetContainerNumSlots) then return end
    local indices = Enum and Enum.BagIndex or EMPTY
    local free, bags = 0, {}
    for bag = 0, _G.NUM_TOTAL_BAG_FRAMES or NUM_BAG_SLOTS or 4 do
        if bag ~= indices.ReagentBag then
            local size = container.GetContainerNumSlots(bag)
            if not Readable(size) or type(size) ~= "number" then return end
            if size > 0 then
                local slots, family = container.GetContainerNumFreeSlots(bag)
                if not Readable(slots) or not Readable(family) or type(slots) ~= "number"
                    or slots < 0 or slots > size then return end
                if family == 0 or (bag == 0 and family == nil) then
                    free = free + slots
                    if slots < size then bags[bag] = size end
                end
            elseif bag == 0 then
                return
            end
        end
    end
    return free, bags
end

function Vendor.FreeSlots()
    local free = GeneralBags()
    return free
end

local function CanMakeRoom(bags)
    local container = C_Container
    if not container.GetContainerItemInfo then return false end
    local questItems = addon.QuestItems
    local active = questItems and questItems.Get().questTitlesByItem or EMPTY
    local favorites = addon.InventoryFavorites
    for bag, size in pairs(bags) do
        for slot = 1, size do
            local item = container.GetContainerItemInfo(bag, slot)
            if Readable(item) and type(item) == "table" and Readable(item.itemID) and type(item.itemID) == "number"
                and Readable(item.hasNoValue) and item.hasNoValue == false and Readable(item.isLocked)
                and not item.isLocked and not active[item.itemID] and not (favorites and favorites.IsFavorite(bag, slot)) then
                local getter = container.GetContainerItemQuestInfo
                local quest = getter and getter(bag, slot)
                if Readable(quest) and (not quest or (Readable(quest.isQuestItem) and not quest.isQuestItem
                    and Readable(quest.questID) and not (type(quest.questID) == "number" and quest.questID > 0))) then
                    return true
                end
            end
        end
    end
    return false
end

function Vendor.InventoryChanged()
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
    if not (routing and routing.vendorRouting and forecast) then return end
    local free = GeneralBags()
    if forecast.free <= forecast.needed or (free and free <= forecast.needed) then changed() end
end

function Vendor.ObserveMerchant(player)
    if not (player and player.continentID and Coordinates(player.mapID, player.x, player.y)
        and UnitGUID and UnitName) then return end
    local guid, name = UnitGUID("npc"), UnitName("npc")
    if not (Readable(guid) and type(guid) == "string" and Readable(name) and type(name) == "string" and name ~= "") then return end
    local key = addon.QuestieLocations.GiverKey(guid)
    if not key or key:sub(1, 2) ~= "1:" then return end
    local siteKey = key .. "@" .. player.mapID
    if addon.QuestieLocations.IsEventVendor(tonumber(key:sub(3))) then
        -- A holiday or traveling vendor is only confirmed at the spot we visited.
        local visit = { mapID = player.mapID, x = player.x, y = player.y, name = name, giver = key }
        eventSites[siteKey] = visit
        C_Timer.After(EVENT_VISIT_LIFETIME, function()
            if eventSites[siteKey] ~= visit then return end
            eventSites[siteKey] = nil
            Vendor.InventoryChanged()
        end)
        Vendor.InventoryChanged()
    elseif not sites[siteKey] then
        sites[siteKey] = { mapID = player.mapID, x = player.x, y = player.y, name = name, giver = key }
        Vendor.InventoryChanged()
    end
    return key
end

-- Count potential new stacks from the work left, keeping the estimate independent of quest IDs.
local function ExpectedLoot(id, candidate)
    if candidate.fieldStep then return candidate.fieldStep.collect and 1 or 0, 0 end
    local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    local kills, questSlots = 0, 0
    if Readable(objectives) and type(objectives) == "table" then
        for _, objective in ipairs(objectives) do
            local have, needed, kind, finished = router.ObjectiveProgress(objective)
            if finished ~= true and have and needed and needed > have then
                if kind == "monster" or kind == "killcredit" then
                    kills = kills + needed - have
                elseif kind == "item" and have == 0 then
                    questSlots = questSlots + 1
                end
            end
        end
    end
    local sweep = candidate.spawnPlan
    return questSlots, math.max(kills, sweep and sweep.kills or 0) / KILLS_PER_SLOT
end

local function BagDeadline(route, candidates, player, free)
    local expected, deadline, counted = 0, free == 0 and 1 or nil, {}
    local firstPassSlots
    for index = 1, math.min(LOOKAHEAD_STOPS, #route) do
        local stop = route[index]
        if not SameSpace(player, stop) then break end
        local collection, combat = 0, 0
        for _, id in ipairs(stop.questIDs) do
            local candidate = candidates[id]
            if candidate and candidate.kind == "objective" and not counted[id] then
                counted[id] = true
                local slots, fromKills = ExpectedLoot(id, candidate)
                collection, combat = collection + slots, math.max(combat, fromKills)
            end
        end
        if stop.nodeKey then collection = collection + 1 end
        if index == 1 and stop.spawnPlan and stop.spawnPlan.firstPassKills then
            -- Sweeps are separate stops. Reserve whole stacks for one circuit
            -- before considering a sale between visits to the same targets.
            firstPassSlots = math.ceil(collection + stop.spawnPlan.firstPassKills / KILLS_PER_SLOT - .0001)
        end
        expected = expected + collection + combat
        if not deadline and expected + .0001 >= free then deadline = index end
    end
    return deadline, math.floor(expected + .0001), firstPassSlots
end

-- The last kill of a multi-pass sweep can be far from the entry, but the
-- player can sell between passes. Compare reaching both stops in each order.
local function StartSweepFirst(player, stop, vendor)
    if player.mapID ~= stop.mapID or vendor.mapID ~= stop.mapID then return false end
    local travel = router.AccessibleJourney
    local toQuest, toShop = travel(player, stop), travel(player, vendor)
    local fromQuest, fromShop = travel(stop, vendor), travel(vendor, stop)
    return toQuest and toShop and fromQuest and fromShop and fromQuest < toShop
        and toQuest + fromQuest < toShop + fromShop
end

local function FindSites(player, route, last, home)
    local locations = addon.QuestieLocations
    local maps = {}
    local function AddMap(mapID)
        maps[mapID] = true
        local zone = locations.RegionMap(mapID)
        if zone then maps[zone] = true end
    end
    AddMap(player.mapID)
    if home then AddMap(home.mapID) end
    for index = 1, math.min(last, #route) do
        if SameSpace(player, route[index]) then AddMap(route[index].mapID) end
    end
    local result, observed = {}, {}
    local function Add(site, confirmedEvent)
        if type(site) ~= "table" or type(site.name) ~= "string" or site.name == ""
            or not Coordinates(site.mapID, site.x, site.y) or player.inRegion and not player.inRegion(site) then return end
        -- Apply the same rule to database pins and old saved merchant visits.
        local id = site.npcID or (type(site.giver) == "string" and tonumber(site.giver:match("^1:(%d+)$")))
        if not confirmedEvent and locations.IsEventVendor(id) then return end
        local point = project(site.mapID, site.x, site.y)
        if not point or not SameSpace(player, point) then return end
        if site.possible and site.giver and observed[site.giver] and router.Distance(observed[site.giver], point) < 45 then return end
        point.label, point.possibleVendor, point.vendorGiver = site.name, site.possible, site.giver
        result[#result + 1] = point
        if not site.possible and site.giver then observed[site.giver] = point end
    end
    for _, site in pairs(eventSites) do Add(site, true) end
    for _, site in pairs(sites) do Add(site) end
    for _, site in ipairs(locations.GetTownService("VENDOR", maps, changed) or EMPTY) do Add(site) end
    return result
end

local function BestInGap(sitesInReach, from, to, full)
    if not SameSpace(from, to) then return end
    local direct = router.AccessibleJourney(from, to)
    if not direct then return end
    local lineDistance = router.Distance(from, to)
    local shortlist = {}
    for _, site in ipairs(sitesInReach) do
        local approach = router.Distance(from, site)
        local extra = math.max(0, approach + router.Distance(site, to) - lineDistance)
        shortlist[#shortlist + 1] = { at = site, rank = extra + (full and approach * .5 or 0) }
    end
    table.sort(shortlist, function(a, b) return a.rank < b.rank end)
    local best, score, extra
    for index = 1, math.min(#shortlist, VENDORS_PER_LEG) do
        local site = shortlist[index].at
        local seconds, walk = router.VendorDetour(from, site, to, direct)
        if seconds then
            local rank = seconds + (full and walk * .5 or 0)
            if not score or rank < score then best, score, extra = site, rank, seconds end
        end
    end
    return best, score, extra
end

local function HearthVisit(route, candidates, player, home, travel, vendors, regularVendor, at, canInclude)
    local planner = addon.TravelPlanner
    local handIns, moved, count, last = {}, {}, 0, 0
    for index = 1, math.min(#route, LOOKAHEAD_HAND_INS + 1) do
        local stop = route[index]
        if not SameSpace(player, stop) or router.UrgentTurnIn(stop) then break end
        last = index
        if index <= LOOKAHEAD_HAND_INS and (stop.turnInCount or 0) > 0
            and stop.turnInCount == #stop.questIDs and planner.InHub(home, stop) then
            handIns[#handIns + 1], moved[stop], count = stop, true, count + stop.turnInCount
        end
    end
    if count == 0 or at > last + 1 then return end
    local hubVendors = {}
    for _, vendor in ipairs(vendors) do
        if planner.InHub(home, vendor) then hubVendors[#hubVendors + 1] = vendor end
    end
    local vendor = BestInGap(hubVendors, home, handIns[1], true)
    if not vendor then return end

    local before, after = {}, { vendor }
    for _, stop in ipairs(handIns) do after[#after + 1] = stop end
    local candidate = { unpack(after) }
    for index, stop in ipairs(route) do
        if index <= last then before[#before + 1] = stop end
        if not moved[stop] then
            candidate[#candidate + 1] = stop
            if index <= last then after[#after + 1] = stop end
        end
    end
    table.insert(before, at, regularVendor)
    local trip = planner.Plan(player, candidate, travel, home)
    if not (trip and trip.index == 1 and trip.kind == "hearth") then return end
    local followUps = addon.QuestieLocations.HubFollowUpVisits(handIns, project, canInclude, changed)
    if count < 2 and not next(followUps) then return end
    if next(followUps) then
        local ordinary, grouped = {unpack(before)}, {unpack(after)}
        if planner.AddFollowUpVisits(ordinary, followUps) and planner.AddFollowUpVisits(grouped, followUps) then
            before, after = ordinary, grouped
        elseif count < 2 then
            return
        end
    end
    local current = planner.RouteTime(player, planner.AddHubReturn(before, candidates, home), travel, home)
    local bundled = planner.RouteTime(player, planner.AddHubReturn(after, candidates, home), travel, home)
    if current and bundled and current - bundled >= MIN_HUB_SAVINGS then
        return candidate, vendor, count, current - bundled
    end
end

function Vendor.Insert(route, candidates, player, protectFirst, getHome, travel, canInclude)
    forecast = nil
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(options) or options
    if not routing.vendorRouting or not Mapped(player) then return end
    local free, bags = GeneralBags()
    if not free then return end
    local deadline, expected, firstPassSlots = BagDeadline(route, candidates, player, free)
    forecast = { free = free, needed = expected }
    if not deadline or (skippedAt and (free > skippedAt or free == 0 and skippedAt > 0)) then skippedAt = nil end
    if not deadline or skippedAt or not CanMakeRoom(bags) then return end

    local first = protectFirst and route[1] and 2 or 1
    if not route[first] then return end
    local last = math.max(first, deadline)
    local home = getHome and getHome()
    if not SameSpace(player, home) then home = nil end
    local vendors = FindSites(player, route, last, home)
    if #vendors == 0 then return end
    local hearthLeg = home and addon.TravelPlanner.HearthLeg(player, route, travel, home)
    local best, score, at, extra
    for index = last, first, -1 do
        local from = index == hearthLeg and home or index == 1 and player or router.Exit(route[index - 1])
        if SameSpace(player, from) then
            local site, rank, seconds = BestInGap(vendors, from, route[index], free == 0)
            if site and (not score or rank < score - .01) then best, score, at, extra = site, rank, index, seconds end
        end
    end
    if not best then return end

    if at == 1 and (not hearthLeg or hearthLeg > 2) and firstPassSlots and firstPassSlots < free and StartSweepFirst(player, route[1], best) then
        -- The end of a sweep may be far from its starting point.
        local _, _, later = BestInGap({best}, router.Exit(route[1]), route[2], false)
        if later then at, extra = 2, later end
    end

    if hearthLeg == 1 and not protectFirst and canInclude then
        local combined, vendor, count, savings = HearthVisit(route, candidates, player, home, travel, vendors, best, at, canInclude)
        if combined then
            for index, stop in ipairs(combined) do route[index] = stop end
            best, extra = vendor, nil
            best.vendorHandIns, best.vendorHubSavings = count, savings
        end
    end
    local map = C_Map.GetMapInfo(best.mapID)
    best.kind, best.title, best.mapName = "vendor", best.label, map and map.name or "Unknown zone"
    best.vendorFree, best.vendorExtraSeconds = free, extra
    best.questIDs, best.questNames = {}, { best.label }
    best.turnInCount, best.pickupCount, best.possiblePickupCount = 0, 0, 0
    if not best.vendorHandIns then table.insert(route, at, best) end
    return true
end

if addon.Profiler then Vendor.Insert = addon.Profiler.Wrap("Plan vendor stop", Vendor.Insert) end

function Vendor.Skip()
    skippedAt = forecast and forecast.free
end

function Vendor.ResetSkip()
    skippedAt = nil
    nearbySale, nearbyRecipe = nil, nil
end

-- Ranking rebuilds the stop tables. Carry a visit across those rebuilds only
-- for the same merchant at the same site, including a combined sell/buy stop.
local function SameShop(previous, stop)
    return previous and (previous.vendorGiver or previous.label) == (stop.vendorGiver or stop.label)
        and SameSpace(previous, stop) and router.Distance(previous, stop) <= VISIT_YARDS
end

local function Visit(stop, distances)
    if not stop then return end
    local distanceSq = distances[stop]
    if distanceSq and distanceSq <= VISIT_YARDS ^ 2 then return stop end
    if SameShop(nearbySale, stop) or SameShop(nearbyRecipe, stop) then
        if not distanceSq then return stop end
        return nil, true
    end
end

function Vendor.UpdateVisits(sale, recipe, distances)
    local selling, leftSale = Visit(sale, distances)
    local buying, leftRecipe = Visit(recipe, distances)
    nearbySale, nearbyRecipe = selling, buying
    if leftSale then Vendor.Skip() end
    if leftRecipe and recipe.vendorGiver then addon.ProfessionRoutes.Skip(recipe) end
    if leftSale and sale.recipeItems and sale.vendorGiver then addon.ProfessionRoutes.Skip(sale) end
    return leftSale or leftRecipe
end
