local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("PartyQuestChat.lua"))("QuestLoom", addon)
local chat = addon.PartyQuestChat
local registered, sent, timers, ready = {}, {}, {}, {}
local channel, now, scans, handler = nil, 0, 0, nil
local restricted = {}
local homeParty = false
issecretvalue = function(v) return v == restricted end
LE_PARTY_CATEGORY_INSTANCE = 2
IsInGroup = function(category)
    if category == 1 then return homeParty end
    return category == 2 and channel == "INSTANCE_CHAT" or category == nil and channel ~= nil
end
IsInRaid = function() return channel == "RAID" end
GetTime = function() return now end
UnitGUID = function() return "self-guid" end
UnitFullName = function() return "Player", "Realm" end
C_Timer = {After = function(_, callback) timers[#timers + 1] = callback end}
CreateFrame = function()
    return {
        RegisterEvent = function(_, event) registered[event] = true end,
        UnregisterAllEvents = function() registered = {} end,
        SetScript = function(_, _, callback) handler = callback end,
    }
end
local function event(name, ...)
    if registered[name] then handler(nil, name, ...) end
end
local function flush()
    for _, callback in ipairs(timers) do callback() end
    timers = {}
end
local function incoming(message, guid, source, author)
    event(source or "CHAT_MSG_PARTY", message, author or "Ally-Realm", "", "", "", "", 0, 0, "", 0, 1, guid)
end
local function expect(message, distribution)
    assert(#sent == 1 and sent[1][1] == message and sent[1][2] == (distribution or "PARTY"),
        sent[1] and sent[1][1] or "missing chat message")
    sent = {}
end
local log = {[1] = {title="Field Work"}, [2] = {title="Delivery"}, [3] = {title="Hidden", index=3}}
local work = {
    {text="foo: 3/5", numFulfilled=3, numRequired=5, finished=false},
    {text="2/6 bar", finished=false}, {text="1/1 finished task", finished=true},
}
local link = "|cffffff00|Hquest:1:7|h[Field Work]|h|r"
C_QuestLog = {
    GetInfo = function() return {isHidden=true} end,
    GetQuestLink = function(id) if id == 1 then return link end end,
    IsComplete = function(id) return ready[id] or false end,
    GetQuestObjectives = function() return work end,
}
_G.C_ChatInfo = {SendChatMessage = function(msg, dest) sent[#sent + 1] = {msg, dest} end}
addon.QuestItems = {GetActiveQuests=function() scans=scans+1 return log end}

chat.SetEnabled(nil)
assert(not handler and not next(registered), "Opted out creates no chat listener")
chat.SetEnabled(true)
event("QUEST_LOG_UPDATE")
assert(scans == 0 and #timers == 0, "Solo sessions do not scan for announcements")
channel, ready[2] = "PARTY", true
event("GROUP_ROSTER_UPDATE")
event("PLAYER_ENTERING_WORLD")
assert(#sent == 0 and registered.CHAT_MSG_PARTY_LEADER, "Joining or reloading must not replay completed quests")
log[5], ready[5] = {title="New delivery"}, true
event("QUEST_ACCEPTED", 5)
expect("QL: [New delivery]<COMPLETED>")

incoming("other chat", "ally-guid")
incoming("QL: [Unrelated]<COMPLETED>", "ally-guid")
incoming("QL: [Field Work] 3/5 foo needed.", "ally-guid")
incoming("QL: [Field Work]<COMPLETED>", "self-guid")
incoming("QL: [Field Work]<COMPLETED>", nil, nil, "Player-Realm")
incoming(restricted, "ally-guid")
incoming("QL: [Delivery]<COMPLETED>", "ally-guid")
incoming("QL: [Field Work]<COMPLETED>", "ally-guid", "CHAT_MSG_INSTANCE_CHAT")
assert(#sent == 0, "Only another party member's completion for an unfinished local quest prompts a reply")
incoming("QL: [Field Work]<COMPLETED>", "ally-guid", "CHAT_MSG_PARTY_LEADER")
expect("QL: " .. link .. " 3/5 foo, 2/6 bar needed.")
incoming("QL: " .. link .. "<COMPLETED>", "ally-guid")
assert(#sent == 0, "Duplicate reports should not flood party chat")
work[1].numFulfilled = 4
incoming("QL: " .. link .. "<COMPLETED>", "ally-guid")
expect("QL: " .. link .. " 4/5 foo, 2/6 bar needed.")

log[4] = {title="Field Work"}
now = 10
incoming("QL: [Field Work]<COMPLETED>", "ally-guid")
assert(#sent == 0, "A plain title must uniquely identify an active quest")
incoming("QL: |Hquest:1:7|h[Translated title]|h<COMPLETED>", "ally-guid")
expect("QL: " .. link .. " 4/5 foo, 2/6 bar needed.")
ready[1], ready[3] = true, true
event("QUEST_LOG_UPDATE")
event("QUEST_LOG_UPDATE")
assert(#timers == 1)
event("QUEST_WATCH_UPDATE", 1)
flush()
expect("QL: " .. link .. "<COMPLETED>")
ready[1] = false
event("QUEST_WATCH_UPDATE", 1)
ready[1] = true
event("QUEST_WATCH_UPDATE", 1)
event("QUEST_TURNED_IN", 1)
log[1] = nil
event("QUEST_REMOVED", 1)
assert(#sent == 0, "Quest-state oscillation and hand-in do not repeat an announcement")

log[1], ready[1] = {title="Field Work"}, false
event("QUEST_ACCEPTED", 1)
log[1] = nil
event("QUEST_TURNED_IN", 1)
expect("QL: " .. link .. "<COMPLETED>") -- Immediate turn-in between log updates.
channel = "RAID"
event("GROUP_ROSTER_UPDATE")
incoming("QL: [Field Work]<COMPLETED>", "ally-guid")
assert(#sent == 0)
channel = "INSTANCE_CHAT"
event("GROUP_ROSTER_UPDATE")
work = {{text="Speak with the scout", finished=false}}
incoming("QL: [Field Work]<COMPLETED>", "ally-guid", "CHAT_MSG_INSTANCE_CHAT_LEADER")
expect("QL: [Field Work] Speak with the scout needed.", "INSTANCE_CHAT")
_G.LE_PARTY_CATEGORY_HOME, homeParty = 1, true
incoming("QL: [Field Work]<COMPLETED>", "ally-guid", "CHAT_MSG_PARTY")
expect("QL: [Field Work] Speak with the scout needed.")

work = {{text=string.rep("é", 190), numFulfilled=0, numRequired=2},
    {text="Another target", numFulfilled=1, numRequired=4}}
incoming("QL: [Field Work]<COMPLETED>", "ally-guid", "CHAT_MSG_INSTANCE_CHAT")
assert(#sent == 2 and #sent[1][1] <= 255 and sent[1][1]:find("é%.%.%. needed%.$"))
assert(sent[2][1] == "QL: [Field Work] 1/4 Another target needed.")
sent = {}
event("QUEST_LOG_UPDATE")
chat.SetEnabled(false)
ready[4] = true
flush()
incoming("QL: [Field Work]<COMPLETED>", "ally-guid")
assert(not next(registered) and #sent == 0, "Disabling cancels announcements and replies immediately")
print("Verified opt-in party completion transitions, channels, quest matching, replies, deduplication and chat limits")
