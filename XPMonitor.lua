local _, addon = ...
local Monitor = { IdleSeconds = 10, RateSeconds = 15 }
addon.XPMonitor = Monitor

local run, options, routeEnabled, inWorld, baseline, lastActivity, target, pending
local status, expectedLevel, deadEvent
local waypoint, earnedXP, recentGain, turnInAward, levelProgress

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Count(value)
    return Readable(value) and type(value) == "number" and value >= 0 and value < math.huge
end

local function PlayerFlag(getter)
    if not getter then return false end
    local value = getter("player")
    return Readable(value) and value == true
end

local function IsDead()
    return deadEvent or PlayerFlag(UnitIsDeadOrGhost) or PlayerFlag(UnitIsDead) or PlayerFlag(UnitIsGhost)
end

local function Touch(now)
    if lastActivity then
        local elapsed = now - lastActivity
        if elapsed > 0 and elapsed <= Monitor.IdleSeconds then
            if waypoint then
                waypoint.seconds = waypoint.seconds + math.max(0, now - math.max(lastActivity, waypoint.since))
            end
            if target then target.seconds = target.seconds + math.max(0, now - math.max(lastActivity, target.since)) end
        end
    end
    lastActivity = now
end

local function ReadXP()
    levelProgress = nil
    if not (UnitLevel and UnitXP and UnitXPMax) then return end
    local level, xp, max = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
    if not Count(level) or level == 0 or not Count(xp) or not Count(max) or xp > max then return end
    if expectedLevel and level < expectedLevel then return end
    local old = baseline
    if old and level == old.level and xp < old.xp then return end -- XP reset arrived before the level-up.
    baseline = { level = level, xp = xp, max = max }
    local cap = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if max > xp and (not Count(cap) or cap == 0 or level < cap) then
        levelProgress = { level = level + 1, remaining = max - xp }
    end
    expectedLevel = nil
    if not old then return 0 end
    if level == old.level then return xp - old.xp end
    if level == old.level + 1 and old.max > 0 then return old.max - old.xp + xp end
    -- A discontinuity is not a measurable award. Rebase without guessing the XP in skipped levels.
    target, pending, turnInAward, recentGain = nil, nil, nil, nil
    return 0
end

local function Blocked()
    if not routeEnabled or options.xpPaused then return "paused" end
    if not inWorld then return "loading" end
    if IsDead() then return "dead" end
    if PlayerFlag(UnitIsAFK) then return "afk" end
end

function Monitor.Rate(sample)
    if sample and sample.seconds >= Monitor.RateSeconds then return sample.xp * 60 / sample.seconds end
end

local function LevelProjection()
    if not levelProgress then return end
    local rate = Monitor.Rate(waypoint)
    return { level = levelProgress.level, remaining = levelProgress.remaining,
        seconds = rate and rate > 0 and levelProgress.remaining * 60 / rate or nil }
end

local function Publish()
    if addon.Tracker.SetXPState then
        addon.Tracker.SetXPState(waypoint, status, target and target.title, run.last, LevelProjection())
    end
end

function Monitor.Init(saved, prefs)
    run, options = saved, prefs
    run.seconds, run.xp = nil, nil -- The meter now measures one waypoint, not a cumulative session.
    routeEnabled, inWorld, deadEvent = false, true, false
    waypoint, earnedXP, recentGain, turnInAward, levelProgress = nil, 0, nil, nil, nil
    baseline, lastActivity, target, pending, expectedLevel = nil, nil, nil, nil, nil
    status = "paused"
end

function Monitor.Tick(activity)
    local blocked = Blocked()
    if blocked then
        lastActivity, expectedLevel = nil, nil
        if blocked ~= "loading" then baseline = nil end
        if blocked == "afk" or blocked == "dead" then pending = nil end
        recentGain, turnInAward = nil, nil
        status = blocked
        Publish()
        return
    end
    local now = GetTime()
    local xp = ReadXP()
    local speed = GetUnitSpeed and GetUnitSpeed("player")
    if turnInAward and now >= turnInAward.expiresAt then turnInAward = nil end
    if xp and xp > 0 then
        earnedXP = earnedXP + xp
        recentGain = { amount = xp, time = now }
        local credited = xp
        if turnInAward then
            local reward = math.min(xp, turnInAward.remaining)
            if not waypoint or waypoint.key ~= turnInAward.key then credited = credited - reward end
            turnInAward.remaining = turnInAward.remaining - reward
            if turnInAward.remaining == 0 then turnInAward = nil end
        end
        if waypoint then waypoint.xp = waypoint.xp + credited end
    end
    if activity or (xp and xp > 0) or (Count(speed) and speed > 0) or PlayerFlag(UnitAffectingCombat) then
        Touch(now)
    end
    if not (UnitXP and UnitXPMax) then status = "unavailable"
    elseif lastActivity and now - lastActivity < Monitor.IdleSeconds then status = "tracking"
    else status = "idle" end

    if pending and now >= pending.checkAt then
        local gained = earnedXP - pending.startXP
        if gained >= pending.reward and pending.seconds >= 1 then
            run.last = { title = pending.title, xp = gained, seconds = pending.seconds,
                estimatedXP = pending.estimatedXP, estimatedSeconds = pending.estimatedSeconds }
            pending = nil
        elseif now >= pending.expiresAt then
            pending = nil
        end
    end
    Publish()
