local _, addon = ...
local Services = {}
addon.MinimapServices = Services

Services.Kinds = {
    { key = "flight", label = "Flight masters", title = "Flight master", icon = "Ability_Mount_Wyvern_01" },
    { key = "inn", label = "Inns and innkeepers", title = "Innkeeper", icon = "INV_Misc_Rune_01" },
    { key = "repair", label = "Repair vendors", title = "Repair vendor", flag = "REPAIR", icon = "Trade_BlackSmithing" },
    { key = "bank", label = "Banks", title = "Banker", flag = "BANKER", icon = "INV_Misc_Bag_10" },
    { key = "auction", label = "Auction houses", title = "Auctioneer", flag = "AUCTIONEER", icon = "INV_Misc_Coin_01" },
    { key = "trainer", label = "Trainers", title = "Trainer", flag = "TRAINER", icon = "INV_Misc_Book_09" },
}

local cached, lastMap, lastMask, refreshAt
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
    return EnabledMask(options) ~= 0
end

function Services.Invalidate()
    cached = nil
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
        local label = trainer and row.specialty and (row.name .. " · " .. row.specialty) or row.name
        for _, other in ipairs(points) do
            if other.serviceKind == kind.key and (other.worldX - position.worldX) ^ 2
                + (other.worldY - position.worldY) ^ 2 <= 32 ^ 2 then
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
            trainers = trainer and { [label] = true } or nil,
            serviceIcon = "Interface\\Icons\\" .. kind.icon,
            serviceKey = string.format("%s:%s:%.2f:%.2f", kind.key, row.name, position.worldX, position.worldY),
            detail = kind.title .. " · " .. detail,
            continentID = position.continentID, worldX = position.worldX, worldY = position.worldY,
        }
    end
    local function AddSites(kind, sites, detail)
        for _, site in ipairs(sites or EMPTY) do
            Add(kind, site, project(site.mapID, site.x, site.y), detail)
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
            elseif kind.key == "inn" then
                AddSites(kind, addon.Hearthstone.KnownInns(maps), "Recorded in game")
                AddSites(kind, locations.GetBindInns(maps, Services.Invalidate), "QuestieDB location")
            else
                AddSites(kind, locations.GetTownService(kind.flag, maps, Services.Invalidate), "QuestieDB location")
            end
        end
    end
    return points
end

if addon.Profiler then Collect = addon.Profiler.Wrap("Collect minimap services", Collect) end

function Services.Get(player, options, project)
    local mask = EnabledMask(options)
    if mask == 0 then return end
    local now = GetTime()
    if not cached or lastMap ~= player.mapID or lastMask ~= mask or now >= refreshAt then
        cached = Collect(player, options.minimapServices, project)
        lastMap, lastMask, refreshAt = player.mapID, mask, now + 10
    end
    return cached
end
