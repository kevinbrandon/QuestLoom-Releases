local addon, now, widgets = {}, 0, {}
assert(loadfile("MenuStyle.lua"))("QuestLoom", addon)
GetTimePreciseSec = function() return now end
collectgarbage = function(mode)
    assert(mode == "count")
    return 100 + now
end
local widget = {}
function widget:SetScript(name, fn) self.scripts[name] = fn end
function widget:SetText(text)
    self.text = text
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function widget:GetText() return self.text end
function widget:SetTexture(texture) self.texture = texture end
function widget:SetFormattedText(fmt, ...) self:SetText(fmt:format(...)) end
function widget:SetWidth(width) self.width = width end
function widget:SetHeight(height) self.height = height end
function widget:SetSize(width, height) self:SetWidth(width) self:SetHeight(height) end
function widget:GetWidth() return rawget(self, "width") or 200 end
function widget:GetHeight() return rawget(self, "height") or 200 end
function widget:SetPoint(...) self.point = {...} end
function widget:SetEnabled(value) self.enabled = value end
function widget:SetChecked(value) self.checked = value end
function widget:GetChecked() return self.checked end
function widget:SetScrollChild(child) self.child = child end
function widget:SetShown(shown)
    if self.visible == not not shown then return end
    self.visible = not not shown
    local event = self.scripts[self.visible and "OnShow" or "OnHide"]
    if event then event(self) end
