local _, addon = ...
local Jokes = {}
addon.PartyJokes = Jokes

-- Only characters with an unfinished quest and their own recording enter
-- the draw. The ticket exists before completion and survives log refreshes.
local group, rounds, retired, nextUpdate, advertise, watchedPack
local DRAW, HEARTBEAT, EXPIRE = 2, 8, 24

local function Pack(roster)
    local voice = addon.QuestCompletionVoice
    if not roster or not voice or not voice.JokesEnabled() then return end
    local pack = addon.SocialReactions and addon.SocialReactions.VoicePack()
    if pack and pack ~= watchedPack and type(pack.SetPartyJokesChanged) == "function" then
        watchedPack = pack
        pack.SetPartyJokesChanged(Jokes.SettingsChanged)
    end
    if pack and type(pack.PartyJokesEnabled) == "function" and pack.PartyJokesEnabled() == true
        and type(pack.ChooseCompletionTake) == "function"
        and type(pack.HasCompletionJoke) == "function" and type(pack.PlayPartyCompletionJoke) == "function" then
        if roster ~= group then group, rounds, retired, nextUpdate, advertise = roster, {}, {}, 0, 0 end
        return pack
    end
end

local function Offer(id, member, ticket, chosen, now)
    local round = rounds[id]
    if not round then
        round = { tickets = {}, lockAt = now + DRAW }
        rounds[id] = round
    end
    if round.done then return end
    local previous = round.tickets[member]
    if previous and previous.value ~= ticket then return end
    if not previous then
        round.tickets[member] = {value = ticket, at = now}
        if round.winner == group.player and now >= round.lockAt then advertise = 0 end
    else
        previous.at = now
    end
    -- A settled speaker advertises the assignment to late joiners.
    local winner = round.winner
    if winner and now >= round.lockAt then return end
    if chosen then round.lockAt = now end
    if not winner or chosen or ticket > round.tickets[winner].value
        or (ticket == round.tickets[winner].value and member.slot < winner.slot) then
        round.winner = member
    end
end

local function Enroll(pack, id, now)
    local round, me = rounds[id], group.player
    if round and (round.done or round.finished or round.tickets[me]) then return end
    if not pack.HasCompletionJoke(id, "player") then return end
    Offer(id, me, math.random(1, 65535), false, now)
    advertise = 0
end

local function SendOffers(now)
    if now < advertise then return end
    advertise = now + HEARTBEAT
    local body = ""
    for id, round in pairs(rounds) do
        local ticket = not round.done and round.tickets[group.player]
        if ticket and not round.finished then
            local chosen = round.winner == group.player and now >= round.lockAt
            local entry = ("%s%x,%x;"):format(chosen and "W" or "A", id, ticket.value)
            if #body + #entry > 240 then
                if not addon.PartyPlan.SendJoke(group, body) then advertise = now + 2 return end
                body = ""
            end
            body = body .. entry
        end
    end
    if body ~= "" and not addon.PartyPlan.SendJoke(group, body) then advertise = now + 2 end
end

-- A ticket is the speaker's own opt-in for this quest. A listener's
-- local recording for a party unit never makes that unit a candidate.
local function Prune(id, round, now, remove)
    for member, ticket in pairs(round.tickets) do
        if member == remove or member.offline or (member ~= group.player and now - ticket.at >= EXPIRE) then
            if member == remove and member ~= group.player then
                -- An in-flight heartbeat must not undo an explicit withdrawal.
                retired[member] = retired[member] or {}
                retired[member][id] = ticket
                ticket.at = now
            end
            round.tickets[member] = nil
            if round.winner == member then round.winner = nil end
        end
    end
    if round.winner then return end
    -- Replace a departed speaker using only remaining, unexpired offers.
    -- Preserve their original timestamps so a redraw cannot extend consent.
    round.lockAt, round.confirmed = now + DRAW, nil
    for member, ticket in pairs(round.tickets) do Offer(id, member, ticket.value, false, ticket.at) end
    if not round.winner then rounds[id] = nil end
end

function Jokes.ForgetPeer(roster, member)
    if group ~= roster then return end
    local now = GetTime()
    for id, round in pairs(rounds) do
        if not round.done and round.tickets[member] then Prune(id, round, now, member) end
    end
end

local function Withdraw(roster, body)
    if addon.PartyPlan.SendJoke(roster, body) then return end
    C_Timer.After(.5, function()
        if roster == addon.PartyPlan.PairedRoster() then addon.PartyPlan.SendJoke(roster, body) end
    end)
end

function Jokes.Update(tracked)
    local roster, now = addon.PartyPlan.PairedRoster(), GetTime()
    if not roster or (not tracked and group == roster and now < nextUpdate) then return end
    local pack = Pack(roster)
    if group ~= roster then return end
    nextUpdate = now + 1
    tracked = tracked or addon.QuestCompletionVoice.Tracked()
    if pack then
        for id, quest in pairs(tracked) do
            if quest.ready == false and not quest.announced then Enroll(pack, id, now) end
        end
    end
    for _, tickets in pairs(retired) do
        for id, ticket in pairs(tickets) do
            if now - ticket.at >= EXPIRE then tickets[id] = nil end
        end
    end
    local withdrawals = ""
    for id, round in pairs(rounds) do
        if not round.done then
            local ticket, quest = round.tickets[roster.player], tracked[id]
            local remove
            if ticket and (not pack or not quest or quest.ready ~= false or quest.announced
                or round.finished or not pack.HasCompletionJoke(id, "player")) then
                remove = roster.player
                local entry = ("R%x,%x;"):format(id, ticket.value)
                if #withdrawals + #entry > 240 then
                    Withdraw(roster, withdrawals)
                    withdrawals = ""
                end
                withdrawals = withdrawals .. entry
            end
            Prune(id, round, now, remove)
            if round.winner == roster.player and now >= round.lockAt and not round.confirmed then
                round.confirmed, advertise = true, 0
            end
        end
    end
    if withdrawals ~= "" then Withdraw(roster, withdrawals) end
    if not pack then
        group, rounds, retired = nil, nil, nil
        return
    end
    SendOffers(now)
