local _, addon = ...
local Thanks = {}
addon.BuffThanks = Thanks

local options, events, targetButton, buffButton, offer
local waiting, hint, returnStatus
local thanked, nextEmote = {}, 0
local seen, retry, lastResult = {}, nil, nil

function Thanks.Report()
    local status = options.autoThankBuffs and (lastResult or "On · waiting for a new buff") or "Off · enable under Social"
    if options.autoThankBuffs and returnStatus then status = status .. " · " .. returnStatus end
    print("QuestLoom · Buff thanks · " .. status)
end

-- Single-target spells only. Resolve the localized name so the client can
-- select a learned rank. The second ID is the equivalent group buff.
local buffs = {
    {1243, 21562},                  -- Power Word: Fortitude
    {1126, 21849},                  -- Mark of the Wild
    {1459, 23028, mana=true},       -- Arcane Intellect
    {20217, 25898},                 -- Blessing of Kings
    {19742, 25894, mana=true},      -- Blessing of Wisdom
    {19740, 25782},                 -- Blessing of Might
    {14752, 27681},                 -- Divine Spirit
    {467},                          -- Thorns
    {976, 27683},                   -- Shadow Protection
}

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
    return nil
end

local function CanEmote()
    if InCombatLockdown() or Read(UnitIsDeadOrGhost("player")) ~= false then return false end
    local _, kind = IsInInstance()
    return kind ~= "arena" and kind ~= "pvp"
end

local function Enabled()
    return options.autoThankBuffs and CanEmote() and not addon.AurasRestricted()
end

local function OtherPlayer(unit)
    if type(unit) ~= "string" or unit == "" or not Read(_G.UnitIsPlayer(unit)) then return end
    local guid, player = Read(UnitGUID(unit)), Read(UnitGUID("player"))
    if guid and player and guid ~= player then return guid end
end

local function Caster(unit)
    local guid = OtherPlayer(unit)
    if guid and Read(_G.UnitCanAssist("player", unit)) then return guid end
end

local function Nearby(unit)
    if _G.UnitIsVisible and not Read(_G.UnitIsVisible(unit)) then return false end
    if _G.UnitDistanceSquared then
        local ok, distance, checked = pcall(_G.UnitDistanceSquared, unit)
        if ok and Read(checked) and type(Read(distance)) == "number" then
            return distance >= 0 and distance <= 40 * 40
        end
    end
    if _G.UnitInRange then
        local ok, inRange, checked = pcall(_G.UnitInRange, unit)
        if ok and Read(checked) then return Read(inRange) == true end
    end
    -- Non-group players may only expose interaction range.
    if _G.CheckInteractDistance then
        local ok, close = pcall(_G.CheckInteractDistance, unit, 4)
        return ok and Read(close) == true
    end
    return false
end

