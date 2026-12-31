local _, addon = ...
local Reactions = {}
addon.SocialReactions = Reactions

local options, watcher
local fishing = {
    "I just tried to parry with my fishing pole. The worm did its best.",
    "I ran all that way with my fishing pole out. Still no bites on land.",
    "I made it halfway to town before I noticed my sword had a bobber.",
    "I was ready to charge into battle with a fishing pole. Bait was my entire strategy.",
    "I've been carrying my fishing pole into battle again. On the bright side, my line held.",
    "Just checked my weapon. Apparently I was planning to catch dinner by jousting.",
    "I had my fishing pole out so long I started looking for a bobber on the road.",
    "I just drew my fishing pole on a bush. We're both embarrassed.",
}
local cheetah = {
    "I left Cheetah on for a pack pull. I got to the dazed part really fast.",
    "Three against one and I brought my running shoes. Then I stood still.",
    "I put on Aspect of the Cheetah and immediately got caught by the entire food chain.",
    "I thought Cheetah would help me kite. Turns out I was the kite.",
    "I left Cheetah on. They took turns reminding me.",
    "Fastest hunter in the zone, right up until the first hit.",
    "I went into that fight as a cheetah and came out as a speed bump.",
    "I left Cheetah on and pulled a crowd. Apparently I'm the slowest thing in the herd.",
}
local last = {}
local function Read(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

-- The companion loads after QuestLoom. Look it up when opening settings or playing a joke.
function Reactions.VoicePack()
    local addons = _G.C_AddOns
    if not (addons and addons.IsAddOnLoaded and addons.GetAddOnLocalTable
        and addons.IsAddOnLoaded("QuestLoomVoices")) then return end
    local ok, pack = pcall(addons.GetAddOnLocalTable, "QuestLoomVoices")
    if ok and type(Read(pack)) == "table" and not (_G.issecrettable and _G.issecrettable(pack)) then return pack end
end

function Reactions.NarrationPack(id)
    local pack = id and Reactions.VoicePack()
    if pack and type(pack.HasNarration) == "function" and type(pack.ToggleNarration) == "function"
        and pack.HasNarration(id) then return pack end
end

local heard
local timers = {
    {key="offerDelayMinutes", label="After an offer", default=30, choices={0, 5, 15, 30, 60}, unit=" min"},
    {key="narrationMinutes", label="Objective replay delay", default=60, choices={0, 15, 30, 60, 120}, unit=" min"},
    {key="narrationDeparture", label="Leave by at least", default=600, choices={100, 300, 600, 900, 1200}, unit=" yd"},
}

local function Timer(settings, timer)
    for _, value in ipairs(timer.choices) do
        if settings[timer.key] == value then return value end
    end
    return timer.default
end

function Reactions.DescribeTimers(menu, settings)
    for _, timer in ipairs(timers) do
        local choice = menu:CreateButton(timer.label .. " · " .. Timer(settings, timer) .. timer.unit)
        choice:SetEnabled(function() return settings.autoNarrateQuests == true end)
        for _, value in ipairs(timer.choices) do
            choice:CreateRadio(value .. timer.unit, function(v) return Timer(settings, timer) == v end,
                function(v) settings[timer.key] = v end, value)
        end
    end
end

-- The same entry radius used for the map's farming search. An exact
-- objective-area hit has distance zero, even far from the route marker.
local function InArea(proximity, id)
    local nearest = proximity and proximity[id]
    return nearest and nearest <= 40^2
end

-- The pack reports actual playback, including natural completion and
-- interruptions. A successful toggle can also mean the sound stopped.
local function PlaybackChanged(id)
    return function(active)
        if not active and Reactions.narratingQuest ~= id then return end
        Reactions.narratingQuest = active and id or nil
        if addon.QuestOfferSounds then addon.QuestOfferSounds.Narrating(active) end
        if addon.Tracker and addon.Tracker.RefreshNarration then addon.Tracker.RefreshNarration() end
    end
end

function Reactions.ToggleNarration(id)
    local pack = Reactions.NarrationPack(id)
    if not pack then return false end
    -- Manual play and stop are independent of automatic playback history.
    pack.ToggleNarration(id, PlaybackChanged(id))
    return true
end

local function Blocked(check, ...)
    if not check then return false end
    local ok, flag = pcall(check, ...)
    return not ok or (issecretvalue and issecretvalue(flag)) or flag == true or flag == 1
end

function Reactions.NarrationRange()
    local yards = options and options.narrationYards
    return type(yards) == "number" and yards > 0 and yards < 600 and yards or 100
end

local function AutomaticPack(selectedOffer)
    if Blocked(UnitOnTaxi, "player") or Blocked(IsFlying) then return nil, "In flight" end
    if Blocked(UnitInVehicle, "player") then return nil, "In vehicle" end
    if Blocked(UnitIsDeadOrGhost, "player") then return nil, "Dead or ghost" end
    if addon.Transit and addon.Transit.OnTransport(selectedOffer) then return nil, "Transport or boarding area" end
    local pack = Reactions.VoicePack()
    if not pack or type(pack.PlayNarration) ~= "function" or type(pack.HasNarration) ~= "function" then
        return nil, "QuestLoom Voices unavailable"
    end
    return pack
end

local function NarrationTime()
    return GetServerTime and GetServerTime() or time and time() or GetTime()
end

-- Opening an offer is independent of proximity history.
function Reactions.NarrateOffer(id)
    local pack, reason = AutomaticPack(true)
    if not pack then return reason end
    if not pack.HasNarration(id) then return "Recording missing" end
    local alreadyPlaying = Reactions.narratingQuest == id
    if pack.PlayNarration(id, true, PlaybackChanged(id)) then
        if not alreadyPlaying then
            local entry = heard[id] or {}
            entry.offerUntil = NarrationTime() + Timer(options, timers[1])*60
            heard[id] = entry
        end
        return "Playback started or already active"
    end
    return "Voice pack busy or sound failed"
end

-- A single stop can contain both an accepted quest and proposed pickups.
local function IsPickup(stop, id)
    if not stop.pickups then return stop.kind == "pickup" or stop.kind == "possiblePickup" end
    for _, pickup in ipairs(stop.pickups) do
        if pickup.questID == id then return true end
    end
    return false
end

local retryAt = 0
function Reactions.CheckNarration(player, route, distances, distanceSq, proximity)
    if not options or not options.autoNarrateQuests or not player.worldX or not player.worldY then return end
    local now = GetTime()
    local stamp = NarrationTime()
    local radiusSq = Reactions.NarrationRange()^2
    for id, origin in pairs(heard) do
        local d = origin.worldX and distanceSq(player, origin)
        local inside = InArea(proximity, id) or (distances[id] and distances[id] <= radiusSq)
        -- The distance and time conditions can be satisfied in either order.
        -- Remaining inside a broad drop area is never a fresh arrival.
        if not inside and d and d >= Timer(options, timers[3])^2 then origin.departed = true end
        if (not origin.worldX or origin.departed) and stamp >= (origin.nextAt or 0)
            and stamp >= (origin.offerUntil or 0) and (not inside or not origin.inside) then
            heard[id] = nil
        else
            origin.inside = inside or nil
        end
    end
    if now < retryAt or (addon.QuestDialogs and addon.QuestDialogs.WaitingForGreeting()) then return end
    local pack = AutomaticPack()
    if not pack then return end
    for _, stop in ipairs(route) do
        local d = distances[stop]
        if not (stop.partyMembers and not stop.partyForYou) and not addon.MinimapOverlay.DifferentFloors(player, stop) then
            for _, id in ipairs(stop.questIDs) do
                if not heard[id] and ((d and d <= radiusSq) or InArea(proximity, id))
                    and not IsPickup(stop, id) and pack.HasNarration(id) then
                    -- A busy narrator declines. Recheck location and travel on the next tick.
                    retryAt = now + 1
                    if pack.PlayNarration(id, false, PlaybackChanged(id)) then
                        heard[id] = {continentID=stop.continentID, worldX=stop.worldX, worldY=stop.worldY,
                            nextAt=stamp + Timer(options, timers[2])*60, inside=true}
                    end
                    return
                end
            end
        end
    end
end

local function React(key, lines)
    if not options or options[key] ~= true then return end
    if UnitIsDeadOrGhost and Read(UnitIsDeadOrGhost("player")) ~= false then return end
    if IsInInstance then
        local _, kind = IsInInstance()
        kind = Read(kind)
        if kind == "arena" or kind == "pvp" then return end
    end
    local pack = Reactions.VoicePack()
    if not pack or type(Read(pack.PlayJoke)) ~= "function" then return end
    local prior = last[key]
    local index = math.random(#lines - (prior and 1 or 0))
    if prior and index >= prior then index = index + 1 end
    local ok, played = pcall(pack.PlayJoke, lines[index])
    if ok and Read(played) then last[key] = index end
end

function Reactions.Fishing()
    React("fishingPoleJokes", fishing)
end

local function CheetahActive()
    local api = _G.C_UnitAuras
    if not (api and api.GetPlayerAuraBySpellID) then return false end
    local ok, aura = pcall(api.GetPlayerAuraBySpellID, 5118)
    return ok and type(Read(aura)) == "table"
end

-- Count each opponent once per continuous Cheetah stretch in this fight.
-- A nearby hostile in someone else's fight is not evidence of engagement.
local seen, count, triggered
local function Engaged(unit, who)
    if _G.UnitThreatSituation and type(Read(_G.UnitThreatSituation(who, unit))) == "number" then return true end
    return _G.UnitIsUnit and Read(_G.UnitIsUnit(unit .. "target", who)) == true
end

local function Observe(unit)
    if not seen or type(Read(unit)) ~= "string" then return end
    local guid = Read(UnitGUID(unit))
    if type(guid) ~= "string" or seen[guid] or not Read(_G.UnitCanAttack("player", unit))
        or not Read(UnitAffectingCombat(unit)) or Read(UnitIsDeadOrGhost(unit)) ~= false then return end
    if not Engaged(unit, "player") and not (Read(UnitExists("pet")) and Engaged(unit, "pet")) then return end
    seen[guid], count = true, count + 1
    if count == 3 then triggered, seen = true, nil end
end

local function ScanVisible()
    Observe("target")
    Observe("pettarget")
    Observe("mouseover")
    local api = _G.C_NamePlate
    local plates = api and api.GetNamePlates and Read(api.GetNamePlates())
    for _, plate in ipairs(plates or {}) do
        if not seen then break end
        if Read(plate) and (not plate.IsForbidden or not plate:IsForbidden()) then
            Observe(plate.GetUnit and Read(plate:GetUnit()) or Read(plate.namePlateUnitToken) or Read(plate.unitToken))
        end
    end
end

local function CheckAspect()
    if triggered then return end
    if not CheetahActive() then seen = nil return end
    if seen then return end
    seen, count = {}, 0
    ScanVisible()
end

local combatEvents = {"NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT",
    "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "UNIT_TARGET"}
local function OnEvent(self, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        self:RegisterUnitEvent("UNIT_AURA", "player")
        for _, name in ipairs(combatEvents) do self:RegisterEvent(name) end
        CheckAspect()
    elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
        local react = triggered and event == "PLAYER_REGEN_ENABLED"
        seen, triggered = nil, nil
        self:UnregisterEvent("UNIT_AURA")
        for _, name in ipairs(combatEvents) do self:UnregisterEvent(name) end
        if react then React("cheetahJokes", cheetah) end
    elseif event == "UNIT_AURA" then CheckAspect()
    elseif event == "PLAYER_TARGET_CHANGED" then Observe("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then Observe("mouseover")
    elseif event == "UNIT_TARGET" and Read(unit) == "pet" then Observe("pettarget")
    elseif seen and event == "UNIT_THREAT_SITUATION_UPDATE" and (Read(unit) == "player" or Read(unit) == "pet") then
        -- An existing plate may have joined combat without changing its target.
        ScanVisible()
    else Observe(unit) end
end

function Reactions.SettingsChanged()
    if not options then return end
    if options.cheetahJokes ~= true or select(2, UnitClass("player")) ~= "HUNTER" then
        if watcher then watcher:UnregisterAllEvents() end
        seen, triggered = nil, nil
        return
    end
    if not watcher then
        watcher = CreateFrame("Frame")
        watcher:SetScript("OnEvent", OnEvent)
    end
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    if not seen and not triggered and Read(UnitAffectingCombat("player")) then OnEvent(watcher, "PLAYER_REGEN_DISABLED") end
end

function Reactions.Init(saved, character)
    options, retryAt = saved, 0
    heard = character and character.narratedWaypoints
    if type(heard) ~= "table" then heard = {} end
    -- Discard legacy offer-only hour timers, but keep the separate offer deadline.
    for id, origin in pairs(heard) do
        if not origin.worldX and (not origin.offerUntil or (not origin.inside and origin.offerUntil <= NarrationTime())) then
            heard[id] = nil
        end
    end
    if character then character.narratedWaypoints = heard end
    Reactions.SettingsChanged()
end
