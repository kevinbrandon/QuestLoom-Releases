local timers, frames, combat, ctrlDown, px, py = {}, {}, false, false, 0, 0
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
InCombatLockdown = function() return combat end
IsControlKeyDown = function() return ctrlDown end
GetCursorPosition = function() return px, py end
local function Flush()
    local count = 0
    while #timers > 0 do
        count = count + 1
        assert(count < 10, "Mover must not loop on its own anchor writes")
        table.remove(timers, 1)()
    end
end

local frame = {}
frame.__index = frame
function frame:IsObjectType(kind) return kind == "Frame" or kind == self.kind end
function frame:IsVisible() return self.visible and (not self.parent or self.parent:IsVisible()) end
function frame:IsForbidden() return self.forbidden end
function frame:GetEffectiveScale() return self.scale end
function frame:SetScale(value) self.scale = value end
function frame:GetWidth() return self.w end
function frame:GetHeight() return self.h end
function frame:SetHeight(height) self.h = height end
function frame:SetSize(w, h) self.w, self.h = w, h end
function frame:SetAllPoints(target)
    self:SetPoint("TOPLEFT", target, "TOPLEFT", 0, 0)
    self:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 0, 0)
end
function frame:SetHighlightTexture(texture) self.highlight = texture end
function frame:EnableMouse(value) self.mouse = value end
function frame:RegisterForDrag(button) self.dragButton = button end
function frame:SetMovable(value) self.movable = value end
function frame:SetResizable(value) self.resizable = value end
function frame:SetResizeBounds(...) self.bounds = {...} end
function frame:SetNormalTexture(texture) self.normal = texture end
function frame:SetPushedTexture(texture) self.pushed = texture end
function frame:StartSizing(corner) assert(self.resizable and corner == "BOTTOMRIGHT") self.dragging = true end
function frame:SetClampedToScreen(value) self.clamped = value end
function frame:StartMoving() assert(self.movable) self.dragging = true end
function frame:StopMovingOrSizing() assert(self.dragging) self.dragging = false end
function frame:SetUserPlaced(value) self.placed = value end
function frame:SetFrameStrata(value) self.strata = value end
function frame:SetFrameLevel(value) self.level = value end
function frame:SetPoint(...)
    assert(not combat or not self.protected, "Protected anchor changed in combat")
    local _, relative, anchor = ...
    if relative and relative.rejectGrip then error("Cannot attach to this window") end
    if anchor == "TOPLEFT" and self.reject == "error" then error("Cannot move this window") end
    if anchor == "TOPLEFT" and self.reject == "silent" then return end
    self.points[#self.points + 1] = {...}
    if self.anchorHook then self.anchorHook(self, ...) end
end
function frame:ClearAllPoints()
    assert(not combat or not self.protected, "Protected anchor cleared in combat")
    self.points = {}
end
function frame:GetName() return self.name end
function frame:GetID() return self.bagID end
function frame:IsShown() return self.visible end
function frame:GetNumPoints() return #self.points end
function frame:GetPoint(i) return unpack(self.points[i], 1, 5) end
function frame:GetLeft()
    if self == UIParent then return 0 end
    local _, _, anchor, x = self:GetPoint(1)
    if anchor == "TOPLEFT" then return x end
    return UIParent.w * UIParent.scale / self.scale + x - self.w
end
function frame:GetTop()
    if self == UIParent then return self.h end
    local _, _, _, _, y = self:GetPoint(1)
    return UIParent.h * UIParent.scale / self.scale + y
end
function frame:HookScript(name, fn)
    assert(not self.inventory, "Do not hook inventory-frame scripts")
    self.hooks[name] = fn
end
function frame:SetScript(name, fn) self.scripts[name] = fn end
function frame:RegisterEvent(event) self.events[event] = true end
function frame:SetShown(shown)
    if self.visible == shown then return end
    self.visible = shown
    local handler = self.hooks[shown and "OnShow" or "OnHide"]
    if handler then handler(self) end
end
function CreateFrame(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, visible = true, scale = 1,
        w = 120, h = 220, points = {}, scripts = {}, hooks = {}, events = {} }, frame)
    if name then _G[name] = f end
    frames[#frames + 1] = f
    return f
end
local inventoryHookAttempts = 0
hooksecurefunc = function(f, method, action)
    if (f == _G.BuffFrame or f == _G.DebuffFrame) and method == "SetIsEditing" then
        f.editHook = action
        return
    end
    if type(f) == "string" or f.inventory then inventoryHookAttempts = inventoryHookAttempts + 1 end
    assert(type(f) == "table" and method == "SetPoint" and not f.inventory, "Only hook individual non-inventory anchors")
    f.anchorHook = action
end

UIParent = CreateFrame("Frame", "UIParent")
UIParent.w, UIParent.h, UIParent.scale = 1000, 800, .8
local function Native(f, x, y)
    f:ClearAllPoints()
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", x or -30, y or -50)
end
local function Make(name, scale)
    local f = CreateFrame("Frame", name, UIParent)
    f.scale = scale or .8
    Native(f)
    return f
end
local bag = Make("ContainerFrame1", .4)
bag.protected, bag.bagID, bag.GetBagID = true, 0, function(self) return self.bagID end
local combined = Make("ContainerFrameCombinedBags")
local bank = Make("BankFrame")
local bankSlots = 0
Enum = {BankType={Character=0, Account=1}}
bank.BankPanel = { bankType=0, currentPage=1, IsVisible=function() return bank.visible end,
    itemButtonPool={GetNumActive=function() return bankSlots end} }
bag.inventory, combined.inventory, bank.inventory = true, true, true
Native(bank, -560, -160)
combined:SetShown(false)
bank:SetShown(false)
_G.UpdateContainerFrameAnchors = function() error("The addon must not call the native bag layout") end
local buffs = Make("BuffFrame")
buffs.w, buffs.h, buffs.protected = 300, 160, true
function buffs:IsEditing() return self.editing end
function buffs:SetIsEditing(value)
    self.editing = value
    self:editHook(value)
end
local arrow = CreateFrame("CheckButton", nil, buffs)
buffs.CollapseAndExpandButton = arrow
local debuffs = Make("DebuffFrame")
debuffs.IsEditing, debuffs.SetIsEditing, debuffs.protected = buffs.IsEditing, buffs.SetIsEditing, true
local disease = CreateFrame("Button", nil, debuffs)
local poison = CreateFrame("Button", nil, debuffs)
local private = CreateFrame("Frame", nil, debuffs)
private.isAuraAnchor = true
debuffs.auraFrames = { disease, poison, private }
poison:SetShown(false)
local map = Make("WorldMapFrame")
map.w, map.h, map.IsMaximized = 550, 380, function(self) return self.maximized end
local popup = Make("StaticPopup1")
popup.which = "FIRST"
local forbidden = Make("QuestFrame")
forbidden.forbidden = true
local fullscreen = Make("GameFullscreen")
Native(fullscreen, -400)
local custom = Make("CustomSpecial")
Native(custom, -210)
local standalone = Make("StandaloneDialog")
standalone.rejectGrip = true
Native(standalone, -360)
standalone.BorderFrame = { CloseButton = {}, TitleContainer = {} }
local hud = Make("UnrelatedHUD")
Native(hud, -520)
Native(popup, -100)
Native(forbidden, -475)
local odd = Make("IncompatibleDialog")
odd.IsForbidden = function() error("Uninspectable third-party frame") end
UIParent.GetChildren = function() return bag, map, odd, standalone, hud end
UIPanelWindows, _G.UISpecialFrames = { GameFullscreen = { area = "full" } }, { "CustomSpecial" }

local addon, options = {}, {}
assert(loadfile("AuraAccess.lua"))("QuestLoom", addon)
assert(loadfile("BankWindow.lua"))("QuestLoom", addon)
addon.BankWindow.Init()
local bankEvents = frames[#frames]
local containers = { bag }
_G.ContainerFrameContainer = { ContainerFrames = containers }
local cacheTouches = 0
_G.ContainerFrameUtil_EnumerateContainerFrames = function()
    cacheTouches = cacheTouches + 1
    return ipairs(containers)
end
_G.EventRegistry = { RegisterCallback = function() error("Observe the inventory outside native callbacks") end }
local function TickInventory()
    bankEvents.scripts.OnUpdate(bankEvents, .2)
    Flush()
end
local function OpenBag(container)
    container:SetShown(true)
    TickInventory()
end
local function CloseBag(container)
    container:SetShown(false)
    TickInventory()
end
assert(loadfile("WindowMover.lua"))("QuestLoom", addon)
addon.WindowMover.Init(options)
assert(not bag.hooks.OnShow and #timers == 0, "Off by default and idle")
do
    local dialog = Make("TestOwnWindow", .4)
    local header = addon.DragWindow(dialog, "Example", 36, 38)
    local function resize() addon.WindowLayout.Fit(dialog, 320, 270) end
    addon.WindowLayout.Resizable(dialog, 200, 150, resize)
    resize()
    assert(dialog.bounds[1] == 200 and dialog.bounds[4] == 780 and dialog.w == 320)
    header.grip.scripts.OnDragStart(header.grip)
    dialog:SetSize(495, 310)
    resize()
    assert(dialog.dragging and dialog.w == 495, "Refresh must leave sizing in progress alone")
    header.grip.scripts.OnDragStop(header.grip)
    assert(not dialog.dragging and dialog.h == 310)
    assert(header.dragButton == "LeftButton" and header.mouse and header.h == 36 and dialog.clamped)
    assert(select(4, header:GetPoint(2)) == -38, "Reserve the close button")
    header.scripts.OnDragStart(header)
    assert(dialog.dragging and header.detached and not ctrlDown and not options.movableWindows)
    dialog:ClearAllPoints()
    dialog:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 250, -150)
    header.scripts.OnMouseUp(header, "LeftButton")
    header.scripts.OnDragStop(header)
    assert(not dialog.dragging and not dialog.placed and not header.moving)
    local pos = assert(options.windowPositions["QuestLoom:Example"])
    assert(pos.x == 125 and pos.y == -75)
    assert(pos.width == 495 and pos.height == 310, "Moving keeps the chosen size")
    local loaded = {}
    assert(loadfile("WindowMover.lua"))("QuestLoom", loaded)
    loaded.WindowMover.Init(options)
    local copy = Make("TestReopened", .8)
    local grip = loaded.DragWindow(copy, "Example", 36, 38)
    local function reopen() loaded.WindowLayout.Fit(copy, 320, 270) end
    loaded.WindowLayout.Resizable(copy, 200, 150, reopen)
    reopen()
    assert(copy.w == 495 and copy.h == 310)
    assert(grip.detached and copy:GetLeft() == 125 and copy:GetTop() == 725)
    grip.scripts.OnDragStart(grip)
    grip.scripts.OnHide(grip)
    assert(not copy.dragging and not grip.moving, "Hiding a window finishes its move")
    loaded.WindowMover.ResetPositions()
    Flush()
    assert(not grip.detached and copy:GetPoint(1) == "CENTER" and not next(options.windowPositions))
    assert(copy.w == 320 and copy.h == 270)
end
addon.WindowMover.SetEnabled(true)
local event = frames[#frames]
local observedLayouts = 0
addon.BankWindow.ListenBagLayout(function() observedLayouts = observedLayouts + 1 end)
local function Fire(name, ...)
    assert(event.events[name] or bankEvents.events[name])
    if event.events[name] then event.scripts.OnEvent(event, name, ...) end
    if bankEvents.events[name] then bankEvents.scripts.OnEvent(bankEvents, name, ...) end
    Flush()
end
do
    local cluster = Make("MinimapCluster")
    _G.C_Secrets = {ShouldAurasBeSecret=function() return true end}
    addon.WindowMover.SetMinimapHidden(true)
    assert(cluster:IsShown(), "Don't hide an Edit Mode system while auras are secret")
    _G.C_Secrets = nil
    Fire("ADDON_RESTRICTION_STATE_CHANGED")
    assert(options.hideMinimap and not cluster:IsShown())
    cluster:SetShown(true)
    Flush()
    assert(not cluster:IsShown())
    local mini = Make("Minimap", .9)
    mini.parent = cluster
    function mini:GetParent() return self.parent end
    function mini:SetParent(parent) self.parent = parent end
    function mini:GetScale() return self.scale end
    function mini:IsProtected() return self.protected end
    local host = Make("Nearby")
    host.w = 80
    local rim = Make("MinimapBackdrop")
    rim.parent = mini
    function rim:GetParent() return self.parent end
    function mini:IsMouseEnabled() return self.mouse end
    function mini:IsMouseWheelEnabled() return self.wheel end
    function mini:EnableMouseWheel(enabled) self.wheel = enabled end
    function frame:GetFrameLevel() return self.level or 1 end
    function frame:GetFrameStrata() return self.strata or "LOW" end
    host.level, host.strata, mini.wheel = 12, "BACKGROUND", true
    mini.zoom, mini.mask = 2, "Textures\\MinimapMask"
    function mini:GetZoom() return self.zoom end
    function mini.GetZoomLevels() return 4 end
    function mini:SetZoom(level)
        assert(level >= 0 and level < self:GetZoomLevels())
        self.zoom = level
    end
    function mini:SetMaskTexture(mask) self.mask = mask end
    mini.mouse = true
    mini.protected = true
    assert(not addon.WindowMover.HeaderMinimap(host) and mini:GetParent()==cluster)
    mini.protected = false
    assert(addon.WindowMover.HeaderMinimap(host) and mini:GetParent()==host and mini:IsVisible())
    assert(not rim:IsShown() and not mini.mouse)
    assert(mini.strata == "BACKGROUND" and mini.level == 13 and not mini.wheel)
    assert(mini:GetScale()==80/mini.w and mini:GetPoint(1)=="CENTER" and not cluster:IsShown())
    local zoom = addon.WindowMover.ZoomInset
    assert(mini.mask == "Textures\\MinimapMask" and mini.zoom == 0 and zoom(host, -1) == 0)
    options.squareMinimapInset = true
    assert(addon.WindowMover.HeaderMinimap(host) and mini.mask:find("WHITE8X8"))
    assert(zoom(host, 1) == 1 and zoom(host, 1) == 2 and zoom(host, 1) == 3 and zoom(host, 1) == 3)
    host.overlay = true
    assert(addon.WindowMover.HeaderMinimap(host) and mini.mask == "Textures\\MinimapMask")
    assert(not zoom(host, -1) and mini.zoom == 3, "Aligned terrain uses the route map wheel")
    host.overlay = false
    assert(addon.WindowMover.HeaderMinimap(host) and mini.mask:find("WHITE8X8") and mini.zoom == 3)
    options.squareMinimapInset = false
    assert(addon.WindowMover.HeaderMinimap(host) and mini.mask == "Textures\\MinimapMask" and mini.zoom == 3)
    combat = true
    assert(not zoom(host, -1) and mini.zoom == 3)
    addon.WindowMover.HeaderMinimap(nil)
    assert(mini:GetParent()==host)
    addon.WindowMover.SetMinimapHidden(false)
    assert(not cluster:IsShown())
    combat = false
    Fire("PLAYER_REGEN_ENABLED")
    assert(cluster:IsShown() and not options.hideMinimap)
    assert(mini:GetParent()==cluster and mini:GetPoint(1)=="TOPRIGHT" and mini:GetScale()==.9)
    assert(rim:IsShown() and mini.mouse and not addon.WindowMover.MinimapEmbedded())
    assert(mini.strata == "LOW" and mini.level == 1 and mini.wheel)
    assert(mini.zoom == 2 and mini.mask == "Textures\\MinimapMask" and not zoom(host, -1))
    options.embedDungeonMinimap = false
    assert(not addon.WindowMover.HeaderMinimap(host) and cluster:IsShown())
    function host:UpdateControls(active) self.active = active end
    mini.mask = "Custom"
    function mini:GetMaskTexture() return self.mask end
    options.squareMinimapInset = nil
    combat = true
    assert(not addon.WindowMover.HeaderMinimap(host,true) and cluster:IsShown())
    combat = false
    Fire("PLAYER_REGEN_ENABLED")
    assert(host.active and mini:GetParent()==host and not cluster:IsShown(), "Outdoor inset docks after combat")
    assert(mini.mask == "Custom" and mini.zoom == 0)
    options.squareMinimapInset = true
    assert(addon.WindowMover.HeaderMinimap(host,true) and mini.mask:find("WHITE8X8"))
    options.embedOutdoorMinimap = false
    assert(not addon.WindowMover.HeaderMinimap(host,true) and not host.active and cluster:IsShown())
    assert(mini.mask == "Custom" and mini.zoom == 2)
    options.embedDungeonMinimap = true
    mini.protected = true
    assert(not addon.WindowMover.HeaderMinimap(host) and cluster:IsShown())
    mini.protected = false
    local parent = mini.SetParent
    mini.SetParent = function() error("Cannot reparent") end
    assert(not addon.WindowMover.HeaderMinimap(host) and cluster:IsShown() and mini:GetPoint(1)=="TOPRIGHT")
    mini.SetParent = parent
    assert(not addon.WindowMover.HeaderMinimap(host) and cluster:IsShown(), "Do not retry every frame")
    addon.WindowMover.HeaderMinimap(nil)
    assert(addon.WindowMover.HeaderMinimap(host) and not cluster:IsShown() and not options.hideMinimap)
    assert(not rim:IsShown() and not mini.mouse and mini:IsVisible())
    addon.WindowMover.HeaderMinimap(nil)
    assert(cluster:IsShown() and mini:GetParent()==cluster and rim:IsShown() and mini.mouse)
    _G.MinimapBackdrop = nil
    _G.Minimap = nil
    cluster:SetShown(false)
    addon.WindowMover.SetMinimapHidden(true)
    addon.WindowMover.SetMinimapHidden(false)
    assert(not cluster:IsShown(), "Leave an already hidden minimap alone")
end
local function TitleGrip(target)
    for _, f in ipairs(frames) do
        if f.highlight and f:IsVisible() and f:GetNumPoints() == 2 then
            local _, relative, _, left, y = f:GetPoint(1)
            local _, otherRelative, _, right = f:GetPoint(2)
            if relative == target then
                assert(otherRelative == target and f.dragButton == "LeftButton")
                if target == disease or target == poison then
                    assert(f.parent == target and left == 0 and right == 0)
                elseif target == arrow then
                    assert(f:GetPoint(1) == "TOPLEFT" and f:GetPoint(2) == "BOTTOMRIGHT")
                    assert(left == 0 and right == 0 and f.normal)
                else
                    assert(left > 0 and right < 0)
                end
                return f
            end
            if target.rejectGrip and relative == UIParent and otherRelative == UIParent then
                local inset = 40
                local ratio = target.scale / UIParent.scale
                if left == target:GetLeft() + inset and right == target:GetLeft() + target.w - inset
                    and y == target:GetTop() - UIParent.h / ratio - 2 then return f end
            end
        end
    end
end
local function Control(down)
    ctrlDown = down
    Fire("MODIFIER_STATE_CHANGED", "LCTRL", down and 1 or 0)
end
local function AssertIdle()
    for _, f in ipairs(frames) do
        assert(f.kind ~= "Button" or not f.visible or f.parent.resizable or f.parent == debuffs,
            "Native title grips require Ctrl")
    end
end
local function Move(target, dx, dy, release)
    local grip = assert(TitleGrip(target))
    px, py = 400, 400
    grip.scripts.OnDragStart(grip)
    px, py = px + dx, py + dy
    assert(grip.scripts.OnUpdate)(grip)
    if release ~= false then
        grip.scripts.OnDragStop(grip)
        assert(not grip.scripts.OnUpdate)
    end
    return grip
end
local function Pos(f, expectedX, expectedY)
    local point, parent, anchor, x, y = f:GetPoint(1)
    assert(point == "TOPLEFT" and parent == UIParent and anchor == "TOPLEFT")
    local ratio = f.scale / UIParent.scale
    assert(math.abs(x * ratio - expectedX) < .01 and math.abs(y * ratio - expectedY) < .01)
end

Flush()
AssertIdle()
OpenBag(combined)
local openedLayouts = observedLayouts
TickInventory()
assert(observedLayouts == openedLayouts, "An unchanged inventory sample does not trigger refreshes")
combined.Items = {}
combined.size = 16
TickInventory()
assert(observedLayouts == openedLayouts + 1, "Observe a new native slot grid at the same position")
combined.size = 20
TickInventory()
assert(observedLayouts == openedLayouts + 2, "Observe a resized native slot grid that reuses the same button array")
addon.WindowMover.Enable()
addon.WindowMover.Enable()
Flush()
assert(options.movableWindows, "Repeated enable shortcuts cannot turn Ctrl-drag off")
AssertIdle()
Control(true)
assert(TitleGrip(combined) and TitleGrip(map) and TitleGrip(bag) and TitleGrip(custom) and TitleGrip(standalone))
assert(not TitleGrip(hud) and not TitleGrip(fullscreen) and not TitleGrip(forbidden))
assert(TitleGrip(arrow) and not TitleGrip(buffs), "Only the arrow is a buff drag target")
Move(arrow, -80, -40)
Pos(buffs, 570, -100)
assert(options.windowPositions.BuffFrame and not next(arrow.hooks) and not arrow.anchorHook and not next(arrow.scripts))
_G.C_Secrets = {ShouldAurasBeSecret=function() return true end}
Native(buffs, -20)
Flush()
assert(buffs:GetPoint(1) == "TOPRIGHT" and not TitleGrip(arrow), "Defer buff frame placement during restrictions")
_G.C_Secrets = nil
Fire("ADDON_RESTRICTION_STATE_CHANGED")
Pos(buffs, 570, -100)
buffs:SetIsEditing(true)
Flush()
assert(not TitleGrip(arrow) and buffs:GetPoint(1) == "TOPRIGHT")
arrow:SetShown(false)
buffs:SetIsEditing(false)
Flush()
assert(TitleGrip(arrow), "Keep a visible grip when Blizzard hides the arrow")
Pos(buffs, 570, -100)
arrow:SetShown(true)
assert(TitleGrip(disease) and not TitleGrip(poison) and not TitleGrip(private) and not TitleGrip(debuffs))
Move(disease, -80, -40)
Pos(debuffs, 750, -100)
assert(options.windowPositions.DebuffFrame and not next(disease.scripts) and not next(disease.hooks))
poison:SetShown(true)
local poisonGrip = Move(poison, -40, -40, false)
poison:SetShown(false)
poisonGrip.scripts.OnHide(poisonGrip) -- WoW hides children when the aura expires.
assert(not poisonGrip.scripts.OnUpdate and not TitleGrip(poison))
Native(debuffs, -15)
Flush()
Pos(debuffs, 700, -150)
Pos(buffs, 570, -100)
debuffs:SetIsEditing(true)
Flush()
assert(not TitleGrip(disease) and debuffs:GetPoint(1) == "TOPRIGHT")
debuffs:SetIsEditing(false)
Flush()
assert(TitleGrip(disease))
Pos(debuffs, 700, -150)
Move(standalone, -15, -10)
local titleDrag = Move(combined, -120, -40, false)
Fire("MODIFIER_STATE_CHANGED", "RCTRL", 0)
assert(titleDrag.scripts.OnUpdate, "Releasing the other Ctrl key must not end the drag")
Control(false)
assert(not titleDrag.scripts.OnUpdate and options.windowPositions.ContainerFrameCombinedBags)
AssertIdle()
Control(true)
local lateBag = CreateFrame("Frame", nil, UIParent)
lateBag.scale, lateBag.GetBagID = .8, function() return 5 end
lateBag.inventory = true
Native(lateBag, -400, -140)
containers[3] = lateBag
OpenBag(lateBag)
Move(lateBag, -25, -10)
assert(options.windowPositions["bag:5"], "Can drag an actual opened bag without a legacy global name")
local restoreTop = bag.GetTop
bag.GetTop = function() return nil end
TickInventory()
local relativeGrip = assert(TitleGrip(bag), "Show the grip before screen bounds are available")
bag.GetTop = restoreTop
TickInventory()
assert(TitleGrip(bag) == relativeGrip)
Move(bag, -100, -50)
Pos(bag, 800, -87.5)
assert(options.windowPositions["bag:0"].x == 800 and options.windowPositions["bag:0"].y == -87.5)
Move(combined, -160, -80)
local combinedPosition = assert(options.windowPositions.ContainerFrameCombinedBags)
CloseBag(combined)
Native(combined)
Flush()
assert(not TitleGrip(combined))
OpenBag(combined)
assert(TitleGrip(combined))
Pos(combined, combinedPosition.x, combinedPosition.y)
Move(map, 2000, -2000)
Pos(map, 450, -420)
Move(popup, -30, -20)
assert(options.windowPositions["popup:FIRST"])
Native(bag, -25) -- The game's bag chain can re-anchor all open bags.
TickInventory()
Pos(bag, 800, -87.5)
options.windowPositions.BankFrame = {x=220,y=-100}
Fire("BANKFRAME_OPENED")
bank:SetShown(true)
Native(bag, -30) -- The stock bank reflows the bags before trying the first tab.
local layoutsBeforeBank = observedLayouts
TickInventory()
assert(bank:GetPoint(1) == "TOPRIGHT" and not TitleGrip(bank), "Let the bank build its slots before applying a saved position")
assert(bag:GetPoint(1) == "TOPRIGHT" and observedLayouts == layoutsBeforeBank,
    "Leave the carried bags at their native anchors during the first bank open")
bankSlots = 48
TickInventory()
Pos(bank, 220, -100)
Pos(bag, 800, -87.5)
Move(bank, -80, -30)
local bankPosition = assert(options.windowPositions.BankFrame)
Native(bank, -560, -160)
bank.BankPanel.currentPage = 2
TickInventory()
Pos(bank, bankPosition.x, bankPosition.y)
bank:SetShown(false)
Fire("BANKFRAME_CLOSED")
assert(not TitleGrip(bank))
assert(next(bank.hooks) == nil and next(combined.hooks) == nil and next(bag.hooks) == nil)
assert(not bank.anchorHook and not combined.anchorHook and not bag.anchorHook)
assert(inventoryHookAttempts == 0, "No hooks on the global bag layout or native inventory frames")
map.maximized = true
Native(map)
map.hooks.OnSizeChanged(map)
Flush()
assert(not TitleGrip(map) and map:GetPoint(1) == "TOPRIGHT")
map.maximized = false
map.hooks.OnSizeChanged(map)
Flush()
Pos(map, 450, -420)

CloseBag(bag)
bag.bagID = 1
OpenBag(bag)
assert(bag:GetPoint(1) == "TOPRIGHT", "A pooled frame does not carry another bag's position")
Move(bag, -60, -20)
assert(options.windowPositions["bag:1"])
CloseBag(bag)
bag.bagID = 0
OpenBag(bag)
Pos(bag, 800, -87.5)
popup:SetShown(false)
popup.which = "SECOND"
popup:SetShown(true)
Flush()
assert(popup:GetPoint(1) == "TOPRIGHT" and not options.windowPositions["popup:SECOND"])

local late = Make("LatePanel")
Native(late, -150)
UIPanelWindows.LatePanel = { area = "left" }
Fire("ADDON_LOADED", "Blizzard_LatePanel")
assert(TitleGrip(late))
local messages, originalPrint = {}, print
print = function(message) messages[#messages + 1] = message end
for _, rejection in ipairs({ "error", "silent" }) do
    late.reject = rejection
    Move(late, -60, -20)
    assert(late:GetNumPoints() == 1 and late:GetPoint(1) == "TOPRIGHT" and not options.windowPositions.LatePanel)
end
print = originalPrint
assert(#messages == 2 and messages[2]:find("LatePanel", 1, true))
messages = {}
print = function(message) messages[#messages + 1] = message end
addon.WindowMover.Report()
print = originalPrint
local status = table.concat(messages, "\n")
assert(status:find("Ctrl-drag enabled", 1, true) and status:find("ContainerFrame1 · Ctrl title grip shown", 1, true))
local grip = Move(bag, -20, -30, false)
combat = true
Fire("PLAYER_REGEN_DISABLED")
assert(not TitleGrip(bag) and not TitleGrip(arrow) and not TitleGrip(disease) and not grip.scripts.OnUpdate)
addon.WindowMover.SetEnabled(false)
Flush()
assert(bag:GetPoint(1) == "TOPLEFT", "Reset must not move a protected frame during combat")
combat = false
Fire("PLAYER_REGEN_ENABLED")
assert(buffs:GetPoint(1) == "TOPRIGHT")
assert(debuffs:GetPoint(1) == "TOPRIGHT")
assert(bag:GetPoint(1) == "TOPRIGHT" and combined:GetPoint(1) == "TOPRIGHT" and map:GetPoint(1) == "TOPRIGHT")

addon.WindowMover.SetEnabled(true)
Flush()
assert(bag:GetPoint(1) == "TOPLEFT", "Re-enabling uses the saved placement")
Pos(buffs, 570, -100)
Pos(debuffs, 700, -150)
addon.WindowMover.ResetPositions()
Flush()
assert(next(options.windowPositions) == nil and bag:GetPoint(1) == "TOPRIGHT")
assert(buffs:GetPoint(1) == "TOPRIGHT")
assert(debuffs:GetPoint(1) == "TOPRIGHT")
Move(disease, -80, -40)
Move(arrow, -80, -40)
Move(bag, -100, -50)
Control(false)
AssertIdle()
assert(bag:GetPoint(1) == "TOPLEFT")
local fresh, character = {}, {movableWindows = true, windowPositions = options.windowPositions, windowMoveLocked = true}
assert(loadfile("AuraAccess.lua"))("QuestLoom", fresh)
assert(loadfile("BankWindow.lua"))("QuestLoom", fresh)
fresh.BankWindow.Init()
bankEvents = frames[#frames]
assert(loadfile("WindowMover.lua"))("QuestLoom", fresh)
local reloadedBuffs = Make("BuffFrame")
local reloadedDebuffs = Make("DebuffFrame")
reloadedBuffs.w, reloadedBuffs.h = 300, 160
local reopened = Make("ContainerFrame1", .4)
reopened.GetBagID = bag.GetBagID
reopened.bagID = 0
reopened.inventory = true
_G.ContainerFrameContainer = nil
fresh.WindowMover.Init(character)
event = frames[#frames]
Flush()
Pos(reloadedBuffs, 580, -100)
Pos(reloadedDebuffs, 765, -100)
Pos(reopened, character.windowPositions["bag:0"].x, character.windowPositions["bag:0"].y)
assert(character.windowMoveLocked == nil and character.movableWindows)
AssertIdle()
Control(true)
assert(TitleGrip(reopened), "Ctrl-drag and placement survive reload without a permanent grip")
Control(false)
AssertIdle()
assert(cacheTouches == 0, "Inventory observation and window discovery must never initialize Blizzard's bag cache")
print("Verified deferred bag and bank layout observation, first-open isolation, saved positions, Ctrl drags and combat reset")
