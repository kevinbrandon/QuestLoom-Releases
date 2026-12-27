local _, addon = ...
local Hearthstone = {}
addon.Hearthstone = Hearthstone

local HEARTHSTONE_ITEM, HEARTHSTONE_SPELL = 6948, 8690
local CAST_AND_LOAD_SECONDS, BIND_SECONDS = 18, 5 -- Ten-second cast plus a loading estimate.
local MIN_SAVING, MAX_BIND_DETOUR, LEGS = 20, 45, 8
local data, pendingBind, pendingCast, playerPosition, mapPosition, onArrival

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Number(value)
    return Readable(value) and type(value) == "number" and value > -math.huge and value < math.huge
end

local function Name(value)
    if Readable(value) and type(value) == "string" and value ~= "" then return value end
end

local function BindName()
    return GetBindLocation and Name(GetBindLocation())
end

local function UsablePoint(point)
    return type(point) == "table" and Number(point.mapID) and point.mapID > 0
        and Number(point.x) and point.x >= 0 and point.x <= 1
        and Number(point.y) and point.y >= 0 and point.y <= 1 and (point.x ~= 0 or point.y ~= 0)
end

local function Near(a, b, yards)
    return UsablePoint(a) and UsablePoint(b) and a.continentID and a.continentID == b.continentID
        and Number(a.worldX) and Number(a.worldY) and Number(b.worldX) and Number(b.worldY)
        and addon.Router.Distance(a, b) <= yards
end

local function Expand(site)
    if not UsablePoint(site) or not Name(site.name) then return end
    local point = mapPosition(site.mapID, site.x, site.y)
    point.name, point.possible = site.name, site.possible
    return point
end

function Hearthstone.Init(storage, player, toWorld, changed)
    data, playerPosition, mapPosition, onArrival = storage, player, toWorld, changed
    pendingBind, pendingCast = nil, nil
    if type(data.inns) ~= "table" then data.inns = {} end
end

local function RememberInn(name, point)
    if not Name(name) or not UsablePoint(point) then return end
    local site = { name = name, mapID = point.mapID, x = point.x, y = point.y }
    for i, old in ipairs(data.inns) do
        if UsablePoint(old) and old.mapID == site.mapID and old.name == name and Near(Expand(old), point, 80) then
            table.remove(data.inns, i)
            break
        end
    end
    table.insert(data.inns, 1, site)
    if #data.inns > 48 then table.remove(data.inns) end
    return site
end

local function LearnArrival(allowShortTrip)
    local cast = pendingCast
    if not cast or not cast.untilTime then return end
    if GetTime() > cast.untilTime then pendingCast = nil return end
    if cast.loading then return end
    if allowShortTrip then cast.allowShortTrip = true end
    local point = playerPosition()
    if not UsablePoint(point) then return end
    local from = cast.from
    local moved = from and point.continentID and from.continentID
        and Number(point.worldX) and Number(point.worldY)
        and Number(from.worldX) and Number(from.worldY) and not Near(from, point, 40)
    -- A short trip or an instance with no origin can still recenter the
    -- camera. Keep the stricter world-distance check for learning an inn.
    if from and point.mapID == from.mapID and point.x == from.x and point.y == from.y then return end
    if not moved and not cast.allowShortTrip and not (from and point.mapID ~= from.mapID) then return end
    pendingCast = nil
    if moved and cast.name and BindName() == cast.name then data.bind = RememberInn(cast.name, point) end
    if onArrival then onArrival(point) end
end

function Hearthstone.OnEvent(event, arg1, arg2, arg3)
    if not data then return end
    if event == "CONFIRM_BINDER" then
        local site = RememberInn(arg1, playerPosition())
        pendingBind = site and { site = site, expires = GetTime() + 60 }
    elseif event == "HEARTHSTONE_BOUND" then
        local name = BindName()
        local bind = pendingBind and pendingBind.expires >= GetTime() and Expand(pendingBind.site)
        local point = playerPosition()
        -- The bind event gives no coordinates. Trust the nearby native inn
        -- prompt, or wait for a real cast to confirm the new destination.
        data.bind = bind and bind.name == name and Near(bind, point, 40) and pendingBind.site or nil
        pendingBind, pendingCast = nil, nil
        if onArrival then onArrival() end
    elseif event == "PLAYER_LEAVING_WORLD" then
        if pendingCast then pendingCast.loading = true end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if pendingCast and event == "PLAYER_ENTERING_WORLD" then pendingCast.loading = nil end
        LearnArrival(event == "PLAYER_ENTERING_WORLD")
    elseif Readable(arg1) and arg1 == "player" and Readable(arg2) and arg2
        and Number(arg3) and arg3 == HEARTHSTONE_SPELL then
        if event == "UNIT_SPELLCAST_START" then
            local point = playerPosition()
            pendingCast = { from = UsablePoint(point) and point or nil, name = BindName(), guid = arg2 }
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" and pendingCast and pendingCast.guid == arg2 then
            pendingCast.untilTime = GetTime() + 20
            LearnArrival()
            if pendingCast then
                local cast = pendingCast
                C_Timer.After(.2, LearnArrival)
                C_Timer.After(1, LearnArrival)
                C_Timer.After(3, function() if pendingCast == cast then LearnArrival(true) end end)
            end
        end
    end
