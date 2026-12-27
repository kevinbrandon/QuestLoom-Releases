local _, addon = ...
local Icons = { sword = "Interface\\CURSOR\\Attack" }
addon.MonsterIcons = Icons

local bound, live, displays, pending = {}, {}, {}, {}
local swords, resolver

local function TargetID()
    local guid = UnitGUID and UnitGUID("target")
    if (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return end
    local key = addon.QuestieLocations.GiverKey(guid)
    return key and tonumber(key:match("^1:(%d+)$"))
end

-- SetPortraitTextureFromCreatureDisplayID needs a display ID, not an NPC or
-- model file ID. Use one invisible lookup frame and cache successful lookups.
local function ReadDisplay(id)
    if not resolver then
        resolver = CreateFrame("PlayerModel", nil, UIParent)
        resolver:Hide()
    end
    resolver:ClearModel()
    if resolver:SetCreature(id) == false then return end
    local display = resolver:GetDisplayInfo()
    resolver:ClearModel()
    return display
end

local function Paint(icon, id, target)
    live[icon] = nil
    if id == target and SetPortraitTexture then
        local ok, result = pcall(SetPortraitTexture, icon, "target")
        if ok and result ~= false then
            live[icon] = true
            return
        end
    end
    if displays[id] then
        local ok, result = pcall(_G.SetPortraitTextureFromCreatureDisplayID, icon, displays[id])
        if ok and result ~= false then return end
    end
    icon:SetTexture(Icons.sword)
end

local function Resolve(id, attempt)
    pending[id] = nil
    if swords or not _G.SetPortraitTextureFromCreatureDisplayID then return end
    local ok, display = pcall(ReadDisplay, id)
    if not ok then return end
    if (not issecretvalue or not issecretvalue(display)) and type(display) == "number" and display > 0 then
        displays[id] = display
        if attempt > 1 then
            local target = TargetID()
            for icon, current in pairs(bound) do
                if current == id then Paint(icon, id, target) end
            end
        end
    elseif attempt < 3 then
        -- A cold creature record can take a few frames. Retry once per
        -- species, never once per pin, and recheck bindings after reuse.
        pending[id] = true
        C_Timer.After(.5, function() Resolve(id, attempt + 1) end)
    end
end

function Icons.Bind(icon, id)
    bound[icon], live[icon] = id, nil
    if not id then return end
    if swords then
        icon:SetTexture(Icons.sword)
        return
    end
    if not displays[id] and not pending[id] then Resolve(id, 1) end
    Paint(icon, id, TargetID())
end

function Icons.TargetChanged()
    if swords or not next(bound) then return end
    local target = TargetID()
    for icon, id in pairs(bound) do
        if live[icon] or id == target then Paint(icon, id, target) end
    end
end

function Icons.SetStyle(style)
    swords = style == "sword"
    for icon, id in pairs(bound) do Icons.Bind(icon, id) end
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

-- The generic creature model can use a different skin or outfit. Prefer the
-- actual interaction partner or target, but only for this exact creature ID.
local portraitUnits = {"npc", "target"}
local function PortraitUnit(id)
    if not id or not UnitGUID then return end
    for _, token in ipairs(portraitUnits) do
        local guid = UnitGUID(token)
        if Readable(guid) and type(guid) == "string" then
            local key = addon.QuestieLocations.GiverKey(guid)
            if key == "1:" .. id then return token, guid end
        end
    end
end

-- Rows and single minimap targets reuse one model per owner. The version
-- invalidates pending retries when a waypoint is folded or a pin is recycled.
function Icons.BindModel(owner, id, force, prepare, changed)
    local unit, guid = PortraitUnit(id)
    if id == owner.portraitID
        and unit == owner.portraitUnit and guid == owner.portraitGUID and not force then return end
    owner.portraitID, owner.portraitUnit, owner.portraitGUID = id, unit, guid
    local version = (owner.portraitVersion or 0) + 1
    owner.portraitVersion = version
    if owner.portraitReady then
        owner.portraitReady = false
        changed(owner)
    end
    local model = owner.stopPortrait
    if model then
        model:Hide()
        model:SetScript("OnModelLoaded", nil)
        model:ClearModel()
        model:EnableMouse(false)
    end
    if not id then return end
    if not model then
        local ok, frame = pcall(CreateFrame, "PlayerModel", nil, owner)
        if not ok or not frame or not frame.SetCreature or not frame.SetPortraitZoom
            or not frame.ClearModel or not frame.GetModelFileID then
            if ok and frame then frame:Hide() end
            return
        end
        model = frame
        owner.stopPortrait = model
        prepare(model, owner)
        model:EnableMouse(false)
    end
    model:SetAlpha(0)
    model:Show()
    local function ModelLoaded(self)
        if owner.portraitVersion ~= version then return end
        local file = self:GetModelFileID()
        if not Readable(file) or not file or file == 0 then return end
        self:SetPortraitZoom(1)
        self:SetAlpha(1)
        if not owner.portraitReady then
            owner.portraitReady = true
            changed(owner)
        end
    end
    model:SetScript("OnModelLoaded", ModelLoaded)
    local function Load(attempt)
        if owner.portraitVersion ~= version or owner.portraitReady then return end
        local loaded
        if unit and model.SetUnit then
            local current = UnitGUID(unit)
            if Readable(current) and current == guid then
                local ok, result = pcall(model.SetUnit, model, unit)
                loaded = ok and result ~= false
            end
        end
        if not loaded then
            local ok, result = pcall(model.SetCreature, model, id)
            if not ok then model:Hide() return end
            loaded = result ~= false
        end
        -- Cached creatures may already be ready on return.
        if loaded and not owner.portraitReady then ModelLoaded(model) end
        if not owner.portraitReady and attempt < 3 then
            C_Timer.After(.5, function() Load(attempt + 1) end)
        end
    end
    Load(1)
end
