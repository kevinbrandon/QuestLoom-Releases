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

-- Cycling through Session only on the way to Retained must not publish a
-- temporary grant. Keep edits in the window until the player applies them.
local function Permissions(e,id,state,rows,controls)
    local settings, scan = e.settings, X.Scans()[id]
    local grants = settings.grants[id] or {}
    local outfit = Outfit(e,id)
    local draft = state.permissions
    if not draft or draft.engine ~= e or draft.subject ~= id then
        draft = {engine=e,subject=id,changes={}}
        state.permissions = draft
    end
    local changes, modes = draft.changes, {}
    local function Valid(key,edit)
        return edit.grant == (settings.grants[id] or {})[key] and
            (edit.mode ~= "U" or CanRelay(settings,key)) and
            (key ~= "outfit" or edit.mode == "P" or edit.outfit and edit.outfit == Outfit(e,id))
    end
    local function SavedMode(key)
        if key == "outfit" and grants[key] and (not outfit or grants[key].outfit ~= outfit) then return end
        return C.Audience(settings,id,key)
    end
    local function Stage(key,mode)
        if mode == SavedMode(key) or mode == "P" and not grants[key] then
            changes[key] = nil
        else
            changes[key] = {mode=mode,grant=grants[key],outfit=key == "outfit" and outfit}
        end
    end
    local function Apply()
        addon.GuildFinder.GuildRoster()
        if state.permissions ~= draft or state.subject ~= id or not Eligible(e,id) or not next(changes) then return end
        for key,edit in pairs(changes) do
            if not Valid(key,edit) then return end
        end
        local now = e.now()
        for key,edit in pairs(changes) do
            local mode = edit.mode
            local audience = mode == "P" and "Private" or mode == "U" and "Guild-wide" or "Direct"
            C.Set(settings,e.origin,id,key,audience,mode == "D",now,edit.outfit)
        end
        state.permissions = nil
        Refresh(e)
    end

    local all
    for _,key in ipairs(W.order) do
        if changes[key] and not Valid(key,changes[key]) then changes[key] = nil end
        local mode = changes[key] and changes[key].mode or SavedMode(key) or "P"
        modes[key] = mode
        if key ~= "compare" and (key ~= "outfit" or outfit) then
            if not all then all = mode elseif all ~= mode then all = "M" end
        end
    end
    -- Live comparisons never support retention, even when all other rows do.
    if modes.compare ~= (all == "D" and "S" or all) then all = "M" end
    local pending = count(changes)
    controls[#controls+1] = {label="Apply changes",selected=pending > 0,disabled=pending == 0,action=Apply,
        hint="Save these permissions for "..e.members[id].name..". Offline guildmates may miss withdrawals."}
    controls[#controls+1] = {label="Undo",disabled=pending == 0,action=function() state.permissions = nil end,
        hint="Discard all pending changes for this character."}

    local nextAll = NextMode(all)
    rows[#rows+1] = {key="all",title="All categories",heading=true,button=labels[all],buttonWidth=128,
        meta="Cycle, then Apply changes. Includes exact gear and any saved look.",wrap=true,
        hint="Next · "..labels[nextAll]..". Live checks are session only. Never enables forwarding.",
        action=function()
            for _,key in ipairs(W.order) do
                if key ~= "outfit" or outfit or nextAll == "P" then
                    Stage(key,key == "compare" and nextAll == "D" and "S" or nextAll)
                end
            end
        end}
    for _,key in ipairs(W.order) do
        local spec = W.sections[key]
        local section = scan and scan.scope == e.scope and scan.sections[key]
        local _,page = next(section or {})
        local info = key == "compare" and "Replies with the comparison only"
            or page and "Scanned "..present.Age(page.at) or "Unscanned · omitted"
        if page and page.at+(spec.short and W.day or 90*W.day)<=e.now() then info="Expired · rescan to share" end
        local nextMode = NextMode(modes[key],key)
        local hint = "Next · "..labels[nextMode]..". "
        if key ~= "compare" then
            hint = hint.."Guildmates may keep retained data for up to "..(spec.short and "one day." or "90 days.")
        end
        local row = present.Result(key,spec[1],info,function() Stage(key,nextMode) end,
            {button=labels[modes[key]],buttonWidth=128,hint=hint,buttonSelected=modes[key] ~= "P"})
        if key == "outfit" and not outfit and grants[key] then
            row.button = changes[key] and "Private" or "Withdraw"
            row.action = function()
                if changes[key] then changes[key] = nil else Stage(key,"P") end
            end
            row.hint = "Withdraw permission for the previous look."
        elseif key == "outfit" and not outfit then
            row.disabled = id ~= e.origin
            row.button = row.disabled and "Unavailable" or "Import set"
            row.action = addon.GuildOutfit.Open
            row.hint = "Save a look in Loot on this character before sharing it."
        end
        if changes[key] then row.meta,row.selected = "Pending · "..info,true end
        rows[#rows+1] = row
    end
    if settings.sendRelay and settings.allowHints then
        rows[#rows+1] = {title="Guild-wide hints",heading=true,wrap=true,
            meta="Allow guildmates to forward these summaries for seven days. Others cannot verify their origin."}
        for _,key in ipairs(W.order) do
            if CanRelay(settings,key) then
                local on = modes[key] == "U"
                rows[#rows+1] = present.Check("Forward "..W.sections[key][1],on,function()
                    Stage(key,on and "P" or "U")
                end, "Replaces direct sharing. Uncheck to make private.")
            end
        end
    end
    return pending
end

function View.Sharing(rows,state,controls)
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
    local choices = {}
    for id,m in pairs(e.members) do
        if m.current or m.alt then choices[#choices+1] = { label=m.name,value=id } end
    end
    table.sort(choices,function(a,b) return a.label < b.label end)
    local subject = state.subject or e.origin
    local member = e.members[subject]
    if not member or not (member.current or member.alt) then subject,member = e.origin,e.members[e.origin] end
    if not member then return end
    state.subject = subject
    local preview = state.panel == "Audience preview"
    local help = subject == e.origin and "Choose what online guildmates can see."
        or "Sharing this alt links it to "..e.members[e.origin].name.."."
    local characterRow = {key="subject",title=member.name,button="Choose character",meta=help,wrap=true,
        hint="Apply your changes before switching characters.",action=function()
            ui.Picker("Your guild characters",choices,function(id)
                if id ~= subject then state.subject,state.permissions,state.anchor = id,nil,{} end
            end)
        end}
    rows[#rows+1] = characterRow
    if not preview then
        local pending = Permissions(e,subject,state,rows,controls)
        if pending > 0 then characterRow.meta = pending.." pending · Apply before switching characters." end
        rows[#rows+1] = present.Action("Withdraw character",function()
            ui.Confirm("Withdraw "..member.name.."?", "Offline copies may remain until the next sync or expiry.", "Withdraw",function()
                if not Eligible(e,subject) then return end
                state.permissions = nil
                for key in pairs(settings.grants[subject] or {}) do C.Set(settings,e.origin,subject,key,"Private",false,e.now()) end
                Refresh(e)
            end)
        end,nil,not settings.grants[subject])
        rows[#rows+1] = present.Action("Withdraw all shared characters",function()
            ui.Confirm("Withdraw all shared characters?", "This stops profile transfers from this character. Live profile choices stay unchanged. Offline copies can remain until expiry.", "Withdraw all",function()
                if e~=X.Current() then return end
                state.permissions = nil
                for id,list in pairs(settings.grants) do
                    for key in pairs(list) do C.Set(settings,e.origin,id,key,"Private",false,e.now()) end
                end
                Refresh(e)
            end)
        end,nil,not next(settings.grants))
        return
    end
    local pending = state.permissions and state.permissions.subject == subject and next(state.permissions.changes)
    rows[#rows+1] = {heading=true,title="Audience preview",wrap=true,meta=pending
        and "Showing applied permissions. Return to Character data to apply your edits."
        or "Live profile choices are independent of these permissions."}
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
    if not next(shared) then rows[#rows+1] = {title="No profile sections ready to send"} end
    rows[#rows+1] = present.Action("Sync settings",function() ui.Open("Settings") end,"Manage retention, relay and diagnostics.")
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

function View.Settings(rows,state)
    local e = X.Current()
    if not e then return end
    local s = e.settings
    local function Set(key,value)
        s[key] = value
        if key == "remember" and not value then
            s.forward,s.accept = false,false
            e.cache.Forget()
        end
        if key == "sendRelay" or key == "allowHints" then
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
        rows[#rows+1] = present.Check(label,s[key],function()
            if not s[key] and (key == "allowHints" or key == "hints" or key == "forward") then
                ui.Confirm(label, "Guildmates can pass on eligible summaries. Identity and consent cannot be independently verified on first contact. Copies may survive a withdrawal.", "Enable",function() Set(key,true) end)
            else Set(key,not s[key]) end
        end,help,disabled)
    end
    rows[#rows+1] = { heading=true,title="Local storage and privacy" }
    rows[#rows+1] = present.Check("Remember shared guild profiles",s.remember ~= false,function()
        Set("remember",s.remember == false)
    end,"Only sections the sender allows you to keep. Turning this off clears received profiles and stops relay.")
    rows[#rows+1] = present.Action("Keep for "..(s.days or 30).." days",function()
        ui.Picker("Maximum age from scan",{{label="7 days",value=7},{label="30 days",value=30},{label="90 days",value=90}},function(days)
            s.days,e.cache.store.settings.days = days,days
            e.cache.Maintain(1001)
        end)
    end,"Temporary requests and active quests expire within a day.",s.remember == false)
    Check("paused","Pause profile sync","Live profile controls remain separate.")
    rows[#rows+1] = present.Action("Clear guild cache",function()
        ui.Confirm("Clear guild cache?", "Authorized profiles can return on a future sync. To prevent this, pause sync or ignore a character.", "Clear",function()
            e.cache.Forget()
            e.Reset()
            Refresh(e)
        end)
    end)
    rows[#rows+1] = {heading=true,title="Experimental relay",button=state.relay and "Hide options" or "Show options",
        action=function() state.relay = not state.relay end,meta="Verified relay unavailable. Only low-risk hints are supported. No delivery guarantee.",wrap=true}
    if state.relay then
        Check("sendRelay","Offer guild-wide sharing","Enable hints below, then choose each category in Sharing. Turning this off withdraws guild-wide grants.")
        Check("allowHints","Allow my unverified hints","Permits guild-wide choices for eligible summaries.",not s.sendRelay)
        Check("forward","Relay for guildmates","Requires local retention.",s.remember == false)
        Check("accept","Accept indirect profiles","Requires local retention.",s.remember == false)
        Check("hints","Show unverified hints","Planning only. Confirm with the owner.",not s.accept)
        Check("pauseRelay","Pause relay","Keep direct profiles and personal scans.")
    end
    rows[#rows+1] = present.Action("Sync now",function() e.queue.blocked = nil e.Reset() X.Mark("all") Refresh(e) end,
        "Rediscover peers. Transfers follow the same bandwidth limits.",s.paused)
    local report = View.Report(e)
    rows[#rows+1] = {heading=true,title=report[1],meta=report[2],button=state.report and "Hide details" or "Show details",
        action=function() state.report = not state.report end}
    if state.report then
        for i=3,#report do rows[#rows+1] = {title=report[i],wrap=true} end
    end
    rows[#rows+1] = present.Action("Copy report",function() ui.Copy("Redacted sync report",table.concat(report,"\n")) end)
end
