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
