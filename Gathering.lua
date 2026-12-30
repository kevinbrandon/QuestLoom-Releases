local _, addon = ...
local QuestLoomRouter = addon.Router
local Gathering = {}
addon.Gathering = Gathering

Gathering.Styles = {
    herb = { 0.35, 0.98, 0.43, skill = 182, name = "Herbalism", spot = "Herb spot" },
    -- A deeper orange distinguishes ore from brown terrain and gold tracking dots.
    ore = { 1, 0.64, 0.25, skill = 186, name = "Mining", spot = "Ore vein", areaTint = { 1, .52, .06, .17 } },
    fish = { 0.85, 0.56, 1, skill = 356, name = "Fishing", spot = "Fishing spot" },
}
Gathering.Types = { "herb", "ore", "fish" } -- Stable order for older party plans.
Gathering.ArrivalDistance = 10
Gathering.RevisitDelay = 15 * 60

Gathering.QuestColor = { 0.15, 0.95, 1 }
local empty = {}
local maps = {}
local recorded = {}
local learned = {}
local pendingGather
local zone

-- The loot item alone cannot identify the difficulty (small and rich
-- thorium both yield the same ore). Keep the requirement on the object.
-- Names also match older personal observations saved without an object ID.
local resources = { herb = {}, ore = {}, fish = {} }
local byName = { herb = {}, ore = {}, fish = {} }
local byItem = {}
Gathering.Items = { herb = {}, ore = {}, fish = {} }
local options = { gatheringThreshold = 25, gatheringMinimums = {} }
local carried, stored = {}, {}
local bagsSnapshot, bankSnapshot

