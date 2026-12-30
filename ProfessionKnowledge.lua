local _, addon = ...
local Knowledge = {}
addon.ProfessionKnowledge = Knowledge

local storage = addon.CharacterStorage
local EMPTY = {}
local SKILLS = {
    [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy",
    [182] = "Herbalism", [185] = "Cooking", [186] = "Mining", [197] = "Tailoring", [202] = "Engineering",
    [333] = "Enchanting", [356] = "Fishing", [393] = "Skinning", [755] = "Jewelcrafting", [773] = "Inscription",
    [794] = "Archaeology",
}

-- QuestieDB uses both skill names ("Mining Trainer") and job titles
-- ("Journeyman Blacksmith"). Match complete words in ranked titles.
local trainerSkills = {
    blacksmith=164, armorsmith=164, weaponsmith=164, leatherworker=165, alchemist=171,
    herbalist=182, cook=185, miner=186, tailor=197, engineer=202, enchanter=333,
    fisherman=356, skinner=393, jewelcrafter=755, scribe=773, archaeologist=794,
}
for id, name in pairs(SKILLS) do trainerSkills[name:lower()] = id end

function Knowledge.TrainerSkill(title)
    local name = title:lower()
    if name:find("%f[%a]first aid%f[%A]") then return 129 end
    for word in name:gmatch("%a+") do
        if trainerSkills[word] then return trainerSkills[word] end
    end
end

Knowledge.RecipeSkills = { [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171,
    [7] = 129, [8] = 333, [9] = 356, [10] = 755, [11] = 773 }

-- Expert training books increase the skill cap and do not add a recipe to the book.
Knowledge.TrainingCaps = { [16072] = 225, [16083] = 225, [16084] = 225 }

function Knowledge.RecipeName(name)
    return (name:gsub("’", "'"):lower():gsub("[%s%p]", ""))
end

function Knowledge.ShortRecipeName(name)
    return Knowledge.RecipeName(name:gsub("：", ":"):match("^[^:]+:%s*(.+)$") or name)
end

local open, queued, bookScanned

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Valid(value, kind)
    return Readable(value) and type(value) == kind
end

local function Public(value, kind)
    return Valid(value, kind)
        and (kind ~= "table" or not _G.issecrettable or not _G.issecrettable(value))
end

local function Call(fn, ...)
    if not fn then return end
    local ok, value = pcall(fn, ...)
    if ok and Readable(value) then return value end
end

local function Upsert(record, id, name, rank, cap)
    if not (Valid(id, "number") and id > 0 and Valid(rank, "number") and rank > 0) then return end
    name = Valid(name, "string") and name ~= "" and name or SKILLS[id]
    if not name then return end
    local skills = record.professions or {}
    record.professions = skills
    local row = skills[id] or {}
    cap = Valid(cap, "number") and cap >= rank and cap or row.cap
    local changed = row.name ~= name or row.rank ~= rank or row.cap ~= cap
    row.name, row.rank, row.cap = name, rank, cap
    skills[id] = row
    if addon.CharacterProgress then addon.CharacterProgress.Record(record, id, rank, GetServerTime()) end
    return row, changed
end

local function ReadSkills(forgetMissing)
    local record = storage.Current()
    if not record then return end
    local api, changed = _G.C_SkillInfo
    local count = api and Call(api.GetNumSkillLines)
    local function Read(id)
        if not (api and api.GetSkillLineInfoByID) then return end
        local ok, info = pcall(api.GetSkillLineInfoByID, id)
        if not ok or not Readable(info) then return end
        if Valid(info, "table") and Valid(info.rank, "number") and info.rank > 0 then
            local skill, updated = Upsert(record, id, info.name, info.rank, info.maxRank)
            if skill then skill.seenOnSkillLine = true end
            changed = updated or changed
        elseif forgetMissing and Valid(count, "number") and count > 0 then
            local skill = record.professions and record.professions[id]
            local unlearned = info == nil or (Valid(info, "table") and Valid(info.rank, "number") and info.rank == 0)
            if skill and skill.seenOnSkillLine and unlearned then
                record.professions[id] = nil
                changed = true
            end
        end
    end
    for id in pairs(SKILLS) do Read(id) end
    -- An open skill book can introduce a Forever profession outside the usual skill lines.
    for id in pairs(record.professions or EMPTY) do
        if not SKILLS[id] then Read(id) end
    end
    if _G.GetProfessions and _G.GetProfessionInfo then
        local first, second, archaeology, fishing, cooking, firstAid = _G.GetProfessions()
        for _, index in ipairs({ first or false, second or false, archaeology or false,
            fishing or false, cooking or false, firstAid or false }) do
            if Valid(index, "number") then
                local name, _, rank, cap, _, _, id = _G.GetProfessionInfo(index)
                local _, updated = Upsert(record, id, name, rank, cap)
                changed = updated or changed
            end
        end
    end
    if changed then storage.Changed("professions") end
    return changed
end

local function BaseID(info)
    if not Valid(info, "table") then return end
    local parent, id = info.parentProfessionID, info.professionID
    if Valid(id, "number") and SKILLS[id] then return id end
    if Valid(parent, "number") and parent > 0 then return parent end
    if Valid(id, "number") and id > 0 then return id end
end

local function LocalBook(api)
    return api and not Call(api.IsTradeSkillLinked) and not Call(api.IsTradeSkillGuild) and not Call(api.IsNPCCrafting)
end

local function NativeLink(api, spell)
    local link = api and Call(api.GetRecipeLink, spell)
    if Valid(link, "string") and link ~= "" then return link end
end

function Knowledge.RecipeLink(spell, recipe)
    return recipe.link or NativeLink(_G.C_TradeSkillUI, spell) or ("spell:" .. spell)
end

-- The profession window takes the recipe spell, not the crafted item ID.
function Knowledge.OpenRecipe(spell)
    local api = _G.C_TradeSkillUI
    if api and api.OpenRecipe and Call(api.IsRecipeProfessionLearned, spell) ~= false then
        local ok, opened = pcall(api.OpenRecipe, spell)
        if ok and Readable(opened) and opened ~= false then return end
    end
    local ref = "spell:" .. spell
    if _G.SetItemRef and pcall(_G.SetItemRef, ref, NativeLink(api, spell) or ref, "LeftButton") then return end
    print("QuestLoom: Could not open this recipe. Check your profession window.")
end

local function SchematicMaterials(schematic)
    if not Public(schematic, "table") or not Public(schematic.reagentSlotSchematics, "table") then return end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local materials = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if not Public(slot, "table") or not Readable(slot.required) or not Readable(slot.reagentType) then return end
        local required = slot.required == true or slot.reagentType == nil or slot.reagentType == basic
        if required then
            local quantity = slot.quantityRequired
            if not Valid(quantity, "number") then return end
            if quantity > 0 then
                local items, currency = {}, nil
                if not Public(slot.reagents, "table") then return end
                for _, reagent in ipairs(slot.reagents) do
                    if not Public(reagent, "table") then return end
                    if Valid(reagent.itemID, "number") and reagent.itemID > 0 then
                        items[#items + 1] = reagent.itemID
                    elseif Valid(reagent.currencyID, "number") and reagent.currencyID > 0 then
                        currency = reagent.currencyID
                    end
                end
                if #items == 0 and not currency then return end
                materials[#materials + 1] = { items = items, currency = currency, quantity = quantity }
            end
        end
    end
    return materials
end

local function LegacyMaterials(api, spell)
    local count = Call(api.GetRecipeNumReagents, spell)
    if not (Valid(count, "number") and api.GetRecipeReagentInfo) then return end
    local materials = {}
    for index = 1, count do
        local ok, name, _, quantity = pcall(api.GetRecipeReagentInfo, spell, index)
        if not ok or not Valid(quantity, "number") then return end
        if quantity > 0 then
            local link = Call(api.GetRecipeReagentItemLink, spell, index)
            local itemID = Valid(link, "string") and tonumber(link:match("item:(%d+)")) or nil
            name = Valid(name, "string") and name ~= "" and name or nil
            if not itemID and not name then return end
            materials[#materials + 1] = { items = itemID and { itemID } or {}, name = name, quantity = quantity }
        end
    end
    return materials
end

local function ReadCraftingDetails(api, spell, cached)
    if not api then return cached end
    local schematic = Call(api.GetRecipeSchematic, spell, false)
    local materials = SchematicMaterials(schematic) or LegacyMaterials(api, spell)
    local outputID = Valid(schematic, "table") and schematic.outputItemID
    if not Valid(outputID, "number") or outputID <= 0 then outputID = cached and cached.outputID end
    local minimum = Valid(schematic, "table") and schematic.quantityMin
    local maximum = Valid(schematic, "table") and schematic.quantityMax
    if not Valid(minimum, "number") or minimum < 1 then minimum = cached and cached.yieldMin end
    if not Valid(maximum, "number") or not minimum or maximum < minimum then maximum = cached and cached.yieldMax end
    local requirementInfo = Call(api.GetRecipeRequirements, spell)
    local requirements
    if Valid(requirementInfo, "table") then
        requirements = {}
        local seen = {}
        for _, requirement in ipairs(requirementInfo) do
            local name = requirement.name
            if Valid(name, "string") and name ~= "" and not seen[name] then
                requirements[#requirements + 1], seen[name] = name, true
            end
        end
    end
    if not (materials or outputID or requirements) then return cached end
    return { materials = materials or (cached and cached.materials), outputID = outputID,
        requirements = requirements or (cached and cached.requirements), yieldMin = minimum, yieldMax = maximum }
end

-- Shared scans can identify a recipe by spell alone. Resolve its result
-- without reading reagents or requiring the profession window to be open.
function Knowledge.RecipeOutput(spell, recipe)
    local cached = recipe and recipe.crafting and recipe.crafting.outputID
    if cached then return cached end
    local api = _G.C_TradeSkillUI
    if not api then return end
    local output = Call(api.GetRecipeOutputItemData, spell)
    local id, link
    if Public(output, "table") then
        id, link = output.itemID, output.hyperlink
    end
    if not Valid(link, "string") then link = Call(api.GetRecipeItemLink, spell) end
    local linkedID = Valid(link, "string") and tonumber(link:match("item:(%d+)"))
    if linkedID and linkedID > 0 then return linkedID, link end
    if Valid(id, "number") and id > 0 then return id end
    local schematic = Call(api.GetRecipeSchematic, spell, false)
    id = Public(schematic, "table") and schematic.outputItemID
    if Valid(id, "number") and id > 0 then return id end
end

-- Read just the hovered craft. Don't rescan the profession or change the
-- selected recipe when the player moves down the list.
function Knowledge.SaleDetails(spell, outputID)
    local api = _G.C_TradeSkillUI
    local schematic = api and Call(api.GetRecipeSchematic, spell, false)
    if not Public(schematic, "table") or not Valid(schematic.quantityMin, "number") then return end
    local materials = SchematicMaterials(schematic) or LegacyMaterials(api, spell)
    if materials and #materials > 0 then
        return {outputID=outputID, yieldMin=schematic.quantityMin, materials=materials}
    end
end

function Knowledge.CraftingDetails(spell, recipe)
    local details = ReadCraftingDetails(_G.C_TradeSkillUI, spell, recipe.crafting)
    if details and details.materials then recipe.crafting = details end
    return details
end

-- Keep unknown difficulty distinct from a gray recipe. The game reports
-- difficulty for the current rank, so a green recipe can age out on skill-up.
local function SkillUp(info, skill)
    local difficulty = info.relativeDifficulty
    local trivial = Enum and Enum.TradeskillRelativeDifficulty and Enum.TradeskillRelativeDifficulty.Trivial or 3
    if Valid(difficulty, "number") and difficulty >= 0 and difficulty <= trivial then return difficulty < trivial end
    -- At the training cap a false flag alone does not mean a recipe is gray.
    if Valid(info.canSkillUp, "boolean") and (info.canSkillUp or not skill.cap or skill.rank < skill.cap) then
        return info.canSkillUp
    end
end

local function ClearLearnedWaypoint(spell)
    local services = addon.MinimapServices
    local source = services and services.RecipeWaypoint and services.RecipeWaypoint()
    if source and source.spell == spell then services.SetRecipeWaypoint(nil) end
end

-- A delayed schematic can fill in ingredients after the output is known.
-- Refresh material matches even when the recipe and rank did not change.
local function SameMaterials(before, after)
    local a, b = before and before.materials, after and after.materials
    if a == b then return true end
    if not a or not b or #a ~= #b then return false end
    for index, slot in ipairs(a) do
        local other = b[index]
        local items, nextItems = slot.items or EMPTY, other.items or EMPTY
        if slot.quantity ~= other.quantity or #items ~= #nextItems then return false end
        for i, id in ipairs(items) do if id ~= nextItems[i] then return false end end
    end
    return true
end

local function ScanBook()
    local record, api = storage.Current(), _G.C_TradeSkillUI
    if not (record and LocalBook(api)) then return true end
    local base = Call(api.GetBaseProfessionInfo)
    local id = BaseID(base)
    if not id then return end
    local skill = record.professions and record.professions[id]
    local changed
    if Valid(base.skillLevel, "number") and base.skillLevel > 0 then
        skill, changed = Upsert(record, id, base.professionName, base.skillLevel, base.maxSkillLevel)
    end
    if not skill then return end
    local ids = Call(api.GetAllRecipeIDs)
    if not Valid(ids, "table") or #ids == 0 then
        if changed then storage.Changed("professions") end
        return
    end
    local before, recipes, observed, complete = skill.recipes or EMPTY, {}, {}, true
    for _, spell in ipairs(ids) do
        local info = Valid(spell, "number") and Call(api.GetRecipeInfo, spell)
        if Valid(info, "table") and Valid(info.name, "string") and info.name ~= "" and Valid(info.learned, "boolean") then
            local old = before[spell]
            local link = info.learned and (NativeLink(api, spell) or (old and old.link))
            -- The sale planner can price an unlearned product. Keep the
            -- knowledge flag independent of the scanned schematic.
            local crafting = ReadCraftingDetails(api, spell, old and old.crafting)
            recipes[spell] = { name = info.name, learned = info.learned, link = link or nil, crafting = crafting or nil,
                canSkillUp = SkillUp(info, skill), skillUpRank = skill.rank }
            observed[spell] = info.learned
            if info.learned then ClearLearnedWaypoint(spell) end
        else
            complete = false
        end
    end
    -- Some UI filters and late item data can leave recipes out of a scan.
    -- Positive knowledge survives those scans. An explicit learned flag can update it.
    for spell, recipe in pairs(before) do if not recipes[spell] then recipes[spell] = recipe end end
    for spell, recipe in pairs(recipes) do
        local old = before[spell]
        if not old or old.name ~= recipe.name or old.learned ~= recipe.learned or old.link ~= recipe.link
            or old.canSkillUp ~= recipe.canSkillUp or old.skillUpRank ~= recipe.skillUpRank
            or (not old.crafting and recipe.crafting) or not SameMaterials(old.crafting, recipe.crafting) then
            changed = true
            break
        end
    end
    if complete and not skill.scannedAt then changed = true end
    skill.recipes = recipes
    if complete then
        skill.scannedAt = GetServerTime and GetServerTime() or time()
        skill.recipePageScan = { at = skill.scannedAt, learned = observed }
    end
    if changed then storage.Changed("professions") end
    return complete
end

local function QueueBook(attempt)
    if not open or queued or bookScanned then return end
    queued = {}
    local token = queued
    C_Timer.After(attempt == 1 and .2 or 1, function()
        if queued ~= token then return end
        queued = nil
        if open then
            bookScanned = ScanBook()
            if not bookScanned and attempt < 4 then QueueBook(attempt + 1) end
        end
    end)
end

local function LearnRecipe(spell, baseSpell)
    local record, api = storage.Current(), _G.C_TradeSkillUI
    if not (record and record.professions and Valid(spell, "number")) then return end
    local info = api and Call(api.GetRecipeInfo, baseSpell or spell)
    local name = Valid(info, "table") and info.name
    if not Valid(name, "string") then name = C_Spell and Call(C_Spell.GetSpellName, baseSpell or spell) end
    local id = api and BaseID(Call(api.GetProfessionInfoByRecipeID, baseSpell or spell))
    for skillID, skill in pairs(record.professions) do
        local recipes = skill.recipes or EMPTY
        local key = baseSpell or spell
        local known = recipes[key] or recipes[spell]
        local title = known and known.name or name
        if (known or id == skillID) and Valid(title, "string") then
            if not known or not known.learned then
                skill.recipes = skill.recipes or {}
                local recipeID = recipes[spell] and spell or key
                ClearLearnedWaypoint(recipeID)
                skill.recipes[recipeID] = { name = title, learned = true, link = NativeLink(api, recipeID),
                    crafting = ReadCraftingDetails(api, recipeID, known and known.crafting) }
                storage.Changed("professions")
            end
            return
        end
    end
end

function Knowledge.List(record)
    local rows = {}
    for id, skill in pairs(record.professions or EMPTY) do
        rows[#rows + 1] = { id = id, skill = skill, name = skill.name or SKILLS[id] }
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    return rows
end

function Knowledge.SkillLabel(id)
    local record = storage.Current()
    local skill = record and record.professions and record.professions[id]
    return skill and skill.name or SKILLS[id]
end

-- Recipe tooltips can include the crafted item's level and stats. Only the
-- named profession requirement tells us the rank needed to learn the pattern.
local function RequiredRank(data, label, localized)
    if not Public(data, "table") or not Public(data.lines, "table") then return end
    local rank, restricted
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
                    rank = tonumber(number)
                elseif text:match("^Requires%s+") and not text:match("^Requires Level%s+%d+")
                    or text:match("^Classes:") or text:match("^Races:") then
                    -- Guild profession scans cannot prove a specialization,
                    -- reputation or other additional learning requirement.
                    restricted = true
                end
            end
        end
    end
    return rank, restricted
end

function Knowledge.RecipeRequirement(id, skill, data)
    local label = Knowledge.SkillLabel(skill)
    if not label then return end
    local trades = _G.C_TradeSkillUI
    local localized = trades and Call(trades.GetTradeSkillDisplayName, skill)
    if not Valid(localized, "string") or localized == "" then localized = nil end
    local rank, restricted = RequiredRank(data, label, localized)
    if not rank and C_TooltipInfo then
        local fallback, extra = RequiredRank(Call(C_TooltipInfo.GetItemByID, id), label, localized)
        rank, restricted = fallback, restricted or extra
    end
    if rank and rank > 0 then return rank, label, localized, restricted end
end

function Knowledge.RankLabel(skill)
    return skill.cap and (skill.rank .. "/" .. skill.cap) or tostring(skill.rank)
end

function Knowledge.Init()
    open, queued, bookScanned = nil, nil, nil
    local frame = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "NEW_RECIPE_LEARNED",
        "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, spell, _, baseSpell)
        if event == "TRADE_SKILL_CLOSE" then
            open, queued = nil, nil
        elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
            if event == "TRADE_SKILL_SHOW" then open = true end
            bookScanned, queued = nil, nil
            QueueBook(1)
        elseif event == "TRADE_SKILL_LIST_UPDATE" then
            QueueBook(1)
        elseif event == "NEW_RECIPE_LEARNED" then
            if not Valid(baseSpell, "number") or baseSpell <= 0 then baseSpell = nil end
            LearnRecipe(spell, baseSpell)
            bookScanned = nil
            QueueBook(1)
        else
            if ReadSkills(event ~= "CHAT_MSG_SKILL") and open then
                bookScanned = nil
                QueueBook(1)
            end
        end
    end)
    ReadSkills(false)
end
