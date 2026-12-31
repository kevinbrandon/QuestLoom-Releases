local _, addon = ...
local View = {}
addon.GuildServiceView = View
local ui, present, finder = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildFinder
local craft, knowledge = addon.GuildCrafting, addon.ProfessionKnowledge
local EMPTY = {}
local priorities = { [0] = "Low", "Normal", "High", "Urgent" }

function View.DescribeConfig(menu, options, bags)
    local guild = menu:CreateButton("Guild")
    guild:CreateTitle("Guild Info")
    guild:CreateButton("Guild overview", function() View.Show("overview", true) end)
    guild:CreateButton("Sharing permissions", function() View.Show("configuration", true) end)
    guild:CreateButton("My inventories and recipes", function() addon.GuildFinderView.ShowAlts(nil, true) end)
    guild:CreateDivider()
    local login = guild:CreateCheckbox("Show guild overview at login", function()
        return finder.GuildSettings() ~= nil and options.guildLoginSummary == true
    end, function() options.guildLoginSummary = not options.guildLoginSummary end)
    login:SetEnabled(function() return finder.GuildSettings() ~= nil end)
    bags = bags or guild
    if addon.GuildLootView then
        bags:CreateCheckbox("Show guild loot suggestions in item tooltips", function() return options.guildLootTooltips ~= false end, function()
            options.guildLootTooltips = options.guildLootTooltips == false
            addon.GuildLootView.UpdateRoster()
        end)
        local mail = bags:CreateCheckbox("Fill mail recipient from guild loot suggestions", function()
            return options.guildLootTooltips ~= false and options.guildMailAutofill ~= false
        end, function() options.guildMailAutofill = options.guildMailAutofill == false end)
        mail.hint = "When QuestLoom suggests a recipient, it adds a short note to an empty message. You can edit both before sending."
        mail:SetEnabled(function() return options.guildLootTooltips ~= false end)
        local prefer = bags:CreateCheckbox("Prefer my characters for mail", function()
            return options.guildMailPreferAlts ~= false
        end, function() options.guildMailPreferAlts = options.guildMailPreferAlts == false end)
        prefer:SetEnabled(function() return options.guildLootTooltips ~= false and options.guildMailAutofill ~= false end)
    end
    bags:CreateCheckbox("Show vendor and auction values in Loot", function() return options.guildLootSaleValues == true end,
        function() options.guildLootSaleValues = not options.guildLootSaleValues or nil end)
    if addon.GuildPermissions then guild.build = addon.GuildPermissions.DescribeConfig end
end

local function BankStatus(record)
    if not (record and record.bank) then return "Open your personal bank for the first scan." end
    if addon.QuestItems and addon.QuestItems.Get().bankLive then return "Live bank inventory" end
    return "Last bank scan · " .. present.Age(record.bank.at)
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

local function ProfitLabel(sale)
    if not sale.profit then return "No estimate" end
    if sale.profit == 0 then return "Break even" end
    return (sale.profit > 0 and "|cff8fe3a1+" or "|cffff8585") .. Coins(sale.profit) .. "|r"
end

local function SaleReason(sale)
    return sale.reason .. (sale.missing and " · " .. present.Item(sale.missing) or "")
end

local function SaleDetail(sale)
    if not sale.profit then
        return { { title = SaleReason(sale), meta = "Check your profession and visit your auction house.", wrap = true } }
    end
    return {
        { title = "Estimated profit per craft", right = ProfitLabel(sale), heading = true },
        { title = "Sale value", right = Coins(sale.gross),
            meta = ("%d minimum yield × %s each"):format(sale.units, Coins(sale.unit)) },
        { title = ("Auction cut (%d%%)"):format(sale.cut), right = Coins(-sale.fee) },
        { title = "All materials", right = Coins(-sale.cost), meta = "Includes owned stock at the lowest available buyout." },
        { title = "Oldest price · " .. present.Age(sale.oldest),
            meta = "Assumes a successful sale at the last scanned buyout. Relisting costs excluded.", wrap = true },
    }
