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

-- Digits describe needs, never stack counts or bag locations. Missing bags
-- are unknown. Known bank stock rules out gifts but cannot be crafted from.
function Crafting.SupplyNeeds(record, now, level, class)
    local catalog = addon.GuildManifest.latest
    local bags = record.bags
    if not (bags and Number(bags.at) and bags.at <= now and now - bags.at < 86400
        and bags.containers and bags.containers[1]) then return string.rep("0", catalog.supplyCount) end
    local stock = Crafting.Stock(Crafting.Sources(record, true))
    local carried = Crafting.Stock(Crafting.Sources(record, false))
    local skills, possible, complete = record.professions or EMPTY, {}, {}
    for _, id in ipairs({129, 171}) do
        local skill = skills[id]
        if skill and skill.scannedAt and next(skill.recipes or EMPTY) then
            complete[id] = true
            for _, recipe in pairs(skill.recipes) do
                if recipe.learned then
                    local details = recipe.crafting
                    if not details or not details.outputID then complete[id] = nil
                    elseif catalog.supplyIndex[details.outputID] then
                        local plan = Crafting.PlanStock(details, 1, carried)
                        if not plan or plan.uncertain then complete[id] = nil
                        elseif plan.canCraft then possible[details.outputID] = true end
                    end
                end
            end
        end
    end
    local needs = {}
    for _, family in ipairs(catalog.supplyFamilies) do
        local strongest, canCraft = 0, false
        if family.aid and stock[23684] then strongest = #family + 1 end
        for i, item in ipairs(family) do
            if (stock[item[1]] or 0) > 0 then strongest = math.max(strongest, i) end
            if possible[item[1]] then canCraft = true end
        end
        local available = level
        if family.aid then available = skills[129] and skills[129].rank
        elseif family.mana and (not class or class == 1 or class == 4) then available = nil
        elseif family.rage and class ~= 1 and class ~= 11 then available = nil end
        local unable = complete[family.aid and 129 or 171] and not canCraft
        for i, item in ipairs(family) do
            local code = "0"
            if Number(available) and available >= item[2] and strongest <= i then
                if strongest < i then code = unable and "2" or "1"
                elseif unable then code = "3" end
            end
            needs[#needs+1] = code
        end
    end
    return table.concat(needs)
end

-- Class spells use reagents outside the profession recipe lists. The level
-- indicates eligibility, not whether a particular character trained the spell.
-- Forever spell requirements: https://db.icy-veins.com/wow-forever/spells/
Crafting.SpellReagents = {
    [17056] = { [8]={12,"Slow Fall"}, [5]={34,"Levitate"} },
    [17057] = { [7]={22,"Water Breathing"} },
    [17058] = { [7]={28,"Water Walking"} },
    [17030] = { [7]={30,"Reincarnation"} },
    [5140]  = { [4]={22,"Vanish"} },
    [5530]  = { [4]={34,"Blind"} },
    [17020] = { [8]={56,"Arcane Brilliance"} },
    [17031] = { [8]={20,"Teleport"} },
    [17032] = { [8]={40,"Portal"} },
    [17028] = { [5]={48,"Prayer of Fortitude"} },
    [17029] = { [5]={56,"Prayer of Shadow Protection"} },
    [17033] = { [2]={30,"Divine Intervention"} },
    [21177] = { [2]={52,"Greater Blessings"} },
    [5565]  = { [9]={50,"Inferno"} },
    [16583] = { [9]={60,"Ritual of Doom"} },
    [17021] = { [11]={50,"Gift of the Wild"} },
    [17026] = { [11]={60,"Gift of the Wild"} },
}
for rank=1,5 do
    Crafting.SpellReagents[17033+rank] = { [11]={10+10*rank,"Rebirth"} }
end

function Crafting.AltClassLevel(record)
    local xp = record.progressHistory and record.progressHistory.xp
    local level = xp and xp[#xp] and xp[#xp].level
    local scan = record.guildScan
    local combo = scan and addon.GuildManifest.latest.combos[scan.combo]
    local basic = scan and scan.sections and scan.sections.basic
    local raw = basic and basic[1] and basic[1].raw
    local scanned = type(raw) == "string" and tonumber(raw:match("^%d+,(%d+)$"))
    if scanned and (not level or scanned > level) then level = scanned end
    return record.classID or (combo and combo.classID), level
end

-- An offline alt's last inventory stays useful locally. Evaluate it as of
-- the scan and show its age. Guild publication still requires recent bags.
function Crafting.AltSupplyNeeds(record, now)
    local at = record.bags and record.bags.at
    if not Number(at) or at == 0 or at > now then return end
    local class, level = Crafting.AltClassLevel(record)
    return Crafting.SupplyNeeds(record, at, level, class), at
end

-- Some older scans have neither reagents nor difficulty. Fish Bowl is
-- already gray when learned, even though it uses the same raw fish.
-- https://questing.wiki/wow-forever/professions/cooking/
-- https://questing.wiki/wow-forever/professions/fishing/
local skillRanges = {
    [7751] = { skill=185, first=1, gray=85, material=6291, name="Brilliant Smallfish" },
    [1229745] = { skill=356, first=20, gray=20 },
    -- https://1mw.io/en/professions/alchemy/recipes?q=Stranglekelp
    [7179] = { skill=171, first=90, gray=160, material=3820, name="Draught of Water Breathing" },
    [3173] = { skill=171, first=120, gray=185, material=3820, name="Lesser Mana Potion" },
    [3177] = { skill=171, first=130, gray=195, material=3820, name="Elixir of Lesser Defense" },
    [6624] = { skill=171, first=150, gray=215, material=3820, name="Free Action Potion" },
    [3452] = { skill=171, first=160, gray=220, material=3820, name="Mana Potion" },
    [11449] = { skill=171, first=185, gray=245, material=3820, name="Elixir of Agility" },
    [7259] = { skill=171, first=190, gray=250, material=3820, name="Nature Protection Potion" },
}

-- Keep uncertain uses separate from ingredients with no learned use.
-- Both uncertain and skill-up recipes protect the sender's materials.
-- Optional potential matches are local only. Never publish them as learned.
function Crafting.SkillMaterials(record, potential, review)
    local useful, gray, uncertain = {}, {}, {}
    local function Include(id, skillID, gain, uncapped)
        if gain == false then gray[id] = true
        elseif gain and uncapped then useful[id] = math.min(useful[id] or skillID, skillID)
        else
            uncertain[id] = true
            if review and uncapped then review[id] = math.min(review[id] or skillID, skillID) end
        end
    end
    for skillID, skill in pairs(record.professions or EMPTY) do
        local uncapped = Number(skill.rank) and (not skill.cap or skill.rank < skill.cap)
        for spell, recipe in pairs(skill.recipes or EMPTY) do
            local gain = recipe.canSkillUp
            if recipe.skillUpRank ~= skill.rank then gain = nil end
            local range = skillRanges[spell]
            if range and range.skill == skillID and recipe.learned then
                if gain == nil and Number(skill.rank) and skill.rank >= range.first then gain = skill.rank < range.gray end
                if range.material then Include(range.material, skillID, gain, uncapped) end
            end
            local slots = recipe.crafting and recipe.crafting.materials
            if recipe.learned or (potential and recipe.learned == false and gain and uncapped and recipe.name) then
                for _, slot in ipairs(slots or EMPTY) do
                    for _, id in ipairs(slot.items or EMPTY) do
                        if recipe.learned then Include(id, skillID, gain, uncapped)
                        elseif not potential[id] or recipe.name < potential[id] then potential[id] = recipe.name end
                    end
                end
            end
        end
    end
    if potential then
        local earliest = {}
        for spell, range in pairs(skillRanges) do
            local skill = record.professions and record.professions[range.skill]
            local recipe = skill and skill.recipes and skill.recipes[spell]
            local id = range.material
            if id and skill and Number(skill.rank) and skill.rank >= range.first and skill.rank < range.gray
                and (not skill.cap or skill.rank < skill.cap) and not useful[id] then
                if not recipe and not skill.scannedAt then
                    if review then review[id] = range.skill end
                elseif (not recipe or (recipe.learned == false and not (recipe.skillUpRank == skill.rank
                    and recipe.canSkillUp == false))) and (not earliest[id] or range.first < earliest[id]) then
                    earliest[id] = range.first
                    potential[id] = recipe and recipe.name or range.name
                end
            end
        end
        for id in pairs(useful) do potential[id] = nil end
    end
    for id in pairs(gray) do if useful[id] or uncertain[id] then gray[id] = nil end end
    return useful, gray, uncertain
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

local function PlayerHouse()
    local auction = addon.AuctionMarket or _G.AuctionDB
    if not (auction and auction.PlayerHouse and auction.LastPrice) then return end
    local ok, house = pcall(auction.PlayerHouse, auction)
    if ok and (not issecretvalue or not issecretvalue(house)) and type(house) == "string" and house ~= "" then return house end
end

local function Price(id, house)
    if not house then return end
    local auction = addon.AuctionMarket or _G.AuctionDB
    local ready, result = pcall(auction.LastPrice, auction, id, house)
    if ready and (not issecretvalue or not issecretvalue(result)) and type(result) == "table"
        and (not _G.issecrettable or not _G.issecrettable(result))
        and Number(result[1]) and Number(result[2]) then return result[2], result[1] end
end

function Crafting.Price(id)
    return Price(id, PlayerHouse())
end

local function AuctionCut(house)
    return house == "Neutral" and 15 or 5
end

-- Cache each buyout (including misses) only for this draw. A new scan or
-- opening the page again must pick up changes in the player's auction house.
function Crafting.SaleContext(house)
    house = house or PlayerHouse()
    if not house then return end
    return { house = house, cut = AuctionCut(house), now = addon.GuildProfile.ServerTime(), quotes = {} }
end

local function Quote(market, id, variant)
    if not Number(id) or id < 1 then return end
    id = variant or id
    local quote = market.quotes[id]
    if quote == nil then
        local unit, at = Price(id, market.house)
        quote = unit and unit > 0 and market.now and at <= market.now and market.now - at <= 7 * 86400
            and { unit = unit, at = at } or false
        market.quotes[id] = quote
    end
    return quote
end

-- A craft's output and the scroll teaching it have different item IDs.
function Crafting.RecipeBuyout(market, itemID)
    return market and Quote(market, itemID)
end

-- Value a complete craft, even if the player already has all the reagents.
-- A nil result excludes recipes with no auctionable product.
function Crafting.SaleEstimate(details, market, variant)
    local id = details and details.outputID
    if not Number(id) or id < 1 then return end
    local info = C_Item and C_Item.GetItemInfo
    local bind
    if info then
        local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, binding = pcall(info, id)
        if ok and Number(binding) then bind = binding end
    end
    if not bind then return { reason = "Item binding unknown" } end
    if bind ~= 0 and bind ~= 2 and bind ~= 3 then return end
    local units = details.yieldMin
    if not Number(units) or units < 1 or not details.materials or #details.materials == 0 then
        return { reason = "Open your profession to scan ingredients and yield" }
    end
    if not market then return { reason = "Auction prices unavailable" } end
    local output = Quote(market, id, variant)
    if not output then return { reason = "No recent buyout for the result" } end
    local cost, oldest = 0, output.at
    for _, slot in ipairs(details.materials) do
        if slot.currency or not Number(slot.quantity) or slot.quantity < 1 then
            return { reason = "Unknown reagent or currency cost" }
        end
        local best
        for _, item in ipairs(slot.items or EMPTY) do
            local quote = Quote(market, item)
            if quote and (not best or quote.unit < best.unit) then best = quote end
        end
        if not best then return { reason = "No recent reagent buyout", missing = slot.items and slot.items[1] } end
        cost = cost + best.unit * slot.quantity
        oldest = math.min(oldest, best.at)
    end
    local gross = units * output.unit
    local fee = math.floor(gross * market.cut / 100)
    return { units = units, unit = output.unit, gross = gross, cut = market.cut, fee = fee,
        cost = cost, profit = gross - fee - cost, oldest = oldest }
end

-- Forever equip-level bands. Each row gives dust, average count, essence and shard.
-- https://www.wow-professions.com/forever/disenchanting-guide
local materials = {
    {10940, 1.5, 10938},             -- 1-10
    {10940, 2.5, 10939, 10978},      -- 11-15
    {10940, 5,   10998, 10978},
    {11083, 1.5, 11082, 11084},
    {11083, 3.5, 11134, 11138},
    {11137, 1.5, 11135, 11139},
    {11137, 3.5, 11174, 11177},
    {11176, 1.5, 11175, 11178},
    {11176, 3.5, 16202, 14343},
    {16204, 1.5, 16203, 14344},
    {16204, 3.5, 16203, 14344},      -- 56-60
}

function Crafting.DisenchantValue(item)
    local level, quality = item.required, item.quality
    if not Number(level) or level < 1 or level > 60 or not Number(item.vendorPrice)
        or not addon.GearPlanner.ItemPositions[item.loc] or (item.classID ~= 2 and item.classID ~= 4)
        or (item.classID == 2 and item.subclassID == 20) or (quality ~= 2 and quality ~= 3 and quality ~= 4)
        or (quality == 4 and level < 35) or addon.GuildGear.Transfer(item) ~= "transferable" then return end
    local house = PlayerHouse()
    if not house then return end
    local auction, suffix = addon.AuctionMarket or _G.AuctionDB, nil
    if auction.SuffixKey then
        local ok, key = pcall(auction.SuffixKey, auction, item.link)
        if not ok or (issecretvalue and issecretvalue(key)) then return end
        if type(key) == "string" and key ~= "" then suffix = key end
    end
    local buyout, oldest = Price(suffix or item.id, house)
    local generic = not suffix and (item.suffix or 0) ~= 0
    if suffix and (not buyout or buyout == 0) then
        buyout, oldest = Price(item.id, house)
        generic = true
    end
    local cut = AuctionCut(house)
    local result = { vendor=item.vendorPrice, generic=generic }
    if buyout and buyout > 0 then result.auction = buyout - math.floor(buyout * cut / 100) end

    -- A missing quote is unknown, even for the low-probability outcomes.
    local total, incomplete = 0, false
    local function Add(id, quantity)
        local price, at = Price(id, house)
        if not price or price == 0 then incomplete = true return end
        oldest = math.min(oldest or at, at)
        total = total + price * quantity
    end
    local band = materials[math.max(1, math.ceil(level / 5) - 1)]
    if quality == 2 then
        local weapon = item.classID == 2 or item.loc == "SHIELD" or item.loc == "HOLDABLE"
        local common = band[4] and .75 or .80
        Add(band[1], (weapon and .20 or common) * band[2])
        Add(band[3], (weapon and common or .20) * (level > 55 and 2 or 1.5))
        if band[4] then Add(band[4], .05) end
    elseif quality == 3 then
        Add(band[4] or 10978, level > 50 and .995 or 1)
        if level > 50 then Add(20725, .005) end
    elseif level <= 50 then
        Add(band[4], 3)
    else
        Add(20725, level > 55 and 1.5 or 1)
    end
    if not incomplete then result.materials = math.floor(total * (100 - cut) / 100 + .5) end
    result.oldest = oldest
    if result.auction and result.materials then
        result.disenchant = result.materials > math.max(result.auction, result.vendor)
    end
    return result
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

local function TextCall(fn, id)
    if not fn then return end
    local ok, value = pcall(fn, id)
    if ok and (not issecretvalue or not issecretvalue(value)) and type(value) == "string" and value ~= "" then return value end
end

function Crafting.RecipeItem(item, data)
    local knowledge, locations = addon.ProfessionKnowledge, addon.QuestieLocations
    local skill = knowledge.RecipeSkills[item.subclassID]
    if not skill or knowledge.TrainingCaps[item.id] then return end
    local rank, label, localized, restricted = knowledge.RecipeRequirement(item.id, skill, data)
    if not rank then return end
    local spell = locations and locations.RecipeSpell and locations.RecipeSpell(item.id)
    if not Number(spell) or spell == 0 then spell = nil end
    return { itemID=item.id, skill=skill, label=label, localized=localized, rank=rank, required=item.required, restricted=restricted, spell=spell,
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

local function SkillRank(row, id, label, localized)
    local profile = row.snapshot
    local shared = row.skillRanks and row.skillRanks[id]
    local rank = row.live and shared
    local manifest = profile and addon.GuildManifest.Get(profile.revision)
    if not rank and manifest then
        for _, skill in ipairs(profile.professions or EMPTY) do
            if manifest.professions[skill.id] == id then rank = skill.skill break end
        end
    end
    if not rank and row.rosterRanks then rank = row.rosterRanks[label] or row.rosterRanks[localized] end
    return rank or shared
end

function Crafting.RecipeLearner(recipe, row)
    local profile = row.snapshot
    if row.ambiguous or row.current or row.left or (profile and profile.unverified) then return end
    local level = row.facts and row.facts.level and row.facts.level.value or row.level
    if Number(recipe.required) and recipe.required > 1 and (not Number(level) or level < recipe.required) then return end
    if addon.CharacterMail and addon.CharacterMail.HasItem(row.identity, recipe.itemID) then return end
    local rank = SkillRank(row, recipe.skill, recipe.label, recipe.localized)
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
    local canLearn = missing and Number(recipe.required) and not recipe.restricted
    return { row=row, rank=rank, canLearn=canLearn == true }
end

function Crafting.SortLearners(matches)
    table.sort(matches, function(a, b)
        if a.canLearn ~= b.canLearn then return a.canLearn end
        local onlineA, onlineB = a.row.availableNow == true, b.row.availableNow == true
        if onlineA ~= onlineB then return onlineA end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.row.name < b.row.name
    end)
end

function Crafting.Enchanters(rows)
    local matches, names, seen, first, alt = {}, {}, {}
    local localized = addon.ProfessionKnowledge.SkillLabel(333)
    for _, row in ipairs(rows) do
        if row.name and not row.current and (row.alt or row.partyAccount ~= "local") and not row.left
            and not row.ambiguous and not (row.snapshot and row.snapshot.unverified) then
            local rank = SkillRank(row, 333, "Enchanting", localized)
            if Number(rank) and rank >= 1 and rank < 511 then
                matches[#matches+1] = {row=row, rank=rank}
            end
        end
    end
    Crafting.SortLearners(matches)
    for _, match in ipairs(matches) do
        local row = match.row
        if row.alt then
            alt = alt or row
        elseif #names < 3 and not seen[row.name] then
            first = first or row
            seen[row.name] = true
            names[#names+1] = row.name .. (row.availableNow and " (online)" or "")
        end
        if #names == 3 and alt then break end
    end
    return names, first, alt
end

function Crafting.MaterialRequests(rows)
    local out = {}
    for _, row in ipairs(rows) do
        local snapshot = row.snapshot
        local block = snapshot and snapshot.blocks and snapshot.blocks.E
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
