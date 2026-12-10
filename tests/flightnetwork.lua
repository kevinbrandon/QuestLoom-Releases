local addon = {}
assert(loadfile("FlightNetwork.lua"))("QuestLoom", addon)
local F = addon.FlightNetwork
local function point(mapID, x, y)
    return { mapID = mapID, x = x, y = y, worldX = x * 4000, worldY = y * 4000, continentID = 0 }
end
local function vector(x, y)
    return { GetXY = function() return x, y end }
end
local function node(id, state, x, faction, known)
    return { nodeID = id, name = "Node" .. id, position = vector(x, .2),
        state = state, slotIndex = id - 100, faction = faction, isUndiscovered = not known }
end
local rows = {
    node(101, 0, .1, 1, true), node(102, 1, .5, 1, true),
    node(103, 2, .8, 1, false), node(104, 2, .9, 2, false),
    node(105, 1, .85, 1, true),
}
local now, flying, mapScans, dbScans = 100, false, 0, 0
local player = point(1421, .10, .2)
local function here() return player end
local function refresh() end
local hooks = {}
UnitFactionGroup = function() return "Horde" end
GetTime = function() return now end
UnitOnTaxi = function() return flying end
_G.TakeTaxiNode = function() error("addon tried to fly") end
_G.TaxiRequestEarlyLanding = function() end
hooksecurefunc = function(name, fn) hooks[name] = fn end
C_Map = {GetMapInfo = function(id) return {mapType = id == 1415 and 2 or 3, parentMapID = 1415} end}
C_TaxiMap = {
    GetTaxiNodesForMap = function() mapScans = mapScans + 1 return rows end,
    GetAllTaxiNodes = function(id) assert(id == 1415) return rows end,
}
LibQuestieDB = {}
addon.QuestieLocations = {GetFlightMasters = function()
    dbScans = dbScans + 1
    return {
        { npcID = 77, name = "Near known", mapID = 1421, x = .51, y = .2 },
        { npcID = 78, name = "Potential", mapID = 1421, x = .32, y = .2 },
    }
end}
GetTaxiMapID = function() return 1415 end
TaxiNodeCost = function(slot) return slot * 50 end
GetNumRoutes = function(slot) return slot == 5 and 2 or 1 end
TaxiNodePosition = function(slot) return rows[slot].position:GetXY() end
TaxiGetDestX = function(slot, hop) assert(slot == 5 and hop == 1) return .5 end
TaxiGetDestY = function() return .2 end
local tick
C_Timer = {NewTicker = function(_, callback)
    tick = callback
    return {Cancel = function() tick = nil end}
end}
local store = {}
local selected, result
local observer = {
    selected = function(from, to) selected = {from, to} end,
    finished = function(arrived) result = arrived end,
}
F.Init(store, here, point, refresh, observer)
F.RefreshMaps({[1421] = true})
local initial = F.Snapshot()
F.RefreshMaps({[1421] = true})
assert(initial == F.Snapshot() and mapScans == 2 and dbScans == 1)
assert(initial.nodes[101].known and initial.nodes[103].known == false and not initial.nodes[104])
local candidates = 0
for _, candidate in pairs(initial.nodes) do
    if candidate.source == "QuestieDB" then
        assert(candidate.name == "Potential" and candidate.known == nil)
        candidates = candidates + 1
    end
