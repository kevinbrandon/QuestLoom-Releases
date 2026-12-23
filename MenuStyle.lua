local _, addon = ...

-- Blizzard reuses these popups across addons. Keep our drawing and the
-- level adjustment separate so a child frame never paints over ScrollBox.
local styles = {}

local function CreateStyle(popup)
    local watcher = CreateFrame("Frame", nil, popup)
    watcher:Hide()
    watcher:EnableMouse(false)
    watcher:SetSize(1, 1)
    watcher:SetPoint("CENTER")
    local fill = popup:CreateTexture(nil, "BACKGROUND", nil, -8)
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    fill:SetColorTexture(0, 0, 0, 1)
    watcher.fill = fill
    watcher:SetScript("OnShow", function(self)
        -- The client assigns popup levels just before Show. Rows draw 20
        -- levels above their popup, so allow space for the previous rows.
        local previous = self.previous
        if previous then
            local minimum = previous:GetFrameLevel() + 32
            if popup:GetFrameLevel() < minimum then popup:SetFrameLevel(minimum) end
        end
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
        style.fill:Show()
        style:Show()
    end)
    menu:AddMenuReleasedCallback(function(popup)
        local style = styles[popup]
        previous, style.previous = style.previous, nil
        style:Hide()
        style.fill:Hide()
    end)
end

function addon.CreateContextMenu(owner, build)
    return MenuUtil.CreateContextMenu(owner, function(button, menu)
        addon.StyleMenu(menu)
        build(button, menu)
    end)
end
