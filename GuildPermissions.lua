local _, addon = ...
local View, X, W, C = {},addon.GuildExchange,addon.GuildWire,addon.GuildConsent
addon.GuildPermissions = View
local ui,present = addon.GuildWorkspace,addon.GuildPresentation
local count = addon.GuildCache.Count

local function Refresh(e)
    if e ~= X.Current() then return end
    X.Scan()
    if addon.GuildLootView then addon.GuildLootView.RosterChanged() end
    ui.Refresh()
end

local labels = {
    P="Private", S="Session only", D="Retained", U="Guild-wide", G="Verified only", M="Mixed",
}

local function NextMode(mode, key)
    if mode == "P" or mode == "M" then return "S" end
    if mode == "S" and key ~= "compare" then return "D" end
    return "P"
end

local function Outfit(e,id)
    local scan = X.Scans()[id]
    local page = scan and scan.scope == e.scope and scan.sections.outfit and scan.sections.outfit[1]
    local now = e.now()
    if page and now and page.at + 90*W.day > now then return W.Outfit(page.raw) end
end

local function Eligible(e,id)
    local member = e.members[id]
    return e == X.Current() and e.now() and e.members[e.origin] and e.members[e.origin].current
        and member and (member.current or member.alt)
end

-- The Dressing Room has its own explicit sharing action for one saved look.
function View.Outfit(e)
    if not e or not Eligible(e,e.origin) then return end
    local id, raw = e.origin, Outfit(e,e.origin)
    local function Change(value)
        if not Eligible(e,id) or value ~= "P" and (not raw or raw ~= Outfit(e,id)) then return end
        C.Set(e.settings,id,id,"outfit",value == "P" and "Private" or "Direct",value == "D",e.now(),raw)
        Refresh(e)
    end
    local choices = {{label="Private · withdraw",value="P"}}
    if raw then
        choices[2] = {label="Direct · session only",value="S"}
        choices[3] = {label="Direct · allow retention",value="D"}
    else
        choices[2] = {label="Import a set in Loot",value="import"}
    end
    ui.Picker(W.sections.outfit[1],choices,function(value)
        if value == "import" then addon.GuildOutfit.Open() return end
        if value == "P" then Change(value) return end
        local text = "Online guildmates receive this look."
        if value == "D" then text = text.." They may keep it for up to 90 days." end
        ui.Confirm("Share Dressing Room set?",text.." Offline players can miss withdrawals. Modified clients may keep copies.",
            "Allow sharing",function() Change(value) end)
    end)
end

local function CanRelay(settings,key)
    local spec = W.sections[key]
    return settings.sendRelay and settings.allowHints and spec.low and not spec.direct
end

