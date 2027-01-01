local _, addon = ...
local Mover = {}
addon.WindowMover = Mover
local BankWindow = addon.BankWindow

local options, events, drag
local windows, failures = {}, {}
local addonWindows = {}
local Layout = { scale = 1 }
addon.WindowLayout = Layout
local fonts, labels = {}, {}
local rediscoverBags
local queued, applying = false, false
local Queue, Register, DiscoverBags
local TITLE_HEIGHT = 19

-- Bags and several popup families are not managed by ShowUIPanel.
local extras = {
    "BankFrame", "LootFrame", "StackSplitFrame", "BuffFrame", "DebuffFrame",
    "GossipFrame", "QuestFrame", "TaxiFrame", "MerchantFrame", "MailFrame", "OpenMailFrame",
    "TradeFrame", "TradeSkillFrame", "ClassTrainerFrame", "AuctionFrame", "GuildBankFrame",
    "QuestLogFrame", "WorldMapFrame", "CharacterFrame", "SpellBookFrame", "TalentFrame",
    "FriendsFrame", "InspectFrame", "DressUpFrame", "SettingsPanel", "InterfaceOptionsFrame",
}

local function Number(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number"
        and value > -math.huge and value < math.huge
end

local function Locked()
    return InCombatLockdown and InCombatLockdown()
end

local function CanTouch(frame)
    return not Locked() and not (frame.IsForbidden and frame:IsForbidden())
end

local function WindowReady(state)
    if state.aura then return not addon.AurasRestricted() end
    return not state.inventory or (not BankWindow.IsOpening()
        and (state.name ~= "BankFrame" or BankWindow.GetFrame() == state.frame))
end

local function IsWindowed(state)
    local frame = state.frame
    if state.aura and frame.IsEditing and frame:IsEditing() then return false end
    if frame == _G.WorldMapFrame and frame.IsMaximized and frame:IsMaximized() then return false end
    local panel = _G.UIPanelWindows and _G.UIPanelWindows[state.name]
    return not panel or panel.area ~= "full"
end

local function Key(state)
    local frame = state.frame
    if state.bag then
        local getID = frame.GetBagID or frame.GetID
        local id = getID and getID(frame)
        return Number(id) and ("bag:" .. id) or nil
    elseif state.popup then
        local which = frame.which
        return (not issecretvalue or not issecretvalue(which)) and type(which) == "string"
            and ("popup:" .. which) or nil
    end
    return state.name
end

local function Points(frame)
    local points = {}
    for i = 1, frame:GetNumPoints() do
        local point, relative, anchor, x, y = frame:GetPoint(i)
        points[i] = { point, relative, anchor, x, y }
    end
    return points
end

local function Apply(frame, points)
    frame:ClearAllPoints()
    for _, p in ipairs(points) do frame:SetPoint(unpack(p, 1, 5)) end
end

-- If a native frame rejects anchoring, put its previous points back. Run
-- outside the native layout callback and never modify a frame in combat.
local function ReplacePoints(frame, points, previous)
    applying = true
    local ok = pcall(Apply, frame, points)
    if not ok then pcall(Apply, frame, previous) end
    applying = false
    return ok
end

local function AtPoint(frame, expected)
    if frame:GetNumPoints() ~= 1 then return false end
    local point, relative, anchor, x, y = frame:GetPoint(1)
    return point == expected[1] and relative == expected[2] and anchor == expected[3] and Number(x) and Number(y)
        and math.abs(expected[4] - x) < .01 and math.abs(expected[5] - y) < .01
end

local function IsOurs(state)
    return state.placed and AtPoint(state.frame, state.placed)
end

local function Restore(state)
    if not state.placed or not CanTouch(state.frame) then return end
    if not IsOurs(state) or ReplacePoints(state.frame, state.original, { state.placed }) then
        state.placed, state.original, state.key = nil, nil, nil
    end
end

local function Ratio(frame)
    local screenScale, frameScale = UIParent:GetEffectiveScale(), frame:GetEffectiveScale()
    if Number(screenScale) and screenScale > 0 and Number(frameScale) and frameScale > 0 then
        return frameScale / screenScale, screenScale
    end
end

local function Bounds(frame)
    local ratio, rootScale = Ratio(frame)
    local left, top = frame:GetLeft(), frame:GetTop()
    if (not Number(left) or not Number(top)) and frame.GetRect then
        local x, bottom, _, height = frame:GetRect()
        if Number(x) and Number(bottom) and Number(height) then left, top = x, bottom + height end
    end
    local rootLeft, rootTop = UIParent:GetLeft(), UIParent:GetTop()
    if not Number(rootLeft) then rootLeft = 0 end
    if not Number(rootTop) then rootTop = UIParent:GetHeight() end
    if not ratio or not Number(left) or not Number(top) or not Number(rootTop) then return end
    return left * ratio - rootLeft, top * ratio - rootTop, rootScale, ratio
end

function Layout.CreateSlider(frame, offset)
    local slider = CreateFrame("Slider", nil, frame)
    slider:SetPoint("TOPLEFT", 14, -offset)
    slider:SetPoint("TOPRIGHT", -14, -offset)
    slider:SetHeight(16)
    slider:SetOrientation("HORIZONTAL")
    slider:EnableMouse(true)
    slider:SetMinMaxValues(0, 100)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider:SetStepsPerPage(10)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", slider, "LEFT", 4, 0)
    track:SetPoint("RIGHT", slider, "RIGHT", -4, 0)
    track:SetHeight(4)
    track:SetColorTexture(0.29, 0.43, 0.40, 1)
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local thumb = slider:GetThumbTexture()
    if thumb then thumb:SetSize(20, 22) end
    return slider
end

-- Preserve each template's original size when pooled rows change roles.
local function ApplyFont(label, font)
    label:SetFont(font.path, font.size * Layout.scale, font.flags)
end

function Layout.Font(label, template, path, percent)
    local font = fonts[template]
    if not font then
        local source = _G[template] or label
        if not source.GetFont or not label.SetFont then return end
        local original, size, flags = source:GetFont()
        if not original or not Number(size) then return end
        font = { path = original, size = size, flags = flags }
        fonts[template] = font
    end
    if path or (percent and percent ~= 100) then
        local size = font.size * (percent or 100) / 100
        local custom = { path = path or font.path, size = size, flags = font.flags }
        if not label:SetFont(custom.path, size * Layout.scale, custom.flags) and path then
            custom.path = font.path
            ApplyFont(label, custom)
        end
        font = custom
    elseif Layout.scale ~= 1 or labels[label] then
        ApplyFont(label, font)
    end
    labels[label] = font
end

function Layout.Refresh()
    local drawn = {}
    for frame, header in pairs(addonWindows) do
        local redraw = header.redraw
        if redraw and not drawn[redraw] and frame:IsShown() then
            drawn[redraw] = true
            redraw()
        end
    end
end

function Layout.SetTextSize(percent)
    if Layout.scale == percent / 100 then return end
    Layout.scale = percent / 100
    for label, font in pairs(labels) do ApplyFont(label, font) end
    Layout.Refresh()
end

-- Keep automatic sizing until the player actually resizes this window.
function Layout.Fit(frame, width, height, adjust)
    local header = addonWindows[frame]
    if header.resizing then return frame:GetWidth(), frame:GetHeight() end
    local maxW, maxH = math.max(1, UIParent:GetWidth() - 20), math.max(1, UIParent:GetHeight() - 20)
    local minW, minH = math.min(header.minW, maxW), math.max(1, math.min(header.minH, height, maxH))
    frame:SetResizeBounds(minW, minH, maxW, maxH)
    width = math.min(maxW, math.max(minW, header.customWidth or width))
    height = math.min(maxH, math.max(minH, header.customHeight or height))
    -- Temporary views can grow around content without changing the saved window.
    if adjust then width, height = adjust(width, height, maxW, maxH) end
    if frame:GetWidth() ~= width or frame:GetHeight() ~= height then frame:SetSize(width, height) end
    return width, height
end

-- QuestLoom owns these frames. A dedicated title strip leaves controls and
-- scrollable content alone, independently of the opt-in Blizzard window mover.
function addon.DragWindow(frame, key, height, rightInset, reset)
    key = "QuestLoom:" .. key
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
    local header = CreateFrame("Frame", nil, frame)
    addonWindows[frame] = header
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -rightInset, 0)
    header:SetHeight(height)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header.moving, header.detached, header.resizing = false, false, false

    local function PlaceAt(x, y)
        local ratio = Ratio(frame)
        if not ratio then return end
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x / ratio, y / ratio)
        header.detached = true
    end
    header.customWidth, header.customHeight = false, false
    local saved = options and options.windowPositions[key]
    if type(saved) == "table" then
        if Number(saved.x) and Number(saved.y) then PlaceAt(saved.x, saved.y) end
        if Number(saved.width) and Number(saved.height) then header.customWidth, header.customHeight = saved.width, saved.height end
    end
    local function Stop()
        if not header.moving then return end
        local resized = header.resizing
        header.moving, header.resizing = false, false
        frame:StopMovingOrSizing()
        frame:SetUserPlaced(false)
        if resized then
            -- An expanded view can remember its dimensions separately from the normal window.
            local target = header.resizeTarget
            if target then target.width, target.height = frame:GetWidth(), frame:GetHeight()
            else header.customWidth, header.customHeight = frame:GetWidth(), frame:GetHeight() end
        end
        if options then
            local x, y = Bounds(frame)
            if x then
                PlaceAt(x, y)
                options.windowPositions[key] = { x = x, y = y, width = header.customWidth or nil, height = header.customHeight or nil }
            end
        end
        if resized then header.redraw() end
    end
    header:SetScript("OnDragStart", function()
        if header.moving then return end
        header.moving, header.detached = true, true
        frame:StartMoving()
    end)
    header.stop = Stop
    header:SetScript("OnDragStop", Stop)
    header:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then Stop() end end)
    header:SetScript("OnHide", Stop)
    header.reset = function()
        Stop()
        header.customWidth, header.customHeight = false, false
        header.detached = false
        frame:ClearAllPoints()
        if reset then reset(frame) else frame:SetPoint("CENTER") end
        if header.redraw and frame:IsShown() then header.redraw() end
    end
    return header
