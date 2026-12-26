local _, addon = ...
local Crafting = {}
addon.GuildCrafting = Crafting
local EMPTY = {}

local function Number(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "number" and value == value and value >= 0 and value < 2 ^ 31
end

function Crafting.Sources(record, includeBank)
    local sources = {}
    if record and record.bags then sources[#sources + 1] = { key = "bags", snapshot = record.bags } end
    if includeBank and record and record.bank then sources[#sources + 1] = { key = "bank", snapshot = record.bank } end
    return sources
end

function Crafting.Stock(sources)
    local counts, used = {}, {}
    for _, source in ipairs(sources or EMPTY) do
        if source.key and not used[source.key] then
            used[source.key] = true
            for _, container in ipairs(source.snapshot and source.snapshot.containers or EMPTY) do
                for _, item in pairs(container.items or EMPTY) do
                    if Number(item.id) and item.id > 0 and Number(item.count) then
                        counts[item.id] = (counts[item.id] or 0) + item.count
                    end
                end
            end
        end
    end
    return counts
end

function Crafting.PlanStock(details, crafts, original, price)
    if not details or type(details.materials) ~= "table" or not Number(crafts) or crafts < 1 or crafts > 1000 or crafts % 1 ~= 0 then return end
    local stock, missing, requirements = {}, {}, {}
    for id, count in pairs(original or EMPTY) do stock[id] = count end
    local uncertain = false
    local ordered = {}
    for _, material in ipairs(details.materials) do ordered[#ordered + 1] = material end
    table.sort(ordered, function(a, b) return #(a.items or EMPTY) < #(b.items or EMPTY) end)
    for _, material in ipairs(ordered) do
        if not Number(material.quantity) or material.quantity < 1 then return end
        local needed = material.quantity * crafts
        local ids = material.items or EMPTY
        local requirement = { items = ids, quantity = needed, currency = material.currency, name = material.name }
        requirements[#requirements + 1] = requirement
        for _, id in ipairs(ids) do
            local used = math.min(needed, stock[id] or 0)
            stock[id], needed = (stock[id] or 0) - used, needed - used
        end
        requirement.available, requirement.missing = requirement.quantity - needed, needed
        if needed > 0 then
            local id = ids[1]
            if id then missing[id] = (missing[id] or 0) + needed else uncertain = true end
        end
    end
    local deficits, total, fullyPriced = {}, 0, not uncertain
    for id, count in pairs(missing) do
        local unit, at
        if price then unit, at = price(id) end
        if Number(unit) and unit > 0 and Number(at) then total = total + unit * count
        else unit, at, fullyPriced = nil, nil, false end
        deficits[#deficits + 1] = { id = id, count = count, unit = unit, at = at }
    end
    table.sort(deficits, function(a, b) return a.id < b.id end)
    local minimum, maximum = details.yieldMin, details.yieldMax
    return { materials = requirements, deficits = deficits, uncertain = uncertain, cost = fullyPriced and total or nil,
        canCraft = #deficits == 0 and not uncertain, minimum = Number(minimum) and minimum * crafts or nil,
        maximum = Number(maximum) and maximum * crafts or nil }
end

function Crafting.Plan(details, crafts, sources, price)
    return Crafting.PlanStock(details, crafts, Crafting.Stock(sources), price)
end

function Crafting.Maximum(details, stock)
    if not details then return end
    local low, high = 0, 1000
    while low < high do
        local attempt = math.floor((low + high + 1) / 2)
        local plan = Crafting.PlanStock(details, attempt, stock)
        if not plan then return end
        if plan.canCraft then low = attempt else high = attempt - 1 end
    end
    return low
end

function Crafting.ShoppingDelta(settings, source, deficits)
    local delta = {}
    for _, row in ipairs(deficits or EMPTY) do
        local key = "recipe:" .. source .. ":" .. row.id
        local previous = settings.shopping and settings.shopping[key]
        local quantity = row.count - (previous and previous.quantity or 0)
        if quantity > 0 then
            delta[#delta + 1] = { key = key, item = row.id, quantity = quantity, total = row.count }
        end
    end
    return delta
end

function Crafting.AcceptDelta(settings, delta)
    if not settings then return end
    settings.shopping = settings.shopping or {}
    for _, row in ipairs(delta) do
        local previous = settings.shopping[row.key]
        if not previous or previous.quantity < row.total then
            settings.shopping[row.key] = { item = row.item, quantity = row.total }
        end
    end
end

function Crafting.Price(id)
    local auction = _G.AuctionDB
    if not (auction and auction.PlayerHouse and auction.LastPrice) then return end
    local ok, house = pcall(auction.PlayerHouse, auction)
    if not ok or type(house) ~= "string" or house == "" then return end
    local ready, result = pcall(auction.LastPrice, auction, id, house)
    if ready and type(result) == "table" and Number(result[1]) and Number(result[2]) then return result[2], result[1] end
end

function Crafting.Known(record, spell)
    if not record then return end
    for _, row in ipairs(addon.ProfessionKnowledge.List(record)) do
        local recipe = row.skill.recipes and row.skill.recipes[spell]
        if recipe then return recipe, row end
    end
end

function Crafting.Status(row, spell, skillID, requiredRank)
    local recorded = row.detail and row.detail.recipes
    local exact = recorded and recorded.value[spell]
    if exact ~= nil then return exact and "Confirmed recipe" or "Scanned · missing recipe", recorded.at end
    local note = row.snapshot
    local known = addon.GuildServices.RecipeKnown(note, spell)
    if known ~= nil then return known and "Confirmed recipe" or "Scanned · missing on shared scan", note.recipeTimes and note.recipeTimes[spell] or note.observedAt end
    if requiredRank and note then
        local manifest = addon.GuildManifest.Get(note.revision)
        for _, skill in ipairs(note.professions) do
            if manifest.professions[skill.id] == skillID and skill.skill ~= 511 and skill.skill >= requiredRank then
                return "Skill sufficient · recipe unknown", note.observedAt
            end
        end
    end
    return "Recipe unknown"
end

local function Public(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
        and (kind ~= "table" or not _G.issecrettable or not _G.issecrettable(value))
end

-- Recipe tooltips can include the crafted item's level and stats. Only the
-- named profession requirement tells us the rank needed to learn the pattern.
local function RequiredRank(data, label, localized)
    if not Public(data, "table") or not Public(data.lines, "table") then return end
    for _, line in ipairs(data.lines) do
        if Public(line, "table") then
            local text = line.leftText
            if not Public(text, "string") and Public(line.args, "table") then
                for _, arg in ipairs(line.args) do
                    if Public(arg, "table") and Public(arg.field, "string") and arg.field == "leftText" then
                        text = arg.stringVal
                        break
                    end
                end
            end
            if Public(text, "string") then
                text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("（","("):gsub("）",")")
                local prefix, number = text:match("^(.-)%s*%(%s*(%d+)%s*%)%s*$")
                if prefix and (prefix:sub(-#label) == label or localized and prefix:sub(-#localized) == localized) then
                    return tonumber(number)
                end
            end
        end
    end
end

local function TextCall(fn, id)
    if not fn then return end
    local ok, value = pcall(fn, id)
    if ok and Public(value, "string") and value ~= "" then return value end
end

function Crafting.RecipeItem(item, data)
    local knowledge, locations = addon.ProfessionKnowledge, addon.QuestieLocations
    local skill = knowledge.RecipeSkills[item.subclassID]
    if not skill or knowledge.TrainingCaps[item.id] then return end
    local label = knowledge.SkillLabel(skill)
    local trades = _G.C_TradeSkillUI
    local localized = trades and TextCall(trades.GetTradeSkillDisplayName, skill)
    local rank = RequiredRank(data, label, localized)
    if not rank and C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, info = pcall(C_TooltipInfo.GetItemByID, item.id)
        if ok then rank = RequiredRank(info, label, localized) end
    end
    if not rank or rank < 1 then return end
    local spell = locations and locations.RecipeSpell and locations.RecipeSpell(item.id)
    if not Number(spell) or spell == 0 then spell = nil end
    return { skill=skill, label=label, localized=localized, rank=rank, required=item.required, spell=spell,
        short=knowledge.ShortRecipeName(item.name), full=knowledge.RecipeName(item.name) }
end

-- The Forever item index can omit the taught spell. Compare the names of
-- learned spells within this profession, never the item's generic use effect.
local spellNames = {}
local function MatchesRecipe(recipe, id)
    if recipe.spell then return recipe.spell == id end
    local key = spellNames[id]
    if not key then
        local api = _G.C_Spell
        local name = api and TextCall(api.GetSpellName, id)
        if not name then return nil end
        key = addon.ProfessionKnowledge.RecipeName(name)
        spellNames[id] = key
    end
    return key == recipe.short or key == recipe.full
end

function Crafting.RecipeLearner(recipe, row)
    local profile = row.snapshot
    if row.ambiguous or row.current or (profile and profile.unverified) then return end
    local level = row.facts and row.facts.level and row.facts.level.value or row.level
    if Number(recipe.required) and recipe.required > 1 and (not level or level < recipe.required) then return end
    local shared = row.skillRanks and row.skillRanks[recipe.skill]
    local rank = row.live and shared
    local manifest = profile and addon.GuildManifest.Get(profile.revision)
    if not rank and manifest then
        for _, skill in ipairs(profile.professions or EMPTY) do
            if manifest.professions[skill.id] == recipe.skill then rank = skill.skill break end
        end
    end
    if not rank and row.rosterRanks then rank = row.rosterRanks[recipe.label] or row.rosterRanks[recipe.localized] end
    rank = rank or shared
    if not Number(rank) or rank < recipe.rank or rank >= 511 then return end

    local detail = row.detail and row.detail.recipes
    local exact = detail and detail.value and detail.value[recipe.spell]
    if exact then return end
    local scanned, unresolved
    for id, skill in pairs(profile and profile.recipes or EMPTY) do
        if skill == recipe.skill then
            local match = MatchesRecipe(recipe, id)
            if match then return end
            if match == nil then unresolved = true end
            scanned = true
        end
    end
    local missing = exact == false or (scanned and not unresolved and not profile.incomplete)
    return { row=row, rank=rank, scanned=not not missing }
end

function Crafting.SortLearners(matches)
    table.sort(matches, function(a, b)
        if a.scanned ~= b.scanned then return a.scanned end
        local onlineA, onlineB = a.row.availableNow == true, b.row.availableNow == true
        if onlineA ~= onlineB then return onlineA end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.row.name < b.row.name
    end)
end

function Crafting.MaterialRequests(rows)
    local out = {}
    for _, row in ipairs(rows) do
        local snapshot = row.snapshot
        local block = snapshot and snapshot.blocks.E
        if block then
            for _, request in ipairs(block.requests) do
                local item = request.item or addon.GuildManifest.Get(snapshot.revision).materials[request.id]
                if item then out[#out + 1] = { row = row, item = item, quantity = request.quantity,
                    at = snapshot.times and snapshot.times.materials or snapshot.observedAt, priority = block.priority } end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return a.row.name < b.row.name
    end)
    return out
end

function Crafting.SelectRequest(settings, request)
    if not (settings and request and request.row and request.row.identity and Number(request.item) and Number(request.quantity)) then return end
    if type(settings.shopping) ~= "table" then settings.shopping = {} end
    local key = request.row.identity .. ":" .. request.item
    local previous = settings.shopping[key]
    if not previous or previous.quantity ~= request.quantity or previous.capped ~= request.capped or previous.to ~= request.row.name then
        settings.shopping[key] = { item = request.item, quantity = request.quantity, to = request.row.name, capped = request.capped }
    end
    return true
end

function Crafting.Dashboard(scope, rows)
    local suggestions = {}
    local requests = Crafting.MaterialRequests(rows)
    for _, entry in ipairs(addon.CharacterStorage.Characters()) do
        local record = entry.record
        local history = record.guildServiceHistory
        local observed = history and history.version == 1 and history.guilds and history.guilds[scope]
        if observed then
            local reasons, score = {}, 0
            if observed.rested and observed.rested < 31 then score = score + observed.rested end
            if #requests > 0 then
                local stock = Crafting.Stock(Crafting.Sources(record, false))
                for _, request in ipairs(requests) do
                    if (stock[request.item] or 0) >= request.quantity then
                        reasons[#reasons + 1] = "Last bag scan covers a guild material request"
                        score = score + 3
                        break
                    end
                end
            end
            local nearby = false
            for _, row in ipairs(rows) do
                if row.alt and row.identity == entry.key then
                    if row.availableThrough then reasons[#reasons + 1] = "Linked guild alt" end
                    local block = row.snapshot and row.snapshot.blocks.F
                    if block and block.quests[1] > 0 then reasons[#reasons + 1] = "Shared recovery pins" score = score + 4 end
                    local upgrade = addon.GuildLootView and addon.GuildLootView.GearOpportunity(row)
                    if upgrade and upgrade > 0 then reasons[#reasons + 1] = "Upgrade for the selected drop" score = score + 5 * upgrade end
                end
                if not nearby and row.live and observed.map and row.map == observed.map and row.level and observed.level
                    and math.abs(row.level - observed.level) <= 5 then
                    nearby = true
                    reasons[#reasons + 1] = "Guildmate leveling in the last seen zone"
                    score = score + 5
                end
            end
            suggestions[#suggestions + 1] = { key = entry.key, name = addon.CharacterStorage.CharacterName(record), reasons = reasons,
                score = score, at = observed.at }
        end
    end
    table.sort(suggestions, function(a, b) return a.score > b.score or (a.score == b.score and a.name < b.name) end)
    return suggestions
end
