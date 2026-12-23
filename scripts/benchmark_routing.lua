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
    for _ = 1, count do run() end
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