end

function Layout.ResizeGrip(parent, flip)
    local grip = CreateFrame("Button", nil, parent)
    grip:SetSize(16, 16)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    if flip then
        grip:GetNormalTexture():SetTexCoord(1, 0, 0, 1)
        grip:GetHighlightTexture():SetTexCoord(1, 0, 0, 1)
        grip:GetPushedTexture():SetTexCoord(1, 0, 0, 1)
    end
    grip:RegisterForDrag("LeftButton")
    return grip
end

function Layout.Resizable(frame, minWidth, minHeight, redraw)
    local header = addonWindows[frame]
    header.minW, header.minH, header.redraw = minWidth, minHeight, redraw
    frame:SetResizable(true)
    local grip = Layout.ResizeGrip(frame)
    header.grip = grip
    grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    grip:SetScript("OnDragStart", function()
        if header.moving then return end
        header.moving, header.detached, header.resizing = true, true, true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnDragStop", header.stop)
    grip:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then header.stop() end end)
    grip:SetScript("OnHide", header.stop)
end

local function PositionTitleGrip(state)
    local frame, title = state.frame, state.titleGrip
    if state.name == "BuffFrame" then
        -- The full aura grid includes empty space. Follow just the arrow,
        -- even when Blizzard flips the direction that buffs grow.
        local arrow = frame.CollapseAndExpandButton
        if not arrow or not CanTouch(arrow) then return false end
        if state.gripTarget ~= arrow then
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", arrow, "TOPLEFT", 0, 0)
            title:SetPoint("BOTTOMRIGHT", arrow, "BOTTOMRIGHT", 0, 0)
            state.gripTarget = arrow
        end
        return true
    end
    local ratio = Ratio(frame)
    local width = frame:GetWidth()
    -- Keep the portrait and close/maximize controls out of the hit area.
    local inset = frame == _G.WorldMapFrame and 72 or 40
    if not ratio or not Number(width) or width <= 2 * inset + 4 then return false end
    if state.titleScale ~= ratio then
        title:SetScale(ratio)
        state.titleScale = ratio
    end
    if state.titleAnchored then return true end
    if not state.titleAnchorRejected then
        local ok = pcall(function()
            title:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -2)
            title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -2)
        end)
        if ok and title:GetNumPoints() == 2 then
            state.titleAnchored = true
            return true
        end
        title:ClearAllPoints()
        state.titleAnchorRejected = true
    end
    local ok, left, top = pcall(Bounds, frame)
    if not ok or not left then return false end
    local x, y = left / ratio, top / ratio - 2
    if state.titleX ~= x or state.titleY ~= y or state.titleWidth ~= width then
        title:ClearAllPoints()
        title:SetPoint("TOPLEFT", UIParent, "TOPLEFT", x + inset, y)
        title:SetPoint("TOPRIGHT", UIParent, "TOPLEFT", x + width - inset, y)
        state.titleX, state.titleY, state.titleWidth = x, y, width
    end
    return true
