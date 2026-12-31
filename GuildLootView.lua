local _, addon = ...
local View = {}
addon.GuildLootView = View
local ui, gear, present = addon.GuildWorkspace, addon.GuildGear, addon.GuildPresentation
local settings, tooltipRows, tooltipJob, registered
local materialCache, supplyOwner, altSupplies
local tooltipCache, tooltipKeys = {}, {}
local MAX_RECIPE_NAMES, CAN_LEARN = 5, "Can learn now"
local waypointMatches, waypointRefresh = {}
local labels = { clear = "Clear score upgrade", possible = "Possible upgrade", none = "No score gain", review = "Needs review" }
local Plain = ui.Plain

local function Bags()
    local rows = {}
    local api = C_Container
    if not (api and api.GetContainerNumSlots and api.GetContainerItemInfo) then return rows end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = api.GetContainerNumSlots(bag)
        for slot = 1, Plain(slots, "number") and slots or 0 do
            local item = api.GetContainerItemInfo(bag, slot)
            if Plain(item, "table") and (not _G.issecrettable or not _G.issecrettable(item)) and gear.ItemID(item.hyperlink) then
                rows[#rows + 1] = { link = item.hyperlink, bound = Plain(item.isBound, "boolean") and item.isBound == true or nil,
                    unbound = Plain(item.isBound, "boolean") and item.isBound == false,
                    name = Plain(item.itemName, "string") and item.itemName or present.Item(gear.ItemID(item.hyperlink)),
                    icon = Plain(item.iconFileID, "number") and item.iconFileID or nil, bag = bag, slot = slot }
            end
        end
    end
    return rows
end

local function Binding(state, link)
    if state.source == link and state.fromDrop then return false end
    local bound, found
    for _, item in ipairs(Bags()) do
        if item.link == link and (not state.bag or state.bag == item.bag and state.slot == item.slot) then
            local value = item.bound
            if item.unbound then value = false end
            if value == nil or (found and bound ~= value) then return end
            bound, found = value, true
        end
    end
    return bound
end

local function Source(result)
    if result.exactAt then return "Authorized gear · " .. present.Age(result.exactAt) end
    local snapshot = result.row.snapshot
    return snapshot and (snapshot.source or "Shared profile").." · gear scanned "..present.Age(result.at or snapshot.observedAt) or "Equipment details unavailable"
end

