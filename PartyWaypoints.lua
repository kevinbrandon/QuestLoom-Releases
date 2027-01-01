local _, addon = ...
local Plan, Pins = addon.PartyPlan, {}
addon.PartyWaypoints = Pins

-- Only the leader assigns identities and commits edits. Positions can change
-- without making a stale drag or a pooled button refer to a different pin.
local pins, cooldowns, requests = {}, {}, {}
local version, lastSync, retry, pending, resendClear = 0, 0
local build, changed
local COOLDOWN, LIMIT = 4, 20

function Pins.Init(makePin, onChange)
    build, changed = makePin, onChange
end

function Pins.Reset()
    if #pins > 0 and changed then changed({}) end
    pins, cooldowns, requests = {}, {}, {}
    version, lastSync, retry, pending, resendClear = 0, 0, nil, nil, nil
end

local function Location(point)
    if point.dungeonInstance then
        return ("d%d,%.6f,%.6f"):format(point.dungeonInstance, point.x, point.y)
    end
    return ("%d,%.6f,%.6f"):format(point.mapID, point.x, point.y)
end

local function Text(value, max)
    if type(value) ~= "string" then return "" end
    local text = value:gsub("[|,;%c]", " ")
    if #text > max then
        local n = max + 1
        while n > 1 and text:byte(n) >= 128 and text:byte(n) < 192 do n = n - 1 end
        text = text:sub(1,n-1)
    end
    return text
end

local function Icon(value)
    if type(value) == "number" and value > 0 and value <= 2147483647 then return value end
    if type(value) == "string" and #value <= 56 and value:match("^Interface\\[%w_\\%-]+$") then return value end
end

local function Describe(pin)
    return table.concat({Location(pin), Text(pin.label, 44), Icon(pin.mapIcon) or "", Text(pin.mapDetail, 30)}, ",")
end

local function Decode(data)
    -- Instance layouts and native UI maps have independent ID spaces.
    local dungeon = data:sub(1,1) == "d"
    if dungeon then data = data:sub(2) end
    local map, x, y, label, icon, detail = data:match("^(%d+),(%d%.%d+),(%d%.%d+),([^,]*),([^,]*),([^,]*)$")
    map, x, y = tonumber(map), tonumber(x), tonumber(y)
    if not map or map < 1 or map > 999999 or x > 1 or y > 1 or x+y == 0 or #data > 161
        or Text(label,44) ~= label or Text(detail,30) ~= detail then return end
    if dungeon and (not addon.DungeonOverlay or not addon.DungeonByInstance(map)) then return end
    local ok, pin = pcall(dungeon and addon.DungeonOverlay.MakePin or build, map, x, y, {
        label=label ~= "" and label or nil, icon=Icon(tonumber(icon) or icon), detail=detail ~= "" and detail or nil,
    })
    if ok then return pin end
end

local function Publish(group, alert)
    local rows = {("s%.0f,%d"):format(version, alert and 1 or 0)}
    for i, pin in ipairs(pins) do
        rows[i+1] = ("%.0f,%d,%s"):format(pin.pinID, pin.ownerSlot, Describe(pin))
    end
    lastSync = GetTime()
    retry = not Plan.SendWaypoints(group, table.concat(rows,";"))
end

