local _, addon = ...
local PartyPlan = {}
addon.PartyPlan = PartyPlan

local router = addon.Router
local PREFIX = "QuestLoomPlan1"
local MAX_STOPS, MAP_SCALE, MAX_MESSAGE = 8, 0xfff, 255
local SEND_INTERVAL, HEARTBEAT, EXPIRE_AFTER = 2, 8, 24
local CODES = { objective = "o", turnIn = "t", pickup = "p" }
local KINDS = { o = "objective", t = "turnIn", p = "pickup" }
local COLORS = { { 1, .64, .26 }, { .83, .62, 1 }, { .53, .94, .48 }, { 1, .55, .75 }, { .50, .71, 1 } }
local SendResult = Enum and Enum.SendAddonMessageResult
    or { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8, GeneralError = 9, AddOnMessageLockdown = 11 }
local EMPTY = {}

local options, project, refresh, registered
local active, roster, lastRosterCheck, sendFailure
local offers, received, localOffer, ordered, orderKey, published, current
local skipped, requested = {}, {}
local lastSent, sentAt, nextSend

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

local function StepKey(stop)
    return stop.questID .. ":" .. stop.kind
end

local function Encode(stops)
    local rows = {}
    for index, stop in ipairs(stops) do
        rows[index] = string.format("%x,%x,%03x%03x,%s%x", stop.questID, stop.mapID,
            math.floor(stop.x * MAP_SCALE + .5), math.floor(stop.y * MAP_SCALE + .5), CODES[stop.kind], stop.owners or 0)
    end
    return table.concat(rows, ";")
end

local function Decode(body, maxOwners)
    local stops = {}
    if body == "" then return stops end
    -- One packet carries a whole snapshot. Reject partial records and unsupported kinds.
    for row in (body .. ";"):gmatch("([^;]*);") do
        local id, map, x, y, code, owners = row:match("^(%x+),(%x+),(%x%x%x)(%x%x%x),([otp])(%x%x?)$")
        id, map, owners = id and tonumber(id, 16), map and tonumber(map, 16), owners and tonumber(owners, 16)
        if not (ID(id) and ID(map) and owners and owners <= maxOwners and (maxOwners == 0 or owners > 0))
            or #stops == MAX_STOPS then return end
        stops[#stops + 1] = { questID = id, mapID = map, x = tonumber(x, 16) / MAP_SCALE,
            y = tonumber(y, 16) / MAP_SCALE, kind = KINDS[code], owners = owners }
    end
    return stops
end

