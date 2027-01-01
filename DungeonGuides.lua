local _, addon = ...
-- Level bands follow Wowhead's Forever dungeon table. Coordinates mark
-- the approach on the zone map, never a synthetic QuestieDB floor ID.
-- See docs/ARCHITECTURE.md for data sources and coverage.
local guides = {}
addon.DungeonGuides = guides

local function Guide(levels, zone, mapID, x, y, approach, strategy, drops)
    return { levels = levels, zone = zone, mapID = mapID, x = x, y = y,
        approach = approach, strategy = strategy, drops = drops }
end

local function Drop(id, name, boss)
    return { id = id, name = name, source = "From " .. boss }
end

guides.blackfathomdeeps = Guide("24–32", "Ashenvale", 1440, 14.5, 14.2,
    "Swim beneath the ruins at the Zoram Strand and follow the tunnel up.",
    "Interrupt Kelris and dispel Sleep. At the shrine, light one brazier at a time and clear its wave before the next.",
    {Drop(1155, "Rod of the Sleepwalker", "Twilight Lord Kelris"), Drop(6909, "Strike of the Hydra", "Aku'mai")})
guides.blackrockdepths = Guide("52–60", "Searing Gorge", 1427, 34.8, 85.3,
    "Enter Blackrock Mountain and take the chains down toward the quarry.",
    "Agree on an arena or Emperor run first. In the Lyceum, escort the torch carriers to the braziers before the packs respawn.",
    {Drop(11816, "Angerforge's Battle Axe", "General Angerforge"), Drop(11684, "Ironfoe", "Emperor Dagran Thaurissan")})
guides.blackrockspire = Guide("55–60", "Searing Gorge", 1427, 34.8, 85.3,
    "Climb inside Blackrock Mountain to the balcony. Lower 55–60, Upper 58–60.",
    "Clear patrols before pulling Wyrmthalak. In Upper Spire, separate Drakkisath from his guards and kill the guards first.",
    {Drop(13143, "Mark of the Dragon Lord", "Overlord Wyrmthalak"), Drop(12602, "Draconian Deflector", "General Drakkisath")})
guides.deadmines = Guide("18–23", "Westfall", 1436, 42.5, 71.7,
    "Take the mine tunnels beneath Moonbrook to the portal.",
    "Clear the deck before VanCleef. Mark the first guards and save crowd control for the reinforcements during the fight.",
    {Drop(5196, "Smite's Reaver", "Mr. Smite"), Drop(5191, "Cruel Barb", "Edwin VanCleef")})
guides.diremaul = Guide("58–60", "Feralas", 1444, 59.2, 45.1,
    "Head through the ruins to the courtyard and agree on East, West or North.",
    "For a North tribute run, bypass the guards and keep Cho'Rush alive. In West, clear the elementals around every pylon.",
    {Drop(18520, "Barbarous Blade", "King Gordok"), Drop(18375, "Bracers of the Eclipse", "Prince Tortheldrin")})
guides.gnomeregan = Guide("29–38", "Dun Morogh", 1426, 24.3, 39.8,
    "Take the lift down into the city. Keep pets close around ledges.",
    "Kill alarm bots before they call for help. Assign a runner to shut off active bomb dispensers during Thermaplugg.",
    {Drop(9450, "Gnomebot Operating Boots", "Crowd Pummeler 9-60"), Drop(9458, "Thermaplugg's Central Core", "Mekgineer Thermaplugg")})
guides.maraudon = Guide("45–57", "Desolace", 1443, 29.1, 62.5,
    "Follow the colored crystals in the caves. Orange and Purple 45–53, inner falls 48–57.",
    "Keep the party together on the descent to the falls. Clear the shore before Rotgrip and leave room for knockbacks at the Princess.",
    {Drop(17730, "Gatorbite Axe", "Rotgrip"), Drop(17728, "Albino Crocscale Boots", "Rotgrip")})
