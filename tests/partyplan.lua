-- Independent clients share only the addon packets emitted through the game API.
local people = {
    { first = "Adel", last = "River", guid = "Test-GUID-1" },
    { first = "Bela", last = "Vale", guid = "Test-GUID-2" },
    { first = "Bela", last = "Hill", guid = "Test-GUID-3" },
}
local clients, packets = {}, {}
local now, leader, instance = 100, 1, false

local function Position(map, x, y)
    if map == 1413 then
        -- Approximate the Barrens in yards, preserving the 3:2 zone aspect.
        return { mapID = map, x = x, y = y, continentID = 1, worldX = x * 10133, worldY = y * 6756 }
    end
    return { mapID = map, x = x, y = y, continentID = map == 900 and 2 or 1, worldX = x * 2000, worldY = y * 2000 }
end

local function Stop(id, kind, x, map)
    local stop = Position(map or 9000, x, .2)
    stop.questID, stop.kind, stop.title = id, kind, "Test quest " .. id
    stop.questIDs = { id }
    return stop
end

local function Client(index, prerequisites)
    local client = { options = {}, dirty = false, route = {}, requests = {}, objectives = {}, history = {},
        start = Position(9000, .1, .2), level = 20, questLevels = {} }
    local env, addon = setmetatable({}, { __index = _G }), {}
    env._G = env
    local units = { player = index }
    -- Unit tokens have different orders on each client. One surname shares a first name with another player.
    local slot = 1
    for offset = 2, 1, -1 do
        units["party" .. slot] = (index + offset - 1) % #people + 1
        slot = slot + 1
    end
    env.GetTime = function() return now end
    env.GetServerTime = function() return now end
    env.date = os.date
    env.LE_PARTY_CATEGORY_HOME, env.LE_PARTY_CATEGORY_INSTANCE = 1, 2
    env.IsInGroup = function(category) return not client.solo and (category ~= 2 or instance) end
    env.IsInRaid = function() return false end
    env.GetNumSubgroupMembers = function() return #people - 1 end
    env.UnitLevel = function() return client.level end
    env.UnitGUID = function(unit) return units[unit] and people[units[unit]].guid end
    env.UnitIsConnected = function(unit)
        local person = people[units[unit]]
        if person and not person.unknown then return not person.offline end
    end
    env.UnitFullName = function(unit)
        local person = people[units[unit]]
        return person.first, person.last
    end
    env.UnitIsGroupLeader = function(unit, category)
        assert(category == (instance and 2 or 1))
        return units[unit] == leader
    end
    env.Ambiguate = function(name) return name:gsub("%-TestRealm$", "") end
    env.C_Map = { GetMapInfo = function(map) return { name = "Zone " .. map } end }
    env.C_QuestLog = {
        GetTitleForQuestID = function(id) return id ~= 104 and ("Test quest " .. id) or client.loadedTitle end,
        RequestLoadQuestByID = function(id) client.requests[id] = (client.requests[id] or 0) + 1 end,
        GetQuestObjectives = function(id) return client.objectives[id] end,
        GetQuestDifficultyLevel = function(id) return client.questLevels[id] end,
        GetTrivialRange = function() return 6 end,
    }
    if prerequisites then
        env.LibQuestieDB = {
            RequireContract = function() return true end,
            flavor = { name = "Forever" },
            Support = { Get = function() return { private = { areaIdToUiMapId = "return {}" } } end },
            Quest = { GetAll = function(id, fields)
                local quest = prerequisites[id] or {}
                return { quest[fields[1]], quest[fields[2]] }
            end },
        }
    end
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix) client.prefix = prefix return 0 end,
        AreOutgoingAddonChatMessagesRestricted = function() return true end,
        SendAddonMessage = function(prefix, message, channel)
            assert(prefix == client.prefix and #message <= 255)
            assert(channel == (instance and "INSTANCE_CHAT" or "PARTY"))
            if client.sendResult then return client.sendResult end
            local name = people[index].first .. " " .. people[index].last
            packets[#packets + 1] = { prefix, message, channel, name .. "-TestRealm", index = index }
            return 0
        end,
    }
    env.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function(_, _, callback) client.event = callback end }
    end
    for _, file in ipairs({ "Router.lua", "QuestieLocations.lua", "Gathering.lua", "ProfessionKnowledge.lua",
        "PartyQuestChat.lua", "PartyPlan.lua", "PartyWaypoints.lua", "PartyJokes.lua" }) do
        setfenv(assert(loadfile(file)), env)("QuestLoom", addon)
    end
    addon.Tracker = client
    client.addon, client.env = addon, env
    client.plan = addon.PartyPlan
    client.router = addon.Router
    client.locations = addon.QuestieLocations
    addon.ShowCopyableReport = function(title, report, onClear)
        client.reportTitle, client.report, client.clear = title, report, onClear
    end
    client.plan.Init(client.options, Position, function() client.dirty = true end, function()
        client.settingsChanges = (client.settingsChanges or 0) + 1
    end, function() return client.dungeon, client.areas end, client.history)
    client.plan.SetActive(true)
    return client
end

local function Render(client)
    local priorities = {}
    for _, stop in ipairs(client.route) do
        if stop.kind ~= "pickup" then priorities[stop.questID] = stop else stop.pickups = { stop } end
    end
    client.routeLock = client.lock
    client.plan.Apply(client.route, priorities, client.start, client.lock)
    client.dirty = false
end

local function Deliver()
    local outgoing = packets
    packets = {}
    for _, packet in ipairs(outgoing) do
        for _, client in ipairs(clients) do client.event(nil, "CHAT_MSG_ADDON", unpack(packet)) end
    end
    for _, client in ipairs(clients) do if client.dirty then Render(client) end end
    return outgoing
end

local function Step(seconds)
    now = now + seconds
    for _, client in ipairs(clients) do client.plan.Tick() end
    return Deliver()
end

local function SetEnabled(client, enabled)
    client.options.partyRoute = enabled
    client.plan.SettingsChanged()
    Render(client)
end

local function Find(client, id, kind)
    for _, stop in ipairs(client.plan.Current() or {}) do
        if stop.questID == id and (kind == nil or stop.kind == kind) then return stop end
    end
end