-- A rank-one ID may be absent even though the localized spell is in
-- the player's book at a higher rank. Let the secure action use that name.
local function KnownBuffs()
    local book = _G.C_SpellBook
    local known = book and book.IsSpellKnown or _G.IsPlayerSpell or _G.IsSpellKnown
    local spells = {}
    if not C_Spell or not C_Spell.GetSpellName then return spells end
    for _, buff in ipairs(buffs) do
        local name = Read(C_Spell.GetSpellName(buff[1]))
        if name and ((known and Read(known(buff[1]))) or (book and book.FindSpellBookSlotForSpell
            and Read(book.FindSpellBookSlotForSpell(name)))) then
            spells[#spells+1] = {name=name, mana=buff.mana, group=buff[2] and Read(C_Spell.GetSpellName(buff[2]))}
        end
    end
    return spells
end

local function ReturnSpell(unit, spells)
    local auras = _G.C_UnitAuras
    if not auras.GetAuraDataByIndex or not C_Spell.IsSpellInRange or not C_Spell.IsSpellUsable
        or Read(UnitIsDeadOrGhost(unit)) ~= false then return end
    local active = {}
    for index = 1, 40 do
        local ok, aura = pcall(auras.GetAuraDataByIndex,unit,index,"HELPFUL")
        if not ok or (issecretvalue and issecretvalue(aura)) then return end
        if not aura then break end
        local name = Read(aura.name)
        if not name then return end
        active[name] = true
    end
    local mana = Read(_G.UnitPowerType(unit)) == 0
    local missing = false
    for _, buff in ipairs(spells) do
        local name = buff.name
        if (not buff.mana or mana) and not active[name] and not active[buff.group] then
            missing = true
            if Read(C_Spell.IsSpellInRange(name, unit)) and Read(C_Spell.IsSpellUsable(name)) then
                return name, C_Spell.GetSpellTexture(name)
            end
        end
    end
    return nil, nil, missing
end

local function Dismiss()
    if not offer or InCombatLockdown() then return end
    local button = offer.button
    offer = nil
    _G.UnregisterStateDriver(button, "visibility")
    button:Hide()
    button:SetAttribute("type", nil)
    button:SetAttribute("unit", nil)
    button:SetAttribute("spell", nil)
end

local function Valid()
    if not offer or GetTime() >= offer.expires then return false end
    if offer.levelEmote then
        return options.nearbyLevelEmote == offer.levelMode and CanEmote() and OtherPlayer(offer.unit) == offer.guid
    end
    return Enabled() and Caster(offer.unit) == offer.guid
end

local function CreateButton(targeting)
    local frame = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    frame:Hide()
    frame:SetSize(248, 42)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -125)
    frame:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(.04, .08, .08, .94)
    frame.icon = frame:CreateTexture(nil, "ARTWORK")
    frame.icon:SetPoint("LEFT", 4, 0)
    frame.icon:SetSize(34, 34)
    frame.label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.label:SetPoint("LEFT", 45, 0)
    frame.label:SetPoint("RIGHT", -4, 0)
    frame:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    frame:SetScript("PreClick", function()
        -- A unit token can refer to someone else by the time the user clicks.
        if not offer or offer.button ~= frame then return end
        if not Valid() or (offer.levelEmote and not Nearby(offer.unit))
            or (not targeting and ReturnSpell(offer.unit, KnownBuffs()) ~= offer.spell) then Dismiss() end
    end)
    if not targeting then
        frame:SetScript("PostClick", function(_, _, down)
            if not down and offer and offer.button == frame then Dismiss() end
        end)
    end
    frame:SetScript("OnUpdate", function()
        if offer and offer.button == frame and not Valid() then Dismiss() end
    end)
    return frame
end

local function Nameplates()
    local api = _G.C_NamePlate
    return api and api.GetNamePlates and Read(api.GetNamePlates()) or {}
end

local function PlateToken(plate)
    if Read(plate) and (not plate.IsForbidden or not plate:IsForbidden()) then
        return plate.GetUnit and Read(plate:GetUnit()) or Read(plate.namePlateUnitToken) or Read(plate.unitToken)
    end
end

local function ResolveUnit(guid)
    if _G.UnitTokenFromGUID then
        local ok, token = pcall(_G.UnitTokenFromGUID,guid)
        if ok and Read(token) and token ~= "mouseover" and Caster(token) == guid then return token end
    end
    local raid = _G.IsInRaid and IsInRaid()
    local count = _G.GetNumGroupMembers and Read(GetNumGroupMembers()) or 0
    for i = 1, raid and count or count - 1 do
        local unit = (raid and "raid" or "party") .. i
        if Read(UnitGUID(unit)) == guid and Caster(unit) == guid then return unit end
    end
    for _,unit in ipairs({"target","focus"}) do
        if Read(UnitGUID(unit)) == guid and Caster(unit) == guid then return unit end
    end
    for _, plate in ipairs(Nameplates()) do
        local unit = PlateToken(plate)
        if unit and Read(UnitGUID(unit)) == guid and Caster(unit) == guid then return unit end
    end
end

local function CancelReturn()
    waiting = nil
    if hint then hint:Hide() end
end

-- Named thanks can succeed before a castable unit exists. Keep the
-- original deadline, and never act on a name or a recycled unit token.
local function TryReturn(request)
    if waiting ~= request then return end
    if offer or not Enabled() or GetTime() >= request.expires then
        returnStatus = "Return buff expired or cancelled"
        return CancelReturn()
    end
    local guid, name = request.guid, request.name
    local unit = request.unit ~= "mouseover" and Caster(request.unit) == guid and request.unit or ResolveUnit(guid)
    local spell, texture, missing
    if unit then
        spell, texture, missing = ReturnSpell(unit, request.spells)
        if missing == false then
            returnStatus = "No missing buff for " .. name
            return CancelReturn()
        end
    end
    if not spell then
        if not unit then
            returnStatus = "Select " .. name .. " to return a buff"
            if UIParent and UIParent.CreateFontString then
                if not hint then
                    hint = UIParent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                    hint:SetPoint("CENTER", UIParent, "CENTER", 0, -125)
                end
                hint:SetText(returnStatus)
                hint:Show()
            end
        else
            if hint then hint:Hide() end
            returnStatus = "Waiting for range or a usable buff for " .. name
        end
        if not C_Timer or not C_Timer.After then return CancelReturn() end
        C_Timer.After(.25, function() TryReturn(request) end)
        return
    end
    CancelReturn()
    returnStatus = "Offered " .. spell .. " for " .. name
    buffButton = buffButton or CreateButton(false)
    local button = buffButton
    offer = {button=button, unit=unit, guid=guid, spell=spell, expires=request.expires}
    button.label:SetText("Buff " .. name .. "\n|cffffffff" .. spell .. "|r")
    button.icon:SetTexture(texture)
    button:SetAttribute("unit", unit)
    button:SetAttribute("spell", spell)
    button:SetAttribute("type", "spell")
    _G.RegisterStateDriver(button, "visibility", "[combat] hide; show")
