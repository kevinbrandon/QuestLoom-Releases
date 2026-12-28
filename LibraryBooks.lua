local _, addon = ...
local router = addon.Router
local Books = {WorldMarker = {fallback = "Interface\\Icons\\INV_Misc_Book_09"}}
addon.LibraryBooks = Books

-- Forever library hand-in quest, item, outdoor UI map, percent coordinates, title, local landmark.
-- Cross-checked against https://wowforevertools.com/books and
-- https://www.wowhead.com/forever/guide/library-book-locations-and-rewards
-- Keep both reported copies of Rumi under the same hand-in ID.
local sites, byQuest = {}, {}
local function Site(id, item, map, x, y, title, hint)
    local site = {id=id, item=item, mapID=map, x=x/100, y=y/100, title=title,
        detail=("%.1f, %.1f · %s"):format(x, y, hint)}
    sites[#sites+1] = site
    byQuest[id] = byQuest[id] or {}
    byQuest[id][map] = site
end

Site(79948,215815,1416,48.4,57.6,"Defensive Magics 101","Gallows' Corner · ogre tower")
Site(79949,215816,1417,73.4,65.1,"A Web of Lies: Debunking Myths and Legends","Witherbark Village")
Site(81952,220348,1447,20.7,62.0,"Everyday Etiquette","Haldarr Encampment · crate")
Site(79951,215820,1418,56.8,39.6,"Mummies: A Guide to the Unsavory Undead","Hilltop crypt · climb from 56, 45")
Site(78145,209847,1413,56.3,8.8,"Arcanic Systems Manual","Sludge Fen · oil rig controls")
Site(79097,208800,1413,62.7,36.3,"Baxtan: On Destructive Magics","Ratchet · near Gazlowe")
Site(78143,209846,1413,46.0,36.5,"Secrets of the Dreamers","Wailing Caverns · left of instance portal (cave 52.8, 54.7)")
Site(81956,220353,1419,55.4,32.2,"Conjurer's Codex","Blasted Lands")
Site(84396,228133,1428,29.6,28.2,"Magma or Lava?","Blackrock Mountain · outside Blackrock Depths")
Site(81953,220349,1428,29.0,28.9,"Stonewrought Design","Blackrock Mountain · Forgewright's altar")
Site(78124,209843,1439,59.6,22.2,"Nar'thalas Almanac, Vol. 74","Ruins of Mathystra")
Site(79950,215817,1443,55.1,26.2,"Demons and You","Thunder Axe Fortress · bench")
Site(78147,209849,1431,16.6,28.5,"Crimes Against Anatomy","Enter through the Raven Hill crypt")
Site(79952,215822,1445,57.1,20.9,"RwlRwlRwlRwl!","Witch Hill · murloc camp")
Site(84398,228135,1423,71.8,48.2,"A Study of the Light","Light's Hope Chapel")
Site(84401,228140,1423,31.3,21.0,"Scourge: Undead Menace or Misunderstood?","Table near the Stratholme bridge")
Site(84400,228138,1423,47.3,42.3,"The Knight and the Lady","Eastern Plaguelands · reported location")
Site(79092,203755,1429,65.4,70.1,"Archmage Theocritus' Research Journal","Tower of Azora · midway up")
Site(84397,228134,1448,65.2,3.3,"Northern Kalimdor - A Comprehensive Guide","Timbermaw Hold · bridge")
Site(81951,220347,1444,50.6,15.7,"The Liminal and the Arcane","Disputed location · south of Jademir Lake")
Site(81954,220350,1425,36.0,72.8,"Venomous Journeys","Shadra'Alor")
Site(79091,203754,1455,75.9,10.6,"Archmage Antonidas: The Unabridged Autobiography","Hall of Explorers")
Site(79093,208860,1432,35.6,48.9,"Rumi of Gnomeregan: The Collected Works","Thelsamar inn · upstairs")
Site(78148,209850,1432,77.4,14.0,"Runes of the Sorcerer-Kings","Mo'grosh Stronghold · cave")
Site(79094,207972,1454,38.7,78.4,"The Lessons of Ta'zo","Valley of Spirits · tablet")
Site(81955,220352,1427,37.8,49.4,"A Mind of Metal","The Cauldron · tent")
Site(79096,210177,1421,43.4,41.2,"Ataeric: On Arcane Curiosities","Disputed location · The Sepulcher")
Site(78127,209844,1421,63.5,63.1,"The Dalaran Digest, Vol. 23","Ambermill · northeast bookcase")
Site(78149,209851,1442,74.4,85.7,"Fury of the Land","Grimtotem Post · tent")
Site(79535,213165,1434,41.4,50.9,"Basilisks: Should Petrification be Feared?","Outside Crystalvein Mine")
Site(79953,215824,1435,61.4,22.4,"A Luddite's Guide to Caring for Your Demonic Pet","Fallow Sanctuary · cage")
Site(81947,220345,1435,70.0,51.0,"Sanguine Sorcery","Temple of Atal'Hakkar · roof")
Site(81949,220346,1446,72.7,47.8,"Legends of the Tidesages","Lost Rigger Cove · central building")
Site(79947,215683,1441,34.3,40.1,"Geomancy: The Stone-Cold Truth","Darkcloud Pinnacle · climb from 31, 37")
Site(79095,208185,1420,59.4,52.3,"The Apothecary's Metaphysical Primer","Brill · alchemy shop")
Site(84402,228141,1422,69.4,72.8,"Necromancy 101","Caer Darrow · above Scholomance")
Site(84395,228132,1422,38.3,54.6,"Undead Potatoes","Felstone Field · farmhouse upstairs")
Site(78142,209845,1436,45.4,70.4,"Bewitchments and Glamours","Moonbrook · bookcase")
Site(79093,208860,1436,52.7,53.8,"Rumi of Gnomeregan: The Collected Works","Sentinel Hill inn · alternate copy")
Site(78146,209848,1437,33.6,47.9,"Goaz Scrolls","Whelgar's Excavation · lower urn")
Site(84399,228136,1452,60.7,37.7,"Ka-Boom!","Everlook · alchemy shop")

local targets, position, changed, options
-- Automatic stops only live for the current visit. A manual choice always wins.
local automatic, autoZone
local nearby, nextCheck
local function SelectedMap(id)
    return targets[id] or automatic[id]
end

local function Read(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok and not (issecretvalue and issecretvalue(value)) then return value end
end

local function Collected(site)
    if Read(C_QuestLog.IsQuestFlaggedCompleted, site.id) then return "Turned in" end
    local count = Read(C_Item and C_Item.GetItemCount or GetItemCount, site.item, true)
    if type(count) == "number" and count > 0 then return "Owned" end
end

local function CurrentZone()
    local map = Read(C_Map.GetBestMapForUnit, "player")
    return addon.QuestieLocations and addon.QuestieLocations.RegionMap(map) or map
end

local function MapName(map)
    local info = C_Map.GetMapInfo(map)
    return info and info.name or ("Map " .. map)
end

function Books.SetAlertRange(yards)
    if type(yards) ~= "number" or yards ~= yards then yards = 100 end
    options.bookAlertRange = math.max(0, math.min(500, math.floor(yards / 5 + .5) * 5))
end

-- The sound follows missing books, independent of manual or automatic stops.
function Books.CheckAlerts(player, now)
    if not options or not options.bookAlertSound or options.bookAlertRange == 0 then
        nearby = nil
        return
    end
    if not player or not player.worldX or not player.worldY or now < nextCheck then return end
    nextCheck = now + .5
    if IsInInstance and IsInInstance() then return end
    if not nearby or nearby.mapID ~= player.mapID then
        local zone = addon.QuestieLocations and addon.QuestieLocations.RegionMap(player.mapID) or player.mapID
        nearby = {mapID=player.mapID}
        for _, site in ipairs(sites) do
            if site.mapID == zone then nearby[#nearby+1] = {site=site} end
        end
    end
    local range, play = options.bookAlertRange
    for _, entry in ipairs(nearby) do
        local site = entry.site
        local point = entry.point or position(site.mapID, site.x, site.y)
        if point.worldX and point.worldY and point.continentID == player.continentID then
            entry.point = point
            local distance = (player.worldX-point.worldX)^2 + (player.worldY-point.worldY)^2
            if distance <= range^2 and not entry.inside then
                entry.inside = true
                if not Collected(site) then play = true end
            elseif distance > (range + 15)^2 then
                entry.inside = nil
            end
        end
    end
    if play and _G.PlaySound then
        _G.PlaySound(_G.SOUNDKIT and _G.SOUNDKIT.IG_ABILITY_PAGE_TURN or 836, "SFX")
    end
end

function Books.Init(db, project, refresh)
    if type(db.bookWaypoints) ~= "table" then db.bookWaypoints = {} end
    db.options = db.options or {}
    targets, position, changed, options = db.bookWaypoints, project, refresh, db.options
    nearby, nextCheck = nil, 0
    options.bookAlertSound = options.bookAlertSound == true
    Books.SetAlertRange(options.bookAlertRange)
    automatic, autoZone = {}, nil
    for id, map in pairs(targets) do
        if not (byQuest[id] and byQuest[id][map]) then targets[id] = nil end
    end
end

function Books.Update(turnedIn)
    if not next(targets) and not next(automatic) then return end
    local removed
    local function Prune(picks)
        for id, map in pairs(picks) do
            if id == turnedIn or Collected(byQuest[id][map]) then
                picks[id], removed = nil, true
            end
        end
    end
    Prune(targets)
    Prune(automatic)
    if removed then changed(false) end
    return removed
end

local function PartyRoute()
    return addon.PartyPlan and (addon.PartyPlan.Current() or addon.PartyPlan.ControlsLocked())
end

-- All outdoor copies share the same library hand-in quest and item.
function Books.ItemID(id)
    local copies = byQuest[id]
    if copies then
        local _, site = next(copies)
        return site.item
    end
end

function Books.Selected(id)
    return targets and SelectedMap(id) ~= nil and not PartyRoute()
end

function Books.List(onlySelected, query)
    local search = query and query:lower():match("^%s*(.-)%s*$") or ""
    local zone = CurrentZone()
    local list, seen, owned, selected, available = {}, {}, 0, 0, 0
    for _, site in ipairs(sites) do
        local map = SelectedMap(site.id)
        local status = Collected(site)
        if not seen[site.id] then
            seen[site.id] = true
            if status then owned = owned + 1 end
            if map then selected = selected + 1 end
        end
        if site.mapID == zone and not status and not map then available = available + 1 end
        local name = MapName(site.mapID)
        if (not onlySelected or map == site.mapID) and (search == "" or name:lower():find(search,1,true)
            or site.title:lower():find(search,1,true) or site.detail:lower():find(search,1,true)) then
            list[#list+1] = {site=site, zone=name, here=site.mapID == zone, status=status,
                automatic=automatic[site.id] == site.mapID,
                action=map == site.mapID and "Remove" or map and "Move here" or "Add"}
        end
    end
    table.sort(list, function(a,b)
        if a.here ~= b.here then return a.here end
        if a.zone ~= b.zone then return a.zone < b.zone end
        return a.site.title < b.site.title
    end)
    return list, owned, selected, available
end

function Books.Toggle(site)
    if SelectedMap(site.id) == site.mapID then return Books.Remove(site.id) end
    if Collected(site) then return end
    targets[site.id], automatic[site.id] = site.mapID, nil
    changed(true)
end

local function AddMissing(zone, picks)
    local added = false
    for _, site in ipairs(sites) do
        if site.mapID == zone and not SelectedMap(site.id) and not Collected(site) then
            picks[site.id], added = zone, true
        end
    end
    return added
end

function Books.AddZone()
    if AddMissing(CurrentZone(), targets) then changed(true) end
end

function Books.AutoEnabled()
    return options.autoBookWaypoints == true
end

function Books.SyncZone()
    local zone
    if Books.AutoEnabled() then
        zone = CurrentZone()
        if not zone then return end
    end
    -- Repeated area events must not restore a skipped or cleared book.
    if zone == autoZone then return end
    local removed = next(automatic) ~= nil
    automatic, autoZone = {}, zone
    local added = zone and AddMissing(zone, automatic)
    -- A zone change must never resume a paused route.
    if added or removed then changed(false) end
end

function Books.SetAuto(enabled)
    options.autoBookWaypoints = enabled == true
    Books.SyncZone()
end

function Books.Remove(id)
    if not SelectedMap(id) then return end
    targets[id], automatic[id] = nil, nil
    changed(false)
end

function Books.Clear()
    if not next(targets) and not next(automatic) then return end
    for id in pairs(targets) do targets[id] = nil end
    automatic = {}
    changed(false)
end

function Books.Insert(route, start, dungeon, focus, skipped)
    if not next(targets) and not next(automatic) then return end
    if not start or dungeon or focus or IsInInstance and IsInInstance() then return end
    if PartyRoute() then return end
    local first = router.PersonalStopStart(route, start)
    for _, site in ipairs(sites) do
        if SelectedMap(site.id) == site.mapID and not (skipped and skipped[site.id])
            and (not start.inRegion or start.inRegion(site)) then
            local stop = position(site.mapID, site.x, site.y)
            stop.kind, stop.bookID, stop.detail = "book", site.id, site.detail
            stop.label, stop.title, stop.mapName = site.title, site.title, MapName(site.mapID)
            stop.questIDs, stop.questNames = {}, {site.title}
            stop.turnInCount, stop.pickupCount, stop.possiblePickupCount = 0, 0, 0
            -- Bound the cost of a long book list. The chosen legs still use normal terrain trails.
            router.InsertPersonalStop(route, start, stop, first, router.Distance)
        end
    end
end