end

local function RecipeSourceRows(rows, entry, market)
    rows[#rows + 1] = { title = "Learn this recipe", heading = true,
        meta = "Recipe purchase is a one-time cost, excluded from profit per craft.", wrap = true }
    local locations = addon.QuestieLocations
    local items, status
    if locations and locations.RecipeSources then
        items, status = locations.RecipeSources(entry.spell, entry.profession, entry.name, ui.Refresh)
    end
    if not items or #items == 0 then
        rows[#rows + 1] = { title = status == "loading" and "Looking up recipe sources…" or "No recipe item recorded",
            meta = status == "unavailable" and "Enable QuestieDB or ForeverDB for recipe sources." or nil }
        return
    end
    local pins = addon.MinimapServices
    local selected = pins.RecipeWaypoint()
    for _, item in ipairs(items) do
        local quote = craft.RecipeBuyout(market, item.id)
        rows[#rows + 1] = { title = item.name, link = "item:" .. item.id,
            right = quote and Coins(quote.unit) or nil, wrap = true,
            meta = quote and ("AH buyout seen · " .. present.Age(quote.at) .. " · Check availability")
                or (market and "No recent AH buyout for this recipe" or "Enable auction prices to check recipe buyouts") }
        for _, source in ipairs(item.sources) do
            local point = source.point
            local row = { title = source.label, meta = "Location unknown", wrap = true }
            if point then
                local label = ("%s · %.1f, %.1f"):format(present.Zone(point.mapID) or ("Map " .. point.mapID), point.x*100, point.y*100)
                local pinned = selected and selected.spell == entry.spell and selected.mapID == point.mapID
                    and selected.x == point.x and selected.y == point.y
                row.meta = source.label .. " · " .. label
                row.title = pinned and "Unpin" or "Waypoint"
                row.button = row.title
                row.action = function()
                    if pinned then pins.SetRecipeWaypoint(nil)
                    else
                        pins.SetRecipeWaypoint({ mapID = point.mapID, x = point.x, y = point.y, spell = entry.spell,
                            name = item.name, detail = source.label .. " · " .. label })
                    end
                end
            end
            rows[#rows + 1] = row
        end
    end
end

local function RecipeDetail(state, entry, record, stock, exact, market)
    local rows = entry.sale and SaleDetail(entry.sale) or {}
    if entry.unlearned then RecipeSourceRows(rows, entry, market) end
    local spell, recipe = entry.spell, entry.recipe
    local materials = recipe and recipe.crafting
    if not materials and knowledge.CraftingDetails then materials=knowledge.CraftingDetails(spell,recipe or {}) end
    local count = state.count or 1
    if not exact or materials then
        rows[#rows + 1] = CountStepper("Crafts", count, function(value) state.count = value end, 1000)
        rows[#rows + 1] = present.Check("Include bank", state.useBank == true,
            function() state.useBank = not state.useBank or nil end, BankStatus(record))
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
                if plan.cost then rows[#rows + 1] = { title = (entry.sale and "Missing materials " or "Estimated cost ") .. Coins(plan.cost), meta = "Auction observations" } end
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
            if row.snapshot and row.snapshot.unverified then title = "Via guildmate · unverified" end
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

local function RecordRecipes(record, entries, shared)
    local professions = {}
    for _, skill in ipairs(record and knowledge.List(record) or EMPTY) do
        if not shared then professions[#professions + 1] = { label = skill.name, value = skill.id } end
        for spell, recipe in pairs(skill.skill.recipes or EMPTY) do
            if not shared or shared[spell] == skill.id then ResolveEntry(entries, spell, skill.id, recipe, skill) end
        end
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

function View.ShowRecipes(identity, profession)
    ui.Clear(ui.State("Crafting"), { remote=true, crafter=identity, profession=profession })
    ui.Open("Crafting")
end

local function BackToCharacter()
    ui.Clear(ui.State("Crafting"))
    ui.Open("Characters")
end

local function RecipeRow(state, entry, meta, options)
    options.link = entry.recipe and knowledge.RecipeLink(entry.spell, entry.recipe) or "spell:" .. entry.spell
    options.selected = state.selected == entry.spell
    return present.Result(entry.spell, entry.name, meta, function()
        state.selected, state.detailAnchor = entry.spell, {}
    end, options)
end

local function PersonalRecipes(state, results, choices, selected)
    local groups, rows = {}, {}
    for _, entry in ipairs(results) do
        local id = entry.profession
        local group = groups[id]
        if not group then
            group = { ready = 0, rank = knowledge.RankLabel(entry.skill.skill) }
            groups[id] = group
        end
        if (entry.maximum or 0) > 0 then group.ready = group.ready + 1 end
        group[#group + 1] = entry
    end

    -- Reveal matches without changing which professions the player collapsed.
    local filtered = (state.query or "") ~= "" or state.profession or state.craftable
    state.collapsed = state.collapsed or {}
    for _, choice in ipairs(choices) do
        local id = choice.value
        local group = groups[id]
        if group then
            local folded = not filtered and state.collapsed[id]
            local prefix = filtered and "" or folded and "+  " or "–  "
            local header = { key = "profession:" .. id, heading = true,
                title = prefix .. choice.label .. " · " .. group.rank,
                right = ("%d of %d craftable"):format(group.ready, #group) }
            rows[#rows + 1] = header
            if not filtered then
                header.action = function()
                    state.collapsed[id] = not folded or nil
                    if selected and selected.profession == id then state.selected, state.detailAnchor = nil, {} end
                end
            end
            if not folded then
                for _, entry in ipairs(group) do
                    local count = entry.maximum
                    local options = { indent = 24, compact = true }
                    if count and count > 0 then options.right = "|cff8fe3a1" .. count .. " craftable|r"
                    else options.hint = count and "Missing reagents" or "Scan needed" end
                    rows[#rows + 1] = RecipeRow(state, entry, nil, options)
                end
            end
        end
    end
    return rows
end

-- Guild recipe pages may carry only the spell and profession. Prefer a
-- scanned output, then ask the client for the result of the shared spell.
local function ItemCategory(entry)
    local output = knowledge.RecipeOutput(entry.spell, entry.recipe)
    if output and C_Item and C_Item.GetItemInfoInstant then
        local _, kind, sub = C_Item.GetItemInfoInstant(output)
        if (not issecretvalue or not issecretvalue(kind)) and type(kind) == "string" and kind ~= "" then
            if (not issecretvalue or not issecretvalue(sub)) and type(sub) == "string" and sub ~= "" and sub ~= kind then
                return kind .. " · " .. sub
            end
            return kind
        end
    end
    return entry.skill and entry.skill.name or entry.profession and knowledge.SkillLabel(entry.profession) or "Other recipes"
end

local function CategoryRows(state, recipes)
    local names, groups, rows = {}, {}, {}
    for _, row in ipairs(recipes) do
        local name = row.category
        if not groups[name] then
            groups[name] = {}
            names[#names+1] = name
        end
        local group = groups[name]
        group[#group+1] = row
    end
    table.sort(names)
    local filtered = (state.query or "") ~= "" or state.profession or state.craftable
    state.foldedItems = state.foldedItems or {}
    for _, name in ipairs(names) do
        local group = groups[name]
        local folded = not filtered and state.foldedItems[name]
        local header = {key="items:"..name, heading=true, title=(filtered and "" or folded and "+  " or "–  ")..name,
            right=#group .. (#group == 1 and " recipe" or " recipes")}
        if not filtered then
            header.action = function()
                state.foldedItems[name] = not folded or nil
                for _, row in ipairs(group) do
                    if row.key == state.selected then state.selected, state.detailAnchor = nil, {} end
                end
            end
        end
        rows[#rows+1] = header
        if not folded then
            for _, row in ipairs(group) do rows[#rows+1] = row end
        end
    end
    return rows
end

local function SharedRecipes(state, results, member)
    local rows = {}
    for _, entry in ipairs(results) do
        local label = entry.skill and entry.skill.name or entry.profession and knowledge.SkillLabel(entry.profession) or "Profession unknown"
        local count, who = entry.maximum
        if member then
            local note = member.snapshot
            who = note.unverified and "Via guildmate · unverified" or present.Age(note.recipeTimes and note.recipeTimes[entry.spell] or note.observedAt)
        else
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
        end
        rows[#rows + 1] = RecipeRow(state, entry, label .. " · " .. who, {
            category = not member and ItemCategory(entry) or nil, indent = not member and 24 or nil,
            icon = entry.icon, right = count and (count .. " with your stock") or "Materials unknown" })
    end
    return member and rows or CategoryRows(state, rows)
end

local listening
local function SaleRows(state, results, market)
    local db = addon.AuctionMarket or _G.AuctionDB
    if db and not listening and db.Listen then
        listening = pcall(db.Listen, db, "SCAN_DATA", function()
            if ui.Current() == "Crafting" and ui.State("Crafting").selling then ui.Refresh() end
        end)
    end
    if #results == 0 then
        return { { title = "No sellable recipes match.", meta = "Open your professions to scan learned recipes or clear the filters." } }
    end
    local rows = { { heading = true, title = market and ("Estimated profit per craft · " .. market.house) or "Auction prices unavailable",
        meta = market and "AH buyouts from the last 7 days, after materials and the auction cut."
            or "Enable prices under Auction and visit your auction house.", wrap = true } }
    for _, entry in ipairs(results) do
        local sale = entry.sale
        local meta = sale.profit and ("Materials " .. Coins(sale.cost) .. " · " .. present.Age(sale.oldest)) or SaleReason(sale)
        if entry.unlearned then meta = "|cffffcf63Unlearned|r · " .. meta
        elseif (entry.maximum or 0) > 0 then meta = meta .. " · " .. entry.maximum .. " craftable" end
        rows[#rows + 1] = RecipeRow(state, entry, meta, { icon = entry.icon, right = ProfitLabel(sale), wrap = true })
    end
    return rows
end

local function Crafting(state)
    local remote = state.remote == true
    local selling = not remote and state.selling == true
    local market = selling and craft.SaleContext()
    local roster = remote and finder.Profiles("")
    local member, shared
    if state.crafter then
        -- Re-read the same character on each refresh so a withdrawal or a
        -- roster change never leaves a cached book or another crafter's rows.
        for _, row in ipairs(roster) do
            if row.identity == state.crafter then member = row break end
        end
        shared = member and member.snapshot and member.snapshot.recipes
        if not shared or not next(shared) then
            return { title="Shared recipes", rows={{title="Recipes no longer available",
                meta="This character has no shared recipe list in the current roster.", wrap=true}},
                controls={{label="Back to character", action=BackToCharacter}}, back=BackToCharacter }
        end
        roster = { member }
    end
    local record = addon.CharacterStorage.Current()
    local stock = craft.Stock(craft.Sources(record, state.useBank))
    local entries, results = {}, {}
    local choices = RecordRecipes(record, entries, shared)
    if remote then
        GuildRecipes(entries, roster)
        local seen = {}
        for _, choice in ipairs(choices) do seen[choice.value] = true end
        for _, entry in pairs(entries) do
            if entry.profession and not seen[entry.profession] then
                choices[#choices + 1] = { label = knowledge.SkillLabel(entry.profession) or "Shared profession", value = entry.profession }
                seen[entry.profession] = true
            end
        end
    end
    table.sort(choices, function(a,b) return a.label < b.label end)
    table.insert(choices, 1, { label = "All professions", value = false })
    local query = state.query or ""
    local spell = tonumber(query:match("spell:(%d+)") or query:match("enchant:(%d+)"))
    local item = addon.GuildGear.ItemID(query)
    if spell and remote and not member and not entries[spell] then ResolveEntry(entries, spell) end
    local selected
    for _, entry in pairs(entries) do
        if (not state.profession or state.profession == entry.profession) and RecipeMatches(entry, query, spell, item) then
            entry.unlearned = selling and entry.recipe and entry.recipe.learned == false
            if remote or entry.recipe and entry.recipe.learned or entry.unlearned and not state.craftable and not state.learnedOnly then
                local details = entry.recipe and entry.recipe.crafting
                if selling then entry.sale = craft.SaleEstimate(details, market) end
                local include = not selling or entry.sale
                local count = include and not entry.unlearned and craft.Maximum(details, stock)
                if include and (not state.craftable or (count and count > 0 and (not remote or #entry.people>0))) then
                    entry.maximum = count
                    results[#results + 1] = entry
                    if state.selected == entry.spell then selected = entry end
                end
            end
        end
    end
    table.sort(results, function(a, b)
        if selling then
            local profitA, profitB = a.sale.profit or -math.huge, b.sale.profit or -math.huge
            if profitA ~= profitB then return profitA > profitB end
        elseif not remote then
            local readyA, readyB = (a.maximum or 0) > 0, (b.maximum or 0) > 0
            if readyA ~= readyB then return readyA end
        end
        if a.name ~= b.name then return a.name < b.name end
        return a.spell < b.spell
    end)
    local rows = selling and SaleRows(state, results, market)
        or remote and SharedRecipes(state, results, member) or PersonalRecipes(state, results, choices, selected)
    if #rows == 0 and member then
        rows[1] = { title="No shared recipes match.", meta="Try another search or clear the filters." }
    elseif #rows == 0 then
        rows[1] = { title = remote and "Recipe unknown" or "No scanned recipes match.",
            meta = remote and "Try a recipe link or ask a guildmate to share a scanned page." or "Open your profession window to scan recipes.", wrap = true }
    end
    local controls = {
        member and { label="Back to character", action=BackToCharacter } or
            { label = "What I can make", selected = not remote and not selling, action = function()
                state.remote, state.selling, state.selected, state.anchor = nil, nil, nil, {}
            end },
        { label = "Find a crafter", selected = remote and not member, action = function()
            if member then ui.Clear(state, { remote=true })
            else state.remote, state.selling, state.selected, state.anchor = true, nil, nil, {} end
        end },
        { label = state.profession and knowledge.SkillLabel(state.profession) or (member and "All professions" or "Profession"),
            filter = not member, selected = state.profession, action = function()
            ui.Picker("Choose a profession", choices, function(value) state.profession, state.anchor, state.selected = value or nil, {}, nil end)
        end },
        { label = "Craftable only", filter = true, selected = state.craftable, hint = "Uses your current stock and known ingredients.",
            action = function() state.craftable = not state.craftable or nil end },
        { label = "Clear filters", filter = true, action = function() ui.Clear(state, { remote = remote, selling = selling, crafter = state.crafter }) end },
    }
    if selling then
        table.insert(controls, #controls, { label = "Learned only", filter = true, selected = state.learnedOnly,
            action = function() state.learnedOnly, state.anchor = not state.learnedOnly or nil, {} end })
        local pins = addon.MinimapServices
        if pins and pins.RecipeWaypoint() then
            controls[#controls + 1] = { label = "Clear waypoint", action = function() pins.SetRecipeWaypoint(nil) end }
        end
    end
    if not member then
        table.insert(controls, 2, { label = "What I can sell", selected = selling, action = function()
            state.remote, state.selling, state.selected, state.anchor = nil, true, nil, {}
        end })
    end
    return { title = member and ("Recipes · "..member.name) or remote and "Find a crafter" or selling and "What I can sell" or "What I can make",
        back = member and not selected and BackToCharacter or nil, search = "Search recipe, result item or recipe link",
        rows = rows, controls = controls, detail = selected and RecipeDetail(state, selected, record, stock, remote and selected.people or nil, market) }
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
    state.item, state.slot, state.message = nil, nil, "Request saved. Review material sharing in Sharing > Character data."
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
                end, "Reputation sharing includes every standing in the catalog.", not settings)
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