end

local function OfferReturn(unit, guid, name)
    CancelReturn()
    returnStatus = nil
    if offer or not _G.RegisterStateDriver or not _G.UnregisterStateDriver then return end
    local spells = KnownBuffs()
    if #spells == 0 then returnStatus = "No supported buff learned" return end
    waiting = {unit=unit, guid=guid, name=name, spells=spells, expires=GetTime()+12}
    TryReturn(waiting)
end

local function ChatAvailable()
    local chat = _G.C_ChatInfo
    return chat and chat.PerformEmote and (not chat.InChatMessagingLockdown
        or Read(chat.InChatMessagingLockdown()) == false)
end

local function ThankTarget(unit, guid, name, now, emoteName)
    if not ChatAvailable() then lastResult = "Chat unavailable" return end
    if not emoteName and Caster("target") ~= guid then return end
    -- A client may return false after performing the emote. Count one
    -- request so the next buff in the same pair cannot duplicate it.
    local ok, result = pcall(_G.C_ChatInfo.PerformEmote, "THANK", emoteName, true)
    if not ok or type(Read(result)) ~= "boolean" then lastResult = "Emote unavailable" return end
    for key, expires in pairs(thanked) do if expires <= now then thanked[key] = nil end end
    thanked[guid], nextEmote = now + 60, now + 3
    lastResult = emoteName and "Requested thanks by caster name" or "Requested thanks for the selected caster"
    retry = nil
    OfferReturn(unit, guid, name)
    return true
end

local function AuraCaster(id)
    local get = _G.C_UnitAuras.GetAuraCasterGUID
    if not get or not id then return end
    local ok, value = pcall(get,"player",id)
    if ok then return Read(value) end
end

local function NameForEmote(guid)
    if not _G.UnitNameFromGUID then return end
    local ok, name = pcall(_G.UnitNameFromGUID,guid)
    if ok and type(Read(name)) == "string" and name ~= "" then return name end
end

local function RetryName(id, guid, attempt)
    if not id or not _G.UnitNameFromGUID or not C_Timer or not C_Timer.After or attempt > 2 then return end
    local token = {}
    retry = token
    C_Timer.After(.5, function()
        local now = GetTime()
        if retry ~= token or not Enabled() or now < nextEmote or (thanked[guid] or 0) > now
            or not seen[id] or AuraCaster(id) ~= guid then return end
        local name = NameForEmote(guid)
        if not name then RetryName(id,guid,attempt+1) return end
        ThankTarget(ResolveUnit(guid),guid,name,now,name)
    end)
end

local function OfferTarget(unit, guid, name, now, levelEmote)
    if offer or not _G.RegisterStateDriver or not _G.UnregisterStateDriver then return end

    -- Changing targets requires a secure click. Use a separate button so
    -- releasing the target click can never activate the return spell.
    targetButton = targetButton or CreateButton(true)
    offer = {button=targetButton, unit=unit, guid=guid, name=name, expires=now + 12,
        levelEmote=levelEmote, levelMode=levelEmote and options.nearbyLevelEmote}
    local verb = levelEmote and levelEmote:lower() or "thank"
    targetButton.label:SetText("Target & " .. verb .. "\n|cffffffff" .. name .. "|r")
    targetButton.icon:SetTexture("Interface\\GossipFrame\\GossipGossipIcon")
    targetButton:SetAttribute("unit", unit)
    targetButton:SetAttribute("type", "target")
    _G.RegisterStateDriver(targetButton, "visibility", "[combat] hide; show")
    return true