end

function Jokes.SettingsChanged()
    Jokes.Update(addon.QuestCompletionVoice.Tracked())
end

function Jokes.Accept(id)
    local pack = Pack(addon.PartyPlan.PairedRoster())
    if not pack then return end
    if rounds[id] and rounds[id].done then rounds[id] = nil end
    Enroll(pack, id, GetTime())
    SendOffers(GetTime())
end

local function Played(round, id, key)
    local quest = addon.QuestCompletionVoice.Tracked()[id]
    return (round.played and round.played[key]) or (quest and quest.played and quest.played[key])
end

local function Play(pack, round, id, take, after, objective, key)
    local winner = round.winner
    local guid = UnitGUID(winner.unit)
    if (issecretvalue and issecretvalue(guid)) or guid ~= winner.guid then return end
    if not objective then
        round.done, round.tickets = true, nil
    end
    if Played(round, id, key) then return end
    -- Retain the draw for other scripts, even if several objectives share this one.
    round.played = round.played or {}
    round.played[key] = true
    local ok, queued, ownsCue = pcall(pack.PlayPartyCompletionJoke, key, winner.unit, take, after)
    local quest = addon.QuestCompletionVoice.Tracked()[id]
    if ok and queued and quest then
        quest.played = quest.played or {}
        quest.played[key] = true
    end
    return ok and queued and ownsCue
end

-- Handling the party draw suppresses a solo joke for every participant.
-- Only the local speaker can defer their own quest completion sound.
function Jokes.Complete(id, after, objective, variant)
    local roster = addon.PartyPlan.PairedRoster()
    local pack = Pack(roster)
    if not pack then return false end
    local round = rounds[id]
    -- Never invent a speaker at completion, even if sharing was just enabled.
    if not round or round.done or round.finished then return true end
    Prune(id, round, GetTime())
    if not objective then round.finished = true end
    if round.winner ~= roster.player then return true end
    local key = variant and (id .. "_o" .. variant) or id
    if Played(round, id, key) then
        if not objective then round.done, round.tickets = true, nil end
        return true
    end
    local take = pack.HasCompletionJoke(key, "player") and pack.ChooseCompletionTake(key)
    if not take then
        Jokes.SettingsChanged()
        return true
    end
    local message = ("D%x,%x,%d,%d"):format(id, round.tickets[roster.player].value, take, GetServerTime())
    -- An objective prefix keeps older clients from closing their quest draw.
    if objective then message = ("O%x,"):format(objective) .. message end
    -- Older listeners must skip a distinct script instead of playing the quest default.
    if variant then message = ("V%x,"):format(variant) .. message end
    if not addon.PartyPlan.SendJoke(roster, message) then
        C_Timer.After(.5, function()
            if roster == addon.PartyPlan.PairedRoster() and Pack(roster) and rounds[id] == round then
                addon.PartyPlan.SendJoke(roster, message)
            end
        end)
    end
    return true, Play(pack, round, id, take, after, objective, key)
end

function Jokes.Receive(roster, author, body)
    local pack = Pack(roster)
    if not pack or #body > 240 then return end
    local variant, payload = body:match("^V(%x%x?),([OD].+)$")
    if variant then
        variant = tonumber(variant, 16)
        if variant < 1 or variant > 16 then return end
        body = payload
    end
    local objective, completion = body:match("^O(%x%x?),(D.+)$")
    if objective then
        objective = tonumber(objective, 16)
        if objective < 1 or objective > 16 then return end
        body = completion
    end
    local key, value, take, stamp = body:match("^D(%x+),(%x+),([12]),(%d+)$")
    if key then
        local id = tonumber(key, 16)
        local round = rounds[id]
        if round and not round.done then Prune(id, round, GetTime()) end
        if round and not round.done and author == round.winner and math.abs(GetServerTime() - tonumber(stamp)) <= 8
            and round.tickets[author].value == tonumber(value, 16) then
            local script = variant and (id .. "_o" .. variant) or id
            Play(pack, round, id, tonumber(take), nil, objective, script)
        end
        return
    end
    local pos, now = 1, GetTime()
    while pos <= #body do
        local kind, raw, roll, after = body:match("^([AWR])(%x+),(%x+);()", pos)
        if not kind or #raw > 8 or #roll > 4 then return end
        local id, ticket = tonumber(raw, 16), tonumber(roll, 16)
        local round = rounds[id]
        if kind == "R" then
            -- Withdraw only the author's matching offer, never another
            -- member's ticket or a new roll after re-enabling Voices.
            local prior = round and not round.done and round.tickets[author]
            if prior and prior.value == ticket then Prune(id, round, now, author) end
        elseif id > 0 and ticket > 0 and (round or pack.HasCompletionJoke(id, author.unit)
            or pack.HasCompletionJoke(id, "player")) then
            local revoked = retired[author] and retired[author][id]
            if not revoked or revoked.value ~= ticket then Offer(id, author, ticket, kind == "W", now) end
        end
        pos = after
    end
end
