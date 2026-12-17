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

local function Change(e,subject,key,mode,retain,outfit)
    local m = e.members[subject]
    if e ~= X.Current() or not m or not (m.current or m.alt) then return end
    C.Set(e.settings,e.origin,subject,key,mode,retain,e.now(),outfit)
    Refresh(e)
end
local function Permission(e,id,key)
    local settings,spec = e.settings,W.sections[key]
    local scan = X.Scans()[id]
    local page = scan and scan.scope == e.scope and scan.sections.outfit and scan.sections.outfit[1]
    local outfit = key == "outfit" and page and W.Outfit(page.raw)
    local choices = {{label="Private · withdraw",value="P"},{label="Direct · session only",value="S"}}
    if key ~= "compare" then
        choices[#choices+1] = {label="Direct · allow retention",value="D"}
        if not spec.direct and settings.sendRelay and spec.low and settings.allowHints then
            choices[#choices+1] = {label="Guild-wide · unverified hints",value="U"}
        end
    end
    if key == "outfit" and (not outfit or not e.now() or page.at + 90*W.day <= e.now()) then
        choices = {choices[1]}
        if id == e.origin then choices[2] = {label="Import a set in Loot",value="import"} end
    end
    ui.Picker(spec[1],choices,function(value)
        if value == "import" then addon.GuildOutfit.Open() return end
        if value == "P" then Change(e,id,key,"Private") return end
        local text = "Online guildmates receive this section and the link to your current character."
        if value ~= "S" then
            text = text.." They may keep it for up to "..(spec.short and "one day." or "90 days.")
        end
        if value == "U" then text = text.." Guildmates can forward this summary for seven days. Other players cannot verify its origin." end
        ui.Confirm("Share "..spec[1].."?",text.." Offline players can miss withdrawals. Modified clients may keep copies.",
            "Allow sharing",function() Change(e,id,key,value=="U" and "Guild-wide" or "Direct",value=="D",outfit) end)
    end)
end

function View.Outfit(e)
    if e and e == X.Current() then Permission(e,e.origin,"outfit") end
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
    local choices = {}
    for id,m in pairs(e.members) do
        if m.current or m.alt then choices[#choices+1] = { label=m.name,value=id } end
    end
    table.sort(choices,function(a,b) return a.label < b.label end)
    local subject = state.subject or e.origin
    local member = e.members[subject]
    if not member or not (member.current or member.alt) then subject,member = e.origin,e.members[e.origin] end
    if not member then return end
    local scan = X.Scans()[subject]
    local preview = state.panel == "Audience preview"
    rows[#rows+1] = { heading=true,title="Shared characters",meta="Choosing a category for an alt also links it to this character.",wrap=true }
    rows[#rows+1] = { title=member.name,button="Choose character",action=function()
        ui.Picker("Your guild characters",choices,function(id) state.subject = id end)
    end }
    if not preview then
        rows[#rows+1] = { heading=true,title="Data permissions",meta="Select a category to change its audience. Choose Private to withdraw it.",wrap=true }
        for _,key in ipairs(W.order) do
            local spec,grants = W.sections[key],settings.grants[subject] or {}
            local section = scan and scan.scope == e.scope and scan.sections[key]
            local _,page = next(section or {})
            local audience = C.Audience(settings,subject,key)
            if key == "outfit" and audience and (not page or grants[key].outfit ~= page.raw) then audience = nil end
            local label = audience == "U" and "Guild-wide" or audience == "G" and "Verified only" or
                audience == "D" and "Direct · retained" or audience == "S" and "Direct · session" or "Private"
            local hint = key == "compare" and "Replies with the comparison only" or page and "Scanned "..present.Age(page.at) or "Unscanned · omitted"
            if page and page.at+(spec.short and W.day or 90*W.day)<=e.now() then hint="Expired · rescan to share" end
            rows[#rows+1] = present.Result(key,spec[1],hint,function() Permission(e,subject,key) end,
                { right=label,selected=grants[key] and audience ~= nil })
        end
        rows[#rows+1] = present.Action("Withdraw character",function()
            ui.Confirm("Withdraw "..member.name.."?", "Offline copies may remain until the next sync or expiry.", "Withdraw",function()
                for key in pairs(settings.grants[subject] or {}) do C.Set(settings,e.origin,subject,key,"Private",false,e.now()) end
                Refresh(e)
            end)
        end,nil,not settings.grants[subject])
        rows[#rows+1] = present.Action("Withdraw all shared characters",function()
            ui.Confirm("Withdraw all shared characters?", "This stops profile transfers from this character. Live profile choices stay unchanged. Offline copies can remain until expiry.", "Withdraw all",function()
                if e~=X.Current() then return end
                for id,list in pairs(settings.grants) do
                    for key in pairs(list) do C.Set(settings,e.origin,id,key,"Private",false,e.now()) end
                end
                Refresh(e)
            end)
        end,nil,not next(settings.grants))
        return
    end
    rows[#rows+1] = { heading=true,title="Audience preview",meta="Live profile choices are independent of these permissions.",wrap=true }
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
