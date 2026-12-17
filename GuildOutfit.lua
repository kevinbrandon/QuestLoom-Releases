local _, addon = ...
local Outfit = {}
addon.GuildOutfit = Outfit
local ui, present, W = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildWire
local X, consent = addon.GuildExchange, addon.GuildConsent
local prefix = "/customset v1 "

function Outfit.Parse(text)
    if not ui.Plain(text,"string") or #text > 230 or text:find("%c") then return end
    return W.Outfit(text:match("^ */customset +v1 +([0-9,%-]+) *$"))
end

local function Available()
    if not InCombatLockdown or not InCombatLockdown() then return true end
    ui.Popup("Dressing Room", {{title="Finish combat before opening a preview."}})
end

function Outfit.Preview(raw)
    if not W.Outfit(raw) or not Available() then return end
    -- Only call the registered handler for the known command on a player
    -- click. A shared payload never goes through the chat parser.
    local handler = _G.SlashCmdList and _G.SlashCmdList.CUSTOMSET
    if _G.SLASH_CUSTOMSET1 == "/customset" and type(handler) == "function" then
        local ok, result = pcall(handler, "v1 "..raw)
        if ok and result ~= false then ui.Suspend() return true end
    end
    ui.Copy("Copy and paste into WoW chat to preview", prefix..raw)
end

local function OpenRoom()
    if not Available() then return end
    local dress = _G.DressUpItemLink or _G.DressUpLink
    if dress and _G.GetInventoryItemLink then
        for _, slot in ipairs({5,3,7,8,16,1,10,15,6,9,17,18}) do
            local ok, link = pcall(_G.GetInventoryItemLink,"player",slot)
            if ok and ui.Plain(link,"string") and link:find("item:%d+") then
                local opened, result = pcall(dress,link)
                if opened and result ~= false then ui.Suspend() return end
            end
        end
    end
    ui.Popup("Dressing Room", {{title="Ctrl-click an equipped item to open the Dressing Room.",
        meta="Use Reset, then Link Custom Set and Copy to Clipboard.",wrap=true}})
end