end

function Hearthstone.CurrentBind()
    local name = BindName()
    return name, data and type(data.bind) == "table" and data.bind.name == name and Expand(data.bind) or nil
end

function Hearthstone.KnownInns(maps)
    local sites = {}
    for _, site in ipairs(data and data.inns or {}) do
        if UsablePoint(site) and Name(site.name) and maps[site.mapID] then sites[#sites + 1] = site end
    end
    return sites
end

local function HasStone()
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    if count then
        local ok, n = pcall(count, HEARTHSTONE_ITEM, false)
        if ok and Number(n) then return n > 0 end
    end
    if C_Container and C_Container.PlayerHasHearthstone then
        local ok, id = pcall(C_Container.PlayerHasHearthstone)
        return ok and Number(id) and id == HEARTHSTONE_ITEM
    end
end

local function Unavailable(check, ...)
    if not check then return false end
    local ok, value = pcall(check, ...)
    return not ok or not Readable(value) or value == true
end

function Hearthstone.InCombat()
    return Unavailable(InCombatLockdown) or Unavailable(UnitAffectingCombat, "player")
end

function Hearthstone.Ready()
    if not HasStone() or Hearthstone.InCombat()
        or Unavailable(UnitIsDeadOrGhost, "player") or Unavailable(UnitOnTaxi, "player")
        or Unavailable(IsFlying) then return false end
    local cooldown = C_Container and C_Container.GetItemCooldown or GetItemCooldown
    if not cooldown then return false end
    local ok, start, duration, enabled = pcall(cooldown, HEARTHSTONE_ITEM)
    return ok and Number(start) and start >= 0 and Number(duration) and duration >= 0
        and Readable(enabled) and (enabled == true or enabled == 1)
        and (duration == 0 or start + duration <= GetTime())
end

local function Legs(start, route, travel)
    local current, result = start, {}
    for i = 1, math.min(#route, LEGS) do
        local stop = route[i]
        result[i] = { from = current, to = stop, seconds = travel(current, stop) }
        current = addon.Router.Exit(stop)
    end
    return result
end

function Hearthstone.Plan(start, route)
    if not start or #route == 0 or not data or not data.bind then return end
    local _, home = Hearthstone.CurrentBind()
    if not home or not Hearthstone.Ready() then return end
    local best, saving = nil, MIN_SAVING
    for index, leg in ipairs(Legs(start, route, addon.Router.TravelSeconds)) do
        local onward = leg.seconds and addon.Router.TravelSeconds(home, leg.to)
        local via = onward and CAST_AND_LOAD_SECONDS + onward
        if via and leg.seconds - via >= MIN_SAVING and (not best or leg.seconds - via > saving) then
            saving = leg.seconds - via
            best = { name = home.name, index = index, walk = leg.seconds, via = via, savings = saving }
        end
    end
    return best
end

-- Simulate one rebind on an existing leg and at most one later Hearthstone.
-- A hypothetical cooldown is not counted as ready now.
function Hearthstone.SuggestBind(start, route, alternatives, travel)
    if not start or #route < 2 then return end
    travel = travel or addon.Router.TravelSeconds
    local legs, visited = Legs(start, route, travel), {}
    local _, home = Hearthstone.CurrentBind()
    local homeSaving = 0
    if home then
        for _, leg in ipairs(legs) do
            local onward = leg.seconds and travel(home, leg.to)
            if onward then homeSaving = math.max(homeSaving, leg.seconds - CAST_AND_LOAD_SECONDS - onward) end
        end
    end
    for _, site in ipairs(data.inns) do
        if UsablePoint(site) then visited[#visited + 1] = site end
    end
    for _, site in ipairs(alternatives or {}) do visited[#visited + 1] = site end
    local best, bestSaving = nil, MIN_SAVING
    for _, site in ipairs(visited) do
        local inn = Expand(site)
        if inn and not Near(home, inn, 80) then
            local detour, bindIndex
            for index, leg in ipairs(legs) do
                local onward = leg.seconds and travel(inn, leg.to)
                if onward and detour then
                    local saving = leg.seconds - onward - CAST_AND_LOAD_SECONDS - detour
                    if saving > homeSaving + bestSaving then
                        bestSaving = saving - homeSaving
                        best = { inn = inn, savings = saving, improvement = bestSaving, detour = detour,
                            bindIndex = bindIndex, returnIndex = index, currentBind = home and home.name }
                    end
                end
                if onward then
                    local approach = travel(leg.from, inn)
                    local extra = approach and math.max(0, approach + onward - leg.seconds) + BIND_SECONDS
                    if extra and extra <= MAX_BIND_DETOUR and (not detour or extra < detour) then
                        detour, bindIndex = extra, index
                    end
                end
            end
        end
    end
    return best
end
