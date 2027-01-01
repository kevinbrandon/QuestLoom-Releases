local _, addon = ...
local Run = {}
addon.DungeonRun = Run

-- Only one run is retained per character. Party coordinates, timers and
-- portrait identities live in memory and are discarded on a roster change.
local db, active, floor, run, catalog
local samples, nextSample, lastSent, sentX, sentY = {}, 0, 0
local COLS, ROWS = 60, 40
local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Clock()
    return GetServerTime and GetServerTime() or time and time() or GetTime()
end

function Run.RosterChanged()
    samples, nextSample, lastSent, sentX, sentY = {player=samples.player}, 0, 0, nil, nil
end

function Run.Enter(saved, key)
    db = saved
    local zone = key and addon.DungeonTiles[key]
    if not zone then key = nil end
    if active == key and run and run == saved.dungeonRun then return end
    samples.player = nil
    Run.RosterChanged()
    active, floor, run, catalog = key, zone, nil, nil
    local previous = db.dungeonRun
    if type(previous) ~= "table" then previous = nil end
    if not key then
        if previous and not previous.left then previous.left = Clock() end
        return
    end
    if not previous or previous.key ~= key or type(previous.seen) ~= "table" or type(previous.kills) ~= "table"
        or (previous.left and Clock()-previous.left > 1800) then
        previous = {key=key, seen={}, kills={}}
    end
    previous.left = nil
    db.dungeonRun, run = previous, previous
end

function Run.Reset()
    if not db then return end
    db.dungeonRun, run = nil, nil
    Run.Enter(db, active)
end

function Run.Active(zone)
    if zone == floor then return run end
end

function Run.CurrentKey()
    return active
end

local function Explore(x, y)
    local cx, cy = math.min(COLS-1,math.floor(x*COLS)), math.min(ROWS-1,math.floor(y*ROWS))
    local cell = cy*COLS+cx+1
    if run.seen[cell] == 2 then return cell end
    -- Use a small footprint around each observation. Never join distant
    -- samples with a line through a wall, a portal or a different floor.
    for row=math.max(0,cy-2),math.min(ROWS-1,cy+2) do
        for col=math.max(0,cx-2),math.min(COLS-1,cx+2) do
            local index = row*COLS+col+1
            if (row-cy)^2+(col-cx)^2 <= 5 and not run.seen[index] then run.seen[index] = 1 end
        end
    end
    run.seen[cell] = 2
    run.revision = (run.revision or 0)+1
    return cell
end

local function Remember(unit, x, y, z, source, lifetime)
    local point = samples[unit] or {}
    samples[unit] = point
    point.x, point.y, point.z, point.source = x, y, z, source
    point.at, point.travel = GetTime(), 0
    point.expires = point.at+lifetime
    local cell = Explore(x, y)
    if unit == "player" then run.lastCell = cell end
end

-- The local marker can use an approximate landmark when the game withholds
-- coordinates. Never send an inferred position as a live party observation.
local function Landmark(x, y, label)
    local player = samples.player
    if player and not player.source and player.expires > GetTime() then return end
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        Remember("player", x, y, nil, label, 30)
    end
end

function Run.Arrive(reload)
    if not run or samples.player then return end
    if reload then
        -- Use only the center of the last observed fog cell. Reloading in
        -- the middle of a run is not a trip through the entrance.
        local cell = run.lastCell
        if type(cell) == "number" and cell >= 1 and cell <= COLS*ROWS and run.seen[cell] then
            local x, y = ((cell-1)%COLS+.5)/COLS, (math.floor((cell-1)/COLS)+.5)/ROWS
            Remember("player", x, y, nil, "Last estimate", 0)
        end
        return
    end
    local site = floor and addon.DungeonArrivals and addon.DungeonArrivals[floor.instance]
    if not site then return end
    Landmark((floor.west-site[2])/floor.width, (floor.north-site[1])/floor.height, "Entrance estimate")
end

