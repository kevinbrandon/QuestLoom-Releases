local _, addon = ...
local Jokes = {}
addon.PartyJokes = Jokes

-- Only characters with an unfinished quest and their own recording enter
-- the draw. The ticket exists before completion and survives log refreshes.
local group, rounds, nextUpdate, advertise
local DRAW, HEARTBEAT, EXPIRE = 2, 8, 24

local function Pack(roster)
    local voice = addon.QuestCompletionVoice
    if not roster or not voice or not voice.JokesEnabled() then return end
    local pack = addon.SocialReactions and addon.SocialReactions.VoicePack()
    if pack and type(pack.PartyJokesEnabled) == "function" and pack.PartyJokesEnabled()
        and type(pack.ChooseCompletionTake) == "function"
        and type(pack.HasCompletionJoke) == "function" and type(pack.PlayPartyCompletionJoke) == "function" then
        if roster ~= group then group, rounds, nextUpdate, advertise = roster, {}, 0, 0 end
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

function Jokes.Update(tracked)
    local roster, now = addon.PartyPlan.PairedRoster(), GetTime()
    if not roster or (not tracked and group == roster and now < nextUpdate) then return end
    local pack = Pack(roster)
    if not pack then return end
    nextUpdate = now + 1
    tracked = tracked or addon.QuestCompletionVoice.Tracked()
    for id, quest in pairs(tracked) do
        if quest.ready == false and not quest.announced then Enroll(pack, id, now) end
    end
    for id, round in pairs(rounds) do
        if not round.done then
            for member, ticket in pairs(round.tickets) do
                local gone
                if member == roster.player then
                    gone = not tracked[id] or round.finished
                else
                    gone = member.offline or now - ticket.at >= EXPIRE
                end
                if gone then
                    round.tickets[member] = nil
                    if round.winner == member then round.winner = nil end
                end
            end
            -- Replace only a departed or withdrawn speaker, never a slower one.
            if not round.winner then
                round.lockAt, round.confirmed = now + DRAW, nil
                for member, ticket in pairs(round.tickets) do Offer(id, member, ticket.value, false, ticket.at) end
                if not round.winner then rounds[id] = nil end
            elseif round.winner == roster.player and now >= round.lockAt and not round.confirmed then
                round.confirmed, advertise = true, 0
            end
        end
    end
    SendOffers(now)
end

function Jokes.Accept(id)
    local pack = Pack(addon.PartyPlan.PairedRoster())
    if not pack then return end
    if rounds[id] and rounds[id].done then rounds[id] = nil end
    Enroll(pack, id, GetTime())
    SendOffers(GetTime())
end

local function Play(pack, round, id, take, after)
    local winner = round.winner
    local guid = UnitGUID(winner.unit)
    if (issecretvalue and issecretvalue(guid)) or guid ~= winner.guid then return end
    round.done, round.tickets = true, nil
    local ok, queued, ownsCue = pcall(pack.PlayPartyCompletionJoke, id, winner.unit, take, after)
    return ok and queued and ownsCue
end

-- Handling the party draw suppresses a solo joke for every participant.
-- Only the local speaker can defer their own quest completion sound.
function Jokes.Complete(id, after)
    local roster = addon.PartyPlan.PairedRoster()
    local pack = Pack(roster)
    if not pack then return false end
    local round = rounds[id]
    -- Never invent a speaker at completion, even if sharing was just enabled.
    if not round or round.done or round.finished then return true end
    round.finished = true
    if round.winner ~= roster.player then return true end
    local take = pack.ChooseCompletionTake(id)
    if not take then return true end
    local message = ("D%x,%x,%d,%d"):format(id, round.tickets[roster.player].value, take, GetServerTime())
    if not addon.PartyPlan.SendJoke(roster, message) then
        C_Timer.After(.5, function()
            if roster == addon.PartyPlan.PairedRoster() and Pack(roster) and rounds[id] == round then
                addon.PartyPlan.SendJoke(roster, message)
            end
        end)
    end
    return true, Play(pack, round, id, take, after)
end

function Jokes.Receive(roster, author, body)
    local pack = Pack(roster)
    if not pack or #body > 240 then return end
    local key, value, take, stamp = body:match("^D(%x+),(%x+),([12]),(%d+)$")
    if key then
        local id = tonumber(key, 16)
        local round = rounds[id]
        if round and not round.done and author == round.winner and math.abs(GetServerTime() - tonumber(stamp)) <= 8
            and round.tickets[author].value == tonumber(value, 16) then
            Play(pack, round, id, tonumber(take))
        end
        return
    end
    local pos, now = 1, GetTime()
    while pos <= #body do
        local kind, raw, roll, after = body:match("^([AW])(%x+),(%x+);()", pos)
        if not kind or #raw > 8 or #roll > 4 then return end
        local id, ticket = tonumber(raw, 16), tonumber(roll, 16)
        -- Even clients missing a teammate's clip must honor that player's
        -- ticket for a shared quest. Only the speaker needs it to enter.
        if id > 0 and ticket > 0 and (rounds[id] or pack.HasCompletionJoke(id, author.unit)
            or pack.HasCompletionJoke(id, "player")) then
            Offer(id, author, ticket, kind == "W", now)
        end
        pos = after
    end
end