end

function Monitor.SetRouteEnabled(enabled)
    if routeEnabled == enabled then return end
    if not enabled then
        Monitor.Tick()
        target, pending = nil, nil
    end
    routeEnabled = enabled
    Monitor.Tick()
end

function Monitor.Reset()
    run.last, earnedXP, recentGain, turnInAward = nil, 0, nil, nil
    if waypoint then waypoint.xp, waypoint.seconds, waypoint.since = 0, 0, GetTime() end
    baseline, lastActivity, target, pending, expectedLevel = nil, nil, nil, nil, nil
    Monitor.Tick()
end

function Monitor.PauseChanged()
    pending = nil
    Monitor.Tick()
end

function Monitor.SetTarget(stop, sort)
    if routeEnabled and IsDead() then return end
    local kind = stop and stop.kind or "objective"
    if kind == "possiblePickup" then kind = "pickup" end
    local key = stop and (stop.nodeKey and ("gather:" .. stop.nodeKey)
        or stop.questID and (kind .. ":" .. stop.questID .. (stop.objectiveIndex and ":" .. stop.objectiveIndex or "")))
    local now = GetTime()
    local changed = key ~= (waypoint and waypoint.key)
    if changed then
        waypoint = key and { key = key, xp = 0, seconds = 0, since = now } or nil
    end
    -- An objective and its turn-in are different waypoints, but one validation sample.
    local keep = sort == "xp" and stop and target and stop.questID == target.id
    if not keep then
        local estimate = sort == "xp" and stop and stop.estimate
        target = nil
        if not Blocked() and estimate and estimate.rate and stop.questID then
            target = { id = stop.questID, title = stop.title, estimatedXP = estimate.xp,
                estimatedSeconds = estimate.seconds, startXP = earnedXP, since = now, seconds = 0 }
        end
    end
    if changed then Publish() end
end

local function WatchTurnInReward(reward, now)
    -- Quest XP can arrive on either side of QUEST_TURNED_IN, including after a rebuild.
    local alreadyPaid = recentGain and now - recentGain.time <= 0.4 and recentGain.amount >= reward
    if not alreadyPaid and waypoint then
        turnInAward = { key = waypoint.key, remaining = reward, expiresAt = now + 2 }
    end
end

local activityEvents = {
    PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true, GOSSIP_SHOW = true,
    QUEST_GREETING = true, QUEST_DETAIL = true, QUEST_PROGRESS = true, QUEST_COMPLETE = true,
    QUEST_ACCEPTED = true, LOOT_OPENED = true,
}

function Monitor.OnEvent(event, arg1, arg2)
    if event == "PLAYER_LEAVING_WORLD" then
        inWorld, lastActivity, expectedLevel = false, nil, nil
        status = "loading"
        Publish()
    elseif event == "PLAYER_ENTERING_WORLD" then
        inWorld, lastActivity, deadEvent = true, nil, false
        Monitor.Tick()
    elseif event == "PLAYER_DEAD" then
        deadEvent = true
        Monitor.Tick()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        deadEvent = false
        Monitor.Tick()
    elseif event == "PLAYER_LEVEL_UP" then
        if Count(arg1) and (not baseline or arg1 > baseline.level) then
            expectedLevel, levelProgress = arg1, nil
            Publish()
        end
        -- Poll on the next tick when the XP and level getters have caught up.
    elseif event == "PLAYER_XP_UPDATE" then
        if Readable(arg1) and arg1 == "player" and not expectedLevel then Monitor.Tick() end
    elseif event == "PLAYER_FLAGS_CHANGED" then
        if Readable(arg1) and arg1 == "player" then Monitor.Tick() end
    elseif event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then
        if Readable(arg1) and arg1 == "player" and not Blocked() then Touch(GetTime()) end
    elseif event == "QUEST_TURNED_IN" then
        if not Count(arg1) then return end
        if Blocked() then target, pending = nil, nil return end
        Monitor.Tick(true)
        -- Don't attribute another quest's reward to the current validation sample.
        pending = nil
        if Count(arg2) and arg2 > 0 then
            local now = GetTime()
            WatchTurnInReward(arg2, now)
            if target and target.id == arg1 and target.seconds >= 1 then
                target.reward = arg2
                target.checkAt, target.expiresAt = now + 0.75, now + 3
                pending = target
            end
        end
        target = nil
    elseif activityEvents[event] and not Blocked() then
        Touch(GetTime())
    end
end