-- Bridge short gaps only. Facing does not tell us about strafing or walking
-- backwards. Limit accumulated drift and never reveal fog from a prediction.
local function EstimateMovement(now)
    local point = samples.player
    if not point or point.source == "Last estimate" or not GetUnitSpeed or not GetPlayerFacing then return end
    local elapsed = now-point.at
    point.at = now
    if elapsed <= 0 or elapsed > .75 or point.travel >= 20 or now > point.expires+20 then return end
    local ok, speed = pcall(GetUnitSpeed, "player")
    if not ok or not Readable(speed) or type(speed) ~= "number" or not (speed > 0 and speed <= 14) then return end
    local valid, heading = pcall(GetPlayerFacing)
    if not valid or not Readable(heading) or type(heading) ~= "number" then return end
    local distance = math.min(speed*elapsed, 20-point.travel)
    local x = point.x-math.sin(heading)*distance/floor.width
    local y = point.y-math.cos(heading)*distance/floor.height
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        point.x, point.y, point.travel = x, y, point.travel+distance
        point.source, point.z, point.motionUntil = "Movement estimate", nil, now+1
    end
end

local function Share(x, y)
    local plan = addon.PartyPlan
    local group = plan.SharingWaypoints()
    if not group then return end
    local u, v = math.floor(x*65535+.5), math.floor(y*65535+.5)
    local now = GetTime()
    if sentX and now-lastSent < ((u==sentX and v==sentY) and 3 or 1) then return end
    if plan.SendDungeonPosition(group, ("%d,L,%d,%d"):format(floor.instance, u, v)) then
        sentX, sentY, lastSent = u, v, now
    end
end

function Run.Receive(unit, body)
    if not run or not unit or not unit:match("^party[1-4]$") then return end
    local id, kind, x, y = body:match("^(%d+),([LM]),(%d+),(%d+)$")
    x, y = tonumber(x), tonumber(y)
    if not x or not y or tonumber(id) ~= floor.instance or x > 65535 or y > 65535 then return end
    local old = samples[unit]
    if old and not old.source and old.expires > GetTime() then return end
    Remember(unit, x/65535, y/65535, nil, kind == "L" and "Shared" or "Reported", kind == "L" and 5 or 60)
end

function Run.Tick()
    if not run or GetTime() < nextSample then return end
    nextSample = GetTime()+.25
    for i=0,4 do
        local unit = i == 0 and "player" or "party"..i
        local connected = i==0 or UnitIsConnected(unit)
        if Readable(connected) and connected then
            local x, y, z = addon.DungeonPosition(unit, floor)
            if x then
                Remember(unit, x, y, z, nil, 1)
                if i == 0 then Share(x, y) end
            elseif i == 0 then
                EstimateMovement(GetTime())
            end
        else samples[unit] = nil end
    end
end

function Run.Position(unit, zone)
    if not run or zone ~= floor then return addon.DungeonPosition(unit, zone) end
    local point = samples[unit]
    if not point then return end
    local expires = point.source == "Movement estimate" and point.motionUntil or point.expires
    if expires > GetTime() then
        return point.x, point.y, point.z, point.source
    end
    if unit == "player" then return point.x, point.y, nil, point.source and "Last estimate" or "Last known" end
end

