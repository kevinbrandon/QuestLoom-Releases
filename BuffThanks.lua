local _, addon = ...
local Thanks = {}
addon.BuffThanks = Thanks

local options, events, targetButton, buffButton, offer
local thanked, nextEmote = {}, 0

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
end

local function Enabled()
    if not options.autoThankBuffs or InCombatLockdown() or Read(UnitIsDeadOrGhost("player")) ~= false then return false end
    local _, kind = IsInInstance()
    return kind ~= "arena" and kind ~= "pvp"
end

local function Caster(unit)
    if not unit or unit == "" or not Read(_G.UnitIsPlayer(unit)) or not Read(_G.UnitCanAssist("player", unit)) then return end
    local guid, player = Read(UnitGUID(unit)), Read(UnitGUID("player"))
    if guid and player and guid ~= player then return guid end
end

local function ReturnSpell(unit)
    local book, auras = _G.C_SpellBook, _G.C_UnitAuras
    if not book or not book.IsSpellKnown or not auras.GetAuraDataByIndex or not C_Spell
        or not C_Spell.IsSpellInRange or not C_Spell.IsSpellUsable or Read(UnitIsDeadOrGhost(unit)) ~= false then return end
    local active = {}
    for index = 1, 40 do
        local aura = auras.GetAuraDataByIndex(unit, index, "HELPFUL")
        if not aura then break end
        local name = Read(aura.name)
        if not name then return end
        active[name] = true
    end
    local mana = Read(_G.UnitPowerType(unit)) == 0
    for _, buff in ipairs(buffs) do
        if (not buff.mana or mana) and Read(book.IsSpellKnown(buff[1])) then
            local name = C_Spell.GetSpellName(buff[1])
            local group = buff[2] and C_Spell.GetSpellName(buff[2])
            if name and not active[name] and not active[group]
                and Read(C_Spell.IsSpellInRange(name, unit)) and Read(C_Spell.IsSpellUsable(name)) then
                return name, C_Spell.GetSpellTexture(name)
            end
        end
    end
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
    return offer and Enabled() and Caster(offer.unit) == offer.guid and GetTime() < offer.expires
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
        if not Valid() or (not targeting and ReturnSpell(offer.unit) ~= offer.spell) then Dismiss() end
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

local function OfferReturn(unit, guid, name)
    if offer or not _G.RegisterStateDriver or not _G.UnregisterStateDriver then return end
    local spell, texture = ReturnSpell(unit)
    if not spell then return end
    buffButton = buffButton or CreateButton(false)
    local button = buffButton
    offer = {button=button, unit=unit, guid=guid, spell=spell, expires=GetTime() + 12}
    button.label:SetText("Buff " .. name .. "\n|cffffffff" .. spell .. "|r")
    button.icon:SetTexture(texture)
    button:SetAttribute("unit", unit)
    button:SetAttribute("spell", spell)
    button:SetAttribute("type", "spell")
    _G.RegisterStateDriver(button, "visibility", "[combat] hide; show")
end

local function ChatAvailable()
    local chat = _G.C_ChatInfo
    return chat and chat.PerformEmote and (not chat.InChatMessagingLockdown
        or Read(chat.InChatMessagingLockdown()) == false)
end

local function ThankTarget(unit, guid, name, now)
    -- Omit the name so /thanks uses the selected player. Never send a
    -- generic emote or address whoever happened to be selected before.
    if not ChatAvailable() or Caster("target") ~= guid then return end
    local ok, sent = pcall(_G.C_ChatInfo.PerformEmote, "THANK", nil, true)
    if not ok or not Read(sent) then return end
    for key, expires in pairs(thanked) do if expires <= now then thanked[key] = nil end end
    thanked[guid], nextEmote = now + 60, now + 3
    OfferReturn(unit, guid, name)
    return true
end

local function OnAura(aura, now)
    -- Ignore heals over time, combat procs and anonymous or self-cast effects.
    if not Read(aura.isHelpful) or (Read(aura.duration) or 0) < 60 then return end
    local unit = Read(aura.sourceUnit)
    local guid = Caster(unit)
    if not guid or (thanked[guid] or 0) > now or not ChatAvailable() then return end
    local name, realm = UnitFullName(unit)
    if not Read(name) or name == "" then return end
    if Read(realm) and realm ~= "" then name = name .. "-" .. realm end
    if Read(UnitGUID("target")) == guid then return ThankTarget(unit, guid, name, now) end
    if offer or not _G.RegisterStateDriver or not _G.UnregisterStateDriver then return end

    -- Changing targets requires a secure click. Use a separate button so
    -- releasing the target click can never activate the return spell.
    targetButton = targetButton or CreateButton(true)
    offer = {button=targetButton, unit=unit, guid=guid, name=name, expires=now + 12}
    targetButton.label:SetText("Target & thank\n|cffffffff" .. name .. "|r")
    targetButton.icon:SetTexture("Interface\\GossipFrame\\GossipGossipIcon")
    targetButton:SetAttribute("unit", unit)
    targetButton:SetAttribute("type", "target")
    _G.RegisterStateDriver(targetButton, "visibility", "[combat] hide; show")
    return true
end

local function OnEvent(_, event, unit, update)
    if event == "PLAYER_TARGET_CHANGED" then
        if not offer or offer.button ~= targetButton then return end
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
        Dismiss()
        return
    end
    -- Full snapshots include existing buffs on login, reload and zoning.
    if unit ~= "player" or not update or update.isFullUpdate or not update.addedAuras then return end
    local now = GetTime()
    if now < nextEmote or (offer and offer.button == targetButton) or not Enabled() then return end
    for _, aura in ipairs(update.addedAuras) do
        if OnAura(aura, now) then break end
    end
end

function Thanks.SettingsChanged()
    if not options.autoThankBuffs then
        if events then
            events:UnregisterEvent("UNIT_AURA")
            events:UnregisterEvent("PLAYER_TARGET_CHANGED")
        end
        Dismiss()
    elseif _G.C_UnitAuras then
        if not events then
            events = CreateFrame("Frame")
            events:SetScript("OnEvent", OnEvent)
            events:RegisterEvent("PLAYER_REGEN_ENABLED")
            events:RegisterEvent("PLAYER_LEAVING_WORLD")
        end
        events:RegisterEvent("PLAYER_TARGET_CHANGED")
        events:RegisterUnitEvent("UNIT_AURA", "player")
    end
end

function Thanks.Init(settings)
    options = settings
    options.autoThankBuffs = options.autoThankBuffs == true
    Thanks.SettingsChanged()
end
