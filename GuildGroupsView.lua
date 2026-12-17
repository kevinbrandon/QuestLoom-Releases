local _, addon = ...
local View = {}
addon.GuildGroupsView = View
local ui, present, groups, finder = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildGroups, addon.GuildFinder
local codec, sync = addon.GuildFlags, addon.GuildSync
local Plain = ui.Plain
local EMPTY = {}
local modes = { ready = "Ready now", switching = "Willing to switch", planning = "Planning" }
local activities = { leveling = "Leveling and quests", dungeon = "Dungeon" }
local sizes = { { label = "Any 2–5", value = false }, { label = "2", value = 2 }, { label = "3", value = 3 },
    { label = "4", value = 4 }, { label = "5", value = 5 } }
local roles = { { label = "Any role", value = false }, { label = "Tank", value = 32 },
    { label = "Healer", value = 16 }, { label = "Damage", value = 8 } }
local function MarkFixed(rows, own, instance)
    own.fixed = true
    local party = addon.PartyProgress and addon.PartyProgress.Roster() or {}
    local byGUID = {}
    for _, row in ipairs(rows) do byGUID[row.identity or row.name] = row end
    for _, member in ipairs(party) do
        local guid = UnitGUID and UnitGUID(member.unit)
        local person = Plain(guid, "string") and byGUID[guid]
        if not person and Plain(guid, "string") then
            local role = _G.UnitGroupRolesAssigned and _G.UnitGroupRolesAssigned(member.unit)
            local bit = Plain(role, "string") and codec.Flags[role:lower()]
            local level = UnitLevel and UnitLevel(member.unit)
            if bit and Plain(level, "number") and level > 0 then
                person = { key = guid, identity = guid, name = member.key, level = level,
                    partyAccount = "party:" .. guid, availableNow = not member.offline,
                    intent = { flags = bit + 2, dungeon = instance.id,
                        access = addon.QuestieLocations.CurrentDungeon() == instance.key } }
                rows[#rows + 1] = person
            end
        end
        if not person then return nil, "An existing party member needs a confirmed role." end
        person.fixed = true
    end
    return true
end

local function Choices(labels, state, key, fields)
    local result = {}
    for _, id in ipairs(fields) do result[#result + 1] = { label = labels[id], value = id, checked = state[key] == id } end
    return result
end

local function Destination(state)
    if state.activity ~= "dungeon" then
        local choices = { { label = "Any zone", value = false } }
        for _, zone in ipairs(addon.GuildManifest.latest.zones) do
            local name = present.Zone(zone)
            if name then choices[#choices + 1] = { label = name, value = name } end
        end
        return choices
    end
    local choices = {}
    for _, category in ipairs(addon.QuestieLocations and addon.QuestieLocations.DungeonGroups or EMPTY) do
        for _, row in ipairs(category.entries) do
            local id = row[2] and row[2][1]
            if id then choices[#choices + 1] = { label = row[1], value = { name = row[1], key = row.key, id = id } } end
        end
    end
    return choices
end

local function SetIntent(state, saved)
    if addon.GuildExchange then addon.GuildExchange.Mark("settings") end
    if sync.Seeking() then
        finder.SetIntent({ flags = saved.planFlags or 0, dungeon = state.dungeon and state.dungeon.id or 0,
            access = state.access, switching = saved.willingSwitch })
    end
end

local function Options(state, saved)
    local rows = { { title = "Your group intentions", meta = "Ready groups require a declared role and confirmed access." } }
    for i, label in ipairs({ "Tank", "Healer", "Damage", "Questing", "Dungeons" }) do
        local bit = 2 ^ (6 - i)
        local checked = codec.Has(saved.planFlags, bit)
        rows[#rows + 1] = present.Check(label, checked, function()
            saved.planFlags = (saved.planFlags or 0) + (checked and -bit or bit)
            SetIntent(state, saved)
        end)
    end
    rows[#rows + 1] = present.Check("Looking now", sync.Seeking(), function()
        if sync.Seeking() then finder.SetIntent(nil)
        else
            finder.SetIntent({ flags = saved.planFlags or 0, dungeon = state.dungeon and state.dungeon.id or 0,
                access = state.access, switching = saved.willingSwitch })
        end
    end)
    rows[#rows + 1] = present.Check("Confirm dungeon access", state.access, function()
        state.access = not state.access
        SetIntent(state, saved)
    end, state.dungeon and state.dungeon.name or "Choose a dungeon first.", state.dungeon == nil)
    rows[#rows + 1] = present.Check("Willing to switch characters", saved.willingSwitch, function()
        saved.willingSwitch = not saved.willingSwitch or nil
        SetIntent(state, saved)
    end)
    rows[#rows + 1] = present.Check("Willing to help", saved.willingHelp, function() saved.willingHelp = not saved.willingHelp or nil end)
    rows[#rows + 1] = present.Action("Adjust match priorities", function()
        local items = {}
        for _, pair in ipairs({ { "quests", "Shared quests" }, { "loot", "Dungeon loot" }, { "level", "Level fit" },
            { "interest", "Declared interest" }, { "travel", "Travel proximity" }, { "talents", "Talent fit" }, { "rested", "Rested XP" } }) do
            local key, label = pair[1], pair[2]
            local value = saved.weights and saved.weights[key] or groups.Weights[key]
            items[#items + 1] = present.Action(label .. " · " .. value, function()
                local choices = {}
                for weight = 0, 100, 5 do choices[#choices + 1] = { label = tostring(weight), value = weight } end
                ui.Picker(label .. " weight", choices, function(weight)
                    saved.weights = saved.weights or {}
                    saved.weights[key] = weight
                end)
            end)
        end
        ui.Popup("Match priorities", items)
    end)
    return rows
end

local function MemberAction(rows, person, meta)
    local class, color = present.Class(person.classID)
    local availability = person.availableThrough and "Switching alt" or present.Presence(person)
    if person.availableNow and not person.intent and not person.fixed then
        meta = (meta or class) .. " · Availability unconfirmed"
    end
    rows[#rows + 1] = { key = person.key, title = person.name, color = color, meta = meta or class,
        right = availability, wrap = true }
    if present.CanWhisper(person) then
        rows[#rows + 1] = present.Action("Whisper " .. person.name, function() present.Whisper(person) end)
    elseif person.availableThrough then
        rows[#rows + 1] = present.Action("Copy owner’s name", function() ui.Copy("Copy character name", person.availableThrough) end,
            person.availableThrough .. " would need to switch.")
    end
end

local function Dungeon(state, own, saved, minimum, maximum)
    local resultRows, detail = {}, nil
    if not (own and saved and state.dungeon) then return { { title = "Select a supported dungeon to find a group." } } end
    local roster = finder.Profiles("")
    addon.GuildOwners.Attach(roster, own)
    local ok, reason = MarkFixed(roster, own, state.dungeon)
    own.intent = { flags = saved.planFlags or 0, dungeon = state.dungeon.id, access = state.access, switching = saved.willingSwitch }
    own.fixed = true
    roster[#roster + 1] = own
    if not ok then resultRows[#resultRows + 1] = { title = reason, wrap = true } end
    local selection = { mode = ok and state.mode or "planning", dungeon = state.dungeon.id, questDungeon = state.dungeon.key,
        minimum = minimum, maximum = maximum, target = own.level, confirmOwners = state.confirmed, weights = saved.weights }
    local candidates, planning, missingFixed = {}, {}, false
    for _, row in ipairs(roster) do
        local search = state.query or ""
        if row.fixed or search == "" or present.NameMatches(search, row.name .. " " .. present.Class(row.classID) .. " " .. (row.zone or "")) then
            local candidate = groups.Candidate(row, own, selection)
            if row.fixed and not candidate then missingFixed=true end
            if candidate and (not state.role or row.fixed or codec.Has(candidate.flags, state.role)) then candidates[#candidates + 1] = candidate end
        end
    end
    if missingFixed then
        resultRows[#resultRows+1] = {title="A fixed party seat could not be confirmed.",
            meta="Check the level range, dungeon access and declared roles of everyone already grouped.",wrap=true}
        if selection.mode~="planning" then
            resultRows[#resultRows+1]=present.Action("Include offline plans",function() state.mode="planning" end)
        end
        return resultRows
    end
    local composed, warning = groups.Compose(candidates)
    if (not composed or composed.count < 5) and selection.mode == "ready" then
        local before = selection.mode
        selection.mode = "planning"
        for _, row in ipairs(roster) do
            local candidate = groups.Candidate(row, own, selection)
            if candidate then planning[#planning + 1] = candidate end
        end
        local alternative = groups.Compose(planning)
        selection.mode = before
        if alternative and alternative.count > (composed and composed.count or 0) then
            resultRows[#resultRows + 1] = present.Action("Show planning group", function() state.mode = "planning" end,
                alternative.count .. " compatible roles when planning. Attendance is unconfirmed.")
        end
    end
    if warning then resultRows[#resultRows + 1] = { title = warning, wrap = true } end
    local travel = finder.GroupTravel(state.dungeon.key)
    if travel then
        resultRows[#resultRows + 1] = { title = ("Your approach · about %d min%s"):format(math.ceil(travel.seconds / 60),
            travel.option and travel.option.name and " via " .. travel.option.name or "") }
    end
    if not composed or composed.count == 0 then
        resultRows[#resultRows + 1] = { title = "No eligible assignments.",
            meta = "Review level range, declared roles, confirmed access and owner links.", wrap = true }
        return resultRows
    end
    local rolesUsed = { Tank = 0, Healer = 0, Damage = 0 }
    local memberRows = {}
    for _, member in ipairs(composed.members) do
        local candidate, role = member.candidate, member.role
        rolesUsed[role.name] = rolesUsed[role.name] + 1
        local coverage = math.floor(100 * (candidate.coverage[role.bit] or 0))
        MemberAction(memberRows, candidate.person, ("%s · Level %d · %s · %d%% evidence"):format(
            role.name, candidate.level, candidate.proximity or "Travel unknown", coverage))
    end
    local missing = {}
    if rolesUsed.Tank == 0 then missing[#missing + 1] = "tank" end
    if rolesUsed.Healer == 0 then missing[#missing + 1] = "healer" end
    if rolesUsed.Damage < 3 then missing[#missing + 1] = (3 - rolesUsed.Damage) .. " damage" end
    local label = composed.ready and selection.mode == "ready" and "Ready group" or "Suggested lineup"
    local summary = #missing > 0 and ("Missing " .. table.concat(missing, ", ")) or modes[selection.mode]
    resultRows[#resultRows + 1] = present.Result("lineup", label, summary, function() state.selected = "lineup" end,
        { right = composed.count .. "/5 roles", selected = state.selected == "lineup" })
    resultRows[#resultRows + 1] = present.Action("Confirm shown owners", function()
        state.confirmed = state.confirmed or {}
        for _, assignment in ipairs(composed.members) do
            local person = assignment.candidate.person
            if person.identity and not person.ownerConflict then state.confirmed[assignment.candidate.key] = true end
        end
    end, "Use when you know these characters belong to separate players.")
    if composed.alternative then
        resultRows[#resultRows + 1] = present.Result("alternate", "Alternative assignment", "Choose to review the alternate roles.",
            function() state.selected = "alternate" end, { selected = state.selected == "alternate" })
    end
    if state.selected == "lineup" then detail = { title = label, rows = memberRows }
    elseif state.selected == "alternate" and composed.alternative then
        local alternate = {}
        for _, assignment in ipairs(composed.alternative) do MemberAction(alternate, assignment.candidate.person, assignment.role.name) end
        detail = { title = "Alternative assignment", rows = alternate }
    end
    return resultRows, detail
end

local function Leveling(state, own, minimum, maximum)
    local term = state.query or ""
    if state.zone then term = term .. " zone:" .. state.zone end
    local filter = { minimum = minimum, maximum = maximum, role = state.role, mode = state.mode,
        planning = state.mode == "planning" }
    local matches, busy = finder.SuggestParties(state.size, term, ui.Refresh, filter)
    local rows, detail = {}, nil
    if #matches == 0 then
        rows[1] = { title = busy and "Searching the guild…" or "No nearby groups fit these choices.",
            meta = ("Levels %d–%d · %s"):format(minimum, maximum, modes[state.mode]), wrap = true }
        if not busy and state.size then rows[#rows + 1] = present.Action("Try any party size", function() state.size = nil end) end
        if not busy and state.mode ~= "planning" then
            rows[#rows + 1] = present.Action("Include offline plans", function() state.mode = "planning" end)
        end
        if not busy and state.size and state.size > 2 then
            local partial = finder.SuggestParties(state.size - 1, term, ui.Refresh, filter, "partial")
            if partial[1] then
                local names = {}
                for _, person in ipairs(partial[1].members) do names[#names + 1] = person.name end
                rows[#rows + 1] = { title = "Closest partial group · " .. table.concat(names, ", "),
                    right = (#partial[1].members) .. "/" .. state.size, wrap = true }
            end
        end
    end
    for _, group in ipairs(matches) do
        local names = {}
        for _, person in ipairs(group.members) do names[#names + 1] = person.name end
        rows[#rows + 1] = present.Result(group.key, table.concat(names, ", "),
            ("Levels %d–%d · %d shared quests"):format(group.low, group.high, #group.shared),
            function() state.selected = group.key end, { selected = state.selected == group.key })
        if state.selected == group.key then
            local detailRows = {}
            for _, member in ipairs(group.members) do
                local _, distance = groups.Proximity(own, member)
                MemberAction(detailRows, member, ("Level %d · %s"):format(member.level, distance or "Proximity unknown"))
            end
            for _, quest in ipairs(group.shared) do detailRows[#detailRows + 1] = { title = present.Quest(quest.id),
                meta = quest.sameStep and "Matching active step" or "Shared quest goal", right = quest.count .. " members" } end
            if group.both then detailRows[#detailRows + 1] = { title = "Separate tank and healer class options", meta = "Ask players which roles they want." } end
            detail = { title = "Group members", rows = detailRows }
        end
    end
    return rows, detail
end

local function FindGroup(state)
    state.mode, state.activity, state.range = state.mode or "ready", state.activity or "leveling", state.range or 3
    local own, saved = finder.OwnProfile(), finder.GuildSettings()
    local level = own and own.level or 1
    local minimum, maximum = math.max(1, level - state.range), math.min(60, level + state.range)
    local function Picker(label, choices, select) return { label = label, action = function()
        ui.Picker(label, choices, function(value) state.selected, state.anchor = nil, {} select(value) end)
    end } end
    local controls = {
        Picker(activities[state.activity], Choices(activities, state, "activity", { "leveling", "dungeon" }), function(value) state.activity = value end),
        Picker(modes[state.mode], Choices(modes, state, "mode", { "ready", "switching", "planning" }), function(value) state.mode = value end),
        Picker(state.role and (state.role == 32 and "Tank" or state.role == 16 and "Healer" or "Damage") or "Any role", roles,
            function(value) state.role = value or nil end),
        Picker(state.activity == "dungeon" and (state.dungeon and state.dungeon.name or "Choose dungeon") or state.zone or "Any zone", Destination(state),
            function(value)
                if state.activity == "dungeon" then state.dungeon, state.access = value, false if saved then SetIntent(state, saved) end
                else state.zone = value or nil end
            end),
        { label = ("±%d levels"):format(state.range), action = function()
            local choices = {}
            for _, range in ipairs({ 3, 6, 10, 20, 59 }) do
                choices[#choices + 1] = { label = range == 59 and "Any level" or ("±%d levels"):format(range), value = range }
            end
            ui.Picker("Level range", choices, function(value) state.range, state.anchor = value, {} end)
        end },
    }
    if state.activity == "leveling" then
        controls[#controls + 1] = Picker(state.size and ("Party of " .. state.size) or "Any 2–5", sizes, function(value) state.size = value or nil end)
    end
    controls[#controls + 1] = { label = "Clear filters", action = function()
        local dungeon, access, confirmed = state.dungeon, state.access, state.confirmed
        ui.Clear(state, { dungeon = dungeon, access = access, confirmed = confirmed })
    end }
    controls[3].filter, controls[3].selected = true, state.role
    if state.activity == "leveling" then
        controls[4].filter, controls[4].selected = true, state.zone
        controls[6].filter, controls[6].selected = true, state.size
    end
    controls[#controls].filter = true
    controls[#controls + 1] = { label = "My intentions", disabled = not saved, action = function() state.intents = true end }
    local rows, detail
    if state.intents and saved then
        return { title = "My intentions", rows = Options(state, saved),
            controls = { { label = "Back to groups", action = function() state.intents = nil end } },
            back = function() state.intents = nil end }
    end
    if state.activity == "dungeon" then rows, detail = Dungeon(state, own, saved, minimum, maximum)
    else rows, detail = Leveling(state, own, minimum, maximum) end
    if state.range < 59 then rows[#rows + 1] = present.Action("Widen level range", function() state.range = math.min(59, state.range + 3) end) end
    rows[#rows + 1] = present.Action("Coordinate current party", finder.StartParty, "Open QuestLoom’s party route after forming your group.")
    return { title = "Find Group", rows = rows, detail = detail, controls = controls, search = "Search character, class or zone" }
end

ui.Register("Find Group", FindGroup)
function View.Show() ui.Open("Find Group") end
function View.Refresh() if ui.Current() == "Find Group" then ui.Refresh() end end
