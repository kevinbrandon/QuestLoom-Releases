local _, addon = ...

-- Blizzard pools popup frames across addons. Keep a reusable, mouse-transparent
-- fill on each frame and hide it before the frame returns to the pool.
local fills = {}

local function CreateFill(popup)
    local fill = CreateFrame("Frame", nil, popup)
    fill:Hide()
    fill:EnableMouse(false)
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    local texture = fill:CreateTexture(nil, "BACKGROUND")
    texture:SetAllPoints()
    texture:SetColorTexture(0, 0, 0, 1)
    fill:SetScript("OnShow", function(self)
        -- The client assigns popup levels just before Show. Rows draw 20
        -- levels above their popup, so allow space for the previous rows.
        local previous = self.previous
        if previous then
            local minimum = previous:GetFrameLevel() + 32
            if popup:GetFrameLevel() < minimum then popup:SetFrameLevel(minimum) end
        end
    end)
    fills[popup] = fill
    return fill
end

function addon.StyleMenu(menu)
    if not (menu.AddMenuAcquiredCallback and menu.AddMenuReleasedCallback) then return end
    -- Root callbacks cover the whole chain. Submenus close deepest first.
    local previous
    menu:AddMenuAcquiredCallback(function(popup)
        local fill = fills[popup] or CreateFill(popup)
        fill.previous, previous = previous, popup
        fill:Show()
    end)
    menu:AddMenuReleasedCallback(function(popup)
        local fill = fills[popup]
        previous, fill.previous = fill.previous, nil
        fill:Hide()
    end)
end

function addon.CreateContextMenu(owner, build)
    return MenuUtil.CreateContextMenu(owner, function(button, menu)
        addon.StyleMenu(menu)
        build(button, menu)
    end)
end