end

local function WatchLayout(state)
    if not state.inventory and not state.watchLayout and hooksecurefunc then
        state.watchLayout = pcall(hooksecurefunc, state.frame, "SetPoint", function(frame)
            if not applying and options.movableWindows and frame:IsVisible()
                and (state.placed or IsControlKeyDown()) then Queue() end
        end)
    end
end

-- Store offsets in UIParent units measured from the upper-left. Convert to
-- the frame's own scale for SetPoint, including Blizzard's scaled bag frames.
local function Place(state, key, x, y)
    local frame = state.frame
    if not WindowReady(state) or not CanTouch(frame) then return end
    local ratio = Ratio(frame)
    local w, h = frame:GetWidth(), frame:GetHeight()
    if not ratio or not Number(w) or not Number(h) or w <= 0 or h <= 0 then return end
    x = math.max(0, math.min(x, UIParent:GetWidth() - w * ratio))
    y = math.min(0, math.max(y, h * ratio - UIParent:GetHeight()))
    local placed = state.placed
    local ours = IsOurs(state)
    local dx, dy = x / ratio, y / ratio
    if not (ours and math.abs(placed[4] - dx) < .01 and math.abs(placed[5] - dy) < .01) then
        local previous = ours and { placed } or Points(frame)
        if #previous == 0 then return end
        local point = { "TOPLEFT", UIParent, "TOPLEFT", dx, dy }
        if not ReplacePoints(frame, { point }, previous) then return nil, nil, true end
        -- Some native frames ignore addon positioning without raising a Lua
        -- error. Only persist a move if the game actually installed our point.
        if not AtPoint(frame, point) then
            ReplacePoints(frame, previous, { point })
            return nil, nil, true
        end
        state.placed, state.original, state.key = point, ours and state.original or previous, key
        WatchLayout(state)
    end
    return x, y