-- A multi-NPC encounter counts once. Some ForeverDB encounter IDs are
-- missing on the boss row, so also resolve the event by instance and name.
local function Catalog()
    if catalog and (catalog.provider or not addon.QuestieLocations.HasProvider()) then return catalog end
    local provider = addon.QuestieLocations.Provider()
    catalog = {provider=provider, byID={}, byName={}, byEncounter={}, names={}, total=0}
    local bosses = provider and provider.dungeonEncounters and provider.dungeonEncounters[floor.instance]
    for _, boss in ipairs(bosses or {}) do
        local first = boss.n and boss.n[1]
        if first then
            catalog.total = catalog.total+1
            local names = {}
            for _, id in ipairs(boss.n) do
                catalog.byID[id] = first
                local name = provider.Npc.name(id)
                if name then catalog.byName[name:lower()] = first end
                names[#names+1] = name or ("Creature "..id)
            end
            catalog.names[catalog.total] = {id=first, label=table.concat(names," / ")}
            if boss.e then catalog.byEncounter[boss.e] = first end
        end
    end
    return catalog
end

local function Defeat(first)
    if not first or run.kills[first] then return end
    run.kills[first] = true
    catalog.defeated = nil
    local points = addon.DungeonCreatureSites({dungeon=floor},active,{id=first})
    if #points == 1 then
        Explore(points[1].x, points[1].y)
        Landmark(points[1].x, points[1].y, "Boss area")
    end
end

function Run.Status(zone)
    if not run or zone ~= floor then return end
    local data = Catalog()
    if not data.defeated then
        data.defeated, data.count = {}, 0
        for id, first in pairs(data.byID) do
            if run.kills[first] then
                data.defeated[id] = true
                if id == first then data.count = data.count+1 end
            end
        end
    end
    return data.defeated, data.count, data.total, data.names
end

function Run.Encounter(event, id, name, success)
    if not run then return end
    if not Readable(id) then id = nil end
    if not Readable(name) then name = nil end
    if event == "ENCOUNTER_END" and (not Readable(success) or success ~= 1) then return end
    local data = Catalog()
    local entry = data.provider and data.provider.encounterNames and data.provider.encounterNames[id]
    if entry and entry[2] ~= floor.instance then return end
    local first = data.byEncounter[id] or (type(name) == "string" and data.byName[name:lower()])
        or (entry and data.byName[entry[1]:lower()])
    if event == "ENCOUNTER_START" then
        if first and run.kills[first] then Run.Reset() end
    else Defeat(first) end
end

function Run.Loot()
    if not run or not GetLootSourceInfo or not GetNumLootItems then return end
    local count = GetNumLootItems()
    if not Readable(count) or type(count) ~= "number" then return end
    local seen = {}
    for i=1,count do
        local ok, guid = pcall(GetLootSourceInfo, i)
        if ok and Readable(guid) and type(guid)=="string" then
            local id = tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
            if id and not seen[id] then
                seen[id] = true
                Defeat(Catalog().byID[id])
                local points = addon.DungeonCreatureSites({dungeon=floor},active,{id=id})
                if #points == 1 then
                    local x, y = points[1].x, points[1].y
                    Explore(x,y)
                    Landmark(x,y,"Last loot")
                end
            end
        end
    end
end

function Run.SystemMessage(text)
    local saved = db and db.dungeonRun
    local format = _G.INSTANCE_RESET_SUCCESS
    if not saved or type(format) ~= "string" or not Readable(text) then return end
    local name = addon.QuestieLocations.DungeonLabel(saved.key)
    if name and text == format:format(name) then Run.Reset() end
end

-- Pool one translucent strip per uninterrupted span of unexplored cells.
-- Texture anchors stay on the room canvas during panning.
function Run.DrawFog(map)
    local current = Run.Active(map.art.dungeon)
    local fog = map.fog
    if not current and not fog then return end
    local w,h = map:GetWidth(),map:GetHeight()
    if not fog then fog = {used=0} map.fog = fog end
    if fog.run == current and fog.revision == (current and current.revision) and fog.w == w and fog.h == h then return end
    fog.run, fog.revision, fog.w, fog.h = current, current and current.revision, w, h
    local used = 0
    if current then
        for row=0,ROWS-1 do
            local start
            for col=0,COLS do
                if col < COLS and not current.seen[row*COLS+col+1] then
                    start = start or col
                elseif start then
                    used = used+1
                    local strip = fog[used]
                    if not strip then
                        strip = map:CreateTexture(nil,"OVERLAY",nil,-7)
                        strip:SetColorTexture(.12,.17,.23,.28)
                        fog[used] = strip
                    end
                    strip:SetPoint("TOPLEFT",map,"TOPLEFT",start*w/COLS,-row*h/ROWS)
                    strip:SetSize((col-start)*w/COLS,h/ROWS)
                    strip:Show()
                    start = nil
                end
            end
        end
    end
    for i=used+1,fog.used do fog[i]:Hide() end
    fog.used = used
end