function Pins.Tick(group, now)
    if group.player == group.leader and (retry or #pins > 0 or resendClear) and now-lastSync >= (retry and 2 or 8) then
        resendClear = nil
        Publish(group, false)
    end
end

local function Tag(pin, id, member)
    pin.pinID, pin.ownerSlot, pin.ownerName = id, member.slot, member.name
    pin.mapKey = ("shared:%.0f"):format(id)
    return pin
end

local function Remember(member, pin)
    cooldowns[member.guid] = {id=pin.pinID, untilTime=GetTime()+COOLDOWN}
end

local function Remaining(member)
    local cd = cooldowns[member.guid]
    return cd and math.max(0, cd.untilTime-GetTime()) or 0
end

local function ReceiveSnapshot(group, body)
    local rev, alert, rows = body:match("^s(%d+),([01])(.*)$")
    rev = tonumber(rev)
    if not rev or rev <= version or rev > 9e15 or #body > 3728 then return end
    local list, previous, old = {}, rev+1, {}
    for _, pin in ipairs(pins) do old[pin.pinID] = pin end
    if rows ~= "" and rows:sub(1,1) ~= ";" then return end
    for row in rows:gmatch(";([^;]*)") do
        local id, slot, data = row:match("^(%d+),(%d),(.+)$")
        id = tonumber(id)
        local owner = group.members[tonumber(slot)]
        if not id or id < 1 or id >= previous or not owner or #list >= LIMIT then return end
        local pin = Decode(data)
        if not pin then return end
        if old[id] and Location(old[id]) == Location(pin) then pin.flashAt = old[id].flashAt end
        list[#list+1], previous = Tag(pin, id, owner), id
    end
    local fresh = alert == "1" and list[1] and list[1].pinID == rev and list[1]
    local cd = cooldowns[group.player.guid]
    if cd and cd.deleting then
        local found
        for _, pin in ipairs(list) do if pin.pinID == cd.id then found = true end end
        if not found then cooldowns[group.player.guid] = nil end
    end
    if fresh and fresh.ownerSlot == group.player.slot then
        Remember(group.player, fresh)
        if pending then cooldowns[group.player.guid].untilTime = pending end
        pending = nil
    end
    version, pins = rev, list
    changed(list, fresh)
end

local function Commit(group, author, body)
    local op, serial, data = body:match("^([amd])(%d+),(.+)$")
    serial = tonumber(serial)
    if not serial or serial <= (requests[author.guid] or 0) or serial > 9e15 then return end
    requests[author.guid] = serial
    local nextVersion = math.max(version+1, math.floor((GetServerTime and GetServerTime() or GetTime())*1000))
    local fresh
    if op == "a" then
        if Remaining(author) > 0 or #pins >= LIMIT then return end
        local pin = Decode(data)
        if not pin then return end
        for _, other in ipairs(pins) do if Location(pin) == Location(other) then return end end
        fresh = Tag(pin, nextVersion, author)
        table.insert(pins, 1, fresh)
        Remember(author, fresh)
    else
        local id, origin, destination = data:match("^(%d+),([^:]+):(.*)$")
        local index
        for i, pin in ipairs(pins) do if pin.pinID == tonumber(id) then index = i break end end
        local old = pins[index]
        if not old or Location(old) ~= origin then return end
        local own = author.slot == old.ownerSlot
        if author ~= group.leader and addon.Tracker.routeLock and not (op == "d" and own) then return end
        if op == "d" then
            table.remove(pins, index)
            local cd = cooldowns[author.guid]
            if own and cd and cd.id == old.pinID then cooldowns[author.guid] = nil end
        else
            local pin = Decode(destination .. ",,,")
            if not pin or pin.dungeonInstance ~= old.dungeonInstance then return end
            for _, other in ipairs(pins) do if Location(pin) == Location(other) then return end end
            pins[index] = Tag(pin, old.pinID, group.members[old.ownerSlot])
        end
    end
    version, resendClear = nextVersion, #pins == 0
    changed(pins, fresh)
    Publish(group, fresh)
end

function Pins.Receive(group, author, body)
    if not build then return end
    if author == group.leader then ReceiveSnapshot(group, body)
    elseif group.player == group.leader then Commit(group, author, body) end
end

local sequence = 0
local function Submit(group, op, data)
    sequence = math.max(sequence+1, math.floor(GetTime()*1000))
    local body = ("%s%.0f,%s"):format(op, sequence, data)
    if group.player == group.leader then Commit(group, group.player, body)
    elseif not Plan.SendWaypoints(group, body) then print("QuestLoom · Could not send the waypoint. Try again.")
    elseif op == "a" then pending = GetTime()+COOLDOWN end
end

function Pins.Add(pin)
    local group = Plan.SharingWaypoints()
    if not group then return false end
    local wait = math.max(Remaining(group.player), (pending or 0)-GetTime())
    if wait > 0 then
        print(("QuestLoom · Next waypoint in %.1f s"):format(math.ceil(wait*10)/10))
    elseif #pins >= LIMIT then
        print("QuestLoom · Remove a party waypoint before adding another.")
    else
        Submit(group, "a", Describe(pin))
    end
    return true
end

function Pins.CanDelete(pin)
    local group = Plan.PairedRoster()
    return group and (group.player.slot == pin.ownerSlot or Plan.CanCollaborate())
end

function Pins.Edit(pin, point)
    local group = Plan.PairedRoster()
    if not group or (point and not Plan.CanCollaborate()) or (not point and not Pins.CanDelete(pin)) then return end
    if not point then
        local cd = cooldowns[group.player.guid]
        if cd and cd.id == pin.pinID then cd.deleting = true end
    end
    Submit(group, point and "m" or "d", ("%.0f,%s:%s"):format(pin.pinID, Location(pin), point and Location(point) or ""))
end