end

local function StopDrag(control)
    if not drag or (control and control ~= drag.control) then return end
    local last = drag
    drag = nil
    last.control:SetScript("OnUpdate", nil)
    if last.saved then options.windowPositions[last.key] = last.saved end
end

local function StartDrag(state, control)
    local frame = state.frame
    if drag or not options.movableWindows or not IsControlKeyDown() or not WindowReady(state)
        or not CanTouch(frame) or not IsWindowed(state) then return end
    local key = Key(state)
    local ok, left, top, rootScale = pcall(Bounds, frame)
    local x, y = GetCursorPosition()
    if not key or not ok or not left or not Number(x) or not Number(y) then
        print("QuestLoom · Could not read the position of " .. state.name .. ".")
        return
    end
    drag = { state = state, control = control, key = key,
        cursorX = x, cursorY = y, scale = rootScale, x = left, y = top }
    control:SetScript("OnUpdate", function()
        if not WindowReady(state) or not CanTouch(frame) or not frame:IsVisible() or not IsWindowed(state) or drag.key ~= Key(state)
            or not IsControlKeyDown() then
            StopDrag(control)
            Queue()
            return
        end
        local px, py = GetCursorPosition()
        if not Number(px) or not Number(py) or (px == drag.cursorX and py == drag.cursorY and not drag.saved) then return end
        local newX, newY, blocked = Place(state, drag.key, drag.x + (px - drag.cursorX) / drag.scale,
            drag.y + (py - drag.cursorY) / drag.scale)
        if newX then
            drag.saved = drag.saved or {}
            drag.saved.x, drag.saved.y = newX, newY
            if state.titleGrip then PositionTitleGrip(state) end
        elseif blocked then
            print("QuestLoom · WoW would not let " .. state.name .. " move.")
            StopDrag(control)
        end
    end)
end

local function CreateGrip(state, icon)
    local grip = CreateFrame("Button", nil, icon or UIParent)
    grip:SetShown(false)
    grip:SetFrameStrata("TOOLTIP")
    grip:SetFrameLevel(51)
    if icon then
        grip:SetAllPoints(icon)
    elseif state.name == "BuffFrame" then
        -- Make the Ctrl handle visible even when the arrow is hidden.
        grip:SetNormalTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
    else
        grip:SetHeight(TITLE_HEIGHT)
    end
    grip:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    grip:SetScript("OnDragStart", function(self) StartDrag(state, self) end)
    grip:SetScript("OnDragStop", StopDrag)
    grip:SetScript("OnMouseUp", function(self, button) if button == "LeftButton" then StopDrag(self) end end)
    grip:SetScript("OnHide", StopDrag)
    return grip
end

local function ShowTitleGrip(state, show)
    if state.debuffGrips then
        -- Debuffs have no collapse arrow. Child grips follow the native
        -- buttons as they appear and expire without covering empty slots.
        if show then
            for _, icon in ipairs(state.frame.auraFrames or {}) do
                if CanTouch(icon) and not icon.isAuraAnchor and not state.debuffGrips[icon] then
                    state.debuffGrips[icon] = CreateGrip(state, icon)
                end
            end
        end
        for _, grip in pairs(state.debuffGrips) do
            if not show then StopDrag(grip) end
            grip:SetShown(not not show)
        end
        return
    end
    -- The native bag title opens its menu on mouse-down. Keep this
    -- separate hit area hidden whenever Ctrl is not held.
    if show and not state.titleGrip then state.titleGrip = CreateGrip(state) end
    local grip = state.titleGrip
    if not grip then return end
    show = show and PositionTitleGrip(state)
    if show then WatchLayout(state) else StopDrag(grip) end
    grip:SetShown(not not show)
