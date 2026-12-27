local QL = {}
assert(loadfile("Router.lua"))("QuestLoom", QL)
assert(loadfile("Hearthstone.lua"))("QuestLoom", QL)
local H = QL.Hearthstone

local function mapPosition(mapID, x, y)
    return { mapID = mapID, x = x, y = y, continentID = mapID == 3 and 2 or 1, worldX = 10000 * x, worldY = 10000 * y }
end
local function at(yards, mapID)
    return mapPosition(mapID or 1, yards / 10000, .5)
end
local store, bind, now, queries, changes = {}, "Current Inn", 100, 0, 0
local carried, cooldownStart, duration, enabled, inCombat = true, 0, 0, 1, false
local current = at(1000)
GetTime = function() return now end
GetBindLocation = function() return bind end
InCombatLockdown = function() return inCombat end
C_Item = { GetItemCount = function(id, includeBank)
    assert(id == 6948 and includeBank == false)
    return carried and 1 or 0
end }
C_Container = { GetItemCooldown = function(id)
    assert(id == 6948)
    queries = queries + 1
    return cooldownStart, duration, enabled
end }
local timers, arrivals = {}, {}
C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
local function reset()
    H.Init(store, function() return current end, mapPosition, function(point)
        changes = changes + 1
        if point then arrivals[#arrivals + 1] = point end
    end)
end
reset()
H.OnEvent("CONFIRM_BINDER", "A different Inn")
assert(#store.inns == 1 and not select(2, H.CurrentBind()), "A prompt records an inn but does not change the bind")
H.OnEvent("CONFIRM_BINDER", bind)
H.OnEvent("HEARTHSTONE_BOUND")
assert(select(2, H.CurrentBind()).worldX == 1000 and changes == 1)
reset()
assert(select(2, H.CurrentBind()).worldX == 1000, "Keep the confirmed landing after reload")
current = at(5000)
local route = { at(1200), at(4200) }
local plan = assert(H.Plan(current, route))
assert(plan.index == 1 and plan.name == bind and plan.via > 18 and plan.savings > 600)
plan = assert(H.Plan(current, { at(4700), at(1200) }))
assert(plan.index == 2, "Recommend at most one use and reserve it for the better leg")
assert(not H.Plan(at(1080), { at(1200) }), "Don't cast when walking is faster")
assert(not H.Plan(current, { at(1200, 3) }), "Do not invent a walking ETA between continents")
cooldownStart, duration = now, 3600
assert(not H.Plan(current, route), "Never assume a fresh Hearthstone cooldown")
now = now + duration
assert(H.Plan(current, route), "Real cooldown becoming ready enables the hint")
enabled = 0
assert(not H.Plan(current, route))
enabled, carried = 1, false
local priorQueries = queries
assert(not H.Plan(current, route) and queries == priorQueries, "A stone in the bank is not usable")
carried, inCombat = true, true
assert(not H.Plan(current, route))
inCombat = false

bind = "New Inn"
assert(not H.Plan(current, route), "Invalidate a stale bind without guessing from the area name")
H.OnEvent("UNIT_SPELLCAST_START", "player", "cast-1", 8690)
H.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "party1", "cast-1", 8690)
H.OnEvent("PLAYER_ENTERING_WORLD")
assert(not select(2, H.CurrentBind()), "An interrupted cast or another player must not teach the bind")
H.OnEvent("UNIT_SPELLCAST_START", "player", "cast-2", 8690)
H.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 8690)
assert(not select(2, H.CurrentBind()) and #timers > 0 and #arrivals == 0, "Wait for the actual landing")
H.OnEvent("PLAYER_ENTERING_WORLD")
assert(#arrivals == 0, "A stale origin during loading cannot consume the landing")
current = at(850, 2)
H.OnEvent("PLAYER_ENTERING_WORLD")
assert(math.abs(select(2, H.CurrentBind()).worldX - 850) < .001 and select(2, H.CurrentBind()).mapID == 2)
H.OnEvent("HEARTHSTONE_BOUND")
assert(not select(2, H.CurrentBind()), "A bind update without a known position clears stale coordinates")
for _, callback in ipairs(timers) do callback() end
assert(#arrivals == 1 and arrivals[1] == current, "Only the player's landing moves the map, once")
current = nil
H.OnEvent("UNIT_SPELLCAST_START", "player", "cast-3", 8690)
H.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", 8690)
H.OnEvent("PLAYER_LEAVING_WORLD")
current = at(800)
timers[#timers]()
assert(#arrivals == 1, "Loading screens suppress the short-trip fallback")
current = nil
H.OnEvent("PLAYER_ENTERING_WORLD")
assert(#arrivals == 1)
current = at(1000)
timers[#timers-2]()
assert(#arrivals == 2 and arrivals[2] == current and not store.bind, "Missing origin permits centering but not learning")
H.OnEvent("UNIT_SPELLCAST_START", "player", "cast-4", 8690)
H.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", 8690)
current = at(1010)
timers[#timers]()
assert(#arrivals == 3 and arrivals[3] == current and not store.bind, "Short same-zone hearth also recenters")

-- Bind on the way, then use it once on the return trip. The starting
-- point itself is not an inn and must never turn into a suggestion.
local inns = {
    { name = "On-route Inn", mapID = 1, x = .14, y = .5, possible = true },
    { name = "Far Inn", mapID = 1, x = .14, y = .7 },
    { name = "Different continent", mapID = 3, x = .14, y = .5 },
}
local circuit = { at(1500), at(5200), at(1400) }
local suggestion = assert(H.SuggestBind(at(100), circuit, inns))
assert(suggestion.inn.name == "On-route Inn" and suggestion.inn.possible and math.abs(suggestion.detour - 5) < .001
    and suggestion.savings > 600 and suggestion.bindIndex == 1 and suggestion.returnIndex == 3)
local function travelWithReturnFlight(from, to)
    if from == circuit[2] and to == circuit[3] then return 20 end
    return QL.Router.TravelSeconds(from, to)
end
assert(not H.SuggestBind(at(100), circuit, inns, travelWithReturnFlight),
    "A fast return flight removes the benefit of changing the bind")
assert(not H.SuggestBind(at(100), { at(1500) }, inns), "No return means no useful rebind")
current = at(1400)
H.OnEvent("CONFIRM_BINDER", "Observed Route Inn")
local observed = assert(H.SuggestBind(at(100), circuit))
assert(observed.inn.name == "Observed Route Inn" and not observed.inn.possible)
current, bind = at(1400), "On-route Inn"
H.OnEvent("CONFIRM_BINDER", bind)
H.OnEvent("HEARTHSTONE_BOUND")
assert(not H.SuggestBind(at(100), circuit, inns), "Do not recommend a place that is already bound")
print("Verified observed inn and hearth landing, cooldown and availability, one travel use, and net savings from rebinding")
