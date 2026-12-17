-- Reproduce the automatic request on open, followed by Retry on a partial roster.
local addon = {}
local now, requests, reads, questions, changes = 100, 0, 0, 0, 0
local guild = "Test guild"
local player = "Fixture-player"
local legacy, club = {}, {}
local onEvent, tick
GetTime = function() return now end
GetServerTime = function() return 1800000000 + now end
_G.GetRealmName = function() return "Fixture realm" end
_G.IsInGuild = function() return guild ~= nil end
_G.GetGuildInfo = function() return guild end
UnitGUID = function() return player end
UnitFullName = function() return "Robin", "Vale" end
C_GuildInfo = { GuildRoster = function() requests = requests + 1 end }
_G.C_Club = {
    GetGuildClubId = function() return 42 end,
    GetClubMembers = function()
        local ids = {}
        for i = 1,#club do ids[i] = i end
        return ids
    end,
    GetMemberInfo = function(_,index) return club[index] end,
}
_G.GetNumGuildMembers = function() reads = reads + 1 return #legacy end
_G.GetGuildRosterInfo = function(i)
    local m = legacy[i]
    return m.name, nil, nil, 33, nil, nil, nil, nil, true, nil, nil, nil, nil, false, nil, nil, m.guid
end
_G.C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return 0 end,
    SendAddonMessage = function(_,body)
        assert(body=="?", "Retry must not broadcast character data")
        questions = questions + 1
        return 0
    end,
}
CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function(_,event,fn) if event == "OnEvent" then onEvent = fn end end,
    }
end
C_Timer = {NewTicker = function(delay,fn)
    if delay == 5 then tick = fn end
    return {Cancel=function() end}
end}
for _,name in ipairs({"CharacterStorage","GuildParties","GuildManifest","GuildRoster","GuildSync","GuildProfile",
        "GuildWire","GuildCache","GuildTransport","GuildConsent","GuildExchange","GuildFinder"}) do
    assert(loadfile(name..".lua"))("QuestLoom",addon)
end
addon.CharacterStorage.Init({})
addon.GuildCapture = {Saved=function() end, Update=function() return {sections={}} end}
local finder,X = addon.GuildFinder,addon.GuildExchange
finder.Init({},function() return {} end,function() changes = changes + 1 end)
onEvent(nil,"PLAYER_ENTERING_WORLD")
finder.SetWatching(true)
finder.Request()
local initial = requests
assert(not X.Current() and questions==1)
local before = reads
finder.RetryRoster()
local summary,request,issue = finder.RosterStatus()
assert(summary:find("0 members") and request:find("locally") and issue:find("empty"))
assert(requests==initial and reads==before+1 and changes>0)
-- No event between clicks. The local API now knows our full Forever name.
legacy[1]={name="Robin-Vale"}
finder.RetryRoster()
local e=assert(X.Current())
assert(e.origin==player and e.members[player].current and not e.complete)
assert(not next(e.inventory) and requests==initial and questions==1)
assert(select(3,finder.RosterStatus())=="Full character name")
assert(addon.GuildRoster.Self(select(2,finder.GuildRoster())).identity==player)
-- Contradictory data invalidates the previous self entry.
legacy[1].guid="Different"
finder.RetryRoster()
assert(not e.members[player] and select(3,finder.RosterStatus()):find("Conflicting"))
legacy[1].guid=player
legacy[2]={name="Robin Vale",guid="Other"}
finder.RetryRoster()
assert(not e.members[player] and select(3,finder.RosterStatus()):find("Conflicting"))
legacy = {{name="Robin",guid=nil}}
finder.RetryRoster()
assert(not e.members[player] and select(3,finder.RosterStatus()):find("missing"))
-- Late data can recover through the normal tick, without an event or click.
legacy[1].guid=player
now=now+5
tick()
assert(e.members[player].current and select(3,finder.RosterStatus())=="Player ID")
legacy={}
club={{name="Robin",level=33,isSelf=true}}
onEvent(nil,"GUILD_ROSTER_UPDATE")
finder.GuildRoster()
assert(e.members[player].current and select(3,finder.RosterStatus())=="Club self marker")
club[1].name="Robin Vale"
legacy={{name="Robin-Vale",guid=player}}
finder.RetryRoster()
assert(e.members[player].current, "Self with space and hyphen variants should merge")
legacy={}
club[2]={name="Other",level=33,isSelf=true}
finder.RetryRoster()
assert(not e.members[player])
club={}
now=now+20
finder.RetryRoster()
assert(requests==initial+1 and questions==1)
summary,request,issue = finder.RosterStatus()
assert(request:find("Requested") and issue:find("empty"))
assert(not (summary..request..issue):find(guild,1,true))
C_GuildInfo.GuildRoster = function() error("Unavailable") end
now=now+20
finder.RetryRoster()
assert(select(2,finder.RosterStatus()):find("could not accept"))
guild=nil
onEvent(nil,"PLAYER_GUILD_UPDATE")
assert(not X.Current() and not finder.RosterStatus():find("members"))

-- Forever may supply the whole club and our self marker without either realm name.
_G.GetRealmName=nil
guild="Realm Free"
club[1]={name="Robin Vale",level=33,guid=player,isSelf=true}
for i=2,24 do club[i]={name="Member "..i,level=33,guid="Fixture-"..i} end
onEvent(nil,"PLAYER_GUILD_UPDATE")
finder.GuildRoster()
local counts,_,method = finder.RosterStatus()
assert(counts:find("24 members · 24 with character IDs · 0 ambiguous") and method=="Club self marker")
local active=assert(X.Current(),X.WaitReason())
assert(active.origin==player and active.members["Fixture-24"] and not next(active.inventory))
local key=finder.GuildScope()
assert(active.scope==X.Scope(key) and active.scope==X.Scope(key,42))
assert(active.scope~=X.Scope("Other\031",42) and active.scope~=X.Scope("Realm Free\031",43))
assert(not X.Scope("Realm Free\031"))
local named=X.Scope("Realm Free\031North",42)
assert(named==table.concat({_G.WOW_PROJECT_ID or "Forever","north","club42"},"\031"))
assert(named~=active.scope and named~=X.Scope("Realm Free\031South",42))
_G.GetRealmName=function() return "" end
assert(X.Scope(key)==active.scope)
_G.issecretvalue=function(value) return value=="Restricted" end
_G.GetRealmName=function() return "Restricted" end
assert(X.Scope(key)==active.scope)
_G.issecretvalue=nil
_G.GetRealmName=function() return "Fixture realm" end
finder.RetryRoster()
assert(X.Current()==active,"A late local realm must not reset the open exchange")
_G.GetRealmName=nil
club[2].isSelf=true
finder.RetryRoster()
assert(not active.members[player] and select(3,finder.RosterStatus()):find("Conflicting"))
club[2].isSelf=nil
_G.C_Club.GetGuildClubId=function() return 43 end
finder.RetryRoster()
assert(X.Current().scope~=active.scope and X.Current().members[player].current)
print("Verified roster retry, request limits, safe self resolution and realm-independent club verification")
