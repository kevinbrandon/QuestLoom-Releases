local _, addon = ...
local View = {}
addon.GuildFinderView = View
local ui, present, finder = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildFinder
local EMPTY = {}
local classes = { 1, 2, 3, 4, 5, 7, 8, 9, 11 }

local function Label(value, missing) return value ~= nil and tostring(value) or missing or "Unavailable" end

local function Select(state, key)
    state.selected = key
    state.detailAnchor = {}
end

local function Header(rows, label, button, page)
    rows[#rows + 1] = { key = "section:" .. label, title = label, heading = true,
        button = button, action = page and function() ui.Open(page) end }
end

local function Open(label, page, hint)
    return present.Action(label, function() ui.Open(page) end, hint)
end

local function GearCount(note)
    local scored, empty = 0, 0
    for _, code in ipairs(note and note.gear or EMPTY) do
        if code == 0 then empty = empty + 1 elseif code < 63 then scored = scored + 1 end
    end
    return scored, empty
end

local function Seen(row)
    return row.observedAt or row.snapshotAt or row.snapshot and row.snapshot.observedAt
end

local function Builds(rows,profile,class)
    local active = profile.active or profile.talentActive
    local talents = {active = profile.talentActive or active}
    for group=1,2 do
        local title = active == 0 and group == 1 and "Current outfit" or group == 1 and "Primary" or "Secondary"
        if group == active then title = title.." · Active at scan" end
        local build = profile.builds[group]
        local ranks = profile.ranks and profile.ranks[group]
        local preview = ranks and addon.GuildTalentView.Read(class, group, ranks)
        talents[group] = preview
        local totals = preview and preview.totals or profile.trees[group]
        local prefix = "build:" .. group .. ":"
        rows[#rows+1] = {key=prefix.."summary", title=title,
            meta=build and ("Gear · "..present.Age(build.observedAt)) or "Gear private or unscanned",
            right=totals and table.concat(totals," / ") or "Totals unknown"}
        if build then
            local scored,empty = GearCount(build)
            rows[#rows+1] = {key=prefix.."gear", title=present.Build(class,build.tree),
                meta=("%d scored · %d empty · %d unknown"):format(scored,empty,17-scored-empty)}
        end
        if totals then
            for t,n in ipairs(totals) do
                rows[#rows+1] = {key=prefix.."tree:"..t, title=present.Build(class,t), right=n.." points"}
            end
        end
    end
    if talents[1] or talents[2] then
        local group = talents[talents.active] and talents.active or talents[1] and 1 or 2
        rows[#rows+1] = present.Action("Inspect talents", function() ui.InspectTalents(group) end)
    end
    return talents
end

local function Alts()
    local scope, members = finder.GuildRoster()
    local byGUID = {}
    for _, member in pairs(members or EMPTY) do
        if member.identity and not member.ambiguous then byGUID[member.identity] = member end
    end
    local result, byKey, current = {}, {}, nil
    for _, entry in ipairs(addon.CharacterStorage.Characters()) do
        local record = entry.record
        local history = record.guildServiceHistory
        local observation = history and history.version == 1 and history.guilds and history.guilds[scope] or EMPTY
        local xp, maximum = observation.xp, observation.xpMax
        if not maximum and finder.LocalXP then xp, maximum = finder.LocalXP(record) end
        local age = observation.at or record.bags and record.bags.at
        local alt = { key = entry.key, name = addon.CharacterStorage.CharacterName(record), observation = observation,
            member = byGUID[entry.key], record = record, current = entry.current, at = age, xp = xp, maximum = maximum }
        result[#result + 1], byKey[alt.key] = alt, alt
        if alt.current then current = alt end
    end
    return result, byKey, current
end

local function Progress(row, alt)
    -- A local observation also covers characters with live sharing off.
    local xp, maximum
    if alt then xp, maximum = alt.xp, alt.maximum end
    if row and (not maximum or maximum > 0 and not xp) then xp, maximum = row.xp, row.maximum end
    if maximum == 0 then return nil, "Max level", "Max level" end
    if xp and maximum and maximum > 0 then
        local percent = math.floor(100 * xp / maximum)
        return xp / maximum, percent .. "% XP", ("%d%% · %d / %d XP"):format(percent, xp, maximum)
    end
    if row and row.percent then return row.percent / 100, row.percent .. "% XP", row.xpText or row.percent .. "% XP" end
    return nil, nil, row and row.xpText or "XP unavailable"
end

local function AltRow(alt, action, selected)
    local o = alt.observation
    local rested = o.rested and o.rested < 31 and o.rested * 5
    local xp, xpText = Progress(nil, alt)
    local level = o.level or alt.member and alt.member.level
    local facts = {}
    if level then facts[#facts + 1] = "Level " .. level end
    if rested then facts[#facts + 1] = rested .. "% rested" end
    if o.free then facts[#facts + 1] = o.free .. " free bag slots" end
    if not o.level then facts[#facts + 1] = "Log in to update" end
    if alt.at then facts[#facts + 1] = present.Age(alt.at) end
    local meta = table.concat(facts, " · ")
    return present.Result(alt.key, alt.name, meta, action, { right = xpText or "XP unavailable",
        meter = xp, selected = selected, selfPortrait = alt.current, classID = alt.member and alt.member.classID })
end

local function Inventory(alt, recipes)
    if addon.CharacterInventoryView then ui.Suspend() addon.CharacterInventoryView.Show(alt.key, recipes) end
end

local function Recommendations(profiles)
    local scope = finder.GuildRoster()
    local entries = {}
    if scope then
        for index, suggestion in ipairs(addon.GuildCrafting.Dashboard(scope, profiles)) do
            entries[suggestion.key] = { rank = index, reason = table.concat(suggestion.reasons, " · ") }
        end
    end
    return entries
end

local function PersonalDetails(rows, alt, alts, profiles)
    local facts = alt.observation
    local info = {}
    if facts.rested and facts.rested < 31 then info[#info + 1] = facts.rested * 5 .. "% rested" end
    if facts.free then info[#info + 1] = facts.free .. " free bag slots" end
    rows[#rows + 1] = { title = #info > 0 and table.concat(info, " · ") or "Log in to update",
        meta = "Last observation · " .. present.Age(alt.at) }
    rows[#rows + 1] = { title = "Hearthstone · " .. (facts.hearthName or "Destination unknown"),
        meta = not facts.hearthName and present.Zone(facts.hearth) or nil }
    rows[#rows + 1] = present.Action("View bank and bags", function() Inventory(alt, false) end)
    rows[#rows + 1] = present.Action("View recipes", function() Inventory(alt, true) end)
    for _, balance in ipairs(addon.CharacterMoney.Rows(alt.record, alts)) do
        balance.wrap = true
        rows[#rows + 1] = balance
    end
    local reason = Recommendations(profiles or finder.Profiles(""))[alt.key]
    if reason and reason.reason ~= "" then
        rows[#rows + 1] = { title = "Guild opportunities", meta = reason.reason, wrap = true }
    end
end

local function CharacterSkills(row, alt)
    if row and row.rosterSkills and #row.rosterSkills > 0 then return row.rosterSkills end
    if row and row.skills and #row.skills > 0 then return row.skills end
    if not alt or not alt.record.professions then return EMPTY end
    local knowledge, skills = addon.ProfessionKnowledge, {}
    for _, entry in ipairs(knowledge.List(alt.record)) do
        skills[#skills + 1] = entry.name .. " " .. knowledge.RankLabel(entry.skill)
    end
    return skills
end

local function Professions(rows, row, alt)
    local skills = CharacterSkills(row, alt)
    local note = row.snapshot
    local counts, total = {}, 0
    for _, id in pairs(note and note.recipes or EMPTY) do
        counts[id], total = (counts[id] or 0) + 1, total + 1
    end
    local function Browse(id)
        return function() addon.GuildServiceView.ShowRecipes(row.identity, id) end
    end
    local labels = {}
    if not alt and not row.localView and row.identity and total > 0 then
        local age = present.Age(note.times and note.times.recipes)
        rows[#rows+1] = { key="shared-recipes", title=total == 1 and "1 shared recipe" or total.." shared recipes",
            meta=note.unverified and "Via guildmate · unverified" or note.incomplete and "Partial profile" or age,
            button="View recipes", action=Browse(), heading=true }
        for id in pairs(counts) do
            local name = addon.ProfessionKnowledge.SkillLabel(id)
            if name then labels[name] = id end
        end
    elseif not alt and not row.localView and row.identity and (note or #skills > 0) then
        rows[#rows+1] = { title="No recipes shared", wrap=true,
            meta="They can open their profession window and share Learned recipes in Guild Info." }
    end
    for _, profession in ipairs(skills) do
        -- Roster and live labels can include a rank or a rank/cap suffix.
        local id = labels[profession] or labels[profession:match("^(.-) %d+/?%d*$")]
        local count = counts[id]
        rows[#rows+1] = { title=profession, action=id and Browse(id),
            button=count and (count == 1 and "1 recipe" or count.." recipes") }
    end
end

local function Training(rows, data, when)
    local title = data.hunter and "Hunter pet" or "Warlock demon"
    local family = data.family > 0 and _G.GetPetFamilyName and _G.GetPetFamilyName(data.family)
    if not (issecretvalue and issecretvalue(family)) and type(family) == "string" then title = title.." · "..family end
    local meta = "Level "..data.level
    if data.points then meta = meta.." · "..data.points.." training points remaining" end
    rows[#rows+1] = {title=title,heading=true,meta=meta,right=present.Age(when)}
    for _,id in ipairs(data.spells) do
        local name, icon = present.Spell(id,"Pet ability")
        local rank = C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
        if issecretvalue and issecretvalue(rank) then rank = nil end
        rows[#rows+1] = {title=name,icon=icon,right=rank}
    end
    local label = data.hunter and "Pet trainer" or "Demon trainer"
    local status = data.pending < 0 and "No visit recorded" or data.pending.." to check"
    if data.cost > 0 then
        status = status.." · "..(_G.GetCoinTextureString and _G.GetCoinTextureString(data.cost) or data.cost.."c")
    end
    rows[#rows+1] = {title=label,right=status}
    for _,id in ipairs(data.offers) do
        local name, icon
        if data.hunter then name, icon = present.Spell(id,"Pet skill")
        else name, icon = present.Item(id) end
        rows[#rows+1] = {title=name,icon=icon,meta="Training to check"}
    end
end

local function CharacterDetail(row, alt, alts, profiles)
    if not row then
        local rows = { AltRow(alt) }
        PersonalDetails(rows, alt, alts, profiles)
        return { title = alt.name, rows = rows }
    end
    local meter, _, xpText = Progress(row, alt)
    local note, talents = row.snapshot
    local class = present.Class(row.classID)
    local rows = {
        { title = ("Level %s %s · %s"):format(Label(row.level), class, present.Presence(row)), meta = row.zone, wrap = true },
        { title = xpText,
            meta = alt and "Your character" or row.live and "Live guild profile" or row.fromRoster and "Guild roster" or "Last shared profile",
            right = present.Age(alt and alt.at or Seen(row)), meter = meter },
    }
    if alt then PersonalDetails(rows, alt, alts, profiles) end
    if addon.GuildOutfit then addon.GuildOutfit.Character(rows,row) end
    if row.ownerAlias or row.tag then rows[#rows + 1] = { title = "Linked owner · " .. (row.ownerAlias or row.tag) } end
    Professions(rows, row, alt)
    if note and note.builds then
        rows[#rows+1] = {title=note.source,meta=note.unverified and "Confirm with the owner before making plans." or
            note.origin ~= row.identity and note.ownerName and "Alt claimed by "..note.ownerName or nil}
        for _,key in ipairs(addon.GuildWire.order) do
            local when = note.times[key]
            if when and key ~= "outfit" and key ~= "training" then rows[#rows+1] = {title=addon.GuildWire.sections[key][1],right=present.Age(when)} end
        end
        if note.training then Training(rows,note.training,note.times.training) end
        if note.incomplete then rows[#rows+1] = {title="Partial coverage · some pages unavailable"} end
        talents = Builds(rows,note,row.classID)
    elseif note then
        local scored, empty = GearCount(note)
        rows[#rows + 1] = { title = ("%d scored equipment slots · %d empty · %d unknown"):format(scored, empty, 17 - scored - empty),
            meta = "Shared profile · " .. addon.GuildProfile.Age(note) }
        for tree, value in ipairs(note.talents or EMPTY) do
            if value ~= 63 then rows[#rows + 1] = { title = present.Build(row.classID, tree), right = value .. " points" } end
        end
        if note.coverage then rows[#rows + 1] = { title = #note.coverage.order .. " covered quest completions" } end
    else rows[#rows + 1] = { title = "Equipment coverage unknown", meta = "This roster member has no shared equipment profile." } end
    talents = talents or {}
    talents.guides = addon.GuildTalentView.Guides(row.classID)
    if not talents[1] and not talents[2] and #talents.guides > 0 then
        rows[#rows+1] = present.Action("Icy Veins builds", function() ui.InspectTalents(0) end, "Level 60 PvE")
    end
    local function QuestAction(id, label, prefix)
        local action = present.Action(present.Quest(id), function() addon.GuildQuestsView.Show(id) end, label)
        action.key = prefix .. id
        return action
    end
    if note and note.blocks and note.blocks.F then
        for _,id in ipairs(note.blocks.F.quests) do rows[#rows+1]=QuestAction(id,"Pinned interest","pinned:") end
    end
    for i, goal in ipairs(row.displayGoals or EMPTY) do
        if i > 8 then break end
        rows[#rows + 1] = QuestAction(goal.id, row.live and "Shared active goal" or "Last shared quest goal", "goal:")
    end
    rows[#rows + 1] = present.Action("Copy name", function() ui.Copy("Copy character name", row.name) end)
    if not row.localView and present.CanWhisper(row) then rows[#rows + 1] = present.Action("Whisper", function() present.Whisper(row) end) end
    if addon.GuildPermissions then addon.GuildPermissions.Forget(rows,row) end
    return { title = row.name, rows = rows, talents = talents }
end

local function CharacterFilters(state)
    local classChoices = { { label = "Any class", value = false } }
    for _, id in ipairs(classes) do classChoices[#classChoices + 1] = { label = present.Class(id), value = id } end
    local filters = {
        { key = "status", label = "Status", choices = { { label = "Any status", value = false }, { label = "Online", value = "online" },
            { label = "Offline", value = "offline" }, { label = "Owner online", value = "owner" }, { label = "Offline alts", value = "alts" } } },
        { key = "class", label = "Class", choices = classChoices },
        { key = "role", label = "Role", choices = { { label = "Any role", value = false },
            { label = "Tank", value = "tank" }, { label = "Healer", value = "healer" }, { label = "Damage", value = "damage" } } },
        { key = "level", label = "Level", choices = { { label = "Any level", value = false },
            { label = "Levels 1–20", value = "1-20" }, { label = "Levels 21–40", value = "21-40" }, { label = "Levels 41–60", value = "41-60" } } },
    }
    local controls, activeFilters = {}, {}
    for _, filter in ipairs(filters) do
        local label = filter.label
        for _, choice in ipairs(filter.choices) do
            choice.checked = (state[filter.key] or false) == choice.value
            if choice.checked and choice.value then label = choice.label activeFilters[#activeFilters + 1] = label end
        end
        controls[#controls + 1] = { label = label, filter = true, selected = state[filter.key], action = function()
            ui.Picker(filter.label, filter.choices, function(value)
                state[filter.key], state.anchor = value or nil, {}
            end)
        end }
    end
    controls[#controls + 1] = { label = "My alts", selected = state.mine, action = function()
        state.mine, state.anchor = not state.mine or nil, {}
        Select(state, nil)
    end, hint = "Show your saved characters, including those outside this guild." }
    controls[#controls + 1] = { label = "Clear filters", filter = true, action = function() ui.Clear(state) end }
    return controls, activeFilters
end

local function Characters(state)
    local controls, filters = CharacterFilters(state)
    local terms = state.query or ""
    for _, key in ipairs({ "class", "role", "level" }) do
        if state[key] then terms = terms .. " " .. key .. ":" .. (key == "class" and addon.GuildParties.Class(state[key]).name or state[key]) end
    end
    local rows, detail = {}, nil
    local alts, byKey, current = Alts()
    if #filters > 0 then rows[#rows + 1] = { title = table.concat(filters, " · "), wrap = true } end
    local own = finder.OwnProfile()
    if own then own.localView = true end
    controls[#controls+1] = {filter=true,selected=state.fresh,label="Hide stale",action=function() state.fresh = not state.fresh end}
    local profiles = finder.Profiles(terms)
    local found
    local function Add(row, alt, destination)
        local key = alt and alt.key or row.identity or row.key or row.name
        local selected = key == state.selected
        local function Choose() Select(state, key) end
        local result
        if alt then alt.listed = true end
        if alt and (state.mine or not row) then
            result = AltRow(alt, Choose, selected)
        elseif row.localView then
            result = present.Result(key, "You · " .. row.name,
                (row.shareStatus or "Live profile off") .. " · " .. (row.zone or "Location unknown"),
                Choose, { selfPortrait = true, selected = selected })
        else
            local class, color = present.Class(row.classID)
            local description = ("Level %s %s · %s · %s"):format(Label(row.level), class, row.zone or "Location unknown", present.Presence(row))
            result = present.Result(key, row.name, description, Choose, {
                portraitGUID = row.identity, classID = row.classID, color = color, selected = selected })
        end
        local skills = CharacterSkills(row, alt)
        if #skills > 0 then
            result.meta = result.meta .. " · " .. table.concat(skills, ", ")
            result.wrap = true
        end
        local meter, label, xpText = Progress(row, alt)
        local age = present.Age(alt and alt.at or row and Seen(row))
        result.meter, result.right = meter, label or result.right or age
        result.hint = alt and "Your character" or row.live and "Shared live profile" or row.snapshot and row.snapshot.source or "Roster only"
        if label then result.hint = result.hint .. " · " .. xpText .. " · " .. age end
        destination = destination or rows
        destination[#destination + 1] = result
        found = true
        if selected then detail = CharacterDetail(row, alt, alts, terms == "" and profiles or nil) end
    end
    if (own or current) and (not state.mine or not state.status or state.status == "online" or state.status == "owner") then
        Add(own, current)
    end
    -- Group the filtered rows in first-seen order without changing the shared
    -- profiles or using a display name to grant access to personal data.
    local groups, owners, other = {}, {}, {}
    for _, row in ipairs(profiles) do
        -- Only an exact, unambiguous character ID can unlock personal data.
        local alt = not row.ambiguous and byKey[row.identity] or nil
        local mode = state.status
        local ownerOnline = row.availableNow or row.availableThrough
        local fresh = not state.fresh or not row.snapshot or (addon.GuildProfile.ServerTime() or math.huge)-row.snapshot.observedAt < 604800
        if (not alt or not alt.listed and not alt.current) and (not state.mine or alt) and fresh and (not mode or mode == "online" and row.availableNow
            or mode == "offline" and not row.availableNow or mode == "owner" and ownerOnline
            or mode == "alts" and not row.availableNow and (row.alt or row.ownerID or row.availableThrough)) then
            local owner = row.tag or row.ownerAlias
            local group = state.mine and rows or other
            if owner and not state.mine then
                local key = row.tag and "tag:" .. row.tag:lower() or "alias:" .. (row.ownerID or owner)
                group = owners[key]
                if not group then
                    group = { key = "owner:" .. key, title = owner }
                    groups[#groups + 1], owners[key] = group, group
                end
            end
            Add(row, alt, group)
        end
    end
    if #other > 0 then
        if #groups > 0 then other.key, other.title = "section:other", "Other characters" end
        groups[#groups + 1] = other
    end
    for _, group in ipairs(groups) do
        if group.title then
            rows[#rows + 1] = { key = group.key, title = group.title, color = { .72, .84, 1 }, indent = 8, compact = true }
        end
        for _, entry in ipairs(group) do
            if group.title then entry.indent = 24 end
            rows[#rows + 1] = entry
        end
    end
    if state.mine and (not state.status or state.status == "offline" or state.status == "alts") then
        local heading
        for _, alt in ipairs(alts) do
            if not alt.current and not alt.member and not alt.listed and present.NameMatches(terms, alt.name) then
                if not heading then Header(rows, "Other saved characters") heading = true end
                Add(nil, alt)
            end
        end
    end
    if not found then rows[#rows + 1] = { title = "No characters match these filters.", meta = "Clear filters or wait for the next automatic roster update." } end
    return { search = "Search character, class, zone, profession or BattleTag", controls = controls, rows = rows, detail = detail }
end

function View.ShowAlts(key, fromConfig)
    ui.SyncContext()
    ui.Clear(ui.State("Characters"), { mine = true, selected = key })
    ui.Open("Characters", fromConfig)
end

local function Overview()
    local rows = {}
    Header(rows, "Find a group", "View all groups", "Find Group")
    local own = finder.OwnProfile()
    local level = own and own.level
    local groups, busy, profiles = finder.SuggestParties(nil, "", ui.Refresh,
        level and { minimum = level - 3, maximum = level + 3 } or {}, "overview")
    for i = 1, math.min(3, #groups) do
        local group = groups[i]
        local names = {}
        for _, member in ipairs(group.members) do names[#names + 1] = member.name end
        rows[#rows + 1] = { key = group.key, title = table.concat(names, ", "),
            meta = ("%d shared quests · Levels %d–%d"):format(#group.shared, group.low, group.high) }
    end
    if #groups == 0 then
        rows[#rows + 1] = { title = busy and "Looking for nearby groups…" or "No nearby group within three levels.",
            button = "Widen level range", action = function() ui.State("Find Group").range = 6 ui.Open("Find Group") end }
        rows[#rows + 1] = present.Action("Include offline plans", function()
            ui.State("Find Group").mode = "planning" ui.Open("Find Group")
        end, "Planning ahead? Include guildmates who are offline.")
    end
    Header(rows, "Loot")
    rows[#rows + 1] = present.Action("Check a drop", function() addon.GuildLootView.Recipients() end, addon.GuildLootView.Summary() or "Link an item to see who could use it.")
    local equipment = addon.GuildLootView.Equipment()
    if equipment and equipment.unresolved > 0 then
        rows[#rows + 1] = present.Action("Review gear", function() addon.GuildLootView.Equipped() end,
            ("%s · %d empty slots · %d to review"):format(equipment.summary, equipment.empty, equipment.unresolved))
    end
    local sharing = finder.GuildSettings()
    for _,reminder in pairs(sharing and sharing.reminders or EMPTY) do
        rows[#rows+1] = present.Action("Review drop",function() addon.GuildLootView.Show(reminder.link) end,reminder.name.." · "..reminder.link)
    end
    rows[#rows + 1] = { key = "section:alts", title = "My alts", heading = true,
        button = "View all characters", action = function() View.ShowAlts() end }
    local alts = Alts()
    local suggestions = Recommendations(profiles or EMPTY)
    table.sort(alts, function(a, b)
        local first = suggestions[a.key] and suggestions[a.key].rank or math.huge
        local second = suggestions[b.key] and suggestions[b.key].rank or math.huge
        if first ~= second then return first < second end
        if a.current ~= b.current then return a.current == true end
        return a.name < b.name
    end)
    for i = 1, math.min(3, #alts) do
        local alt = alts[i]
        local row = AltRow(alt, function() View.ShowAlts(alt.key) end)
        local suggestion = suggestions[alt.key]
        if suggestion and suggestion.reason ~= "" then row.hint = suggestion.reason end
        rows[#rows + 1] = row
    end
    if #alts == 0 then rows[#rows + 1] = { title = "No local character scans yet." } end
    if sharing and not (sharing.grants and next(sharing.grants)) then
        Header(rows, "Privacy")
        rows[#rows + 1] = Open("Sharing", "Sharing", "Review character data and live profile settings.")
    end
    return { title = "Today", rows = rows }
end

ui.Register("Overview", Overview)
ui.Register("Characters", Characters)

function View.Show(fromConfig) ui.Open(nil, fromConfig == true) end
function View.Refresh() ui.Refresh() end
