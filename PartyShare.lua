local _, addon = ...
local Share = {}
addon.PartyShare = Share

-- Queued shares use the native detail window. A waypoint click shares one quest directly.
local pending, presented, batch, hooked = {}, nil, false, false
local options, filters, recentAccepts = {}, {}, {}
-- A zone or dungeon batch temporarily takes precedence over the saved-filter queue.
local scopedQueue
local paired, polls, approved, received, nextPoll, sequence = nil, {}, {}, {}, 0, 0
local invited = {}

function addon.OpenQuestActions(id)
    if InCombatLockdown() then return false end
    if InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then return false end
    local frame = _G.QuestLogPopupDetailFrame
    if not frame or not frame.ShowQuest then return false end
    if frame:IsShown() and frame.questID == id then return true end
    local ok = pcall(frame.ShowQuest, frame, id)
    return ok and frame:IsShown() and frame.questID == id
end

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function IsID(value)
    return Readable(value) and type(value) == "number" and value > 0 and value % 1 == 0
end

local function InParty()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return not IsInRaid(LE_PARTY_CATEGORY_INSTANCE)
    end
    return IsInGroup() and not IsInRaid()
end

local function CanShare(id)
    if not IsID(id) or not C_QuestLog.IsPushableQuest then return false end
    local ok, value = pcall(C_QuestLog.IsPushableQuest, id)
    return ok and Readable(value) and value == true
end

-- A region is a localized zone's stable UI map ID. A dungeon uses the tracker's catalog key.
local function ValidFilter(key)
    return IsID(key) or (Readable(key) and addon.QuestieLocations.DungeonLabel(key) ~= nil)
end

function Share.Init(savedOptions)
    options = savedOptions
    filters = {}
    if type(options.partyShareFilters) == "table" then
        for key, selected in pairs(options.partyShareFilters) do
            if selected == true and ValidFilter(key) then filters[key] = true end
        end
        -- Older saves used an empty set for the default. Only explicit All quests opts out.
        if not next(filters) and options.partyShareFilters.all == true then filters.all = true end
    elseif ValidFilter(options.partyShareFilter) then
        filters[options.partyShareFilter] = true
    end
    options.partyShareFilters, options.partyShareFilter = filters, nil
end

function Share.FilterSelected(key)
    if key == "currentRegion" then return next(filters) == nil end
    if key == nil then return filters.all == true end
    return filters[key] == true
end

local function CurrentRegion()
    if C_Map and C_Map.GetBestMapForUnit then
        return addon.QuestieLocations.RegionMap(C_Map.GetBestMapForUnit("player"))
    end
end

local function RegionLabel(key)
    local _, name = addon.QuestieLocations.RegionMap(key)
    return name or ("Region " .. key)
end

function Share.FilterLabel()
    local key = next(filters)
    if key == nil then return "Current region" end
    if filters.all then return "All quests" end
    if next(filters, key) then
        local count = 0
        for _ in pairs(filters) do count = count + 1 end
        return count .. " selected"
    end
    if IsID(key) then return RegionLabel(key) end
    return addon.QuestieLocations.DungeonLabel(key)
end

local function QuestHeader(id, header)
    if header then return header end
    if C_QuestLog.GetHeaderIndexForQuest then
        local index = C_QuestLog.GetHeaderIndexForQuest(id)
        local info = IsID(index) and C_QuestLog.GetInfo(index)
        if Readable(info) and info and Readable(info.title) then return info.title end
    end
end

local function Matches(id, header, queue)
    if queue and queue.dungeon then
        return addon.QuestieLocations.MatchesDungeon(queue.dungeon, id, QuestHeader(id, header))
    end
    if queue and queue.region then return addon.QuestieLocations.QuestRegionMap(id, QuestHeader(id, header)) == queue.region end
    if filters.all then return true end
    header = QuestHeader(id, header)
    local locations = addon.QuestieLocations
    if not next(filters) then
        local current = CurrentRegion()
        return current ~= nil and locations.QuestRegionMap(id, header) == current
    end
    local region
    for key in pairs(filters) do
        if IsID(key) then
            if region == nil then region = locations.QuestRegionMap(id, header) or false end
            if region == key then return true end
        elseif locations.MatchesDungeon(key, id, header) then
            return true
        end
    end
    return false