local function Register(kind, itemID, name, required, ...)
    local resource = { itemID = itemID, required = required, name = name }
    for _, id in ipairs({...}) do resources[kind][id] = resource end
    byName[kind][name] = resource
    if not byItem[itemID] then
        local list = Gathering.Items[kind]
        local label = name
        if kind == "ore" then
            label = name:gsub("^Small ", ""):gsub(" Vein$", " Ore"):gsub(" Deposit$", " Ore")
        end
        byItem[itemID] = { id = itemID, name = label, kind = kind, required = required }
        list[#list + 1] = byItem[itemID]
    elseif required then
        -- The minimum is editable once any source is accessible. The map
        -- still checks each vein independently, including rich thorium.
        byItem[itemID].required = math.min(byItem[itemID].required, required)
    end
end

Register("herb", 765, "Silverleaf", 1, 1617,3725,656161,657380,657457)
Register("herb", 2447, "Peacebloom", 1, 1618,3724,656160,657382,657456)
Register("herb", 2449, "Earthroot", 15, 1619,3726,657383,657458)
Register("herb", 785, "Mageroyal", 50, 1620,3727,657384,657459)
Register("herb", 2450, "Briarthorn", 70, 1621,3729,657385,657460)
Register("herb", 3820, "Stranglekelp", 85, 2045,657394)
Register("herb", 2453, "Bruiseweed", 100, 1622,3730,657386,657461)
Register("herb", 3355, "Wild Steelbloom", 115, 1623,657387)
Register("herb", 3369, "Grave Moss", 120, 1628,657389)
Register("herb", 3356, "Kingsblood", 125, 1624)
Register("herb", 3357, "Liferoot", 150, 2041,657390)
Register("herb", 3818, "Fadeleaf", 160, 2042)
Register("herb", 3821, "Goldthorn", 170, 2046)
Register("herb", 3358, "Khadgar's Whisker", 185, 2043)
Register("herb", 3819, "Wintersbite", 195, 2044,657393)
Register("herb", 4625, "Firebloom", 205, 2866,657395)
Register("herb", 8831, "Purple Lotus", 210, 142140,180165)
Register("herb", 8836, "Arthas' Tears", 220, 142141,176642,657398,657468)
Register("herb", 8838, "Sungrass", 230, 142142,176636,180164,657399,657462)
Register("herb", 8839, "Blindweed", 235, 142143,657400)
Register("herb", 8845, "Ghost Mushroom", 245, 142144,657401)
Register("herb", 8846, "Gromsblood", 250, 142145,176637,657402,657463)
Register("herb", 13464, "Golden Sansam", 260, 176583,176638,180167,657403,657464)
Register("herb", 13463, "Dreamfoil", 270, 176584,176639,180168,657404,657465)
Register("herb", 13465, "Mountain Silversage", 280, 176586,176640,180166,657405)
Register("herb", 13466, "Plaguebloom", 285, 176587,176641,657408,657467)
Register("herb", 13467, "Icecap", 290, 176588,657406)
Register("herb", 13468, "Black Lotus", 300, 176589,657409)
Register("herb", 248821, "Demonsage", 300, 566786,657410)
Register("herb", 248823, "Marefoil", 300, 566788,657411)

Register("ore", 2770, "Copper Vein", 1, 1731,2055,3763,103713,562111)
Register("ore", 2771, "Tin Vein", 65, 1732,2054,3764,103711)
Register("ore", 2775, "Silver Vein", 75, 1733,73940,105569)
Register("ore", 2772, "Iron Deposit", 125, 1735)
Register("ore", 2776, "Gold Vein", 155, 1734,73941,150080)
Register("ore", 3858, "Mithril Deposit", 175, 2040,123310,150079,176645)
Register("ore", 7911, "Truesilver Deposit", 230, 2047,123309,150081)
Register("ore", 11370, "Dark Iron Deposit", 230, 165658)
Register("ore", 10620, "Small Thorium Vein", 245, 324,123848,150082,176643)
Register("ore", 10620, "Rich Thorium Vein", 275, 175404,177388)
Register("ore", 248815, "Heavy Thorium Vein", 300, 566779)
-- Spectral Iron is a quest object with no confirmed skill-up band.
byName.herb["Stunted Silverleaf"] = resources.herb[656161]
byName.herb["Wilted Peacebloom"] = resources.herb[656160]
byName.ore["Poor Copper Vein"] = resources.ore[562111]
byName.ore["Ooze Covered Thorium Vein"] = resources.ore[123848]
for _, id in ipairs({73940,73941,123310,123309,177388}) do
    local resource = resources.ore[id]
    byName.ore["Ooze Covered " .. resource.name] = resource
end

-- The catalog is keyed by the catch. Only named schools with a known
-- object ID can supply sites before the character has fished there.
Register("fish", 6358, "Oily Blackmouth", nil, 180582,180664,180682,180750,180900)
Register("fish", 6359, "Firefin Snapper", nil, 180657,180683,180752,180902)
Register("fish", 6522, "Deviate Fish", nil, 180658)
Register("fish", 21071, "Raw Sagefish", nil, 180656,180663)
Register("fish", 6291, "Raw Brilliant Smallfish")
Register("fish", 6303, "Raw Slitherskin Mackerel")
Register("fish", 6289, "Raw Longjaw Mud Snapper")
Register("fish", 6317, "Raw Loch Frenzy")
Register("fish", 6361, "Raw Rainbow Fin Albacore")
Register("fish", 6308, "Raw Bristle Whisker Catfish")
Register("fish", 251524, "Whimsyfin")
Register("fish", 8365, "Raw Mithril Head Trout")
Register("fish", 6362, "Raw Rockscale Cod")
Register("fish", 21153, "Raw Greater Sagefish", nil, 180684)
Register("fish", 4603, "Raw Spotted Yellowtail")
Register("fish", 13422, "Stonescale Eel", nil, 180712)
Register("fish", 13754, "Raw Glossy Mightfish")
Register("fish", 13755, "Raw Winter Squid")
Register("fish", 13756, "Raw Summer Bass")
Register("fish", 13757, "Lightning Eel")
Register("fish", 13758, "Raw Redgill")
Register("fish", 13759, "Raw Nightfin Snapper")
Register("fish", 13760, "Raw Sunscale Salmon")
Register("fish", 13888, "Darkclaw Lobster")
Register("fish", 13889, "Raw Whitescale Salmon")
Register("fish", 13890, "Raw Plated Armorfish")
Register("fish", 13893, "Large Raw Mightfish")
Register("fish", 8959, "Raw Spinefin Halibut")
Register("fish", 6299, "Sickly Looking Fish")
Register("fish", 6643, "Bloated Smallfish")
Register("fish", 6644, "Bloated Mackerel")
Register("fish", 6645, "Bloated Mud Snapper")
Register("fish", 6646, "Bloated Albacore")
Register("fish", 6647, "Bloated Catfish")
Register("fish", 8366, "Bloated Trout")
Register("fish", 13881, "Bloated Redgill")
Register("fish", 13891, "Bloated Salmon")
Register("fish", 21162, "Bloated Oily Blackmouth")
Register("fish", 21163, "Bloated Firefin Snapper")
Register("fish", 21164, "Bloated Rockscale Cod")
Register("fish", 21243, "Bloated Mightfish")

-- Bag tooltips can arrive before the client caches the reagent flag.
function Gathering.IsHerbOrOre(id)
    local item = byItem[id]
    return item and (item.kind == "herb" or item.kind == "ore")
end

-- Fishing depends on the water, even when collecting for a minimum.
local fishingMinimum = {
    [1411]=1, [1412]=1, [1413]=1, [1420]=1, [1421]=1, [1426]=1, [1429]=1,
    [1432]=1, [1436]=1, [1438]=1, [1439]=1, [1453]=1, [1454]=1, [1455]=1,
    [1456]=1, [1457]=1, [1458]=1,
    [1424]=55, [1431]=55, [1433]=55, [1437]=55, [1440]=55, [1442]=55,
    [1416]=130, [1417]=130, [1434]=130, [1435]=130, [1441]=130, [1443]=130, [1445]=130,
    [1422]=205, [1425]=205, [1444]=205, [1446]=205, [1447]=205, [1448]=205, [1449]=205, [1450]=205,
}

local function InvalidateAreas()
    if zone then zone.points = nil end
end

local function SliderValue(value, fallback)
    if type(value) ~= "number" or value ~= value then return fallback end
    return math.max(0, math.min(100, math.floor(value + 0.5)))
end

local function Minimum(value)
    if type(value) ~= "number" or value ~= value or value < 1 then return nil end
    return math.min(999999, math.floor(value))
end

-- Only recurring world containers. Quest-specific lockboxes and item drops
-- are handled by the quest tracker, not by the proximity alert.
local treasureTypes = {
    { icon = "Interface\\Icons\\INV_Misc_Key_03",
        123330,123331,123333,175802,178244,178246,179486,179487,179488,179489,179490,179491,
        179492,179493,179494,179496,179497,179498 },
    { icon = "Interface\\Icons\\INV_Box_01",
        2843,2844,2849,2850,2852,2855,2857,4149,74447,74448,75293,75295,75296,75297,75298,75299,75300,
        106318,106319,131978,153451,153453,153454,153463,153464,153468,153469,179697 },
}
local treasureZone, nextAlert

-- Includes localized names learned from the zone's gathering database.
function Gathering.TrackingKindByName(name)
    for _, kind in ipairs(Gathering.Types) do
        if byName[kind][name] then return kind end
    end
end

function Gathering.TrackingKind(objectID)
    for kind, objects in pairs(resources) do
        if objects[objectID] then return kind end
    end
    for _, group in ipairs(treasureTypes) do
        for _, id in ipairs(group) do if id == objectID then return "treasure" end end
    end
end

function Gathering.SetTreasureRange(yards)
    if type(yards) ~= "number" or yards ~= yards then yards = 100 end
    options.treasureRange = math.max(0, math.min(500, math.floor(yards / 5 + .5) * 5))
end

function Gathering.Configure(saved)
    options = saved
    treasureZone, nextAlert = nil, nil
    Gathering.SetTreasureRange(saved.treasureRange)
    saved.treasureSound = saved.treasureSound ~= false
    options.gatheringThreshold = SliderValue(saved.gatheringThreshold, 25)
    options.gatheringDefaultMinimum = SliderValue(saved.gatheringDefaultMinimum, 0)
    local minimums = {}
    if type(saved.gatheringMinimums) == "table" then
        for id, value in pairs(saved.gatheringMinimums) do
            if byItem[id] then minimums[id] = Minimum(value) end
        end
    end
    options.gatheringMinimums = minimums
    InvalidateAreas()
end

local function TreasureZone(id, lookup, makePosition)
    local sites, seen = {}, {}
    for _, kind in ipairs(treasureTypes) do
        for _, object in ipairs(kind) do
            local locations, name = lookup(id, object, true)
            for _, site in ipairs(locations) do
                local key = ("%0.5f,%0.5f"):format(site.x, site.y)
                if not seen[key] then
                    local point = makePosition(id, site.x, site.y)
                    if point and point.worldX and point.worldY then
                        point.icon, point.title, point.profession = kind.icon, name, "treasure"
                        point.detail = "Database · Possible spawn"
                        sites[#sites + 1], seen[key] = point, true
                    end
                end
            end
        end
    end
    return {mapID=id, lookup=lookup, sites=sites}
end

local function ChestCache(player, lookup, makePosition)
    if not treasureZone or treasureZone.mapID ~= player.mapID or treasureZone.lookup ~= lookup then
        treasureZone = TreasureZone(player.mapID, lookup, makePosition)
    end
    return treasureZone
end

function Gathering.GetTreasures(player, makePosition, now)
    local lookup = (LibQuestieDB or _G.ForeverDBAPI) and addon.QuestieLocations and addon.QuestieLocations.GatheringSpawns
    local range = options.treasureRange
    if not lookup or not player or not player.worldX or not player.worldY or not range or range == 0 then
        return empty
    end
    local cache = ChestCache(player, lookup, makePosition)
    if cache.x == player.worldX and cache.y == player.worldY and cache.range == range then return cache.near end
    cache.x, cache.y, cache.range = player.worldX, player.worldY, range
    local near, entered
    for _, point in ipairs(cache.sites) do
        local dx, dy = point.worldX - player.worldX, point.worldY - player.worldY
        local distance = dx * dx + dy * dy
        if distance <= range * range then
            near = near or {}
            near[#near + 1] = point
            if not point.alerted then entered, point.alerted = true, true end
        elseif distance > (range + 15) ^ 2 then
            -- Require a real departure before another sound at this site.
            point.alerted = nil
        end
    end
    if entered and options.treasureSound and _G.PlaySoundFile and (not nextAlert or now >= nextAlert) then
        nextAlert = now + 5
        local ok, played = pcall(_G.PlaySoundFile, 567613, "SFX") -- UseLockPick01
        if not ok or played == false then pcall(_G.PlaySoundFile, 567462, "SFX") end -- KeyRingOpen
    end
    cache.near = near or empty
    return cache.near
end

function Gathering.SetThreshold(value)
    local percent = SliderValue(value, 25)
    if options.gatheringThreshold == percent then return end
    options.gatheringThreshold = percent
    InvalidateAreas()
end

function Gathering.SetMinimum(id, value)
    local amount = Minimum(value)
    if not byItem[id] or options.gatheringMinimums[id] == amount then return end
    options.gatheringMinimums[id] = amount
    InvalidateAreas()
end

-- A slider move writes ordinary per-item targets, including unopened tabs.
-- Restoring the slider on show must leave manual overrides alone.
function Gathering.SetDefaultMinimum(value)
    local amount = SliderValue(value, 0)
    if options.gatheringDefaultMinimum == amount or not next(learned) then return end
    options.gatheringDefaultMinimum = amount
    local target = Minimum(amount)
    for kind in pairs(learned) do
        for _, item in ipairs(Gathering.Items[kind]) do
            options.gatheringMinimums[item.id] = target
        end
    end
    InvalidateAreas()
    return true
end

local function CountItems(snapshot)
    local counts = {}
    for _, container in ipairs(snapshot and snapshot.containers or empty) do
        for _, item in pairs(container.items) do
            if byItem[item.id] then counts[item.id] = (counts[item.id] or 0) + item.count end
        end
    end
    return counts
end

-- Inventory scans replace whole snapshots. Recount only the changed side,
-- and leave stationary minimap geometry alone unless a target was crossed.
function Gathering.SetInventory(character)
    local bags, bank = character and character.bags, character and character.bank
    local nextCarried = bags == bagsSnapshot and carried or CountItems(bags)
    local nextStored = bank == bankSnapshot and stored or CountItems(bank)
    for id, target in pairs(options.gatheringMinimums) do
        local before = (carried[id] or 0) + (stored[id] or 0)
        local after = (nextCarried[id] or 0) + (nextStored[id] or 0)
        if (before < target) ~= (after < target) then
            InvalidateAreas()
            break
        end
    end
    carried, stored, bagsSnapshot, bankSnapshot = nextCarried, nextStored, bags, bank
end

function Gathering.Rank(kind)
    return learned[kind] and learned[kind].rank
end

function Gathering.Counts(id)
    return carried[id] or 0, stored[id] or 0
end

function Gathering.HasBankScan()
    return bankSnapshot ~= nil
end

-- Used for rank colors in Config and eligibility on the minimap. Stock
-- targets bypass skill-up odds only after the character can gather here.
function Gathering.CanHarvest(kind, required, mapID)
    if kind == "fish" then required = fishingMinimum[mapID] end
    local rank = Gathering.Rank(kind)
    return rank and required and rank >= required
end

local function Highlight(point)
    local kind = point.profession
    local resource = resources[kind][point.objectID] or byName[kind][point.label]
    local required = resource and resource.required
    if not Gathering.CanHarvest(kind, required, point.mapID) then return false end
    local id = point.resourceID or (resource and resource.itemID)
    local target = options.gatheringMinimums[id]
    point.belowMinimum = target and (carried[id] or 0) + (stored[id] or 0) < target
    if point.belowMinimum then return true end
    local rank = learned[kind].rank
    if rank >= learned[kind].cap then return false end
    local threshold = options.gatheringThreshold
    if kind == "fish" then
        local chance = rank <= 75 and 100 or 2500 / (rank - 50)
        return chance > threshold
    end
    -- Estimate from the Forever difficulty bands. Starter nodes change
    -- color at 25, 65 and 100 rather than one rank later.
    local delta = required == 1 and rank or rank - required
    local chance = delta < 25 and 100 or delta < 65 and 75 or delta < 100 and 25 or 0
    return chance > threshold
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

function Gathering.SetRecordedSpawns(spawns)
    recorded, maps, learned, pendingGather, zone = spawns, {}, {}, nil, nil
end

-- Keep skill selection local even when following a party leader's route settings.
function Gathering.SetProfessions(character)
    local skills = character and character.professions or empty
    local changed = false
    for kind, style in pairs(Gathering.Styles) do
        local skill = skills[style.skill]
        local rank = skill and skill.rank
        local active = Readable(rank) and type(rank) == "number" and rank > 0
        local previous = learned[kind]
        if active then
            local cap = Readable(skill.cap) and type(skill.cap) == "number" and skill.cap > 0 and skill.cap or 300
            if not previous then changed = true end
            if not previous or previous.rank ~= rank or previous.cap ~= cap then
                learned[kind] = { rank = rank, cap = cap }
                -- Rank changes only affect the shaded subset. Leave the
                -- spatial index and the personal route candidate list intact.
                InvalidateAreas()
            end
        elseif previous then
            learned[kind], changed = nil, true
        end
    end
    if changed then maps, zone = {}, nil end
    return changed
end

local function HasCoordinates(x, y)
    return type(x) == "number" and type(y) == "number" and x > 0 and x < 1 and y > 0 and y < 1
end

-- One physical spot remains one detour. Each catch can qualify for
-- shading independently and can be named separately in the region tooltip.
local function CatchPoints(point, catches)
    local points
    local school = resources.fish[point.objectID] or byName.fish[point.label]
    for _, item in ipairs(Gathering.Items.fish) do
        if catches[item.id] or (school and school.itemID == item.id) then
            points = points or {}
            points[#points + 1] = {
                mapID = point.mapID, continentID = point.continentID,
                worldX = point.worldX, worldY = point.worldY, nodeKey = point.nodeKey,
                profession = "fish", label = item.name, resourceID = item.id,
            }
        end
    end
    return points
end

local function BuildMap(mapID, makePosition)
    local entry = {}
    local map = C_Map.GetMapInfo(mapID)
    for index, node in ipairs(recorded[mapID] or empty) do
        local style = Gathering.Styles[node.kind]
        if style and learned[node.kind] and HasCoordinates(node.x, node.y) then
            local point = makePosition(mapID, node.x, node.y)
            point.nodeKey = mapID .. ":recorded:" .. index
            point.profession, point.kind, point.objectID = node.kind, node.kind, node.objectID
            point.label = type(node.name) == "string" and node.name or style.spot
            if node.kind == "fish" and type(node.catches) == "table" then
                point.catchPoints = CatchPoints(point, node.catches)
            end
            point.detail = style.name .. (node.manual and " · Marked here" or " · Gathered here · Approximate position")
            point.mapName = map and map.name or style.name
            point.questIDs, point.questNames = empty, { point.label, point.detail }
            point.turnInCount, point.pickupCount, point.possiblePickupCount = 0, 0, 0
            entry[#entry + 1] = point
        end
    end
    return entry
end

function Gathering.GetNodes(mapID, makePosition)
    if not mapID or not recorded[mapID] or not next(learned) then return empty end
    if not maps[mapID] then maps[mapID] = BuildMap(mapID, makePosition) end
    return maps[mapID]
end

-- Cache the current zone separately from personal route stops. Only project
-- candidate cells near the player onto the minimap during movement.
local CELL = 160
local function IndexResources(mapID, makePosition, lookup, kind)
    local cells = {}
    for id, resource in pairs(resources[kind]) do
        local sites, name = lookup(mapID, id)
        if name then byName[kind][name] = resource end
        for index, site in ipairs(sites) do
            local point = makePosition(mapID, site.x, site.y)
            if point and point.worldX and point.worldY then
                local x, y = math.floor(point.worldX / CELL), math.floor(point.worldY / CELL)
                cells[x] = cells[x] or {}
                local bucket = cells[x][y] or {}
                cells[x][y] = bucket
                point.nodeKey = "db:" .. id .. ":" .. index
                point.profession, point.label = kind, name
                point.objectID, point.resourceID = id, resource.itemID
                point.detail = Gathering.Styles[kind].name .. " · Database · Possible spawn"
                bucket[#bucket + 1] = point
            end
        end
    end
    return cells
end

if addon.Profiler then IndexResources = addon.Profiler.Wrap("Index gathering sites", IndexResources) end

-- The header needs only the active tracking spells. A visible minimap
-- can fill in the remaining learned professions without repeating work.
local function NearbyZone(player, makePosition, kinds)
    local mapID = player.mapID
    local lookup = (LibQuestieDB or _G.ForeverDBAPI) and addon.QuestieLocations and addon.QuestieLocations.GatheringSpawns
    if not zone or zone.mapID ~= mapID or zone.lookup ~= lookup then
        zone = { mapID = mapID, lookup = lookup }
    end
    if lookup then
        for _, kind in ipairs(Gathering.Types) do
            if kinds[kind] and not zone[kind] then
                zone[kind] = IndexResources(mapID, makePosition, lookup, kind)
            end
        end
    end
    return zone
end

local function CellBounds(player, radius)
    return math.floor((player.worldX - radius) / CELL), math.floor((player.worldX + radius) / CELL),
        math.floor((player.worldY - radius) / CELL), math.floor((player.worldY + radius) / CELL)
end

local function VisitCells(cells, visit, left, right, bottom, top)
    for x = left, right do
        local column = cells[x]
        if column then
            for y = bottom, top do
                for _, point in ipairs(column[y] or empty) do visit(point) end
            end
        end
    end
end

-- A tracking spell includes grey nodes and does not depend on stock targets.
-- Keep its results separate from the skill-up filters and treasure alerts.
function Gathering.VisitTracked(player, radius, makePosition, active, visit)
    local nearby = NearbyZone(player, makePosition, active)
    if active.treasure and nearby.lookup then
        for _, point in ipairs(ChestCache(player, nearby.lookup, makePosition).sites) do visit(point) end
    end
    if not (active.herb or active.ore or active.fish) then return end
    for _, point in ipairs(Gathering.GetNodes(player.mapID, makePosition)) do
        if active[point.profession] then visit(point) end
    end
    local left, right, bottom, top = CellBounds(player, radius)
    for _, kind in ipairs(Gathering.Types) do
        if active[kind] and nearby[kind] then VisitCells(nearby[kind], visit, left, right, bottom, top) end
    end
end

function Gathering.GetAreas(player, radius, makePosition)
    local mapID = player.mapID
    local personal = Gathering.GetNodes(mapID, makePosition)
    if not mapID or not next(learned) then return empty end
    NearbyZone(player, makePosition, learned)
    local left, right, bottom, top = CellBounds(player, radius)
    if zone.points and zone.personal == personal and zone.left == left and zone.right == right
        and zone.bottom == bottom and zone.top == top then
        return zone.points
    end
    local points = {}
    for _, point in ipairs(personal) do
        if point.catchPoints then
            for _, catch in ipairs(point.catchPoints) do
                if Highlight(catch) then points[#points + 1] = catch end
            end
        elseif Highlight(point) then
            points[#points + 1] = point
        end
    end
    local function Include(point)
        if Highlight(point) then points[#points + 1] = point end
    end
    for _, kind in ipairs(Gathering.Types) do
        if learned[kind] and zone[kind] then VisitCells(zone[kind], Include, left, right, bottom, top) end
    end
    zone.left, zone.right, zone.bottom, zone.top = left, right, bottom, top
    zone.personal, zone.points = personal, points
    return points
end

local function GatheringKind(spellID)
    if not Readable(spellID) or type(spellID) ~= "number" then return end
    if spellID == 2366 then return "herb" end
    if spellID == 2575 then return "ore" end
    if not (C_Spell and C_Spell.GetSpellName) then return end
    local name = C_Spell.GetSpellName(spellID)
    if not Readable(name) or not name then return end
    local herb, ore = C_Spell.GetSpellName(2366), C_Spell.GetSpellName(2575)
    if Readable(herb) and name == herb then return "herb" end
    if Readable(ore) and name == ore then return "ore" end
end

local function ObjectID(guid)
    if Readable(guid) and type(guid) == "string" then
        return tonumber(guid:match("^GameObject%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-"))
    end
end

local function SaveObservation(kind, name, position, makePosition, manual, objectID)
    local mapID = position.mapID
    local nearby = recorded[mapID] or {}
    recorded[mapID] = nearby
    for index, other in ipairs(nearby) do
        if other.kind == kind and HasCoordinates(other.x, other.y)
            and QuestLoomRouter.Distance(position, makePosition(mapID, other.x, other.y)) <= 8 then
            if not manual and (other.manual or objectID and objectID ~= other.objectID) then
                other.name, other.manual, other.objectID = name, nil, objectID
                maps[mapID] = nil
            end
            return mapID .. ":recorded:" .. index, false, other
        end
    end
    nearby[#nearby + 1] = { kind = kind, name = name, x = position.x, y = position.y, manual = manual, objectID = objectID }
    maps[mapID] = nil
    return mapID .. ":recorded:" .. #nearby, true, nearby[#nearby]
end

function Gathering.MarkHere(kind, position, makePosition)
    local style = Gathering.Styles[kind]
    if not style or not position or not position.mapID or not HasCoordinates(position.x, position.y) then return end
    return SaveObservation(kind, style.spot, position, makePosition, true)
end

local function LootObjectID()
    if not GetNumLootItems or not GetLootSourceInfo then return end
    for slot = 1, GetNumLootItems() do
        local id = ObjectID(GetLootSourceInfo(slot))
        if id then return id end
    end
end

local function RecordFishing(position, makePosition)
    local id = LootObjectID()
    local school = resources.fish[id]
    local key, added, spot = SaveObservation("fish", school and school.name or Gathering.Styles.fish.spot,
        position, makePosition, false, school and id)
    -- LOOT_READY and LOOT_OPENED can report the same catch, and a cast
    -- can yield multiple items. Save each known species only once.
    local getLink = _G.GetLootSlotLink
    if getLink and GetNumLootItems then
        for slot = 1, GetNumLootItems() do
            local ok, link = pcall(getLink, slot)
            if ok and Readable(link) and type(link) == "string" then
                local itemID = tonumber(link:match("item:(%d+)"))
                local item = byItem[itemID]
                if item and item.kind == "fish" then
                    if type(spot.catches) ~= "table" then spot.catches = {} end
                    if not spot.catches[itemID] then
                        spot.catches[itemID] = true
                        maps[position.mapID] = nil
                    end
                end
            end
        end
    end
    return key, added
end

function Gathering.Observe(event, unit, castGUID, spellID, playerPosition, makePosition)
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        if _G.IsFishingLoot then
            local ok, fishing = pcall(_G.IsFishingLoot)
            if ok and Readable(fishing) and (fishing == true or fishing == 1) then
                pendingGather = nil
                local position = playerPosition()
                if not position or not position.mapID or not HasCoordinates(position.x, position.y) then return end
                if addon.FishingWeapons then addon.FishingWeapons.Cast(position) end
                return RecordFishing(position, makePosition)
            end
        end
        local node = pendingGather
        if not node or not node.succeeded then return end
        if GetTime() - node.succeeded > 5 then pendingGather = nil return end
        local id = LootObjectID()
        if id and node.id and id ~= node.id then pendingGather = nil return end
        if not id and not node.id then return end
        pendingGather = nil
        local db = addon.QuestieLocations and addon.QuestieLocations.Provider and addon.QuestieLocations.Provider() or LibQuestieDB
        local object = db and db.Object
        local objectID = id or node.id
        local resource = resources[node.kind][objectID]
        local name = node.name or (object and object.name and object.name(objectID)) or (resource and resource.name)
        return SaveObservation(node.kind, name or Gathering.Styles[node.kind].spot, node.position,
            makePosition, false, objectID)
    end

    if not Readable(unit) or unit ~= "player" or not Readable(castGUID) or not castGUID then return end
    local kind = GatheringKind(spellID)
    if not kind then return end
    if event == "UNIT_SPELLCAST_START" or not pendingGather or pendingGather.cast ~= castGUID then
        pendingGather = nil
        local position = playerPosition()
        if not position or not position.mapID or not HasCoordinates(position.x, position.y) then return end
        local id = UnitGUID and ObjectID(UnitGUID("softinteract"))
        local name = id and UnitName and UnitName("softinteract")
        pendingGather = { kind = kind, cast = castGUID, position = position, id = id, name = Readable(name) and name or nil }
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then pendingGather.succeeded = GetTime() end
end

function Gathering.LegColor(previous, nextStop)
    local profession = nextStop.profession or (previous and previous.profession)
    return Gathering.Styles[profession] or Gathering.QuestColor
end

function Gathering.AddDetours(questRoute, nodes, start, visited, now, keepFirst)
    if #questRoute == 0 or #nodes == 0 then return questRoute end
    local router = QuestLoomRouter
    local preserveFirst = keepFirst or router.FindNearbyTurnIn(questRoute, start) == questRoute[1]
    local route, placed = {}, {}
    local previous, remaining, added = start, 120, 0
    for index, target in ipairs(questRoute) do
        if added < 3 and index <= 6 and not router.UrgentTurnIn(target) and not (index == 1 and preserveFirst)
            and not (keepFirst and target.pickupCount and target.pickupCount > 0)
            and previous.continentID and previous.continentID == target.continentID then
            local direct = router.JourneyDistance(previous, target)
            local best, bestExtra, bestDistance
            for _, node in ipairs(nodes) do
                if node.continentID == previous.continentID and not placed[node.nodeKey]
                    and (visited[node.nodeKey] or 0) <= now and (not start.inRegion or start.inRegion(node)) then
                    local distance = router.Distance(previous, node)
                    local extra = math.max(0, router.JourneyDistance(previous, node)
                        + router.JourneyDistance(node, target) - direct)
                    if distance > Gathering.ArrivalDistance and extra <= math.min(55, remaining)
                        and (not bestExtra or extra < bestExtra or (extra == bestExtra and distance < bestDistance)) then
                        best, bestExtra, bestDistance = node, extra, distance
                    end
                end
            end
            if best then
                route[#route + 1] = best
                placed[best.nodeKey] = true
                remaining, added = remaining - bestExtra, added + 1
            end
        end
        route[#route + 1] = target
        previous = router.Exit(target)
    end
    return route
end

if addon.Profiler then Gathering.AddDetours = addon.Profiler.Wrap("Rank gathering detours", Gathering.AddDetours) end
