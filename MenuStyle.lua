local _, addon = ...

-- Blizzard reuses these popups across addons. Keep our drawing and the
-- level adjustment separate so a child frame never paints over ScrollBox.
local styles = {}

-- The menu can open back over an earlier column. Its buttons and scroll
-- children can be higher than the popup itself, especially on reused frames.
local function TopLevel(frame)
    local level = frame:GetFrameLevel()
    if frame.GetChildren then
        for _, child in ipairs({frame:GetChildren()}) do
            if not (child.IsForbidden and child:IsForbidden()) and child:IsShown() and not styles[child] then
                level = math.max(level, TopLevel(child))
            end
        end
    end
    return level
end

local function StackPopup(watcher)
    local previous = watcher.previous
    if not previous then return end
    local minimum = math.max(previous:GetFrameLevel() + 32, TopLevel(previous) + 1)
    local popup = watcher:GetParent()
    if popup:GetFrameLevel() < minimum then popup:SetFrameLevel(minimum) end
end

local function AfterLayout(self)
    self:SetScript("OnUpdate", nil)
    StackPopup(self)
end

local function CreateStyle(popup)
    local watcher = CreateFrame("Frame", nil, popup)
    watcher:Hide()
    watcher:EnableMouse(false)
    watcher:SetSize(1, 1)
    watcher:SetPoint("CENTER")
    watcher:SetScript("OnShow", function(self)
        -- Check again after Blizzard finishes positioning the pooled popup.
        StackPopup(self)
        if self.previous then self:SetScript("OnUpdate", AfterLayout) end
    end)
    styles[popup] = watcher
    return watcher
end

function addon.StyleMenu(menu)
    if not (menu.AddMenuAcquiredCallback and menu.AddMenuReleasedCallback) then return end
    -- Root callbacks cover the whole chain. Submenus close deepest first.
    local previous
    menu:AddMenuAcquiredCallback(function(popup)
        local style = styles[popup] or CreateStyle(popup)
        style.previous, previous = previous, popup
        -- The menu compositor owns and releases textures on every close.
        -- Reuse only the watcher, never a texture from a previous opening.
        if popup.AttachTexture then
            local fill = popup:AttachTexture()
            fill:SetDrawLayer("BACKGROUND", -8)
            fill:SetPoint("TOPLEFT", 2, -2)
            fill:SetPoint("BOTTOMRIGHT", -2, 2)
            fill:SetColorTexture(0, 0, 0, 1)
            fill:Show()
        end
        style:Show()
    end)
    menu:AddMenuReleasedCallback(function(popup)
        local style = styles[popup]
        previous, style.previous = style.previous, nil
        style:SetScript("OnUpdate", nil)
        style:Hide()
    end)
end

function addon.CreateContextMenu(owner, build)
    return MenuUtil.CreateContextMenu(owner, function(button, menu)
        addon.StyleMenu(menu)
        build(button, menu)
    end)
end