guides.ragefirechasm = Guide("13–18", "Orgrimmar", 1454, 52.6, 49,
    "Descend into the Cleft of Shadow below the city.",
    "Pull shamans around corners and interrupt their heals. Fight Taragaman with solid ground behind you to avoid a knock into lava.",
    {Drop(14145, "Cursed Felblade", "Taragaman the Hungerer"), Drop(14150, "Robe of Evocation", "Jergosh the Invoker")})
guides.razorfendowns = Guide("40–50", "The Barrens", 1413, 49, 93.9,
    "Follow the eastern thorn tunnels near the Great Lift.",
    "Rest before starting the spiral. Keep ranged players together at Amnennar so the tank can collect incoming frost spectres.",
    {Drop(10772, "Glutton's Cleaver", "Glutton"), Drop(10762, "Robes of the Lich", "Amnennar the Coldbringer")})
guides.razorfenkraul = Guide("30–40", "The Barrens", 1413, 42.9, 90.2,
    "Enter the western thorn maze near the Great Lift.",
    "Pull packs back along cleared paths and destroy healing wards. Control Ramtusk's guards before focusing him.",
    {Drop(6687, "Corpsemaker", "Overlord Ramtusk"), Drop(6693, "Agamaggan's Clutch", "Charlga Razorflank")})
guides.scarletmonastery = Guide("28–45", "Tirisfal Glades", 1420, 82.6, 33.8,
    "Graveyard 28–38, Library 29–39, Armory 32–42, Cathedral 35–45.",
    "Back away from Herod's Whirlwind. Clear the entire cathedral before Mograine and reserve interrupts for Whitemane's heals.",
    {Drop(7717, "Ravager", "Herod"), Drop(7720, "Whitemane's Chapeau", "High Inquisitor Whitemane")})
guides.scholomance = Guide("58–60", "Western Plaguelands", 1422, 69.7, 73.2,
    "Enter the ruined school on Caer Darrow island.",
    "Clear the rooms around the study before Gandling. If teleported, kill the undead in your room to get back to the group.",
    {Drop(14528, "Rattlecage Buckler", "Rattlegore"), Drop(13937, "Headmaster's Charge", "Darkmaster Gandling")})
guides.shadowfangkeep = Guide("22–30", "Silverpine Forest", 1421, 44.8, 67.8,
    "Climb the road above Pyrewood Village. Free a prisoner to open the courtyard.",
    "Clear the stairs to Arugal. Use the pillars to break line of sight when he teleports and interrupt his casts.",
    {Drop(6321, "Silverlaine's Family Seal", "Baron Silverlaine"), Drop(6324, "Robes of Arugal", "Archmage Arugal")})
guides.stockade = Guide("22–30", "Stormwind City", 1453, 52.4, 70,
    "Take the prison stairs by the canal. Both featured items come from a rare spawn.",
    "Pull each cell into a cleared hallway and slow fleeing prisoners. Check the side rooms for Bruegal Ironknuckle.",
    {Drop(2941, "Prison Shank", "Bruegal Ironknuckle"), Drop(2942, "Iron Knuckles", "Bruegal Ironknuckle")})
guides.stratholme = Guide("58–60", "Eastern Plaguelands", 1423, 26.5, 10.4,
    "The pin marks the main gate. The service entrance is east at 41.5, 17.7.",
    "On the undead side, clear the acolytes inside all three ziggurats. Regroup and drink before entering the slaughterhouse square.",
    {Drop(13348, "Demonshear", "Balnazzar"), Drop(13340, "Cape of the Black Baron", "Baron Rivendare")})
guides.sunkentemple = Guide("50–60", "Swamp of Sorrows", 1435, 69.9, 53.5,
    "Swim down inside the temple in the Pool of Tears and follow the stairs.",
    "Clear the balcony before heading for Jammal'an. Keep his mind-controlled allies disabled and pull dragonkin away from patrols.",
    {Drop(10806, "Vestments of the Atal'ai Prophet", "Jammal'an the Prophet"), Drop(272026, "Ysera's Tear", "Shade of Eranikus")})
