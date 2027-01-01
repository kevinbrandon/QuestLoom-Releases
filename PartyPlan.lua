local _, addon = ...
local PartyPlan = {}
addon.PartyPlan = PartyPlan

local router = addon.Router
local PREFIX = "QuestLoomPlan1"
local MAX_STOPS, LEGACY_STOPS, MAP_SCALE, MAX_MESSAGE = 40, 8, 0xfff, 255
local SEND_INTERVAL, HEARTBEAT, EXPIRE_AFTER = 2, 8, 24
local FRAGMENT_SIZE, MAX_FRAGMENTS = 233, 16
-- The 16-bit recipe field already accepts these high bits. Older clients read only the recipe slots.
local EXTENDED_BIT = 0x0800 -- Bit 11 advertises multipart routes.
local LOCK_BIT = 0x1000 -- Bit 12, above the eleven recipe slots.
local DIFFICULTY_BIT = 0x2000 -- Bits 13–15 are reserved for the ceiling.
local CODES = { objective = "o", turnIn = "t", pickup = "p" }
local KINDS = { o = "objective", t = "turnIn", p = "pickup" }
local STAGE = { pickup = 1, objective = 2, turnIn = 3 }
local COLORS = { { 1, .64, .26 }, { .83, .62, 1 }, { .53, .94, .48 }, { 1, .55, .75 }, { .50, .71, 1 } }
local SendResult = Enum and Enum.SendAddonMessageResult
    or { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, GeneralError = 9, AddOnMessageLockdown = 11 }
local EMPTY = {}

local options, project, refresh, registered
local personalOptions
local active, roster, lastRosterCheck, sendFailure
local offers, received, localOffer, localStages, ordered, orderKey, published, current
local customOrder, destinations, shareCandidates
local skipped, requested, difficultyPending = {}, {}, {}
local lastSent, sentAt, nextSend
local sharedSettings, settingsSent, settingsSentAt, nextSettingsSend, sentPriorities
local outgoingSettings, incomingParts
local refreshSettings, readSelections
local diagnostics, diagnosticKey
local DIAGNOSTICS_LIMIT = 12

-- Keep the bit positions stable. Only route preferences travel over the wire.
local FLAGS = {
    { "partyNearbyOnly" }, { "completionist" }, { "includeDungeonQuests", true },
    { "stickToRoads" }, { "terrainRouting", true }, { "hearthstoneRouting", true }, { "flightRouting", true },
    { "vendorRouting" }, { "hearthstoneBindSuggestions" }, { "gatheringDetours" },
    { "keepQuestAreaHighlights", true }, { "autoDungeonFocus", true },
    { "ignoreGreenPriority" },
}
local SORTS = { log = true, route = true, distance = true, xp = true, gold = true, name = true, teammates = true, items = true }

