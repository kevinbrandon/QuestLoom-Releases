-- Run with Lua 5.1 outside WoW. Measure temporary heap growth over a fixed
-- batch so collection timing does not dominate comparisons across revisions.
local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("Terrain.lua"))("QuestLoom", addon)
local router, terrain = addon.Router, addon.Terrain
terrain.Init({}, { terrainRouting = true })
router.SetTerrain(terrain)

local function Position(x, y)
    return { continentID = 1, mapID = 1420, worldX = x, worldY = y, x = .4 + x/5000, y = .5 + y/5000 }
end

local function Measure(label, count, run)
    assert(run())
    collectgarbage("collect")
    collectgarbage("stop")
    local heap, started = collectgarbage("count"), os.clock()
    for _ = 1, count do assert(run()) end
    local ms = (os.clock() - started) * 1000 / count
    local growth = (collectgarbage("count") - heap) / count
    collectgarbage("restart")
    print(string.format("%-30s %7.3f ms  %7.1f KiB per call", label, ms, growth))
end

local start, turnIn = Position(0, 0), Position(1200, 400)
for _, count in ipairs({40, 140, 260}) do
    local sites = {}
    for i = 0, count - 1 do
        sites[i+1] = { at = Position(40 + math.floor(i/9)*27, 10 + i%9*29), npcID = 10, index = 1,
            amount = 14, credit = .18, item = true, level = 29, label = "Mob" }
    end
    Measure("Sweep of " .. count .. " sightings", 20, function()
        terrain.BeginPass()
        return router.PlanSpawnSweep(sites, start, nil, 31, 1, false, turnIn, 2400)
    end)
end

router.SetTerrain(nil)
for _, count in ipairs({3, 4, 5}) do
    local stops = {}
    for i = 1, count do
        local stop = Position(i*200, 100*i%300)
        stop.kind, stop.turnInCount, stop.xpTurnIn = "objective", 0, Position(i*300, 25)
        stop.estimate = { xp = 1000 + i*33, workSeconds = 45, killXP = 25 }
        stops[i] = stop
    end
    Measure("XP lookahead for " .. count .. " quests", 100, function()
        return router.PlanXPRoute(stops, start)
    end)
end

-- Recreate merged stops every pass, like the tracker. Keep learned walks
-- and personal gathering sites from one pass to the next.
assert(loadfile("TravelPlanner.lua"))("QuestLoom", addon)
assert(loadfile("Gathering.lua"))("QuestLoom", addon)
router.SetTerrain(terrain)
local function Walks(connected)
    local zone = {continent = 1, order = {}, records = {}}
    local function Segment(a, b)
        local i = #zone.order + 1
        zone.order[i] = i
        zone.records[i] = {a.x,a.y,a.worldX,a.worldY,b.x,b.y,b.worldX,b.worldY,20}
    end
    for row = 0, 14 do
        local width = connected and 54 or 60
        local reverse = connected and row % 2 == 1
        for col = 0, width - 1 do
            local a, b = Position(col*20, row*120), Position(col*20+20, row*120)
            if reverse then Segment(b, a) else Segment(a, b) end
        end
        if connected then
            local x = reverse and 0 or width*20
            for j = 0, 5 do
                local y = row*120 + j*20
                Segment(Position(x, y), Position(x, y+20))
            end
        end
    end
    return zone
end
local network, nodes = {nodes={}, edges={}}, {}
for i = 1, 12 do
    local station = Position(120*i, 120*i)
    station.known, station.mapID = true, i == 1 and 1420 or 1421
    network.nodes[i], network.edges[i] = station, {[i%12+1]={fare=10, seconds=25}}
end
for i = 1, 60 do
    nodes[i] = Position(i*179%1200, i*97%1700)
    nodes[i].nodeKey = i
end
local function Rank()
    terrain.BeginPass()
    local stops, pickups = {}, {}
    for i = 1, 20 do
        local q = Position(i*127%1200, i*213%1700)
        q.turnInCount, q.label = 0, "Quest " .. i
        stops[i] = q
        local p = Position(i*173%1200, i*319%1700)
        p.pickupCount, p.possiblePickupCount, p.turnInCount = 1, 0, 0
        pickups[i] = p
    end
    local route = router.Optimize(stops, start)
    router.AddPickups(route, pickups, start)
    return addon.Gathering.AddDetours(route, nodes, start, {}, 1)
