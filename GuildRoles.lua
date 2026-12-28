local _, addon = ...
local Roles = {}
addon.GuildRoles = Roles
local flags, finder = addon.GuildFlags, addon.GuildFinder
local roles = {
    { "Tank", flags.Flags.tank, "TANK", "INV_Shield_04" },
    { "Healer", flags.Flags.healer, "HEALER", "Spell_Holy_Heal" },
    { "DPS", flags.Flags.damage, "DAMAGER", "Ability_DualWield" },
}

local function Toggle(saved, bit)
    if finder.GuildSettings() ~= saved then return end
    saved.planFlags = (saved.planFlags or 0) + (flags.Has(saved.planFlags, bit) and -bit or bit)
    if addon.GuildExchange then addon.GuildExchange.Mark("settings") end
    local intent = addon.GuildSync.Intent()
    if intent then
        -- Preserve the existing quest, dungeon and availability choices.
        finder.SetIntent({flags=saved.planFlags - saved.planFlags%8 + intent.flags%8, dungeon=intent.dungeon,
            access=intent.access, switching=intent.switching})
    end
end

function Roles.Row(person, alt)
    local current = alt and alt.current or person and person.localView
    local saved = current and finder.GuildSettings()
    local note = person and person.snapshot
    local mask, source
    if saved then
        mask, source = saved.planFlags or 0, "Click to toggle a role. You can select more than one."
    elseif person and person.intent then
        mask, source = person.intent.flags, "Live roles"
    elseif note and not note.unverified and note.times and note.times.roles then
        mask, source = note.flags, "Shared roles · " .. addon.GuildPresentation.Age(note.times.roles)
    else
        source = current and "Join a guild to choose roles." or "Roles not shared"
    end
    return { title = "", roles = {mask=mask, saved=saved, source=source}, height=86 }
end

local function Make(parent, role, invoke)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(78, 84)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOP", 0, -2)
    icon:SetSize(62, 62)
    -- The LFG buttons and portrait badges use different texture layouts.
    if _G.GetTexCoordsForRole then
        icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-ROLES")
        icon:SetTexCoord(_G.GetTexCoordsForRole(role[3]))
    elseif _G.GetTexCoordsForRoleSmallCircle then
        icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
        icon:SetTexCoord(_G.GetTexCoordsForRoleSmallCircle(role[3]))
    else
        icon:SetTexture("Interface\\Icons\\" .. role[4])
        icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    end
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("BOTTOM", 0, 2)
    label:SetText(role[1])
    local box = b:CreateTexture(nil, "OVERLAY", nil, 1)
    box:SetSize(25,25)
    box:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", -6, -3)
    box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    local check = b:CreateTexture(nil, "OVERLAY", nil, 2)
    check:SetAllPoints(box)
    check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.icon, b.box, b.check, b.label = icon, box, check, label
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function()
        local model = parent.model
        if model.saved then invoke({epoch=model.epoch, action=function() Toggle(model.saved, role[2]) end}) end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(role[1])
        GameTooltip:AddLine(parent.model.source, .78, .87, .94, true)
        GameTooltip:Show()
    end)
    local function Clear(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    b:SetScript("OnLeave", Clear)
    b:SetScript("OnHide", Clear)
    return b
end

function Roles.Draw(row, model, width, invoke)
    local bar = row.roles or CreateFrame("Frame", nil, row)
    row.roles, bar.model = bar, model.roles
    bar.model.epoch = model.epoch
    bar.buttons = bar.buttons or {}
    bar:SetAllPoints()
    local step = math.min(105, width / 3)
    for i, role in ipairs(roles) do
        local b = bar.buttons[i] or Make(bar, role, invoke)
        bar.buttons[i] = b
        local active = flags.Has(bar.model.mask, role[2])
        b:SetPoint("CENTER", bar, "CENTER", (i-2)*step, 0)
        b:SetWidth(math.min(78,step))
        b.box:SetShown(not not bar.model.saved or active)
        b.check:SetShown(active)
        b.icon:SetAlpha(active and 1 or bar.model.saved and .85 or .45)
        b.label:SetText(role[1] .. (bar.model.mask == nil and " ?" or ""))
    end
    bar:Show()
end
