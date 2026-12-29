local _, addon = ...
local Gear = {}
addon.GuildGear = Gear
local model, manifests, planner = addon.GuildGearModel, addon.GuildManifest, addon.GearPlanner
local requests, received = {}, {}

local keys = {
    { "ITEM_MOD_STRENGTH_SHORT" }, { "ITEM_MOD_AGILITY_SHORT" }, { "ITEM_MOD_STAMINA_SHORT" },
    { "ITEM_MOD_INTELLECT_SHORT" }, { "ITEM_MOD_SPIRIT_SHORT" }, { "ITEM_MOD_HEALING_DONE_SHORT" },
    { "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" }, { "ITEM_MOD_ATTACK_POWER_SHORT" },
    { "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" }, { "ITEM_MOD_HIT_RATING_SHORT" }, { "ITEM_MOD_CRIT_RATING_SHORT" },
    { "ITEM_MOD_HASTE_RATING_SHORT" }, { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ITEM_MOD_DEFENSE_RATING_SHORT" },
    { "RESISTANCE0_NAME", "ITEM_MOD_ARMOR_SHORT" },
}
local slotIndex = {}
for index, slot in ipairs(planner.slots) do slotIndex[slot[1]] = index end

local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

local function GearCode(profile, index, code)
    local combo = manifests.Get(profile.revision).combos[profile.combo]
    local rows = combo and addon.GuildGearCardinality[combo.classID * 4 + profile.tree]
    local n = rows and rows[index]:byte(profile.level) - 33 or 0
    if n >= 62 then return true end
    for rank = 0, n - 1 do if 1 + math.floor(62 * rank / n) == code then return true end end
    return false
end

manifests.latest.GearBucket = GearCode

function Gear.ItemID(ref)
    if not Plain(ref, "string") or #ref > 1024 then return end
    local id = tonumber(ref:match("item:(%d+)"))
    if id and id > 0 and id < 2 ^ 31 then return id end
end

function Gear.Request(id)
    if not id or id < 1 then return end
    if requests[id] or received[id] ~= nil or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
    requests[id] = true
    C_Item.RequestLoadItemDataByID(id)
end

function Gear.ItemLoaded(id, success)
    if not Plain(id, "number") or not requests[id] then return false end
    requests[id], received[id] = nil, success == true
    return true
end

function Gear.Rescan()
    requests, received = {}, {}
end

local function ReadItem(ref, copyBound, request)
    local id = Gear.ItemID(ref)
    if not id then return nil, "Link or select an item.", "Unavailable" end
    if not (C_Item and C_Item.GetItemInfo) then
        return nil, "Item stats are unavailable on this client.", "Unavailable"
    end
    local payload = ref:match("item:([%d:%-]+)")
    local fields = {}
    for field in ((payload or "") .. ":"):gmatch("([^:]*):") do fields[#fields + 1] = tonumber(field) or 0 end
    local item = planner.ReadItem(id, ref, "Item level")
    if item and item.classID == 9 then
        item.copyBound = copyBound
        return nil, "This item teaches a profession skill.", "Recipe", item
    end
    if not C_Item.GetItemStats then return nil, "Item stats are unavailable on this client.", "Unavailable" end
    local raw = item and C_Item.GetItemStats(ref)
    if (issecretvalue and issecretvalue(raw)) or (_G.issecrettable and type(raw) == "table" and _G.issecrettable(raw)) then
        return nil, "The client is hiding item stats.", "Unavailable"
    end
    if not item or not Plain(raw, "table") then
        local cached = C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(id)
        if received[id] ~= nil or (Plain(cached, "boolean") and cached) then
            return nil, "The loaded item has no readable equipment stats.", "Unavailable", item
        end
        if request then Gear.Request(id) end
        return nil, "Waiting for item data", "Loading", item
    end
    item.actual, item.copyBound = {}, copyBound
    for i, aliases in ipairs(keys) do
        local value
        for _, key in ipairs(aliases) do
            if issecretvalue and issecretvalue(raw[key]) then return nil, "Item stats are hidden.", "Unavailable", item end
            if raw[key] ~= nil and not Plain(raw[key], "number") then return nil, "Item stats are incomplete.", "Unavailable", item end
            if raw[key] ~= nil then value = raw[key] break end
        end
        item.actual[i] = value or 0
    end
    item.slots = planner.ItemPositions[item.loc]
    local index = item.slots and slotIndex[item.slots[1]]
    item.model = index and model.Item(id, index)
    -- The shared catalog omits many leveling greens. Use the client's armor
    -- material and exact rolled stats locally, never to encode a shared bucket.
    if not item.model and index and index <= 9 and index ~= 2 and item.classID == 4
        and Plain(item.subclassID, "number") and item.subclassID >= 1 and item.subclassID <= 4
        and Plain(item.required, "number") and Plain(item.quality, "number") and item.quality <= 2 then
        item.model = { type = model.SourceType[index], armor = item.subclassID, required = item.required,
            faction = 0, classes = 0, profession = 0, dps = 0, estimated = true }
    end
    item.suffix = fields[7] or 0
    item.uncertain = item.setID or (item.category and item.category > 0) or item.unique
    for i = 2, 6 do if (fields[i] or 0) > 0 then item.uncertain, item.enchanted = true, true end end
    return item
end

-- A protected read can also fail in the loot panel or while checking a peer's link.
function Gear.Read(ref, copyBound, request)
    local ok, item, reason, state, partial = pcall(ReadItem, ref, copyBound, request)
    if not ok then return nil, "The equipment API did not return a readable item.", "Unavailable" end
    return item, reason, state, partial
end

local function ExactScore(item, combo, tree)
    if not item.model then return nil, "This item is outside QuestLoom's equipment catalog." end
    local catalog = item.model
    local dps = catalog.dps
    if dps > 0 and (catalog.ilvl ~= item.score or item.suffix ~= 0) then
        return nil, "This weapon’s damage or suffix differs from the catalog."
    end
    return model.Score(item.actual, dps, combo.classID, tree)
end

local function ObserveSlot(row, combo, draft, index, share, request)
    local itemID = GetInventoryItemID and GetInventoryItemID("player", row.slot)
    local link = _G.GetInventoryItemLink and _G.GetInventoryItemLink("player", row.slot)
    if issecretvalue and (issecretvalue(itemID) or issecretvalue(link)) then
        return "Unavailable", "The client is hiding this equipment slot."
    end
    row.id, row.link = Plain(itemID, "number") and itemID or Gear.ItemID(link), Plain(link, "string") and link or nil
    if not (GetInventoryItemID and _G.GetInventoryItemLink) then return "Unavailable", "Equipment could not be read on this client." end
    if itemID == nil and link == nil then return "Empty", "This slot is empty.", share and 0 or 63 end
    if not share then return "Private", "Sharing excludes this equipment slot." end
    if not row.link then
        if row.id and received[row.id] == nil then
            if request then Gear.Request(row.id) end
            return "Loading", "Waiting for the equipped item link."
        end
        return "Unavailable", "The equipped item link could not be read."
    end
    local item, reason, state, metadata = Gear.Read(row.link, true, request)
    row.item = item or metadata
    if not item then return state or "Unavailable", reason end
    if not combo or not model.Builds[combo.classID] or not model.Builds[combo.classID][draft.tree] then
        return "Unsupported", "The recorded race, class, or talent build is outside the equipment model."
    end
    local catalog = item.model
    if not catalog or catalog.estimated then return "Unsupported", "This item is outside QuestLoom's equipment catalog." end
    if catalog.complex or item.uncertain then
        return "Unsupported", "Set effects, unique rules, or enchantments need individual review."
    end
    if not model.Eligible(catalog, combo.classID, draft.level, combo.faction == "Alliance" and 1 or 2, index) then
        return "Unsupported", "The item’s slot, level or restrictions do not match the model."
    end
    local score, why = ExactScore(item, combo, draft.tree)
    if not score then return "Unsupported", why or "The item’s stats cannot be scored." end
    local _, codes = model.Ranges(draft, index, combo)
    if not codes[score] then return "Unsupported", "The actual item's stats do not match a published score bucket." end
    row.score = score
    return "Scored", "Uses the exact item’s stats and the selected build.", codes[score]
end

function Gear.Equipment(draft, manifest, share, request)
    local combo = manifest.combos[draft.combo]
    local result = { rows = {}, scored = 0, occupied = 0, empty = 0, unresolved = 0, loading = 0, unobserved = 0 }
    for index, slot in ipairs(planner.slots) do
        local row = { slot = slot[1], name = slot[2] }
        local ok, state, reason, code = pcall(ObserveSlot,row, combo, draft, index, share ~= false, request)
        if not ok then state,reason,code = "Unavailable","The equipment API did not return a readable item.",nil end
        row.state, row.reason, row.code = state, reason, code or 63
        result.rows[index] = row
        if state == "Empty" then result.empty = result.empty + 1
        elseif row.id or row.link then result.occupied = result.occupied + 1
        else result.unobserved = result.unobserved + 1 end
        if state == "Scored" then result.scored = result.scored + 1
        elseif state ~= "Empty" and state ~= "Private" then result.unresolved = result.unresolved + 1 end
        if state == "Loading" then result.loading = result.loading + 1 end
    end
    result.summary = ("%d of %d equipped items scored"):format(result.scored, result.occupied)
    return result
end

function Gear.Disclose(draft, manifest, omitted, share, request)
    local equipment = Gear.Equipment(draft, manifest, share, request ~= false)
    for index, row in ipairs(equipment.rows) do draft.gear[index] = row.code end
    if equipment.unresolved > 0 and share ~= false then
        omitted[#omitted + 1] = ("%d equipment slots need review."):format(equipment.unresolved)
    end
    return equipment
end

local strength = { review = 1, none = 2, possible = 3, clear = 4 }

local function ReadEquipped(links, index)
    local link = links[index]
    if link == false then return false end
    if type(link) == "string" and link ~= "?" then return Gear.Read(link, true, true) end
end

local function ExactInterval(item, links, index, combo, tree)
    local equipped = ReadEquipped(links, index)
    if equipped == nil then return nil, "The exact slot is unknown" end
    if item.model.profession ~= 0 then return nil, "Profession requirement needs checking" end
    if item.model.complex and not (item.unique or (item.category and item.category > 0)) then
        return nil, "Set or item effects need review"
    end
    if item.unique or (item.category and item.category > 0) then
        local matches = 0
        for i = 1, 17 do
            local other = i ~= index and ReadEquipped(links, i)
            if other == nil then return nil, "Uniqueness needs the full loadout" end
            if other and (other.id == item.id or (item.category and item.category > 0 and other.category == item.category)) then
                matches = matches + 1
            end
        end
        if matches >= (item.limit and item.limit > 0 and item.limit or 1) then return nil, "Unique-equip limit reached" end
    end
    local old = equipped == false and 0 or ExactScore(equipped, combo, tree)
    if not old or item.enchanted or item.setID or (equipped and (equipped.enchanted or equipped.setID
        or (equipped.model and equipped.model.complex))) then return nil, "Set, effect or enchantment needs review" end
    if index >= 15 then
        if not (equipped and equipped.model and equipped.model.weapon == item.model.weapon
            and equipped.model.ranged == item.model.ranged) then return nil, "Weapon training is unknown" end
        if index == 16 then
            local main = ReadEquipped(links, 15)
            if not main or not main.model or main.model.hand == 4 then return nil, "Main-hand combination needs review" end
        elseif index == 15 and item.loc == "2HWEAPON" then
            local off = ReadEquipped(links, 16)
            if off == nil then return nil, "Off-hand tradeoff is unknown" end
            if off then
                local score = ExactScore(off, combo, tree)
                if not score or off.uncertain or off.model.complex then return nil, "Off-hand effects need review" end
                old = old + score
            end
        end
    end
    return { min = old, max = old, estimated = equipped and equipped.model.estimated }
end

function Gear.Transfer(item)
    if item.copyBound == true then return "bound", "This copy is already bound." end
    if item.bind ~= nil and item.bind ~= 0 and item.bind ~= 2 and item.bind ~= 3 then
        return "bound", "The item’s binding prevents a guild transfer."
    end
    if item.bind == nil or (item.bind ~= 0 and item.copyBound ~= false) then
        return "unknown", "Transferability of this copy is unknown"
    end
    return "transferable", "Transferable"
end

function Gear.Compare(item, row, build, group)
    local transfer, transferReason = Gear.Transfer(item)
    if transfer == "bound" then return end
    local profile = row.snapshot
    local note = build or profile
    local exact = row.detail and row.detail.gear
    if not item.slots or not (note or (exact and exact.live)) then return end
    if build and profile.exact and profile.exact[group] and profile.exact[group].at == build.observedAt then
        exact = { live=true,at=build.observedAt,value=profile.exact[group].value }
    end
    local manifest = note and manifests.Get(note.revision)
    local published = manifest and manifest.combos[note.combo]
    local result = { row = row, state = "review", reason = "Equipment model unavailable" }
    if not item.model or (not (exact and exact.live) and not (published and manifest.GearBucket)) then return result end
    local combo = published
    local tree = published and note.tree or 0
    if exact and exact.live and row.classID and (not published or row.classID ~= published.classID) then
        combo = { classID = row.classID }
        tree = 0
    end
    local currentLevel = row.facts and row.facts.level.value or row.level or note and note.level
    if not combo or not currentLevel then return result end
    local score = ExactScore(item, combo, tree)
    local future = item.required and item.required > currentLevel or item.model.required > currentLevel
    local level = future and math.max(item.required or 0, item.model.required) or currentLevel
    local faction = combo.faction and (combo.faction == "Alliance" and 1 or 2)
    local inspected
    for _, slot in ipairs(item.slots) do
        local index = slotIndex[slot]
        if model.Eligible(item.model, combo.classID, level, faction, index) then
            local code = note and note.gear[index]
            local interval
            local exactReason
            if exact and exact.live then
                interval, exactReason = ExactInterval(item, exact.value, index, combo, tree)
            elseif code == 0 then
                interval = { min = 0, max = 0 }
            elseif code and code ~= 63 then
                local bands = model.Ranges(note, index, combo)
                interval = bands[code]
            end
            local state, reason
            if profile and profile.unverified then state,reason = "review","Unverified hint · confirm directly with the player"
            elseif build and (build.stale or build.level ~= currentLevel or row.classID and row.classID ~= combo.classID) then
                state,reason = "review","Outdated build or changed roster level or class"
            elseif not faction and item.model.faction ~= 0 then state, reason = "review", "Faction eligibility is unknown"
            elseif future then state, reason = "review", "Future level " .. level
            elseif (not exact or not exact.live) and row.facts and row.facts.gear and row.facts.gear.confidence == "stale" then
                state, reason = "review", "Roster level or class differs from the scan"
            elseif transfer == "unknown" then state, reason = "review", transferReason
            elseif not Plain(item.required, "number") then state, reason = "review", "Required level is unknown"
            elseif exact and exact.live and exactReason then state, reason = "review", exactReason
            elseif not (exact and exact.live) and (item.uncertain or item.model.complex) then state, reason = "review", "Unique, set, enchantment or effect constraints"
            elseif item.model.profession ~= 0 then state, reason = "review", "Profession requirement needs checking"
            elseif index >= 15 and not (exact and exact.live) then state, reason = "review", "Weapon training and hand combinations need checking"
            elseif not interval then state, reason = "review", "The equipped slot has no comparable score"
            elseif not score then state, reason = "review", "The drop’s stats or weapon damage cannot be scored"
            else
                state = model.Compare(score, interval)
                reason = exact and exact.live and "Authorized exact loadout"
                    or code == 0 and "Confirmed empty slot" or "Shared score interval"
                if state == "clear" and (item.model.estimated or interval.estimated) then
                    state, reason = "possible", "Armor restrictions or effects need confirmation"
                end
            end
            local candidate = { row = row, state = state, reason = reason, slot = planner.slots[index][2],
                interval = interval, score = score, future = future, level = currentLevel, tree = tree,
                exactAt = exact and exact.live and exact.at or nil, transfer = transfer }
            if not inspected or strength[state] > strength[inspected.state]
                or (state == inspected.state and interval and (not inspected.interval or interval.max < inspected.interval.max)) then
                inspected = candidate
            end
        end
    end
    return inspected
end

-- Rank clear gains by their lower bound and possible gains by their upper bound.
local function UpgradeGain(match)
    if not match or (match.state ~= "clear" and match.state ~= "possible") then return end
    return match.score - (match.state == "clear" and match.interval.max or match.interval.min)
end

-- Read only the slots the exact comparison needs, including the other hand
-- or a unique-equipped item. An unreadable link is not an empty slot.
local function WornLink(links, index)
    local slot = planner.slots[index][1]
    local id = GetInventoryItemID("player", slot)
    local link = _G.GetInventoryItemLink("player", slot)
    if issecretvalue and (issecretvalue(id) or issecretvalue(link)) then return end
    if id == nil and link == nil then link = false
    elseif not Plain(link, "string") or Gear.ItemID(link) ~= id then
        if Plain(id, "number") then Gear.Request(id) end
        return
    end
    links[index] = link
    return link
end

function Gear.PlayerGain(item, draft)
    local combo = manifests.latest.combos[draft.combo]
    if not combo or draft.level < 1 or not (GetInventoryItemID and _G.GetInventoryItemLink) then return end
    local links = setmetatable({}, {__index=WornLink})
    local row = { snapshot=draft, classID=combo.classID, detail={gear={live=true, value=links}} }
    local ok, match = pcall(Gear.Compare, item, row)
    if ok then return UpgradeGain(match) end
end

-- Compare the last active outfit only. A spare outfit can still be inspected
-- in Loot, but shouldn't win a bag suggestion over what was actually worn.
function Gear.BestUpgrade(item, row, best)
    local profile = row.snapshot
    local group = profile and profile.active == 2 and 2 or 1
    local build = profile and profile.builds and profile.builds[group]
    if not row.classID or (profile and profile.unverified) or (build and build.stale) then return best end
    if profile and profile.builds and next(profile.builds) and not build then return best end
    local match = Gear.Compare(item, row, build, group)
    local gain = UpgradeGain(match)
    if not gain then return best end
    match.gain = gain
    match.at = match.exactAt or (build and build.observedAt) or (profile and profile.observedAt)
    return Gear.BetterUpgrade(match, best)
end

function Gear.BetterUpgrade(match, best)
    if not match then return best end
    if not best then return match end
    if match.state ~= best.state then return match.state == "clear" and match or best end
    if match.gain ~= best.gain then return match.gain > best.gain and match or best end
    if (match.at or 0) ~= (best.at or 0) then return (match.at or 0) > (best.at or 0) and match or best end
    return match.row.name < best.row.name and match or best
end

function Gear.Candidates(item, rows, hideStale, playerGain)
    local results, groups = {}, {}
    local counts = { evaluated = 0, upgrades = 0, unresolved = 0, excluded = 0, unknown = 0 }
    if not item then return results, counts end
    for _, row in ipairs(rows) do
        local builds = row.snapshot and row.snapshot.builds
        local function Compare(build,group)
        if hideStale and build and build.stale then return end
        local result = Gear.Compare(item,row,build,group)
        local gain = UpgradeGain(result)
        if playerGain and gain and playerGain > gain then
            counts.excluded = counts.excluded + 1
            return
        end
        if result then
            result.group,result.at = group,build and build.observedAt
            local key = row.ownerID or row.ownerAlias or row.tag or row.name
            result.ownerKey = key
            groups[key] = math.max(groups[key] or 0, result.future and 0 or strength[result.state])
            results[#results + 1] = result
            if result.state == "review" then counts.unresolved = counts.unresolved + 1
            else
                counts.evaluated = counts.evaluated + 1
                if result.state ~= "none" then counts.upgrades = counts.upgrades + 1 end
            end
        elseif Gear.Transfer(item) ~= "bound" and not (row.snapshot or (row.detail and row.detail.gear and row.detail.gear.live)) then
            counts.unknown = counts.unknown + 1
        else counts.excluded = counts.excluded + 1
        end
        end
        if builds and next(builds) then
            for group=1,2 do if builds[group] then Compare(builds[group],group) end end
        else Compare() end
    end
    table.sort(results, function(a, b)
        if (a.future == true) ~= (b.future == true) then return not a.future end
        if a.ownerKey ~= b.ownerKey then
            if groups[a.ownerKey] ~= groups[b.ownerKey] then return groups[a.ownerKey] > groups[b.ownerKey] end
            return a.ownerKey < b.ownerKey
        end
        if a.state ~= b.state then return strength[a.state] > strength[b.state] end
        if a.row.name == b.row.name then return (a.group or 0) < (b.group or 0) end
        return a.row.name < b.row.name
    end)
    return results, counts
end

if addon.Profiler then Gear.Candidates = addon.Profiler.Wrap("Compare guild loot recipients", Gear.Candidates) end
