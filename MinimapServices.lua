local _, addon = ...
local Services = {}
addon.MinimapServices = Services

Services.Kinds = {
    { key = "flight", label = "Flight masters", title = "Flight master", icon = "Ability_Mount_Wyvern_01" },
    { key = "inn", label = "Inns and innkeepers", title = "Innkeeper", icon = "INV_Misc_Rune_01" },
    { key = "repair", label = "Repair vendors", title = "Repair vendor", flag = "REPAIR", icon = "Trade_BlackSmithing" },
    { key = "bank", label = "Banks", title = "Banker", flag = "BANKER", icon = "INV_Misc_Bag_10" },
    { key = "mailbox", label = "Mailboxes", title = "Mailbox", texture = "Interface\\Minimap\\Tracking\\Mailbox" },
    { key = "auction", label = "Auction houses", title = "Auctioneer", flag = "AUCTIONEER", icon = "INV_Misc_Coin_01" },
    { key = "trainer", label = "Trainers", title = "Trainer", flag = "TRAINER", icon = "INV_Misc_Book_09" },
}

local nearby, viewed, previous = {}, {}, {}
local recipeWaypoint
local EMPTY = {}

local function EnabledMask(options)
    local mask = 0
    local choices = options.minimapServices
    if choices then
        for i, kind in ipairs(Services.Kinds) do if choices[kind.key] then mask = mask + 2 ^ (i - 1) end end
    end
    return mask
end

function Services.Enabled(options)
    return recipeWaypoint ~= nil or EnabledMask(options) ~= 0
end

function Services.Invalidate()
    nearby.points, viewed.points, previous.points = nil, nil, nil
end

-- A manually selected source is independent of vendor routing and filters.
function Services.SetRecipeWaypoint(source)
    recipeWaypoint = source
    Services.Invalidate()
end

function Services.RecipeWaypoint()
    return recipeWaypoint
end

local function LocalMaps(mapID)
    local maps = { [mapID] = true }
    local info = C_Map.GetMapInfo(mapID)
    local parent = info and info.parentMapID
    if parent and parent > 0 then
        local parentMap = C_Map.GetMapInfo(parent)
        local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
        if parentMap and parentMap.mapType == zone then maps[parent] = true end
    end
    return maps
end

