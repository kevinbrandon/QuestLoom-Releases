-- luacheck: read globals C_TaxiMap GetTaxiMapID TaxiNodeCost GetNumRoutes TaxiGetNodeSlot TaxiNodePosition TaxiGetDestX TaxiGetDestY NumTaxiNodes TaxiNodeName TaxiNodeGetType
local _, addon = ...
local Network = {}
addon.FlightNetwork = Network

local storage, playerPosition, mapPosition, changed
local taxiObserver
local snapshot, candidates, scanned, dbScanned, continents, office, journey
local version, hooked = 0, false
local rideTicker

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    return Readable(value) and type(value) == "number" and value > -math.huge and value < math.huge
end

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b = pcall(fn, ...)
    if ok and Readable(a) and Readable(b) then return a, b end
end

local function Coordinates(x, y)
    return Number(x) and Number(y) and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (x > 0 or y > 0)
end

local function Invalidate()
    version, snapshot = version + 1, nil
end

local function Signal()
    Invalidate()
    if changed then changed() end
end

local function Distance(a, b)
    if a and b and Number(a.continentID) and a.continentID == b.continentID
        and Number(a.worldX) and Number(a.worldY) and Number(b.worldX) and Number(b.worldY) then
        return math.sqrt((a.worldX - b.worldX)^2 + (a.worldY - b.worldY)^2)
    end
end

local function Remember(id, name, mapID, x, y, quality, known)
    if not Number(id) or id <= 0 or not Readable(name) or type(name) ~= "string" or name == "" then return end
    local old = storage.nodes[id]
    if type(old) ~= "table" then old = { id = id } end
    if known == nil then known = old.known end
    if not Coordinates(x, y) or (old.quality or 0) > quality then
        mapID, x, y, quality = old.mapID, old.x, old.y, old.quality
    end
    -- Ownership is useful even when this client cannot locate the node on a map.
    if not Number(mapID) or mapID <= 0 or not Coordinates(x, y) then
        mapID, x, y, quality = nil, nil, nil, nil
    end
    if old.name ~= name or old.mapID ~= mapID or old.x ~= x or old.y ~= y
        or old.quality ~= quality or old.known ~= known then
        storage.nodes[id] = { id = id, name = name, mapID = mapID, x = x, y = y, quality = quality, known = known }
        Invalidate()
    end
end

local function XY(row)
    if row.position and Readable(row.position) then return Call(row.position.GetXY, row.position) end
end

local function ScanNative(mapID)
    local rows = Call(C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap, mapID)
    if type(rows) ~= "table" or #rows == 0 then return end
    local faction = Call(UnitFactionGroup, "player")
    local info = Call(C_Map and C_Map.GetMapInfo, mapID)
    local quality = info and info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2) and 1 or 2
    for _, row in ipairs(rows) do
        if Readable(row.faction) and (row.faction == 0 or row.faction == (faction == "Horde" and 1 or faction == "Alliance" and 2))
            and Readable(row.isUndiscovered) and type(row.isUndiscovered) == "boolean" then
            local x, y = XY(row)
            Remember(row.nodeID, row.name, mapID, x, y, quality, not row.isUndiscovered)
        end
    end
    return true
end

local function ContinentMap(mapID)
    if not Number(mapID) then return end
    if continents[mapID] ~= nil then return continents[mapID] or nil end
    local map = mapID
    for _ = 1, 8 do
        local info = Call(C_Map and C_Map.GetMapInfo, map)
        if not info then return end
        if info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2) then
            continents[mapID] = map
            return map
        end
        map = info.parentMapID
        if not Number(map) or map <= 0 then break end
    end
    continents[mapID] = false
end

local function RefreshNative(mapID, now)
    if mapID and (not scanned[mapID] or now >= scanned[mapID]) then
        scanned[mapID] = ScanNative(mapID) and math.huge or now + 60
    end
end

local function DbReady()
    dbScanned = {}
    Signal()
end

function Network.RefreshMaps(maps)
    if not storage or type(maps) ~= "table" then return end
    local needed, now = {}, GetTime()
    for mapID in pairs(maps) do
        if Number(mapID) and mapID > 0 then
            RefreshNative(mapID, now)
            RefreshNative(ContinentMap(mapID), now)
            if not dbScanned[mapID] then needed[mapID] = true end
        end
    end
    local db = addon.QuestieLocations
    if next(needed) and db and db.GetFlightMasters and (LibQuestieDB or _G.ForeverDBAPI) then
        local sites = db.GetFlightMasters(needed, DbReady)
        if sites then
            for mapID in pairs(needed) do dbScanned[mapID] = true end
            for _, site in ipairs(sites) do
                local id = string.format("npc:%d:%d:%.4f:%.4f", site.npcID, site.mapID, site.x, site.y)
                if not candidates[id] then candidates[id] = site Invalidate() end
            end
        end
    end
