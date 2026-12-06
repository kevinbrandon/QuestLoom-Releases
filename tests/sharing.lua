local party, raid, combat = false, false, false
local shareable = { [101] = true, [102] = true, [103] = true }
local restricted = {}
local notices, selected, opened = {}, {}, {}
local function NoSend() error("The addon must leave Blizzard's Share click to the player") end
rawset(_G, "QuestLogPushQuest", NoSend)
rawset(_G, "SendChatMessage", NoSend)
rawset(_G, "C_ChatInfo", { SendAddonMessage = NoSend })
IsInGroup = function() return party end
IsInRaid = function() return raid end
InCombatLockdown = function() return combat end
issecretvalue = function(value) return value == restricted end
print = function(message) notices[#notices + 1] = message end
C_QuestLog = {
    IsPushableQuest = function(id)
        if id == 888 then return restricted end
        if id == 889 then error("Unavailable") end
        return shareable[id]
    end,
    SetSelectedQuest = function(id) selected[#selected + 1] = id end,
    GetQuestUiMapID = function() return 1420 end,
    GetTitleForQuestID = function(id) return "Example " .. id end,
}
C_Map = { OpenWorldMap = function(id) opened[#opened + 1] = id end }
local inventory = { [101] = { index = 2 }, [102] = { index = 1 }, [103] = {}, [104] = { index = 3 } }
local QL = { QuestItems = { GetActiveQuests = function() return inventory end } }
assert(loadfile("PartyShare.lua"))("QuestLoom", QL)
local share = QL.PartyShare

share.OnEvent("QUEST_ACCEPTED", 101, true)
assert(share.Count() == 0 and share.QueueActive() == 0, "No queue while solo")
party, raid = true, true
share.OnEvent("QUEST_ACCEPTED", 101, true)
assert(share.Count() == 0, "Auto-queue is limited to parties")
raid = false
share.OnEvent("QUEST_ACCEPTED", 101, nil)
assert(share.Count() == 0, "Auto-queue is opt-in")
for _, id in ipairs({101, 101, 104, 888, 889, restricted}) do share.OnEvent("QUEST_ACCEPTED", id, true) end
assert(share.Count() == 1 and #selected == 0 and #opened == 0)

combat = true
assert(not share.OpenNext() and share.Count() == 1 and #opened == 0)
combat = false
assert(share.OpenNext() == 101 and selected[1] == 101 and opened[1] == 1420 and share.Count() == 0)
assert(notices[#notices]:find("Click Share in Blizzard's quest log", 1, true))

assert(share.QueueActive() == 3 and share.QueueActive() == 0)
assert(share.OpenNext() == 102, "Offers are queued in quest log order, including known collapsed rows")
share.OnEvent("QUEST_TURNED_IN", 101)
assert(share.Count() == 1)
InputUtil = { IsGamepadUIEnabled = function() return true end }
assert(share.OpenNext() == 103 and #selected == 2 and #opened == 2)
assert(notices[#notices]:find("select Example 103", 1, true), "Gamepad handoff must leave Blizzard UI untouched")

share.OnEvent("QUEST_ACCEPTED", 101, true)
shareable[101] = false
assert(not share.OpenNext() and share.Count() == 0, "Recheck eligibility before opening")
share.OnEvent("QUEST_ACCEPTED", 102, true)
party = false
share.OnEvent("GROUP_ROSTER_UPDATE")
assert(share.Count() == 0)
io.write("Verified opt-in party share queue, native eligibility and handoff, deduplication, and no addon-triggered sharing\n")