local function Readable(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

local function ID(value)
    return Readable(value, "number") and value > 0 and value <= 0x7fffffff and value % 1 == 0
end

local function Coordinate(value)
    return Readable(value, "number") and value >= 0 and value <= 1
end

local function Includes(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

local function Checksum(key)
    local hash = 0
    for index = 1, #key do hash = (hash * 31 + key:byte(index)) % 0x100000000 end
    return ("%08x"):format(hash)
end

local function DungeonKey(key)
    if not Readable(key, "string") or #key > 64 or key:find("[,/%c|]") then return end
    local locations = addon.QuestieLocations
    if locations and locations.DungeonLabel(key) then return key end
end

local function EncodeSettings()
    local flags, professions, gathering = 0, EXTENDED_BIT, 0
    for index, field in ipairs(FLAGS) do
        local value = options[field[1]]
        if value == true or (value == nil and field[2]) then flags = flags + 2 ^ (index - 1) end
    end
    for index, id in pairs(addon.ProfessionKnowledge and addon.ProfessionKnowledge.RecipeSkills or EMPTY) do
        if options.recipeProfessions and options.recipeProfessions[id] then professions = professions + 2 ^ (index - 1) end
    end
    for index, kind in ipairs(addon.Gathering and addon.Gathering.Types or EMPTY) do
        if options.gatheringTypes and options.gatheringTypes[kind] then gathering = gathering + 2 ^ (index - 1) end
    end
    local dungeon, locations
    if readSelections then dungeon, locations = readSelections() end
    local areas = {}
    for key in pairs(locations or EMPTY) do
        if ID(key) then areas[#areas + 1] = ("%x"):format(key)
        elseif key == "other" or DungeonKey(key) then areas[#areas + 1] = "_" .. key end
    end
    table.sort(areas)
    -- Preserve the old trail field ("all") without transmitting this character's map slider.
    if addon.Tracker and addon.Tracker.routeLock then professions = professions + LOCK_BIT end
    professions = professions + DIFFICULTY_BIT * router.DifficultyRank(options.questDifficulty)
    -- Older clients read these as Route order. The retired trail field
    -- used lowercase hex, leaving uppercase codes for new travel strategies.
    local trail = options.partyQuestSort == "areas" and "B" or options.partyQuestSort == "travel" and "A" or "b"
    -- A/B exhaust the uppercase values understood by older readers. Pair
    -- B with Nearest first for regional routes so they can still follow along.
    local sort = SORTS[options.partyQuestSort] and options.partyQuestSort or "route"
    if options.partyQuestSort == "region" then sort, trail = "distance", "B" end
    -- Older followers still understand the base setting and leader's itinerary.
    if options.partyQuestSort == "difficulty" then sort, trail = "distance", "A" end
    return ("%x,%s,%d,%s,%x,%x,%s,%s"):format(flags, sort,
        options.partyNearbyRange or 1000, trail, professions, gathering,
        dungeon and DungeonKey(dungeon) or "", table.concat(areas, "/"))
end

local function DecodeSettings(body)
    local flags, sort, range, trail, professions, gathering, dungeon, areas =
        body:match("^(%x+),(%a+),(%d+),(%x),(%x+),(%x),([^,]*),([^,]*)$")
    if not sort or not SORTS[sort] then return end
    if sort == "distance" and trail == "B" then sort = "region" end
    if sort == "distance" and trail == "A" then sort = "difficulty" end
    if sort == "route" and trail == "B" then sort = "areas" end
    if sort == "route" and trail == "A" then sort = "travel" end
    flags, range, trail = tonumber(flags, 16), tonumber(range), tonumber(trail, 16)
    professions, gathering = tonumber(professions, 16), tonumber(gathering, 16)
    if flags >= 2 ^ #FLAGS or range < 250 or range > 5000 or trail > 11 or professions >= 0x10000
        or gathering > 7 or (dungeon ~= "" and not DungeonKey(dungeon)) then return end
    local difficulty = math.floor(professions / DIFFICULTY_BIT)
    local ceiling = router.DifficultyBands[difficulty]
    if difficulty > 0 and not ceiling then return end
    local values = { partyQuestSort = sort, partyNearbyRange = range,
        dungeonFocus = dungeon ~= "" and dungeon or false, recipeProfessions = {}, gatheringTypes = {}, areas = {},
        questDifficulty = ceiling, routeLocked = Includes(professions, LOCK_BIT),
        extendedRoutes = Includes(professions, EXTENDED_BIT) }
    for index, field in ipairs(FLAGS) do values[field[1]] = Includes(flags, 2 ^ (index - 1)) end
    for index, id in pairs(addon.ProfessionKnowledge and addon.ProfessionKnowledge.RecipeSkills or EMPTY) do
        if Includes(professions, 2 ^ (index - 1)) then values.recipeProfessions[id] = true end
    end
    for index, kind in ipairs(addon.Gathering and addon.Gathering.Types or EMPTY) do
        values.gatheringTypes[kind] = Includes(gathering, 2 ^ (index - 1))
    end
    if areas ~= "" then
        for token in (areas .. "/"):gmatch("([^/]*)/") do
            local key = token:match("^_(.+)$")
            if key then
                if key ~= "other" and not DungeonKey(key) then return end
            else
                key = token:match("^%x+$") and tonumber(token, 16)
                if not ID(key) then return end
            end
            values.areas[key] = true
        end
    end
    return values
end

function PartyPlan.LeaderOptions()
    return sharedSettings and sharedSettings.values
end

function PartyPlan.RouteOptions(saved)
    return PartyPlan.LeaderOptions() or (saved == personalOptions and options) or saved
end

local function SetSharedSettings(snapshot)
    local previous = PartyPlan.LeaderOptions()
    sharedSettings = snapshot
    if refreshSettings and (previous or snapshot) then
        refreshSettings(previous or options, PartyPlan.RouteOptions(options))
    end
end

local function StepKey(stop)
    return stop.questID .. ":" .. stop.kind
end

function PartyPlan.ObjectiveMask(stop)
    if stop.kind ~= "objective" or stop.fieldStep then return 0 end
    if stop.objectiveIndex and stop.objectiveIndex <= 16 then return 2 ^ (stop.objectiveIndex - 1) end
    local api = _G.C_QuestLog
    if not (api and api.GetQuestObjectives) then return 0 end
    local ok, objectives = pcall(api.GetQuestObjectives, stop.questID)
    if not ok or not Readable(objectives, "table") or (_G.issecrettable and _G.issecrettable(objectives))
        or #objectives > 16 then return 0 end
    local mask = 0
    for index, objective in ipairs(objectives) do
        if not Readable(objective, "table") or (_G.issecrettable and _G.issecrettable(objective)) then return 0 end
        local have, need, _, finished = router.ObjectiveProgress(objective)
        if finished ~= true and not (need and need > 0 and have and have >= need) then
            if type(finished) ~= "boolean" and not (have and need and need > 0) then return 0 end
            mask = mask + 2 ^ (index - 1)
        end
    end
    return mask
end

local function Encode(stops, withObjectives, limit)
    local rows = {}
    for index, stop in ipairs(stops) do
        if limit and index > limit then break end
        rows[index] = string.format("%x,%x,%03x%03x,%s%x", stop.questID, stop.mapID,
            math.floor(stop.x * MAP_SCALE + .5), math.floor(stop.y * MAP_SCALE + .5), CODES[stop.kind],
            withObjectives and PartyPlan.ObjectiveMask(stop) or stop.owners or 0)
    end
    return table.concat(rows, ";")
end

local function Decode(body, maxOwners, withObjectives)
    local stops = {}
    if body == "" then return stops end
    -- Only decode a complete snapshot. Reject partial records and unsupported kinds.
    for row in (body .. ";"):gmatch("([^;]*);") do
        local id, map, x, y, code, mask = row:match("^(%x+),(%x+),(%x%x%x)(%x%x%x),([otp])(%x+)$")
        id, map, mask = id and tonumber(id, 16), map and tonumber(map, 16), mask and tonumber(mask, 16)
        if not (ID(id) and ID(map) and mask) or #stops == MAX_STOPS then return end
        if withObjectives then
            if mask > 0xffff or (code ~= "o" and mask ~= 0) then return end
        elseif mask > maxOwners or (maxOwners > 0 and mask == 0) then return end
        stops[#stops + 1] = { questID = id, mapID = map, x = tonumber(x, 16) / MAP_SCALE,
            y = tonumber(y, 16) / MAP_SCALE, kind = KINDS[code], owners = withObjectives and 0 or mask,
            objectives = withObjectives and mask > 0 and mask or nil }
    end
    return stops
end

local function Enabled()
    return active and options and options.partyRoute == true
end

function PartyPlan.ControlsLocked()
    if not Enabled() then return false end
    if roster then return roster.player ~= roster.leader and not roster.leader.offline end
    local channel = addon.PartyQuestChat.PartyChannel()
    if not channel then return false end
    local category = channel == "INSTANCE_CHAT" and LE_PARTY_CATEGORY_INSTANCE or _G.LE_PARTY_CATEGORY_HOME
    local leading = _G.UnitIsGroupLeader and _G.UnitIsGroupLeader("player", category)
    return not (Readable(leading, "boolean") and leading)
end

function PartyPlan.CanEdit()
    return not PartyPlan.ControlsLocked()
end

local function RegisteredSender()
    local api = _G.C_ChatInfo
    return registered and api and api.SendAddonMessage
end

local function Register()
    local api = _G.C_ChatInfo
    if registered or not (api and api.RegisterAddonMessagePrefix and api.SendAddonMessage) then return end
    local ok, result = pcall(api.RegisterAddonMessagePrefix, PREFIX)
    -- Forever reports success or a previously registered prefix using enum values 0 and 1.
    registered = ok and ((Readable(result, "number") and (result == 0 or result == 1))
        or (Readable(result, "boolean") and result))
    if not registered and api.IsAddonMessagePrefixRegistered then
        local checked, present = pcall(api.IsAddonMessagePrefixRegistered, PREFIX)
        registered = checked and Readable(present, "boolean") and present
    end
    return registered
end

local function Send(kind, body)
    local send = RegisteredSender()
    if not (roster and send) then return SendResult.GeneralError end
    local message = kind .. roster.signature .. ":" .. body
    if #message > MAX_MESSAGE then return SendResult.GeneralError end
    -- Use the result for this channel. Forever's realm-wide chat flag can be set
    -- while direct addon messages still work.
    local ok, result = pcall(send, PREFIX, message, roster.channel)
    if ok and Readable(result, "number") then return result end
    if ok and Readable(result, "boolean") and result then return SendResult.Success end
    return SendResult.GeneralError
end

local function Fragment(body, checksum, index, count)
    local part = body:sub((index - 1) * FRAGMENT_SIZE + 1, index * FRAGMENT_SIZE)
    return ("%s%02x%02x%s"):format(checksum, index, count, part)
end

-- At most six messages for forty rows, including maximum-width IDs.
-- A failed send retries the snapshot on the normal throttle timer.
local function SendRoute(kind, body)
    if #body <= MAX_MESSAGE - 10 then return Send(kind, body) end
    local count, checksum = math.ceil(#body / FRAGMENT_SIZE), Checksum(body)
    for index = 1, count do
        local result = Send(kind == "P" and "R" or "Y", Fragment(body, checksum, index, count))
        if result ~= SendResult.Success then return result end
    end
    return SendResult.Success
end

local function SendSettings(body)
    if #body <= MAX_MESSAGE - 10 then
        outgoingSettings = nil
        return Send("S", body), true
    end
    local count = math.ceil(#body / FRAGMENT_SIZE)
    if count > MAX_FRAGMENTS then return SendResult.GeneralError end
    if not outgoingSettings or outgoingSettings.body ~= body then
        outgoingSettings = { body = body, checksum = Checksum(body), index = 1 }
    end
    local index = outgoingSettings.index
    local result = Send("F", Fragment(body, outgoingSettings.checksum, index, count))
    if result == SendResult.Success then
        if index == count then outgoingSettings = nil
        else outgoingSettings.index = index + 1 end
    end
    return result, index == count
end

local function CollectParts(key, body)
    local checksum, index, count, part = body:match("^(%x%x%x%x%x%x%x%x)(%x%x)(%x%x)(.+)$")
    index, count = index and tonumber(index, 16), count and tonumber(count, 16)
    if not index or count < 2 or count > MAX_FRAGMENTS or index < 1 or index > count
        or #part > FRAGMENT_SIZE or (index < count and #part ~= FRAGMENT_SIZE) then return end
    local pending = incomingParts[key]
    if not pending or pending.checksum ~= checksum or pending.count ~= count then
        pending = { checksum = checksum, count = count, parts = {}, received = 0 }
        incomingParts[key] = pending
    end
    if not pending.parts[index] then pending.received = pending.received + 1 end
    pending.parts[index] = part
    if pending.received == count then
        incomingParts[key] = nil
        local snapshot = table.concat(pending.parts)
        if Checksum(snapshot) == checksum then return snapshot end
    end
end

local function Throttled()
    return sendFailure ~= nil and (sendFailure == SendResult.AddonMessageThrottle or sendFailure == SendResult.ChannelThrottle)
end

local function SendingBlocked()
    return sendFailure ~= nil and not Throttled()
end

local function AddAlias(aliases, name, member)
    if not Readable(name, "string") or name == "" then return end
    local key = name:lower()
    if aliases[key] == nil then aliases[key] = member
    elseif aliases[key] ~= member then aliases[key] = false end
end

local function ReadRoster()
    local channel = addon.PartyQuestChat.PartyChannel()
    if not (channel and UnitGUID and _G.UnitIsGroupLeader and UnitFullName) then return end
    local category = channel == "INSTANCE_CHAT" and LE_PARTY_CATEGORY_INSTANCE or _G.LE_PARTY_CATEGORY_HOME
    local members, aliases, leader, player = {}, {}
    for index = 0, 4 do
        local unit = index == 0 and "player" or "party" .. index
        local guid = UnitGUID(unit)
        if Readable(guid, "string") and guid ~= "" then
            local first, last = UnitFullName(unit)
            if not Readable(first, "string") or first == "" then return end
            last = Readable(last, "string") and last ~= "" and last or nil
            local name = first
            if last and first:sub(-#last - 1) ~= " " .. last then name = first .. " " .. last end
            local member = { guid = guid, name = name, unit = unit }
            if index > 0 and UnitIsConnected then
                local connected = UnitIsConnected(unit)
                if Readable(connected, "boolean") then member.offline = not connected end
            end
            members[#members + 1] = member
            local leading = _G.UnitIsGroupLeader(unit, category)
            if Readable(leading, "boolean") and leading then leader = member end
            if index == 0 then player = member end
            AddAlias(aliases, first, member)
            AddAlias(aliases, name, member)
            if last then AddAlias(aliases, first .. "-" .. last, member) end
        end
    end
    if not (leader and player and #members >= 2) then return end
    local count = _G.GetNumSubgroupMembers and _G.GetNumSubgroupMembers(category)
    if Readable(count, "number") and #members ~= count + 1 then return end
    table.sort(members, function(a, b) return a.guid < b.guid end)
    local identifiers = { channel, leader.guid }
    for index, member in ipairs(members) do
        member.bit, member.color, member.slot = 2 ^ (index - 1), COLORS[index], index
        identifiers[#identifiers + 1] = member.guid
    end
    -- Slot indexes are derived locally. The packet includes a roster checksum so
    -- a delayed snapshot cannot assign its colors to a different group.
    local key = table.concat(identifiers, "/")
    return { key = key, signature = Checksum(key), channel = channel, leader = leader, player = player,
        members = members, aliases = aliases }
end

local function Reset()
    options = personalOptions
    if addon.PartyWaypoints then addon.PartyWaypoints.Reset() end
    customOrder, destinations, shareCandidates = nil, {}, nil
    offers, skipped, requested, difficultyPending = {}, {}, {}, {}
    received, localOffer, localStages, ordered, orderKey, published, current = nil, nil, nil, nil, nil, nil, nil
    lastSent, sentAt, nextSend, sendFailure = nil, nil, 0, nil
    settingsSent, settingsSentAt, nextSettingsSend, sentPriorities = nil, nil, 0, nil
    outgoingSettings, incomingParts = nil, {}
    diagnosticKey = nil
    SetSharedSettings(nil)
end

-- Keep disconnected players in the wire roster so owner bits and colors
-- stay stable. Trim old leader plans locally while awaiting a new order.
local function RemoveOfflineOwners(plan)
    local changed
    for index = #plan.rows, 1, -1 do
        local row = plan.rows[index]
        for _, member in ipairs(roster.members) do
            if member.offline and Includes(row.owners, member.bit) then
                row.owners = row.owners - member.bit
                changed = true
            end
        end
        if row.owners == 0 then table.remove(plan.rows, index) end
    end
    if changed then plan.body = Encode(plan.rows) end
end

local function UpdateRoster()
    local nextRoster = Enabled() and ReadRoster()
    lastRosterCheck = GetTime()
    if not roster and not nextRoster then return end
    if roster and nextRoster and roster.key == nextRoster.key then
        local changed
        for index, member in ipairs(roster.members) do
            member.unit = nextRoster.members[index].unit
            local offline = nextRoster.members[index].offline
            -- A restricted or missing connection flag is not a reconnect.
            if offline ~= nil and offline ~= (member.offline == true) then
                member.offline, changed = offline, true
                if offline then
                    offers[member.guid], incomingParts[member.guid] = nil, nil
                    if addon.PartyShare then addon.PartyShare.ForgetPeer(member.guid) end
                    if addon.PartyJokes then addon.PartyJokes.ForgetPeer(roster, member) end
                end
            end
        end
        if not changed then return end
        if not next(offers) then customOrder = nil end
        ordered, orderKey, published, current = nil, nil, nil, nil
        lastSent, settingsSent = nil, nil
        if roster.leader.offline then
            roster.joining = nil
            if addon.PartyWaypoints then addon.PartyWaypoints.Reset() end
            localOffer, localStages = nil, nil
            received, incomingParts = nil, {}
            SetSharedSettings(nil)
        elseif received then
            RemoveOfflineOwners(received)
        end
        refresh()
        return
    end
    roster = nextRoster or nil
    Reset()
    if roster and addon.PartyJokes then addon.PartyJokes.Update() end
    refresh()
end

local function StopSharing()
    if roster then Send("L", "") end
    roster = nil
    Reset()
end

local function InSameSpace(a, b)
    return a.mapID == b.mapID or (a.continentID and a.continentID == b.continentID
        and a.worldX and a.worldY and b.worldX and b.worldY)
end

local function PlanLimit()
    local value = options.partyStopLimit
    return ID(value) and value <= MAX_STOPS and value or MAX_STOPS
end

function PartyPlan.SetStopLimit(value)
    if not Enabled() or not PartyPlan.IsLeader() or not ID(value) or value > MAX_STOPS then return end
    if value == PlanLimit() then return end
    options.partyStopLimit = value
    refresh()
end

local function ValidGoal(stop, start)
    return stop and CODES[stop.kind] and ID(stop.questID) and ID(stop.mapID)
        and Coordinate(stop.x) and Coordinate(stop.y) and InSameSpace(start, stop)
end

local function LocalGoals(route, priorities, start, ranks)
    local needs, seen = {}, {}
    local function Add(stop)
        if not ValidGoal(stop, start) then return end
        local key = StepKey(stop)
        if stop.objectiveIndex then key = key .. ":" .. stop.objectiveIndex end
        if not seen[key] and #needs < MAX_STOPS then
            needs[#needs + 1], seen[key] = stop, true
        end
    end
    -- A dragged quest may be beyond even the personal proposal cutoff
    -- when the log is full and pickup stops are interleaved.
    if ranks then
        local preferred = {}
        local function Prefer(stop)
            if not CODES[stop.kind] then return end
            local key = "party:" .. StepKey(stop) .. ":" .. roster.player.bit
            local rank = ranks[key] or ranks[key .. ":" .. PartyPlan.ObjectiveMask(stop)]
            if rank then preferred[#preferred + 1] = {rank = rank, stop = stop} end
        end
        for _, stop in pairs(priorities) do if not stop.objectiveIndex then Prefer(stop) end end
        for _, stop in ipairs(route) do if stop.objectiveIndex then Prefer(stop) end end
        table.sort(preferred, function(a, b) return a.rank < b.rank end)
        for _, entry in ipairs(preferred) do Add(entry.stop) end
    end
    for _, stop in ipairs(route) do
        if stop.objectiveIndex then
            Add(stop)
        else
            for _, id in ipairs(stop.questIDs) do Add(priorities[id]) end
        end
        for _, pickup in ipairs(stop.pickups or EMPTY) do Add(pickup) end
        if #needs == MAX_STOPS then break end
    end
    return needs
end

local function MakePoint(row, destination)
    local site = destination or row
    local point = project(site.mapID, site.x, site.y)
    point.partyOrigin = destination and row or row.partyOrigin
    point.questID, point.kind, point.owners = row.questID, row.kind, row.owners
    point.objectives = row.objectives
    point.difficultyKey, point.difficultyReason = row.difficultyKey, row.difficultyReason
    point.label = StepKey(point)
    point.turnInCount = point.kind == "turnIn" and 1 or 0
    return point
end

local function NearbySameStep(a, b)
    -- Compare the proposed sites even when the leader moved the shared pin.
    a, b = a.partyOrigin or a, b.partyOrigin or b
    if a.questID ~= b.questID or a.kind ~= b.kind or a.mapID ~= b.mapID then return false end
    -- A sweep's entry can differ for two players working on the same objectives.
    if a.objectives and b.objectives then return a.objectives == b.objectives end
    local radius = a.kind == "objective" and 40 or 8
    return router.Distance(a, b) <= radius
end

local function IsSkipped(point)
    for _, skippedStop in ipairs(skipped[StepKey(point)] or EMPTY) do
        if NearbySameStep(skippedStop, point) then return true end
    end
    return false
end

local function RequestQuestData(id)
    local api = _G.C_QuestLog
    if api and api.RequestLoadQuestByID then pcall(api.RequestLoadQuestByID, id) end
end

local function CollectStops(start, own, context)
    local distinct, lists = {}, {}
    local eligible, pending = {}, {}
    -- Local proposals have already passed the ceiling using the quest log's level hints.
    if context then
        for _, row in ipairs(own) do eligible[row.questID] = true end
    end
    local difficulty = router.UsesSort(options, "difficulty") and context
    local function MeetsCeiling(id)
        if not options.questDifficulty then return true end
        if eligible[id] == nil then
            local band = router.QuestDifficulty(id, nil, context)
            eligible[id] = router.WithinDifficulty(band, options.questDifficulty)
            if not band then
                pending[id] = true
                if not difficultyPending[id] then RequestQuestData(id) end
            end
        end
        return eligible[id]
    end
    lists[1] = { member = roster.player, rows = own }
    for _, member in ipairs(roster.members) do
        local offer = offers[member.guid]
        if offer then lists[#lists + 1] = { member = member, rows = offer.rows } end
    end

    -- Combine proposals in round-robin order. Keep the full set long enough
    -- to find prerequisites beyond the combined itinerary limit.
    for index = 1, MAX_STOPS do
        for _, list in ipairs(lists) do
            local row = list.rows[index]
            if row then
                local point = MakePoint(row)
                if InSameSpace(start, point) and (not start.inRegion or start.inRegion(point)
                    or row.kind ~= "pickup" and start.returnChain and start.returnChain(row.questID, row.kind == "objective"))
                    and not IsSkipped(point) and MeetsCeiling(row.questID) then
                    local match
                    for _, prior in ipairs(distinct) do
                        if NearbySameStep(prior, point) then match = prior break end
                    end
                    if match then
                        if point.difficultyKey then
                            match.difficultyKey, match.difficultyReason = point.difficultyKey, point.difficultyReason
                        end
                        if not Includes(match.owners, list.member.bit) then match.owners = match.owners + list.member.bit end
                    else
                        point.owners = list.member.bit
                        if difficulty and not point.difficultyKey then
                            -- Teammate-only proposals carry no local combat or progress data.
                            point.difficulty = router.QuestDifficulty(row.questID, nil, difficulty)
                        end
                        distinct[#distinct + 1] = point
                    end
                end
            end
        end
    end
    -- Merge the original proposals first so a manual move cannot split a
    -- shared objective. Order and publish the adjusted coordinates together.
    if next(destinations) then
        for index, stop in ipairs(distinct) do
            for origin, destination in pairs(destinations) do
                if NearbySameStep(origin, stop) and InSameSpace(start, destination)
                    and (not start.inRegion or start.inRegion(destination)) then
                    distinct[index] = MakePoint(stop, destination)
                    break
                end
            end
        end
    end
    difficultyPending = pending
    return distinct
end

local function EarlierStage(a, b, ancestors)
    if a.questID ~= b.questID then
        return ancestors[b.questID][a.questID] and not ancestors[a.questID][b.questID]
    end
    if a.kind ~= b.kind then return STAGE[a.kind] < STAGE[b.kind] end
    if not (a.objectives and b.objectives and a.objectives > b.objectives) then return false end
    local bit = 1
    while bit <= b.objectives do
        if Includes(b.objectives, bit) and not Includes(a.objectives, bit) then return false end
        bit = bit * 2
    end
    return true
end

local function CatchUpLinks(stops, revision)
    local ancestors, waiting, catchUp = {}, {}, {}
    for _, stop in ipairs(stops) do
        local id = stop.questID
        if not ancestors[id] then
            ancestors[id] = revision > 0 and addon.QuestieLocations.RequiredQuestAncestors(id, revision) or EMPTY
        end
    end
    for _, earlier in ipairs(stops) do
        for _, later in ipairs(stops) do
            if earlier.owners ~= later.owners and EarlierStage(earlier, later, ancestors) then
                for _, member in ipairs(roster.members) do
                    if Includes(earlier.owners, member.bit) and not Includes(later.owners, member.bit) then
                        local prerequisites = waiting[later] or {}
                        prerequisites[#prerequisites + 1] = earlier
                        waiting[later], catchUp[earlier] = prerequisites, true
                        break
                    end
                end
            end
        end
    end
    return waiting, catchUp
end

local function ParentsIncluded(parents, included)
    for _, stop in ipairs(parents or EMPTY) do
        if not included[stop] then return false end
    end
    return true
end

local function QuestTitle(id, localStop, pending)
    if localStop then return localStop.title end
    local api = _G.C_QuestLog
    if api and api.GetTitleForQuestID then
        local ok, title = pcall(api.GetTitleForQuestID, id)
        if ok and Readable(title, "string") and title ~= "" then return title end
    end
    if api and api.RequestLoadQuestByID then
        if not requested[id] and not pending[id] then RequestQuestData(id) end
        pending[id] = true
    end
    return "Quest " .. id
end

local function RankWave(wave, start, priorities, strategies, needsHubs)
    local pending = {}
    local locations = addon.QuestieLocations
    for _, stop in ipairs(wave) do
        local own = priorities[stop.questID]
        if strategies then
            stop.logIndex = own and own.logIndex
            stop.sharedCount = 0
            for _, member in ipairs(roster.members) do
                if Includes(stop.owners, member.bit) then stop.sharedCount = stop.sharedCount + 1 end
            end
            if router.UsesSort(options, "name") then stop.title = QuestTitle(stop.questID, own, pending) end
            if own and own.kind == stop.kind then
                stop.xpGroup, stop.completionWork = own.xpGroup, own.completionWork
                -- Personal bank errands are never in the shared itinerary.
                if own.itemSource == "bags" then stop.itemSource = "bags" end
            end
        end
        if needsHubs and stop.kind == "objective" then
            stop.xpTurnIn = own and own.xpTurnIn
            if not stop.xpTurnIn and locations and locations.FindTurnIn then
                local hub = locations.FindTurnIn(stop.questID, stop, project)
                if hub then stop.xpTurnIn = project(hub.mapID, hub.x, hub.y) end
            end
        end
    end
    if strategies then return router.OrderByPriority(wave, start, strategies, router.RouteDistance) end
    return router.OrderByArea(wave, start, router.RouteDistance)
end

local function BuildOrder(start, own, manual, revision, context, lock, recalculate, limit, priorities)
    local distinct = CollectStops(start, own, context)
    local waiting, catchUp = CatchUpLinks(distinct, revision)
    local selected, admitted, route, placed = {}, {}, {}, {}
    if manual then
        for _, stop in ipairs(distinct) do
            if NearbySameStep(stop, manual) then
                selected[1], admitted[stop], route[1], placed[stop] = stop, true, stop, true
                break
            end
        end
    end
    -- Keep dragged and locked stops ahead of the cutoff, subject to prerequisites.
    local followUps = lock and router.LockedFollowUps(distinct, lock.party, lock.turnedIn)
    local saved = lock and lock.party or not recalculate and customOrder
    if saved and next(saved) then
        local ranks = router.ApplyCustomOrder(distinct, saved, nil, true)
        local visiting = {}
        local function Reserve(stop)
            if admitted[stop] or visiting[stop] or #selected == limit then return end
            visiting[stop] = true
            for _, parent in ipairs(waiting[stop] or EMPTY) do Reserve(parent) end
            visiting[stop] = nil
            if #selected < limit and ParentsIncluded(waiting[stop], admitted) then
                selected[#selected + 1], admitted[stop] = stop, true
            end
        end
        for _, stop in ipairs(distinct) do
            if ranks[stop] == math.huge or #selected == limit then break end
            Reserve(stop)
        end
        if followUps and next(followUps) then
            for _, stop in ipairs(distinct) do
                if followUps[stop.questID] and stop.kind ~= "pickup" then Reserve(stop) end
            end
        end
    end
    -- Give linked stages room in the itinerary before filling it with ordinary work.
    local function Admit(priority)
        local added
        repeat
            added = false
            for _, stop in ipairs(distinct) do
                if #selected == limit then return end
                local tier = catchUp[stop] and 1 or waiting[stop] and 2 or 3
                if tier == priority and not admitted[stop] and ParentsIncluded(waiting[stop], admitted) then
                    selected[#selected + 1], admitted[stop], added = stop, true, true
                end
            end
        until not added
    end
    Admit(1)
    Admit(2)
    Admit(3)

    local strategies = router.PriorityOrder(options) or (options.partyQuestSort == "travel" and router.Strategies(options))
    local previous = not recalculate and not strategies and ordered and ordered[1]
    if not lock and customOrder then
        customOrder = router.RemainingCustomOrder(distinct, customOrder)
        if not customOrder then previous = nil end
    end
    local ranks = lock and lock.party or not recalculate and customOrder
    local byArea = router.UsesSort(options, "areas") or router.UsesSort(options, "region")
    local groupFollowUps = byArea or options.partyQuestSort == "travel"
    local needsHubs = byArea or router.UsesSort(options, "xp") or router.UsesSort(options, "gold")
    while #route < #selected do
        local wave, best = {}, math.huge
        for _, stop in ipairs(selected) do
            if not placed[stop] and ParentsIncluded(waiting[stop], placed) then
                -- Once the prerequisite is placed, its follow-up can join
                -- the rest of its area instead of requiring a final trip.
                local priority = ranks and 1 or catchUp[stop] and 1 or waiting[stop] and not groupFollowUps and 3 or 2
                if priority < best then wave, best = {}, priority end
                if priority == best then wave[#wave + 1] = stop end
            end
        end
        if #wave == 0 then break end
        -- Keep the current target if it still belongs in the earliest group.
        if not ranks and #route == 0 and previous then
            for index, stop in ipairs(wave) do
                if NearbySameStep(stop, previous) then
                    route[1], placed[stop] = table.remove(wave, index), true
                    break
                end
            end
        end
        if ranks then
            -- Recheck prerequisites after each step, even in a hand-ordered plan.
            router.ApplyCustomOrder(wave, ranks, nil, lock)
            route[#route + 1], placed[wave[1]] = wave[1], true
        else
            local origin = route[#route] or start
            local sorted = (strategies or byArea) and RankWave(wave, origin, priorities, strategies, needsHubs)
                or router.Optimize(wave, origin, router.RouteDistance)
            for _, stop in ipairs(sorted) do
                route[#route + 1], placed[stop] = stop, true
            end
        end
    end
    if lock then router.FitLockedFollowUps(route, start, lock.party, followUps, nil, waiting, manual) end
    return route
end

local function SameSite(localStop, row)
    return localStop.mapID == row.mapID
        and math.floor(localStop.x * MAP_SCALE + .5) / MAP_SCALE == row.x
        and math.floor(localStop.y * MAP_SCALE + .5) / MAP_SCALE == row.y
end

local function DisplayPlan(rows, localStops, own)
    local stops, pending, used = {}, {}, {}
    for index, row in ipairs(rows) do
        local ok, map = pcall(C_Map.GetMapInfo, row.mapID)
        if not ok or not Readable(map, "table") then return end
        local stop = MakePoint(row)
        if stop.partyOrigin then
            stop.movedDestination, stop.locationSource = true, "Custom farming location"
        end
        local names, members = {}, {}
        for _, member in ipairs(roster.members) do
            if Includes(row.owners, member.bit) then
                names[#names + 1] = member.name
                members[#members + 1] = member
            end
        end
        stop.partyMembers = table.concat(names, ", ")
        stop.partyMemberDetails = members
        stop.partyColor = #members == 1 and members[1].color or nil
        local localStop = localStops[StepKey(row)]
        stop.partyForYou = localStop ~= nil and Includes(row.owners, roster.player.bit)
        -- The leader retains objective masks. Received itineraries contain
        -- coordinates and owner bits only, so match exact transmitted sites.
        if stop.partyForYou and localStop.objectiveIndex then
            for _, candidate in ipairs(own) do
                if candidate.questID == row.questID and candidate.objectiveIndex and not used[candidate]
                    and (row.objectives and PartyPlan.ObjectiveMask(candidate) == row.objectives
                        or not row.objectives and SameSite(candidate, row)) then
                    localStop, used[candidate] = candidate, true
                    stop.objectiveIndex, stop.targetLabel = candidate.objectiveIndex, candidate.targetLabel
                    break
                end
            end
        end
        -- Party packets carry coordinates, not creature IDs. Reuse our
        -- target only when this is the same site at the transmitted precision.
        if stop.partyForYou and SameSite(localStop, row) then
            stop.npcID, stop.turnInGiver = localStop.npcID, localStop.turnInGiver
        end
        -- A shared pickup or hand-in can be rounded or merged with a
        -- nearby report for the same giver. Keep our local floor data
        -- without transmitting measurements or applying them to moved pins.
        if stop.partyForYou and not stop.partyOrigin and (row.kind == "pickup" or row.kind == "turnIn")
            and NearbySameStep(localStop, stop) then
            stop.floorNumber, stop.floorSite = localStop.floorNumber, localStop.floorSite
            stop.floorHeight, stop.floorHint = localStop.floorHeight, localStop.floorHint
            stop.elevation, stop.elevationMap = localStop.elevation, localStop.elevationMap
            stop.elevationEstimated = localStop.elevationEstimated
        end
        stop.title = QuestTitle(stop.questID, localStop, pending)
        local verb = row.kind == "turnIn" and "Turn in " or row.kind == "pickup" and "Pick up " or ""
        stop.label, stop.questNames = verb .. stop.title, { stop.title }
        stop.questIDs = stop.partyForYou and { stop.questID } or {}
        stop.mapName = Readable(map.name, "string") and map.name or "Unknown zone"
        stop.pickupCount, stop.possiblePickupCount = row.kind == "pickup" and 1 or 0, 0
        if stop.partyForYou and stop.pickupCount > 0 then stop.pickups = { localStop } end
        stops[index] = stop
    end
    requested = pending
    return #stops > 0 and stops or nil
end

function PartyPlan.Apply(route, priorities, start, lock, recalculate)
    current, shareCandidates = nil, nil
    if not (Enabled() and roster and not roster.leader.offline and RegisteredSender()) then return end
    if not start then localOffer, localStages, published, orderKey = "", nil, nil, nil return end
    local ranks = roster.player == roster.leader and not recalculate and (lock and lock.party or customOrder)
    local own = LocalGoals(route, priorities, start, ranks)
    shareCandidates = own
    localOffer = Encode(own, false, LEGACY_STOPS)
    localStages = Encode(own, true)
    local rows, manual
    if roster.player == roster.leader then
        if not next(offers) then
            options = personalOptions
            customOrder, ordered, orderKey, published, difficultyPending = nil, nil, nil, nil, {}
            return
        end
        local first = route[1]
        if first and first.manualNext then
            for _, stop in ipairs(own) do
                if stop.questID == first.manualQuestID then manual = stop break end
            end
        end
        local space = start.continentID and ("world" .. start.continentID) or ("map" .. start.mapID)
        local locations = addon.QuestieLocations
        local revision = locations and locations.PrerequisiteRevision and locations.PrerequisiteRevision() or 0
        local ceiling = options.questDifficulty
        local context = (ceiling or router.UsesSort(options, "difficulty")) and router.DifficultyContext()
        local limit = PlanLimit()
        local strategyKey = options.sortThen and table.concat(router.Strategies(options), ",") or options.partyQuestSort or "route"
        local parts = { space, start.routeRegion or "", start.returnChain and "chains" or "", limit, strategyKey,
            lock and "locked" or "", localStages, manual and StepKey(manual) or "",
            tostring(options.stickToRoads == true), tostring(options.terrainRouting ~= false), revision,
            ceiling or "", context and context.level or "", context and context.greenRange or "" }
        if router.UsesSort(options, "difficulty") then
            -- Kill counts can change without moving a waypoint or finishing a row.
            for _, stop in ipairs(own) do parts[#parts + 1] = stop.difficultyKey or "" end
        end
        if router.UsesSort(options, "items") then
            for _, stop in ipairs(own) do
                if stop.itemSource == "bags" then parts[#parts + 1] = "i" .. stop.questID end
            end
        end
        for _, member in ipairs(roster.members) do
            local offer = offers[member.guid]
            parts[#parts + 1] = offer and (offer.kind .. offer.body) or ""
        end
        local key = table.concat(parts, ":")
        if recalculate or orderKey ~= key or lock and lock.partyChanged then
            if ordered and ordered.strategyKey ~= strategyKey then ordered = nil end
            local proposals = Decode(localStages, 0, true)
            for i, proposal in ipairs(proposals) do
                proposal.difficultyKey, proposal.difficultyReason = own[i].difficultyKey, own[i].difficultyReason
            end
            ordered = BuildOrder(start, proposals, manual, revision, context, lock, recalculate,
                limit, priorities)
            ordered.strategyKey = strategyKey
            if lock then
                router.ExtendLockedOrder(ordered, lock.party)
                lock.partyChanged = nil
            end
            published, orderKey = Encode(ordered), key
        end
        rows = ordered
    else
        rows = received and received.rows
    end
    if not rows or SendingBlocked() then return end
    local localStops = {}
    local function Remember(stop)
        if stop then localStops[StepKey(stop)] = stop end
    end
    for _, stop in pairs(priorities) do Remember(stop) end
    for _, stop in ipairs(own) do Remember(stop) end
    current = DisplayPlan(rows, localStops, own)
    local nextStop = current and current[1]
    if manual and nextStop and nextStop.partyForYou and NearbySameStep(nextStop, manual) then
        nextStop.manualNext, nextStop.manualQuestID = true, manual.questID
    end
    return current
end

function PartyPlan.Current()
    return current
end

function PartyPlan.IsCustom()
    return customOrder ~= nil
end

function PartyPlan.SetCustomOrder(ranks)
    customOrder, orderKey = ranks, nil
end

function PartyPlan.IsLeader()
    return roster ~= nil and roster.player == roster.leader
end

-- This is a display target only. Keep it out of proposals, saved pins,
-- route numbering and the leader's locked itinerary.
local JOIN_COLOR = {1, .78, .12}
local function LeaderPoint(leader, player)
    local unit = leader.unit
    local guid = UnitGUID(unit)
    if not Readable(guid, "string") or guid ~= leader.guid then return end
    if UnitIsConnected then
        local online = UnitIsConnected(unit)
        if not Readable(online, "boolean") or not online then return end
    end
    local map = C_Map.GetBestMapForUnit(unit)
    if not ID(map) then map = player.mapID end
    local pos = C_Map.GetPlayerMapPosition(map, unit)
    if (issecretvalue and issecretvalue(pos)) or not pos then return end
    local x, y = pos:GetXY()
    if not Coordinate(x) or not Coordinate(y) or (x == 0 and y == 0) then return end
    return project(map, x, y)
end

function PartyPlan.JoinWaypoint(player)
    if not Enabled() or not roster or roster.player == roster.leader or roster.leader.offline
        or personalOptions.guideToLeader == false or not player or not player.continentID
        or not player.worldX or not player.worldY or not Coordinate(player.x) or not Coordinate(player.y)
        or (player.x == 0 and player.y == 0) then return end
    local ok, point = pcall(LeaderPoint, roster.leader, player)
    if not ok or not point or point.continentID ~= player.continentID or not point.worldX or not point.worldY then return end
    local yards = router.Distance(player, point)
    if yards ~= yards or yards >= math.huge then return end
    -- Avoid changing targets back and forth as the group moves.
    roster.joining = yards > (roster.joining and 30 or 80)
    if not roster.joining then return end
    point.kind, point.distance, point.color = "join", yards, JOIN_COLOR
    point.title = "Join " .. roster.leader.name
    point.detail = "Only you see this waypoint. Party directions resume within 30 yards."
    point.icon = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
    return point
end

-- A follower can request an edit. The leader checks the live lock again on
-- receipt. This does not grant permission to skip quests or change filters.
function PartyPlan.SharingWaypoints()
    local group = PartyPlan.PairedRoster()
    if group and (sharedSettings or (group.player == group.leader and next(offers))) then return group end
end

function PartyPlan.CanCollaborate()
    return PartyPlan.PairedRoster() and (PartyPlan.IsLeader() or
        (sharedSettings and not sharedSettings.values.routeLocked)) or false
end

function PartyPlan.RequestStrategies(order)
    if not PartyPlan.CanCollaborate() or PartyPlan.IsLeader() then return end
    return Send("K", table.concat(order, ",")) == SendResult.Success
end

function PartyPlan.UsePersonalStrategies()
    options = personalOptions
end

local function AcceptStrategies(body)
    local order, seen = {}, {}
    for id in (body .. ","):gmatch("([^,]*),") do
        if seen[id] or not (SORTS[id] and id ~= "name" or id == "difficulty" or id == "region") then return end
        order[#order+1], seen[id] = id, true
    end
    -- Keep remote choices session-only. Other settings still come from the
    -- leader, even when the remote order has no secondary priorities.
    local previous = options
    options = setmetatable({partyQuestSort=order[1], sortThen=#order > 1 and {unpack(order, 2)} or false},
        {__index=personalOptions, __newindex=personalOptions})
    customOrder, orderKey, settingsSent, nextSettingsSend = nil, nil, nil, 0
    if refreshSettings then refreshSettings(previous, options) end
    refresh()
end

function PartyPlan.RequestDestination(stop, point)
    if not PartyPlan.CanCollaborate() or PartyPlan.IsLeader() or stop.kind ~= "objective" then return end
    local destination = point and ("%d,%.6f,%.6f"):format(point.mapID, point.x, point.y) or ""
    return Send("O", Encode({stop}) .. ":" .. destination) == SendResult.Success
end

local function AcceptDestination(body)
    local key, dest = body:match("^([^:]+):(.*)$")
    if not key then return end
    local match
    for _, stop in ipairs(current or EMPTY) do
        if stop.kind == "objective" and Encode({stop}) == key then
            if match then return end
            match = stop
        end
    end
    if not match then return end
    local point
    if dest ~= "" then
        local map, x, y = dest:match("^(%d+),(%d%.%d+),(%d%.%d+)$")
        map, x, y = tonumber(map), tonumber(x), tonumber(y)
        if not ID(map) or not Coordinate(x) or not Coordinate(y) or x+y == 0 then return end
        local ok, info = pcall(C_Map.GetMapInfo, map)
        if not ok or not Readable(info, "table") then return end
        point = project(map, x, y)
        if not point or not point.worldX or not point.worldY then return end
    end
    if PartyPlan.SetDestination(match, point) then refresh() end
end

-- Insert a log-backed quest that has a location but no shared row yet.
-- The displaced last stop stays in the log and can fill a later opening.
function PartyPlan.InsertQuest(candidate, target, after, start)
    if not PartyPlan.IsLeader() or not current or not start or not ValidGoal(candidate, start)
        or (candidate.kind ~= "objective" and candidate.kind ~= "turnIn") then return end
    target = router.CurrentWaypoint(current, target)
    if not target or not target.partyMembers then return end
    local entry = MakePoint(candidate)
    entry.owners, entry.objectives = roster.player.bit, PartyPlan.ObjectiveMask(candidate)
    if entry.objectives == 0 then entry.objectives = nil end
    local order, at = {}
    for _, stop in ipairs(current) do
        if stop.partyMembers then
            if stop.partyForYou and StepKey(stop) == StepKey(entry) then return end
            if NearbySameStep(stop, entry) then
                entry.owners = entry.owners + stop.owners
                if stop == target then at = #order + 1 end
            else
                order[#order + 1] = stop
                if stop == target then at = #order + (after and 1 or 0) end
            end
        end
    end
    if not at then return end
    if #order >= PlanLimit() then table.remove(order) end
    table.insert(order, math.min(at, #order + 1), entry)
    local removed = skipped[StepKey(entry)]
    if removed then
        for i = #removed, 1, -1 do
            if NearbySameStep(removed[i], entry) then table.remove(removed, i) end
        end
    end
    return router.WaypointOrder(order)
end

function PartyPlan.SetDestination(stop, point)
    if not PartyPlan.IsLeader() or not stop.partyMembers or stop.kind ~= "objective" then return end
    for origin in pairs(destinations) do
        if NearbySameStep(origin, stop) then destinations[origin] = nil end
    end
    if point then
        -- Render exactly the same location on the leader and on receivers.
        local x = math.floor(point.x * MAP_SCALE + .5) / MAP_SCALE
        local y = math.floor(point.y * MAP_SCALE + .5) / MAP_SCALE
        destinations[stop.partyOrigin or stop] = project(point.mapID, x, y)
    end
    orderKey = nil
    return true
end

function PartyPlan.Skip(stop)
    if not PartyPlan.IsLeader() then return end
    local key = StepKey(stop)
    local stops = skipped[key] or {}
    stops[#stops + 1] = stop
    skipped[key], orderKey = stops, nil
    refresh()
end

function PartyPlan.ResetSkips()
    if PartyPlan.CanEdit() then skipped, ordered, orderKey = {}, nil, nil end
end

function PartyPlan.Status()
    if not (options and options.partyRoute == true) then return end
    if not active then return "Quest routing is paused" end
    if not roster then
        return addon.PartyQuestChat.PartyChannel() and "Waiting for the party roster" or "Join a party to coordinate"
    end
    if roster.leader.offline then return "Leader offline · using your personal route" end
    if not RegisteredSender() then return "Party addon message prefix unavailable" end
    if sendFailure then
        if sendFailure == SendResult.AddOnMessageLockdown then return "WoW paused party addon messages" end
        if Throttled() then return "Party messages throttled · retrying" end
        return "Party addon message rejected · code " .. sendFailure
    end
    if current then return "Plan led by", roster.leader end
    if roster.player == roster.leader and not next(offers) then return "Waiting for another QuestLoom player" end
    if roster.player ~= roster.leader and not received then return "Waiting for " .. roster.leader.name .. " to share a plan" end
    return "No shared quest stops here"
end

local function RecordDiagnostics()
    if not (diagnostics and roster) then return end
    local body = published or (received and received.body)
    local parts = { localStages or localOffer or "-", body or "-", tostring(sendFailure), sharedSettings and "S" or "-",
        roster.player == roster.leader and PlanLimit() or "-" }
    for _, member in ipairs(roster.members) do
        local offer = offers[member.guid]
        parts[#parts + 1] = offer and offer.kind .. offer.body or "-"
    end
    local key = table.concat(parts, "/")
    if key == diagnosticKey then return end
    diagnosticKey = key

    local at = GetServerTime and GetServerTime()
    if not Readable(at, "number") then at = time() end
    local lines = {
        ("%s · %s · You are member %d · Leader is member %d"):format(
            date("!%Y-%m-%d %H:%M:%S UTC", at), roster.channel, roster.player.slot, roster.leader.slot),
    }
    if roster.player == roster.leader then lines[#lines + 1] = "Planned stop limit · " .. PlanLimit() end
    if sendFailure then lines[#lines + 1] = "Addon send result " .. sendFailure end
    local function AddRows(label, rows, plan)
        lines[#lines + 1] = label
        if #rows == 0 then lines[#lines + 1] = "  No stops" end
        for index, row in ipairs(rows) do
            local getter = _G.C_QuestLog and _G.C_QuestLog.GetTitleForQuestID
            local title = getter and getter(row.questID)
            if not Readable(title, "string") or title == "" then title = "Quest " .. row.questID end
            local detail = ""
            if plan then
                local members = {}
                for _, member in ipairs(roster.members) do
                    if Includes(row.owners, member.bit) then members[#members + 1] = member.slot end
                end
                detail = " · members " .. table.concat(members, ", ")
            elseif row.objectives then
                local remaining = {}
                for objective = 1, 16 do
                    if Includes(row.objectives, 2 ^ (objective - 1)) then remaining[#remaining + 1] = objective end
                end
                detail = " · remaining objectives " .. table.concat(remaining, ", ")
            end
            lines[#lines + 1] = ("  %d. %s · ID %d · %s · map %d %.1f, %.1f%s"):format(index,
                title:gsub("[%c|]", " "), row.questID, row.kind, row.mapID, row.x * 100, row.y * 100, detail)
        end
    end
    AddRows("Your proposal", localStages and Decode(localStages, 0, true)
        or localOffer and Decode(localOffer, 0) or EMPTY)
    for _, member in ipairs(roster.members) do
        local offer = offers[member.guid]
        if offer then
            local format = offer.kind == "X" and "extended" or "eight-stop format"
            AddRows("Proposal from member " .. member.slot .. " · " .. format, offer.rows)
        end
    end
    AddRows("Leader's itinerary", body and Decode(body, 2 ^ #roster.members - 1) or EMPTY, true)
    if #diagnostics >= DIAGNOSTICS_LIMIT then table.remove(diagnostics, 1) end
    diagnostics[#diagnostics + 1] = table.concat(lines, "\n")
end

function PartyPlan.Report()
    local lines = { "QuestLoom party pairing" }
    if _G.GetBuildInfo then
        local version, build = _G.GetBuildInfo()
        lines[#lines + 1] = "WoW " .. version .. " · build " .. build
    end
    if not diagnostics or #diagnostics == 0 then
        lines[#lines + 1] = "No party pairing activity recorded on this character."
    else
        for index = #diagnostics, 1, -1 do lines[#lines + 1] = "\n" .. diagnostics[index] end
    end
    return table.concat(lines, "\n")
end

function PartyPlan.ShowDiagnostics()
    RecordDiagnostics()
    addon.ShowCopyableReport("QuestLoom party pairing", PartyPlan.Report(), function()
        if diagnostics then for index = #diagnostics, 1, -1 do diagnostics[index] = nil end end
        PartyPlan.ShowDiagnostics()
    end)
end

local function AddItineraryRow(menu, text, members, inline)
    menu:CreateTitle(text):AddInitializer(function(frame)
        local limit = math.min(420, math.max(160, UIParent:GetWidth() - 40))
        local portraitSize, gutter = 15, 10
        local title = frame.fontString
        local lineHeight = math.max(title:GetHeight(), portraitSize + 3)
        local width = math.min(limit, math.ceil(title:GetWidth()))
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", frame, "TOPLEFT")
        title:SetWidth(width)
        title:SetMaxLines(0)
        title:SetWordWrap(true)
        title:SetHeight(0)
        local titleHeight = math.max(lineHeight, math.ceil(title:GetStringHeight()))
        title:SetHeight(titleHeight)

        local indent = inline and 0 or 12
        local x, y = inline and width + gutter or indent, inline and 0 or titleHeight
        local iconWidth = portraitSize + 4
        for _, member in ipairs(members) do
            local name = frame:AttachFontString()
            name:SetFontObject(GameFontHighlightSmall)
            name:SetTextColor(unpack(member.color))
            name:SetTextToFit(member.name)
            local nameWidth = math.min(limit - indent - iconWidth, math.ceil(name:GetWidth()))
            name:SetWidth(nameWidth)
            name:SetHeight(lineHeight)
            local memberWidth = iconWidth + nameWidth
            if x + memberWidth > limit then x, y = indent, y + lineHeight end

            local portrait = frame:AttachTexture()
            portrait:SetSize(portraitSize, portraitSize)
            portrait:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -y - (lineHeight - portraitSize) / 2)
            local unit = _G.UnitTokenFromGUID and _G.UnitTokenFromGUID(member.guid)
            addon.PartyProgress.DrawPortrait(portrait, Readable(unit, "string") and unit or nil)
            name:SetPoint("LEFT", portrait, "RIGHT", 4, 0)

            width = math.max(width, x + memberWidth)
            x = x + memberWidth + gutter
        end
        return width, y + lineHeight
    end)
end

function PartyPlan.Describe(_, party)
    if not options then return end
    local status, leader = PartyPlan.Status()
    if leader then AddItineraryRow(party, status, { leader }, true)
    else party:CreateTitle(status or "Left-click the party icon to pair routes.") end
    if Enabled() and PartyPlan.IsLeader() then
        local limits = party:CreateButton("Planned stops · " .. PlanLimit())
        local function Selected(value) return value == PlanLimit() end
        for value = 1, MAX_STOPS do
            limits:CreateRadio(tostring(value), Selected, PartyPlan.SetStopLimit, value)
        end
        limits:SetScrollMode(math.min(320, .5 * UIParent:GetHeight()))
    end
    party:CreateButton("Copy pairing debug", PartyPlan.ShowDiagnostics)
    local stops = PartyPlan.Current()
    if stops then
        party:CreateDivider()
        for index, stop in ipairs(stops) do
            AddItineraryRow(party, index .. ". " .. stop.label, stop.partyMemberDetails)
        end
        party:SetScrollMode(math.min(380, .7 * UIParent:GetHeight()))
    end
end

local function LegacyRows(body)
    local at = 0
    for _ = 1, LEGACY_STOPS do
        at = body:find(";", at + 1, true)
        if not at then return body end
    end
    return body:sub(1, at - 1)
end

-- Compatibility only affects transmission. The leader always keeps the
-- complete plan. All members receive the same party-channel broadcasts.
local function BroadcastRows(body)
    if not ordered or #ordered <= LEGACY_STOPS then return body end
    local legacy, extended
    for _, offer in pairs(offers) do
        if offer.kind == "X" then extended = true else legacy = true end
    end
    if not legacy then return body end
    local prefix = LegacyRows(body)
    if not extended then return prefix end
    -- Zero-pad the first hex quest ID on the compatibility copy. Old readers
    -- parse the same numeric ID. New readers wait for the complete snapshot.
    return body, "0" .. prefix
end

function PartyPlan.Tick()
    if not Enabled() then return end
    local now = GetTime()
    if now - lastRosterCheck >= HEARTBEAT then
        if Register() then refresh() end
        UpdateRoster()
    end
    if not (roster and not roster.leader.offline and RegisteredSender()) then return end
    if addon.PartyWaypoints then addon.PartyWaypoints.Tick(roster, now) end
    if addon.PartyJokes then addon.PartyJokes.Update() end
    if addon.PartyShare then addon.PartyShare.Tick(roster, now, shareCandidates) end
    local expired
    for guid, offer in pairs(offers) do
        if now - offer.at >= EXPIRE_AFTER then offers[guid], incomingParts[guid], expired = nil, nil, true end
    end
    if received and now - received.at >= EXPIRE_AFTER then
        received, incomingParts[roster.leader.guid], expired = nil, nil, true
    end
    if sharedSettings and now - sharedSettings.at >= EXPIRE_AFTER then
        incomingParts.settings = nil
        if addon.PartyWaypoints then addon.PartyWaypoints.Reset() end
        SetSharedSettings(nil)
    end
    if expired then refresh() end
    local leading = roster.player == roster.leader
    local body = leading and published or not leading and localOffer
    local kind = leading and "P" or "Q"
    -- Bootstrap with Q. Only expand proposals once the leader advertises
    -- support. Earlier releases decode at most eight rows.
    if not leading and sharedSettings and localStages then
        if sharedSettings.values.extendedRoutes then
            kind, body = "X", localStages
        else
            local legacy = LegacyRows(localStages)
            if #legacy <= MAX_MESSAGE - 10 then kind, body = "N", legacy end
        end
    end
    if not body then sendFailure = nil end
    local compatibility
    if leading and body then body, compatibility = BroadcastRows(body) end
    local snapshot = body and (compatibility and "mixed" or "") .. kind .. body
    if body and now >= nextSend and (sendFailure or snapshot ~= lastSent or now - sentAt >= HEARTBEAT) then
        local wasBlocked = SendingBlocked()
        local result = compatibility and Send("P", compatibility) or SendResult.Success
        if result == SendResult.Success then result = SendRoute(kind, body) end
        if result == SendResult.Success then
            lastSent, sentAt, sendFailure = snapshot, now, nil
        else
            sendFailure = result
        end
        nextSend = now + (sendFailure and HEARTBEAT or SEND_INTERVAL)
        if wasBlocked ~= SendingBlocked() then refresh() end
    end
    if leading and next(offers) and not sendFailure and now >= nextSettingsSend then
        local settings = EncodeSettings()
        local priorities = table.concat(options.sortThen or EMPTY, ",")
        local key = settings .. ":" .. priorities
        if key ~= settingsSent or now - settingsSentAt >= HEARTBEAT then
            local result, complete = SendSettings(settings)
            local sent = result == SendResult.Success
            -- Older clients can still decode S/F and follow the ordered stops.
            -- Repeat clears on heartbeats in case a party packet was lost.
            if sent and complete and (priorities ~= "" or sentPriorities) then
                sent = Send("T", Checksum(settings) .. ":" .. priorities) == SendResult.Success
                if sent then sentPriorities = true end
            end
            if sent and complete then settingsSent, settingsSentAt = key, now end
            nextSettingsSend = now + (sent and (complete and SEND_INTERVAL or 1) or HEARTBEAT)
        end
    end
    RecordDiagnostics()
end

-- Completion jokes and share checks use the opt-in route transport and validated
-- roster. They never enter route snapshots, quest chat or diagnostics.
function PartyPlan.PairedRoster()
    if Enabled() and RegisteredSender() and roster and not roster.leader.offline then return roster end
end

function PartyPlan.SendJoke(group, body)
    return group and group == PartyPlan.PairedRoster() and Send("J", body) == SendResult.Success
end

function PartyPlan.SendDungeonPosition(group, body)
    return group and group == PartyPlan.SharingWaypoints() and Send("D", body) == SendResult.Success
end

function PartyPlan.SendShareCheck(group, kind, body)
    return group and group == PartyPlan.PairedRoster() and Send(kind, body) == SendResult.Success
end

function PartyPlan.SendWaypoints(group, body)
    if group ~= PartyPlan.PairedRoster() then return false end
    if #body <= MAX_MESSAGE - 10 then return Send("M", body) == SendResult.Success end
    local count, checksum = math.ceil(#body / FRAGMENT_SIZE), Checksum(body)
    if not PartyPlan.IsLeader() or count > MAX_FRAGMENTS then return false end
    for i = 1, count do
        if Send("H", Fragment(body, checksum, i, count)) ~= SendResult.Success then return false end
    end
    return true
end

local function Receive(prefix, message, channel, sender)
    if not (Enabled() and roster and Readable(prefix, "string") and prefix == PREFIX
        and Readable(channel, "string") and channel == roster.channel and Readable(sender, "string")
        and Readable(message, "string") and #message <= MAX_MESSAGE) then return end
    local author = roster.aliases[sender:lower()]
    if author == nil and _G.Ambiguate then
        local short = _G.Ambiguate(sender, "short")
        if Readable(short, "string") then author = roster.aliases[short:lower()] end
    end
    if not author or author == roster.player or author.offline then return end
    local kind, signature, body = message:match("^([QNXYPRLSFTJVWMHKOD])(%x+):(.*)$")
    if signature ~= roster.signature then return end
    if kind == "D" then
        if addon.DungeonRun and PartyPlan.SharingWaypoints() then
            addon.DungeonRun.Receive(author.unit, body)
        end
        return
    end
    if kind == "M" or kind == "H" then
        if not addon.PartyWaypoints or not PartyPlan.PairedRoster() then return end
        if author ~= roster.leader and not offers[author.guid] then return end
        if kind == "H" then
            if author ~= roster.leader then return end
            body = CollectParts("pins", body)
        end
        if body then addon.PartyWaypoints.Receive(roster, author, body) end
        return
    end
    if kind == "K" or kind == "O" then
        if not PartyPlan.IsLeader() or not offers[author.guid] or addon.Tracker.routeLock then return end
        if kind == "K" then AcceptStrategies(body) else AcceptDestination(body) end
        return
    end
    if kind == "V" or kind == "W" then
        if addon.PartyShare and PartyPlan.PairedRoster() then addon.PartyShare.Receive(roster, author, kind, body) end
        return
    end
    if kind == "J" then
        if addon.PartyJokes and PartyPlan.PairedRoster() then addon.PartyJokes.Receive(roster, author, body) end
        return
    end
    if kind == "P" and body:sub(1, 1) == "0" then return end -- Mixed party compatibility copy.

    local leading = roster.player == roster.leader
    if (kind == "Y" and leading) or (kind == "R" and author == roster.leader) then
        body = CollectParts(author.guid, body)
        if not body then return end
        kind = leading and "X" or "P"
    elseif kind == "Q" or kind == "N" or kind == "X" or kind == "P" or kind == "L" then
        incomingParts[author.guid] = nil
    end
    if kind == "L" and body == "" then
        if addon.PartyShare then addon.PartyShare.ForgetPeer(author.guid) end
        if addon.PartyJokes then addon.PartyJokes.ForgetPeer(roster, author) end
        if leading and offers[author.guid] then offers[author.guid] = nil refresh()
        elseif author == roster.leader then
            if addon.PartyWaypoints then addon.PartyWaypoints.Reset() end
            received, incomingParts = nil, {}
            SetSharedSettings(nil)
            refresh()
        end
    elseif kind == "T" and author == roster.leader and sharedSettings then
        local key, extra = body:match("^(%x+):([%a,]*)$")
        if key ~= Checksum(sharedSettings.body) or extra == table.concat(sharedSettings.values.sortThen or EMPTY, ",") then return end
        local values = DecodeSettings(sharedSettings.body)
        if not values then return end
        values.sortThen = {}
        for id in extra:gmatch("%a+") do values.sortThen[#values.sortThen+1] = id end
        router.SetStrategies(values, router.Strategies(values))
        if table.concat(values.sortThen or EMPTY, ",") ~= extra then return end
        SetSharedSettings({ body = sharedSettings.body, values = values, at = sharedSettings.at })
    elseif (kind == "S" or kind == "F") and author == roster.leader then
        if kind == "F" then
            body = CollectParts("settings", body)
            if not body then return end
        else incomingParts.settings = nil end
        local now = GetTime()
        if sharedSettings and sharedSettings.body == body then sharedSettings.at = now return end
        local values = DecodeSettings(body)
        if values then SetSharedSettings({ body = body, values = values, at = now }) end
    elseif ((kind == "Q" or kind == "N" or kind == "X") and leading) or (kind == "P" and author == roster.leader) then
        local prior = leading and offers[author.guid] or received
        if prior and prior.kind == kind and prior.body == body then prior.at = GetTime() return end
        local rows = Decode(body, leading and 0 or 2 ^ #roster.members - 1, kind == "N" or kind == "X")
        if rows then
            local snapshot = { kind = kind, body = body, rows = rows, at = GetTime() }
            if leading then
                offers[author.guid] = snapshot
            else
                RemoveOfflineOwners(snapshot)
                received = snapshot
            end
            refresh()
        end
    end
end

function PartyPlan.SettingsChanged()
    if Enabled() then Register() UpdateRoster() else StopSharing() end
    refresh()
end

function PartyPlan.SetActive(value)
    active = value
    if Enabled() then Register() UpdateRoster() else StopSharing() end
end

function PartyPlan.Init(saved, mapPosition, changed, settingsChanged, selections, history)
    personalOptions = saved
    options, project, refresh = saved, mapPosition, changed
    refreshSettings, readSelections = settingsChanged, selections
    diagnostics = history
    if diagnostics then
        for index = #diagnostics, 1, -1 do
            if not Readable(diagnostics[index], "string") then table.remove(diagnostics, index) end
        end
        while #diagnostics > DIAGNOSTICS_LIMIT do table.remove(diagnostics, 1) end
    end
    Reset()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "UNIT_CONNECTION", "PARTY_LEADER_CHANGED", "PLAYER_ENTERING_WORLD",
        "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "QUEST_DATA_LOAD_RESULT" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            Receive(...)
        elseif event == "QUEST_DATA_LOAD_RESULT" then
            local id, ok = ...
            if Enabled() and ID(id) and (requested[id] or difficultyPending[id]) and Readable(ok, "boolean") and ok then
                if options.questDifficulty or options.sortThen then orderKey = nil end
                refresh()
            end
        elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
            if roster then StopSharing() end
        elseif Enabled() then
            UpdateRoster()
        end
    end)
end