local function Permissions(e,id,state,rows)
    local settings, scan = e.settings, X.Scans()[id]
    local grants = {}
    for key,choice in pairs(C.Choices(settings)[id] or {}) do grants[key] = choice end
    local outfit = Outfit(e,id)
    local class = e.members[id] and e.members[id].classID
    local training = class == 3 or class == 9 or grants.training or scan and scan.sections.training
    local modes = {}
    local function SavedMode(key)
        if key == "outfit" and grants[key] and (not outfit or grants[key].outfit ~= outfit) then return end
        local choice = grants[key]
        if choice and choice.mode == "Direct" then return choice.retain and "D" or "S" end
        if choice and choice.mode == "Guild-wide" then return "U" end
    end
    local function Save(key,mode)
        addon.GuildFinder.GuildRoster()
        if state.subject ~= id or not Eligible(e,id) or mode=="U" and not CanRelay(settings,key) then return end
        local changes = {}
        local current = C.Choices(settings)[id] or {}
        for _,name in ipairs(W.order) do
            if (not key or key==name) and (name~="outfit" or outfit or mode=="P")
                and (name~="training" or training or mode=="P") then
                local target = name=="compare" and mode=="D" and "S" or mode
                if current[name]~=grants[name] or name=="outfit" and outfit~=Outfit(e,id) then return end
                if target~=modes[name] or target=="P" and current[name] then changes[name]=target end
            end
        end
        if not next(changes) then
            -- A yet-to-log-in alt has no grants to revoke. An explicit Private
            -- choice still needs to prevent defaults on its first login.
            if mode=="P" and not next(current) and C.Unconfigured(settings,id) then
                C.Withdraw(settings,e.origin,id,e.now())
                Refresh(e)
            end
            return
        end
        local now = e.now()
        for name,target in pairs(changes) do
            local audience = target=="P" and "Private" or target=="U" and "Guild-wide" or "Direct"
            C.Set(settings,e.origin,id,name,audience,target=="D",now,outfit)
        end
        C.Settle(settings,id,changes,function() Refresh(e) end)
        Refresh(e)
    end

    local all
    for _,key in ipairs(W.order) do
        local mode = SavedMode(key) or "P"
        modes[key] = mode
        if key ~= "compare" and (key ~= "outfit" or outfit) and (key ~= "training" or training) then
            if not all then all = mode elseif all ~= mode then all = "M" end
        end
    end
    -- Live comparisons never support retention, even when all other rows do.
    if modes.compare ~= (all == "D" and "S" or all) then all = "M" end
    local unlinked = {}
    for key,choice in pairs(grants) do
        if choice.mode == "Direct" and not (settings.grants[id] or {})[key] and SavedMode(key) then
            unlinked[key] = choice
        end
    end
    if next(unlinked) then
        local sender = e.members[e.origin].name
        rows[#rows+1] = present.Action("Share from here",function()
            ui.Confirm("Link "..e.members[id].name.." to "..sender.."?",
                "Send the saved direct categories from "..sender..". Guildmates can see the link and keep retained data.",
                "Link and share",function()
                    addon.GuildFinder.GuildRoster()
                    if state.subject ~= id or not Eligible(e,id) then return end
                    for key,choice in pairs(unlinked) do
                        if (C.Choices(settings)[id] or {})[key] ~= choice or
                            key == "outfit" and choice.outfit ~= Outfit(e,id) then return end
                    end
                    for key in pairs(unlinked) do C.Link(settings,e.origin,id,key,e.now()) end
                    Refresh(e)
                end)
        end,"Saved categories awaiting a link to "..sender.." · "..count(unlinked))
    end

    local function Cycle(key,mode)
        -- Let a session-only choice go straight to Private without passing
        -- through Retained, even when the player is clicking slowly.
        if _G.IsShiftKeyDown and _G.IsShiftKeyDown() then mode="P" end
        Save(key,mode)
    end
    local nextAll = NextMode(all)
    rows[#rows+1] = {key="all",title="All categories",heading=true,button=labels[all],buttonWidth=128,
        meta="Saves automatically. Guildmates can keep retained data for up to 90 days.",wrap=true,
        hint="Next · "..labels[nextAll]..". Includes exact gear and any saved look. Shift-click for Private. Live checks are session only.",
        action=function() Cycle(nil,nextAll) end}
    for _,key in ipairs(W.order) do
        local spec = W.sections[key]
        local section = scan and scan.scope == e.scope and scan.sections[key]
        local _,page = next(section or {})
        local info = key == "compare" and "Replies with the comparison only"
            or page and "Scanned "..present.Age(page.at) or "Unscanned · omitted"
        if unlinked[key] then info = "Saved · not shared from this character"
        elseif modes[key]=="U" and not CanRelay(settings,key) then
            info = "Saved · forwarding inactive on this character"
        end
        if page and page.at+(spec.short and W.day or 90*W.day)<=e.now() then info="Expired · rescan to share" end
        local nextMode = NextMode(modes[key],key)
        local hint = "Next · "..labels[nextMode]..". Shift-click for Private. "
        if key ~= "compare" then
            hint = hint.."Guildmates may keep retained data for up to "..(spec.short and "one day." or "90 days.")
        end
        local row = present.Result(key,spec[1],info,function() Cycle(key,nextMode) end,
            {button=labels[modes[key]],buttonWidth=128,hint=hint,buttonSelected=modes[key] ~= "P"})
        if key == "outfit" and not outfit and grants[key] then
            row.button = "Withdraw"
            row.action = function() Save(key,"P") end
            row.hint = "Withdraw permission for the previous look."
        elseif key == "outfit" and not outfit then
            row.disabled = id ~= e.origin
            row.button = row.disabled and "Unavailable" or "Import set"
            row.action = addon.GuildOutfit.Open
            row.hint = "Save a look in Loot on this character before sharing it."
        end
        if key ~= "training" or training then rows[#rows+1] = row end
    end
    if settings.sendRelay and settings.allowHints then
        rows[#rows+1] = {title="Guild-wide hints",heading=true,wrap=true,
            meta="Allow guildmates to forward these summaries for seven days. Others cannot verify their origin."}
        for _,key in ipairs(W.order) do
            if CanRelay(settings,key) then
                local on = modes[key] == "U"
                rows[#rows+1] = present.Check("Forward "..W.sections[key][1],on,function()
                    Save(key,on and "P" or "U")
                end, "Replaces direct sharing. Uncheck to make private.")
            end
        end
    end
end

function View.Sharing(rows,state)
    -- Reconcile a roster event before reading the exchange, even when the
    -- player has never visited the character directory.
    addon.GuildFinder.GuildRoster()
    local e = X.Current()
    if not e or not e.members[e.origin] or not e.members[e.origin].current or not e.now() then
        local summary, request, identity = addon.GuildFinder.RosterStatus()
        local reason = X.WaitReason() or identity or "Waiting for WoW to identify your character."
        rows[#rows+1] = {title="Character sharing is waiting for roster verification",
            meta=reason,wrap=true,button="Retry",action=addon.GuildFinder.RetryRoster}
        rows[#rows+1] = {title=summary,meta=request,wrap=true,button="Copy report",action=function()
            local report = {"QuestLoom guild roster",summary,request or "No request yet",reason}
            if identity and identity ~= reason then report[#report+1] = identity end
            ui.Copy("Roster verification report",table.concat(report,"\n"))
        end}
        return
    end
    local settings = e.settings
    local applied = C.Choices(settings)
    local choices = {}
    for id,m in pairs(e.members) do
        if m.current or m.alt then
            choices[#choices+1] = { label=m.name,value=id,
                meta=applied[id] and "Sharing configured" or "Private" }
        end
    end
    table.sort(choices,function(a,b) return a.label < b.label end)
    local subject = state.subject or e.origin
    local member = e.members[subject]
    if not member or not (member.current or member.alt) then subject,member = e.origin,e.members[e.origin] end
    if not member then return end
    state.subject = subject
    local preview = state.panel == "Audience preview"
    local help = subject == e.origin and "These choices follow this character across your account in this guild."
        or "Changes follow this alt. Sharing here links it to "..e.members[e.origin].name.."."
    if subject ~= e.origin and C.Unconfigured(settings,subject) then
        help = "Defaults to Retained on login. Shift-click All categories to keep this alt private."
    end
    local characterRow = {key="subject",title=member.name,button="Choose character",meta=help,wrap=true,
        hint="Switch characters to review or edit their sharing choices.",action=function()
            ui.Picker("Your guild characters",choices,function(id)
                if id ~= subject then state.subject,state.anchor = id,{} end
            end)
        end}
    rows[#rows+1] = characterRow
    if not preview then
        Permissions(e,subject,state,rows)
        rows[#rows+1] = present.Action("Withdraw character",function()
            ui.Confirm("Withdraw "..member.name.."?", "Offline copies may remain until the next sync or expiry.", "Withdraw",function()
                if not Eligible(e,subject) then return end
                C.Withdraw(settings,e.origin,subject,e.now())
                Refresh(e)
            end)
        end,nil,not applied[subject])
        rows[#rows+1] = present.Action("Withdraw all shared characters",function()
            ui.Confirm("Withdraw all shared characters?", "Stop character data sharing for this guild across your account. Live profiles stay unchanged. Offline copies can remain until expiry.", "Withdraw all",function()
                if not Eligible(e,e.origin) then return end
                C.Withdraw(settings,e.origin,nil,e.now())
                Refresh(e)
            end)
        end,nil,not next(applied))
        return
    end
    rows[#rows+1] = {heading=true,title="Audience preview",wrap=true,
        meta="Live profile choices are independent of these permissions."}
    local shared = {}
    for _,r in pairs(e.inventory) do
        if r.subject == subject then shared[r.section] = r end
    end
    for _,key in ipairs(W.order) do
        local r = shared[key]
        if r then
            local audience = r.audience == "U" and "Guildmates may forward unverified hints for 7 days" or
                r.audience == "S" and "Online guildmates · session only" or "Online guildmates · retention allowed"
            rows[#rows+1] = {title=W.sections[key][1],meta=audience.." · "..present.Age(r.observedAt),wrap=true}
        end
    end
    if not next(shared) then rows[#rows+1] = {title="No profile sections ready to send",
        meta=applied[subject] and "Check scans and sender permissions under Character data." or nil} end
    rows[#rows+1] = present.Action("Sync settings",function()
        if addon.SettingsPanel.Open("Guild") then ui.Close() end
    end,"Open QuestLoom Config for retention, relay and diagnostics.")
end

function View.Report(e)
    local q,cache = e.queue,e.cache
    local direct,indirect,stale,missing = 0,0,0,0
    for _,set in pairs(cache.index) do
        for _,r in pairs(set) do
            if r.trust=="Direct" then direct=direct+1 else indirect=indirect+1 end
            if e.now()-r.observedAt >= 7*W.day then stale=stale+1 end
            if r.invalid then missing=missing+1 end
        end
    end
    local status = q.blocked and "Addon whispers unavailable · using roster and retained results" or
        e.settings.paused and "Sync paused" or e.scanError and "Local scan incomplete" or "Guild profile sync"
    return {
        status, ("%d peers · %d cached characters · %d pending"):format(count(e.peers),count(cache.index),e.Pending()),
        ("%d direct pages · %d indirect · %d stale · %d invalidated"):format(direct,indirect,stale,missing),
        ("%d KiB estimated · %d bytes sent · %d received"):format(math.ceil(cache.bytes/1024),q.sent,q.received),
        ("%d throttles · %d retries · %d invalid transfers"):format(q.throttles,q.retries,q.invalid+cache.invalid),
        "Last peer repair · "..(e.lastRepair and present.Age(e.lastRepair) or "None"),
        e.relay and ("Relay repairs completed · "..e.relay.repairs) or "Relay module disabled",
        "Verified relay unavailable",
    }
end

function View.Forget(rows,row)
    local e,id = X.Current(),row.identity
    if not e or not id or row.alt or row.localView then return end
    local owner = row.snapshot and row.snapshot.ownerKey
    local function Forget(all)
        ui.Confirm("Forget shared profiles?", "Ordinary clearing allows future authorized syncs. Personal scans stay intact.", "Forget",function()
            e.cache.Forget(id,all and owner)
            e.Reset()
            Refresh(e)
        end)
    end
    rows[#rows+1] = present.Action("Forget character",function() Forget(false) end)
    if owner then rows[#rows+1] = present.Action("Forget owner and alts",function() Forget(true) end) end
    rows[#rows+1] = present.Check("Ignore profile sync",e.settings.ignore[id],function()
        e.settings.ignore[id] = not e.settings.ignore[id] or nil
        e.cache.Forget(id,owner)
        e.Reset()
        Refresh(e)
    end)
end

-- Config can be opened without the guild window. Keep confirmations and
-- reports independent of its modal stack.
local function Confirm(text,accept)
    local key = "QUESTLOOM_GUILD_SETTING"
    _G.StaticPopupDialogs[key] = _G.StaticPopupDialogs[key] or {
        text="%s",button1=_G.ACCEPT,button2=_G.CANCEL,timeout=0,whileDead=true,hideOnEscape=true,
        OnAccept=function(_,action) action() addon.SettingsPanel.Refresh() end,
    }
    _G.StaticPopup_Show(key,text,nil,accept)
end

local expanded, details
function View.DescribeConfig(guild)
    addon.GuildFinder.GuildRoster()
    local e = X.Current()
    if not e or not Eligible(e,e.origin) then
        if addon.GuildFinder.GuildSettings() then
            guild:CreateTitle("Waiting for guild roster verification")
            guild:CreateButton("Retry roster check",addon.GuildFinder.RetryRoster)
        end
        return
    end
    local s = e.settings
    local function Set(key,value)
        if not Eligible(e,e.origin) then return end
        s[key] = value
        if key == "remember" and not value then
            s.forward,s.accept = false,false
            e.cache.Forget()
        end
        if not value and (key == "sendRelay" or key == "allowHints") then
            for subject,list in pairs(s.grants) do
                for name,g in pairs(list) do
                    if g.mode == "Guild-wide" then C.Set(s,e.origin,subject,name,"Private",false,e.now()) end
                end
            end
        end
        e.Reset()
        Refresh(e)
    end
    local function Check(key,label,help,disabled)
        local function Checked() return s[key] == true or key == "remember" and s[key] ~= false end
        local item = guild:CreateCheckbox(label,Checked,function()
            if not Checked() and (key=="allowHints" or key=="hints" or key=="forward") then
                Confirm(label.."? Guildmates can pass on eligible summaries. Identity and consent cannot be independently verified on first contact. Copies may survive a withdrawal.",function() Set(key,true) end)
            else Set(key,not Checked()) end
        end)
        item.hint = help
        if disabled then item:SetEnabled(function() return false end) end
    end
    guild:CreateDivider()
    guild:CreateTitle("Local storage and privacy")
    Check("remember","Remember shared guild profiles","Turning this off clears received profiles and stops relay.")
    local age = guild:CreateButton("Keep for "..(s.days or 30).." days",nil,function() return s.remember~=false end)
    for _,days in ipairs({7,30,90}) do
        age:CreateRadio(days.." days",function() return (s.days or 30)==days end,function()
            if not Eligible(e,e.origin) or s.remember==false then return end
            s.days,e.cache.store.settings.days = days,days
            e.cache.Maintain(1001)
        end)
    end
    Check("paused","Pause profile sync","Live profile controls remain separate.")
    guild:CreateButton("Clear guild cache",function()
        Confirm("Clear guild cache? Authorized profiles can return on a future sync. To prevent this, pause sync or ignore a character.",function()
            if not Eligible(e,e.origin) then return end
            e.cache.Forget()
            e.Reset()
            Refresh(e)
        end)
    end)
    guild:CreateDivider()
    guild:CreateTitle("Experimental relay")
    guild:CreateButton(expanded and "Hide relay options" or "Show relay options",function() expanded=not expanded end)
    if expanded then
        guild:CreateTitle("Verified relay unavailable. Only unverified hints are supported.")
        Check("sendRelay","Offer guild-wide sharing","Enable hints below, then choose each category in Sharing. Turning this off withdraws guild-wide grants.")
        Check("allowHints","Allow my unverified hints","Permits guild-wide choices for eligible summaries.",not s.sendRelay)
        Check("forward","Relay for guildmates","Requires local retention.",s.remember == false)
        Check("accept","Accept indirect profiles","Requires local retention.",s.remember == false)
        Check("hints","Show unverified hints","Planning only. Confirm with the owner.",not s.accept)
        Check("pauseRelay","Pause relay","Keep direct profiles and personal scans.")
    end
    guild:CreateDivider()
    local report = View.Report(e)
    guild:CreateTitle(report[1])
    guild:CreateTitle(report[2])
    guild:CreateButton("Sync now",function()
        if not Eligible(e,e.origin) or s.paused then return end
        e.queue.blocked = nil
        e.Reset()
        X.Mark("all")
        Refresh(e)
    end,function() return not s.paused end)
    guild:CreateButton(details and "Hide sync details" or "Show sync details",function() details=not details end)
    if details then
        for i=3,#report do guild:CreateTitle(report[i]) end
    end
    guild:CreateButton("Copy sync report",function()
        if Eligible(e,e.origin) then addon.ShowCopyableReport("Guild Info · Sync report",table.concat(View.Report(e),"\n"),nil,true) end
    end)
end
