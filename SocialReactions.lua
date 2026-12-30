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

-- The companion loads after QuestLoom. Look it up when opening Social or playing a joke.
function Reactions.VoicePack()
    local addons = _G.C_AddOns
    if not (addons and addons.IsAddOnLoaded and addons.GetAddOnLocalTable
        and addons.IsAddOnLoaded("QuestLoomVoices")) then return end
    local ok, pack = pcall(addons.GetAddOnLocalTable, "QuestLoomVoices")
    if ok and type(Read(pack)) == "table" and not (_G.issecrettable and _G.issecrettable(pack)) then return pack end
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

function Reactions.Init(saved)
    options = saved
    Reactions.SettingsChanged()
end