local function Collect(player, choices, project)
    local maps, points = LocalMaps(player.mapID), {}
    local locations = addon.QuestieLocations
    local function Add(kind, row, position, detail)
        if not position or not position.continentID or position.continentID ~= player.continentID
            or not position.worldX or not position.worldY or type(row.name) ~= "string" or row.name == "" then return end
        local trainer = kind.key == "trainer"
        local mergeRange = kind.key == "mailbox" and 4 or 32
        local label = trainer and row.specialty and (row.name .. " · " .. row.specialty) or row.name
        for _, other in ipairs(points) do
            if other.serviceKind == kind.key and (other.worldX - position.worldX) ^ 2
                + (other.worldY - position.worldY) ^ 2 <= mergeRange ^ 2 then
                -- Nearby trainers often teach different skills. Keep each in the tooltip.
                if trainer and not other.trainers[label] then
                    other.trainers[label] = true
                    if not other.grouped then
                        other.grouped = true
                        other.label, other.detail = "Trainers · " .. detail, other.label
                    end
                    other.detail = other.detail .. "\n" .. label
                end
                return
            end
        end
        points[#points + 1] = {
            serviceKind = kind.key, label = label,
            mapID = position.mapID, x = position.x, y = position.y,
            trainers = trainer and { [label] = true } or nil,
            serviceIcon = kind.texture or "Interface\\Icons\\" .. kind.icon,
            serviceKey = string.format("%s:%s:%.2f:%.2f", kind.key, row.name, position.worldX, position.worldY),
            detail = kind.title .. " · " .. detail,
            continentID = position.continentID, worldX = position.worldX, worldY = position.worldY,
        }
    end
    local function AddSites(kind, sites, detail)
        local filter = kind.key == "trainer" and addon.TrainerRoute.MapFilter()
        for _, site in ipairs(sites or EMPTY) do
            if not filter or filter(site.specialty) then
                Add(kind, site, project(site.mapID, site.x, site.y), detail)
            end
        end
    end
    for _, kind in ipairs(Services.Kinds) do
        if choices[kind.key] then
            if kind.key == "flight" then
                local network = addon.FlightNetwork
                network.RefreshMaps(maps)
                local nodes = network.Snapshot().nodes
                -- Native discovery supersedes directory-only sightings, even if both are nearby.
                for _, learned in ipairs({ true, false }) do
                    for _, node in pairs(nodes) do
                        if (node.known ~= nil) == learned then
                            local status = node.known == true and "Learned flight path"
                                or node.known == false and "Undiscovered flight path" or "QuestieDB location"
                            Add(kind, node, node, status)
                        end
                    end
                end
            elseif kind.key == "mailbox" then
                AddSites(kind, locations.GetMailboxes(maps, Services.Invalidate), "QuestieDB location")
            elseif kind.key == "inn" then
                AddSites(kind, addon.Hearthstone.KnownInns(maps), "Recorded in game")
                AddSites(kind, locations.GetBindInns(maps, Services.Invalidate), "QuestieDB location")
            else
                AddSites(kind, locations.GetTownService(kind.flag, maps, Services.Invalidate), "QuestieDB location")
            end
        end
    end
    if recipeWaypoint then
        local source = recipeWaypoint
        local point = project(source.mapID, source.x, source.y)
        if point and point.continentID == player.continentID and point.worldX and point.worldY then
            points[#points + 1] = {
                mapID = source.mapID, x = source.x, y = source.y,
                continentID = point.continentID, worldX = point.worldX, worldY = point.worldY,
                label = source.name, detail = source.detail, serviceKey = "recipe:" .. source.spell,
                serviceKind = "recipeSource", serviceIcon = "Interface\\Icons\\INV_Scroll_03",
            }
        end
    end
    return points
end

if addon.Profiler then Collect = addon.Profiler.Wrap("Collect minimap services", Collect) end

-- The world map and header can browse different zones at the same time.
-- Retain both collections without evicting local minimap data.
local function ViewedMap(mapID)
    if viewed.id ~= mapID then
        viewed, previous = previous, viewed
        if viewed.id ~= mapID then
            local info = C_Map.GetMapInfo(mapID)
            local zone = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
            viewed.id, viewed.anchor = mapID, nil
            viewed.overview = info and info.mapType and info.mapType < zone
        end
    end
    return viewed
end

function Services.Get(player, options, project, worldMap)
    local mask = EnabledMask(options)
    if mask == 0 and not recipeWaypoint then return end
    local now = GetTime()
    local cache = worldMap and ViewedMap(player.mapID) or nearby
    if not cache.points or cache.map ~= player.mapID or cache.mask ~= mask or now >= cache.refreshAt then
        cache.points = Collect(player, options.minimapServices or EMPTY, project)
        cache.map, cache.mask, cache.refreshAt = player.mapID, mask, now + 10
    end
    return cache.points
end

-- Use the browsed zone, even if the player is elsewhere. The anchor only
-- establishes its coordinate space and never participates in route ranking.
function Services.WorldPoints(mapID, player, options, project, active)
    local recipes = addon.ProfessionRoutes
    local showRecipes = recipes and recipes.Enabled()
    if not Services.Enabled(options) and not showRecipes then return end
    local view = ViewedMap(mapID)
    -- On an overview keep the current services and itinerary sellers in
    -- context without loading every town on the continent.
    local here = player and player.continentID and (player.mapID == mapID or view.overview)
    if not here then
        if view.overview then return end
        if not view.anchor then
            local anchor = project(mapID, .5, .5)
            if not anchor or not anchor.continentID then return end
            view.anchor = anchor
        end
    end
    local anchor = here and player or view.anchor
    local points = Services.Get(anchor, options, project, not here)
    local shops = showRecipes and recipes.MinimapSites(anchor, here and active, not here) or nil
    return points, shops
end