end
function widget:Show() self:SetShown(true) end
function widget:Hide() self:SetShown(false) end
function widget:IsShown() return self.visible end
function widget.GetCenter() return 100, 100 end
function widget.GetEffectiveScale() return 2 end
function widget.IsOwned() return false end
function widget:Click() assert(self.enabled ~= false) self.scripts.OnClick(self) end
local function Noop() end
function CreateFrame(kind, name, parent, template)
    local result = setmetatable({ kind = kind, name = name, parent = parent, visible = true, scripts = {} }, {
        __index = function(_, key) return widget[key] or Noop end,
    })
    if template == "UICheckButtonTemplate" then result.Text = CreateFrame("FontString", nil, result) end
    widgets[#widgets + 1] = result
    return result
end
function widget:CreateTexture() return CreateFrame("Texture", nil, self) end
function widget:CreateFontString() return CreateFrame("FontString", nil, self) end
function widget:CreateLine() return CreateFrame("Line", nil, self) end
UIParent, Minimap, GameTooltip = CreateFrame("Frame"), CreateFrame("Frame"), CreateFrame("Frame")
GetCursorPosition = function() return 200, 400 end
local canvas, registered
Settings = {
    RegisterCanvasLayoutCategory = function(panel, name)
        assert(name == "QuestLoom Config" and panel.name == name)
        canvas = panel
        panel:Hide()
        return { GetID = function() return 320 end }
    end,
    RegisterAddOnCategory = function(category) registered = category:GetID() end,
    OpenToCategory = function(id) assert(id == registered) canvas:Show() end,
}
assert(loadfile("Profiler.lua"))("QuestLoom", addon)
assert(loadfile("AuraAccess.lua"))("QuestLoom", addon)
assert(loadfile("WindowMover.lua"))("QuestLoom", addon)
assert(loadfile("GuildWire.lua"))("QuestLoom", addon)
assert(loadfile("ProfilerShare.lua"))("QuestLoom", addon)
assert(loadfile("ProfilerRequests.lua"))("QuestLoom", addon)
assert(loadfile("ProfilerDashboard.lua"))("QuestLoom", addon)
assert(loadfile("SettingsPanel.lua"))("QuestLoom", addon)
local saved = {minimapButtonAngle = 0/0, guildMinimapButtonAngle = 361}
local guildOpen = false
addon.GuildFinderView = {Toggle=function() guildOpen = not guildOpen end}
local guildSettings, inGuild, guildWindow, lootRefreshes = {}, true, nil, 0
addon.GuildFinder = { GuildSettings = function() return inGuild and guildSettings or nil end }
local engine = {settings=guildSettings,origin="Me",members={Me={current=true}},now=function() return 1 end,
    queue={sent=0,received=0,throttles=0,retries=0,invalid=0},peers={},Pending=function() return 0 end,
    cache={index={},bytes=0,invalid=0,store={settings=guildSettings},Maintain=Noop},Reset=Noop}
engine.settings.ignore = {}
local clears = 0
engine.cache.Forget=function() clears=clears+1 end
guildSettings.grants={}
local rosterChecks = 0
addon.GuildFinder.GuildRoster=function() rosterChecks = rosterChecks + 1 end
addon.GuildExchange={Current=function() return inGuild and engine end,Scan=Noop,Mark=Noop}
addon.GuildCache={Count=function() return 0 end}
assert(loadfile("GuildWorkspace.lua"))("QuestLoom", addon)
assert(loadfile("GuildPermissions.lua"))("QuestLoom", addon)
assert(loadfile("GuildServiceView.lua"))("QuestLoom", addon)
addon.GuildServiceView.Show = function(mode) guildWindow = mode end
addon.GuildLootView = { RosterChanged=Noop, UpdateRoster = function() lootRefreshes = lootRefreshes + 1 end }
local nesting, insideClick, editor, editorBuilds, inline
MenuUtil = { CreateContextMenu = function(owner, build)
    assert(owner and canvas:IsShown())
    local menu = {
        CreateRadio = function(_, label, check, action)
            if label:find(" days") then
                assert(check() == (label == "30 days"))
                if label == "90 days" then action() end
                return
            end
            assert(label == "All" and check())
            nesting = true
            action()
        end,
    }
    build(owner, menu)
end }
local shortcutClicks = {}
local function Source()
    return { GetScript=function(_, event)
        assert(event == "OnClick")
        return function(_, mouse) shortcutClicks[#shortcutClicks+1] = mouse end
    end, count = { GetText=function() return "3" end }, tooltip="Bank\nBank pickups · 3" }
end
local tracker = { lootButton=Source(), bankButton=Source() }
addon.SettingsPanel.Init(saved, function(root)
    local minimap = root:CreateButton("General")
    minimap:CreateCheckbox("Flight masters", function() return saved.flight end, function() saved.flight = not saved.flight end)
    minimap:CreateCheckbox("Show launcher", function() return saved.showMinimapButton ~= false end,
        function() saved.showMinimapButton = saved.showMinimapButton == false end)
    minimap:CreatePanel("Quest locations", function(parent)
        assert(not inline)
        inline = CreateFrame("Frame", nil, parent)
        inline:SetHeight(145)
        return inline
    end)
    root:CreateButton("Tracker"):CreateButton("Range"):CreateRadio("All", function() return true end,
        function() insideClick = true end)
    root:CreateButton("Tools"):CreateButton("Appearance", Noop)
    addon.GuildServiceView.DescribeConfig(root, saved)
    root:CreatePanel("Editor", function(parent)
        editorBuilds = (editorBuilds or 0) + 1
        editor = CreateFrame("Frame", nil, parent)
        editor:SetHeight(451)
        return editor
    end)
    for _, label in ipairs({ "Travel", "Gathering", "Social" }) do root:CreateButton(label) end
    root:CreateButton("Advanced"):CreatePanel("Profiler", addon.Profiler.CreateDashboard)
end, tracker)
local function Find(kind, text, named)
    for _, frame in ipairs(widgets) do
        local label = frame.Text and type(frame.Text) == "table" and frame.Text.text or frame.text
        if frame.kind == kind and not (kind=="EditBox" and frame.parent==canvas) and (not text or label == text) and (not named or frame.name == named) then return frame end
    end
    error("Missing control " .. tostring(text or named))
end
assert(saved.minimapButtonAngle == nil and saved.guildMinimapButtonAngle == nil)
local launcher = Find("Button", nil, "QuestLoomMinimapButton")
assert(launcher.parent == Minimap and registered == 320 and not canvas:IsShown())
local guildLauncher = Find("Button", nil, "QuestLoomGuildMinimapButton")
assert(guildLauncher.parent == Minimap and guildLauncher:IsShown() and addon.SettingsPanel.GuildOnMinimap())
assert(guildLauncher.point[4] ~= launcher.point[4], "Leave space between the default launchers")
local lootLauncher, bank = tracker.lootButton.launcher, tracker.bankButton.launcher
assert(lootLauncher:IsShown() and bank:IsShown() and lootLauncher.parent == Minimap and bank.parent == Minimap)
do
    local mover = addon.WindowMover
    addon.WindowMover = {MinimapEmbedded=function() return true end}
    addon.SettingsPanel.RefreshLaunchers()
    assert(not launcher:IsShown() and not lootLauncher:IsShown() and not guildLauncher:IsShown() and not bank:IsShown())
    addon.WindowMover = mover
    addon.SettingsPanel.RefreshLaunchers()
    assert(launcher:IsShown() and lootLauncher:IsShown() and guildLauncher:IsShown() and bank:IsShown())
end
assert(lootLauncher.point[4] ~= guildLauncher.point[4] and lootLauncher.point[4] ~= bank.point[4] and bank.count.text == "3")
lootLauncher.scripts.OnClick(lootLauncher, "LeftButton")
bank.scripts.OnClick(bank, "RightButton")
assert(table.concat(shortcutClicks, ",") == "LeftButton,RightButton")
saved.lootOnMinimap = false
addon.SettingsPanel.Refresh()
assert(not lootLauncher:IsShown() and bank:IsShown())
saved.bankOnMinimap, saved.lootOnMinimap = false, true
addon.SettingsPanel.Refresh()
assert(lootLauncher:IsShown() and not bank:IsShown())
guildLauncher.scripts.OnEnter(guildLauncher)
assert(GameTooltip.text == "Guild Info")
guildLauncher:Click()
assert(guildOpen and not canvas:IsShown())
guildLauncher:Click()
assert(not guildOpen)
guildLauncher.scripts.OnDragStart(guildLauncher)
guildLauncher.scripts.OnUpdate(guildLauncher)
guildLauncher.scripts.OnDragStop(guildLauncher)
assert(math.abs(saved.guildMinimapButtonAngle - 90) < .001 and not saved.minimapButtonAngle)
saved.guildInfoOnMinimap = false
addon.SettingsPanel.Refresh()
assert(not guildLauncher:IsShown() and launcher:IsShown() and not addon.SettingsPanel.GuildOnMinimap())
saved.guildInfoOnMinimap = true
addon.SettingsPanel.Refresh()
local enableMoverCalls = 0
addon.WindowMover = { Enable = function() enableMoverCalls = enableMoverCalls + 1 end }
launcher.scripts.OnClick(launcher, "RightButton")
assert(enableMoverCalls == 1 and not canvas:IsShown(), "Right-click is still a shortcut")
local ctrlDown = true
_G.IsControlKeyDown = function() return ctrlDown end
launcher.scripts.OnClick(launcher, "LeftButton")
assert(enableMoverCalls == 2 and not canvas:IsShown(), "Ctrl-click enables window moving without opening Config")
ctrlDown = false
canvas:SetWidth(640)
launcher.scripts.OnClick(launcher, "LeftButton")
assert(canvas:IsShown() and Find("FontString", "QuestLoom Config").parent == canvas)
local social, profiler = Find("Button", "Social"), Find("Button", "Advanced")
assert(social.point[2] == profiler.point[2] and profiler.point[3] ~= social.point[3])
local search
for _, item in ipairs(widgets) do
    if item.kind == "EditBox" and item.parent == canvas then search = item end
end
search:SetText("not-found")
assert(Find("FontString","No matches"):IsShown() and not inline:IsShown())
search:SetText("flight masters")
assert(inline:IsShown() and not social:IsShown())
search:SetText("debug")
assert(Find("Button","Start capture") and not inline:IsShown())
assert(rosterChecks == 0, "unrelated searches should not request guild roster data")
search:SetText("clear guild cache")
assert(rosterChecks == 1 and Find("Button", "Clear guild cache"):IsShown())
search.scripts.OnEscapePressed(search)
Find("Button", "General"):Click()
local guild = Find("Button", "Guild")
assert(inline:IsShown() and inline.point[3]==-62)
guild:Click()
assert(not inline:IsShown())
assert(not guild.enabled and Find("FontString", "Guild Info"):IsShown())
assert(guild.point[2] + guild:GetWidth() <= canvas:GetWidth())
local login, loot = Find("CheckButton", "Show guild overview at login"),
    Find("CheckButton", "Show guild loot suggestions in item tooltips")
local autofill = Find("CheckButton", "Fill mail recipient from guild loot suggestions")
local prefer = Find("CheckButton", "Prefer my characters for mail")
assert(not login.checked and loot.checked and autofill.checked and prefer.checked and prefer.enabled)
prefer:Click()
assert(saved.guildMailPreferAlts == false and not prefer.checked)
autofill:Click()
assert(not prefer.enabled and not prefer.checked)
autofill:Click()
assert(prefer.enabled and not prefer.checked)
prefer:Click()
assert(saved.guildMailPreferAlts and prefer.checked)
login:Click()
loot:Click()
assert(not prefer.enabled and login.checked and not loot.checked and saved.guildLoginSummary and saved.guildLootTooltips == false and lootRefreshes == 1)
loot:Click()
assert(loot.checked and saved.guildLootTooltips and lootRefreshes == 2)
for label, mode in pairs({ ["Guild overview"] = "overview",
    ["Sharing permissions"] = "configuration" }) do
    Find("Button", label):Click()
    assert(guildWindow == mode and canvas:IsShown())
end
Find("CheckButton","Show vendor and auction values in Loot"):Click()
assert(saved.guildLootSaleValues)
local remember = Find("CheckButton","Remember shared guild profiles")
assert(remember.checked and Find("Button","Keep for 30 days").enabled)
remember:Click()
assert(not remember.checked and not Find("Button","Keep for 30 days").enabled and clears==1)
remember:Click()
Find("CheckButton","Pause profile sync"):Click()
assert(guildSettings.paused and not Find("Button","Sync now").enabled)
Find("CheckButton","Pause profile sync"):Click()
assert(Find("Button","Sync now").enabled)
local confirm
_G.StaticPopupDialogs={}
_G.StaticPopup_Show=function(key,_,_,accept) confirm=function() _G.StaticPopupDialogs[key].OnAccept(nil,accept) end end
Find("Button","Clear guild cache"):Click()
assert(clears==1)
confirm()
assert(clears==2)
Find("Button","Show relay options"):Click()
assert(not Find("CheckButton","Allow my unverified hints").enabled)
Find("CheckButton","Offer guild-wide sharing"):Click()
Find("CheckButton","Allow my unverified hints"):Click()
assert(not guildSettings.allowHints)
confirm()
assert(guildSettings.allowHints)
Find("Button","Hide relay options"):Click()
Find("Button","Keep for 30 days"):Click()
assert(guildSettings.days==90 and Find("Button","Keep for 90 days"):IsShown())
Find("Button","Show sync details"):Click()
assert(Find("FontString","Verified relay unavailable"):IsShown())
Find("Button","Hide sync details"):Click()
Find("Button","Copy sync report"):Click()
assert(Find("EditBox").text:find("cached characters"))
Find("Button","General"):Click()
assert(inline:IsShown())
assert(addon.SettingsPanel.Open("Guild") and not guild.enabled)
inGuild = false
addon.SettingsPanel.RefreshTab("Guild")
assert(not login.enabled and not login.checked)
inGuild = true
addon.SettingsPanel.RefreshTab("Guild")
assert(login.enabled and login.checked)
Find("Button", "General"):Click()
canvas:SetWidth(860)
canvas.scripts.OnSizeChanged(canvas)
assert(profiler:GetWidth() == social:GetWidth(), "Sidebar stays aligned after resize")
launcher.scripts.OnDragStart(launcher)
launcher.scripts.OnUpdate(launcher)
launcher.scripts.OnDragStop(launcher)
assert(math.abs(saved.minimapButtonAngle - 90) < .001 and not launcher.scripts.OnUpdate)
Find("CheckButton", "Flight masters"):Click()
assert(saved.flight and Find("CheckButton", "Flight masters").checked)
Find("CheckButton", "Show launcher"):Click()
assert(not launcher:IsShown() and guildLauncher:IsShown() and addon.SettingsPanel.Open())
Find("Button", "Tracker"):Click()
local range = Find("Button", "Range")
assert(range.menuArrow:IsShown() and range.menuArrow.texture == "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
range:Click()
assert(nesting and insideClick)
Find("Button", "Tools"):Click()
assert(Find("Button", "Appearance") == range and not range.menuArrow:IsShown(), "A reused action loses the dropdown arrow")

Find("Button", "Editor"):Click()
assert(canvas:IsShown() and editor:IsShown() and editor.parent.parent.parent.parent == canvas)
assert(editor.parent.height == 451 and not range.parent:IsShown())
Find("Button", "Advanced"):Click()
assert(not editor:IsShown(), "Selecting the profiler hides the embedded editor")
local start, stop = Find("Button", "Start capture"), Find("Button", "Stop")
local dashboard = start.parent
local send = Find("Button", "Share with guild")
local auto = Find("CheckButton", "Auto-reply to guild requests")
assert(Find("Button", "Request profile").enabled and auto.checked)
assert(Find("Button", "Request scan debug").enabled)
auto:SetChecked(false)
auto:Click()
assert(guildSettings.autoProfilerReplies == false)
auto:SetChecked(true)
auto:Click()
assert(guildSettings.autoProfilerReplies)
assert(not stop.enabled and not send.enabled and not Find("Button", "Guild reports (0)").enabled)
start:Click()
assert(not send.enabled)
assert(addon.Profiler.Snapshot().running and dashboard.scripts.OnUpdate)
local measured = addon.Profiler.Wrap("Redraw", function() now = now + .002 end)
measured()
now = 1
measured()
dashboard.scripts.OnUpdate(dashboard, .5)
assert(Find("FontString", "Redraw"))
assert(Find("FontString", "p100") and Find("FontString", "~p95"))
assert(Find("Line"):IsShown())
Find("Button", "Memory view"):Click()
assert(Find("FontString", "Growth") and Find("FontString", "Redraw"))
assert(addon.Profiler.Snapshot().memory and addon.Profiler.Snapshot().rows[1].calls == 2)
Find("Button", "Timing view"):Click()
stop:Click()
assert(not addon.Profiler.Snapshot().running and not dashboard.scripts.OnUpdate)
assert(send.enabled)
local packets = {}
engine.queue.Queue = function(_, _, body, valid, _, done)
    assert(valid())
    packets[#packets+1] = body
    done()
    return true
end
send:Click()
assert(#packets > 1)
local member = { name = "Guildie", identity = "Other" }
engine.members.Other = member
for _, packet in ipairs(packets) do addon.ProfilerShare.Receive(member, packet) end
send.parent.scripts.OnUpdate(nil, 1)
local originalMenu = MenuUtil.CreateContextMenu
MenuUtil.CreateContextMenu = function(owner, build)
    build(owner, { CreateTitle = Noop, CreateButton = function(_, label, open)
        assert(label:find("Guildie", 1, true))
        open()
    end })
end
Find("Button", "Guild reports (1)"):Click()
local shared = Find("EditBox")
assert(shared.text == addon.Profiler.Report() and shared.parent.parent:IsShown())
assert(shared.text:find("Redraw  x2  self",1,true) and shared.text:find("Redraw  x2  up",1,true))
engine.now = function() return 601 end
addon.ProfilerShare.Prune()
assert(shared.text == "" and not shared.parent.parent:IsShown())
MenuUtil.CreateContextMenu = originalMenu
Find("Button", "Copy report"):Click()
assert(Find("EditBox").text:find("Redraw", 1, true))
start:Click()
canvas:Hide()
assert(addon.Profiler.Snapshot().running and not dashboard.scripts.OnUpdate)
assert(addon.SettingsPanel.Open() and dashboard.scripts.OnUpdate)
Find("Button", "Reset"):Click()
assert(addon.Profiler.Snapshot().running and #addon.Profiler.Snapshot().rows == 0)
stop:Click()
Find("Button", "Memory view"):Click()
assert(Find("FontString", "Growth") and Find("FontString", "Drop calls"))
start:Click()
measured()
now = now + 1
measured()
dashboard.scripts.OnUpdate(dashboard, .5)
assert(addon.Profiler.Snapshot().memory and Find("FontString", "1 KiB"))
Find("Button", "Timing view"):Click()
assert(Find("FontString", "p100") and addon.Profiler.Snapshot().memory)
Find("Button", "Editor"):Click()
assert(editor:IsShown() and editorBuilds == 1 and not dashboard.scripts.OnUpdate)
canvas:Hide()
assert(not editor:IsShown())
assert(addon.SettingsPanel.Open() and editor:IsShown() and editorBuilds == 1)
print("Verified native Settings, movable launcher, the Guild tab, embedded panels, and live profiler dashboard")

do
    assert(loadfile("ActionLog.lua"))("QuestLoom", addon)
    addon.BankWindow = { Status = function() return "closed" end }
    date = os.date
    GetServerTime = function() return 1764520000 end
    local savedLog = {}
    local log = addon.ActionLog
    log.Init(savedLog)
    log.Record("ADDON_ACTION_BLOCKED", "QuestLoom", "OldAction()")
    log.Show()
    local clear, report = Find("Button", "Clear"), Find("EditBox")
    assert(clear:IsShown() and report.text:find("OldAction()", 1, true))
    clear:Click()
    assert(#savedLog.blockedUIActions == 0 and report.text == "No blocked UI actions recorded for QuestLoom on this character.")
    log.Init(savedLog)
    assert(not log.LatestAction())
    log.Record("ADDON_ACTION_FORBIDDEN", "QuestLoom", "NewAction()")
    log.Show()
    assert(#savedLog.blockedUIActions == 1 and report.text:find("NewAction()", 1, true))
    addon.Profiler.ShowReport()
    assert(not clear:IsShown() and not clear.scripts.OnClick and report.text:find("QuestLoom profiler", 1, true))
    print("Verified the clear button clears saved errors, refreshes the report, and stays scoped to errors")
end
