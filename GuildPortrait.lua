local _, addon = ...
local Portrait = {}
addon.GuildPortrait = Portrait

local function Plain(n)
    return (not issecretvalue or not issecretvalue(n)) and type(n) == "number" and math.abs(n) < math.huge
end

function Portrait.Prepare(pin)
    pin.badge = pin:CreateTexture(nil, "BORDER")
    pin.badge:SetAllPoints()
    if pin.CreateMaskTexture and pin.icon.AddMaskTexture then
        local mask = pin:CreateMaskTexture()
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(pin.icon)
        pin.icon:AddMaskTexture(mask)
        pin.badge:AddMaskTexture(mask)
    end
end

function Portrait.Set(pin, unit, guid, classID)
    local icon = pin.icon
    -- A remote portrait can be unavailable even after SetTexture accepts
    -- the path. Keep a separate class badge underneath while it loads.
    local class = classID and addon.GuildParties.Class(classID)
    local coords = class and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class.file]
    if coords then
        pin.badge:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        pin.badge:SetTexCoord(unpack(coords))
    else
        pin.badge:SetTexCoord(0, 1, 0, 1)
        pin.badge:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    end
    icon:SetTexture(nil)
    if unit and SetPortraitTexture then
        local ok, result = pcall(SetPortraitTexture, icon, unit)
        if ok and result ~= false then return end
    end
    if guid and _G.GetPlayerInfoByGUID then
        local ok, _, _, _, race, sex = pcall(_G.GetPlayerInfoByGUID, guid)
        if ok and not (issecretvalue and issecretvalue(race)) and type(race) == "string"
            and race ~= "" and Plain(sex) and (sex == 2 or sex == 3) then
            if race == "Scourge" then race = "Undead" end
            local path = "Interface\\Icons\\Achievement_Character_" .. race .. (sex == 3 and "_Female" or "_Male")
            if _G.GetFileIDFromPath then
                local file = _G.GetFileIDFromPath(path .. ".blp")
                if Plain(file) and file > 0 then icon:SetTexture(file) end
            else
                icon:SetTexture(path)
            end
        end
    end
end