local function CheckOrder(left, right)
    left, right = assert(left.plan.Current()), assert(right.plan.Current())
    assert(#left == #right)
    for index, stop in ipairs(left) do
        local other = right[index]
        assert(stop.questID == other.questID and stop.kind == other.kind and stop.x == other.x and stop.y == other.y)
        assert(stop.partyMembers == other.partyMembers)
        assert((stop.partyColor == nil) == (other.partyColor == nil))
        if stop.partyColor then assert(table.concat(stop.partyColor, ",") == table.concat(other.partyColor, ",")) end
    end
end

do
    local before = now
    local a, b, c = Client(1), Client(2), Client(3)
    clients = {a, b, c}
    for i, client in ipairs(clients) do
        client.route = {Stop(100+i, "objective", .1*i)}
        client.pings = 0
        client.pins = client.addon.PartyWaypoints
        client.pins.Init(function(map, x, y, site)
            local pin = Position(map, x, y)
            pin.label, pin.mapIcon, pin.mapDetail = site.label, site.icon, site.detail
            return pin
        end, function(list, fresh)
            client.list = list
            if fresh then client.pings = client.pings + 1 end
        end)
        SetEnabled(client, true)
    end
    Step(2)
    Step(2)
    assert(b.plan.CanCollaborate() and b.plan.ControlsLocked())
    do
        local plan, sent, secret = b.plan.Current(), #packets, {}
        local map, x = 9001, .4
        local api = b.env.C_Map
        api.GetBestMapForUnit = function(unit)
            assert(b.env.UnitGUID(unit) == people[leader].guid)
            return map
        end
        api.GetPlayerMapPosition = function()
            return {GetXY=function() return x, .2 end}
        end
        b.env.issecretvalue = function(value) return value == secret end
        assert(not a.plan.JoinWaypoint(a.start))
        local point = assert(b.plan.JoinWaypoint(b.start))
        assert(point.title == "Join Adel River" and point.mapID == 9001 and point.distance == 600)
        map = 900
        assert(not b.plan.JoinWaypoint(b.start), "Cannot guide across continents")
        map, x = 9000, secret
        assert(not b.plan.JoinWaypoint(b.start), "Restricted coordinates cannot leave a stale waypoint")
        assert(#packets == sent and plan == b.plan.Current() and b.pings == 0 and a.pings == 0)
        api.GetBestMapForUnit, api.GetPlayerMapPosition, b.env.issecretvalue = nil, nil, nil
    end
    do
        local zone = {instance=389}
        for _, client in ipairs(clients) do
            setfenv(assert(loadfile("DungeonRun.lua")), client.env)("QuestLoom", client.addon)
            client.addon.DungeonTiles = {ragefirechasm=zone}
            client.addon.DungeonRun.Enter({},"ragefirechasm")
        end
        b.addon.DungeonPosition = function(unit) if unit=="player" then return .3,.7 end end
        b.addon.DungeonRun.Tick()
        assert(#Deliver()==1)
        assert(math.abs(a.addon.DungeonRun.Position("party2",zone)-.3)<.0001)
        assert(math.abs(c.addon.DungeonRun.Position("party1",zone)-.3)<.0001)
        assert(not a.addon.DungeonRun.Position("party1",zone))
    end
    local trainer = Position(9000, .51, .42)
    trainer.label, trainer.mapIcon, trainer.mapDetail = "Mage Trainer", 1234, "Magic Quarter"
    assert(b.pins.Add(trainer) and b.pins.Add(Position(9000,.3,.4)) and #packets == 1)
    assert(c.pins.Add(Position(9000,.7,.4)) and #packets == 2)
    local requests = Deliver()
    local snapshots = Deliver()
    for _, client in ipairs(clients) do
        assert(#client.list == 2 and client.pings == 2)
        local pin = client.list[2]
        assert(pin.label == trainer.label and pin.mapIcon == trainer.mapIcon and pin.ownerName == "Bela Vale")
    end
    packets = snapshots
    Deliver()
    packets = requests
    Deliver()
    assert(#packets == 0 and b.pings == 2, "Replayed messages cannot place or ping twice")
    local id = b.list[1].pinID
    b.pins.Edit(b.list[1], Position(9000,.21,.45))
    Deliver()
    Deliver()
    assert(c.list[1].pinID == id and c.list[1].x == .21 and c.pings == 2)
    b.pins.Edit(b.list[2])
    Deliver()
    Deliver()
    b.pins.Add(trainer)
    assert(#packets == 1, "Removing your own new pin immediately refunds the cooldown")
    Deliver()
    Deliver()
    now = now + 3.99
    c.pins.Add(Position(9000,.56,.42))
    assert(#packets == 0)
    now = now + .01
    c.pins.Add(Position(9000,.56,.42))
    Deliver()
    Deliver()
    assert(#c.list == 3 and c.pings == 4)
    assert(b.plan.RequestStrategies({"xp","region","items"}))
    Deliver()
    Step(2)
    for _, client in ipairs(clients) do
        local settings = client.plan.RouteOptions(client.options)
        assert(table.concat(client.router.Strategies(settings), ",") == "xp,region,items")
        assert(not client.options.partyQuestSort and not client.options.sortThen)
    end
    assert(b.plan.RequestDestination(Find(b, 101), Position(9000,.61,.42)))
    Deliver()
    Step(2)
    assert(math.abs(Find(c, 101).x-.61)<.001)
    b.pins.Edit(b.list[1], Position(9000,.32,.45))
    b.plan.RequestStrategies({"gold"})
    a.lock = {party={}}
    Render(a)
    Deliver()
    Step(2)
    assert(a.list[1].x == .56 and a.plan.RouteOptions(a.options).partyQuestSort == "xp")
    assert(not b.plan.CanCollaborate() and not b.plan.RequestStrategies({"distance"}))
    b.pins.Edit(b.list[1])
    assert(#packets == 0 and not b.pins.CanDelete(b.list[1]))
    a.pins.Edit(a.list[1],Position(9000,.52,.45))
    Deliver()
    assert(b.list[1].x == .52)
    trainer.label = string.rep("A",44)
    trainer.mapIcon = "Interface\\Icons\\INV_Misc_Book_01"
    trainer.x = .59
    b.pins.Add(trainer)
    Deliver()
    local fragments = Deliver()
    assert(#fragments > 1 and b.list[1].x == .59 and b.list[1].mapIcon == trainer.mapIcon)
    b.pins.Edit(b.list[1])
    Deliver()
    Deliver()
    assert(#a.list == 3)
    for _, client in ipairs(clients) do
        assert(loadfile("DungeonOverlay.lua"))("QuestLoom", client.addon)
        client.addon.DungeonByInstance = function(idValue) if idValue==389 then return "ragefirechasm" end end
    end
    local floorPin = b.addon.DungeonOverlay.MakePin
    b.pins.Add(floorPin(389,.35,.62,{label="Taragaman"}))
    Deliver()
    Deliver()
    assert(c.list[1].dungeonInstance==389 and not c.list[1].mapID and c.list[1].label=="Taragaman")
    assert(not b.addon.DungeonOverlay.CanMove(b.list[1]) and a.addon.DungeonOverlay.CanMove(a.list[1]))
    a.pins.Edit(a.list[1],Position(389,.1,.1))
    assert(a.list[1].x==.35, "A UI map ID cannot replace a dungeon coordinate")
    a.pins.Edit(a.list[1],floorPin(389,.44,.7))
    Deliver()
    assert(c.list[1].x==.44)
    b.pins.Edit(b.list[1])
    Deliver()
    Deliver()
    assert(#a.list==3)
    SetEnabled(a,false)
    Deliver()
    assert(#a.list == 0 and #b.list == 0 and a.plan.RouteOptions(a.options) == a.options)
    clients, packets, now = {}, {}, before
    print("Verified shared pins, cooldowns, fragments, leader lock, objective edits and temporary party strategies")
end

local alpha, beta, gamma = Client(1), Client(2), Client(3)
clients = { alpha, beta, gamma }
alpha.route = { Stop(101, "objective", .18), Stop(102, "turnIn", .36), Stop(109, "possiblePickup", .13) }
beta.route = { Stop(101, "objective", .183), Stop(103, "objective", .24), Stop(108, "turnIn", .14, 900) }
gamma.route = { Stop(104, "pickup", .28) }
alpha.route[1].npcID, beta.route[1].npcID = 555, 556
alpha.route[2].turnInGiver = "1:123"
alpha.route[2].floorNumber, alpha.route[2].floorSite = "lower", "crypt"
alpha.route[2].floorHeight, alpha.route[2].floorHint = 105, "Downstairs"
alpha.route[2].elevation, alpha.route[2].elevationMap, alpha.route[2].elevationEstimated = 106, 0, true
alpha.options.partyQuestSort, alpha.options.partyNearbyOnly, alpha.options.partyNearbyRange = "xp", true, 2000
alpha.options.stickToRoads, alpha.options.terrainRouting, alpha.options.trackerMapStops = true, false, 25
alpha.options.ignoreGreenPriority = true
alpha.options.vendorRouting, alpha.options.gatheringDetours, alpha.options.includeDungeonQuests = true, true, false
alpha.options.gatheringTypes, alpha.options.recipeProfessions = { ore = true }, { [185] = true }
alpha.dungeon, alpha.areas = "shadowfangkeep", { [9000] = true, shadowfangkeep = true }
beta.options.partyNearbyRange = 250
assert(#Step(3) == 0 and not alpha.prefix and not alpha.plan.Current(), "Sharing is off by default")

SetEnabled(alpha, true)
assert(#Step(3) == 0 and not alpha.plan.Current(), "Keep solo routing while peers have not opted in")
SetEnabled(beta, true)
SetEnabled(gamma, true)
local proposals = Step(2)
assert(#proposals == 2 and proposals[1][2]:sub(1, 1) == "Q", "The party channel can work with the general chat flag set")
assert(not proposals[1][2]:find("Bela", 1, true) and not proposals[1][2]:find("Test%-GUID"))
local shared = Step(2)
assert(#shared == 2 and shared[1][2]:sub(1, 1) == "P" and shared[2][2]:sub(1, 1) == "S")
CheckOrder(alpha, beta)
CheckOrder(beta, gamma)
assert(#alpha.plan.Current() == 4)
assert(Find(alpha, 101).npcID == 555 and Find(alpha, 102).turnInGiver == "1:123")
local crypt = Find(alpha, 102)
assert(crypt.floorNumber == "lower" and crypt.floorSite == "crypt" and crypt.floorHint == "Downstairs"
    and crypt.floorHeight == 105 and crypt.elevation == 106 and crypt.elevationMap == 0 and crypt.elevationEstimated)
assert(not Find(beta, 102).floorNumber and not Find(beta, 102).elevation, "Party floor data stays local")
assert(not Find(beta, 101).npcID, "Do not reuse a farming enemy from a different party waypoint")
assert(Find(alpha, 101).partyMembers == "Adel River, Bela Vale" and not Find(alpha, 101).partyColor)
assert(Find(alpha, 103).partyMembers == "Bela Vale" and Find(alpha, 103).partyColor)
local contributors = Find(alpha, 101).partyMemberDetails
local status, coordinator = beta.plan.Status()
assert(#contributors == 2 and contributors[2].guid == people[2].guid and contributors[2].color == Find(alpha, 103).partyColor)
assert(status == "Plan led by" and coordinator.guid == people[1].guid and coordinator.name == contributors[1].name)
assert(not Find(alpha, 103).partyForYou and #Find(alpha, 103).questIDs == 0)
assert(Find(beta, 103).partyForYou and Find(beta, 103).questIDs[1] == 103)
assert(Find(beta, 104).kind == "pickup" and Find(beta, 104).pickupCount == 1 and not Find(beta, 104).pickups)
assert(Find(gamma, 104).pickups[1].questID == 104)
assert(not Find(alpha, 108) and not Find(alpha, 109), "Other continents and speculative pickups stay out")
local synced = assert(beta.plan.LeaderOptions())
assert(beta.plan.ControlsLocked() and gamma.plan.ControlsLocked() and not alpha.plan.ControlsLocked())
assert(synced.partyQuestSort == "xp" and synced.partyNearbyOnly and synced.partyNearbyRange == 2000)
assert(synced.stickToRoads and synced.terrainRouting == false and synced.trackerMapStops == nil)
assert(synced.ignoreGreenPriority and beta.options.ignoreGreenPriority == nil)
assert(synced.vendorRouting and synced.gatheringDetours and not synced.includeDungeonQuests)
assert(synced.gatheringTypes.ore and not synced.gatheringTypes.herb and synced.recipeProfessions[185])
assert(synced.dungeonFocus == "shadowfangkeep" and synced.areas[9000] and synced.areas.shadowfangkeep)
assert(beta.options.partyNearbyRange == 250 and beta.options.stickToRoads == nil)
local forged = shared[2][2]:gsub(",2000,", ",5000,")
beta.event(nil, "CHAT_MSG_ADDON", shared[2][1], forged, "PARTY", "Bela Hill")
beta.event(nil, "CHAT_MSG_ADDON", shared[2][1], forged:gsub(",5000,", ",9999,"), "PARTY", shared[2][4])
assert(beta.settingsChanges == 1, "Only the leader can set controls")
alpha.areas = {}
alpha.options.ignoreGreenPriority = nil
for map = 0x40000, 0x40027 do alpha.areas[map] = true end
Step(2)
assert(beta.plan.LeaderOptions() == synced, "A partial settings snapshot does not change selections")
Step(2)
assert(not beta.plan.LeaderOptions().ignoreGreenPriority)
assert(beta.plan.LeaderOptions().areas[0x40000] and beta.plan.LeaderOptions().areas[0x40027])

assert(Find(alpha, 104).title == "Quest 104" and alpha.requests[104] == 1)
alpha.loadedTitle = "A loaded quest"
alpha.event(nil, "QUEST_DATA_LOAD_RESULT", 104, true)
assert(alpha.dirty)
Render(alpha)
assert(Find(alpha, 104).title == "A loaded quest" and alpha.requests[104] == 1)

local previous = beta.plan.Current()
local valid = shared[1]
local header = valid[2]:match("^[^:]+:")
beta.event(nil, "CHAT_MSG_ADDON", valid[1], header, "WHISPER", valid[4])
beta.event(nil, "CHAT_MSG_ADDON", valid[1], header, "PARTY", "Bela Hill")
beta.event(nil, "CHAT_MSG_ADDON", valid[1], header, "PARTY", "Unknown Person")
beta.event(nil, "CHAT_MSG_ADDON", valid[1], header .. ";broken", "PARTY", valid[4])
beta.event(nil, "CHAT_MSG_ADDON", valid[1], header .. string.rep("a", 256), "PARTY", valid[4])
assert(beta.plan.Current() == previous and not beta.dirty, "Wrong senders, channels and invalid snapshots cannot alter the plan")

alpha.route[1] = Stop(101, "turnIn", .32)
Render(alpha)
Step(2)
assert(Find(beta, 101, "objective").partyMembers == "Bela Vale")
assert(Find(beta, 101, "turnIn").partyMembers == "Adel River")
assert(beta.plan.Current()[1] == Find(beta, 101, "objective"), "One player's objective comes before another's turn-in")
assert(not Find(beta, 101, "turnIn").partyForYou, "The same quest can have different steps for different players")
table.remove(beta.route, 1)
Render(beta)
Step(2)
Step(2)
assert(not Find(alpha, 101, "objective") and Find(alpha, 101, "turnIn"))

alpha.route[#alpha.route + 1], beta.route[#beta.route + 1] = Stop(110, "objective", .2), Stop(110, "objective", .4)
alpha.objectives[110] = { { finished = false }, { finished = false } }
beta.objectives[110] = { { finished = false }, { finished = false } }
Render(alpha)
Render(beta)
Step(2)
Step(2)
assert(Find(beta, 110).partyMembers == "Adel River, Bela Vale", "The same objective set shares a stop across distant entries")
beta.objectives[110][1].finished = true
Render(beta)
Step(2)
Step(2)
local stages = 0
for _, stop in ipairs(alpha.plan.Current()) do if stop.questID == 110 then stages = stages + 1 end end
assert(stages == 2, "Different unfinished objectives can have different stops")
assert(Find(alpha, 110).partyMembers == "Adel River", "A teammate with more unfinished objectives gets the first stop")
alpha.plan.Skip(Find(alpha, 110))
Render(alpha)
Step(2)
assert(Find(beta, 110), "Skipping one objective set keeps the other player's distinct stop")
alpha.plan.ResetSkips()
Render(alpha)
Step(2)
local report = alpha.plan.Report()
assert(report:find("Your proposal", 1, true) and report:find("Proposal from member 2", 1, true)
    and report:find("Test quest 110", 1, true) and report:find("remaining objectives 2", 1, true))
assert(#alpha.history <= 12 and not report:find("Test-GUID", 1, true))

beta.plan.Skip(Find(beta, 103))
assert(not beta.dirty and Find(beta, 103), "Followers cannot skip an agreed stop for the group")
alpha.plan.Skip(Find(alpha, 103))
Render(alpha)
Step(2)
assert(not Find(beta, 103))
alpha.plan.ResetSkips()
Render(alpha)
Step(2)
assert(Find(beta, 103))

SetEnabled(gamma, false)
Deliver()
Step(2)
assert(not gamma.plan.Current() and not Find(alpha, 104), "Opting out withdraws the member's stops")
assert(not gamma.plan.LeaderOptions())
leader, instance = 2, true
for _, client in ipairs(clients) do client.event(nil, "PARTY_LEADER_CHANGED") Render(client) end
beta.event(nil, "CHAT_MSG_ADDON", unpack(valid))
assert(not beta.plan.Current(), "Packets from the old roster and channel do not restore a plan")
assert(not beta.plan.LeaderOptions() and not alpha.plan.LeaderOptions())
Step(2)
Step(2)
CheckOrder(alpha, beta)
assert(beta.plan.IsLeader() and not alpha.plan.IsLeader())
assert(alpha.plan.LeaderOptions().partyNearbyRange == 250)
assert(beta.plan.RouteOptions(beta.options) == beta.options)

alpha.sendResult = 3
Step(8)
assert(alpha.plan.Current() and alpha.plan.Status():find("throttled", 1, true), "Throttling keeps the current party plan")
alpha.sendResult = 11
Step(8)
assert(not alpha.plan.Current() and alpha.plan.Status():find("paused", 1, true),
    "A lockdown reported by the native send returns to solo routing")
now = now + 25
beta.plan.Tick()
Deliver()
assert(not beta.plan.Current(), "A stale member snapshot expires without a departure packet")
alpha.sendResult = nil
Step(2)
Step(2)
CheckOrder(alpha, beta)

alpha.solo = true
alpha.event(nil, "GROUP_ROSTER_UPDATE")
Render(alpha)
assert(not alpha.plan.Current())
assert(alpha.plan.RouteOptions(alpha.options) == alpha.options and not alpha.plan.ControlsLocked())
assert(alpha.plan.Status() == "Join a party to coordinate")
alpha.plan.ShowDiagnostics()
assert(alpha.reportTitle == "QuestLoom party pairing" and alpha.report:find("Leader's itinerary", 1, true))
alpha.clear()
assert(#alpha.history == 0 and alpha.report:find("No party pairing activity", 1, true))
print("Verified opt-in party sync, roster and leader changes, member colors, stage progress, native send errors, and retry")

do
    leader, instance = 1, false
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    for _, client in ipairs(clients) do
        client.route = {Stop(837, "objective", .2), Stop(837, "objective", .2)}
        for index, goal in ipairs(client.route) do goal.objectiveIndex = index end
        SetEnabled(client, true)
    end
    for _ = 1, 4 do Step(2) end
    CheckOrder(host, helper)
    for _, client in ipairs(clients) do
        local route = client.plan.Current()
        assert(#route == 2 and route[1].objectiveIndex and route[2].objectiveIndex and route[1].objectiveIndex ~= route[2].objectiveIndex)
        assert(route[1].owners == 3 and route[2].owners == 3, "Match party goals by objective, even in the same camp")
    end
end

do
    leader, instance = 1, false
    local chains = { [404] = { preQuestSingle = { 403 } }, [405] = { nextQuestInChain = 406 } }
    local host, helper = Client(1, chains), Client(2, chains)
    clients = {host, helper}
    host.options.partyStopLimit = 4
    host.route = {Stop(401, "objective", .2), Stop(402, "objective", .8), Stop(407, "objective", .9)}
    helper.route = {Stop(403, "turnIn", .12)}
    SetEnabled(host, true)
    SetEnabled(helper, true)
    Step(2)
    Step(2)
    local original = host.plan.Current()
    assert(#original == 4 and original[1].questID == 403)
    host.lock = {party=host.router.WaypointOrder(original)}
    host.router.Optimize = function() error("Replanned after a party follow-up") end
    helper.route = {Stop(410, "objective", .14), Stop(404, "objective", .4)}
    Render(helper)
    Step(2)
    Step(2)
    CheckOrder(host, helper)
    for i, id in ipairs({401,404,402,407}) do assert(host.plan.Current()[i].questID == id) end
    assert(host.locations.AcceptedFollowUps({[405]=true}, {[406]=true})[406])
    assert(not host.locations.AcceptedFollowUps({[403]=true}, {[406]=true})[406])
    -- A teammate still needs the parent. The cheapest insertion before it
    -- is illegal, even if the follow-up is right next to the player.
    local route = {Stop(401,"objective",.2), Stop(403,"turnIn",.4), Stop(402,"objective",.8)}
    local ranks = host.router.WaypointOrder(route)
    route[4] = Stop(404,"objective",.11)
    host.router.FitLockedFollowUps(route, host.start, ranks, {[404]=true}, nil, {[route[4]]={route[2]}})
    assert(route[2].questID == 403 and route[3].questID == 404)
    local manual = {Stop(411,"objective",.4), Stop(412,"objective",.8)}
    local saved = host.router.WaypointOrder(manual)
    manual[3] = Stop(404,"objective",.11)
    host.router.FitLockedFollowUps(manual, host.start, saved, {[404]=true}, nil, {}, manual[1])
    assert(manual[1].questID == 411 and manual[2].questID == 404, "Protect the leader's manual next stop")
end

do
    local chains = {
        [424] = { preQuestSingle = { 423 } },
        [99] = { preQuestSingle = { 424 } },
        [98298] = { preQuestSingle = { 99 } },
        [201] = { preQuestSingle = { 424, 98298 } },
        [202] = { preQuestSingle = { -424 } },
        [203] = { preQuestGroup = { 99, 204 } },
    }
    local ahead, behind = Client(1, chains), Client(2, chains)
    clients = { ahead, behind }
    local locations = ahead.locations
    local revision = locations.PrerequisiteRevision()
    local ancestors = locations.RequiredQuestAncestors(98298, revision)
    assert(ancestors[99] and ancestors[424] and ancestors[423] and not ancestors[98298])
    assert(not next(locations.RequiredQuestAncestors(201, revision)), "An either-or dependency is not a mandatory step")
    assert(not next(locations.RequiredQuestAncestors(202, revision)), "An active-quest requirement is not a completion dependency")
    local group = locations.RequiredQuestAncestors(203, revision)
    assert(group[204] and group[99] and group[424], "An all-of group includes every required predecessor")

    ahead.route = { Stop(451, "objective", .11), Stop(98298, "objective", .16), Stop(516, "objective", .18) }
    behind.route = { Stop(451, "objective", .11) }
    SetEnabled(ahead, true)
    SetEnabled(behind, true)
    Step(2)
    Step(2)
    assert(ahead.plan.Current()[1].questID == 451, "Start with the nearest shared objective")
    -- Even near the end of the member's proposal, a prerequisite takes priority.
    for id = 301, 306 do behind.route[#behind.route + 1] = Stop(id, "objective", .2) end
    behind.route[8] = Stop(424, "objective", .55)
    Render(behind)
    Step(2)
    Step(2)
    CheckOrder(ahead, behind)
    assert(ahead.plan.Current()[1].questID == 424 and Find(ahead, 98298),
        "Admit the linked stages and put catch-up ahead of the previously pinned objective")
    assert(ahead.plan.Current()[#ahead.plan.Current()].questID == 98298,
        "The later Arugal's Folly stage waits behind the party's available work")
    local stops = ahead.plan.Current()
    ahead.plan.SetCustomOrder(ahead.router.MoveWaypoint(stops, Find(ahead, 98298), stops[1], false))
    Render(ahead)
    Step(2)
    CheckOrder(ahead, behind)
    assert(ahead.plan.Current()[1].questID == 424 and ahead.plan.Current()[2].questID == 98298,
        "Share the custom order with the party while preserving mandatory prerequisites")
    ahead.plan.SetCustomOrder(nil)
    Render(ahead)

    behind.route[8] = Stop(424, "turnIn", .12)
    Render(behind)
    Step(2)
    Step(2)
    assert(ahead.plan.Current()[1].questID == 424 and ahead.plan.Current()[1].kind == "turnIn")
    behind.route[8] = Stop(99, "pickup", .12)
    Render(behind)
    Step(2)
    Step(2)
    assert(ahead.plan.Current()[1].questID == 99 and ahead.plan.Current()[1].kind == "pickup")

    ahead.objectives[98298], behind.objectives[98298] = { { finished = false } }, { { finished = false } }
    behind.route[8] = Stop(98298, "objective", .39)
    Render(ahead)
    Render(behind)
    Step(2)
    Step(2)
    CheckOrder(ahead, behind)
    assert(Find(ahead, 98298).partyMembers == "Adel River, Bela Vale" and not Find(ahead, 99),
        "Both players converge on the same point once they reach the same stage")
end
print("Verified prerequisite-based catch-up from Arugal's Folly through a turn-in and confirmed follow-up")

do
    local host, guest = Client(1), Client(2)
    clients = { host, guest }
    host.options.questDifficulty, guest.options.questDifficulty = "yellow", "orange"
    host.options.recipeProfessions = { [185] = true, [773] = true }
    host.questLevels = { [313] = 17, [312] = 24, [315] = 25, [316] = 10 }
    host.route = { Stop(311, "objective", .18) }
    guest.route = { Stop(311, "objective", .18), Stop(312, "objective", .19), Stop(313, "objective", .21),
        Stop(314, "objective", .23), Stop(315, "turnIn", .25), Stop(316, "pickup", .28) }
    SetEnabled(host, true)
    SetEnabled(guest, true)
    Step(2)
    Step(2)
    CheckOrder(host, guest)
    local sharedOptions = guest.plan.LeaderOptions()
    assert(sharedOptions.questDifficulty == "yellow" and sharedOptions.recipeProfessions[185] and sharedOptions.recipeProfessions[773])
    assert(Find(guest, 311).partyMembers == "Adel River, Bela Vale" and Find(guest, 313) and Find(guest, 316))
    assert(not Find(guest, 312) and not Find(guest, 314) and not Find(guest, 315))
    assert(host.requests[314] == 1, "Load difficulty for a teammate's uncached quest")

    host.questLevels[314] = 20
    host.event(nil, "QUEST_DATA_LOAD_RESULT", 314, true)
    assert(host.dirty)
    Render(host)
    Step(2)
    assert(Find(guest, 314))
    host.level = 23
    Render(host)
    Step(2)
    assert(Find(guest, 312) and Find(guest, 315), "Reapply the cap to unchanged proposals after levelling up")

    host.options.questDifficulty = "grey"
    Render(host)
    Step(2)
    assert(guest.plan.LeaderOptions().questDifficulty == "grey" and Find(guest, 316) and not Find(guest, 315))
    host.options.questDifficulty = nil
    Render(host)
    Step(2)
    assert(guest.plan.LeaderOptions().questDifficulty == nil and Find(guest, 315))
    SetEnabled(guest, false)
    assert(guest.plan.RouteOptions(guest.options).questDifficulty == "orange")
end
print("Verified the shared ceiling, older-style proposals, delayed difficulty and personal settings after pairing")

do
    local host, guest = Client(1), Client(2)
    clients = {host, guest}
    local first, second = Stop(331, "objective", .18), Stop(332, "objective", .28)
    host.route, guest.route = {first, second}, {Stop(332, "objective", .28), Stop(331, "objective", .18)}
    host.options.partyQuestSort = "difficulty"
    local function Rate(stop, amount)
        stop.difficulty = "yellow"
        host.router.AssessDifficulty(stop, {level=20}, {rows={{type="monster",numRequired=amount,numFulfilled=0}}})
    end
    Rate(first, 2)
    Rate(second, 5)
    SetEnabled(host, true)
    SetEnabled(guest, true)
    Step(2)
    Step(2)
    CheckOrder(host, guest)
    assert(host.plan.Current()[1].questID == 331)
    Rate(second, 1)
    Render(host)
    Step(2)
    CheckOrder(host, guest)
    assert(host.plan.Current()[1].questID == 332, "Remaining kills can change without a new party proposal")
end

do
    local host = Client(1, { [402] = { preQuestSingle = { 401 } } })
    local helper, peer = Client(2), Client(3)
    clients = {host, helper, peer}
    host.route = { Stop(402, "turnIn", .11), Stop(403, "objective", .2) }
    helper.route = { Stop(401, "objective", .6), Stop(403, "objective", .2) }
    peer.route = { Stop(404, "objective", .3) }
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    local proposalsBefore = Step(2)
    local plansBefore = Step(2)
    CheckOrder(host, peer)
    assert(host.plan.Current()[1].questID == 401 and #Find(peer, 403).partyMemberDetails == 2)
    local color = table.concat(Find(peer, 404).partyColor, ",")

    clients = {host, peer}
    people[2].offline = true
    for _, client in ipairs(clients) do
        client.event(nil, "UNIT_CONNECTION")
        assert(client.dirty, "Replan immediately with unchanged roster membership")
        Render(client)
        assert(not Find(client, 401) and Find(client, 403).partyMembers == "Adel River")
        assert(table.concat(Find(client, 404).partyColor, ",") == color)
    end
    assert(host.plan.Current()[1].questID == 402, "Offline prerequisites no longer delay a hand-in")
    people[2].unknown = true
    host.event(nil, "GROUP_ROSTER_UPDATE")
    for _, packet in ipairs(proposalsBefore) do host.event(nil, "CHAT_MSG_ADDON", unpack(packet)) end
    for _, packet in ipairs(plansBefore) do peer.event(nil, "CHAT_MSG_ADDON", unpack(packet)) end
    Render(host)
    Render(peer)
    assert(not Find(host, 401) and not Find(peer, 401), "Late proposals and plans cannot restore offline owners")
    Step(2)
    CheckOrder(host, peer)

    people[2].offline, people[2].unknown = nil, nil
    for _, client in ipairs(clients) do client.event(nil, "GROUP_ROSTER_UPDATE") end
    Render(host)
    assert(not Find(host, 401), "Reconnect waits for a fresh proposal")
    clients = {host, helper, peer}
    Step(8)
    Step(2)
    CheckOrder(host, peer)
    assert(peer.plan.Current()[1].questID == 401 and #Find(peer, 403).partyMemberDetails == 2)

    clients = {peer}
    people[1].offline = true
    assert(peer.plan.LeaderOptions() and peer.plan.ControlsLocked())
    assert(#Step(8) == 0, "Heartbeat catches missed disconnects and stops sending to an offline leader")
    assert(not peer.plan.Current() and not peer.plan.LeaderOptions() and peer.plan.CanEdit())
    assert(peer.options.partyRoute and peer.plan.Status():find("Leader offline"))
    people[1].offline = nil
    peer.event(nil, "UNIT_CONNECTION")
    assert(#Step(1) == 0, "Do not send a stale proposal before the fresh route is ready")
    Render(peer)
    clients = {host, helper, peer}
    Step(8)
    Step(2)
    CheckOrder(host, peer)
    assert(peer.plan.LeaderOptions() and peer.plan.ControlsLocked())
end
print("Verified party disconnects, shared ownership, catch-up removal, offline leader fallback and reconnection")

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    for i = 1, 35 do
        host.route[i] = Stop(11000+i, "objective", i*.02)
        helper.route[i] = Stop(11000+i, "objective", i*.02)
    end
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    local bootstrap = Step(2)
    Step(2)
    Step(2)
    host.sendResult = 3
    Step(2)
    assert(#helper.plan.Current() == 8, "Keep the last full plan when the larger update is throttled")
    host.sendResult = nil
    Step(8)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 35 and #Find(host, 11035).partyMemberDetails == 2)
    -- A legacy proposal only limits the transmitted prefix.
    host.event(nil, "CHAT_MSG_ADDON", unpack(bootstrap[1]))
    Render(host)
    Step(2)
    assert(#host.plan.Current() == 35 and #helper.plan.Current() == 8)
    for i, entry in ipairs(helper.plan.Current()) do assert(host.plan.Current()[i].questID == entry.questID) end
end
print("Verified 35 shared quests, retry after throttling and fallback for older clients")

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    -- Two overlapping objectives in a 26 + 8 proposal pair. An older
    -- party member can read the prefix without shortening the leader's route.
    for i = 1, 26 do host.route[i] = Stop(20000+i, "objective", .1+i*.02) end
    for i = 1, 8 do helper.route[i] = Stop(20024+i, "objective", .1+(24+i)*.02) end
    host.options.trackerMapStops, helper.options.trackerMapStops = 2, 1
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    Step(2)
    Step(2)
    assert(#host.plan.Current() == 32 and #helper.plan.Current() == 8)
    Step(2)
    Step(2)
    CheckOrder(host, helper)
    assert(#helper.plan.Current() == 32)
    local before = host.plan.Current()
    helper.plan.SetStopLimit(3)
    host.plan.SetStopLimit(0)
    host.plan.SetStopLimit(41)
    assert(not helper.dirty and not host.dirty and not helper.options.partyStopLimit)
    host.options.trackerMapStops, helper.options.trackerMapStops = 0, "all"
    assert(#Step(1) == 0 and host.plan.Current() == before, "Sliders cannot change the plan or settings packet")
    host.plan.SetStopLimit(21)
    assert(host.dirty)
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 21 and helper.options.trackerMapStops == "all")

    local older = Client(3)
    SetEnabled(older,true)
    older.plan.Tick()
    Deliver()
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 21 and host.plan.Report():find("eight-stop format",1,true))
    -- Even a repeat compatibility broadcast followed by a missing fragment
    -- must leave an updated member's previous full itinerary intact.
    now = now + 8
    host.plan.Tick()
    assert(packets[1][2]:match("^P%x+:0") and packets[2][2]:match("^R"))
    helper.event(nil, "CHAT_MSG_ADDON", unpack(packets[1]))
    assert(not helper.dirty and #helper.plan.Current() == 21)
    Deliver()
    host.plan.SetStopLimit(1)
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 1)
end
print("Verified leader stop limits, independent map sliders and mixed party broadcasts")

do
    -- The Barrens, 26 + 8 proposals. Raptor Horns and Miner's Fortune
    -- overlap. Chen's Empty Keg has different remaining objectives.
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    local function Propose(client, rows)
        client.start = Position(1413, .438, .122)
        for i, row in ipairs(rows) do
            local id, x, y, ready = unpack(row)
            local stop = Position(1413, x/100, y/100)
            stop.questID, stop.kind, stop.questIDs = id, ready and "turnIn" or "objective", {id}
            stop.title = "Barrens " .. id
            client.route[i] = stop
            if not ready then client.objectives[id] = { {finished=false} } end
        end
        client.objectives[821] = { {finished=true}, {finished=client==host}, {finished=false} }
    end
    Propose(host, {
        {870,45.1,22.5}, {865,44.1,14.4}, {95507,45.6,14.2}, {867,41.5,15.2},
        {902,63,37.2,true}, {92706,65.9,40}, {903,52.2,31,true}, {1503,57.2,30.4,true},
        {896,59.6,3.8}, {888,62.6,49.6}, {97253,61.7,46.2}, {891,61.6,55.1},
        {3281,58,53.9}, {848,44.9,23.4}, {899,43.1,46.9}, {4921,49.3,50.3},
        {821,46.2,44.8}, {872,56.7,24.6}, {93739,27,41.8}, {1069,30.9,4.4},
        {1061,35.3,27.9,true}, {1483,22.3,10.9,true}, {6541,48.1,5.4,true},
        {959,46.3,34.6}, {97003,57.5,27.1}, {868,45.2,70.9},
    })
    Propose(helper, {
        {3922,56.2,8.3}, {95621,41.8,15.8}, {875,39.5,13.2}, {821,42.1,15.3},
        {865,42.5,15.7}, {877,55.6,42.8}, {881,52.2,31,true}, {896,59.6,3.8},
    })
    -- Supply illustrative future hand-ins to the two existing hubs.
    local hub = { [870]=903, [877]=903, [872]=903, [867]=903,
        [888]=902, [891]=902, [865]=902, [896]=902, [959]=902 }
    host.locations.FindTurnIn = function(id)
        if hub[id] then return host.route[hub[id] == 903 and 7 or 5] end
    end
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    for _ = 1, 4 do Step(2) end
    local function Measure()
        CheckOrder(host, helper)
        local tour, priorPoint, seen, early = host.plan.Current(), host.start, {}, {}
        assert(#tour == 32 and #Find(host, 865).partyMemberDetails == 2 and #Find(host, 896).partyMemberDetails == 2)
        local distance, north, south = 0, 0, 0
        local northernVisits, inNorth = 0, false
        for i, stop in ipairs(tour) do
            local id = stop.questID
            if id == 821 then
                if stop.y < .2 then north = north + 1
                else
                    assert(north == 1, "The party must catch up on Chen's Empty Keg first")
                    south = south + 1
                end
            end
            local camp = stop.x >= .39 and stop.x <= .46 and stop.y >= .13 and stop.y <= .16
            if camp and not inNorth then northernVisits = northernVisits + 1 end
            inNorth = camp
            distance = distance + host.router.Distance(priorPoint, stop)
            priorPoint, seen[id] = stop, i
            if seen[hub[id]] then early[hub[id]] = true end
        end
        assert(north == 1 and south == 1)
        for _, client in ipairs(clients) do
            for _, stop in ipairs(client.route) do assert(seen[stop.questID]) end
        end
        assert(math.abs(seen[870]-seen[848]) == 1)
        return (early[903] and 1 or 0) + (early[902] and 1 or 0), distance, northernVisits
    end
    local returns, yards, camps = Measure()
    host.options.partyQuestSort = "travel"
    Render(host)
    Step(2)
    assert(helper.plan.LeaderOptions().partyQuestSort == "travel")
    local _, shortest = Measure()
    local nearest, from = 0, host.start
    local byDistance = host.router.OrderByPriority({unpack(host.plan.Current())}, from, {"distance"})
    for _, stop in ipairs(byDistance) do
        nearest, from = nearest + host.router.Distance(from, stop), stop
    end
    print(("Barrens, 32 stops: Route order %.0f, Nearest first %.0f, Least travel %.0f direct yards")
        :format(yards, nearest, shortest))
    host.router.SetStrategies(host.options, {"difficulty","distance"})
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(helper.plan.LeaderOptions().partyQuestSort == "difficulty" and helper.plan.LeaderOptions().sortThen[1] == "distance")
    host.router.SetStrategies(host.options, {"region","items"})
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(helper.plan.LeaderOptions().partyQuestSort == "region" and helper.plan.LeaderOptions().sortThen[1] == "items")
    host.router.SetStrategies(host.options, {"areas"})
    Render(host)
    Step(2)
    assert(helper.plan.LeaderOptions().partyQuestSort == "areas")
    local after, travel, visits = Measure()
    print(("Barrens, 32 stops: %d to %d early hubs, %.0f to %.0f direct yards"):format(returns, after, yards, travel))
    assert(after < returns and after == 0)
    assert(camps == 2 and visits == 1 and travel < yards)
    assert(shortest < travel and shortest < nearest, "Least travel shortens the Barrens trip without losing a step")
    assert(host.plan.Current()[5].questID == 865)
    host.options.sortThen = {"teammates"}
    Render(host)
    local sent = Step(2)
    local extension
    for _, packet in ipairs(sent) do
        if packet[2]:sub(1,1) == "T" then extension = packet end
    end
    assert(extension and helper.plan.LeaderOptions().sortThen[1] == "teammates" and not helper.options.sortThen)
    local before = helper.settingsChanges
    for _, suffix in ipairs({"areas", "teammates,teammates", "bogus", "xp,,name", "teammates"}) do
        helper.event(nil, "CHAT_MSG_ADDON", extension[1], extension[2]:gsub("teammates$", suffix), extension[3], extension[4])
    end
    assert(helper.settingsChanges == before, "Reject duplicates, malformed priorities and redundant refreshes")
    local earlier, localYards, localVisits = Measure()
    assert(earlier == 0 and localVisits == 1 and host.plan.Current()[2].questID == 865)
    host.router.SetStrategies(host.options, {"teammates", "areas"})
    Render(host)
    Step(2)
    local _, sharedYards, sharedVisits = Measure()
    print(("Barrens, 32 stops: area first %.0f yards, %d northern visit, shared first %.0f yards, %d visits")
        :format(localYards, localVisits, sharedYards, sharedVisits))
    assert(sharedVisits == 2 and host.plan.Current()[2].questID == 865 and host.plan.Current()[3].questID == 896)
    assert(helper.plan.LeaderOptions().partyQuestSort == "teammates" and helper.plan.LeaderOptions().sortThen[1] == "areas")
    host.options.sortThen = nil
    Render(host)
    Step(2)
    assert(not helper.plan.LeaderOptions().sortThen, "Clear secondary priorities even when the primary stayed the same")
    host.options.sortThen = {"travel"}
    Render(host)
    Step(2)
    assert(helper.plan.LeaderOptions().sortThen[1] == "travel")
    CheckOrder(host, helper)
    host.options.sortThen = {"areas"}
    Render(host)
    Step(2)
    host.lock = {party=host.router.WaypointOrder(host.plan.Current())}
    host.router.OrderByArea = function() error("Reordered a locked Barrens route") end
    Render(host)
    Step(2)
    CheckOrder(host, helper)
end

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    host.options.partyQuestSort = "items"
    host.route = {Stop(101, "turnIn", .12), Stop(102, "turnIn", .8)}
    helper.route = {Stop(103, "objective", .2)}
    host.route[2].itemSource = "bags"
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    for _ = 1, 4 do Step(2) end
    assert(helper.plan.LeaderOptions().partyQuestSort == "items")
    assert(host.plan.Current()[1].questID == 102)
    CheckOrder(host, helper)
    host.route[2].itemSource = "bank"
    Render(host)
    Step(2)
    assert(host.plan.Current()[1].questID == 101, "Shared routes do not depend on a private bank visit")
    CheckOrder(host, helper)
end

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    -- A full forty-stop route must stay stable as new proposals arrive.
    for i = 1, 20 do
        host.route[i] = Stop(700+i, "objective", .1+i*.02)
        helper.route[i] = Stop(800+i, "objective", .5+i*.02)
    end
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    Step(2)
    Step(2)
    assert(#host.plan.Current() == 28 and #helper.plan.Current() == 8, "Only truncate the legacy broadcast")
    local fragments = Step(2)
    assert(#fragments > 1 and fragments[1][2]:sub(1,1) == "Y")
    local original = host.plan.Current()
    assert(#original == 40)
    -- Deliver the larger itinerary in reverse, including a duplicate.
    local prior = helper.plan.Current()
    now = now + 2
    host.plan.Tick()
    assert(#packets > 2 and packets[1][2]:sub(1,1) == "R")
    for i = #packets, 2, -1 do helper.event(nil, "CHAT_MSG_ADDON", unpack(packets[i])) end
    helper.event(nil, "CHAT_MSG_ADDON", unpack(packets[2]))
    assert(not helper.dirty and helper.plan.Current() == prior and #prior == 8)
    helper.event(nil, "CHAT_MSG_ADDON", unpack(packets[1]))
    assert(helper.dirty)
    Render(helper)
    packets = {}
    CheckOrder(host, helper)
    host.lock = {party=host.router.WaypointOrder(original)}
    local optimize = host.router.Optimize
    host.router.Optimize = function() error("Replanned a full locked party route") end
    Render(host)
    Step(2)
    assert(helper.plan.LeaderOptions().routeLocked, "Followers must receive the leader's lock")
    for i = 1, 3 do
        table.insert(helper.route, 1, Stop(900+i, "objective", .11))
        Render(helper)
        Step(2)
        Step(2)
        CheckOrder(host, helper)
        for j, stop in ipairs(original) do
            assert(host.plan.Current()[j].questID == stop.questID, "New proposal displaced locked party work")
        end
    end
    host.route[1] = Stop(701, "turnIn", .9)
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    local index = 1
    for _, stop in ipairs(original) do
        if stop.questID ~= 701 then
            assert(host.plan.Current()[index].questID == stop.questID)
            index = index + 1
        end
    end
    assert(index == 40 and #host.plan.Current() == 40)
    host.router.Optimize, host.lock = optimize, nil
    Render(host)
    Step(2)
    assert(not helper.plan.LeaderOptions().routeLocked)
    CheckOrder(host, helper)
    -- A leader can bring a personal quest past the cutoff into the itinerary.
    local extra = Stop(999, "turnIn", .22)
    host.route[#host.route+1] = extra
    local anchor = host.plan.Current()[3]
    assert(not helper.plan.InsertQuest(extra, anchor, true, helper.start))
    host.plan.SetCustomOrder(assert(host.plan.InsertQuest(extra, anchor, true, host.start)))
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 40 and host.plan.Current()[4].questID == 999)
    assert(host.plan.Current()[3].questID == anchor.questID)
    assert(not host.plan.InsertQuest(extra, anchor, false, host.start), "Cannot duplicate a routed quest")
end

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    host.route = {Stop(601, "objective", .2), Stop(602, "objective", .5)}
    helper.route = {Stop(601, "objective", .2), Stop(603, "objective", .4)}
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    Step(2)
    Step(2)
    local original = host.plan.Current()
    assert(#original == 3)
    local moved = Position(9000, .72, .36)
    assert(not helper.plan.SetDestination(Find(helper, 601), moved), "Followers cannot redirect the leader's route")
    assert(host.plan.SetDestination(Find(host, 601), moved))
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 3 and #Find(host, 601).partyMemberDetails == 2)
    assert(math.abs(Find(helper, 601).x - moved.x) < .001 and math.abs(Find(helper, 601).y - moved.y) < .001)
    assert(host.plan.SetDestination(Find(host, 601), nil))
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(Find(helper, 601).x == .2 and not Find(host, 601).movedDestination)
    host.lock = {party=host.router.WaypointOrder(original)}
    host.router.Optimize = function() error("Locked leader ran the optimizer") end
    helper.route = {Stop(601, "turnIn", .11), Stop(603, "objective", .4)}
    Render(helper)
    Step(2)
    Step(2)
    CheckOrder(host, helper)
    local updated = host.plan.Current()
    for i, stop in ipairs(original) do assert(updated[i].questID == stop.questID and updated[i].kind == stop.kind) end
    assert(#Find(host, 601, "objective").partyMemberDetails == 1 and updated[4].kind == "turnIn")
    -- One player still needs a drop while the other is ready to hand in.
    assert(not host.plan.SetDestination(Find(host, 601, "turnIn"), moved))
    assert(host.plan.SetDestination(Find(host, 601, "objective"), moved))
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(math.abs(Find(helper, 601, "objective").x - moved.x) < .001)
    assert(math.abs(Find(helper, 601, "turnIn").x - .11) < .001)
    assert(host.plan.SetDestination(Find(host, 603), moved), "The leader can move a teammate-only objective")
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(math.abs(Find(helper, 603).x - moved.x) < .001)
    for i, stop in ipairs(updated) do assert(host.plan.Current()[i].questID == stop.questID) end
    host.route[1] = Stop(601, "turnIn", .11)
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(not Find(host, 601, "objective") and math.abs(Find(host, 601).x - .11) < .001)
end

do
    local host, helper, peer = Client(1), Client(2), Client(3)
    clients = {host, helper, peer}
    host.route = {Stop(501, "objective", .3)}
    helper.route = {Stop(501, "objective", .3), Stop(502, "turnIn", .4)}
    peer.route = {Stop(503, "objective", .11)}
    for _, client in ipairs(clients) do SetEnabled(client, true) end
    Step(2)
    Step(2)
    host.plan.SetCustomOrder(host.router.MoveWaypoint(host.plan.Current(), Find(host, 501), Find(host, 503), false))
    Render(host)
    assert(host.plan.IsCustom() and host.plan.Current()[1].questID == 501)
    clients, people[2].offline = {host, peer}, true
    for _, client in ipairs(clients) do client.event(nil, "UNIT_CONNECTION"); Render(client) end
    Step(2)
    CheckOrder(host, peer)
    assert(not Find(host, 502) and host.plan.Current()[1].questID == 501 and #Find(host, 501).partyMemberDetails == 1,
        "Custom order drops disconnected owners but preserves a shared step for the remaining player")
    host.route, peer.route = {Stop(501, "turnIn", .3)}, {Stop(504, "objective", .1)}
    Render(host)
    Render(peer)
    Step(2)
    Step(2)
    CheckOrder(host, peer)
    assert(not host.plan.IsCustom() and host.plan.Current()[1].questID == 504,
        "New party steps return to automatic order after all ranked steps leave")
    host.plan.SetCustomOrder(host.router.MoveWaypoint(host.plan.Current(), Find(host, 501), Find(host, 504), false))
    Render(host)
    people[3].offline = true
    host.event(nil, "UNIT_CONNECTION")
    Render(host)
    assert(not host.plan.Current() and not host.plan.IsCustom(), "No stale custom party order after the last disconnect")
    people[2].offline, people[3].offline = nil, nil
end

do
    local host, helper = Client(1), Client(2)
    clients = {host, helper}
    host.start = Position(1413, .52, .30)
    host.start.routeRegion = 1413
    host.start.inRegion = function(point) return point.mapID == 1413 end
    host.route = {}
    helper.route = {Stop(1101, "objective", .25, 1442), Stop(1102, "turnIn", .62, 1413)}
    SetEnabled(host, true)
    SetEnabled(helper, true)
    Step(2)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 1 and Find(host, 1102), "Ignore out-of-region teammate suggestions")
    host.start.returnChain = function(id, objective) return id == 1101 and objective end
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 2 and Find(host, 1101), "Keep the leader's returning-chain exception on paired routes")
    host.start = Position(1442, .6, .1)
    host.start.routeRegion = 1442
    host.start.inRegion = function(point) return point.mapID == 1442 end
    Render(host)
    Step(2)
    CheckOrder(host, helper)
    assert(#host.plan.Current() == 1 and Find(host, 1101), "Replan unchanged proposals when the leader crosses the border")
end

-- Offer the character's ticket while the quest is incomplete. The clients
-- have different unit tokens and agree using the validated roster instead.
do
    leader, instance, packets, now = 1, false, {}, 10000
    clients = {Client(1), Client(2), Client(3)}
    local host, chosen, late = unpack(clients)
    local function Listen(c, roll)
        c.jokes, c.heard, c.nearby, c.ticket, c.log = c.addon.PartyJokes, {}, true, roll, {}
        c.env.math = setmetatable({random = function() return c.ticket end}, {__index=math})
        c.env.C_Timer = {After = function(_, fn) c.retry = fn end}
        c.addon.QuestCompletionVoice = {
            Tracked = function() return c.log end,
            JokesEnabled = function() return not c.noCompletion end,
        }
        local pack = {
            PartyJokesEnabled = function() return c.nearby and not c.muted end,
            SetPartyJokesChanged = function(fn) c.notify = fn end,
            HasCompletionJoke = function(id, unit) return id ~= 999 and (unit ~= "player" or not c.missing) end,
            ChooseCompletionTake = function()
                c.draws = (c.draws or 0) + 1
                return c == chosen and 2 or 1
            end,
            PlayPartyCompletionJoke = function(id, unit, take, after)
                assert(take == (c.env.UnitGUID(unit) == people[2].guid and 2 or 1), "Everyone plays the speaker's take")
                c.heard[#c.heard+1] = id .. "/" .. c.env.UnitGUID(unit)
                c.after = after
                return true, after ~= nil
            end,
        }
        setfenv(assert(loadfile("SocialReactions.lua")), c.env)("QuestLoom", c.addon)
        c.env.C_AddOns = {
            IsAddOnLoaded = function(name) return name == "QuestLoomVoices" and not c.unloaded end,
            GetAddOnLocalTable = function() assert(not c.unloaded) return pack end,
        }
        SetEnabled(c, true)
    end
    local function Finish(c, id)
        local handled, deferred = c.jokes.Complete(id, function() c.cue = id end)
        assert(handled)
        c.log[id].ready, c.log[id].announced = true, true
        c.jokes.Update(c.log)
        return deferred
    end
    Listen(host, 2)
    Listen(chosen, 50)
    Listen(late, 10)
    for _, c in ipairs(clients) do c.log = {[855]={ready=false}, [848]={ready=false}, [999]={ready=false}} end
    local offersSent = Step(1)
    local signature
    for _, packet in ipairs(offersSent) do
        if packet[2]:sub(1, 1) == "J" then
            signature = packet[2]:match("^(J%x+:)")
            assert(packet[2]:find("A357,") and packet[2]:find("A350,") and not packet[2]:find("A3e7,"))
        end
    end
    assert(signature, "Candidates are drawn before any completion")
    Step(3)
    assert(not Finish(host, 855), "A listener who finishes first should play the cue immediately")
    Deliver()
    -- A non-selected sender, wrong ticket, stale event or fabricated ID must never play audio.
    for _, c in ipairs(clients) do
        local function Inject(sender, data)
            c.event(nil, "CHAT_MSG_ADDON", c.prefix, signature .. data, "PARTY", sender .. "-TestRealm")
        end
        Inject("Adel River", "D357,2,1," .. now)
        Inject("Bela Vale", "D357,1,1," .. now)
        Inject("Bela Vale", "R357,1;")
        Inject("Bela Hill", "R357,32;")
        Inject("Bela Vale", "D357,32,1,1")
        Inject("Bela Vale", "D7,32,1," .. now)
        Inject("Bela Hill", "A357,ffff;")
        Inject("Bela Hill", "W357,a;")
        Inject("Bela Hill", "D357,a,1," .. now)
        assert(#c.heard == 0)
    end
    for _ = 1, 8 do Step(8) end
    assert(Finish(chosen, 855) and chosen.after and not chosen.cue)
    chosen.after()
    assert(chosen.cue == 855)
    local sent = Deliver()
    packets = sent
    Deliver()
    assert(not Finish(late, 855) and not late.after and not host.after, "Receiving a party joke never queues a cue")
    Deliver()
    for _, c in ipairs(clients) do
        assert(c.draws == (c == chosen and 1 or nil), "Only the assigned speaker rolls a take")
        assert(#c.heard == 1 and c.heard[1] == "855/Test-GUID-2", "Only the preselected speaker plays, once")
    end
    -- Simultaneous completion, including a retry when the local sender is throttled.
    chosen.sendResult = 3
    Finish(late, 848)
    Finish(chosen, 848)
    Finish(host, 848)
    assert(#chosen.heard == 2 and #host.heard == 1 and chosen.retry)
    chosen.sendResult = nil
    chosen.retry()
    Deliver()
    for _, c in ipairs(clients) do assert(#c.heard == 2 and c.heard[2] == "848/Test-GUID-2") end
    -- Missing recordings cannot win. A listener opting out gets private behavior.
    chosen.missing, late.nearby = true, false
    for _, c in ipairs(clients) do c.log[819] = {ready=false} end
    Step(1)
    Step(3)
    assert(not late.jokes.Complete(819))
    Finish(host, 819)
    Deliver()
    assert(host.heard[3] == "819/Test-GUID-1" and chosen.heard[3] == host.heard[3] and #late.heard == 2)
    -- Enable the last participant well after selection. A late high ticket
    -- cannot take the assignment away from the original speaker.
    host.log[737], chosen.log[737] = {ready=false}, {ready=false}
    Step(2)
    Step(3)
    late.nearby, late.ticket, late.log[737] = true, 65535, {ready=false}
    Step(2)
    Step(1)
    Finish(late, 737)
    Deliver()
    assert(#late.heard == 2 and #host.heard == 3)
    Finish(host, 737)
    Deliver()
    assert(late.heard[3] == "737/Test-GUID-1" and host.heard[4] == late.heard[3])
    assert(host.jokes.Complete(999) and #host.heard == 4, "No last-minute selection without a recording")
    SetEnabled(host, false)
    assert(not host.jokes.Complete(819))

    -- The leader has the highest roll and the same quest, but no Voices.
    -- Other clients have a matching recording for the leader's character.
    local function Party()
        packets, clients = {}, {Client(1), Client(2), Client(3)}
        host, chosen, late = unpack(clients)
        host.unloaded = true
        Listen(host, 65535)
        Listen(chosen, 50)
        Listen(late, 10)
        for _, c in ipairs(clients) do c.log[855] = {ready=false} end
        for _, packet in ipairs(Step(1)) do
            assert(packet.index ~= 1 or packet[2]:sub(1,1) ~= "J", "QuestLoom alone cannot enter a draw")
        end
        Step(3)
    end
    Party()
    chosen.log[451], late.log[451] = {ready=false}, {ready=false}
    Step(1)
    Step(3)
    assert(late.jokes.Complete(451, nil, 1))
    Deliver()
    assert(not late.heard[1], "The listener cannot speak for a partial objective")
    assert(chosen.jokes.Complete(451, nil, 1))
    local partial = Deliver()
    packets = partial
    Deliver()
    chosen.jokes.Complete(451, nil, 1)
    Deliver()
    assert(chosen.heard[1] == "451/Test-GUID-2" and late.heard[1] == chosen.heard[1])
    assert(not host.heard[1] and #late.heard == 1 and #chosen.heard == 1 and chosen.draws == 1)
    Step(9)
    chosen.jokes.Complete(451, nil, 3)
    Deliver()
    assert(#late.heard == 1 and chosen.draws == 1, "A different objective cannot replay the same script")
    Finish(chosen, 451)
    Deliver()
    Finish(late, 451)
    Deliver()
    assert(#late.heard == 1 and #chosen.heard == 1 and not host.heard[1], "Final completion stays quiet")
    for first = 1, 2 do
        Party()
        chosen.log[95981], late.log[95981] = {ready=false}, {ready=false}
        Step(1)
        Step(3)
        chosen.jokes.Complete(95981, nil, first, first == 1 and 1 or nil)
        local firstPackets = Deliver()
        packets = firstPackets
        Deliver()
        chosen.jokes.Complete(95981, nil, nil, first == 2 and 1 or nil)
        Deliver()
        assert(#chosen.heard == 2 and #late.heard == 2 and not host.heard[1])
        assert(chosen.heard[first] == "95981_o1/Test-GUID-2" and chosen.heard[3-first] == "95981/Test-GUID-2")
        assert(late.heard[1] == chosen.heard[1] and late.heard[2] == chosen.heard[2])
    end
    Party()
    Finish(chosen, 855)
    Deliver()
    assert(not host.heard[1] and late.heard[1] == "855/Test-GUID-2")
    for _, reason in ipairs({"unloaded", "muted", "noCompletion", "party", "missing", "leave", "offline", "abandon"}) do
        Party()
        if reason == "leave" then
            SetEnabled(chosen, false)
        elseif reason == "offline" then
            people[2].offline = true
            late.event(nil, "UNIT_CONNECTION")
            people[2].offline = nil
        else
            if reason == "party" then chosen.nearby = false
            elseif reason == "abandon" then chosen.log[855] = nil
            else chosen[reason] = true end
            if reason == "party" or reason == "muted" then chosen.notify()
            else chosen.jokes.Update(chosen.log) end
        end
        Deliver()
        -- No timer tick between withdrawal and completion.
        assert(Finish(late, 855), "A withdrawn winner blocked an eligible speaker: " .. reason)
        assert(late.heard[1] == "855/Test-GUID-3" and not host.heard[1])
    end
    Party()
    chosen.sendResult, chosen.muted = 3, true
    chosen.notify()
    assert(chosen.retry, "Retry a throttled withdrawal")
    chosen.sendResult = nil
    chosen.retry()
    Deliver()
    late.event(nil, "CHAT_MSG_ADDON", late.prefix, signature .. "W357,32;", "PARTY", "Bela Vale-TestRealm")
    late.event(nil, "CHAT_MSG_ADDON", late.prefix, signature .. "D357,32,2," .. now, "PARTY", "Bela Vale-TestRealm")
    assert(not late.heard[1] and Finish(late, 855), "Delayed packets cannot reinstate a muted speaker")
    Party()
    late.missing, chosen.muted = true, true
    late.jokes.Update(late.log)
    chosen.notify()
    Deliver()
    assert(not Finish(late, 855) and not late.heard[1] and not late.draws, "Nobody eligible means no speaker")
    Party()
    now = now + 25
    assert(Finish(late, 855), "Expired offers cannot win between ticks")
end

-- Only a paired recipient can confirm that a missing quest is usable.
do
    leader, instance, packets, now = 1, false, {}, 20000
    clients = {Client(1), Client(2), Client(3)}
    local host, guest, other = unpack(clients)
    local combat, pushes, selected, already = false, 0, 777, false
    for _, client in ipairs(clients) do
        local env, addon = client.env, client.addon
        setfenv(assert(loadfile("PartyShare.lua")), env)("QuestLoom", addon)
        env.InCombatLockdown = function() return combat end
        addon.PartyProgress = {ActiveQuests=function() return {} end}
        addon.QuestieLocations.CanAcceptShare = function(id) return client == guest and id == 102 end
        SetEnabled(client, client ~= guest)
    end
    local share, log = host.addon.PartyShare, host.env.C_QuestLog
    for id = 101, 140 do host.route[#host.route+1] = Stop(id, "objective", .1) end
    Render(host)
    log.IsPushableQuest = function() return true end
    log.IsOnQuest = function() return true end
    log.IsUnitOnQuest = function() return already end
    log.GetLogIndexForQuestID = function(id) return id-100 end
    log.GetInfo = function(index) return {questID=100+index} end
    log.GetSelectedQuest = function() return selected end
    log.SetSelectedQuest = function(id) selected = id end
    host.env.QuestLogPushQuest = function(index)
        assert(selected == 102 and index == 2)
        pushes = pushes + 1
    end
    Step(1)
    Deliver()
    assert(not share.CanShareWaypoint(102), "An unpaired member cannot approve a quest")
    SetEnabled(guest, true)
    Step(15)
    Deliver()
    assert(share.CanShareWaypoint(102) and not share.CanShareWaypoint(101) and not share.CanShareWaypoint(121))
    combat = true
    share.SendWaypoint(102)
    combat, already = false, true
    share.SendWaypoint(102)
    already = false
    assert(pushes == 0 and share.SendWaypoint(102) == 102 and pushes == 1 and selected == 777)
    share.SendWaypoint(102)
    assert(pushes == 1)
    Step(15)
    Deliver()
    assert(share.CanShareWaypoint(102))
    local offered
    log.GetInfo = function() return {questID=888} end
    host.addon.OpenQuestActions = function(id) offered = id return true end
    share.SendWaypoint(102)
    assert(offered == 102 and pushes == 1, "A stale quest index opens the correct native details instead")
    now = now + 26
    assert(not share.CanShareWaypoint(102), "An expired eligibility reply cannot authorize a click")
    Step(1)
    Deliver()
    assert(share.CanShareWaypoint(102))
    SetEnabled(other, false)
    SetEnabled(guest, false)
    Deliver()
    assert(not share.CanShareWaypoint(102), "Opting out revokes a recipient's approval")
end