end

local function Refresh(label, fn, ...)
    local ok, why = pcall(fn, ...)
    if ok then failures[label] = nil else failures[label] = tostring(why) end
end

local function RestorePlacement(state, enabled, visible, windowed, key)
    local moving = drag and drag.state == state
    if not enabled or (visible and (not windowed or state.key ~= key))
        or (state.key and not options.windowPositions[state.key] and not moving) then Restore(state) end
    local position = enabled and key and options.windowPositions[key]
    if type(position) == "table" and Number(position.x) and Number(position.y) and not moving then
        Place(state, key, position.x, position.y)
    end
end

local function RefreshWindow(state, enabled, ctrl)
    if not WindowReady(state) then
        ShowTitleGrip(state, false)
        return
    end
    local frame = state.frame
    local visible = CanTouch(frame) and frame:IsVisible()
    local windowed = visible and IsWindowed(state)
    local key = windowed and Key(state)
    Refresh(state.name .. " position", RestorePlacement, state, enabled, visible, windowed, key)
    ShowTitleGrip(state, ctrl and key)
end

local function RefreshTitleGrip(state, ctrl)
    local frame = state.frame
    ShowTitleGrip(state, ctrl and WindowReady(state) and CanTouch(frame)
        and frame:IsVisible() and IsWindowed(state) and Key(state) ~= nil)
end

local function Flush()
    queued = false
    local locked = Locked()
    local enabled = options.movableWindows == true
    local ctrl = enabled and not locked and IsControlKeyDown()
    if enabled and not locked and not BankWindow.IsOpening() then
        Register("BankFrame")
        if rediscoverBags then
            rediscoverBags = nil
            DiscoverBags()
        end
    end
    for _, state in pairs(windows) do
        if locked then ShowTitleGrip(state, false)
        else Refresh(state.name, RefreshWindow, state, enabled, ctrl) end
    end
end

Queue = function()
    if queued then return end
    queued = true
    C_Timer.After(0, Flush)
end

local function RegisterFrame(frame, name, isBag)
    if type(name) ~= "string" then return end
    if addonWindows[frame] or name == "QuestLoomTracker" then return end
    if name == "BankFrame" and BankWindow.GetFrame() ~= frame then return end
    if (type(frame) ~= "table" and type(frame) ~= "userdata") or windows[frame]
        or not frame.HookScript or not CanTouch(frame) or not frame.IsObjectType
        or not frame:IsObjectType("Frame") or frame:IsObjectType("GameTooltip") then return end
    local bag = isBag or name:match("^ContainerFrame%d+$")
    local state = { frame = frame, name = name, bag = bag and name ~= "ContainerFrameCombinedBags",
        aura = name == "BuffFrame" or name == "DebuffFrame",
        debuffGrips = name == "DebuffFrame" and {} or nil,
        inventory = bag or name == "ContainerFrameCombinedBags" or name == "BankFrame",
        popup = name:match("^StaticPopup%d+$") }
    windows[frame] = state
    -- Stock inventory frames refresh from their own events. Don't attach
    -- script or per-frame method hooks to their protected interaction path.
    if state.inventory then return end
    if state.aura and frame.SetIsEditing and hooksecurefunc then
        pcall(hooksecurefunc, frame, "SetIsEditing", Queue)
    end
    local function Hook(script, callback)
        if not frame.HasScript or frame:HasScript(script) then pcall(frame.HookScript, frame, script, callback) end
    end
    Hook("OnShow", function() if options.movableWindows then Queue() end end)
    Hook("OnHide", function()
        ShowTitleGrip(state, false)
        if options.movableWindows then Queue() end
    end)
    Hook("OnSizeChanged", function() if options.movableWindows then Queue() end end)
end

Register = function(name)
    if type(name) == "string" then Refresh(name .. " discovery", RegisterFrame, _G[name], name) end
end

local function DiscoverBag(frame)
    if windows[frame] or not CanTouch(frame) then return end
    local name = frame:GetName() or "Bag container"
    Refresh(name .. " discovery", RegisterFrame, frame, name, true)
end

DiscoverBags = function()
    BankWindow.ForEachBag(DiscoverBag)
end