end
assert(candidates == 1 and not next(initial.edges))
F.OnEvent("TAXIMAP_OPENED")
local snap = F.Snapshot()
assert(snap.version > initial.version and snap.nodes[101].mapID == 1421)
assert(snap.nodes[103].known == false and not snap.nodes[104])
assert(snap.edges[101][102].fare == 100 and snap.edges[101][102].seconds > 80)
assert(not snap.edges[101][102].measured and not snap.edges[102] and not snap.edges[101][103])
assert(snap.edges[101][105].signature == "101,102,105" and snap.edges[101][105].seconds > snap.edges[101][102].seconds)
F.OnEvent("TAXIMAP_CLOSED")
hooks.TakeTaxiNode(2)
assert(selected[1] == 101 and selected[2] == 102 and result == nil)
flying, now = true, 101
assert(tick)()
flying, now, player = false, 163, nil
assert(tick)()
assert(tick and result == nil, "Don't accept or discard a landing until the map position settles")
now, player = 165, point(1421, .5, .2)
tick()
assert(not tick and result == true)
assert(store.edges[101][102].seconds == 62 and store.edges[101][102].measured)
F.Init(store, here, point, refresh, observer)
assert(F.Snapshot().nodes[101].known and F.Snapshot().edges[101][102].seconds == 62)
player = point(1421, .1, .2)
F.OnEvent("TAXIMAP_OPENED")
hooks.TakeTaxiNode(2)
now, flying = 200, true
F.Tick()
hooks.TaxiRequestEarlyLanding()
assert(result == false and not tick, "An early landing request cancels the selected itinerary")
now, flying = 225, false
F.Tick()
assert(store.edges[101][102].seconds == 62, "Early landing must not overwrite a full flight time")
result = nil
hooks.TakeTaxiNode(5)
now, flying = 226, true
F.Tick()
now, flying, player = 291, false, point(1421, .5, .2)
F.Tick()
assert(tick and result == nil)
now = 296
F.Tick()
assert(selected[2] == 105 and result == false and not tick, "Ending at an intermediate node does not confirm arrival")
-- The native hop-slot API works even if the client omits route artwork coordinates.
TaxiGetNodeSlot = function(slot, hop, source) assert(slot == 5 and hop == 1 and not source) return 2 end
TaxiGetDestX, TaxiGetDestY = nil, nil
rows[2].state = 2
F.OnEvent("TAXI_NODE_STATUS_CHANGED")
assert(F.Snapshot().edges[101][105].signature == "101,102,105")
assert(not F.Snapshot().edges[101][102] and F.Snapshot().nodes[102].known,
    "Unreachable at this office removes this connection, not the learned station")
print("Verified taxi-map ownership, native and DB station deduplication, directed fares, multi-hop estimates, landing timing and stale connectivity")

-- Some clients expose only the continent atlas. Retain an undiscovered
-- native station's ownership while enriching its map from a matched NPC.
local fullAtlas = C_TaxiMap.GetTaxiNodesForMap
C_TaxiMap.GetTaxiNodesForMap = function(map)
    if map == 1415 then return fullAtlas() end
end
addon.QuestieLocations.GetFlightMasters = function()
    return { {npcID = 88, name = "Unknown master", mapID = 1421, x = .81, y = .2} }
end
F.Init({}, here, point, refresh)
F.RefreshMaps({[1421] = true})
local enriched = F.Snapshot().nodes[103]
assert(enriched.mapID == 1421 and enriched.x == .81 and enriched.known == false and enriched.source == "taxi")

-- Discovery state and measured tickets can be legible independently of geometry.
local unmapped = node(106, 2, .3, 1, true)
unmapped.position = nil
rows[#rows + 1] = unmapped
rows[2].state = 1
GetNumRoutes = nil
F.Init({}, here, point, refresh)
F.RefreshMaps({[1421] = true})
assert(table.concat(F.LearnedNames(), " "):find("Node106", 1, true))
assert(not F.Snapshot().nodes[106], "Only located stations can participate in routing")
F.OnEvent("TAXIMAP_OPENED")
assert(not F.Snapshot().edges[101][102].seconds)
hooks.TakeTaxiNode(2)
now, flying = 300, true
F.Tick()
now, flying, player = 362, false, point(1421, .5, .2)
F.Tick()
player = point(1421, .1, .2)
F.OnEvent("TAXIMAP_OPENED")
assert(F.Snapshot().edges[101][102].measured and F.Snapshot().edges[101][102].seconds == 62)
