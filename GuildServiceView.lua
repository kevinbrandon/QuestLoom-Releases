local _, addon = ...
local View = {}
addon.GuildServiceView = View
local ui, present, finder = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildFinder
local craft, knowledge = addon.GuildCrafting, addon.ProfessionKnowledge
local EMPTY = {}
local priorities = { [0] = "Low", "Normal", "High", "Urgent" }

local function ToggleLogin()
    local settings = finder.GuildSettings()
    if settings then settings.loginSummary = not settings.loginSummary or nil end
end

function View.DescribeConfig(menu, options)
    local guild = menu:CreateButton("Guild")
    guild:CreateTitle("Guild Match Maker")
    guild:CreateButton("Open Guild Match Maker", function() addon.GuildFinderView.Show(true) end)
    guild:CreateButton("Guild overview", function() View.Show("overview", true) end)
    guild:CreateButton("Sharing permissions", function() View.Show("configuration", true) end)
    guild:CreateDivider()
    local login = guild:CreateCheckbox("Show guild overview at login", function()
        local settings = finder.GuildSettings()
        return settings ~= nil and settings.loginSummary == true
    end, ToggleLogin)
    login:SetEnabled(function() return finder.GuildSettings() ~= nil end)
    if addon.GuildLootView then
        guild:CreateCheckbox("Show guild loot suggestions in item tooltips", function() return options.guildLootTooltips == true end, function()
            options.guildLootTooltips = not options.guildLootTooltips or nil
            addon.GuildLootView.UpdateRoster()
        end)
    end
end

local function BankAccessible()
    return addon.QuestItems and addon.QuestItems.Get().bankLive == true
end

local function CountStepper(label, count, step, maximum)
    local function Set(value) step(math.min(maximum, math.max(1, math.floor(value)))) end
    return { key = label, title = label, right = tostring(count), count = count, setCount = Set,
        step = function(delta) Set(count + delta) end, atMin = count <= 1, atMax = count >= maximum }
end

local function Coins(copper)
    return addon.QuestGold.Coins(copper)
end

local function Waypoint(vendor)
    local api, point = C_Map, _G.UiMapPoint
    if not (api and api.CanSetUserWaypointOnMap and api.SetUserWaypoint and point and point.CreateFromCoordinates and vendor.mapID
        and type(vendor.x) == "number" and type(vendor.y) == "number") then return end
    local ok, allowed = pcall(api.CanSetUserWaypointOnMap, vendor.mapID)
    if not ok or allowed ~= true then return end
    local made, location = pcall(point.CreateFromCoordinates, vendor.mapID, vendor.x, vendor.y)
    if made and location then pcall(api.SetUserWaypoint, location) end
end