local function RegisterDialog(child)
    if not windows[child] and CanTouch(child) then
        local border = child.BorderFrame
        if type(border) ~= "table" and type(border) ~= "userdata" then border = child end
        if border.CloseButton and (border.TitleText or border.TitleContainer) then Register(child:GetName()) end
    end
end

local function Discover()
    Refresh("Bag discovery", DiscoverBags)
    for _, name in ipairs(extras) do Register(name) end
    for i = 1, _G.STATICPOPUP_NUMDIALOGS or 4 do Register("StaticPopup" .. i) end
    for name in pairs(_G.UIPanelWindows or {}) do Register(name) end
    for _, name in ipairs(_G.UISpecialFrames or {}) do Register(name) end
    for _, name in ipairs(_G.UIChildWindows or {}) do Register(name) end
    -- Isolate third-party frames so one incompatible dialog cannot stop
    -- grips for every other window.
    if UIParent.GetChildren then
        for _, child in ipairs({ UIParent:GetChildren() }) do
            Refresh("Addon dialog discovery", RegisterDialog, child)
        end
    end
end

-- Only restore a frame we hid ourselves. Other UI addons may already have
-- hidden the cluster when this option is enabled.
local hiddenMap, watchedMap
local nearby, docked, rejectedHost

-- Leave the Edit Mode system in place. Borrow just the rendering surface
-- while the header map is visible, and restore its original layout.
local function CanEmbed(mini, cluster)
    if not mini or mini == cluster or not CanTouch(mini) or not mini:IsShown()
        or (mini.IsProtected and mini:IsProtected()) or mini:GetWidth() <= 0 then return false end
    if docked then return mini:GetParent() == docked.host end
    local parent = mini:GetParent()
    while parent and parent ~= cluster do parent = parent:GetParent() end
    return parent == cluster and (cluster == hiddenMap or mini:IsVisible())
end

local function DockChanged(host)
    -- Combat can defer docking until after the last header refresh.
    if host.UpdateControls then host:UpdateControls(docked ~= nil) end
    if addon.SettingsPanel and addon.SettingsPanel.RefreshLaunchers then addon.SettingsPanel.RefreshLaunchers() end
    if addon.Tracker and addon.Tracker.LayoutHeader and addon.Tracker.routeMap then addon.Tracker.LayoutHeader() end
end

function Mover.MinimapEmbedded()
    return docked ~= nil
end

-- Most clients expose only a mask setter. Avoid replacing a custom shape
-- we cannot recover, and use WoW's stock round mask for the stock minimap.
local function OriginalMask(mini)
    if mini.GetMaskTexture then
        local ok, mask = pcall(mini.GetMaskTexture, mini)
        if ok and (not issecretvalue or not issecretvalue(mask))
            and (type(mask) == "string" or Number(mask)) then return mask end
    end
    if _G.GetMinimapShape then
        local ok, shape = pcall(_G.GetMinimapShape)
        if not ok or (issecretvalue and issecretvalue(shape)) or shape ~= "ROUND" then return end
    end
    return "Textures\\MinimapMask"
end

local function InsetView(mini, state)
    local square = not state.host.overlay and options.squareMinimapInset == true
    if mini.SetMaskTexture and square ~= state.square then
        state.square = square
        if square then
            local mask = OriginalMask(mini)
            if mask and pcall(mini.SetMaskTexture, mini, "Interface\\Buttons\\WHITE8X8") then state.mask = mask end
        elseif state.mask and pcall(mini.SetMaskTexture, mini, state.mask) then
            state.mask = nil
        end
    end
    -- Changing zoom also changes the radius used to decide if terrain
    -- aligns. Keep one zoom until undocking to avoid bouncing between modes.
    if state.host.overlay or state.zoom ~= nil or not (mini.GetZoom and mini.SetZoom and mini.GetZoomLevels) then return end
    local ok, zoom = pcall(mini.GetZoom, mini)
    local valid, levels = pcall(mini.GetZoomLevels, mini)
    if ok and valid and Number(zoom) and Number(levels) and zoom >= 0 and zoom < levels then
        state.zoom, state.levels = zoom, levels
        if zoom ~= 0 then pcall(mini.SetZoom, mini, 0) end
    end
end

function Mover.ZoomInset(host, delta)
    local mini = _G.Minimap
    if not docked or docked.host ~= host or host.overlay or not docked.levels or delta == 0
        or not mini or not CanTouch(mini) or addon.AurasRestricted() or mini:GetParent() ~= host then return end
    local ok, zoom = pcall(mini.GetZoom, mini)
    if not ok or not Number(zoom) then return end
    local nextZoom = math.max(0, math.min(docked.levels - 1, zoom + (delta > 0 and 1 or -1)))
    if nextZoom == zoom or pcall(mini.SetZoom, mini, nextZoom) then return nextZoom end
