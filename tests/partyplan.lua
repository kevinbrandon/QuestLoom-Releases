-- Independent clients share only the addon packets emitted through the game API.
local people = {
    { first = "Adel", last = "River", guid = "Test-GUID-1" },
    { first = "Bela", last = "Vale", guid = "Test-GUID-2" },
    { first = "Bela", last = "Hill", guid = "Test-GUID-3" },
}
local clients, packets = {}, {}
local now, leader, instance = 100, 1, false

local function Position(map, x, y)
    return { mapID = map, x = x, y = y, continentID = map == 900 and 2 or 1, worldX = x * 2000, worldY = y * 2000 }
end

local function Stop(id, kind, x, map)
    local stop = Position(map or 9000, x, .2)
    stop.questID, stop.kind, stop.title = id, kind, "Test quest " .. id
    stop.questIDs = { id }
    return stop
end

local function Client(index)
    local client = { options = {}, dirty = false, route = {}, requests = {}, start = Position(9000, .1, .2) }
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
    env.LE_PARTY_CATEGORY_HOME, env.LE_PARTY_CATEGORY_INSTANCE = 1, 2
    env.IsInGroup = function(category) return not client.solo and (category ~= 2 or instance) end
    env.IsInRaid = function() return false end
    env.GetNumSubgroupMembers = function() return #people - 1 end
    env.UnitGUID = function(unit) return units[unit] and people[units[unit]].guid end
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
    }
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
    for _, file in ipairs({ "Router.lua", "PartyQuestChat.lua", "PartyPlan.lua" }) do
        setfenv(assert(loadfile(file)), env)("QuestLoom", addon)
    end
    client.plan = addon.PartyPlan
    client.plan.Init(client.options, Position, function() client.dirty = true end)
    client.plan.SetActive(true)
    return client
end

local function Render(client)
    local priorities = {}
    for _, stop in ipairs(client.route) do
        if stop.kind ~= "pickup" then priorities[stop.questID] = stop else stop.pickups = { stop } end
    end
    client.plan.Apply(client.route, priorities, client.start)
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

local alpha, beta, gamma = Client(1), Client(2), Client(3)
clients = { alpha, beta, gamma }
alpha.route = { Stop(101, "objective", .18), Stop(102, "turnIn", .36), Stop(109, "possiblePickup", .13) }
beta.route = { Stop(101, "objective", .183), Stop(103, "objective", .24), Stop(108, "turnIn", .14, 900) }
gamma.route = { Stop(104, "pickup", .28) }
assert(#Step(3) == 0 and not alpha.prefix and not alpha.plan.Current(), "Sharing is off by default")

SetEnabled(alpha, true)
assert(#Step(3) == 0 and not alpha.plan.Current(), "Keep solo routing while peers have not opted in")
SetEnabled(beta, true)
SetEnabled(gamma, true)
local proposals = Step(2)
assert(#proposals == 2 and proposals[1][2]:sub(1, 1) == "Q", "The party channel can work with the general chat flag set")
assert(not proposals[1][2]:find("Bela", 1, true) and not proposals[1][2]:find("Test%-GUID"))
local shared = Step(2)
assert(#shared == 1 and shared[1][2]:sub(1, 1) == "P")
CheckOrder(alpha, beta)
CheckOrder(beta, gamma)
assert(#alpha.plan.Current() == 4)
assert(Find(alpha, 101).partyMembers == "Adel River, Bela Vale" and not Find(alpha, 101).partyColor)
assert(Find(alpha, 103).partyMembers == "Bela Vale" and Find(alpha, 103).partyColor)
assert(not Find(alpha, 103).partyForYou and #Find(alpha, 103).questIDs == 0)
assert(Find(beta, 103).partyForYou and Find(beta, 103).questIDs[1] == 103)
assert(Find(beta, 104).kind == "pickup" and Find(beta, 104).pickupCount == 1 and not Find(beta, 104).pickups)
assert(Find(gamma, 104).pickups[1].questID == 104)
assert(not Find(alpha, 108) and not Find(alpha, 109), "Other continents and speculative pickups stay out")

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
assert(not Find(beta, 101, "turnIn").partyForYou, "The same quest can have different steps for different players")
table.remove(beta.route, 1)
Render(beta)
Step(2)
Step(2)
assert(not Find(alpha, 101, "objective") and Find(alpha, 101, "turnIn"))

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
leader, instance = 2, true
for _, client in ipairs(clients) do client.event(nil, "PARTY_LEADER_CHANGED") Render(client) end
beta.event(nil, "CHAT_MSG_ADDON", unpack(valid))
assert(not beta.plan.Current(), "Packets from the old roster and channel do not restore a plan")
Step(2)
Step(2)
CheckOrder(alpha, beta)
assert(beta.plan.CanSkip() and not alpha.plan.CanSkip())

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
assert(alpha.plan.Status() == "Join a party to coordinate")
print("Verified opt-in party sync, roster and leader changes, member colors, stage progress, native send errors, and retry")
