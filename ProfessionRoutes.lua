local _, addon = ...
local Recipes = { WorldMarker = { fallback = "Interface\\Icons\\INV_Scroll_03" } }
addon.ProfessionRoutes = Recipes

local router = addon.Router
local storage, knowledge = addon.CharacterStorage, addon.ProfessionKnowledge
local EMPTY = {}
local LOOKAHEAD = 5
local STOCK_AGE, SITE_RADIUS = 300, 55
local NEARBY_RECIPE_SECONDS, DEPARTURE_YARDS = 30, 200
local settings, merchants, project, playerPosition, rerank
local skipped, itemBindings, waiting
local requiredRanks, retryRankAt = {}, {}
local alertSites, mapSites = EMPTY, EMPTY
local paused, viewed, previousView = {}, {}, {}
local ALERT_DISTANCES = { 50, 100, 150, 250, 500, 1000, 1500, 2000, 3000, 5000 }
local merchantOpen, merchantScan, pendingMerchantItems

local function Now()
    return GetServerTime and GetServerTime() or time()
end

local function Valid(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

function Recipes.ItemIcon(site)
    local item = site.recipeItems[1]
    if item.id and C_Item and C_Item.GetItemInfoInstant then
        local icon = select(5, C_Item.GetItemInfoInstant(item.id))
        if Valid(icon, "number") and icon > 0 then return icon end
    end
    return Recipes.WorldMarker.fallback
end

local function SameSpace(a, b)
    return b and a.continentID and a.continentID == b.continentID and a.worldX and a.worldY and b.worldX and b.worldY
end

local function CurrentMoney()
    local money = GetMoney and GetMoney()
    if Valid(money, "number") then return money end
end

local function CurrentStanding(faction)
    local reputation = _G.C_Reputation
    local data = reputation and reputation.GetFactionDataByID and reputation.GetFactionDataByID(faction)
    if Valid(data, "table") and Valid(data.reaction, "number") then return data.reaction end
    local reaction = _G.GetFactionInfoByID and select(3, _G.GetFactionInfoByID(faction))
    if Valid(reaction, "number") then return reaction end
end

local function SelectedProfessions()
    local routing = addon.PartyPlan and addon.PartyPlan.RouteOptions(settings) or settings
    return routing and routing.recipeProfessions or EMPTY
end

function Recipes.Enabled()
    for _, enabled in pairs(SelectedProfessions()) do
        if enabled then return true end
    end
    return false
end

-- Only nil is undecided. Keep an explicit opt-out across scans and reloads.
-- Write local preferences even when a party leader supplies the active route.
function Recipes.EnableLearnedProfessions(player)
    local skills = player and player.professions
    if not skills then return end
    local changed = false
    for _, id in pairs(knowledge.RecipeSkills) do
        local skill = skills[id]
        if settings.recipeProfessions[id] == nil and skill and (skill.rank or 0) > 0 then
            settings.recipeProfessions[id] = true
            changed = true
        end
    end
    return changed
end

local function Owned(record)
    local items = {}
    local function Add(snapshot)
        for _, container in ipairs(snapshot and snapshot.containers or EMPTY) do
            for _, item in pairs(container.items) do
                local stack = items[item.id] or { copies = 0, free = 0, bound = 0 }
                stack.copies = stack.copies + item.count
                if item.bound == false then stack.free = stack.free + item.count end
                if item.bound == true then stack.bound = stack.bound + item.count end
                items[item.id] = stack
            end
        end
    end
    Add(record.bags)
    Add(record.bank)
    return items
end

local function SelectedTargets()
    local targets = {}
    local professions = SelectedProfessions()
    for _, entry in ipairs(storage.Characters()) do
        local selected = settings.recipeCharacters[entry.key]
        if storage.SameRealm(entry.key, entry.record.realm) and ((entry.current and selected ~= false) or selected == true) then
            local target = { key = entry.key, name = storage.CharacterName(entry.record), current = entry.current, skills = {} }
            for id, skill in pairs(entry.record.professions or EMPTY) do
                if professions[id] then
                    local names, spells = {}, {}
                    for spell, recipe in pairs(skill.recipes or EMPTY) do
                        if recipe.learned then
                            names[knowledge.RecipeName(recipe.name)], spells[spell] = true, true
                        end
                    end
                    target.skills[id] = { names = names, spells = spells, scanned = skill.scannedAt ~= nil,
                        cap = skill.cap, rank = skill.rank }
                end
            end
            if next(target.skills) then
                target.owned = Owned(entry.record)
                targets[#targets + 1] = target
            end
        end
    end
    return targets
end

local function RequestItem(id)
    if not waiting[id] and C_Item and C_Item.RequestLoadItemDataByID then
        waiting[id] = true
        C_Item.RequestLoadItemDataByID(id)
    end
end

-- The item catalog need not include bind data. Wait for the game to verify
-- the item before suggesting it for someone other than the buyer.
local function CanTransfer(id)
    if itemBindings[id] ~= nil then return itemBindings[id] end
    local getter = C_Item and C_Item.GetItemInfo or _G.GetItemInfo
    local bind = getter and select(14, getter(id))
    if Valid(bind, "number") then
        itemBindings[id] = bind == 0 or bind == 2 or bind == 3
        return itemBindings[id]
    end
    RequestItem(id)
end

-- A catalog entry identifies the profession but usually lacks the required rank.
-- Cache confirmed requirements for this session and retry incomplete tooltips.
local function RequiredRank(item, now)
    local id = item.id
    if not requiredRanks[id] and now >= (retryRankAt[id] or 0) then
        requiredRanks[id] = knowledge.RecipeRequirement(id, item.skill)
        if not requiredRanks[id] then
            retryRankAt[id] = now + 30
            RequestItem(id)
        end
    end
    return requiredRanks[id]
end

local function WithinRange(item, skill, now)
    local range = settings.recipeSkillRange
    if not range then return true end
    if not Valid(skill.rank, "number") or skill.rank <= 0 then return false end
    local rank = RequiredRank(item, now)
    return rank and rank <= skill.rank + range
end

local function MissingCopies(item, targets, carried, now)
    local localized = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item.id)
    local name = Valid(localized, "string") and localized ~= "" and localized or item.name
    local short = knowledge.ShortRecipeName(name)
    local full = knowledge.RecipeName(name)
    local trainingCap = knowledge.TrainingCaps[item.id]
    local pending, coveredRank = {}, 0
    local stock = carried[item.id]
    local spare = stock and stock.free or 0
    for _, target in ipairs(targets) do
        local skill = target.skills[item.skill]
        if skill then
            local known = skill.names[short] or skill.names[full] or (item.spell and skill.spells[item.spell])
            local canPlan = trainingCap and skill.cap and skill.cap < trainingCap or not trainingCap and skill.scanned
            if canPlan and not known then
                local mailed = addon.CharacterMail and addon.CharacterMail.HasItem(target.key, item.id, now)
                local owned = target.owned[item.id]
                if mailed or owned then
                    coveredRank = math.max(coveredRank, skill.rank or 0)
                    if target.current and not mailed and owned.bound == 0 then spare = math.max(0, spare - 1) end
                elseif WithinRange(item, skill, now) and (target.current or CanTransfer(item.id)) then
                    pending[#pending + 1] = target
                end
            end
        end
    end

    -- Assign transferable copies to higher-skill alts first. The buyer's
    -- own copy was reserved above, even if the buyer is still training.
    if spare > 0 and spare < #pending then
        table.sort(pending, function(a, b)
            return (a.skills[item.skill].rank or 0) > (b.skills[item.skill].rank or 0)
        end)
    end
    local offeredTo, keys, personal, missingRank = {}, {}, false, 0
    for _, target in ipairs(pending) do
        local rank = target.skills[item.skill].rank or 0
        if not target.current and spare > 0 then
            spare = spare - 1
            coveredRank = math.max(coveredRank, rank)
        else
            missingRank = math.max(missingRank, rank > 0 and rank or math.huge)
            personal = personal or target.current
            offeredTo[#offeredTo + 1], keys[#keys + 1] = target.name, target.key
        end
    end
    -- Only look up a requirement if a covered learner could be ready
    -- while all remaining learners are trainees. Respect explicit ranges.
    if not settings.recipeSkillRange and not trainingCap and missingRank > 0 and coveredRank > missingRank then
        local required = RequiredRank(item, now)
        if required and coveredRank >= required and missingRank < required then
            return {recipients=EMPTY, keys=EMPTY, personal=false}
        end
    end
    return {recipients=offeredTo, keys=keys, personal=personal}
end

-- Shopping can include future skill gains. Count only selected characters
-- still needing a copy who meet the learning requirements today.
function Recipes.ReadyCount(offer, recipe)
    if not recipe or recipe.restricted or not Valid(recipe.required, "number") then return 0 end
    local account = storage.Account()
    local current = storage.Current()
    local count = 0
    for _, key in ipairs(offer.recipientKeys or EMPTY) do
        local record = account.characters[key]
        local skill = record and record.professions and record.professions[recipe.skill]
        if skill and skill.scannedAt and (skill.rank or 0) >= recipe.rank then
            local xp = record.progressHistory and record.progressHistory.xp
            local level = xp and xp[#xp] and xp[#xp].level
            if record == current and UnitLevel then level = UnitLevel("player") end
            if recipe.required <= 1 or (Valid(level, "number") and level >= recipe.required) then
                count = count + 1
            end
        end
    end
    return count
end

local function NeedsAt(site, targets, carried, gold, now, missing, buyer, observedIDs)
    local offers = {}
    local professions = SelectedProfessions()
    local standings, locations = {}, addon.QuestieLocations
    for _, recipe in ipairs(site.recipes) do
        local seenAt = recipe.seenAt or site.at
        local supplyIsRecent = seenAt and now - seenAt <= STOCK_AGE
        local faction, minimum = locations.RecipeVendorStanding(site.giver, recipe.id)
        if faction and standings[faction] == nil then standings[faction] = CurrentStanding(faction) or false end
        local reaction = faction and standings[faction]
        local purchaseAllowed = not minimum or (reaction and reaction >= minimum)
            or (not reaction and supplyIsRecent and recipe.purchasable == true)
        local standingChanged = reaction and site.standing and reaction ~= site.standing
        local extraCostCovered = not recipe.extended or (supplyIsRecent and site.buyer == buyer and recipe.costCovered)
        if professions[recipe.skill] and not (observedIDs and observedIDs[recipe.id])
            and purchaseAllowed and extraCostCovered
            and (not recipe.price or not gold or recipe.price <= gold)
            and (not supplyIsRecent or (recipe.stock ~= 0 and (recipe.purchasable ~= false or standingChanged))) then
            local needs = missing[recipe.id]
            if not needs then
                needs = MissingCopies(recipe, targets, carried, now)
                missing[recipe.id] = needs
            end
            if #needs.recipients > 0 then
                offers[#offers + 1] = { id = recipe.id, name = recipe.name, recipients = needs.recipients,
                    recipientKeys = needs.keys, price = recipe.price, extended = recipe.extended,
                    stock = supplyIsRecent and recipe.stock or nil, quantity = recipe.quantity }
            end
        end
    end
    return offers
end

local function SameMerchant(a, b)
    local same = a.vendorGiver and b.vendorGiver and a.vendorGiver == b.vendorGiver
        or (not a.vendorGiver or not b.vendorGiver) and a.label == b.label
    return same and router.Distance(a, b) <= SITE_RADIUS
end

local function CandidateSites(player, route, targets, carried)
    local locations = addon.QuestieLocations
    local maps, points, observed, missing = {}, {}, {}, {}
    local function AddMap(point)
        if not point.mapID then return end
        maps[point.mapID] = true
        local region = locations.RegionMap(point.mapID)
        if region then maps[region] = true end
    end
    AddMap(player)
    for i = 1, math.min(#route, LOOKAHEAD) do
        if SameSpace(player, route[i]) then AddMap(route[i]) end
    end
    local current, buyer = storage.Current()
    local now, gold = Now(), CurrentMoney()
    local function Add(site)
        if locations.ExcludedRecipeVendor(site.giver) then return end
        local point = project(site.mapID, site.x, site.y)
        if not point or not SameSpace(player, point) or player.inRegion and not player.inRegion(point) then return end
        point.label, point.vendorGiver = site.name, site.giver
        for _, visit in ipairs(observed[site.giver] or EMPTY) do
            if SameMerchant(point, visit) then
                if not site.at and visit.observedIDs then
                    for _, offer in ipairs(NeedsAt(site, targets, carried, gold, now, missing, buyer, visit.observedIDs)) do
                        visit.recipeItems[#visit.recipeItems + 1] = offer
                    end
                end
                return
            end
        end
        if site.at then
            observed[site.giver] = observed[site.giver] or {}
            table.insert(observed[site.giver], point)
            if site.complete == false then
                point.observedIDs = {}
                for _, recipe in ipairs(site.recipes) do point.observedIDs[recipe.id] = true end
            end
        end
        point.recipeItems = NeedsAt(site, targets, carried, gold, now, missing, buyer)
        point.recipeSeenAt = site.at
        points[#points + 1] = point
    end
    local sightings = {}
    for _, site in pairs(merchants) do
        if maps[site.mapID] and storage.SameRealm(site.buyer, site.realm) and site.faction == current.faction then
            sightings[#sightings + 1] = site
        end
    end
    table.sort(sightings, function(a, b) return a.at > b.at end)
    for _, site in ipairs(sightings) do Add(site) end
    for _, site in ipairs(locations.GetRecipeVendors(maps, rerank) or EMPTY) do Add(site) end
    local available, pins = {}, {}
    for _, point in ipairs(points) do
        if #point.recipeItems > 0 then
            -- Multiple stock entries or recipients still represent one recipe.
            local seen = {}
            for i = #point.recipeItems, 1, -1 do
                local id = point.recipeItems[i].id
                if seen[id] then table.remove(point.recipeItems, i) else seen[id] = true end
            end
            table.sort(point.recipeItems, function(a, b) return a.name < b.name end)
            available[#available + 1] = point
            -- Keep alt shopping on the itinerary. A standalone pin counts
            -- only recipes the logged-in character still needs.
            local personal = {}
            for _, item in ipairs(point.recipeItems) do
                if missing[item.id].personal then personal[#personal + 1] = item end
            end
            if #personal == #point.recipeItems then
                pins[#pins + 1] = point
            elseif #personal > 0 then
                local pin = {}
                for key, value in pairs(point) do pin[key] = value end
                pin.recipeItems = personal
                pins[#pins + 1] = pin
            end
        end
    end
    return available, pins
end

if addon.Profiler then CandidateSites = addon.Profiler.Wrap("Collect recipe vendors", CandidateSites) end

-- A pin represents a shopping opportunity, independent of the chosen detour.
-- During a route, reuse the complete vendor scan from Insert. When paused,
-- cache the local zone until inventory, vendor data or preferences change.
function Recipes.MinimapSites(player, active, worldMap)
    if not settings or not player or not player.mapID then return end
    if active then return mapSites end
    if not Recipes.Enabled() or (IsInInstance and IsInInstance()) then return end
    local gold = CurrentMoney()
    -- Keep the two independently browsable maps from repeating vendor scans.
    if worldMap and viewed.map ~= player.mapID then viewed, previousView = previousView, viewed end
    local cache = worldMap and viewed or paused
    if cache.map ~= player.mapID or cache.gold ~= gold then
        local current = storage.Current()
        if not current then return end
        cache.map, cache.gold = player.mapID, gold
        local _, pins = CandidateSites(player, EMPTY, SelectedTargets(), Owned(current))
        cache.sites = pins
    end
    return cache.sites
end

local function BestGap(sites, from, to, approachLimit)
    if not SameSpace(from, to) then return end
    local direct = router.AccessibleJourney(from, to)
    if not direct then return end
    local distance = router.Distance
    local baseline = distance(from, to)
    local shortlist = {}
    for _, point in ipairs(sites) do
        local approach = distance(from, point)
        if approach < 1800 then
            local delta = approach + distance(point, to) - baseline
            shortlist[#shortlist + 1] = { point = point, rank = delta + approach * .12 }
        end
    end
    table.sort(shortlist, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        local first, second = a.point, b.point
        if first.vendorGiver ~= second.vendorGiver then return first.vendorGiver < second.vendorGiver end
        if first.mapID ~= second.mapID then return first.mapID < second.mapID end
        if first.x ~= second.x then return first.x < second.x end
        return first.y < second.y
    end)
    local best, score, added
    for index = 1, math.min(8, #shortlist) do
        local point = shortlist[index].point
        local extra, approach = router.VendorDetour(from, point, to, direct)
        if extra and (not approachLimit or approach <= approachLimit) then
            local rank = extra + approach * .12 - math.min(8, #point.recipeItems * 2) - (point.recipeSeenAt and 3 or 0)
            if not score or rank < score then
                best, score, added = point, rank, extra
            end
        end
    end
    return best, score, added
end

local function CanBuyBeforeLeaving(player, first)
    return first and not (first.manualNext or first.taxiContinuation or first.vendorFree == 0)
        and router.Distance(player, first) > DEPARTURE_YARDS
end

local function InsertStop(route, index, point, seconds)
    local map = C_Map.GetMapInfo(point.mapID)
    point.kind, point.title, point.mapName = "recipe", point.label, map and map.name or "Unknown zone"
    point.recipeExtraSeconds = seconds
    point.questIDs, point.questNames = {}, { point.label }
    point.turnInCount, point.pickupCount, point.possiblePickupCount = 0, 0, 0
    table.insert(route, index, point)
end

-- Recheck distance on display ticks without rescanning inventory or tooltips.
function Recipes.Nearby(player)
    if not player or not settings then return 0 end
    local seen, count, nearest, yards = {}, 0
    for _, site in ipairs(alertSites) do
        if SameSpace(player, site) then
            local distance = router.Distance(player, site)
            if distance <= settings.recipeAlertDistance then
                if not yards or distance < yards then nearest, yards = site.label, distance end
                for _, offer in ipairs(site.recipeItems) do
                    if not seen[offer.id] then
                        seen[offer.id] = true
                        count = count + 1
                    end
                end
            end
        end
    end
    return count, nearest, yards and math.floor(yards + .5)
end

function Recipes.ToggleWaypoints()
    if addon.PartyPlan and addon.PartyPlan.ControlsLocked() then return end
    settings.recipeWaypoints = settings.recipeWaypoints == false
    rerank()
end

function Recipes.Insert(route, player, protectFirst, getHome, travel)
    paused.map, viewed.map, previousView.map = nil, nil, nil
    alertSites, mapSites = EMPTY, EMPTY
    if not (Recipes.Enabled() and player and player.continentID) then return end
    local current = storage.Current()
    if not current then return end
    local targets = SelectedTargets()
    if #targets == 0 then return end
    local free = addon.VendorRoute.FreeSlots()
    local first = protectFirst and route[1] and 2 or 1
    local cleanup
    for i = 1, #route do
        if route[i].kind == "vendor" then
            route[i].recipeItems, route[i].recipeSeenAt = nil, nil
            cleanup = i
            break
        end
    end
    alertSites, mapSites = CandidateSites(player, route, targets, Owned(current))
    local sites = alertSites
    if #sites == 0 or settings.recipeWaypoints == false or (free == 0 and not cleanup) then return end
    if next(skipped) then
        sites = {}
        for _, site in ipairs(alertSites) do
            if not skipped[site.vendorGiver] then sites[#sites + 1] = site end
        end
    end
    if #route == 0 or #sites == 0 then return end
    local home = getHome and getHome()
    local hearthLeg = SameSpace(player, home) and addon.TravelPlanner.HearthLeg(player, route, travel, home)
    local buyBeforeLeaving = hearthLeg ~= 1 and CanBuyBeforeLeaving(player, route[1])
    if cleanup then
        for _, site in ipairs(sites) do
            if SameMerchant(route[cleanup], site) then
                local stop = route[cleanup]
                stop.recipeItems, stop.recipeSeenAt = site.recipeItems, site.recipeSeenAt
                if buyBeforeLeaving and cleanup > 1 then
                    local nearby, _, extra = BestGap({stop}, player, route[1], NEARBY_RECIPE_SECONDS)
                    if not nearby then return end
                    stop.vendorExtraSeconds = extra
                    table.remove(route, cleanup)
                    table.insert(route, 1, stop)
                end
                return
            end
        end
        if free == 0 or cleanup == 1 then first = math.max(first, cleanup + 1) end
    end
    -- A nearby seller still has to fit the first leg before departure.
    if buyBeforeLeaving and free ~= 0 then
        local nearby, _, extra = BestGap(sites, player, route[1], NEARBY_RECIPE_SECONDS)
        if nearby then InsertStop(route, 1, nearby, extra) return end
    end
    local best, score, at, added
    local last = math.min(#route, LOOKAHEAD)
    for index = first, last do
        local from = index == hearthLeg and home or index == 1 and player or router.Exit(route[index - 1])
        if not SameSpace(player, from) then break end
        local point, rank, extra = BestGap(sites, from, route[index])
        if point then
            rank = rank + (index - 1) * 12
            if not score or rank < score then best, score, at, added = point, rank, index, extra end
        end
    end
    if not best then return end
    InsertStop(route, at, best, added)
end

if addon.Profiler then Recipes.Insert = addon.Profiler.Wrap("Rank recipe vendors", Recipes.Insert) end

local function ObserveMerchant()
    local point = playerPosition()
    local current, buyer = storage.Current()
    local guid, name = UnitGUID("npc"), UnitName("npc")
    if not (point and point.continentID and current and Valid(guid, "string") and Valid(name, "string") and name ~= "") then return end
    local giver = addon.QuestieLocations.GiverKey(guid)
    if not giver or giver:sub(1, 2) ~= "1:" or addon.QuestieLocations.ExcludedRecipeVendor(giver) then return end
    local count = _G.GetMerchantNumItems and _G.GetMerchantNumItems()
    local api, item = _G.C_MerchantFrame, C_Item
    if not (Valid(count, "number") and count > 0 and api and api.GetItemInfo and item and item.GetItemInfoInstant) then return end
    local offers, observedIDs, complete, now = {}, {}, true, Now()
    pendingMerchantItems = {}
    local function Incomplete(id)
        complete = false
        if id then pendingMerchantItems[id] = true end
    end
    for index = 1, count do
        local id = _G.GetMerchantItemID and _G.GetMerchantItemID(index)
        if not Valid(id, "number") or id <= 0 then
            local link = _G.GetMerchantItemLink and _G.GetMerchantItemLink(index)
            id = Valid(link, "string") and tonumber(link:match("item:(%d+)")) or nil
        end
        local info = api.GetItemInfo(index)
        if not Valid(info, "table") then
            Incomplete(id)
        elseif id then
            local _, _, _, _, _, class, subclass = item.GetItemInfoInstant(id)
            local skill = Valid(class, "number") and class == 9 and Valid(subclass, "number") and knowledge.RecipeSkills[subclass]
            if skill and Valid(info.name, "string") then
                local extended = Valid(info.hasExtendedCost, "boolean") and info.hasExtendedCost
                local canAfford = extended and _G.CanAffordMerchantItem and _G.CanAffordMerchantItem(index)
                observedIDs[id] = true
                offers[#offers + 1] = { id = id, name = info.name, skill = skill,
                    seenAt = now,
                    price = Valid(info.price, "number") and info.price or nil,
                    stock = Valid(info.numAvailable, "number") and info.numAvailable or nil,
                    quantity = Valid(info.stackCount, "number") and info.stackCount or nil,
                    extended = extended or nil, costCovered = Valid(canAfford, "boolean") and canAfford or nil,
                    purchasable = Valid(info.isPurchasable, "boolean") and info.isPurchasable == true }
            elseif not Valid(class, "number") or (class == 9 and not Valid(subclass, "number")) or skill then
                Incomplete(id)
            end
        elseif not (Valid(info.currencyID, "number") and info.currencyID > 0)
            and not (Valid(info.spellID, "number") and info.spellID > 0) then
            Incomplete()
        end
    end
    local key = giver .. "@" .. point.mapID .. "/" .. current.realm .. "/" .. (current.faction or "")
    local previous = merchants[key]
    if #offers == 0 and (not complete or not previous) then return end
    if not complete and previous then
        for _, recipe in ipairs(previous.recipes) do
            if not observedIDs[recipe.id] then
                recipe.seenAt = recipe.seenAt or previous.at
                offers[#offers + 1] = recipe
            end
        end
    end
    local faction
    for _, recipe in ipairs(offers) do
        faction = addon.QuestieLocations.RecipeVendorStanding(giver, recipe.id)
        if faction then break end
    end
    merchants[key] = { name = name, giver = giver, recipes = offers, at = now, buyer = buyer, complete = complete,
        standing = faction and CurrentStanding(faction),
        realm = current.realm, faction = current.faction, mapID = point.mapID, x = point.x, y = point.y }
    if Recipes.Enabled() then rerank() end
end

function Recipes.Skip(stop)
    skipped[stop.vendorGiver] = true
end

function Recipes.KnownOffers(name)
    local found = {}
    if not Valid(name, "string") or name == "" then return found end
    local player = storage.Current()
    if not player then return found end
    local query = knowledge.ShortRecipeName(name)
    for _, vendor in pairs(merchants or EMPTY) do
        if vendor.realm == player.realm and (not vendor.faction or vendor.faction == player.faction)
            and not addon.QuestieLocations.ExcludedRecipeVendor(vendor.giver) then
            for _, item in ipairs(vendor.recipes or EMPTY) do
                if knowledge.ShortRecipeName(item.name) == query then
                    found[#found + 1] = { name = vendor.name, item = item.id, at = item.seenAt or vendor.at, price = item.price,
                        mapID = vendor.mapID, x = vendor.x, y = vendor.y }
                end
            end
        end
    end
    table.sort(found, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return found
end

function Recipes.ResetSkip()
    skipped = {}
end

function Recipes.SetRange(range)
    if addon.PartyPlan and addon.PartyPlan.ControlsLocked() then return end
    if settings.recipeSkillRange == range then return end
    settings.recipeSkillRange = range
    rerank()
    if addon.SettingsPanel then addon.SettingsPanel.RefreshTab("Professions") end
end

local function RangeLabel(range)
    if not range then return "Always notify" end
    if range == 0 then return "Learnable now" end
    return "Within " .. range .. (range == 1 and " skill point" or " skill points")
end

local function RangeEditor(parent)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetSize(450, 62)
    local field = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    field:SetPoint("TOPLEFT", 6, -3)
    field:SetSize(48, 22)
    field:SetAutoFocus(false)
    field:SetNumeric(true)
    field:SetMaxLetters(3)
    local function ShowRange()
        field:SetText(tostring(settings.recipeSkillRange or ""))
        field:ClearFocus()
    end
    local function Apply()
        local range = tonumber(field:GetText())
        if range then Recipes.SetRange(range) end
        ShowRange()
    end
    local function Action(label, x, width, click)
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetPoint("TOPLEFT", x, -2)
        button:SetSize(width, 24)
        button:SetText(label)
        button:SetScript("OnClick", click)
        return button
    end
    local apply = Action("Set skill range", 62, 140, Apply)
    local always = Action("Always notify", 208, 140, function() Recipes.SetRange(nil) ShowRange() end)
    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 2, -32)
    hint:SetText("Enter profession skill points ahead. Use 0 for learnable now. A limit hides unknown ranks.")
    field:SetScript("OnEnterPressed", Apply)
    field:SetScript("OnEscapePressed", ShowRange)
    frame:SetScript("OnHide", function() field:ClearFocus() end)
    frame:SetScript("OnShow", function()
        local enabled = not addon.PartyPlan or addon.PartyPlan.CanEdit()
        field:SetEnabled(enabled)
        apply:SetEnabled(enabled)
        always:SetEnabled(enabled and settings.recipeSkillRange ~= nil)
        ShowRange()
    end)
    frame:Hide()
    return frame
end

function Recipes.Describe(menu)
    if not settings then return end
    local category = menu:CreateButton("Professions")
    local choices = {}
    for _, id in pairs(knowledge.RecipeSkills) do choices[#choices + 1] = { id = id, label = knowledge.SkillLabel(id) } end
    table.sort(choices, function(a, b) return a.label < b.label end)
    local plan = addon.PartyPlan
    local label = "Recipe alerts · " .. RangeLabel(settings.recipeSkillRange)
    if plan and plan.ControlsLocked() then category:CreateTitle("Party leader controls recipe routing.") end
    local toggle = category:CreateCheckbox("Show recipe waypoints", function() return settings.recipeWaypoints ~= false end,
        Recipes.ToggleWaypoints)
    if plan and toggle then toggle:SetEnabled(plan.CanEdit) end
    category:CreateTitle(label)
    category:CreatePanel("Recipe skill range", RangeEditor)
    local distanceMenu = category:CreateButton("Notification range · " .. settings.recipeAlertDistance .. " yd")
    for _, yards in ipairs(ALERT_DISTANCES) do
        distanceMenu:CreateRadio(yards .. " yd", function() return settings.recipeAlertDistance == yards end,
            function()
                settings.recipeAlertDistance = yards
                if addon.Tracker then addon.Tracker.UpdateRecipeAlert() end
                if addon.SettingsPanel then addon.SettingsPanel.RefreshTab("Professions") end
            end)
    end
    category:CreateTitle("Buy recipes for these professions")
    for _, row in ipairs(choices) do
        local choice = category:CreateCheckbox(row.label, function(id) return SelectedProfessions()[id] == true end,
            function(id)
                if plan and plan.ControlsLocked() then return end
                settings.recipeProfessions[id] = not settings.recipeProfessions[id]
                rerank()
            end, row.id)
        if plan and choice and choice.SetEnabled then choice:SetEnabled(plan.CanEdit) end
    end
    category:CreateDivider()
    category:CreateTitle(plan and plan.ControlsLocked() and "Your saved recipe recipients" or "Buy recipes for these characters")
    local count = 0
    for _, entry in ipairs(storage.Characters()) do
        if storage.SameRealm(entry.key, entry.record.realm) then
            count = count + 1
            local choice = category:CreateCheckbox(storage.CharacterName(entry.record) .. (entry.current and " (current)" or ""), function(target)
                local selected = settings.recipeCharacters[target.key]
                return selected == true or (target.current and selected ~= false)
            end, function(target)
                if plan and plan.ControlsLocked() then return end
                local selected = settings.recipeCharacters[target.key]
                settings.recipeCharacters[target.key] = not (selected == true or (target.current and selected ~= false))
                rerank()
            end, entry)
            if plan and choice and choice.SetEnabled then choice:SetEnabled(plan.CanEdit) end
        end
    end
    category:CreateButton("Characters bank and inventories", addon.CharacterInventoryView.Show)
    category:CreateTitle("Open each character's professions once to record their recipes.")
    if addon.Tracker and addon.Tracker.ResetChoice then
        addon.Tracker.ResetChoice(category, "recipe alerts", function()
            settings.recipeAlertDistance = 250
            Recipes.SetRange(nil)
            addon.Tracker.UpdateRecipeAlert()
        end, true)
    end
end

function Recipes.Init(saved, options, mapPosition, position, changed)
    if type(saved.recipeMerchants) ~= "table" then saved.recipeMerchants = {} end
    if type(options.recipeProfessions) ~= "table" then options.recipeProfessions = {} end
    if type(options.recipeCharacters) ~= "table" then options.recipeCharacters = {} end
    local distance = options.recipeAlertDistance
    options.recipeAlertDistance = 250
    for _, yards in ipairs(ALERT_DISTANCES) do
        if distance == yards then options.recipeAlertDistance = yards break end
    end
    options.recipeWaypoints = options.recipeWaypoints ~= false
    alertSites, mapSites = EMPTY, EMPTY
    local range = options.recipeSkillRange
    if not (Valid(range, "number") and range >= 0 and range <= 999 and range == math.floor(range)) then
        options.recipeSkillRange = nil
    end
    settings, merchants, project, playerPosition = options, saved.recipeMerchants, mapPosition, position
    paused.map, viewed.map, previousView.map = nil, nil, nil
    rerank = function()
        paused.map, viewed.map, previousView.map = nil, nil, nil
        changed()
    end
    skipped, itemBindings, waiting = {}, {}, {}
    requiredRanks, retryRankAt = {}, {}
    merchantOpen, merchantScan, pendingMerchantItems = nil, nil, {}
    Recipes.EnableLearnedProfessions(storage.Current())
    if addon.CharacterMail then
        addon.CharacterMail.Listen(function(kind)
            if kind == "attachments" and Recipes.Enabled() then rerank() end
        end)
    end
    storage.Listen(function(kind)
        if kind == "professions" and Recipes.EnableLearnedProfessions(storage.Current()) and addon.SettingsPanel then
            addon.SettingsPanel.RefreshTab("Professions")
        end
        if kind ~= "money" and Recipes.Enabled() then rerank() end
    end)
    local frame = CreateFrame("Frame")
    for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "UPDATE_FACTION",
        "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
        pcall(frame.RegisterEvent, frame, event)
    end
    local function QueueMerchantScan()
        if not merchantOpen or merchantScan then return end
        merchantScan = true
        C_Timer.After(0, function()
            merchantScan = nil
            if merchantOpen and not (IsInInstance and IsInInstance()) then ObserveMerchant() end
        end)
    end
    frame:SetScript("OnEvent", function(_, event, id, success)
        if event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
            if Valid(id, "number") then
                if waiting[id] == true then
                    waiting[id] = "received"
                    retryRankAt[id] = nil
                    if Recipes.Enabled() then rerank() end
                end
                if pendingMerchantItems[id] and success ~= false then QueueMerchantScan() end
            end
            return
        end
        if event == "MERCHANT_CLOSED" then merchantOpen = nil return end
        if event == "MERCHANT_SHOW" then merchantOpen = true end
        if event == "UPDATE_FACTION" and Recipes.Enabled() then rerank() end
        QueueMerchantScan()
    end)
end