end

local function RestoreMinimap(mini, moved)
    local original = docked
    docked = nil
    if original.mask then pcall(mini.SetMaskTexture, mini, original.mask) end
    if original.zoom ~= nil then pcall(mini.SetZoom, mini, original.zoom) end
    if not moved then
        mini:ClearAllPoints()
        if mini:GetParent() ~= original.parent then mini:SetParent(original.parent) end
        mini:SetScale(original.scale)
        if original.strata then mini:SetFrameStrata(original.strata) end
        if original.level then mini:SetFrameLevel(original.level) end
        Apply(mini, original.points)
    end
    if original.mouse ~= nil then mini:EnableMouse(original.mouse) end
    if original.wheel ~= nil then mini:EnableMouseWheel(original.wheel) end
    for _, frame in ipairs(original.hidden) do frame:SetShown(true) end
    DockChanged(original.host)
end

local function DockMinimap(mini, host)
    if not docked then
        docked = {parent=mini:GetParent(), scale=mini:GetScale(), points=Points(mini), host=host,
            width=mini:GetWidth(), hidden={}, level=mini.GetFrameLevel and mini:GetFrameLevel(),
            strata=mini.GetFrameStrata and mini:GetFrameStrata(), mouse=mini.IsMouseEnabled and mini:IsMouseEnabled(),
            wheel=mini.IsMouseWheelEnabled and mini:IsMouseWheelEnabled()}
        mini:ClearAllPoints()
        mini:SetParent(host)
        mini:SetPoint("CENTER",host,"CENTER",0,0)
        if docked.mouse then mini:EnableMouse(false) end
        if docked.wheel then mini:EnableMouseWheel(false) end
        -- Some clients attach the rim to the map itself, others to the cluster.
        local function HideChild(frame)
            if frame and CanTouch(frame) and frame:GetParent()==mini and frame:IsShown()
                and not (frame.IsProtected and frame:IsProtected()) then
                docked.hidden[#docked.hidden+1] = frame
                frame:SetShown(false)
            end
        end
        HideChild(_G.MinimapBackdrop)
        HideChild(_G.MinimapBorder)
        HideChild(mini.ZoomHitArea)
        HideChild(mini.ZoomIn)
        HideChild(mini.ZoomOut)
        if docked.strata then mini:SetFrameStrata(host:GetFrameStrata()) end
        InsetView(mini, docked)
        DockChanged(host)
    else
        InsetView(mini, docked)
    end
    if docked.size ~= host:GetWidth() then
        docked.size = host:GetWidth()
        mini:SetScale(docked.size/docked.width)
    end
    if docked.level and mini:GetFrameLevel() ~= host:GetFrameLevel()+1 then
        mini:SetFrameLevel(host:GetFrameLevel()+1)
    end
end

local function UpdateMinimap()
    local mini = _G.Minimap
    local map = hiddenMap or _G.MinimapCluster or mini
    if not options or not map or not CanTouch(map) or addon.AurasRestricted() then return end
    if docked then
        if not mini or not CanTouch(mini) or (mini.IsProtected and mini:IsProtected()) then return end
        if mini:GetParent() ~= docked.host then RestoreMinimap(mini, true) end
    end
    local host = nearby and nearby ~= rejectedHost and nearby:IsVisible()
        and CanEmbed(mini, map) and nearby or nil
    if docked and docked.host ~= host then RestoreMinimap(mini) end
    if options.hideMinimap or host then
        if watchedMap ~= map then
            watchedMap = map
            map:HookScript("OnShow", function()
                if options.hideMinimap or docked then C_Timer.After(0, UpdateMinimap) end
            end)
        end
        if map:IsShown() then
            map:SetShown(false)
            hiddenMap = map
        end
        if host and hiddenMap == map and not map:IsShown() then
            if not pcall(DockMinimap, mini, host) or mini:GetParent() ~= host then
                -- Don't repeatedly hide and reshow the cluster on each redraw.
                rejectedHost = host
                if docked then RestoreMinimap(mini) end
                if not options.hideMinimap then
                    hiddenMap = nil
                    map:SetShown(true)
                end
            end
        end
    elseif hiddenMap then
        hiddenMap = nil
        map:SetShown(true)
    end
end

local function Listen()
    if events then return end
    events = CreateFrame("Frame")
    BankWindow.Listen(Queue)
    BankWindow.ListenBagLayout(function()
        if not options.movableWindows or applying or Locked() then return end
        rediscoverBags = true
        Queue()
    end)
    for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "USE_COMBINED_BAGS_CHANGED",
        "BANK_TABS_CHANGED", "ADDON_RESTRICTION_STATE_CHANGED",
        "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED", "MODIFIER_STATE_CHANGED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", function(_, event, key)
        if event == "ADDON_RESTRICTION_STATE_CHANGED" then
            C_Timer.After(0, UpdateMinimap)
            Queue()
            return
        end
        if event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_REGEN_ENABLED" then UpdateMinimap() end
        if event == "PLAYER_REGEN_DISABLED" then
            StopDrag()
            Flush()
        elseif event == "PLAYER_REGEN_ENABLED" then
            if options.movableWindows then Refresh("Window discovery", Discover) end
            Queue() -- Also finish any reset or disable requested in combat.
        elseif event == "MODIFIER_STATE_CHANGED" then
            if not options.movableWindows or (key ~= "LCTRL" and key ~= "RCTRL") then return end
            local ctrl = not Locked() and IsControlKeyDown()
            if not ctrl then StopDrag() end
            -- Arm the hit area on the key event, before the next mouse press
            -- can reach the native title. No extra layout work is needed here.
            for _, state in pairs(windows) do Refresh(state.name .. " title grip", RefreshTitleGrip, state, ctrl) end
        elseif options.movableWindows and not Locked() then
            if event == "ADDON_LOADED" or event == "PLAYER_ENTERING_WORLD" then Refresh("Window discovery", Discover)
            elseif event == "USE_COMBINED_BAGS_CHANGED" then Refresh("Bag discovery", DiscoverBags)
            end
            Queue()
        end
    end)