guides.uldaman = Guide("42–52", "Badlands", 1418, 44.6, 12.1,
    "Enter the northern dig site. The back entrance is at 65.2, 43.5.",
    "Save the staff pieces for Ironaya's chamber. Assign one player to pick up awakened constructs at Archaedas.",
    {Drop(9407, "Stoneweaver Leggings", "Ironaya"), Drop(9413, "The Rockpounder", "Archaedas")})
guides.wailingcaverns = Guide("15–25", "The Barrens", 1413, 46, 36.5,
    "Look for the skull-shaped cave above the oasis southwest of the Crossroads.",
    "Interrupt heals and dispel Sleep. Defeat all four Fanglords, then return to the entrance to escort the Disciple of Naralex.",
    {Drop(6465, "Robe of the Moccasin", "Lord Cobrahn"), Drop(6463, "Deep Fathom Ring", "Mutanus the Devourer")})
guides.zulfarrak = Guide("44–54", "Tanaris", 1446, 38.7, 20.1,
    "Follow the northwest canyon to the troll city.",
    "Rest before freeing the prisoners. Hold the top of the pyramid during the waves and let stragglers come up to the group.",
    {Drop(9467, "Gahz'rilla Fang", "Gahz'rilla"), Drop(9476, "Big Bad Pauldrons", "Chief Ukorz Sandscalp")})

guides.alcazprison = Guide("48–53", "Dustwallow Marsh", 1445, 75.3, 14.1,
    "Cross to Alcaz Island and look downstairs in the main building.",
    "Watch Overseer Wrex's patrol. Clear the central chamber and all three adjoining rooms before engaging him or the survivors will join.",
    {Drop(276732, "Alcaz Willcrusher", "Overseer Wrex"), Drop(276744, "Zarla's Snack Pouch", "Blazeroar")})
guides.blackmawhold = Guide("55–60", "Azshara", 1447, 38.6, 33.2,
    "Find the furbolg tunnel in the north toward Winterspring.",
    "Stagger kills on Swarming Imps so their bursts do not overlap. Keep ranged players clear of Bonesnout's Stomp.",
    {Drop(280065, "Behemoth Bones", "Blackmaw Behemoth"), Drop(280074, "Scalding Flamehoof", "Varrox Bleakhoof")})
guides.cityofdalaran = Guide("28–33", "Alterac Mountains", 1416, 8.5, 59.2,
    "Check the Dalaran access chain before traveling to the lake shore.",
    "Prepare a damage school other than Arcane. Assign an interrupt for Mana Burn on the Mana Phantoms to protect the healer.",
    {Drop(273044, "Violet Sorcerer's Robes", "Arcanic Enigma"), Drop(273051, "Violet Sorcerer's Mantle", "Shade of the Archmage")})
guides.drownedcity = Guide("35–40", "Stranglethorn Vale", 1434, 21.2, 27.8,
    "Dive off the west coast and regroup at the underwater entrance.",
    "Bring poison removal. Reserve an interrupt for Fear and keep a cleared path behind you in case it lands.",
    {Drop(274601, "Harpoon of Command", "Var'Taka"), Drop(274611, "Robe of the Drowned", "Primeval Elemental")})
guides.excavationsitewetlands = Guide("24–29", "Wetlands", 1437, 47.8, 56.2,
    "Take the uphill path near Thelgen Rock to the excavation.",
    "Pull raptors in small groups to limit bleeds. Mark Shadetooth's companions and keep one controlled while killing the other.",
    {Drop(273025, "Raptorclaw Greaves", "Shadetooth"), Drop(273029, "Golemsight Long Gun", "Relic Guardian")})
guides.hallofthanes = Guide("13–18", "Ironforge", 1455, 27.6, 47.8,
    "Turn left past Magni and follow the webbed passage beneath the throne room.",
    "Interrupt Faldrim's Mind Blast. Move as soon as a bomb targets your position and clear the room before pulling Durgen.",
    {Drop(270228, "Golemheart Stave", "Plunder"), Drop(270256, "Durgen's Crescent Axe", "Durgen Dirgehammer")})
