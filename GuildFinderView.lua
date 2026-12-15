local _, addon = ...
local View = {}
addon.GuildFinderView = View

local finder = addon.GuildFinder
local WHITE = "Interface\\Buttons\\WHITE8X8"
local ROW_HEIGHT, PROFILE_TOP, SEARCH_TOP, LIST_TOP, FOOTER = 85, 100, 190, 224, 44
local frame, queued, page, hovered = nil, nil, 1, nil
local requestedQuests = {}
local Render

local function Text(parent, font, r, g, b)
    local line = parent:CreateFontString(nil, "OVERLAY", font)
    line:SetTextColor(r or .86, g or .87, b or .83)
    line:SetJustifyH("LEFT")
    return line
end

local function Button(parent, text, width, click)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", click)
    return button
end

local function Check(parent, text, click, tooltip)
    local button = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    button:SetSize(23, 23)
    button.label = Text(parent, "GameFontHighlightSmall")
    button.label:SetPoint("LEFT", button, "RIGHT", 3, 0)
    button.label:SetText(text)
    button:SetHitRectInsets(0, -button.label:GetStringWidth() - 4, 0, 0)
    button:SetScript("OnClick", function(self) click(not not self:GetChecked()) end)
    if tooltip then
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tooltip(), .9, .9, .86, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        button:SetScript("OnHide", function()
            if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
        end)
    end
    return button
end

local function SetCheck(button, checked, enabled)
    button:SetChecked(checked == true)
    button:SetEnabled(enabled == true)
    button.label:SetAlpha(enabled and 1 or .48)
end

local function CanWhisper(profile)
    return not profile.alt and (profile.live or profile.contactable) == true
end

local function Whisper(profile)
    if not CanWhisper(profile) then return end
    local chat = _G.ChatFrameUtil
    local box = chat and chat.GetActiveWindow and chat.GetActiveWindow()
    local text = box and box:GetText()
    if (issecretvalue and issecretvalue(text)) or (text and text ~= "") then
        print("QuestLoom · Finish your current chat draft first.")
        return
    end
    local tell = chat and chat.SendTell or _G.ChatFrame_SendTell
    if tell then pcall(tell, profile.name) end
end

local function AddGoalDetails(profile, own)
    if not profile.goals or #profile.goals == 0 then return end
    local heading = (own or profile.live) and "Quest goals" or "Last known quest goals"
    GameTooltip:AddLine(heading, 1, .83, .35)
    local api = C_QuestLog
    local title = api and api.GetTitleForQuestID
    for _, goal in ipairs(profile.goals) do
        local ok, name
        if title then ok, name = pcall(title, goal.id) end
        if not ok or (issecretvalue and issecretvalue(name)) or type(name) ~= "string" or name == "" then
            if api and api.RequestLoadQuestByID and not requestedQuests[goal.id] then
                requestedQuests[goal.id] = true
                pcall(api.RequestLoadQuestByID, goal.id)
            end
            name = "Quest " .. goal.id
        end
        GameTooltip:AddLine(name .. (goal.stage == "t" and " · Ready to turn in" or " · Objectives"), .86, .87, .83, true)
    end
end

local function MakeRow(index, own)
    local row = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    row:SetHeight(ROW_HEIGHT - 4)
    local y = own and -PROFILE_TOP or -LIST_TOP - ROW_HEIGHT * (index - 1)
    row:SetPoint("TOPLEFT", 15, y)
    row:SetPoint("TOPRIGHT", -15, y)
    row:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    row:SetBackdropColor(.12, .13, .13, 1)
    row.heading = Text(row, "GameFontNormal", 1, .83, .35)
    row.heading:SetPoint("TOPLEFT", 10, -8)
    row.heading:SetWordWrap(false)
    if own then
        row:SetBackdropBorderColor(.44, .37, .25, 1)
        row.heading:SetPoint("TOPRIGHT", -182, -8)
        row.shareStatus = Text(row, "GameFontHighlightSmall", .71, .79, .80)
        row.shareStatus:SetPoint("TOPRIGHT", -10, -9)
    else
        row:SetBackdropBorderColor(.24, .23, .19, 1)
        row.heading:SetPoint("TOPRIGHT", -96, -8)
        row.whisper = Button(row, "Whisper", 76, function() Whisper(row.profile) end)
        row.whisper:SetPoint("TOPRIGHT", -9, -5)
    end
    row.xpBar = CreateFrame("StatusBar", nil, row)
    row.xpBar:SetSize(162, 14)
    row.xpBar:SetPoint("TOPRIGHT", -10, -31)
    row.xpBar:SetStatusBarTexture(WHITE)
    row.xpBar:SetStatusBarColor(.25, .31, .68)
    row.xpBar:SetMinMaxValues(0, 100)
    local background = row.xpBar:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.055, .075, .095, 1)
    row.xp = Text(row.xpBar, "GameFontHighlightSmall")
    row.xp:SetPoint("CENTER")
    row.meta = Text(row, "GameFontHighlightSmall")
    row.meta:SetPoint("TOPLEFT", 10, -31)
    row.meta:SetPoint("TOPRIGHT", -182, -31)
    row.meta:SetWordWrap(false)
    row.skills = Text(row, "GameFontHighlightSmall", .71, .79, .80)
    row.skills:SetPoint("TOPLEFT", 10, -51)
    row.skills:SetPoint("TOPRIGHT", -10, -51)
    row.skills:SetMaxLines(2)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        local profile = self.profile
        if not profile then return end
        hovered = self
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(profile.name, 1, .83, .35)
        if profile.tag then GameTooltip:AddLine(profile.tag) end
        if profile.savedSkills then GameTooltip:AddLine("Last scanned professions", .71, .79, .80) end
        for _, skill in ipairs(profile.rosterSkills or profile.skills) do GameTooltip:AddLine(skill, .71, .79, .80) end
        AddGoalDetails(profile, own)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        if hovered == row then hovered = nil end
        if GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    end)
    row:SetScript("OnHide", row:GetScript("OnLeave"))
    return row
