local addon, character, options = {}, {}, {}
assert(loadfile("SocialReactions.lua"))("QuestLoom", addon)
local reactions = addon.SocialReactions
local now, busy, taxi, flying, vehicle, boat, wrongFloor = 0
local played, manual, epoch = {}, {}, 1700000000
local pack = {
    HasNarration = function(id) return id == 855 or id == 7 end,
    ToggleNarration = function(id) manual[#manual+1] = id return true end,
    PlayNarration = function(id)
        if busy then return end
        played[#played+1] = id
        return true
    end,
}
_G.GetTime = function() return now end
_G.GetServerTime = function() return epoch + now end
_G.UnitOnTaxi = function() return taxi end
_G.UnitInVehicle = function() return vehicle end
_G.IsFlying = function() return flying end
addon.Transit = {OnTransport=function() return boat end}
addon.MinimapOverlay = {DifferentFloors=function() return wrongFloor end}
reactions.VoicePack = function() return pack end
reactions.Init(options, character)
local player = {worldX=0, worldY=0, continentID=1}
local stop = {worldX=0, worldY=0, continentID=1, questIDs={12,855}}
local function distance(p, s)
    if p.continentID == s.continentID then return (p.worldX-s.worldX)^2+(p.worldY-s.worldY)^2 end
end
local function check(x, count, proximity)
    player.worldX, now = x, now + 1
    local distances = {[stop]=distance(player,stop)}
    for _, id in ipairs(stop.questIDs) do distances[id] = distances[stop] end
    reactions.CheckNarration(player, {stop}, distances, distance, proximity)
    assert(#played == count, "Unexpected narration count at " .. x .. " yards on tick " .. now)
end
check(30, 0)
options.autoNarrateQuests = true
assert(reactions.NarrationRange() == 100)
options.narrationYards = 50
check(51, 0)
taxi = true
check(49, 0)
taxi, flying = false, true
check(48, 0)
flying, vehicle = false, true
check(47, 0)
vehicle, boat = false, true
check(46, 0)
boat, wrongFloor = false, true
check(45, 0)
wrongFloor, busy = false, true
check(44, 0)
busy = false
assert(reactions.ToggleNarration(855) and not character.narratedWaypoints[855])
check(50, 1)
assert(played[1] == 855)
local deadline = epoch + now + 3600
assert(character.narratedWaypoints[855].nextAt == deadline)
check(600, 1)
check(50, 1)
assert(reactions.ToggleNarration(855) and reactions.ToggleNarration(855))
assert(#manual == 3 and character.narratedWaypoints[855].nextAt == deadline)
check(601, 1)
epoch, now = deadline-3, 0 -- The session clock restarts on reload.
reactions.Init(options, character)
check(50, 1)
check(600, 1)
check(50, 2) -- Exactly an hour, after leaving the waypoint.
stop.questIDs = {7}
check(30, 3)
assert(played[3] == 7)
stop.questIDs = {855}
now = now + 3600
check(599.99, 3)
check(30, 3)
check(600, 3)
stop.partyMembers = "Someone else"
check(49, 3, {[855]=0})
stop.partyMembers = nil
check(49, 4)
-- An area can be hundreds of yards from its pin. Only the matching ID
-- in a merged stop is eligible, even if the narrator was busy at entry.
character = {}
reactions.Init(options, character)
stop.questIDs = {7,855}
local area = {[855]=0}
taxi = true
check(900, 4, area)
taxi, boat = false, true
check(900, 4, area)
boat, wrongFloor = false, true
check(900, 4, area)
wrongFloor, busy = false, true
check(900, 4, area)
busy = false
assert(not character.narratedWaypoints[855])
check(900, 5, area)
assert(played[5] == 855)
now = now+3600
check(900, 5, area)
check(800, 5)
check(800, 6, area)
check(801, 6)
check(800, 6, area)
now = now+3600
check(800, 6, area) -- The clock alone cannot trigger a replay mid-visit.
check(800, 6)
check(800, 7, area)
check(800, 7, {[7]=41^2})
check(800, 8, {[7]=40^2})
assert(played[8] == 7)
-- Opening the actual offer is independent of accepting it or following a route.
assert(loadfile("QuestDialogs.lua"))("QuestLoom", addon)
local offer, clicks, queued, accepted, giver = 855, 0, {}, nil, "Creature-1"
_G.UnitGUID = function(unit) assert(unit == "npc") return giver end
_G.C_QuestLog = {IsOnQuest=function(id) return accepted == id end}
_G.GetQuestID = function() return offer end
_G.InCombatLockdown = function() return false end
_G.C_Timer = {After=function(delay, callback)
    assert(delay == 0 or delay == 2.5 or delay == 1.5)
    queued[delay] = queued[delay] or {}
    table.insert(queued[delay], callback)
end}
local function run(delay)
    local callbacks = assert(queued[delay])
    queued[delay] = nil
    for _, callback in ipairs(callbacks) do callback() end
end
_G.QuestFrameAcceptButton = {
    IsVisible=function() return true end, IsEnabled=function() return true end,
    Click=function() clicks = clicks + 1 end,
}
local function dialog(event) addon.QuestDialogs.OnEvent(event or "QUEST_DETAIL", options) end
options, character = {}, {}
reactions.Init(options, character)
dialog()
assert(#played == 8 and not next(queued))
options.narrateQuestOffers = true
dialog("GOSSIP_SHOW")
dialog("QUEST_GREETING")
dialog("QUEST_PROGRESS")
dialog("QUEST_COMPLETE")
giver = nil
dialog()
assert(not next(queued))
giver = "Creature-1"
dialog()
dialog("QUEST_FINISHED")
run(2.5) -- Closed without accepting.
dialog()
offer = 7
run(2.5) -- Page changed before the timer fired.
dialog()
offer = 12
dialog()
run(2.5) -- New detail page superseded the first one.
offer = 855
boat = true
dialog()
run(2.5)
dialog("QUEST_FINISHED")
boat, busy = false, true
dialog()
run(2.5)
dialog("QUEST_FINISHED")
assert(#played == 8 and not next(character.narratedWaypoints) and not next(queued))
busy = false
dialog()
options.narrateQuestOffers = false
run(2.5)
dialog("QUEST_FINISHED")
options.narrateQuestOffers = true
dialog()
dialog()
assert(#played == 8 and not next(character.narratedWaypoints))
run(2.5)
assert(#played == 9 and played[9] == 855 and not next(queued))
assert(character.narratedWaypoints[855].offerUntil == epoch + now + 1800)
stop.questIDs = {7}
check(10, 9) -- Offers alone do not enable proximity.
offer, options.autoAcceptQuests = 7, true
dialog()
assert(#played == 9 and clicks == 0)
run(0)
assert(clicks == 1)
dialog("QUEST_FINISHED")
accepted, offer = 7, 0
options.autoNarrateQuests, options.autoAcceptQuests = true, false
check(10, 9) -- The new objective cannot interrupt the greeting.
run(2.5)
assert(#played == 10 and played[10] == 7 and character.narratedWaypoints[7].offerUntil == epoch + now + 1800)
check(10, 10) -- No immediate replay after accepting near the objective.
character.narratedWaypoints[855] = {nextAt=epoch + now + 3600} -- Legacy offer-only entry.
reactions.Init(options, character)
stop.questIDs = {855}
check(20, 11)
local expires = character.narratedWaypoints[855].nextAt
offer = 855
dialog()
run(2.5)
assert(#played == 12 and played[12] == 855, "A recent proximity reading cannot suppress an offer")
assert(character.narratedWaypoints[855].nextAt == expires, "An offer cannot extend the proximity timer")
dialog("QUEST_FINISHED")
now = now + 3600
check(20, 12)
check(601, 12)
check(20, 13)
print("Verified independent quest offer readings and proximity timers, auto-accept and greeting delay")
character = {}
reactions.Init(options, character)
stop.kind = "possiblePickup"
check(1, 13, area)
stop.kind = "pickup"
check(1, 13)
stop.pickups = {{questID=855, kind="possiblePickup", chainParent=12}}
stop.questIDs = {855,7}
check(1, 14, area)
assert(played[14] == 7 and not character.narratedWaypoints[855])
stop.kind = "objective"
check(1, 14, area)
assert(reactions.ToggleNarration(855))
stop.pickups = nil
print("Verified silent pickups, mixed stops and manual playback")
-- A list is silent. Only opening the detail page requests a reading.
local play = pack.PlayNarration
pack.PlayNarration = function(id, selected)
    assert(selected, "Offer selection should have priority over earlier narration")
    return play(id)
end
dialog("QUEST_GREETING")
now = now + 4
assert(not next(queued) and #played == 14)
offer = 7
dialog()
dialog()
run(0) -- The greeting already finished while browsing the list.
assert(played[15] == 7 and #played == 15 and not next(queued))
dialog("QUEST_FINISHED")
dialog("GOSSIP_SHOW")
offer = 7
dialog()
accepted = 7
dialog("QUEST_FINISHED")
offer = 855
dialog()
run(2.5)
assert(played[16] == 855 and #played == 16 and not next(queued),
    "Selecting another quest replaces an accepted pending reading without creating a playlist")
assert(not addon.QuestDialogs.WaitingForGreeting())
pack.PlayNarration = play
print("Verified silent lists, selected offers and rapid switching without a backlog")

local priorPlayed = played
played, character = {}, {}
reactions.Init(options, character)
reactions.NarrateOffer(855)
local offerUntil = epoch + now + 1800
check(900, 1, area)
check(10, 2)
assert(played[2] == 7, "An offer must only suppress the same quest")
assert(reactions.ToggleNarration(855) and character.narratedWaypoints[855].offerUntil == offerUntil)
check(150, 2)
epoch, now = offerUntil - 2, 0
reactions.Init(options, character)
check(900, 2, area)
check(900, 2, area) -- Expiry during a visit is not another arrival.
check(150, 2)
check(900, 3, area)
assert(played[3] == 855 and character.narratedWaypoints[855].nextAt == epoch + now + 3600)
character = {}
reactions.Init(options, character)
reactions.NarrateOffer(855)
stop.questIDs = {855}
now = now + 1798
check(150, 4)
check(10, 5) -- Exactly 30 minutes later, with no 600-yard departure.
assert(played[5] == 855)
played, character = {}, {}
options.offerDelayMinutes, options.narrationMinutes, options.narrationDeparture = 5, 15, 300
reactions.Init(options, character)
reactions.NarrateOffer(855)
assert(character.narratedWaypoints[855].offerUntil == epoch + now + 300)
check(350, 1)
now = now + 300
check(10, 2)
assert(character.narratedWaypoints[855].nextAt == epoch + now + 900)
now = now + 901
check(299, 2)
check(10, 2)
check(300, 2)
check(10, 3)
options.offerDelayMinutes, options.narrationMinutes, options.narrationDeparture = nil, nil, nil
played, character = priorPlayed, {}
reactions.Init(options, character)
print("Verified 30-minute per-quest offer suppression across reloads and objective-area visits")

local muted = {}
_G.MuteSoundFile = function(id) muted[id] = true end
_G.UnmuteSoundFile = function(id) muted[id] = nil end
_G.UnitRace = function(unit) assert(unit == "npc") return "Orc", "Orc" end
assert(loadfile("QuestOfferSounds.lua"))("QuestLoom", addon)
offer = 12
dialog()
assert(not next(muted), "Leave unrecorded quest sounds alone")
offer = 855
dialog()
assert(muted[567508] and muted[557799] and not muted[547822])
dialog("QUEST_FINISHED")
assert(muted[567508], "Keep the close effect muted through the hide event")
offer = 7
dialog()
run(1.5)
assert(muted[567508], "An old cleanup cannot unmute a second offer")
dialog("QUEST_FINISHED")
run(1.5)
assert(not next(muted))
local originalGUID = _G.UnitGUID
_G.UnitGUID = function(unit) return (unit == "npc" or unit == "target") and giver end
_G.UnitRace = function(unit) if unit == "target" then return "Orc", "Orc" end end
dialog()
assert(muted[557799] and muted[557851] and not muted[547822], "The matching target identifies the Orc voice set")
dialog("QUEST_FINISHED")
run(1.5)
_G.UnitGUID = function(unit) return unit == "npc" and giver or "SomeoneElse" end
_G.IsSoundFileMuted = function(id) return id == 547822 end
dialog()
assert(muted[557799] and muted[557851] and muted[557838], "Cover Orc farewells even without an NPC race")
assert(muted[547823] and not muted[547822] and not muted[557800], "Preserve existing mutes and greetings")
assert(addon.QuestDialogs.Report(options):find("All standard races"))
dialog("QUEST_FINISHED")
assert(muted[557799] and muted[557851] and queued[1.5], "Allow for a delayed farewell on acceptance")
run(1.5)
assert(not next(muted))
_G.IsSoundFileMuted = nil
dialog()
addon.QuestDialogs.LeavingWorld()
_G.UnitGUID = originalGUID
assert(not next(muted))
run(2.5)
assert(#played == 16 and not next(queued))
_G.MuteSoundFile, _G.UnmuteSoundFile = nil, nil
print("Verified scoped close and NPC farewell mutes, rapid reopen and world exit")

pack.PlayNarration = nil
reactions.Init(options, {})
dialog()
run(2.5)
check(49, 16)
print("Verified automatic area, farming and waypoint narration, manual controls, travel and per-character cooldowns")

-- Exercise actual travel detection. The first sample after reload (or a long
-- pause while reading a quest list) is insufficient evidence of a boat ride.
for _, module in ipairs({"TransitSources", "TransitRide", "Transit"}) do
    assert(loadfile(module .. ".lua"))("QuestLoom", addon)
end
local x, y = 320, -4700
_G.UnitPosition = function() return x, y, 0, 1 end
_G.GetUnitSpeed = function() return 0 end
pack.PlayNarration = play
options.autoNarrateQuests = false
dialog("QUEST_FINISHED")
dialog("QUEST_GREETING")
now = now + 5
giver, offer = nil, 855 -- The list had an NPC, the detail event lost its token.
dialog()
run(0)
assert(#played == 17 and played[17] == 855 and not next(queued))
assert(addon.QuestDialogs.Report(options):find("855 · Playback started"))
assert(addon.Transit.OnTransport(), "Proximity still waits for an initial movement sample")
giver = "Creature-1"
dialog("QUEST_FINISHED")
now = now + 10
offer = 7
dialog()
now = now + 2.5
run(2.5)
assert(#played == 18 and played[18] == 7, "An idle route cannot suppress a selected offer")
dialog("QUEST_FINISHED")
now = now + 10
x, y = -1008, -3840
dialog()
run(2.5)
assert(#played == 18 and addon.QuestDialogs.Report(options):find("Transport or boarding area"))
dialog("QUEST_FINISHED")
x, y = 320, -4700
now = now + 10
_G.UnitOnTransport = function() return true end
dialog()
run(2.5)
assert(#played == 18)
_G.UnitOnTransport = nil
dialog("QUEST_FINISHED")
taxi = true
dialog()
run(2.5)
assert(#played == 18 and addon.QuestDialogs.Report(options):find("In flight"))
print("Verified quest offers after reload, stale travel samples, missing NPC tokens and real travel guards")