end
local function MeasureRank(label, zone)
    terrain.Init({zones={[1420]=zone}}, { terrainRouting = true })
    router.SetTravelContext(addon.TravelPlanner.BuildContext(network, 1000))
    Measure(label, 5, Rank)
end
MeasureRank("Rank without recorded paths")
MeasureRank("Rank with 15 separate paths", Walks(false))
MeasureRank("Rank with one winding path", Walks(true))

-- Replan after each 16-yard sample, with and without ring-buffer eviction.
for _, count in ipairs({800, 900}) do
    local zone = Walks(false)
    zone.head = 1
    while #zone.order > count do zone.records[table.remove(zone.order)] = nil end
    terrain.Init({zones={[1420]=zone}}, {terrainRouting=true})
    local a, b = Position(200, 120), Position(400, 120)
    assert(terrain.Plan(a,b))
    local i = 0
    terrain.Sample(Position(0, 2000), i, true)
    Measure("Learn and plan at " .. count .. " edges", 20, function()
        i = i + 1
        assert(terrain.Sample(Position(i*16, 2000), i, true))
        return terrain.Plan(a, b, true)
    end)
end

-- Include the real visibility, clustering and collision work, leaving out
-- the client-side cost of drawing textures.
do
    addon.MonsterIcons = {sword=1}
    assert(loadfile("MinimapOverlay.lua"))("QuestLoom", addon)
    assert(loadfile("TrackerMap.lua"))("QuestLoom", addon)
    local function noop() end
    local marker = {SetAlpha=noop, SetPoint=noop, Show=noop}
    addon.SetTrackerGlow = noop
    addon.MinimapOverlay.QuestPin = function() return marker end
    local map = {art={id=1420}, layer={x=0,y=0}, zoom=2, panX=.4, panY=.5,
        GetWidth=function() return 1200 end, GetHeight=function() return 800 end,
        viewport={GetWidth=function() return 600 end, GetHeight=function() return 400 end}}
    local function project(point) return point.x, point.y end
    local sites = {}
    for i=1,64 do
        local point = Position(i*71%1600-800, i*97%1600-800)
        point.questLocation, point.questID, point.npcID = true, 1, 2
        sites[i] = point
    end
    Measure("Pan across 64 quest sites", 300, function()
        map.panX = map.panX + .001
        addon.DrawTrackerSites(map, sites, project, 14, 85)
        return true
    end)
end

-- Measure a full asynchronous search, including all of its slices, across
-- a synthetic ridge. Clear the solved path between runs.
assert(loadfile("GroundPaths.lua"))("QuestLoom", addon)
local task
C_Timer = {After=function(_, run) task = run end}
C_Map = {GetMapInfo=function() return {mapType=3} end}
Enum = {UIMapType={Zone=3}}
local function Project(map, x, y)
    return {mapID=map, x=x, y=y, continentID=1, worldX=-y*128*25/6, worldY=-x*128*25/6}
end
local ridge = {}
for y = 0, 127 do
    local row = ("ff"):rep(8) .. (y < 95 and "fe" or "ff") .. ("ff"):rep(7)
    ridge[#ridge+1] = (y%8 == 0 and "7f" or "") .. row
end
addon.GroundTiles = {[1]={[2080]=table.concat(ridge)}}
local a, b = Project(1420,.2,.2), Project(1420,.8,.2)
local function Ridge(moving)
    terrain.Init({}, {terrainRouting=true}, Project)
    terrain.Plan(a, b, true)
    if moving then
        for i = 1, 3 do terrain.Plan(Project(1420,.2+i/128,.2), b, true) end
    end
    while task do
        local run = task
        task = nil
        run()
    end
    if moving then
        assert(terrain.Plan(Project(1420,.2+3/128,.2), b, true) and not task)
    end
    return terrain.Plan(a, b)
end
Measure("Full ridge search", 5, Ridge)
Measure("Ridge with 3 nearby updates", 3, function() return Ridge(true) end)