end

local function BeginWatching()
    Listen()
    if not Locked() then Refresh("Window discovery", Discover) end
end

function Mover.HeaderMinimap(host, outdoors)
    if not options or not _G.Minimap then return end
    local enabled = options[outdoors and "embedOutdoorMinimap" or "embedDungeonMinimap"] ~= false
    if not enabled then host = nil end
    if not host and not nearby and not docked then return false, enabled end
    if host ~= nearby then rejectedHost = nil end
    nearby = host
    if host and not events then Listen() end
    UpdateMinimap()
    return docked and docked.host == host, enabled
end

function Mover.SetMinimapHidden(hidden)
    options.hideMinimap = hidden
    if hidden then Listen() end
    UpdateMinimap()
end

function Mover.SetEnabled(active)
    options.movableWindows = not not active
    if active then BeginWatching() else StopDrag() end
    Queue()
end

function Mover.Enable()
    Mover.SetEnabled(true)
    if Locked() then
        print("QuestLoom · Ctrl-drag will be available after combat.")
    else
        print("QuestLoom · Ctrl-drag a window title, the buff arrow or a debuff icon.")
    end
end

function Mover.Report()
    local mode = options.movableWindows and "Ctrl-drag enabled" or "disabled"
    print("QuestLoom windows · " .. mode .. (Locked() and " · combat locked" or " · out of combat"))
    if Locked() then return end
    Refresh("Window discovery", Discover)
    Flush()
    local shown = 0
    for _, state in pairs(windows) do
        if CanTouch(state.frame) and state.frame:IsVisible() then
            shown = shown + 1
            local result = state.debuffGrips and options.movableWindows and IsWindowed(state)
                and (next(state.debuffGrips) and "Ctrl-drag a debuff icon" or "hold Ctrl with a debuff active")
                or (state.titleGrip and state.titleGrip:IsShown()) and "Ctrl title grip shown"
                or not IsWindowed(state) and "full-screen window" or not Key(state) and "no bag or dialog ID"
                or (not options.movableWindows and "disabled" or IsControlKeyDown() and "no title grip" or "hold Ctrl to move")
            print(state.name .. " · " .. result)
        end
    end
    if shown == 0 then print("No supported windows are open.") end
    for label, why in pairs(failures) do print(label .. " · " .. why) end
end

function Mover.ResetPositions()
    StopDrag()
    for _, header in pairs(addonWindows) do header.reset() end
    if addon.Tracker and addon.Tracker.ResetPosition then addon.Tracker.ResetPosition() end
    options.windowPositions = {}
    Queue()
end

function Mover.Init(saved)
    options = saved
    saved.windowMoveLocked = nil -- Legacy visibility setting for permanent Move buttons.
    if type(saved.windowPositions) ~= "table" then saved.windowPositions = {} end
    if saved.hideMinimap then Mover.SetMinimapHidden(true) end
    if saved.movableWindows then
        BeginWatching()
        Queue()
    end
end