local function ShoppingDelta(spell, needed)
    local settings = finder.GuildSettings()
    if not settings then return end
    local delta = craft.ShoppingDelta(settings, spell, needed)
    local lines = {}
    for _, row in ipairs(delta) do
        lines[#lines + 1] = { title = present.Item(row.item), right = "+" .. row.quantity, meta = ("Shopping total %d"):format(row.total) }
    end
    if #delta == 0 then lines[1] = { title = "These missing materials are already on your list." }
    else lines[#lines + 1] = present.Action("Add materials", function() craft.AcceptDelta(settings, delta) ui.Escape() end) end
    ui.Popup("Review shopping changes", lines)
end

local function RecipeDetail(state, entry, record, stock, bank, exact)
    local rows = {}
    local spell, recipe = entry.spell, entry.recipe
    local materials = recipe and recipe.crafting
    if not materials and knowledge.CraftingDetails then materials=knowledge.CraftingDetails(spell,recipe or {}) end
    local count = state.count or 1
    if not exact or materials then
        rows[1] = CountStepper("Crafts", count, function(value) state.count = value end, 1000)
        rows[2] = present.Check("Use open bank", bank and state.useBank == true,
            function() state.useBank = not state.useBank or nil end, bank and nil or "Open your personal bank to include its current stock.", not bank)
        if materials then
            local plan = craft.PlanStock(materials, count, stock, craft.Price)
            if plan then
                for _, reagent in ipairs(plan.materials) do
                    local names = {}
                    for _, id in ipairs(reagent.items) do names[#names + 1] = present.Item(id) end
                    local label = #names > 0 and table.concat(names, " or ") or reagent.name or "Reagent needs review"
                    rows[#rows + 1] = { title = label, right = reagent.missing .. " missing",
                        meta = ("%d required · %d available"):format(reagent.quantity, reagent.available), wrap = true,
                        link = reagent.items[1] and ("item:" .. reagent.items[1]) or nil }
                end
                if plan.minimum then rows[#rows + 1] = { title = ("%d–%d items produced"):format(plan.minimum, plan.maximum or plan.minimum) } end
                if plan.cost then rows[#rows + 1] = { title = "Estimated cost " .. Coins(plan.cost), meta = "AuctionDB observations" } end
                for _, price in ipairs(plan.deficits) do
                    if price.unit then rows[#rows + 1] = { title = present.Item(price.id), right = Coins(price.unit), meta = present.Age(price.at) } end
                end
                if plan.uncertain then rows[#rows + 1] = { title = "Check currencies and unrecognized reagents at the profession window.", wrap = true } end
                if #plan.deficits > 0 then rows[#rows + 1] = present.Action("Review missing materials",
                    function() ShoppingDelta(spell, plan.deficits) end, "Review the exact additions before saving.") end
                for _, alt in ipairs(addon.CharacterStorage.Characters()) do
                    if not alt.current and #plan.deficits > 0 then
                        local savedStock = craft.Stock(craft.Sources(alt.record, true))
                        for _, deficit in ipairs(plan.deficits) do
                            local known = savedStock[deficit.id]
                            if known and known > 0 then
                                local scan = alt.record.bags and alt.record.bags.at or alt.record.bank and alt.record.bank.at
                                rows[#rows + 1] = { title = addon.CharacterStorage.CharacterName(alt.record) .. " · " .. present.Item(deficit.id),
                                    right = tostring(known), meta = "Saved alt bags or bank · " .. present.Age(scan), wrap = true }
                            end
                        end
                    end
                end
            end
        else rows[#rows + 1] = { title = "Open your profession window to scan recipes.", wrap = true } end
        if record and record.bags then rows[#rows + 1] = { title = "Bags last scanned · " .. present.Age(record.bags.at) } end
    end
    if exact then
        if not materials then rows[#rows+1]={title="Ingredients unavailable",meta="Open the profession window to load recipe details."} end
        if #exact == 0 then rows[#rows + 1] = { title = "Recipe unknown", meta = "No guildmate has recorded knowledge for this recipe." } end
        for _, entryRow in ipairs(exact) do
            local row = entryRow.row
            local title, at = craft.Status(row, spell, entry.profession)
            rows[#rows + 1] = { title = row.name, right = present.Presence(row),
                meta = title .. " · " .. present.Age(at), wrap = true }
            if present.CanWhisper(row) then rows[#rows + 1] = present.Action("Whisper " .. row.name, function() present.Whisper(row) end) end
        end
    end
    for _, vendor in ipairs(addon.ProfessionRoutes and addon.ProfessionRoutes.KnownOffers(entry.name) or EMPTY) do
        rows[#rows + 1] = present.Action("Vendor · " .. vendor.name, function()
            ui.Confirm("Set vendor waypoint", "Set a map waypoint for the observed offer from " .. vendor.name .. "?", "Set waypoint",
                function() Waypoint(vendor) end)
        end, "Recipe seen " .. present.Age(vendor.at) .. (vendor.price and " · " .. Coins(vendor.price) or ""),
            not (C_Map and C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap and _G.UiMapPoint and vendor.mapID))
    end
    return { title = entry.name, rows = rows }
end

local function ResolveEntry(entries, spell, profession, recipe, skill)
    local entry = entries[spell]
    if not entry then
        local name, icon = present.Recipe(spell)
        entry = { spell = spell, name = recipe and recipe.name or name, icon = icon, profession = profession,
            recipe = recipe, skill = skill, people = {} }
        entries[spell] = entry
    end
    return entry
end

local function RecordRecipes(record, entries)
    local professions = {}
    for _, skill in ipairs(record and knowledge.List(record) or EMPTY) do
        professions[#professions + 1] = { label = skill.name, value = skill.id }
        for spell, recipe in pairs(skill.skill.recipes or EMPTY) do ResolveEntry(entries, spell, skill.id, recipe, skill) end
    end
    return professions
end

local function GuildRecipes(entries, roster)
    for _, row in ipairs(roster) do
        for spell, profession in pairs(row.snapshot and row.snapshot.recipes or EMPTY) do
            local entry = ResolveEntry(entries, spell, profession)
            entry.people[#entry.people + 1] = { row = row }
        end
    end
end

local function RecipeMatches(entry, query, wantedSpell, wantedItem)
    local output = entry.recipe and entry.recipe.crafting and entry.recipe.crafting.outputID
    if wantedSpell then return wantedSpell == entry.spell end
    if wantedItem then return wantedItem == output end
    return present.NameMatches(query, entry.name) or output and present.NameMatches(query, present.Item(output))
end

local function Crafting(state)
    local remote = state.remote == true
    local record, bank = addon.CharacterStorage.Current(), BankAccessible()
    local stock = craft.Stock(craft.Sources(record, bank and state.useBank))
    local entries, results = {}, {}
    local choices = RecordRecipes(record, entries)
    if remote then
        GuildRecipes(entries, finder.Profiles(""))
        local seen = {}
        for _, choice in ipairs(choices) do seen[choice.value] = true end
        for _, entry in pairs(entries) do
            if entry.profession and not seen[entry.profession] then
                choices[#choices + 1] = { label = knowledge.SkillLabel(entry.profession) or "Shared profession", value = entry.profession }
                seen[entry.profession] = true
            end
        end
    end
    table.insert(choices, 1, { label = "All professions", value = false })
    local query = state.query or ""
    local spell = tonumber(query:match("spell:(%d+)") or query:match("enchant:(%d+)"))
    local item = addon.GuildGear.ItemID(query)
    if spell and remote and not entries[spell] then ResolveEntry(entries, spell) end
    local selected
    for _, entry in pairs(entries) do
        if (not state.profession or state.profession == entry.profession) and RecipeMatches(entry, query, spell, item) then
            if remote or entry.recipe and entry.recipe.learned then
                local count = entry.recipe and craft.Maximum(entry.recipe.crafting, stock)
                if not state.craftable or (count and count > 0 and (not remote or #entry.people>0)) then
                    entry.maximum = count
                    results[#results + 1] = entry
                    if state.selected == entry.spell then selected = entry end
                end
            end
        end
    end
    table.sort(results, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.spell < b.spell
    end)
    local rows = {}
    for _, entry in ipairs(results) do
        local label = entry.skill and entry.skill.name or entry.profession and knowledge.SkillLabel(entry.profession) or "Profession unknown"
        local count, who = entry.maximum, addon.CharacterStorage.CharacterName(record or { name = "You" })
        if remote then
            local confirmed, description = 0, nil
            for _, person in ipairs(entry.people) do
                if craft.Status(person.row, entry.spell, entry.profession) == "Confirmed recipe" then
                    confirmed, description = confirmed + 1, person.row.name
                    for _,prof in ipairs(person.row.snapshot.professions or EMPTY) do
                        if addon.GuildManifest.latest.professions[prof.id]==entry.profession then
                            description=description.." · skill "..prof.skill
                        end
                    end
                end
            end
            who = confirmed == 1 and description or confirmed > 1 and (confirmed .. " confirmed crafters") or "Recipe unknown"
        elseif entry.skill then label = label .. " " .. knowledge.RankLabel(entry.skill.skill) end
        local right
        if remote then right=count and (count.." with your stock") or "Materials unknown"
        else right = count and (count > 0 and count .. " craftable" or "Missing reagents") or "Scan needed" end
        rows[#rows + 1] = present.Result(entry.spell, entry.name, label .. " · " .. who, function()
            state.selected, state.detailAnchor = entry.spell, {}
        end, { icon = entry.icon, link = entry.recipe and knowledge.RecipeLink(entry.spell, entry.recipe) or "spell:" .. entry.spell,
            selected = state.selected == entry.spell,
            right = right })
    end
    if #rows == 0 then
        rows[1] = { title = remote and "Recipe unknown" or "No scanned recipes match.",
            meta = remote and "Try a recipe link or ask a guildmate to share a scanned page." or "Open your profession window to scan recipes.", wrap = true }
    end
    local controls = {
        { label = "What I can make", selected = not remote, action = function() state.remote, state.selected, state.anchor = nil, nil, {} end },
        { label = "Find a crafter", selected = remote, action = function() state.remote, state.selected, state.anchor = true, nil, {} end },
        { label = state.profession and knowledge.SkillLabel(state.profession) or "Profession", filter = true, selected = state.profession, action = function()
            ui.Picker("Choose a profession", choices, function(value) state.profession, state.anchor = value or nil, {} end)
        end },
        { label = "Craftable only", filter = true, selected = state.craftable, hint = "Uses your current stock and known ingredients.",
            action = function() state.craftable = not state.craftable or nil end },
        { label = "Clear filters", filter = true, action = function() ui.Clear(state, { remote = remote }) end },
    }
    return { title = remote and "Find a crafter" or "What I can make", search = "Search recipe, result item or recipe link",
        rows = rows, controls = controls, detail = selected and RecipeDetail(state, selected, record, stock, bank, remote and selected.people or nil) }
end

local function NewMaterial(state, id)
    state.item, state.slot, state.quantity, state.priority, state.selected = id, nil, 1, 1, nil
end

local function Changed(saved)
    saved.requestsAt = GetServerTime and GetServerTime() or time()
    if addon.GuildExchange then addon.GuildExchange.Mark("settings") end
end

local function SaveRequest(saved, state)
    local list = saved.materialRequests or {}
    local slot = state.slot
    for i, request in ipairs(list) do if request.item == state.item then slot = i break end end
    if not slot and #list >= 20 then
        state.message = "Edit or remove one of the 20 existing requests before adding another."
        return
    end
    list[slot or #list + 1] = { item = state.item, quantity = state.quantity or 1 }
    saved.materialRequests, saved.materialPriority = list, state.priority or 1
    Changed(saved)
    state.item, state.slot, state.message = nil, nil, "Request saved locally. Choose who can see it in Sharing."
    ui.InvalidateEquipment()
end

local function Materials(state)
    local saved, data = finder.GuildSettings(), addon.GuildManifest.latest
    local rows, detail = {}, nil
    local controls = {
        { label = "Guild requests", selected = not state.mine and not state.shopping, action = function() state.mine, state.selected, state.shopping = nil, nil, nil end },
        { label = "My requests", selected = state.mine, action = function() state.mine, state.selected, state.shopping = true, nil, nil end },
    }
    if state.mine then
        rows[#rows + 1] = { title = "Choose materials to request.", meta = "Requests expire after 24 hours. Saving renews your list.", wrap = true }
        if not saved then return { title = "My requests", rows = rows, controls = controls } end
        controls[#controls + 1] = { label = "Choose material", action = function()
            local choices = {}
            for _, id in ipairs(data.materials) do
                addon.GuildGear.Request(id)
                local name, icon = present.Item(id)
                choices[#choices + 1] = { label = name, icon = icon, value = id, link = "item:" .. id }
            end
            table.sort(choices, function(a, b) return a.label == b.label and a.value < b.value or a.label < b.label end)
            ui.Picker("Choose a material by name or link", choices, function(id) NewMaterial(state, id) end, function(link)
                local id = addon.GuildGear.ItemID(link)
                if not id then return false end
                NewMaterial(state, id)
                return true
            end)
        end }
        for i, request in ipairs(saved.materialRequests or EMPTY) do
            local name, icon = present.Item(request.item)
            rows[#rows + 1] = present.Result("request:" .. i, name, (priorities[saved.materialPriority or 0] or "Low") .. " priority", function()
                state.item, state.slot, state.quantity, state.priority = request.item, i, request.quantity, saved.materialPriority or 0
            end, { icon = icon, right = request.fulfilled and "Fulfilled" or tostring(request.quantity),
                link = "item:" .. request.item, selected = state.slot == i })
        end
        if state.item then
            local name = present.Item(state.item)
            local actions = { CountStepper("Quantity", state.quantity or 1, function(value) state.quantity = value end, 1000),
                present.Action("Priority · " .. priorities[state.priority or 1], function()
                    local choices = {}
                    for i = 0, 3 do choices[#choices + 1] = { label = priorities[i], value = i } end
                    ui.Picker("Material priority", choices, function(value) state.priority = value end)
                end, "Priority applies to all your requests."),
                present.Action("Save request", function() SaveRequest(saved, state) end),
            }
            if state.slot then
                local request = saved.materialRequests[state.slot]
                actions[#actions+1] = present.Check("Fulfilled", request.fulfilled, function()
                    request.fulfilled = not request.fulfilled or nil
                    Changed(saved)
                end, "Fulfilled requests are removed from your shared list.")
            end
            if state.slot then actions[#actions + 1] = present.Action("Remove request", function()
                table.remove(saved.materialRequests, state.slot)
                Changed(saved)
                state.item, state.slot = nil, nil
                ui.InvalidateEquipment()
            end) end
            detail = { title = name, rows = actions }
        end
    else
        for _, request in ipairs(craft.MaterialRequests(finder.Profiles(""))) do
            local name, icon = present.Item(request.item)
            local row = request.row
            local key = (row.identity or row.key or row.name) .. ":" .. request.item
            if present.NameMatches(state.query, name .. " " .. row.name) then
                local quantity = tostring(request.quantity)
                rows[#rows + 1] = present.Result(key, name, row.name .. " · " .. priorities[request.priority] .. " · " .. present.Age(request.at),
                    function() state.selected = key end, { icon = icon, right = quantity, selected = key == state.selected })
                if key == state.selected then
                    detail = { title = name, rows = {
                        { title = row.name, meta = priorities[request.priority] .. " priority · " .. present.Age(request.at), right = quantity },
                        present.Action("Add to shopping", function()
                            ui.Confirm("Review shopping addition", quantity .. " " .. name .. " for " .. row.name .. ".", "Add selected request",
                                function() craft.SelectRequest(saved, request) end)
                        end, "Adds only this request to your local list.", not (saved and row.identity)),
                        present.Action("Copy requester", function() ui.Copy("Copy donation recipient", row.name) end, "Arrange the donation manually."),
                    } }
                end
            end
        end
        if #rows == 0 then rows[1] = { title = "No shared material requests match." } end
        controls[#controls + 1] = { label = "Shopping list", selected = state.shopping, action = function() state.shopping = not state.shopping end }
        if state.shopping then
            rows, detail = {}, nil
            for _, row in pairs(saved and saved.shopping or EMPTY) do
                rows[#rows + 1] = { title = present.Item(row.item), meta = row.to and ("For " .. row.to) or "Crafting ingredients",
                    right = row.capped and "127+" or tostring(row.quantity) }
            end
            table.sort(rows, function(a, b) return a.title < b.title end)
            if #rows == 0 then rows[1] = { title = "Your shopping list is empty." } end
        end
    end
    if state.message then rows[#rows + 1] = { title = state.message, wrap = true } end
    return { title = state.mine and "My material requests" or state.shopping and "Shopping list" or "Guild material requests",
        search = not state.mine and not state.shopping and "Search materials or requester" or nil, controls = controls, rows = rows,
        detail = detail, back = state.mine and state.item and function() state.item = nil end or nil }
end

local function Reputation(state)
    local settings = finder.GuildSettings()
    local data = addon.GuildManifest.latest
    local values = addon.GuildServices.Reputation()

    local rows, detail = {}, nil
    for _, faction in ipairs(data.factions) do
        local name = present.Faction(faction)
        local tracked = settings and settings.reputationTargets and settings.reputationTargets[faction]
        if present.NameMatches(state.query, name) then
            rows[#rows + 1] = present.Result(faction, name, values[faction] and data.standings[values[faction]] or "Standing unavailable",
                function() state.selected = faction end, { right = tracked and "Tracking" or "", selected = state.selected == faction })
            if state.selected == faction then
                local target = { { title = name, meta = values[faction] and data.standings[values[faction]] or "Standing unavailable on this character." } }
                target[#target + 1] = { title = tracked and "Local target" or "Available to track" }
                local run = addon.GuildServices.ReputationRuns[faction]
                if run then target[#target + 1] = { title = "Activities · " .. run, wrap = true } end
                target[#target + 1] = present.Check("Track this faction", tracked, function()
                    settings.reputationTargets = settings.reputationTargets or {}
                    settings.reputationTargets[faction] = not tracked or nil
                    if addon.GuildExchange then addon.GuildExchange.Mark("settings") end
                    ui.InvalidatePreview()
                end, "Share reputation separately. The current catalog requires all its standings.", not settings)
                for _, peer in ipairs(finder.Profiles("")) do
                    local snapshot = peer.snapshot
                    local block = snapshot and snapshot.blocks.D
                    if block then
                        local version = addon.GuildManifest.Get(snapshot.revision)
                        for i, id in ipairs(version.factions) do
                            if id == faction and addon.GuildFlags.Has(block.pursuit, 2 ^ (8 - i)) then
                                target[#target + 1] = { title = peer.name, right = data.standings[block.standings[i] + 1],
                                    meta = "Shared target · " .. addon.GuildProfile.Age(snapshot) }
                            end
                        end
                    end
                end
                detail = { title = name, rows = target }
            end
        end
    end
    if #rows == 0 then rows[1] = { title = "No supported factions match." } end
    return { search = "Search factions", rows = rows, detail = detail,
        controls = { { label = "Sharing choices", action = function() ui.Open("Sharing") end } } }
end

local function Settings(state)
    local saved = finder.GuildSettings()
    local rows = {
        present.Check("Show guild overview at login", saved and saved.loginSummary, ToggleLogin,
            "The overview opens in the same window.", not saved),
        present.Check("Loot suggestions in item tooltips", ui.Preference("guildLootTooltips"), function()
            ui.Preference("guildLootTooltips", not ui.Preference("guildLootTooltips"))
            addon.GuildLootView.UpdateRoster()
        end),
        present.Check("Show vendor and auction values in Loot", ui.Preference("guildLootSaleValues"),
            function() ui.Preference("guildLootSaleValues", not ui.Preference("guildLootSaleValues")) end),
        present.Action("My inventories and recipes", function() ui.Open("My Characters") end),
        present.Action("Sharing settings", function() ui.Open("Sharing") end),
    }
    if addon.GuildPermissions then addon.GuildPermissions.Settings(rows,state) end
    return { rows = rows }
end

function View.InsertLink(link)
    local page = ui.Current()
    if page == "Crafting" and ui.Plain(link, "string") then
        local state = ui.State("Crafting")
        state.query, state.typed, state.selected, state.anchor = link, link, nil, {}
        ui.SetQuery(page, link)
        ui.Draw()
    elseif page == "Materials" then
        local id = addon.GuildGear.ItemID(link)
        if id then
            local state = ui.State("Materials")
            state.mine = true
            NewMaterial(state, id)
            ui.Draw()
        end
    end
end

function View.Show(mode, fromConfig)
    if mode == "configuration" then ui.Open("Sharing", fromConfig)
    elseif mode == "crafting" then ui.Open("Crafting", fromConfig)
    else ui.Open("Overview", fromConfig) end
end
function View.Refresh() ui.Refresh() end

ui.Register("Crafting", Crafting)
ui.Register("Materials", Materials)
ui.Register("Reputation", Reputation)
ui.Register("Settings", Settings)