guides.kroldokstronghold = Guide("40–45", "Riverglades", 2548, 37.5, 37.3,
    "Look for the cave west of the fortress gate.",
    "Step away from Zarmok's Rending Whirl. Control or kill Mugg's two centurions before turning to the boss.",
    {Drop(274998, "Shadowlight Athame", "Twilight Commander Zarmok"), Drop(275007, "Mugg's Jabber", "Overlord Mugg")})
guides.ruinsoflordaeron = Guide("15–20", "Undercity", 1458, 72.4, 11.4,
    "Stay above ground in the ruins. The coordinates use the Undercity map.",
    "Clear the courtyard before taking the narrow stairs. Save a stun or interrupt for Drain Life on the Abandoned.",
    {Drop(271204, "Meathook Slicer", "The Baron"), Drop(271213, "Mirror of Rath'mael", "Rath'mael")})
guides.shapersterrace = Guide("58–60", "Un'Goro Crater", 1449, 48, 6,
    "Climb the hill above Marshal's Refuge to the titan facility.",
    "Collect crystals by color. Finish each station's encounter before activating another and regroup for Nanaya after all four.",
    {Drop(280029, "Cinderedge Crescent", "Cinder or Vitrix"), Drop(280023, "Nanaya's Control Spire", "Nanaya")})

local function Number(n)
    return (not issecretvalue or not issecretvalue(n)) and type(n) == "number" and math.abs(n) < math.huge
end

function addon.DungeonByInstance(instance)
    if instance and addon.DungeonTiles then
        for key, zone in pairs(addon.DungeonTiles) do
            if zone.instance == instance then return key, zone end
        end
    end
end

-- A native UI map can have a different origin and scale than our floor.
-- Only accept it after conversion back to the matching instance's yards.
local function NativePosition(unit)
    local id = C_Map.GetBestMapForUnit(unit)
    if not Number(id) or id <= 0 then return end
    local point = C_Map.GetPlayerMapPosition(id, unit)
    if (issecretvalue and issecretvalue(point)) or not point then return end
    local x, y = point:GetXY()
    if not Number(x) or not Number(y) or (x == 0 and y == 0) then return end
    local instance, world = C_Map.GetWorldPosFromMapPos(id, point)
    if not Number(instance) or (issecretvalue and issecretvalue(world)) or not world then return end
    local north, west = world:GetXY()
    return north, west, nil, instance
end

function addon.DungeonPosition(unit, zone)
    local ok, north, west, height, instance
    if UnitPosition then ok, north, west, height, instance = pcall(UnitPosition, unit) end
    if not ok or not Number(instance) or not Number(north) or not Number(west) or (north == 0 and west == 0) then
        if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos)
            or (not zone and not (addon.QuestieLocations.CurrentDungeon and addon.QuestieLocations.CurrentDungeon())) then return end
        ok, north, west, height, instance = pcall(NativePosition, unit)
    end
    if not ok or not Number(instance) or not Number(north) or not Number(west)
        or (north == 0 and west == 0) then return end
    local key
    if not zone then key, zone = addon.DungeonByInstance(instance) end
    if not zone or instance ~= zone.instance then return end
    local x, y = (zone.west-west)/zone.width, (zone.north-north)/zone.height
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        return x, y, Number(height) and math.floor(height) or nil, key
    end
end

-- Use the client's own art and crop partial tiles at the right/bottom.
-- The same small texture pool serves every page, even while loot arrives.
function addon.MapArt(id)
    local layers = C_Map.GetMapArtLayers(id)
    local layer = layers and layers[1]
    if not layer then return end
    local w, h, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
    if not (w > 0 and h > 0 and tw > 0 and th > 0) then return end
    local cols, rows = math.ceil(w / tw), math.ceil(h / th)
    if cols * rows > 64 then return end
    local files = C_Map.GetMapArtLayerTextures(id, 1)
    if not files or #files < cols * rows then return end
    return {id=id, files=files, cols=cols, rows=rows, w=w, h=h, tw=tw, th=th}
end