end

local function ProfileAge(age)
    if age < 60 then return "just now" end
    if age < 3600 then return ("%d min ago"):format(math.floor(age / 60)) end
    if age < 86400 then return ("%d hr ago"):format(math.floor(age / 3600)) end
    local days = math.floor(age / 86400)
    return days == 1 and "1 day ago" or ("%d days ago"):format(days)
end

local function DrawRow(row, profile, heading)
    row.profile = profile
    local account = heading and profile.tag and profile.tag .. "  ·  " or ""
    local prefix = row.shareStatus and "You  ·  " or profile.alt and "Your alt  ·  " or ""
    row.heading:SetText(prefix .. account .. profile.name)
    local status = profile.match
    if row.shareStatus then
        row.shareStatus:SetText(profile.shareStatus)
    elseif profile.fromRoster then
        local source = profile.online == true and "Guild roster · Online"
            or profile.online == false and "Guild roster · Offline" or "Guild roster"
        status = status and source .. "  ·  " .. status or source
    elseif not profile.live then
        local last = (profile.localSnapshot and "Last saved " or "Last shared ") .. ProfileAge(profile.age)
        status = status and last .. "  ·  " .. status or last
    elseif profile.looking and not status then status = "Looking for quest partners" end
    if profile.goals and #profile.goals > 0 then
        local count = #profile.goals == 1 and "1 quest goal" or ("%d quest goals"):format(#profile.goals)
        status = status and status .. "  ·  " .. count or count
    end
    row.meta:SetText("Level " .. profile.level .. "  ·  " .. profile.zone .. (status and "  ·  " .. status or ""))
    row.xpBar:SetValue(profile.percent or (profile.maximum == 0 and 100 or 0))
    row.xp:SetText(profile.xpText)
    local skills = profile.rosterSkills or profile.skills
    row.skills:SetText(#skills > 0 and table.concat(skills, "  ·  ") or "Professions unavailable")
    if row.whisper then row.whisper:SetEnabled(CanWhisper(profile)) end
    row:Show()
end

Render = function()
    if not frame or not frame:IsShown() then return end
    local profiles = finder.Profiles(frame.search:GetText(), frame.onlyLooking:GetChecked(), frame.onlyAlts:GetChecked())
    local guild, shared, account, seeking, sendStatus, linking = finder.Status()
    frame.guild:SetText(guild or "")
    SetCheck(frame.share, shared, guild ~= nil)
    SetCheck(frame.account, account, shared and finder.OwnBattleTag() ~= nil)
    SetCheck(frame.linkAlts, linking, account and finder.OwnBattleTag() ~= nil)
    SetCheck(frame.seeking, seeking, shared)
    frame.refresh:SetEnabled(guild ~= nil)
    local own = finder.OwnProfile()
    if own then DrawRow(frame.own, own, true) else frame.own:Hide() end
    local size = math.max(1, math.floor((frame:GetHeight() - LIST_TOP - FOOTER) / ROW_HEIGHT))
    local pages = math.max(1, math.ceil(#profiles / size))
    page = math.min(page, pages)
    local first = (page - 1) * size + 1
    local last = math.min(first + size - 1, #profiles)
    local accountKey
    for index = 1, last - first + 1 do
        local row = frame.rows[index] or MakeRow(index)
        local profile = profiles[first + index - 1]
        frame.rows[index] = row
        DrawRow(row, profile, profile.accountKey ~= accountKey)
        accountKey = profile.accountKey
    end
    for index = last - first + 2, #frame.rows do frame.rows[index]:Hide() end
    local message = not guild and "Join a guild to use Guild Match Maker."
        or frame.search:GetText() ~= "" and "No profiles match your search."
        or frame.onlyLooking:GetChecked() and "No guildmates are looking for quest partners."
        or frame.onlyAlts:GetChecked() and "No saved characters found on this guild's roster."
        or "Waiting for the WoW guild roster or QuestLoom profiles."
    frame.empty:SetText(#profiles == 0 and message or "")
    frame.count:SetText(sendStatus
        or (#profiles > 0 and ("%d–%d of %d characters"):format(first, last, #profiles) or ""))
    frame.prev:SetEnabled(page > 1)
    frame.next:SetEnabled(page < pages)
end

function View.Refresh()
    if queued or not frame or not frame:IsShown() then return end
    queued = true
    C_Timer.After(.15, function()
        queued = nil
        Render()
    end)
end

local function CreatePanel()
    frame = CreateFrame("Frame", "QuestLoomGuildFinder", UIParent, "BackdropTemplate")
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
    frame:SetScript("OnEvent", function(_, _, id, success)
        if issecretvalue and (issecretvalue(id) or issecretvalue(success)) then return end
        if not success or not requestedQuests[id] or not hovered then return end
        local row = hovered
        C_Timer.After(0, function()
            if hovered == row and frame:IsShown() and GameTooltip:IsOwned(row) then
                row:GetScript("OnEnter")(row)
            end
        end)
    end)
    frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    frame:SetBackdropColor(.075, .085, .087, .98)
    frame:SetBackdropBorderColor(.44, .37, .25, 1)
    frame:EnableMouse(true)
    frame:Hide()
    frame.rows = {}
    local title = Text(frame, "GameFontNormalLarge", 1, .83, .31)
    title:SetPoint("TOPLEFT", 16, -13)
    title:SetText("Guild Match Maker")
    frame.guild = Text(frame, "GameFontHighlight")
    frame.guild:SetPoint("TOPRIGHT", -35, -15)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -1)
    close:SetScript("OnClick", function() frame:Hide() end)

    frame.share = Check(frame, "Share my guild profile", finder.SetSharing, function()
        return "Share your character's XP, zone, level, and professions with your guild. "
            .. "QuestLoom remembers your last-known XP and any shared quest goals on this account."
    end)
    frame.share:SetPoint("TOPLEFT", 13, -40)
    frame.account = Check(frame, "Share my BattleTag", finder.SetAccountSharing, function()
        local tag = finder.OwnBattleTag()
        return tag and ("Share " .. tag .. " so guildmates can group your shared characters.") or "BattleTag unavailable."
    end)
    frame.account:SetPoint("TOPLEFT", 220, -40)
    frame.linkAlts = Check(frame, "Link my guild alts", finder.SetAltSharing, function()
        return "Link your guild alts to your BattleTag and share their saved XP and quest goals while you're online."
    end)
    frame.linkAlts:SetPoint("TOPLEFT", 426, -40)
    frame.seeking = Check(frame, "Looking for quest partners", finder.SetSeeking, function()
        return "Share a few of your active quest goals. Guildmates can see the last update after you log out."
    end)
    frame.seeking:SetPoint("TOPLEFT", 13, -68)
    frame.onlyLooking = Check(frame, "Show only quest partners", function(checked)
        if checked then frame.onlyAlts:SetChecked(false) end
        page = 1
        Render()
    end)
    frame.onlyLooking:SetPoint("TOPLEFT", 220, -68)
    frame.onlyAlts = Check(frame, "My guild alts", function(checked)
        if checked then frame.onlyLooking:SetChecked(false) end
        page = 1
        Render()
    end)
    frame.onlyAlts:SetPoint("TOPLEFT", 426, -68)
    frame.own = MakeRow(1, true)

    frame.search = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    frame.search:SetAutoFocus(false)
    frame.search:SetMaxLetters(90)
    frame.search:SetHeight(22)
    frame.search:SetPoint("TOPLEFT", 16, -SEARCH_TOP)
    frame.search:SetPoint("TOPRIGHT", -105, -SEARCH_TOP)
    if frame.search.Instructions then
        frame.search.Instructions:SetText("Search BattleTag, character, profession, zone, or XP")
    end
    frame.search:HookScript("OnTextChanged", function() page = 1 Render() end)
    frame.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    frame.refresh = Button(frame, "Refresh", 77, finder.Request)
    frame.refresh:SetPoint("TOPRIGHT", -16, -SEARCH_TOP)
    frame.empty = Text(frame, "GameFontHighlight")
    frame.empty:SetPoint("TOPLEFT", 16, -LIST_TOP - 13)
    frame.empty:SetPoint("TOPRIGHT", -16, -LIST_TOP - 13)

    frame.count = Text(frame, "GameFontHighlightSmall")
    frame.count:SetPoint("BOTTOMLEFT", 16, 16)
    frame.next = Button(frame, "Next", 67, function() page = page + 1 Render() end)
    frame.next:SetPoint("BOTTOMRIGHT", -16, 10)
    frame.prev = Button(frame, "Previous", 77, function() page = page - 1 Render() end)
    frame.prev:SetPoint("RIGHT", frame.next, "LEFT", -5, 0)
    frame:SetScript("OnHide", function()
        frame.search:ClearFocus()
        finder.SetWatching(false)
    end)
end

function View.Show()
    if not frame then CreatePanel() end
    frame:SetSize(math.min(780, UIParent:GetWidth() - 30), math.min(705, UIParent:GetHeight() - 30))
    finder.SetWatching(true)
    frame:Show()
    finder.Request()
    Render()
end