local function Actions(rows,raw)
    rows[#rows+1] = present.Action("Preview set",function() Outfit.Preview(raw) end,
        "Opens on your character. No items are equipped.")
    rows[#rows+1] = present.Action("Copy set",function() ui.Copy("Copy Dressing Room set",prefix..raw) end)
end

function Outfit.Open()
    local state = ui.State("Loot")
    state.tab,state.selected,state.anchor = "outfit",nil,{}
    ui.Open("Loot")
end

local function Save(state,settings,raw)
    if not settings or settings ~= addon.GuildFinder.GuildSettings() or raw and not W.Outfit(raw) then return end
    local now = addon.GuildProfile.ServerTime()
    if not now then state.error = "Waiting for server time. Try again." return end
    local _, id = addon.CharacterStorage.Current()
    local e = X.Current()
    if not id or e and id ~= e.origin then state.error = "Waiting for your character. Try again." return end
    if settings.grants and settings.grants[id] and settings.grants[id].outfit then
        consent.Set(settings,id,id,"outfit","Private",false,now)
    end
    settings.outfit = raw and {raw=raw,at=now} or nil
    if raw then state.draft = nil end
    state.error,state.anchor = nil,{}
    X.Mark("outfit")
    X.Scan()
end

function Outfit.Page(state,controls)
    local settings = addon.GuildFinder.GuildSettings()
    local saved = settings and settings.outfit
    local code = type(saved) == "table" and type(saved.at) == "number" and W.Outfit(saved.raw)
    local rows = {
        {title="Share an appearance",heading=true,meta="A snapshot of your look. Gear scores and exact item links have separate permissions.",wrap=true},
        present.Action("View character",function()
            if Available() then ui.PreviewUnit("Your character","player") end
        end,"Rotate your current character in this window."),
        present.Action("Open Dressing Room",OpenRoom,"Use Reset for your current outfit, then Link Custom Set and Copy to Clipboard."),
        present.Action("Paste custom set",function()
            ui.EditText("Paste the /customset v1 command","","Review set",function(text)
                local raw = Outfit.Parse(text)
                state.draft,state.error,state.anchor = raw,nil,{}
                if not raw then state.error = "Paste one complete /customset v1 command with all 18 values." end
            end)
        end,"Paste the command here to review it privately."),
    }
    if state.error then rows[#rows+1] = {title=state.error,wrap=true,color={1,.55,.35}} end
    if state.draft then
        local draft = state.draft
        rows[#rows+1] = {title="Imported set",right="Private draft",heading=true}
        Actions(rows,draft)
        rows[#rows+1] = present.Action("Save privately",function()
            if code then
                ui.Confirm("Replace saved set?", "This withdraws the previous set from this character. Guildmates may keep earlier copies.",
                    "Replace",function() Save(state,settings,draft) end)
            else Save(state,settings,draft) end
        end,settings and "Save for this character and guild. Share separately below." or "Join a guild to save a set.",not settings)
        rows[#rows+1] = present.Action("Discard draft",function() state.draft=nil end)
    end
    if code then
        local e = X.Current()
        local scan = e and X.Scans()[e.origin]
        local page = scan and scan.scope == e.scope and scan.sections.outfit and scan.sections.outfit[1]
        local now = e and e.now()
        local ready = now and e.members[e.origin] and page and page.raw == code and page.at + 90*W.day > now
        local grant = e and e.settings.grants[e.origin] and e.settings.grants[e.origin].outfit
        local audience = ready and grant and grant.outfit == code and consent.Audience(settings,e.origin,"outfit")
        rows[#rows+1] = {title="Saved set",heading=true,meta=present.Age(saved.at),
            right=audience == "S" and "Direct · session" or audience == "D" and "Direct · retained" or "Private"}
        Actions(rows,code)
        rows[#rows+1] = present.Action("Set sharing",function() addon.GuildPermissions.Outfit(e) end,
            ready and "Choose who can receive this set or withdraw it." or
            (not e and "Waiting for your guild roster." or "Import a fresh set to enable sharing."),not ready and not grant)
        rows[#rows+1] = present.Action("Remove set",function()
            ui.Confirm("Remove saved set?", "This withdraws it from this character. Earlier copies may remain.",
                "Remove",function() Save(state,settings,nil) end)
        end)
    end
    return {title="Dressing Room",controls=controls,rows=rows}
end

function Outfit.Character(rows,row)
    local snapshot = row.snapshot
    local unit = row.localView and "player" or ui.VisibleUnit(row.identity)
    if unit then
        rows[#rows+1] = present.Action("View character",function()
            if Available() then ui.PreviewUnit(row.name,unit,row.identity) end
        end)
    end
    if row.localView then rows[#rows+1] = present.Action("Dressing Room",Outfit.Open) return end
    if not snapshot or snapshot.unverified then return end
    if W.Outfit(snapshot.outfit) then
        rows[#rows+1] = {title="Dressing Room set",heading=true,meta=present.Age(snapshot.times.outfit)}
        Actions(rows,snapshot.outfit)
    end
    for group=1,2 do
        local exact = snapshot.exact and snapshot.exact[group]
        if exact then
            local links = {}
            -- Only slots with visible appearances belong in the model.
            for _,index in ipairs({1,3,4,5,6,7,8,9,14,15,16,17}) do
                local link = exact.value[index]
                if type(link)=="string" and link:match("^item:%d+[:%d%-]*$") then links[#links+1]=link end
            end
            if #links > 0 then
                local label = group == 1 and (snapshot.active == 0 and "Try gear" or "Try primary gear") or "Try secondary gear"
                rows[#rows+1] = present.Action(label,function()
                    if Available() then ui.PreviewUnit(row.name.." · Shared gear on you","player",nil,links) end
                end,present.Age(exact.at).." · Known items over your outfit")
            end
        end
    end
end