end

local function OnAura(aura, now, helpful)
    local duration = Read(aura.duration)
    if (not helpful and not Read(aura.isHelpful)) or type(duration) ~= "number" or duration < 60 then return end
    local unit, id = Read(aura.sourceUnit), Read(aura.auraInstanceID)
    local guid, actual = Caster(unit), AuraCaster(id)
    if actual and actual ~= guid then
        -- A passer-by may have no sourceUnit. A recycled nameplate must
        -- never redirect the emote or the return spell to another player.
        local player = Read(UnitGUID("player"))
        if type(actual) ~= "string" or not actual:match("^Player%-") or not player or actual == player then return end
        guid, unit = actual, ResolveUnit(actual)
    elseif not guid then
        if not unit then lastResult = "Caster unavailable" end
        return
    end
    if (thanked[guid] or 0) > now then lastResult = "Already thanked this caster recently" return end
    if not ChatAvailable() then lastResult = "Chat unavailable" return end
    local named = NameForEmote(guid)
    if not unit and not named then
        lastResult = "Caster name unavailable"
        RetryName(id,guid,1)
        return
    end
    local name = named or Read(UnitFullName(unit))
    if type(name) ~= "string" or name == "" then return end
    if Read(UnitGUID("target")) == guid then return ThankTarget(unit, guid, name, now) end
    if named then return ThankTarget(unit,guid,name,now,named) end
    if OfferTarget(unit, guid, name, now) then
        lastResult = "Select the caster or click Target & thank"
        return true
    end
end

-- Keep a baseline for clients that report complete snapshots or refresh
-- an existing instance. An old login aura is not a new application.
local function Snapshot(now, notify)
    if addon.AurasRestricted() then return end
    local get = _G.C_UnitAuras.GetAuraDataByIndex
    if not get then return end
    local current = {}
    for index=1,80 do
        local ok, aura = pcall(get,"player",index,"HELPFUL")
        if not ok or (issecretvalue and issecretvalue(aura)) then return end
        if not aura then break end
        local id, expires = Read(aura.auraInstanceID), Read(aura.expirationTime)
        if type(id) == "number" and type(expires) == "number" then
            current[id] = expires
            local duration = Read(aura.duration)
            if notify and (not seen[id] or expires > seen[id]+1) and type(duration) == "number"
                and math.abs(now+duration-expires) <= 3 and OnAura(aura,now,true) then notify = false end
        end
    end
    seen = current
end

-- UNIT_LEVEL can arrive through several tokens for one player. Keep a
-- bounded session baseline and require an actual increase for that GUID.
local levels, levelCount = {}, 0
local levelEvents = {UNIT_LEVEL=true, NAME_PLATE_UNIT_ADDED=true, GROUP_ROSTER_UPDATE=true,
    UPDATE_MOUSEOVER_UNIT=true, PLAYER_FOCUS_CHANGED=true}

local function Observe(unit, changed)
    local guid = OtherPlayer(Read(unit))
    if not guid then return end
    local level = Read(UnitLevel(unit))
    if type(level) ~= "number" or level <= 0 then return end
    local previous = levels[guid]
    if not previous then
        if levelCount >= 512 then levels, levelCount = {}, 0 end
        levelCount = levelCount + 1
    end
    levels[guid] = level
    if not changed or not previous or level <= previous or not CanEmote() or not ChatAvailable()
        or not Nearby(unit) then return end

    local emote = options.nearbyLevelEmote
    if emote == "RANDOM" then emote = math.random(2) == 1 and "CLAP" or "CHEER" end
    local name = NameForEmote(guid)
    if Read(UnitGUID("target")) == guid then
        pcall(_G.C_ChatInfo.PerformEmote, emote, nil, true)
    elseif name then
        pcall(_G.C_ChatInfo.PerformEmote, emote, name, true)
    else
        local label = Read(UnitFullName(unit))
        if type(label) == "string" and label ~= "" then OfferTarget(unit, guid, label, GetTime(), emote) end
    end
end

local function ObserveGroup()
    local raid = _G.IsInRaid and IsInRaid()
    local count = _G.GetNumGroupMembers and Read(GetNumGroupMembers()) or 0
    for i = 1, raid and count or count - 1 do Observe((raid and "raid" or "party") .. i) end
end

local function LevelBaseline()
    levels, levelCount = {}, 0
    if not options.nearbyLevelEmote then return end
    Observe("target")
    Observe("focus")
    Observe("mouseover")
    ObserveGroup()
    for _, plate in ipairs(Nameplates()) do Observe(PlateToken(plate)) end