local function Enabled()
    return active and options and options.partyRoute == true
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
            local member = { guid = guid, name = name }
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
        member.bit, member.color = 2 ^ (index - 1), COLORS[index]
        identifiers[#identifiers + 1] = member.guid
    end
    -- Slot indexes are derived locally. The packet includes a roster checksum so
    -- a delayed snapshot cannot assign its colors to a different group.
    local hash, key = 0, table.concat(identifiers, "/")
    for index = 1, #key do hash = (hash * 31 + key:byte(index)) % 0x100000000 end
    return { key = key, signature = ("%08x"):format(hash), channel = channel, leader = leader, player = player,
        members = members, aliases = aliases }
end

local function Reset()
    offers, skipped, requested = {}, {}, {}
    received, localOffer, ordered, orderKey, published, current = nil, nil, nil, nil, nil, nil
    lastSent, sentAt, nextSend, sendFailure = nil, nil, 0, nil
end

local function UpdateRoster()
    local nextRoster = Enabled() and ReadRoster()
    lastRosterCheck = GetTime()
    if (roster and roster.key) == (nextRoster and nextRoster.key or nil) then return end
    roster = nextRoster or nil
    Reset()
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

local function LocalGoals(route, priorities, start)
    local needs, seen = {}, {}
    local function Add(stop)
        if not (stop and CODES[stop.kind] and ID(stop.questID) and ID(stop.mapID) and Coordinate(stop.x)
            and Coordinate(stop.y) and InSameSpace(start, stop)) then return end
        local key = StepKey(stop)
        if not seen[key] and #needs < MAX_STOPS then
            needs[#needs + 1], seen[key] = stop, true
        end
    end
    for _, stop in ipairs(route) do
        for _, id in ipairs(stop.questIDs) do Add(priorities[id]) end
        for _, pickup in ipairs(stop.pickups or EMPTY) do Add(pickup) end
        if #needs == MAX_STOPS then break end
    end
    return needs
end

local function MakePoint(row)
    local point = project(row.mapID, row.x, row.y)
    point.questID, point.kind, point.owners = row.questID, row.kind, row.owners
    point.label = StepKey(point)
    point.turnInCount = point.kind == "turnIn" and 1 or 0
    return point
end

local function NearbySameStep(a, b)
    local radius = a.kind == "objective" and 40 or 8
    return a.questID == b.questID and a.kind == b.kind and a.mapID == b.mapID and router.Distance(a, b) <= radius
end

local function BuildOrder(start, own, manual)
    local distinct, lists = {}, {}
    lists[1] = { member = roster.player, rows = own }
    for _, member in ipairs(roster.members) do
        local offer = offers[member.guid]
        if offer then lists[#lists + 1] = { member = member, rows = offer.rows } end
    end

    -- Admit proposals round-robin so the leader's log cannot fill the whole
    -- itinerary before other players get a stop. Combine nearby copies of a quest step.
    for index = 1, MAX_STOPS do
        for _, list in ipairs(lists) do
            local row = list.rows[index]
            if row and not skipped[StepKey(row)] then
                local point = MakePoint(row)
                if InSameSpace(start, point) then
                    local match
                    for _, prior in ipairs(distinct) do
                        if NearbySameStep(prior, point) then match = prior break end
                    end
                    if match then
                        if not Includes(match.owners, list.member.bit) then match.owners = match.owners + list.member.bit end
                    elseif #distinct < MAX_STOPS then
                        point.owners = list.member.bit
                        distinct[#distinct + 1] = point
                    end
                end
            end
        end
    end

    -- Keep the current target while it still needs work. A leader's explicit
    -- next-stop choice can move a stop ahead of it.
    local fixed = manual or ordered and ordered[1]
    local first
    if fixed then
        for index, point in ipairs(distinct) do
            if NearbySameStep(point, fixed) then first = table.remove(distinct, index) break end
        end
    end
    local nextOrder = router.Optimize(distinct, first or start, router.RouteDistance)
    if first then table.insert(nextOrder, 1, first) end
    return nextOrder
end

local function QuestTitle(id, localStop, pending)
    if localStop then return localStop.title end
    local api = _G.C_QuestLog
    if api and api.GetTitleForQuestID then
        local ok, title = pcall(api.GetTitleForQuestID, id)
        if ok and Readable(title, "string") and title ~= "" then return title end
    end
    if api and api.RequestLoadQuestByID then
        pending[id] = true
        if not requested[id] then
            requested[id] = true
            pcall(api.RequestLoadQuestByID, id)
        end
    end
    return "Quest " .. id
end

local function DisplayPlan(rows, localStops)
    local stops, pending = {}, {}
    for index, row in ipairs(rows) do
        local ok, map = pcall(C_Map.GetMapInfo, row.mapID)
        if not ok or not Readable(map, "table") then return end
        local stop = MakePoint(row)
        local names, color = {}, nil
        for _, member in ipairs(roster.members) do
            if Includes(row.owners, member.bit) then
                names[#names + 1] = member.name
                color = member.color
            end
        end
        stop.partyMembers = table.concat(names, ", ")
        stop.partyColor = #names == 1 and color or nil
        local localStop = localStops[StepKey(row)]
        stop.partyForYou = localStop ~= nil and Includes(row.owners, roster.player.bit)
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

function PartyPlan.Apply(route, priorities, start)
    current = nil
    if not (Enabled() and roster and RegisteredSender()) then return end
    if not start then localOffer, published, orderKey = nil, nil, nil return end
    local own = LocalGoals(route, priorities, start)
    localOffer = Encode(own)
    local rows, manual
    if roster.player == roster.leader then
        if not next(offers) then ordered, orderKey, published = nil, nil, nil return end
        local first = route[1]
        if first and first.manualNext then
            for _, stop in ipairs(own) do
                if stop.questID == first.manualQuestID then manual = stop break end
            end
        end
        local space = start.continentID and ("world" .. start.continentID) or ("map" .. start.mapID)
        local parts = { space, localOffer, manual and StepKey(manual) or "" }
        for _, member in ipairs(roster.members) do
            local offer = offers[member.guid]
            parts[#parts + 1] = offer and ("Q" .. offer.body) or ""
        end
        local key = table.concat(parts, ":")
        if orderKey ~= key then
            ordered = BuildOrder(start, Decode(localOffer, 0), manual)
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
    current = DisplayPlan(rows, localStops)
    local nextStop = current and current[1]
    if manual and nextStop and nextStop.partyForYou and NearbySameStep(nextStop, manual) then
        nextStop.manualNext, nextStop.manualQuestID = true, manual.questID
    end
    return current
end

function PartyPlan.Current()
    return current
end

function PartyPlan.CanSkip()
    return roster ~= nil and roster.player == roster.leader
end

function PartyPlan.Skip(stop)
    if not PartyPlan.CanSkip() then return end
    skipped[StepKey(stop)], orderKey = true, nil
    refresh()
end

function PartyPlan.ResetSkips()
    skipped, orderKey = {}, nil
end

function PartyPlan.Status()
    if not (options and options.partyRoute == true) then return end
    if not active then return "Quest routing is paused" end
    if not roster then
        return addon.PartyQuestChat.PartyChannel() and "Waiting for the party roster" or "Join a party to coordinate"
    end
    if not RegisteredSender() then return "Party addon message prefix unavailable" end
    if sendFailure then
        if sendFailure == SendResult.AddOnMessageLockdown then return "WoW paused party addon messages" end
        if Throttled() then return "Party messages throttled · retrying" end
        return "Party addon message rejected · code " .. sendFailure
    end
    if current then return "Plan led by " .. roster.leader.name end
    if roster.player == roster.leader and not next(offers) then return "Waiting for another QuestLoom player" end
    if roster.player ~= roster.leader and not received then return "Waiting for " .. roster.leader.name .. " to share a plan" end
    return "No shared quest stops here"
end

function PartyPlan.Tick()
    if not Enabled() then return end
    local now = GetTime()
    if now - lastRosterCheck >= HEARTBEAT then
        if Register() then refresh() end
        UpdateRoster()
    end
    if not (roster and RegisteredSender()) then return end
    local expired
    for guid, offer in pairs(offers) do
        if now - offer.at >= EXPIRE_AFTER then offers[guid], expired = nil, true end
    end
    if received and now - received.at >= EXPIRE_AFTER then received, expired = nil, true end
    if expired then refresh() end
    local leading = roster.player == roster.leader
    local body = leading and published or not leading and localOffer
    if not body then sendFailure = nil return end
    if now >= nextSend and (sendFailure or body ~= lastSent or now - sentAt >= HEARTBEAT) then
        local wasBlocked = SendingBlocked()
        local result = Send(leading and "P" or "Q", body)
        if result == SendResult.Success then
            lastSent, sentAt, sendFailure = body, now, nil
        else
            sendFailure = result
        end
        nextSend = now + (sendFailure and HEARTBEAT or SEND_INTERVAL)
        if wasBlocked ~= SendingBlocked() then refresh() end
    end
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
    if not author or author == roster.player then return end
    local kind, signature, body = message:match("^([QPL])(%x+):(.*)$")
    if signature ~= roster.signature then return end

    local leading = roster.player == roster.leader
    if kind == "L" and body == "" then
        if leading and offers[author.guid] then offers[author.guid] = nil refresh()
        elseif author == roster.leader and received then received = nil refresh() end
    elseif (kind == "Q" and leading) or (kind == "P" and author == roster.leader) then
        local prior = leading and offers[author.guid] or received
        if prior and prior.body == body then prior.at = GetTime() return end
        local rows = Decode(body, leading and 0 or 2 ^ #roster.members - 1)
        if rows then
            local snapshot = { body = body, rows = rows, at = GetTime() }
            if leading then offers[author.guid] = snapshot else received = snapshot end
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

function PartyPlan.Init(saved, mapPosition, changed)
    options, project, refresh = saved, mapPosition, changed
    Reset()
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_ENTERING_WORLD",
        "PLAYER_LEAVING_WORLD", "PLAYER_LOGOUT", "QUEST_DATA_LOAD_RESULT" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            Receive(...)
        elseif event == "QUEST_DATA_LOAD_RESULT" then
            local id, ok = ...
            if Enabled() and ID(id) and requested[id] and Readable(ok, "boolean") and ok then refresh() end
        elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
            if roster then StopSharing() end
        elseif Enabled() then
            UpdateRoster()
        end
    end)
end