end

local function NodePoint(id, raw, source)
    if type(raw) ~= "table" or not Number(raw.mapID) or not Coordinates(raw.x, raw.y) then return end
    local point = mapPosition(raw.mapID, raw.x, raw.y)
    if not point or not Distance(point, point) then return end
    point.id, point.name, point.source, point.known = id, raw.name, source, raw.known
    return point
end

function Network.LearnedNames()
    local names = {}
    for _, node in pairs(storage and storage.nodes or {}) do
        if type(node) == "table" and node.known == true and type(node.name) == "string" then
            names[#names + 1] = node.name
        end
    end
    table.sort(names)
    return names
end

function Network.Snapshot()
    if snapshot then return snapshot end
    local nodes, native = {}, {}
    for id, row in pairs(storage and storage.nodes or {}) do
        local point = NodePoint(id, row, "taxi")
        if point then nodes[id] = point native[#native + 1] = point end
    end
    local matches = {}
    for id, site in pairs(candidates or {}) do
        local point = NodePoint(id, site, addon.QuestieLocations.Source or "QuestieDB")
        if point then
            local best, shortest
            for _, node in ipairs(native) do
                local yards = Distance(node, point)
                if yards and yards <= 80 and (not shortest or yards < shortest) then
                    best, shortest = node, yards
                end
            end
            if not best then
                nodes[id] = point
            elseif storage.nodes[best.id].quality == 1 then
                -- A continent marker alone won't be found by a zone-indexed
                -- search. Keep its native identity and use the local NPC site.
                local previous = matches[best.id]
                if not previous or shortest < previous.distance then
                    point.id, point.name, point.source, point.known = best.id, best.name, best.source, best.known
                    matches[best.id] = { point = point, distance = shortest }
                end
            end
        end
    end
    for id, match in pairs(matches) do nodes[id] = match.point end
    snapshot = { version = version, nodes = nodes, edges = storage and storage.edges or {} }
    return snapshot
end

local function TaxiMapID()
    local map = Call(GetTaxiMapID)
    if Number(map) and map > 0 then return map end
    local point = playerPosition()
    return ContinentMap(point and point.mapID)
end

local function LegacyRows(mapID)
    -- TaxiNodePosition uses the taxi artwork's coordinate space. Use those
    -- coordinates only to identify route hops, never to make a world waypoint.
    local atlas = Call(C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap, mapID)
    local count = Call(NumTaxiNodes)
    if type(atlas) ~= "table" or not Number(count) then return end
    local names, rows = {}, {}
    for _, node in ipairs(atlas) do
        if Readable(node.name) and type(node.name) == "string" then
            if names[node.name] == nil then names[node.name] = node else names[node.name] = false end
        end
    end
    local states = { CURRENT = 0, REACHABLE = 1, UNREACHABLE = 2 }
    for slot = 1, count do
        local node = names[Call(TaxiNodeName, slot)]
        local state = states[Call(TaxiNodeGetType, slot)]
        if node and state then
            rows[#rows + 1] = { nodeID = node.nodeID, name = node.name, position = node.position, state = state, slotIndex = slot }
        end
    end
    return rows
end

local function Key(x, y)
    if Coordinates(x, y) then return string.format("%.5f:%.5f", x, y) end
end

local function Itinerary(origin, slot, destination, slots, chart)
    local count = Call(GetNumRoutes, slot)
    if not Number(count) or count < 1 or count > 100 then return end
    local route = { origin }
    for i = 1, count - 1 do
        local hop = Call(TaxiGetNodeSlot, slot, i, false)
        local id = slots[hop]
        if not id then
            local key = Key(Call(TaxiGetDestX, slot, i), Call(TaxiGetDestY, slot, i))
            id = key and chart[key]
        end
        if not id then return end
        route[#route + 1] = id
    end
    route[#route + 1] = destination
    return route
end

local function Estimate(route, nodes)
    local yards = 0
    for i = 2, #route do
        local length = Distance(nodes[route[i-1]], nodes[route[i]])
        if not length then return end
        yards = yards + length
    end
    -- Conservative effective speed accounts for aerial curves between stops.
    return 12 + yards / 18 + (#route - 2) * 5
end

local function ReadOffice()
    office = nil
    local mapID = TaxiMapID()
    if not mapID then return end
    local rows = Call(C_TaxiMap and C_TaxiMap.GetAllTaxiNodes, mapID)
    if type(rows) ~= "table" or #rows == 0 then rows = LegacyRows(mapID) end
    if type(rows) ~= "table" then return end
    local origin, destinations, chart, slots = nil, {}, {}, {}
    for _, row in ipairs(rows) do
        local id, slot, state = row.nodeID, row.slotIndex, row.state
        if Number(id) and id > 0 and Number(slot) and slot > 0 and Number(state)
            and Readable(row.isMapLayerTransition) and not row.isMapLayerTransition then
            local x, y = XY(row)
            if state == 0 or state == 1 then Remember(id, row.name, mapID, x, y, 1, true) end
            slots[slot] = id
            local key = Key(Call(TaxiNodePosition, slot))
            if key then chart[key] = id end
            if state == 0 then
                origin = id
                local point = playerPosition()
                if point then Remember(id, row.name, point.mapID, point.x, point.y, 3, true) end
            elseif state == 1 and Readable(row.useSpecialIcon) and not row.useSpecialIcon then
                destinations[slot] = id
            end
        end
    end
    if not origin then return end
    local old = type(storage.edges[origin]) == "table" and storage.edges[origin] or {}
    local edges = {}
    local nodes = Network.Snapshot().nodes
    for slot, id in pairs(destinations) do
        local fare = Call(TaxiNodeCost, slot)
        local itinerary = Itinerary(origin, slot, id, slots, chart)
        local signature = itinerary and table.concat(itinerary, ",")
        if Number(fare) and fare >= 0 and nodes[id] then
            local prev = old[id]
            local seconds, measured
            -- Some clients expose the two endpoints but no route geometry.
            -- A timed ride still applies when the same ticket is offered again.
            if type(prev) == "table" and prev.measured and Number(prev.seconds) and prev.signature == signature then
                seconds, measured = prev.seconds, true
            elseif itinerary then seconds = Estimate(itinerary, nodes) end
            edges[id] = { fare = fare, seconds = seconds, measured = measured or false, signature = signature }
        end
    end
    storage.edges[origin] = edges
    office = { id = origin, slots = destinations }
    Signal()
end

local function EndJourney(arrived)
    local finished = journey
    journey = nil
    if rideTicker then rideTicker:Cancel() end
    rideTicker = nil
    if finished and arrived ~= nil and taxiObserver then taxiObserver.finished(arrived) end
end

local function Chosen(slot)
    if not office or (office.closedAt and GetTime() - office.closedAt > 1) then return end
    local target = Number(slot) and office.slots[slot]
    if target and storage.edges[office.id][target] then
        EndJourney(false)
        journey = { from = office.id, to = target, selected = GetTime() }
        if taxiObserver then taxiObserver.selected(office.id, target) end
        if C_Timer and C_Timer.NewTicker then rideTicker = C_Timer.NewTicker(1, Network.Tick) end
    end
end

function Network.Tick()
    if not journey then return end
    local now = GetTime()
    local riding = Call(UnitOnTaxi, "player")
    if riding then
        journey.departed = journey.departed or now
    elseif journey.departed and riding == false then
        journey.arriving = journey.arriving or now
        local seconds = journey.arriving - journey.departed
        local dest = Network.Snapshot().nodes[journey.to]
        local distance = Distance(playerPosition(), dest)
        local arrived = distance ~= nil and distance <= 120
        -- The taxi flag can clear before the position settles on the landing map.
        if not arrived and now - journey.arriving < 5 then return end
        local edge = storage.edges[journey.from] and storage.edges[journey.from][journey.to]
        if edge and seconds >= 3 and seconds < 3600 and arrived then
            edge.seconds, edge.measured = seconds, true
            Signal()
        end
        EndJourney(arrived)
    elseif not journey.departed and now - journey.selected > 15 then EndJourney(false)
    elseif journey.departed and now - journey.departed > 3600 then EndJourney(false) end
end

function Network.Init(store, player, toWorld, callback, observer)
    storage, playerPosition, mapPosition, changed = store, player, toWorld, callback
    taxiObserver = observer
    if type(store.nodes) ~= "table" then store.nodes = {} end
    if type(store.edges) ~= "table" then store.edges = {} end
    EndJourney()
    scanned, dbScanned, candidates, continents, office = {}, {}, {}, {}, nil
    Invalidate()
    if not hooked and hooksecurefunc and type(_G.TakeTaxiNode) == "function" then
        hooked = pcall(hooksecurefunc, "TakeTaxiNode", Chosen)
        if type(_G.TaxiRequestEarlyLanding) == "function" then
            pcall(hooksecurefunc, "TaxiRequestEarlyLanding", function() EndJourney(false) end)
        end
    end
end

function Network.OnEvent(event)
    if not storage then return end
    if event == "TAXIMAP_OPENED" then
        ReadOffice()
    elseif event == "TAXI_NODE_STATUS_CHANGED" then
        scanned = {}
        if office and not office.closedAt then ReadOffice() else Signal() end
    elseif event == "TAXIMAP_CLOSED" then
        if office then office.closedAt = GetTime() end
    elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then
        EndJourney(false)
        office, scanned = nil, {}
    end
end
