local _, addon = ...
local View = {}
addon.GuildQuestsView = View
local ui, present, coverage = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildQuestCoverage
local history, finder = addon.GuildQuestHistory, addon.GuildFinder
local EMPTY = {}
local modes = { "Shared", "Catch-up", "Recovery", "Pinned" }

local function Title(id, records)
    local localName = records and records[id] and records[id].title
    if ui.Plain(localName, "string") and localName ~= "" then return localName end
    return present.Quest(id)
end

function View.Evidence(id, row)
    local state = coverage.State(row.snapshot, id)
    if state == "Completed at scan" then return state end
    if state == "No completion recorded" then return "No completion recorded at scan" end
    if row.snapshot and row.snapshot.coverage then return "Outside shared coverage" end
    return "Completion history not shared"
end

-- Use the same account links as party planning. Never infer ownership from
-- a character name or expose an internal account key as a heading.
local function GroupMatches(matches)
    local groups, seen, other = {}, {}, { key = "other", title = "Other characters" }
    for _, match in ipairs(matches) do
        local row = match.row
        local key
        if not (row.ambiguous or row.ownerConflict) then
            if row.alt or row.partyAccount == "local" then key = "local"
            elseif row.partyAccount and not row.partyAccount:match("^character:") then key = row.partyAccount
            elseif row.ownerID then key = "linked:" .. row.ownerID
            elseif row.tag then key = "account:" .. row.tag:lower() end
        end
        local group = other
        if key then
            group = seen[key]
            if not group then
                group = { key = key, title = key == "local" and "My characters" or nil }
                groups[#groups+1], seen[key] = group, group
            end
            if key ~= "local" then group.title = row.tag or group.title or row.ownerAlias end
        end
        group[#group+1] = match
    end
    for _, group in ipairs(groups) do
        group.title = group.title or ("Linked characters · " .. group[1].row.name)
    end
    table.sort(groups, function(a, b)
        if a.key == "local" or b.key == "local" then return a.key == "local" and b.key ~= "local" end
        return a.title:lower() < b.title:lower()
    end)
    if #other > 0 then groups[#groups+1] = other end
    return groups
end

local function QuestDetail(id, entry, records, roster, saved, mode)
    local localQuest = records[id]
    local locations = addon.QuestieLocations
    local source = locations and locations.GuildQuestRequirements(id)
    local zone = entry and present.Zone(entry.map) or locations and locations.QuestReviewRegion(id)
    local rows = { { title = zone or "Zone unknown", meta = entry and ("Quest level " .. entry.level) or "Quest level unavailable" } }
    if source and source.giver then rows[#rows + 1] = { title = "Quest giver · " .. source.giver } end
    local offered = finder.ObservedQuestOffer(id)
    if offered then rows[#rows + 1] = { title = "Confirmed local offer", meta = offered } end
    if history.IsActive(id) then rows[#rows + 1] = { title = localQuest and localQuest.ready and "Ready to turn in" or "Active in your quest log" }
    elseif localQuest and localQuest.abandoned then rows[#rows + 1] = { title = "You previously abandoned this quest." }
    elseif localQuest and localQuest.completed then rows[#rows + 1] = { title = "Confirmed complete on this character" } end

    if source and source.parents and #source.parents > 0 then
        rows[#rows + 1] = { title = "Prerequisites", meta = "Earlier steps in this chain", wrap = true }
        for _, parent in ipairs(source.parents) do
            rows[#rows + 1] = present.Action(Title(parent, records), function() View.Show(parent) end,
                history.Completion(parent) == true and "Confirmed complete on this character" or "Completion needs checking")
        end
    elseif mode == "Catch-up" then
        rows[#rows + 1] = { title = "Prerequisite data is unavailable for this quest." }
    end

    local function Character(match)
        local row, goal = match.row, match.active
        local class, color = present.Class(row.classID)
        local text = goal and (goal.stage == "t" and "Active · ready to turn in" or "Active objectives") or View.Evidence(id, row)
        if goal and not row.live then text = text .. " at scan · " .. present.Age(row.snapshot.times.active) end
        for _,pin in ipairs(row.snapshot and row.snapshot.blocks and row.snapshot.blocks.F and row.snapshot.blocks.F.quests or EMPTY) do
            if pin==id then text = "Pinned interest · "..text break end
        end
        local comparable = row.snapshot and row.snapshot.coverage and row.snapshot.coverage.facts[id] ~= nil
        local available = comparable and not goal and coverage.Availability(id, row) or nil
        if available and not available:find("prerequisite %d") and text ~= "Completed at scan" then text = text .. " · " .. available
        elseif available and available:find("prerequisite %d") then text = text .. " · A prerequisite is missing" end
        rows[#rows + 1] = { key = row.key, title = row.name, meta = text, hint = class, color = color, indent = 24, wrap = true }
    end
    for _, group in ipairs(GroupMatches(coverage.Find(roster, id, false))) do
        rows[#rows+1] = { key = "owner:" .. group.key, title = group.title, right = tostring(#group),
            heading = true, compact = true, indent = 6 }
        for _, match in ipairs(group) do Character(match) end
    end
    if saved then
        local isPinned = saved.questPins and saved.questPins[id]
        rows[#rows + 1] = present.Action(isPinned and "Unpin quest" or "Pin quest", function()
            history.Pin(saved, id)
            ui.InvalidateEquipment()
        end, "Control recovery interests in Sharing > Character data.")
        if isPinned then
            rows[#rows + 1] = present.Action("Pin intent", function()
                ui.Picker("What would you like to do?", { { label = "Recover", value = 4 },
                    { label = "Finish", value = 2 }, { label = "Help", value = 1 } }, function(value)
                    history.Pin(saved, id, { flags = value })
                    ui.InvalidateEquipment()
                end)
            end)
        end
        if entry and entry.map then
            rows[#rows + 1] = present.Action(saved.destination == entry.map and "Clear quest destination" or "Pin this zone", function()
                if saved.destination == entry.map then saved.destination = nil else saved.destination = entry.map end
                ui.InvalidateEquipment()
            end)
        end
    end
    rows[#rows + 1] = present.Action("Preview on map", function()
        if history.IsActive(id) and QuestMapFrame_OpenToQuestDetails then
            ui.Suspend()
            QuestMapFrame_OpenToQuestDetails(id)
        elseif entry and _G.OpenWorldMap then
            ui.Suspend()
            _G.OpenWorldMap(entry.map)
        end
    end, nil, not ((history.IsActive(id) and QuestMapFrame_OpenToQuestDetails) or (entry and _G.OpenWorldMap)))
    return { title = Title(id, records), rows = rows }
end

local function Quests(state)
    local mode = state.mode or "Shared"
    local roster = finder.Profiles("")
    local saved, records, data = finder.GuildSettings(), history.Records(), addon.GuildManifest.latest
    local active, recorded, recent, interests = {}, {}, {}, {}
    for _, row in ipairs(roster) do
        if row.live then for _, goal in ipairs(row.displayGoals or EMPTY) do active[goal.id] = (active[goal.id] or 0) + 1 end end
        if row.snapshot then
            if not row.live then
                for _, goal in ipairs(row.snapshot.goals or EMPTY) do recent[goal.id] = true end
            end
            local pins = row.snapshot.blocks and row.snapshot.blocks.F
            for _, id in ipairs(pins and pins.quests or EMPTY) do interests[id] = true end
        end
        local facts = row.snapshot and row.snapshot.coverage and row.snapshot.coverage.facts
        for id, complete in pairs(facts or EMPTY) do
            if recorded[id] == nil then recorded[id] = 0 end
            if not complete then recorded[id] = recorded[id] + 1 end
        end
    end

    local queue, seen = {}, {}
    local level = UnitLevel and UnitLevel("player") or 1
    if not ui.Plain(level, "number") then level = 1 end
    local function Add(id)
        if seen[id] then return end
        seen[id] = true
        local entry = data.questByID[id]
        local localQuest = records[id]
        if id ~= state.selected then
            if state.zone and (not entry or entry.map ~= state.zone) then return end
            if state.recent and (not entry or math.abs(entry.level-level) > 3) then return end
            if state.dungeon and not (addon.QuestieLocations and addon.QuestieLocations.MatchesDungeon(state.dungeon,id)) then return end
        end
        local priority = active[id] and 5 or recent[id] and 4 or interests[id] and 3 or localQuest and localQuest.abandoned and 2 or 1
        local zone = entry and present.Zone(entry.map) or nil
        local grey = (entry and entry.level + 5 < level)
        if grey and not state.grey and mode ~= "Pinned" and not (localQuest and localQuest.abandoned) and id ~= state.selected then return end
        local name = Title(id, records)
        if not present.NameMatches(state.query, name .. " " .. (zone or "")) and id ~= state.selected then return end
        queue[#queue + 1] = { id = id, entry = entry, name = name, zone = zone, grey = grey, priority = priority }
    end
    local pins = saved and saved.questPins or EMPTY
    if mode == "Pinned" then
        for id in pairs(pins) do Add(id) end
        for id in pairs(interests) do Add(id) end
    elseif mode == "Shared" then
        for id in pairs(active) do Add(id) end
        if not state.activeOnly then
            for id in pairs(recent) do Add(id) end
            for id in pairs(interests) do Add(id) end
            for id in pairs(recorded) do Add(id) end
        end
        for id in pairs(records) do if history.IsActive(id) then Add(id) end end
    elseif mode == "Catch-up" then
        for id, count in pairs(recorded) do if count > 0 or history.Completion(id) ~= true then Add(id) end end
        for id in pairs(active) do
            local region = data.questByID[id]
            if region then for _, parent in ipairs(region.parents or EMPTY) do Add(parent) end end
            Add(id)
        end
    else
        for id, observation in pairs(records) do if observation.abandoned then Add(id) end end
        for _, quest in ipairs(data.questRows) do Add(quest.id) end
    end
    if type(state.selected) == "number" then Add(state.selected) end
    table.sort(queue, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)

    local rows, detail = {}, nil
    for _, quest in ipairs(queue) do
        local id, observed = quest.id, records[quest.id]
        local meta = history.IsActive(id) and "Active in your log"
            or observed and observed.abandoned and "Observed abandonment"
            or active[id] and (active[id] .. " active guild goals")
            or recent[id] and "Active at last scan"
            or interests[id] and "Guildmate pinned this quest"
            or recorded[id] and (recorded[id] > 0 and recorded[id] .. " without a recorded completion at scan" or "Completed at scan")
            or "Completion unknown"
        rows[#rows + 1] = present.Result(id, quest.name, (quest.zone and quest.zone .. " · " or "") .. meta,
            function() state.selected, state.detailAnchor = id, {} end, { selected = state.selected == id,
                right = quest.entry and ("Lv " .. quest.entry.level .. (quest.grey and " · Grey" or "")) or nil })
        if id == state.selected then detail = QuestDetail(id, quest.entry, records, roster, saved, mode) end
    end
    if #rows == 0 then
        rows[1] = { title = "No quests match this view.", meta = mode == "Pinned" and "Pin quests from Shared, Catch-up or Recovery."
            or "Check your filters or use Recovery to browse the supported quest catalog.", wrap = true }
    end
    if mode == "Recovery" then
        table.insert(rows, 1, { title = "Pre-install abandonment history is unavailable.", meta = "Missing completion data does not confirm an offer." })
    end
    local controls = {
        { label = mode, selected = true, action = function()
            local choices = {}
            for _, label in ipairs(modes) do choices[#choices + 1] = { label = label, value = label, checked = mode == label } end
            ui.Picker("Quest view", choices, function(value) state.mode, state.selected, state.anchor = value, nil, {} end)
        end },
        { label = "Include grey", filter = true, selected = state.grey, action = function() state.grey = not state.grey or nil end },
        { label = "Active goals", filter = true, selected = state.activeOnly, disabled = mode ~= "Shared",
            action = function() state.activeOnly = not state.activeOnly or nil end },
        { filter = true, selected = state.zone, label = state.zone and present.Zone(state.zone) or "All zones", action = function()
            local choices = { { label = "All zones", value = false } }
            for _, map in ipairs(data.zones) do choices[#choices+1] = { label = present.Zone(map) or "Zone unavailable", value = map } end
            ui.Picker("Zone", choices, function(value) state.zone, state.selected = value or nil, nil end)
        end },
        { filter = true, selected = state.dungeon, label = state.dungeon and addon.QuestieLocations.DungeonLabel(state.dungeon) or "Dungeon", action = function()
            local choices = { { label = "All quests", value = false } }
            for _, group in ipairs(addon.QuestieLocations and addon.QuestieLocations.DungeonGroups or EMPTY) do
                for _, instance in ipairs(group.entries) do choices[#choices+1] = { label = instance[1], value = instance.key } end
            end
            ui.Picker("Dungeon", choices, function(value) state.dungeon, state.selected = value or nil, nil end)
        end },
        { label = "Within 3 levels", filter = true, selected = state.recent, action = function()
            state.recent, state.selected = not state.recent or nil, nil
        end },
        { label = "Clear filters", filter = true, action = function() ui.Clear(state, { mode = mode, compare = state.compare, hideChart = state.hideChart }) end },
        { label = "Sharing", action = function() ui.Open("Sharing") end },
        { label = "Abandon advisor", action = function() ui.Suspend() addon.Tracker.ShowQuestReview() end },
    }
    return { title = "Quests", rows = rows, detail = detail, controls = controls, search = "Search quests or zones",
        alignment = addon.GuildAlignment.Model(state, roster, records) }
end

ui.Register("Quests", Quests)

function View.Show(id)
    ui.SyncContext()
    if type(id) == "number" then ui.State("Quests").selected = id end
    ui.Open("Quests")
end