end

local function OnEvent(_, event, unit, update)
    if levelEvents[event] then
        if not options.nearbyLevelEmote then return end
        if event == "GROUP_ROSTER_UPDATE" then return ObserveGroup() end
        if event == "UPDATE_MOUSEOVER_UNIT" then return Observe("mouseover") end
        if event == "PLAYER_FOCUS_CHANGED" then return Observe("focus") end
        return Observe(unit, event == "UNIT_LEVEL")
    end
    if event == "PLAYER_TARGET_CHANGED" then
        if options.nearbyLevelEmote then Observe("target") end
        if not offer or offer.button ~= targetButton then return end
        if offer.levelEmote then
            if not Valid() then Dismiss() return end
            if OtherPlayer("target") == offer.guid then
                local emote = offer.levelEmote
                Dismiss()
                if ChatAvailable() and Nearby("target") then pcall(_G.C_ChatInfo.PerformEmote, emote, nil, true) end
            end
            return
        end
        local now = GetTime()
        if not Enabled() or now >= offer.expires then Dismiss() return end
        if Read(UnitGUID("target")) == offer.guid then
            local pending = offer
            Dismiss()
            -- Selecting the caster can change a relative token like targettarget.
            local source = Caster(pending.unit) == pending.guid and pending.unit or "target"
            ThankTarget(source, pending.guid, pending.name, now)
        elseif Caster(offer.unit) ~= offer.guid then
            Dismiss()
        end
        return
    end
    if event ~= "UNIT_AURA" then
        retry = nil
        CancelReturn()
        Dismiss()
        if event == "PLAYER_ENTERING_WORLD" then LevelBaseline() end
        if options.autoThankBuffs and _G.C_UnitAuras and event ~= "PLAYER_LEAVING_WORLD" then Snapshot(GetTime(),false) end
        return
    end
    if Read(unit) ~= "player" or not options.autoThankBuffs then return end
    local now = GetTime()
    if addon.AurasRestricted() then lastResult = "Skipped while auras are restricted" return end
    local notify = now >= nextEmote and not (offer and offer.button == targetButton) and Enabled()
    if not Read(update) or Read(update.isFullUpdate) then return Snapshot(now,notify) end
    for _, id in ipairs(Read(update.removedAuraInstanceIDs) or {}) do
        if Read(id) then seen[id] = nil end
    end
    for _, aura in ipairs(Read(update.addedAuras) or {}) do
        local id, expires = Read(aura.auraInstanceID), Read(aura.expirationTime)
        local duration = Read(aura.duration)
        local recent = type(expires) ~= "number" or type(duration) ~= "number"
            or math.abs(now+duration-expires) <= 3
        if id then seen[id] = type(expires) == "number" and expires or 0 end
        if notify and recent and OnAura(aura,now) then notify = false end
    end
    local refreshed = Read(update.updatedAuraInstanceIDs)
    if refreshed and #refreshed > 0 then Snapshot(now,notify) end
end

function Thanks.SettingsChanged()
    retry, lastResult, returnStatus = nil,nil,nil
    if not options.autoThankBuffs then CancelReturn() end
    local emote = options.nearbyLevelEmote
    if emote ~= "CLAP" and emote ~= "CHEER" and emote ~= "RANDOM" then options.nearbyLevelEmote = nil end
    local buffsEnabled = options.autoThankBuffs and _G.C_UnitAuras
    if offer and not Valid() then Dismiss() end
    LevelBaseline()
    if not events then
        if not buffsEnabled and not options.nearbyLevelEmote then return end
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", OnEvent)
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterEvent("PLAYER_LEAVING_WORLD")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
    for event in pairs(levelEvents) do
        if options.nearbyLevelEmote then events:RegisterEvent(event) else events:UnregisterEvent(event) end
    end
    if buffsEnabled or options.nearbyLevelEmote then events:RegisterEvent("PLAYER_TARGET_CHANGED")
    else events:UnregisterEvent("PLAYER_TARGET_CHANGED") end
    if buffsEnabled then
        events:RegisterUnitEvent("UNIT_AURA", "player")
        Snapshot(GetTime(),false)
    else
        events:UnregisterEvent("UNIT_AURA")
    end
end

function Thanks.Init(settings)
    options = settings
    options.autoThankBuffs = options.autoThankBuffs == true
    Thanks.SettingsChanged()
end