local function SaleContext(item, results)
    local values = {}
    if type(item.vendorPrice) == "number" and item.vendorPrice > 0 then
        values[#values + 1] = "Vendor " .. addon.QuestGold.Coins(item.vendorPrice)
    end
    local price, at
    if gear.Transfer(item) == "transferable" then price, at = addon.GuildCrafting.Price(item.id) end
    local now = addon.GuildProfile.ServerTime()
    if price and price > 0 and now and at and at <= now then
        values[#values + 1] = ("AH base item %s · %d h ago"):format(addon.QuestGold.Coins(price), math.floor((now - at) / 3600))
    end
    for _, result in ipairs(results) do
        if not result.future and (result.state == "clear" or result.state == "possible") then
            values[#values + 1] = "Save a copy before selling or disenchanting."
            break
        end
    end
    return table.concat(values, " · ")
end

local function ContactActions(rows, row)
    rows[#rows + 1] = present.Action("Copy name", function() ui.Copy("Copy recipient name", row.name) end)
    if present.CanWhisper(row) then rows[#rows + 1] = present.Action("Whisper", function() present.Whisper(row) end) end
    local mail, address = _G.MailFrame, _G.SendMailNameEditBox
    if mail and mail:IsShown() and address then
        local current = address:GetText()
        rows[#rows + 1] = present.Action("Prepare mail", function()
            local value = address:GetText()
            if mail:IsShown() and Plain(value, "string") and value == "" then address:SetText(row.name) end
        end, "Fills an empty address. You attach the item and send it yourself.", not Plain(current, "string") or current ~= "")
    end
end

local function Detail(result,item)
    local row, interval, reason = result.row, result.interval, result.reason
    if result.state == "clear" then
        reason = reason == "Confirmed empty slot" and "Fills a verified empty slot."
            or "The modeled score exceeds the entire equipped range."
    elseif result.state == "possible" and result.reason == "Shared score interval" then
        reason = "The modeled score overlaps the equipped range."
    end
    local rows = {
        { title = labels[result.state], meta = reason, wrap = true },
        { title = Source(result), meta = present.Presence(row), wrap = true },
        { title = present.Build(row.classID, result.tree), meta = result.slot or "Slot unknown",
            right = result.level and "Level " .. result.level or nil },
    }
    if row.ownerAlias or row.tag then rows[#rows + 1] = { title = "Owner · " .. (row.ownerAlias or row.tag) } end
    if interval then
        rows[#rows + 1] = { title = ("Equipped score range · %d–%d"):format(interval.min, interval.max),
            meta = ("Drop score · %s"):format(result.score or "Unknown") }
    end
    if result.transfer == "transferable" and not (row.snapshot and row.snapshot.unverified) then
        local saved = addon.GuildFinder.GuildSettings()
        if saved and row.identity then
            local reminders = saved.reminders or {}
            local key = row.identity.."|"..item.link
            rows[#rows+1] = present.Check("Keep a local reminder",reminders[key],function()
                saved.reminders = reminders
                reminders[key] = not reminders[key] and {name=row.name,link=item.link} or nil
            end)
        end
        local e = addon.GuildExchange and addon.GuildExchange.Current()
        local owner = row.snapshot and row.snapshot.origin or row.identity
        if e and e.peers[owner] and e.members[owner] and row.identity then
            rows[#rows+1] = present.Action("Check live",function()
                if not e.members[owner] or not e.Valid(owner) then return end
                ui.Confirm("Ask for a comparison?", "This sends the rolled item link to "..e.members[owner].name..".", "Send request",function()
                    if addon.GuildExchange.Current() == e then e.Check(row.identity,owner,item.link) end
                end)
            end,e.Reply(row.identity,item.link) or "Ask the owner’s addon to compare this item.")
        end
        ContactActions(rows, row)
    end
    return { title = row.name, rows = rows }
end

local function CurrentBuild()
    local saved = addon.GuildFinder.GuildSettings and addon.GuildFinder.GuildSettings()
    local draft = addon.GuildProfile.Identity(nil, saved)
    local exchange = addon.GuildExchange and addon.GuildExchange.Current()
    local scan = exchange and addon.GuildExchange.Scans()[exchange.origin]
    local active = scan and scan.builds[scan.active==2 and 2 or 1]
    if active then draft.tree=active.tree end
    return draft
end

local function PlayerGain(item)
    if item.model and gear.Transfer(item) == "transferable" then
        return gear.PlayerGain(item, CurrentBuild())
    end
end

function View.Equipment()
    local state = ui.State("Equipment")
    local draft = CurrentBuild()
    local share = true
    local token = table.concat({ ui.EquipmentRevision(), draft.level, draft.combo, draft.tree, share and 1 or 0 }, ":")
    if state.token ~= token then
        state.token = token
        state.result = gear.Equipment(draft, addon.GuildManifest.latest, share, true)
    end
    return state.result
end

function View.Equipped()
    local state = ui.State("Loot")
    state.tab, state.selected, state.anchor = "equipped", nil, {}
    ui.Open("Loot")
end

function View.Summary()
    return ui.State("Loot").summary
end

local function ChangeTab(state, tab)
    state.tab, state.selected, state.anchor = tab, nil, {}
end

function View.Recipients()
    ChangeTab(ui.State("Loot"), "drop")
    ui.Open("Loot")
end

local function DirectLinks()
    return _G.GetCurrentKeyBoardFocus and _G.IsModifiedClick
end

local function RecipeResults(state, item, controls)
    local craft = addon.GuildCrafting
    local transfer, reason = gear.Transfer(item)
    local rows = {{ title=item.name, link=item.link, icon=item.icon, meta=reason, wrap=true }}
    local page = { title="Recipe recipients", search="Shift-click a recipe or paste a link", controls=controls, rows=rows }
    if transfer ~= "transferable" then return page end
    local recipe = craft.RecipeItem(item)
    if not recipe then
        rows[2] = { title="Profession requirement unavailable", meta="Check the recipe tooltip for its required skill." }
        return page
    end
    controls[#controls+1] = { label="Live only", selected=state.liveOnly, action=function() state.liveOnly = not state.liveOnly end }
    local matches = {}
    for _, person in ipairs(addon.GuildFinder.Profiles("")) do
        if not state.liveOnly or person.availableNow then
            matches[#matches+1] = craft.RecipeLearner(recipe, person)
        end
    end
    craft.SortLearners(matches)
    rows[1].meta = ("%s %d required · %d possible recipients"):format(recipe.label, recipe.rank, #matches)
    state.summary = rows[1].meta
    if #matches == 0 then
        rows[2] = { title="No matching guildmates found", meta="Check shared profession ranks and learned recipes.", wrap=true }
    end
    for _, match in ipairs(matches) do
        local person = match.row
        local key = person.identity or person.key or person.name
        local skill = ("%s %d · %s"):format(recipe.label, match.rank, present.Presence(person))
        rows[#rows+1] = present.Result(key, person.name, skill, function()
            state.selected, state.detailAnchor = key, {}
        end, { selected=state.selected == key, right=match.canLearn and CAN_LEARN or "Ask first" })
        if state.selected == key then
            local details = { { title=skill, meta=match.canLearn and "Meets the requirements. The recipe was missing from their last shared scan."
                or "Their rank qualifies. Check whether they can learn this recipe before sending it.", wrap=true } }
            ContactActions(details, person)
            page.detail = { title=person.name, rows=details }
        end
    end
    return page
end

local function Loot(state)
    local rows, detail = {}, nil
    local equipped = state.tab == "equipped"
    local controls = {
        { label = "Find recipients", selected = not equipped and state.tab ~= "outfit", action = function() ChangeTab(state, "drop") end },
        { label = "Equipped", selected = equipped, action = function() ChangeTab(state, "equipped") end },
    }
    if addon.GuildOutfit then
        controls[#controls+1] = { label = "Dressing Room", selected = state.tab == "outfit",
            action = function() ChangeTab(state, "outfit") end }
        if state.tab == "outfit" then return addon.GuildOutfit.Page(state,controls) end
    end
    if equipped then
        local equipment = View.Equipment()
        rows[#rows + 1] = { title = equipment.summary, meta = "Hover over an item for scoring details.", heading = true, right = ("%d empty slots"):format(equipment.empty) }
        if equipment.unobserved > 0 then rows[#rows + 1] = { title = ("%d slots could not be read"):format(equipment.unobserved) } end
        for _, row in ipairs(equipment.rows) do
            local item = row.item
            rows[#rows + 1] = { key = row.slot, title = item and (row.name .. " · " .. item.name) or row.name,
                hint = row.reason, right = row.state, icon = item and item.icon or row.id and "Interface\\Icons\\INV_Misc_QuestionMark",
                link = row.link, wrap = true }
        end
        controls[#controls + 1] = { label = "Rescan", action = function()
            gear.Rescan()
            if addon.GuildExchange then addon.GuildExchange.Mark("gear") addon.GuildExchange.Scan() end
            ui.InvalidateEquipment()
        end }
        controls[#controls + 1] = { label = "Quest gear", action = function() ui.Suspend() addon.Tracker.ShowGear() end }
        controls[#controls + 1] = { label = "Equipment sharing", action = function()
            local sharing = ui.State("Sharing")
            sharing.panel,sharing.anchor = "Character data",{}
            ui.Open("Sharing")
        end }
        return { title = "Equipped gear", rows = rows, controls = controls }
    end

    controls[#controls + 1] = { label = "Choose from bags", action = function()
        local choices = {}
        for _, item in ipairs(Bags()) do
            choices[#choices + 1] = { label = item.name, icon = item.icon, link = item.link, value = item,
                meta = item.bound and "Already bound" or "Bag " .. item.bag .. " · Slot " .. item.slot }
        end
        ui.Picker("Choose an item from your bags", choices, function(item)
            View.InsertLink(item.link, false, nil, item.bag, item.slot)
        end)
    end }
    local ref = state.query or ""
    if ref ~= state.source then state.fromDrop, state.dungeon, state.bag, state.slot = nil, nil, nil, nil end
    local binding = gear.ItemID(ref) and Binding(state, ref)
    local item, failure, itemState, partial = gear.Read(ref, binding, true)
    state.item, state.summary = item, nil
    if itemState == "Recipe" then return RecipeResults(state, partial, controls) end
    local mode = state.filter or "Now"
    controls[#controls + 1] = { label = mode, action = function()
        local choices = {}
        for _, label in ipairs({ "Now", "Future levels", "Needs review", "All results" }) do
            choices[#choices + 1] = { label = label, value = label, checked = label == mode }
        end
        ui.Picker("Loot results", choices, function(value) state.filter, state.selected, state.anchor = value, nil, {} end)
    end }
    controls[#controls + 1] = { label = "Clear filters", filter = true, action = function() state.filter, state.selected, state.anchor, state.liveOnly, state.fresh = nil, nil, {}, nil, nil end }
    controls[#controls+1] = { label = "Live only", filter = true, selected = state.liveOnly,action=function() state.liveOnly = not state.liveOnly end }
    controls[#controls+1] = { label = "Hide stale", filter = true, selected = state.fresh,action=function() state.fresh = not state.fresh end }
    if not item then
        rows[1] = { title = partial and partial.name or (ref ~= "" and itemState or "Find a guildmate for gear or a recipe"),
            meta = ref ~= "" and failure or (DirectLinks() and "Shift-click an item in your bags, paste a link here, or choose from bags."
                or "Click the search box first, then Shift-click an item in your bags or paste a link."),
            wrap = true, link = gear.ItemID(ref) and ref or nil, icon = partial and partial.icon }
    else
        local transfer, transferText = gear.Transfer(item)
        local quality = _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[item.quality or -1]
        rows[1] = { key = "drop", title = item.name, link = item.link, icon = item.icon,
            color = quality and { quality.r, quality.g, quality.b },
            meta = ("Required level %s · %s"):format(item.required or "unknown", transferText), wrap = true }
        local candidates = {}
        for _,candidate in ipairs(addon.GuildFinder.Profiles("")) do
            if not state.liveOnly or candidate.availableNow then candidates[#candidates+1] = candidate end
        end
        state.playerGain = PlayerGain(item)
        local results, counts = gear.Candidates(item,candidates,state.fresh,state.playerGain)
        if transfer == "bound" then
            rows[#rows + 1] = { title = "Cannot transfer", meta = transferText }
        elseif state.playerGain and counts.upgrades == 0 then
            rows[#rows + 1] = { title = "Upgrade for you", meta = ("+%d score over your equipped gear"):format(state.playerGain) }
        elseif counts.evaluated == 0 then
            rows[#rows + 1] = { title = "No comparable equipment data",
                meta = ("%d guild characters have no gear scores for this drop."):format(counts.unknown + counts.unresolved), wrap = true }
        elseif counts.upgrades == 0 then rows[#rows + 1] = { title = "No upgrades found in the evaluated set." } end
        rows[#rows + 1] = { title = ("%d evaluated · %d excluded · %d unresolved · %d without gear"):format(
            counts.evaluated, counts.excluded, counts.unresolved, counts.unknown), wrap = true }
        state.summary = counts.upgrades > 0 and ("%d potential recipients for %s"):format(counts.upgrades, item.name)
            or counts.unresolved > 0 and ("%s needs equipment review."):format(item.name) or item.name
        if settings and settings.guildLootSaleValues then
            local context = SaleContext(item, results)
            if context ~= "" then rows[#rows + 1] = { title = "Sale values", meta = context, wrap = true } end
        end
        for _, result in ipairs(results) do
            if mode == "All results" or mode == "Future levels" and result.future
                or mode == "Needs review" and result.state == "review" and not result.future
                or mode == "Now" and not result.future and (result.state == "clear" or result.state == "possible") then
                local person = result.row
                local key = (person.identity or person.key or person.name)..":"..(result.group or 0)
                local class, color = present.Class(person.classID)
                rows[#rows + 1] = present.Result(key, person.name,
                    ("Level %s %s · %s · %s"):format(result.level or person.level or "?", class,
                        present.Build(person.classID, result.tree), (result.slot or "Slot unknown").." · "..Source(result)), function()
                        state.selected, state.detailAnchor = key, {}
                    end, { color = color, right = result.future and "Future level" or labels[result.state],
                        hint = Source(result), selected = state.selected == key })
                if state.selected == key then detail = Detail(result,item) end
            end
        end
    end
    return { title = "Loot", search = DirectLinks() and "Shift-click a bag item or paste a link" or "Click here, then Shift-click a bag item",
        controls = controls, rows = rows, detail = detail }
end

ui.Register("Loot", Loot)

function View.InsertLink(link, drop, dungeon, bag, slot)
    if not gear.ItemID(link) then return end
    ui.SyncContext()
    local state = ui.State("Loot")
    state.source, state.fromDrop, state.dungeon, state.bag, state.slot = link, drop, dungeon, bag, slot
    state.query, state.typed = link, link
    ChangeTab(state, "drop")
    ui.SetQuery("Loot", link)
    if ui.Visible() and ui.Current() == "Loot" then ui.Draw() end
    return true
end

function View.Show(ref, drop, dungeon)
    if ref then View.InsertLink(ref, drop, dungeon) end
    ui.Open("Loot")
end

function View.GearOpportunity(profile, dungeon)
    local state = ui.State("Loot")
    if not state.item or (dungeon and state.dungeon ~= dungeon) then return end
    local result = gear.Candidates(state.item,{profile},nil,state.playerGain)[1]
    if result and result.state ~= "review" then
        return result.state == "clear" and 1 or result.state == "possible" and .5 or 0
    end
end

function View.UpdateRoster()
    -- Recompute only if the tracker has displayed an open recipe waypoint.
    tooltipCache, tooltipKeys, tooltipJob, tooltipRows = {}, {}, nil, nil
    local refresh = waypointRefresh
    waypointMatches, waypointRefresh = {}, nil
    if refresh then refresh() end
end

View.RosterChanged = View.UpdateRoster

local function Public(value)
    return Plain(value, "table") and not (_G.issecrettable and _G.issecrettable(value))
end

-- Merchant tooltips can contain just an item ID or a stock index. Use
-- the recipe being sold, even when its tooltip also describes the food.
local function MerchantRecipe(data, args)
    local id = Plain(data.id, "number") and data.id or gear.ItemID(data.hyperlink)
    if not id and Public(args) and Plain(args[1], "number") and _G.GetMerchantItemID then
        id = _G.GetMerchantItemID(args[1])
    end
    if not Plain(id, "number") or id <= 0 or id >= 2^31 then return end
    if waypointMatches[id] then return id end
    if C_Item and C_Item.GetItemInfoInstant then
        local class = select(6, C_Item.GetItemInfoInstant(id))
        if Plain(class, "number") and class == 9 then return id end
    end
end

local function TooltipItem(tooltip, data)
    if not Public(data) or (tooltip.IsForbidden and tooltip:IsForbidden()) then return end
    local ref = data.hyperlink
    local bound, bag
    if Plain(data.isBound, "boolean") then bound = data.isBound end
    if bound then return end
    if tooltip.GetPrimaryTooltipInfo then
        local info = tooltip:GetPrimaryTooltipInfo()
        if not Public(info) or not Public(info.tooltipData) or info.tooltipData ~= data
            or not Plain(info.getterName, "string") then return end
        local args = info.getterArgs
        if info.getterName == "GetMerchantItem" then
            local recipe = MerchantRecipe(data, args)
            if recipe then return nil, nil, nil, recipe end
        end
        local container, slot
        if info.getterName == "GetBagItem" and Public(args) and Plain(args[1], "number") and Plain(args[2], "number") then
            container, slot = args[1], args[2]
        elseif (info.getterName == "GetBagItem" or info.getterName == "GetHyperlink") and tooltip.GetOwner then
            -- Combined bags can rebuild a tooltip from the link. Only trust
            -- the owning bag button if its exact slot still matches the item.
            local owner = tooltip:GetOwner()
            if owner and owner.GetBagID and owner.GetID and not (owner.IsForbidden and owner:IsForbidden()) then
                container, slot = owner:GetBagID(), owner:GetID()
                if not Plain(container, "number") or not Plain(slot, "number") then return end
            end
        end
        if container then
            if not (C_Container and C_Container.GetContainerItemInfo) then return end
            local copy = C_Container.GetContainerItemInfo(container, slot)
            if not Public(copy) or not Plain(copy.isBound, "boolean") then return end
            local id = Plain(data.id, "number") and data.id or gear.ItemID(ref)
            if not id or id ~= gear.ItemID(copy.hyperlink) then return end
            ref, bound, bag = copy.hyperlink, copy.isBound, true
        elseif info.getterName == "GetBagItem" then return end
    end
    if bound or not gear.ItemID(ref) then return end
    return ref, bound, bag
end

local function AddSuggestion(tooltip, result)
    if result.recipe then
        local recipe, matches = result.recipe, result.matches
        tooltip:AddLine(("Guild recipe matches · %s %d+"):format(recipe.label, recipe.rank), 1, .82, .35, true)
        for _, match in ipairs(matches) do
            tooltip:AddLine(("%s · %d · %s"):format(match.row.name, match.rank, CAN_LEARN), .55, 1, .75, true)
        end
        if result.more > 0 then tooltip:AddLine(("+%d more in Overview > Check a drop"):format(result.more), .7, .8, .9, true) end
        return
    end
    local row, interval = result.row, result.interval
    local label = result.state == "clear" and "Best guild upgrade" or "Possible guild upgrade"
    local class = present.Class(row.classID)
    tooltip:AddLine(("%s · %s"):format(label, row.name), 1, .82, .35, true)
    local gain = ("+%d score"):format(result.gain)
    if interval.min ~= interval.max then
        gain = (result.state == "clear" and "at least " or "up to ") .. gain
    end
    tooltip:AddLine(("Lv %d %s · %s · %s"):format(result.level, class, result.slot, gain), .55, 1, .75, true)
    if result.at then tooltip:AddLine("Gear scan · " .. present.Age(result.at), .7, .8, .9, true) end
end

local function SuggestionRows()
    if not tooltipRows then
        local gearRows, crafters = {}, {}
        local roster = addon.GuildFinder.Profiles("")
        for _, row in ipairs(roster) do
            if row.snapshot or (row.detail and row.detail.gear and row.detail.gear.live) then
                gearRows[#gearRows+1] = row
            end
            if row.skillRanks or row.rosterRanks or (row.snapshot and row.snapshot.professions) then
                crafters[#crafters+1] = row
            end
        end
        tooltipRows = { gear=gearRows, crafters=crafters, roster=roster }
    end
    return tooltipRows
end

-- One batched scan serves both the waypoint count and the merchant tooltip.
-- Bag and mail suggestions also consider alts, so keep their ranking separate.
local function VendorLearners(id, refresh, data)
    if not id then return end
    local cache = waypointMatches
    if refresh then waypointRefresh = refresh end
    local result = cache[id]
    if result and not result.pending then return result end
    if result then
        result.refresh = refresh or result.refresh
        result.hover = data or result.hover
        return
    end
    result = {guild=0, matches={}, pending=true, refresh=refresh, hover=data}
    cache[id] = result
    local cursor, seen = 1, {}
    local function Continue()
        if cache ~= waypointMatches then return end
        if not result.recipe then
            local _, _, state, item = gear.Read("item:" .. id, false, true)
            if state == "Recipe" then
                result.recipe = addon.GuildCrafting.RecipeItem(item, result.hover)
                result.shareable = result.recipe and gear.Transfer(item) == "transferable" and addon.GuildFinder.GuildScope()
            end
        end
        local people = result.shareable and SuggestionRows().crafters or {}
        local matches = result.matches
        if cache ~= waypointMatches then return end
        for i = cursor, math.min(#people, cursor + 7) do
            local person = people[i]
            local key = person.identity or person.key or person.name
            if key and not seen[key] and not person.alt and person.partyAccount ~= "local" then
                local match = addon.GuildCrafting.RecipeLearner(result.recipe, person)
                if match and match.canLearn then
                    seen[key] = true
                    result.guild = result.guild + 1
                    matches[#matches+1] = match
                end
            end
        end
        cursor = cursor + 8
        if #matches > MAX_RECIPE_NAMES or cursor > #people then
            addon.GuildCrafting.SortLearners(matches)
            for i = #matches, MAX_RECIPE_NAMES + 1, -1 do matches[i] = nil end
        end
        if cursor <= #people then C_Timer.After(0, Continue) return end
        result.more = result.guild - #matches
        local redraw, hover = result.refresh, result.hover
        result.pending, result.refresh, result.hover = nil, nil, nil
        if redraw then redraw() end
        if hover and cache == waypointMatches and result.guild > 0 and settings.guildLootTooltips ~= false
            and GameTooltip:IsShown() and select(4, TooltipItem(GameTooltip, hover)) == id then
            AddSuggestion(GameTooltip, result)
            GameTooltip:Show()
        end
    end
    C_Timer.After(0, Continue)
end

function View.WaypointLearners(id, refresh)
    return VendorLearners(id, refresh)
end

local function DisenchantAdvice(data, item)
    if not item then return end
    if _G.ITEM_DISENCHANT_NOT_DISENCHANTABLE and Public(data.lines) then
        for _, line in ipairs(data.lines) do
            if Public(line) and Plain(line.leftText, "string") and line.leftText == _G.ITEM_DISENCHANT_NOT_DISENCHANTABLE then return end
        end
    end
    -- Guild gear matches are cached, market prices can change between hovers.
    return addon.GuildCrafting.DisenchantValue(item)
end

local function Enchanters()
    local rows = SuggestionRows()
    if not rows.enchanters then
        rows.enchanters, rows.firstEnchanter, rows.altEnchanter = addon.GuildCrafting.Enchanters(rows.crafters)
    end
    return rows.enchanters, rows.firstEnchanter, rows.altEnchanter
end

local function AddLootAdvice(tooltip, data, result)
    if result.keep then
        tooltip:AddLine(("Upgrade for you · +%d score"):format(result.keep), .55, 1, .75, true)
    elseif result.best then AddSuggestion(tooltip, result.best) end
    local value = DisenchantAdvice(data, result.item)
    if not value then return end
    if value.disenchant == nil then
        local missing = not value.auction and "item" or "material"
        tooltip:AddLine("Disenchant comparison · Missing " .. missing .. " prices", .7, .8, .9, true)
        return
    end
    local coins = addon.QuestGold.Coins
    local vendor = value.vendor >= value.auction
    local sale = vendor and "Vendor" or "Sell at AH"
    local sell = sale .. " " .. coins(math.max(value.vendor, value.auction))
    local disenchant = "Disenchant ~" .. coins(value.materials)
    local first, second = sell, disenchant
    if value.disenchant then first, second = disenchant, sell end
    tooltip:AddLine(((result.best or result.keep) and "If spare · " or "Best · ") .. first .. " vs " .. second, 1, .82, .35, true)
    local basis = value.generic and "Any suffix · " or ""
    tooltip:AddLine(basis .. "After AH fees · Oldest scan " .. present.Age(value.oldest), .7, .8, .9, true)
    if value.disenchant and not result.keep then
        local people = Enchanters()
        local names = #people > 0 and table.concat(people, ", ") or "None known"
        tooltip:AddLine("Guild enchanters · " .. names, .55, 1, .75, true)
    end
end

-- Mail and hover can finish independently, even if attaching the item clears
-- the bag tooltip partway through a large guild roster.
local function ScanAdvice(ref, bound, bag, data, active, finish)
    if not (C_Timer and C_Timer.After) then return end
    local item, _, state, partial = gear.Read(ref, bound)
    local craft, recipe, matches = addon.GuildCrafting
    if state == "Recipe" then
        if gear.Transfer(partial) ~= "transferable" then return end
        recipe = craft.RecipeItem(partial, data)
        if not recipe then return end
        matches = {}
    elseif not item or gear.Transfer(item) ~= "transferable" then return end
    -- Rolled weapons can have auction prices even without a guild score model.
    local market
    if bag and craft and (addon.AuctionMarket or _G.AuctionDB) and item and item.slots and Plain(item.quality, "number")
        and item.quality >= 2 and item.quality <= 4 then market = item end
    if not recipe and not item.model and not market then return end
    -- Cache both choices. The mail preference can change after hovering, and
    -- an eligible character may be below the tooltip's five-name limit.
    local cursor, best, alt = 1
    local function Continue()
        if not active() then return end
        local rows = SuggestionRows()
        if not active() then return end
        local candidates = recipe and rows.crafters or (item.model and rows.gear) or {}
        for i = cursor, math.min(#candidates, cursor + 7) do
            local row = candidates[i]
            if recipe then
                -- Tooltip and mail share this shortlist. Filter before counting
                -- additional recipients so uncertain matches never inflate it.
                local match = craft.RecipeLearner(recipe, row)
                if match and match.canLearn then matches[#matches+1] = match end
            elseif not row.current and not row.left and not row.ambiguous then
                local match = gear.BestUpgrade(item, row)
                best = gear.BetterUpgrade(match, best)
                if row.alt then alt = gear.BetterUpgrade(match, alt) end
            end
        end
        cursor = cursor + 8
        if cursor <= #candidates then C_Timer.After(0, Continue) return end
        if recipe and #matches > 0 then
            craft.SortLearners(matches)
            for _, match in ipairs(matches) do
                if match.row.alt then alt = match break end
            end
            local count = math.min(MAX_RECIPE_NAMES, #matches)
            best = { recipe=recipe, matches={}, more=#matches - count }
            for i=1,count do best.matches[i] = matches[i] end
        end
        local gain = item and PlayerGain(item)
        if gain and (not best or gain > best.gain) then
            finish({ keep=gain, item=market })
        else
            if alt and gain and gain > alt.gain then alt = nil end
            finish((best or market) and { best=best, item=market, alt=alt and alt.row } or false)
        end
    end
    C_Timer.After(0, Continue)
    return true
end

local supplyAdvice = { "None this strong or better", "Out of this grade · Cannot craft any now",
    "Cannot craft more right now" }

local function CanSendToAlt(storage, current, alt)
    return not alt.current and current.faction and alt.record.faction == current.faction
        and storage.SameRealm(alt.key, alt.record.realm)
end

local function AltSupplies(current, now)
    local result, storage = {}, addon.CharacterStorage
    for _, alt in ipairs(storage.Characters()) do
        if CanSendToAlt(storage, current, alt) then
            local needs, at = addon.GuildCrafting.AltSupplyNeeds(alt.record, now)
            if needs then
                result[#result+1] = { name=storage.CharacterName(alt.record), identity=alt.key, needs=needs, at=at }
            end
        end
    end
    table.sort(result, function(a,b) return a.at > b.at or (a.at == b.at and a.name < b.name) end)
    return result
end

local altReasons = { "None this strong", "Out · Cannot craft", "Cannot craft more" }
local function MatchAltSupplies(matches, current, id, grade, now)
    if not current or not now then return end
    if not altSupplies or supplyOwner ~= current then
        altSupplies, supplyOwner = AltSupplies(current, now), current
    end
    -- Prioritize missing stock over topping up an existing stack.
    local mail = addon.CharacterMail
    for pass = 1, 2 do
        for _, alt in ipairs(altSupplies) do
            local code = tonumber(alt.needs:sub(grade,grade))
            if altReasons[code] and (code == 3) == (pass == 2)
                and not (mail and mail.HasItem and mail.HasItem(alt.identity, id, now)) then
                matches[#matches+1] = { row=alt, reason=altReasons[code] }
                if #matches == 3 then return end
            end
        end
    end
end

local function AltMaterials(current, casters)
    local result, storage = {}, addon.CharacterStorage
    local function Add(id, name, key, label)
        local match = result[id] or { learned = {}, potential = {}, review = {} }
        result[id] = match
        local groups = match[key]
        for _, group in ipairs(groups) do
            if group.label == label then
                group[#group+1] = name
                return
            end
        end
        groups[#groups+1] = { label = label, name }
    end
    for _, alt in ipairs(storage.Characters()) do
        if CanSendToAlt(storage, current, alt) then
            local potential, review = {}, {}
            local useful = addon.GuildCrafting.SkillMaterials(alt.record, potential, review)
            local name = storage.CharacterName(alt.record)
            local class, level = addon.GuildCrafting.AltClassLevel(alt.record)
            if class and level then
                casters[#casters+1] = {name=name, classID=class, level=level, identity=alt.key, record=alt.record}
            end
            for id, profession in pairs(useful) do Add(id, name, "learned", profession) end
            for id, recipe in pairs(potential) do Add(id, name, "potential", recipe) end
            for id, skill in pairs(review) do
                if not useful[id] and not potential[id] then Add(id, name, "review", skill) end
            end
        end
    end
    return result
end

local function SpellUse(spells, class, level)
    local spell = spells and spells[class]
    if spell and Plain(level, "number") and level >= spell[1] then return spell[2] end
end

local function MatchCasters(matches, id, spells, now)
    local mail, craft = addon.CharacterMail, addon.GuildCrafting
    for _, alt in ipairs(materialCache.casters) do
        local spell = SpellUse(spells, alt.classID, alt.level)
        if spell and not (mail and mail.HasItem and mail.HasItem(alt.identity, id, now)) then
            -- Offline stock stays fixed until this character logs in. Only
            -- read it for eligible casters and reuse it for other reagents.
            alt.stock = alt.stock or craft.Stock(craft.Sources(alt.record, true))
            local count = alt.stock[id] or 0
            local reason = "Class spell · " .. spell
            if alt.record.bags then reason = reason .. " · " .. count .. " in stock" end
            matches[#matches+1] = {row=alt, reason=reason, count=count}
        end
    end
    table.sort(matches, function(a,b)
        if a.count ~= b.count then return a.count < b.count end
        return a.row.name < b.row.name
    end)
    while #matches > 3 do table.remove(matches) end
end

-- A looted reagent need not appear in any of the sender's recipes.
-- Local recipes also identify ingredients without the client reagent flag.
local function IsReagent(ref, id)
    local gathering = addon.Gathering
    if gathering and gathering.IsHerbOrOre and gathering.IsHerbOrOre(id) then return true end
    if not (C_Item and C_Item.GetItemInfo) then return false end
    local _, _, _, _, _, _, _, _, equip, _, _, class, subclass, _, _, _, reagent = C_Item.GetItemInfo(ref)
    if (issecretvalue and issecretvalue(equip)) or (equip and equip ~= "") then return false end
    return (Plain(reagent, "boolean") and reagent) or (Plain(class, "number") and
        (class == 5 or class == 7 or class == 15 and Plain(subclass, "number") and subclass == 1))
end

local function GuildRecipient(row)
    return not row.left and not row.current and not row.ambiguous and not row.alt
        and row.partyAccount ~= "local" and not (row.snapshot and row.snapshot.unverified)
end

local function GuildSupplies()
    local rows = SuggestionRows()
    if rows.recipients then return rows end
    rows.recipients, rows.ingredients = {}, {}
    for _, row in ipairs(rows.gear) do
        local snapshot = row.snapshot
        if snapshot and (snapshot.supplies or (snapshot.blocks and snapshot.blocks.E)) and GuildRecipient(row) then
            rows.recipients[#rows.recipients+1] = row
            if snapshot.supplies then
                for id in pairs(snapshot.supplies.materials) do rows.ingredients[id] = true end
            end
        end
    end
    rows.requests = addon.GuildCrafting.MaterialRequests(rows.recipients)
    for _, request in ipairs(rows.requests) do rows.ingredients[request.item] = true end
    return rows
end

local function Recent(at, now)
    return at and now >= at and now - at < 86400
end

-- Match the actual item for both bag hovers and mail attachments. A player
-- can attach an item without hovering, or change mail preferences in between.
local function SupplyMatches(ref, guild)
    local id = gear.ItemID(ref)
    if not id then return end
    local craft, storage = addon.GuildCrafting, addon.CharacterStorage
    if not (craft and craft.SkillMaterials and storage) then return end
    local grade = addon.GuildManifest.latest.supplyIndex[id]
    local spells = craft.SpellReagents[id]
    local current = storage.Current()
    local materials
    if not grade then
        if not current then return end
        if not materialCache or materialCache.owner ~= current then
            local useful, gray, uncertain = craft.SkillMaterials(current)
            materialCache = { owner=current, useful=useful, gray=gray, uncertain=uncertain, casters={} }
        end
        if materialCache.useful[id] then
            return nil, "Keep · Can level " .. (addon.ProfessionKnowledge.SkillLabel(materialCache.useful[id]) or "your profession")
        end
        if materialCache.uncertain[id] then return nil, "Keep · Check your recipe difficulty" end
        if current.faction then
            materialCache.alts = materialCache.alts or AltMaterials(current, materialCache.casters)
            materials = materialCache.alts[id]
        end
        -- A guild report can identify a material before the client has
        -- cached its type. Still check the report's age below before use.
        if not spells and not materials and not materialCache.gray[id] and not IsReagent(ref, id)
            and not (guild and GuildSupplies().ingredients[id]) then return end
    end
    local now = addon.GuildProfile.ServerTime()
    local matches = { alts={}, guild={}, materials=materials, reagent=not grade }
    if grade then
        MatchAltSupplies(matches.alts, current, id, grade, now)
        matches.alt = matches.alts[1] and matches.alts[1].row
    elseif materials and materials.learned[1] then
        matches.alt = { name=materials.learned[1][1] }
        if settings.guildMailPreferAlts ~= false then return matches end
    elseif spells then
        MatchCasters(matches.alts, id, spells, now)
        matches.alt = matches.alts[1] and matches.alts[1].row
        if matches.alt and settings.guildMailPreferAlts ~= false then return matches end
    end
    if not guild or not now then return matches end
    local rows = GuildSupplies()
    if not grade then
        -- A direct request is stronger evidence than a possible skill-up.
        for _, request in ipairs(rows.requests) do
            if request.item == id and Recent(request.at, now) then
                matches.guild[1] = { row=request.row, reason="Requested ×" .. request.quantity }
                return matches
            end
        end
    end
    for _, row in ipairs(rows.recipients) do
        local snapshot = row.snapshot
        local supplies = snapshot.supplies
        if supplies and snapshot.times and Recent(snapshot.times.supplies, now) then
            if grade then
                local reason = supplyAdvice[tonumber(supplies.needs:sub(grade, grade))]
                if reason then
                    matches.guild[#matches.guild+1] = { row=row, reason=reason }
                    if #matches.guild == 3 then break end
                end
            elseif supplies.materials[id] then
                matches.guild[1] = { row=row, profession=supplies.materials[id] }
                break
            end
        end
    end
    if spells and not matches.guild[1] then
        for _, row in ipairs(rows.roster) do
            local snapshot = row.snapshot
            local spell = SpellUse(spells, row.classID, row.partyLevel or row.level)
            if spell and GuildRecipient(row) and (row.fromRoster or row.identity or row.live
                or snapshot and Recent(snapshot.observedAt, now)) then
                matches.guild[#matches.guild+1] = {row=row, reason="Class spell · " .. spell}
                if #matches.guild == 3 then break end
            end
        end
    end
    return matches
end

local function SupplyAdvice(tooltip, ref, guild)
    local matches, keep = SupplyMatches(ref, guild)
    if keep then
        tooltip:AddLine(keep, .55, 1, .75, true)
        return true
    end
    if not matches then return end
    if matches.reagent and not matches.materials and not matches.guild[1] and not matches.alts[1] then
        tooltip:AddLine("Mail · No confirmed recipient", .78, .82, .85, true)
        return true
    end
    local function SkillTip(name, profession, prefix)
        local label = addon.ProfessionKnowledge.SkillLabel(profession) or "their profession"
        tooltip:AddLine(prefix .. name, 1, .82, .35, true)
        tooltip:AddLine("Can level " .. label .. " with this material", .55, 1, .75, true)
    end
    local materials = matches.materials
    if materials then
        for _, group in ipairs(materials.learned) do
            SkillTip(table.concat(group, ", "), group.label, #group == 1 and "Your alt · " or "Your alts · ")
        end
        for _, group in ipairs(materials.review) do
            local skill = addon.ProfessionKnowledge.SkillLabel(group.label) or "the profession"
            tooltip:AddLine("Open " .. skill .. " on " .. table.concat(group, ", ") .. " to check", .78, .82, .85, true)
        end
        for _, group in ipairs(materials.potential) do
            tooltip:AddLine("Potential · " .. table.concat(group, ", "), 1, .82, .35, true)
            tooltip:AddLine("Needs recipe · " .. group.label, .85, .85, .85, true)
        end
    end
    for i, match in ipairs(matches.alts) do
        if i == 1 then tooltip:AddLine("Your alts who could use this", 1, .82, .35, true) end
        local age = match.row.at and " · " .. present.Age(match.row.at) or ""
        tooltip:AddLine(match.row.name .. " · " .. match.reason .. age, .55, 1, .75, true)
    end
    for i, match in ipairs(matches.guild) do
        if match.profession then
            SkillTip(match.row.name, match.profession, "Guildmate · ")
        else
            if i == 1 then tooltip:AddLine("Guildmates who could use this", 1, .82, .35, true) end
            tooltip:AddLine(match.row.name .. " · " .. match.reason, .55, 1, .75, true)
        end
    end
    return true
end

local function AdviceKey(ref, bound, bag)
    return ref .. "|" .. tostring(bound) .. (bag and "|bag" or "")
end

local function ScanTooltip(tooltip, data, ref, bound, key, bag)
    if tooltipJob and tooltipJob.key == key then tooltipJob.data = data return end
    local job = { key = key, data = data }
    local function Active()
        if tooltipJob ~= job then return false end
        if not tooltip:IsShown() or (tooltip.IsForbidden and tooltip:IsForbidden()) then tooltipJob = nil return false end
        return true
    end
    local function Finish(result)
        tooltipCache[key], tooltipKeys[#tooltipKeys + 1], tooltipJob = result, key, nil
        if #tooltipKeys > 64 then tooltipCache[table.remove(tooltipKeys, 1)] = nil end
        if not result then return end
        local current, binding, currentBag = TooltipItem(tooltip, job.data)
        if current ~= ref or binding ~= bound or currentBag ~= bag then return end
        if not tooltip.GetPrimaryTooltipInfo then
            if not tooltip.GetItem then return end
            local _, link = tooltip:GetItem()
            if not Plain(link, "string") or link ~= ref then return end
        end
        AddLootAdvice(tooltip, job.data, result)
        tooltip:Show()
    end
    tooltipJob = job
    if not ScanAdvice(ref, bound, bag, data, Active, Finish) then tooltipJob = nil end
end

local function MailRecipient(result, data)
    if not result or result.keep then return end
    local prefer = settings.guildMailPreferAlts ~= false
    if prefer and result.alt then return result.alt end
    local best = result.best
    if best and best.recipe then
        local match = best.matches[1]
        return match.canLearn and match.row or nil
    end
    if best then return best.row end
    local value = DisenchantAdvice(data, result.item)
    if value and value.disenchant then
        local _, first, alt = Enchanters()
        return prefer and alt or first
    end
end

local function MailAddress()
    local address = _G.SendMailNameEditBox
    if not address or (address.IsForbidden and address:IsForbidden()) or not address:IsVisible() then return end
    local text = address:GetText()
    if Plain(text, "string") then return address, text end
end

-- Only a single attached item can establish the recipient. Never infer an
-- attachment from a bag click, a highlighted item or the last tooltip.
local function Attachment()
    local link, slot
    for i = 1, _G.ATTACHMENTS_MAX_SEND or 12 do
        local ref = _G.GetSendMailItemLink(i)
        if issecretvalue and issecretvalue(ref) then return false end
        if ref then
            if link or not gear.ItemID(ref) then return false end
            link, slot = ref, i
        end
    end
    return link, slot
end

local LOOT_NOTE = "Hey! QuestLoom thinks you could benefit from this loot. Hope it helps!"
local function MailBody()
    local body = _G.SendMailBodyEditBox
    if not body or (body.IsForbidden and body:IsForbidden()) then return end
    local text = body:GetText()
    if Plain(text, "string") then return body, text end
end

-- Track the two fields independently. The player can edit either one.
local function ClearSuggestion(job, address, text)
    if job.note then
        local body, message = MailBody()
        job.note = nil
        if message == LOOT_NOTE then body:SetText("") end
    end
    local name = job.filled
    job.filled = nil
    if name == text then
        address:SetText("")
        return ""
    end
    return text
end

local draft
function View.MailChanged(event)
    if event ~= "MAIL_SEND_INFO_UPDATE" then draft = nil return end
    if not _G.GetSendMailItemLink then return end
    local address, text = MailAddress()
    if not address then draft = nil return end
    local ref, slot = Attachment()
    if ref == false then
        -- A second attachment must not redirect the draft. Remember which
        -- item supplied the address in case the player removes that one.
        draft = draft or {}
        draft.multiple = true
        if draft.filled then
            local original = _G.GetSendMailItemLink(draft.slot)
            if (not issecretvalue or not issecretvalue(original)) and original ~= draft.ref then
                ClearSuggestion(draft, address, text)
            end
        end
        return
    end
    if draft and draft.ref == ref and draft.slot == slot and ref then return end
    local previous = draft
    draft = nil
    if previous then text = ClearSuggestion(previous, address, text) end
    if not ref then return end
    local job = {ref=ref, slot=slot}
    draft = job
    if previous and previous.multiple then return end
    if text ~= "" or settings.guildLootTooltips == false or settings.guildMailAutofill == false then return end
    local scope, cache = addon.GuildFinder.GuildScope(), tooltipCache
    local data = {}
    if C_TooltipInfo and C_TooltipInfo.GetSendMailItem then
        local ok, info = pcall(C_TooltipInfo.GetSendMailItem, slot)
        if not ok or (issecretvalue and issecretvalue(info)) or (info and not Public(info)) then return end
        data = info or data
        if Plain(data.isBound, "boolean") and data.isBound then return end
    end
    local function Active()
        return draft == job and not job.multiple and cache == tooltipCache and settings.guildLootTooltips ~= false
            and settings.guildMailAutofill ~= false and addon.GuildFinder.GuildScope() == scope
    end
    local function AddressTo(row)
        if not row or row.current or row.left or row.ambiguous or not Plain(row.name, "string")
            or row.name == "" or row.name:find("[%c|]") then return end
        local box, current = MailAddress()
        if not Active() or box ~= address or current ~= "" then return end
        local link, index = Attachment()
        if link ~= ref or index ~= slot then return end
        job.filled = row.name
        address:SetText(row.name)
        local body, message = MailBody()
        if Active() and message == "" then
            job.note = true
            body:SetText(LOOT_NOTE)
        end
    end
    local matches, keep = SupplyMatches(ref, scope)
    if keep then return end
    if matches then
        local guild = matches.guild[1] and matches.guild[1].row
        if settings.guildMailPreferAlts ~= false and matches.alt then AddressTo(matches.alt)
        else AddressTo(guild or matches.alt) end
        return
    end
    if not scope then return end
    local function Finish(result) AddressTo(MailRecipient(result, data)) end
    local cached = cache[AdviceKey(ref, false, true)]
    if cached ~= nil then Finish(cached)
    else ScanAdvice(ref, false, true, data, Active, Finish) end
end

function View.Init(options)
    settings = options
    if registered then return end
    registered = true
    if addon.CharacterStorage and addon.CharacterStorage.Listen then
        addon.CharacterStorage.Listen(function(kind)
            if kind == "professions" then materialCache, altSupplies = nil, nil end
        end)
    end
    if addon.CharacterMail then
        addon.CharacterMail.Listen(function(kind)
            if kind == "attachments" or kind == "guildRecipes" then
                View.UpdateRoster()
                if ui.Current() == "Loot" then ui.Refresh() end
            end
        end)
    end
    if hooksecurefunc and _G.ChatFrameUtil and _G.ChatFrameUtil.InsertLink then
        hooksecurefunc(_G.ChatFrameUtil, "InsertLink", function(link)
            if ui.PickerLink(link) or not ui.SearchVisible() then return end
            if ui.Current() == "Loot" then
                -- Observe the normal link gesture without taking keyboard focus
                -- or treating chat, macro or other edit-box input as a search.
                if not ui.HasFocusedSearch() then
                    if not DirectLinks() or _G.GetCurrentKeyBoardFocus() or not _G.IsModifiedClick("CHATLINK") then return end
                end
                View.InsertLink(link, nil)
            elseif ui.HasFocusedSearch() and addon.GuildServiceView and addon.GuildServiceView.InsertLink then
                addon.GuildServiceView.InsertLink(link)
            end
        end)
    end
    local processor = TooltipDataProcessor
    local kind = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if not (processor and processor.AddTooltipPostCall and kind) then return end
    processor.AddTooltipPostCall(kind, function(self, data)
        if settings.guildLootTooltips == false or self ~= GameTooltip then return end
        local ref, bound, bag, recipe = TooltipItem(self, data)
        if not ref and not recipe then return end
        local guild = addon.GuildFinder.GuildScope()
        if recipe then
            local learners = guild and VendorLearners(recipe, nil, data)
            if learners and learners.guild > 0 then AddSuggestion(self, learners) end
            return
        end
        if bag and SupplyAdvice(self, ref, guild) then return end
        if not guild then return end
        local key = AdviceKey(ref, bound, bag)
        local result = tooltipCache[key]
        if result == nil then ScanTooltip(self, data, ref, bound, key, bag)
        elseif result then AddLootAdvice(self, data, result) end
    end)
end