function addon.DrawMapTiles(map, tiles, art, scale, scaleY)
    scaleY = scaleY or scale
    map:SetSize(art.w * scale, art.h * scaleY)
    for index = 1, art.cols * art.rows do
        local tile = tiles[index] or map:CreateTexture(nil, "BACKGROUND")
        tiles[index] = tile
        local x = ((index - 1) % art.cols) * art.tw
        local y = math.floor((index - 1) / art.cols) * art.th
        local w, h = math.min(art.tw, art.w - x), math.min(art.th, art.h - y)
        tile:SetPoint("TOPLEFT", map, "TOPLEFT", x * scale, -y * scaleY)
        tile:SetSize(w * scale, h * scaleY)
        if tiles.art ~= art then
            tile:SetTexture(art.files[index])
            tile:SetTexCoord(0, w / art.tw, 0, h / art.th)
            tile:Show()
        end
    end
    tiles.art = art
    for i = art.cols * art.rows + 1, #tiles do tiles[i]:Hide() end
end

-- Classic references are world coordinates, while provider coordinates are
-- relative to a specific native map. Never place either on the entrance map.
local function CreatureSites(art, key, unit)
    local points, zone = {}, art.dungeon
    if zone then
        local source = addon.DungeonSpawns
        if unit.kind == 2 then source = addon.DungeonChests end
        local db = source and source[zone.instance]
        local pairsText = db and db[unit.id]
        if pairsText then
            for n, w in pairsText:gmatch("(-?%d+),(-?%d+)") do
                local x, y = (zone.west-tonumber(w))/zone.width, (zone.north-tonumber(n))/zone.height
                if x >= 0 and x <= 1 and y >= 0 and y <= 1 then points[#points+1] = {x=x, y=y} end
            end
        end
    else
        for _, point in ipairs(addon.QuestieLocations.GearSpawns(unit.kind or 1, unit.id, nil, key)) do
            if point.mapID == art.id then points[#points+1] = point end
        end
    end
    return points
end

addon.DungeonCreatureSites = CreatureSites

-- Both maps use the same boss classification and coordinate conversion.
-- Keep object and NPC IDs distinct, even when their numbers coincide.
function addon.DungeonMapSites(art, key, provider, units)
    local zone = art.dungeon or addon.DungeonTiles and addon.DungeonTiles[key]
    local instance = zone and zone.instance
    local bosses = provider and provider.dungeonEncounters and provider.dungeonEncounters[instance]
    local encounter, sites = {}, {}
    for _, boss in ipairs(bosses or {}) do
        for _, id in ipairs(boss.n or {}) do encounter[id] = true end
    end
    local function Add(kind, id, unit)
        local chest = kind == 2
        local entity = provider and (chest and provider.Object or not chest and provider.Npc)
        local names = chest and addon.DungeonChestNames or addon.DungeonCreatureNames
        local name = entity and entity.name and entity.name(id) or names and names[id]
        local boss = not chest and (encounter[id] or addon.DungeonBosses and addon.DungeonBosses[id]
            or provider and provider.bossItems and provider.bossItems[id] or entity and entity.rank and entity.rank(id)==3)
        unit = unit or {kind=kind, id=id, key=(chest and "object:" or "npc:")..id,
            name=name or (chest and "Chest " or "Creature ")..id, searchLoot=true, questItems={}}
        for _, point in ipairs(CreatureSites(art, key, unit)) do
            sites[#sites+1] = {x=point.x, y=point.y, unit=unit, label=unit.name, chest=chest,
                npcID=not chest and id or nil, boss=not not boss}
        end
    end
    if art.dungeon then
        local function Collect(kind, sources)
            local ids = {}
            for id in pairs(sources and sources[instance] or {}) do ids[#ids+1] = id end
            table.sort(ids)
            for _, id in ipairs(ids) do Add(kind, id) end
        end
        Collect(1, addon.DungeonSpawns)
        Collect(2, addon.DungeonChests)
    else
        for _, unit in ipairs(units or {}) do Add(unit.kind, unit.id, unit) end
    end
    return sites
end

local function SiteLabel(site)
    return (site.boss and "Boss" or site.chest and "Chest" or "Creature") .. " · " .. site.label
end

-- Keep one hit target per small patch of screen. Preserve all distinct
-- sources in the picker, including alternate spawns at exactly the same spot.
local function GuideGroups(sites, w, h)
    local grid, groups = {}, {}
    local stride = math.ceil(w/13)+3
    for pass=1,3 do
        for _, site in ipairs(sites) do
            if (site.boss and 1 or site.chest and 2 or 3) == pass then
                local x, y = site.x*w, site.y*h
                local cell = math.floor(y/13)*stride + math.floor(x/13)
                local group
                for row=cell-stride,cell+stride,stride do
                    for column=row-1,row+1 do
                        local near = grid[column]
                        if near and math.abs(x-near.x)<13 and math.abs(y-near.y)<13 then group = near break end
                    end
                    if group then break end
                end
                if not group then
                    group = {x=x, y=y, seen={}}
                    grid[cell], groups[#groups+1] = group, group
                end
                if not group.seen[site.unit.key] then
                    group[#group+1], group.seen[site.unit.key] = site, true
                end
            end
        end
    end
    return groups
end

local function GuidePin(map)
    local pin = CreateFrame("Frame", nil, map)
    pin:SetFrameLevel(map:GetFrameLevel()+2)
    pin:SetSize(13,13)
    pin:EnableMouse(false)
    if pin.EnableMouseMotion then pin:EnableMouseMotion(true) end
    pin.icon = pin:CreateTexture(nil,"ARTWORK")
    pin.icon:SetPoint("CENTER")
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText(SiteLabel(self.point[1]))
        for i=2,#self.point do GameTooltip:AddLine(SiteLabel(self.point[i]), .9,.9,.9) end
        GameTooltip:AddLine("Possible spawn · Click for details", .6,.9,1)
        GameTooltip:Show()
    end)
    local function Leave(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    pin:SetScript("OnLeave", Leave)
    pin:SetScript("OnHide", Leave)
    return pin
end

local function DrawGuideSites(map, key, entrance)
    local art, w, h = map.art, map:GetWidth(), map:GetHeight()
    local pins, used = map.sitePins, 0
    if entrance then
        for _, pin in ipairs(pins) do pin:Hide() end
        return
    end
    local provider = addon.QuestieLocations.Provider()
    if map.siteArt ~= art or map.siteProvider ~= provider or map.siteUnits ~= map.viewport.units then
        map.siteArt, map.siteProvider, map.siteUnits = art, provider, map.viewport.units
        map.sites = addon.DungeonMapSites(art, key, provider, map.siteUnits)
        map.groups = nil
    end
    if not map.groups or map.siteWidth ~= w or map.siteHeight ~= h then
        map.groups = GuideGroups(map.sites, w, h)
        map.siteWidth, map.siteHeight = w, h
    end
    local left, top, width, height = addon.TrackerViewportBounds(map)
    for _, group in ipairs(map.groups) do
        if group.x >= left and group.x <= left+width and group.y >= top and group.y <= top+height then
            used = used+1
            local pin = pins[used] or GuidePin(map)
            pins[used] = pin
            if pin.point ~= group then
                if GameTooltip:IsOwned(pin) then GameTooltip:Hide() end
                pin.point = group
                local site, icon = group[1], pin.icon
                local size = site.boss and 16 or site.chest and 13 or 7
                icon:SetSize(size,size)
                icon:SetTexture(site.boss and "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
                    or site.chest and "Interface\\Icons\\INV_Box_01" or "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                if site.boss or site.chest then icon:SetVertexColor(1,1,1)
                else icon:SetVertexColor(1,.24,.18) end
                pin:SetPoint("CENTER", map, "TOPLEFT", group.x, -group.y)
            end
            pin:Show()
        end
    end
    for i=used+1,#pins do pins[i]:Hide() end
end

function addon.CreateDungeonMap(parent, options)
    local pages, page, selected, currentMap, key = {}, 1
    local entrance = {}
    local held, hovered, cache, pins = nil, nil, {}, {}
    local function DrawGuild(map)
        local enabled = options and options.showGuildLocations == true
        if not enabled and not map.showGuild then return end
        if map.guildDungeon ~= key or map.guildPage ~= map.homeArt or enabled ~= map.showGuild then
            map.guildRefresh, map.guildDungeon, map.guildPage = nil, key, map.homeArt
            map.guildEntrance = map.homeArt.id == entrance.mapID
        end
        map.showGuild = enabled
        map.unitOccupancy = map.unitOccupancy or {}
        map.unitOccupancy.count = 0
        addon.DrawGuildPins(map, map.unitOccupancy)
    end
    local function Sites(art, unit)
        if not unit or art.id == selected.mapID then return end
        cache[art] = cache[art] or {}
        local id = unit.key or unit.id
        if not cache[art][id] then cache[art][id] = CreatureSites(art, key, unit) end
        return cache[art][id]
    end
    local function Draw(map)
        local art, w, h = map.art, map:GetWidth(), map:GetHeight()
        DrawGuild(map)
        if art.dungeon then
            addon.DrawDungeonRooms(map, art.dungeon)
        elseif map.interior.zone then
            for i = 1, map.interior.used do map.interior[i]:Hide() end
            map.interior.zone, map.interior.used = nil, 0
        end
        DrawGuideSites(map, key, map.homeArt.id == entrance.mapID)
        local pin = map.entrance
        if map.homeArt.id == entrance.mapID then
            local x, y = map:Project(entrance)
            pin:SetShown(x ~= nil)
            if x then pin:SetPoint("CENTER", map, "TOPLEFT", x*w, -y*h) end
            for _, dot in ipairs(pins) do dot:Hide() end
            return
        end
        pin:Hide()
        local used = 0
        local function Mark(unit, preview)
            local sites = Sites(art, unit)
            if not sites then return end
            for _, point in ipairs(sites) do
                if used >= 192 then break end
                used = used + 1
                local dot = pins[used]
                if not dot then
                    dot = CreateFrame("Frame", nil, map)
                    dot:SetSize(10, 10)
                    dot:EnableMouse(false)
                    dot.core = dot:CreateTexture(nil, "OVERLAY")
                    dot.core:SetAllPoints()
                    dot.core:SetTexture("Interface\\WorldMap\\WorldMapPartyIcon")
                    pins[used] = dot
                end
                local r, g, b = preview and .15 or 1, preview and .95 or .67, preview and 1 or .1
                if not dot.questGlow or dot.expanded ~= map.viewport.expanded then
                    dot.expanded = map.viewport.expanded
                    addon.SetTrackerGlow(dot, true, dot.expanded and 16 or 11)
                end
                dot.questGlow:SetVertexColor(r, g, b, .95)
                dot.core:SetVertexColor(r, g, b)
                dot:SetPoint("CENTER", map, "TOPLEFT", point.x*w, -point.y*h)
                dot:Show()
            end
        end
        if held ~= hovered then Mark(held, false) end
        Mark(hovered, true)
        for i = used + 1, #pins do pins[i]:Hide() end
    end
    local map = addon.CreateRouteMap(parent, Draw, nil, entrance)
    local view = map.viewport
    -- Keep the guide live without replacing the zoom and drag update scripts.
    local clock, elapsed = CreateFrame("Frame", nil, view), 0
    clock:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 and map.art then elapsed = 0 DrawGuild(map) end
    end)
    -- Keep the entrance above the fading detail layer at every zoom.
    map.entrance = CreateFrame("Frame", nil, map)
    map.entrance:SetFrameLevel(map:GetFrameLevel() + 2)
    map.entrance:EnableMouse(false)
    map.entrance:SetSize(18, 18)
    local icon = map.entrance:CreateTexture(nil, "OVERLAY")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\WorldMap\\WorldMapPartyIcon")
    local bg = view:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(.02, .025, .025, 1)
    view.canvas, view.pins, map.sitePins = map, pins, {}
    function map.pickSite(group)
        local floor = map.art
        local function Pick(site)
            if view:IsShown() and map.art == floor then view.inspect(site) end
        end
        if #group == 1 then Pick(group[1]) return end
        MenuUtil.CreateContextMenu(view, function(_, menu)
            menu:CreateTitle("Possible spawns")
            for _, site in ipairs(group) do
                menu:CreateButton(SiteLabel(site) .. " (#" .. site.unit.id .. ")", function() Pick(site) end)
            end
        end)
    end

    local function Caption()
        local art, unit = pages[page], hovered or held
        if art.id == selected.mapID then
            view.caption:SetText(map.entranceGuide and "Zoom in on the entrance" or "Entrance map")
            return
        end
        local label = "Dungeon map"
        if unit then
            local count = #Sites(art, unit)
            label = count == 0 and "No mapped sites" or (art.dungeon and "Classic" or "Recorded") .. " ×" .. count
        end
        view.caption:SetText(label .. (unit and (" · " .. unit.name) or ""))
    end
    local function ShowPage(focus)
        local art = pages[page]
        map:Fit(art, math.min(view.maxWidth/art.w, view.maxHeight/art.h), focus)
        Caption()
    end
    local returnFocus
    function map.changeFloor(enter)
        if enter then
            returnFocus = {zoom=map.zoom, x=(map.panX+.5)/map.zoom, y=(map.panY+.5)/map.zoom}
            page = 2
            ShowPage()
        else
            page = 1
            ShowPage(returnFocus)
            returnFocus = nil
        end
    end
    function view:Display(id, guide, playerMap, width, height, units)
        local refreshed = self.units ~= units
        self.units = units
        local changed = selected ~= guide or playerMap ~= currentMap
        local resized = width ~= self.maxWidth or height ~= self.maxHeight
        self.maxWidth, self.maxHeight = width, height
        if changed then
            key, selected, currentMap, pages, page = id, guide, playerMap, {}, 1
            entrance.mapID, entrance.x, entrance.y = guide.mapID, guide.x/100, guide.y/100
            cache, held, hovered = {}, nil, nil
            local function Add(native)
                local ok, art = pcall(addon.MapArt, native)
                if ok and art then pages[#pages+1] = art end
            end
            Add(guide.mapID)
            local zone = addon.DungeonTiles and addon.DungeonTiles[key]
            if zone then
                -- Probe the client textures before offering the interior.
                page = #pages + 1
                pages[page] = {dungeon=zone, w=zone.width, h=zone.height, cols=0, rows=0}
                ShowPage()
                if map.interior.used == 0 and not map.terrain.loaded then pages[page] = nil end
                page = 1
            end
            for _, native in ipairs(addon.QuestieLocations.DungeonMaps(key)) do
                if native ~= guide.mapID then Add(native) end
            end
            map.entranceGuide = #pages > 1 and pages[1].id == guide.mapID and guide or nil
        end
        if not pages[page] then self:Hide() return end
        if changed or not self:IsShown() then
            page, returnFocus = 1, nil
            ShowPage({zoom=1, x=.5, y=.5})
        elseif resized then ShowPage()
        elseif refreshed then Draw(map) end
        self:Show()
        return self:GetHeight(), #pages > 1
    end
    function view.NextPage()
        returnFocus = nil
        page = page % #pages + 1
        ShowPage()
    end
    function view.HasSites(unit)
        return pages[page] and #(Sites(pages[page], unit) or {}) > 0
    end
    function view.SetSources(_, open, hover, clicked, remembered)
        -- A retained preview redraws on this floor without overriding Next map.
        local preview = hover or remembered or nil
        if held == open and hovered == preview and not clicked and (not hover or view.HasSites(hover)) then return end
        -- The first loot row opens automatically after the scan. Only
        -- deliberate browsing should take the player off the entrance map.
        local focus = hover or (open == clicked and open)
        held, hovered = open, preview
        if not pages[page] then return end
        if focus and #(Sites(pages[page], focus) or {}) == 0 then
            for i, art in ipairs(pages) do
                if #(Sites(art, focus) or {}) > 0 then page = i ShowPage() return end
            end
        end
        Draw(map)
        Caption()
    end
    return view
end
