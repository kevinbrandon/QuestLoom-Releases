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
    for group=1,2 do
        local active = profile.active or profile.talentActive
        local title = active == 0 and group == 1 and "Current outfit" or group == 1 and "Primary" or "Secondary"
        if group == active then title = title.." · Active at scan" end
        local build = profile.builds[group]
        local totals = profile.trees[group]
        local ranks = profile.ranks[group]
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
        if ranks and ranks.class == class then
            for t,tree in ipairs(addon.GuildTalentCatalog[class]) do
                local inspect = present.Action("Inspect "..present.Build(class,t),function()
                    local talents = {}
                    for i,node in ipairs(tree) do
                        local name,icon = present.Recipe(node.spell)
                        local prereq = node.parent > 0 and present.Recipe(tree[node.parent].spell)
                        talents[#talents+1] = {title=name,icon=icon,right=ranks.trees[t][i][3].."/"..node.max,
                            meta=prereq and "Requires "..prereq or "Row "..node.row,hint=name.." · Row "..node.row.." · Column "..node.col}
                    end
                    ui.Popup(title.." · "..present.Build(class,t),talents)
                end)
                inspect.key = prefix.."inspect:"..t
                rows[#rows+1] = inspect
            end
        end
    end
end

local function CharacterDetail(row)
    local note = row.snapshot
    local class = present.Class(row.classID)
    local rows = {
        { title = ("Level %s %s · %s"):format(Label(row.level), class, present.Presence(row)), meta = row.zone, wrap = true },
        { title = row.xpText or "XP unavailable",
            meta = row.live and "Live guild profile" or row.fromRoster and "Guild roster" or "Last shared profile",
            right = present.Age(Seen(row)), meter = row.percent and row.percent / 100 },
    }
    if addon.GuildOutfit then addon.GuildOutfit.Character(rows,row) end
    if row.ownerAlias or row.tag then rows[#rows + 1] = { title = "Linked owner · " .. (row.ownerAlias or row.tag) } end
    for _, profession in ipairs(row.rosterSkills or row.skills or EMPTY) do rows[#rows + 1] = { title = profession } end
    if note and note.builds then
        rows[#rows+1] = {title=note.source,meta=note.unverified and "Confirm with the owner before making plans." or
            note.origin ~= row.identity and note.ownerName and "Alt claimed by "..note.ownerName or nil}
        for _,key in ipairs(addon.GuildWire.order) do
            local when = note.times[key]
            if when and key ~= "outfit" then rows[#rows+1] = {title=addon.GuildWire.sections[key][1],right=present.Age(when)} end
        end
        if note.incomplete then rows[#rows+1] = {title="Partial coverage · some pages unavailable"} end
        Builds(rows,note,row.classID)
    elseif note then
        local scored, empty = GearCount(note)
        rows[#rows + 1] = { title = ("%d scored equipment slots · %d empty · %d unknown"):format(scored, empty, 17 - scored - empty),
            meta = "Shared profile · " .. addon.GuildProfile.Age(note) }
        for tree, value in ipairs(note.talents or EMPTY) do
            if value ~= 63 then rows[#rows + 1] = { title = present.Build(row.classID, tree), right = value .. " points" } end
        end
        if note.coverage then rows[#rows + 1] = { title = #note.coverage.order .. " covered quest completions" } end
    else rows[#rows + 1] = { title = "Equipment coverage unknown", meta = "This roster member has no shared equipment profile." } end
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
    return { title = row.name, rows = rows }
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
    controls[#controls + 1] = { label = "My guild alts", selected = state.mine, action = function() state.mine = not state.mine or nil end,
        hint = state.mine and "Showing your own known guild alts." or "Show your own known guild alts." }
    controls[#controls + 1] = { label = "Clear filters", filter = true, action = function() ui.Clear(state) end }
    if state.mine then activeFilters[#activeFilters + 1] = "My guild alts" end
    return controls, activeFilters
end

local function Characters(state)
    local controls, filters = CharacterFilters(state)
    local terms = state.query or ""
    for _, key in ipairs({ "class", "role", "level" }) do
        if state[key] then terms = terms .. " " .. key .. ":" .. (key == "class" and addon.GuildParties.Class(state[key]).name or state[key]) end
    end
    local rows, chosen = {}, nil
    if #filters > 0 then rows[#rows + 1] = { title = table.concat(filters, " · "), wrap = true } end
    local own = finder.OwnProfile()
    if own then
        own.localView = true
        rows[#rows + 1] = present.Result("my-profile", "You · " .. own.name,
            (own.shareStatus or "Private preview") .. " · " .. (own.zone or "Location unknown"),
            function() Select(state, "my-profile") end, { selfPortrait = true, right = own.xpText, selected = state.selected == "my-profile" })
        if state.selected == "my-profile" then chosen = own end
    end
    controls[#controls+1] = {filter=true,selected=state.fresh,label="Hide stale",action=function() state.fresh = not state.fresh end}
    local found = false
    local displayedOwner
    for _, row in ipairs(finder.Profiles(terms, state.mine)) do
        local mode = state.status
        local owner = row.ownerAlias or row.tag
        local ownerOnline = row.availableNow or row.availableThrough
        local key = row.identity or row.key or row.name
        if (not state.fresh or not row.snapshot or (addon.GuildProfile.ServerTime() or math.huge)-row.snapshot.observedAt < 604800) and (not mode or mode == "online" and row.availableNow or mode == "offline" and not row.availableNow
            or mode == "owner" and ownerOnline or mode == "alts" and not row.availableNow and (row.alt or row.ownerID or row.availableThrough)) then
            if owner and owner ~= displayedOwner then
                rows[#rows + 1] = { key = "owner:" .. key, title = owner, color = { .72, .84, 1 } }
            end
            displayedOwner = owner
            found = true
            local class, color = present.Class(row.classID)
            local description = ("Level %s %s · %s · %s"):format(Label(row.level), class, row.zone or "Location unknown", present.Presence(row))
            rows[#rows + 1] = present.Result(key, row.name, description, function() Select(state, key) end,
                { portraitGUID = row.identity, classID = row.classID, color = color, right = present.Age(Seen(row)), selected = key == state.selected,
                    hint = row.live and "Shared live profile" or row.snapshot and (row.snapshot.source or "Shared profile").." · "..present.Age(Seen(row)) or "Roster only" })
            if key == state.selected then chosen = row end
        end
    end
    if not found then rows[#rows + 1] = { title = "No characters match these filters.", meta = "Clear filters or refresh the roster." } end
    controls[#controls + 1] = { label = "Refresh", action = finder.Request }
    return { search = "Search character, class, zone, profession or BattleTag", controls = controls, rows = rows,
        detail = chosen and CharacterDetail(chosen) }
end

local function Alts()
    local scope, members = finder.GuildRoster()
    local byGUID = {}
    for _, member in pairs(members or EMPTY) do
        if member.identity and not member.ambiguous then byGUID[member.identity] = member end
    end
    local result = {}
    for _, entry in ipairs(addon.CharacterStorage.Characters()) do
        local record = entry.record
        local history = record.guildServiceHistory
        local observation = history and history.version == 1 and history.guilds and history.guilds[scope] or EMPTY
        local xp, maximum = observation.xp, observation.xpMax
        if not maximum and finder.LocalXP then xp, maximum = finder.LocalXP(record) end
        local age = observation.at or record.bags and record.bags.at
        result[#result + 1] = { key = entry.key, name = addon.CharacterStorage.CharacterName(record), observation = observation,
            member = byGUID[entry.key], record = record, current = entry.current, at = age, xp = xp, maximum = maximum }
    end
    return result
end

local function AltRow(alt, action, selected)
    local o = alt.observation
    local rested = o.rested and o.rested < 31 and o.rested * 5
    local xp = alt.xp and alt.maximum and alt.maximum > 0 and alt.xp / alt.maximum
    local level = o.level or alt.member and alt.member.level
    local facts = {}
    if level then facts[#facts + 1] = "Level " .. level end
    if rested then facts[#facts + 1] = rested .. "% rested" end
    if o.free then facts[#facts + 1] = o.free .. " free bag slots" end
    if not o.level then facts[#facts + 1] = "Log in to update" end
    if alt.at then facts[#facts + 1] = present.Age(alt.at) end
    local meta = table.concat(facts, " · ")
    local xpText = xp and ("%d%% XP"):format(math.floor(xp * 100)) or alt.maximum == 0 and "Max level" or "XP unavailable"
    return present.Result(alt.key, alt.name, meta, action, { right = xpText,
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

local function MyCharacters(state)
    local rows, detail = {}, nil
    local alts = Alts()
    for _, alt in ipairs(alts) do
        if present.NameMatches(state.query, alt.name) then
            rows[#rows + 1] = AltRow(alt, function() Select(state, alt.key) end, state.selected == alt.key)
            if state.selected == alt.key then
                local facts = alt.observation
                local destination = facts.hearthName or "Destination unknown"
                local reason = Recommendations(finder.Profiles(""))[alt.key]
                detail = { title = alt.name, rows = {
                    AltRow(alt), { title = "Hearthstone · " .. destination,
                        meta = not facts.hearthName and present.Zone(facts.hearth) or nil },
                    { title = "Last observation · " .. present.Age(alt.at), meta = "Saved observations from your own character." },
                    present.Action("View bank and bags", function() Inventory(alt, false) end),
                    present.Action("View recipes", function() Inventory(alt, true) end),
                } }
                for _, balance in ipairs(addon.CharacterMoney.Rows(alt.record, alts)) do
                    balance.wrap = true
                    detail.rows[#detail.rows + 1] = balance
                end
                if reason and reason.reason ~= "" then
                    table.insert(detail.rows, 4, { title = "Guild opportunities", meta = reason.reason, wrap = true })
                end
            end
        end
    end
    if #rows == 0 then rows[1] = { title = "No local character scans match.", meta = "Play a character and open its inventory to record a scan." } end
    return { search = "Search my characters", rows = rows, detail = detail,
        controls = { { label = "Clear filters", action = function() ui.Clear(state) end } } }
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
    Header(rows, "My characters", "View all characters", "My Characters")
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
        local row = AltRow(alt, function() ui.State("My Characters").selected = alt.key ui.Open("My Characters") end)
        local suggestion = suggestions[alt.key]
        if suggestion and suggestion.reason ~= "" then row.hint = suggestion.reason end
        rows[#rows + 1] = row
    end
    if #alts == 0 then rows[#rows + 1] = { title = "No local character scans yet." } end
    if sharing and not (sharing.grants and next(sharing.grants)) then
        Header(rows, "Privacy")
        rows[#rows + 1] = Open("Sharing", "Sharing", "Quest history is private.")
    end
    return { title = "Today", rows = rows, controls = { { label = "Refresh", action = finder.Request } } }
end

ui.Register("Overview", Overview)
ui.Register("Characters", Characters)
ui.Register("My Characters", MyCharacters)

function View.Show(fromConfig) ui.Open(nil, fromConfig == true) end
function View.Refresh() ui.Refresh() end