end

local function Enqueue(id, header, missing, queue)
    queue = queue or pending
    if not CanShare(id) or not Matches(id, header, queue) or not missing(id) then return false end
    for _, quest in ipairs(queue) do if quest.id == id then return false end end
    queue[#queue + 1] = { id = id, header = header }
    return true
end

local function RemoveFrom(queue, id)
    for index, quest in ipairs(queue) do
        if quest.id == id then table.remove(queue, index) return end
    end
end

local function Remove(id)
    RemoveFrom(pending, id)
    if scopedQueue then
        RemoveFrom(scopedQueue, id)
        if #scopedQueue == 0 then scopedQueue, batch = nil, false end
    end
end

function Share.Clear()
    scopedQueue = nil
    pending, presented, batch, recentAccepts = {}, nil, false, {}
end

local function RefilterQueue()
    local previous, shown, wasBatch = pending, presented, batch
    local wasScoped = scopedQueue ~= nil
    scopedQueue = nil
    pending, presented = {}, nil -- Invalidate any scheduled advancement for the previous batch.
    for _, quest in ipairs(previous) do
        if Matches(quest.id, quest.header) then
            pending[#pending + 1] = quest
            if not wasScoped and quest.id == shown then presented = shown end
        end
    end
    batch = not wasScoped and wasBatch and #pending > 0
    local frame = _G.QuestLogPopupDetailFrame
    if shown and not presented and frame and frame.questID == shown and not InCombatLockdown() then frame:Hide() end
end

function Share.ToggleFilter(key)
    if key == nil or key == "currentRegion" then
        if Share.FilterSelected(key) then return end
        filters = key == nil and { all = true } or {}
        options.partyShareFilters = filters
    elseif ValidFilter(key) then
        filters.all = nil
        filters[key] = not filters[key] or nil
    else
        return
    end
    recentAccepts = {}
    RefilterQueue()
end

function Share.Count()
    return #(scopedQueue or pending)
end

local function ActiveQuests()
    local inventory = addon.QuestItems
    local active = inventory and inventory.GetActiveQuests and inventory.GetActiveQuests()
    if not active or not next(active) then return addon.PartyProgress.ActiveQuests() end
    local quests = {}
    for id, quest in pairs(active) do
        quests[#quests + 1] = { id = id, logIndex = quest.index, header = quest.header, title = quest.title }
    end
    return quests
end

function Share.Regions()
    local locations, regions, seen = addon.QuestieLocations, {}, {}
    local function Add(mapID, name)
        if mapID and not seen[mapID] then
            seen[mapID] = true
            regions[#regions + 1] = { id = mapID, name = name }
        end
    end
    Add(CurrentRegion())
    for key in pairs(filters) do
        if IsID(key) then Add(key, RegionLabel(key)) end
    end
    for _, quest in ipairs(ActiveQuests()) do
        if CanShare(quest.id) then Add(locations.QuestRegionMap(quest.id, QuestHeader(quest.id, quest.header))) end
    end
    table.sort(regions, function(a, b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    return regions
end

function Share.OtherDungeons()
    local locations, entries = addon.QuestieLocations, {}
    local current = locations.CurrentDungeon()
    for key in pairs(filters) do
        if type(key) == "string" and key:match("^instance:") then entries[#entries + 1] = key end
    end
    if current and current:match("^instance:") and not filters[current] then entries[#entries + 1] = current end
    table.sort(entries)
    return entries
end

function Share.OnEvent(event, id, autoQueue)
    if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" then
        if IsID(id) then approved[id] = nil end
        if paired then nextPoll = math.min(nextPoll, GetTime() + 2) end
    end
    if event == "QUEST_ACCEPTED" and autoQueue and IsID(id) and InParty() then
        if not Enqueue(id, nil, addon.PartyProgress.MissingQuestCheck()) and not filters.all then
            -- The log header or map can arrive in the first update after acceptance.
            recentAccepts[id] = true
        end
    elseif event == "QUEST_LOG_UPDATE" and next(recentAccepts) then
        if autoQueue and InParty() then
            local missing = addon.PartyProgress.MissingQuestCheck()
            for _, quest in ipairs(ActiveQuests()) do
                if recentAccepts[quest.id] then Enqueue(quest.id, quest.header, missing) end
            end
        end
        recentAccepts = {}
    elseif event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
        if IsID(id) then
            recentAccepts[id] = nil
            Remove(id)
            if id == presented then presented = nil end
        end
    elseif (event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD")
        and ((scopedQueue and scopedQueue.region and CurrentRegion() ~= scopedQueue.region) or (not scopedQueue and not next(filters) and #pending > 0)) then
        RefilterQueue()
    elseif event == "GROUP_ROSTER_UPDATE" and not InParty() then
        Share.Clear()
    end
end

local function OrderedQuests()
    local ordered = ActiveQuests()
    table.sort(ordered, function(a, b)
        local first, second = a.logIndex or math.huge, b.logIndex or math.huge
        if first ~= second then return first < second end
        return a.id < b.id
    end)
    return ordered
end

local function QuestTitle(id)
    local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    if Readable(title) and type(title) == "string" and title ~= "" then return title end
    return "Quest " .. id
end

-- Show every matching log entry, including completed and non-shareable quests.
function Share.DungeonQuests(key)
    local quests, scope = {}, { dungeon = key }
    if not addon.QuestieLocations.DungeonLabel(key) then return quests, false end
    local canOffer = false
    for _, quest in ipairs(OrderedQuests()) do
        if Matches(quest.id, quest.header, scope) then
            quests[#quests + 1] = { id = quest.id, title = quest.title or QuestTitle(quest.id) }
            canOffer = canOffer or CanShare(quest.id)
        end
    end
    return quests, canOffer and InParty()
end

local function QueueActive(queue)
    if not InParty() then
        print("QuestLoom: Join a party to queue quests to share.")
        return 0
    end
    local count = 0
    local missing = addon.PartyProgress.MissingQuestCheck()
    for _, quest in ipairs(OrderedQuests()) do
        if Enqueue(quest.id, quest.header, missing, queue) then count = count + 1 end
    end
    return count
end

function Share.QueueActive()
    return QueueActive(pending)
end

local function ObserveShares()
    if hooked or not hooksecurefunc or not _G.QuestLogPushQuest then return end
    hooked = true
    hooksecurefunc("QuestLogPushQuest", function(index)
        if not presented then return end
        local info = IsID(index) and C_QuestLog.GetInfo(index)
        local id = info and info.questID or C_QuestLog.GetSelectedQuest()
        if not IsID(id) or id ~= presented then return end
        Remove(id)
        presented = nil
        local queue = scopedQueue or pending
        if batch and #queue > 0 then
            C_Timer.After(0, function()
                if batch and queue == (scopedQueue or pending) and not presented then Share.OpenNext() end
            end)
        else
            batch = false
        end
    end)
end

local function Present(id, remaining)
    presented = id
    ObserveShares()
    local title = QuestTitle(id)
    if addon.OpenQuestActions(id) then
        local suffix = remaining and (" (" .. remaining .. " remaining)") or ""
        print("QuestLoom: Click Share for " .. title .. suffix .. ".")
    else
        print("QuestLoom: Select " .. title .. " in the quest log and use Share.")
    end
    return id
end

function Share.CanOpenSingle(id)
    if not InParty() then return false, "Join a party to share quests." end
    if InCombatLockdown() then return false, "Shift-click the quest again after combat." end
    if not CanShare(id) then return false, "This quest can't be shared." end
    if C_QuestLog.IsOnQuest then
        local active = C_QuestLog.IsOnQuest(id)
        if not Readable(active) or not active then return false, "Quest unavailable in your log." end
    end
    return true
end

local function Redraw()
    if addon.Tracker and addon.Tracker.ShareChanged then addon.Tracker.ShareChanged() end
end

-- Ask about pushable waypoints already in our route proposal. Each response is a bit per
-- requested ID, scoped to the requesting roster slot and poll number.
function Share.Tick(group, now, candidates)
    if paired ~= group then
        paired, polls, approved, received, nextPoll = group, {}, {}, {}, 0
        Redraw()
    end
    if not candidates or now < nextPoll then return end
    nextPoll, polls, invited = now + 15, {}, {}
    local changed
    for id, peers in pairs(approved) do
        for guid, expires in pairs(peers) do
            if expires <= now then peers[guid], changed = nil, true end
        end
        if not next(peers) then approved[id] = nil end
    end
    if changed then Redraw() end
    local ids, seen = {}, {}
    for _, stop in ipairs(candidates) do
        local id = stop.questID
        if stop.kind ~= "pickup" and not seen[id] and CanShare(id) then
            ids[#ids + 1], seen[id] = id, true
        end
    end
    for i = 1, #ids, 20 do
        sequence = (sequence + 1) % 65536
        local token = ("%d%04x"):format(group.player.slot, sequence)
        local batchIDs = {unpack(ids, i, math.min(i + 19, #ids))}
        polls[token] = batchIDs
        addon.PartyPlan.SendShareCheck(group, "V", token .. ":" .. table.concat(batchIDs, ","))
    end
end

function Share.Receive(group, author, kind, body)
    local token, data = body:match("^([1-5]%x%x%x%x):([%d,]+)$")
    if not token then return end
    local now = GetTime()
    if kind == "V" then
        if tonumber(token:sub(1, 1)) ~= author.slot or data:find(",,", 1, true)
            or data:sub(1, 1) == "," or data:sub(-1) == "," then return end
        local rate = received[author.guid]
        if not rate or now - rate.start >= 2 then
            rate = {start=now, count=0}
            received[author.guid] = rate
        end
        if rate.count >= 2 or rate[token] then return end
        rate.count, rate[token] = rate.count + 1, true
        local flags = {}
        for value in data:gmatch("%d+") do
            local id = tonumber(value)
            if #flags >= 20 or not IsID(id) or id > 0x7fffffff then return end
            local ok, eligible = pcall(addon.QuestieLocations.CanAcceptShare, id)
            flags[#flags + 1] = ok and eligible == true and "1" or "0"
        end
        addon.PartyPlan.SendShareCheck(group, "W", token .. ":" .. table.concat(flags))
        return
    end
    local ids = polls[token]
    if group ~= paired or not ids or data:find("[^01]") or #data ~= #ids or ids[author.guid] then return end
    ids[author.guid] = true
    local changed
    for index, id in ipairs(ids) do
        local eligible = not invited[id] and data:sub(index,index) == "1"
        local peers = approved[id] or {}
        if eligible ~= (peers[author.guid] ~= nil) then changed = true end
        peers[author.guid] = eligible and now + 25 or nil
        approved[id] = next(peers) and peers or nil
    end
    if changed then Redraw() end
end

function Share.ForgetPeer(guid)
    for _, ids in pairs(polls) do ids[guid] = true end
    for _, peers in pairs(approved) do peers[guid] = nil end
    received[guid] = nil
    Redraw()
end

function Share.CanShareWaypoint(id)
    local peers = approved[id]
    if not peers or not paired or paired ~= addon.PartyPlan.PairedRoster() or not Share.CanOpenSingle(id) then return false end
    for _, member in ipairs(paired.members) do
        local expires = peers[member.guid]
        local guid = expires and UnitGUID(member.unit)
        if expires and expires > GetTime() and not member.offline and Readable(guid) and guid == member.guid then
            local check = C_QuestLog.IsUnitOnQuest
            if not check then return true end
            local ok, active = pcall(check, member.unit, id)
            if ok and Readable(active) and not active then return true end
        end
    end
    return false
end

-- Only called directly by the waypoint's hardware click. Verify both the
-- log index and selected ID for clients with different native signatures.
function Share.SendWaypoint(id)
    if not Share.CanShareWaypoint(id) then Redraw() return end
    local log = C_QuestLog
    local index = log.GetLogIndexForQuestID and log.GetLogIndexForQuestID(id)
    local info = IsID(index) and log.GetInfo and log.GetInfo(index)
    if not (_G.QuestLogPushQuest and info and Readable(info.questID) and info.questID == id
        and log.SetSelectedQuest and log.GetSelectedQuest) then return Share.OpenSingle(id) end
    local previous = log.GetSelectedQuest()
    local sent, result
    local selected = pcall(log.SetSelectedQuest, id) and log.GetSelectedQuest()
    if Readable(selected) and selected == id then
        batch, presented = false, nil
        sent, result = pcall(_G.QuestLogPushQuest, index)
    end
    if IsID(previous) and previous ~= id then pcall(log.SetSelectedQuest, previous) end
    if not sent or result == false then return Share.OpenSingle(id) end
    Remove(id)
    approved[id] = nil
    -- A slower reply to the same poll cannot re-enable this invitation.
    invited[id] = true
    Redraw()
    return id
end

function Share.OpenSingle(id)
    local allowed, reason = Share.CanOpenSingle(id)
    if not allowed then print("QuestLoom: " .. reason); return end
    -- A specific request bypasses queue filters and pauses any automatic advancement.
    batch = false
    return Present(id)
end

function Share.OpenNext()
    if not InParty() then Share.Clear(); print("QuestLoom: Join a party to share quests."); return end
    if InCombatLockdown() then print("QuestLoom: Resume sharing after combat with /ql share."); return end
    local queue = scopedQueue or pending
    if queue.region and CurrentRegion() ~= queue.region then RefilterQueue() return end
    local missing = addon.PartyProgress.MissingQuestCheck()
    while queue[1] do
        local quest = queue[1]
        if CanShare(quest.id) and Matches(quest.id, quest.header, queue) and missing(quest.id) then break end
        table.remove(queue, 1)
    end
    if not queue[1] then
        presented, batch, scopedQueue = nil, false, nil
        local scope = queue.dungeon and (" for " .. addon.QuestieLocations.DungeonLabel(queue.dungeon))
            or queue.region and (" in " .. RegionLabel(queue.region)) or filters.all and "" or " matching the share filter"
        print("QuestLoom: No queued quest" .. scope .. " is confirmed missing for an online party member.")
        return
    end
    return Present(queue[1].id, #queue)
end

function Share.StartAll()
    if not InParty() then Share.Clear(); print("QuestLoom: Join a party to share quests."); return end
    scopedQueue = nil
    Share.QueueActive()
    batch = true
    return Share.OpenNext()
end

local function StartScoped(queue, label)
    if QueueActive(queue) == 0 then
        print("QuestLoom · No shareable quests in " .. label .. " are missing for an online party member.")
        return
    end
    scopedQueue, batch = queue, true
    return Share.OpenNext()
end

function Share.StartDungeon(key)
    local label = addon.QuestieLocations.DungeonLabel(key)
    if not label then return end
    if not InParty() then print("QuestLoom · Join a party to share dungeon quests.") return end
    if InCombatLockdown() then print("QuestLoom · Share dungeon quests after combat.") return end
    return StartScoped({ dungeon = key }, label)
end

function Share.StartZone()
    if not InParty() then Share.Clear() return end
    if InCombatLockdown() then print("QuestLoom · Share zone quests after combat.") return end
    local region = CurrentRegion()
    if not region then print("QuestLoom · Current zone unavailable.") return end
    return StartScoped({ region = region }, RegionLabel(region))
end
