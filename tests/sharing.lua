local party, raid, combat = false, false, false
local shareable = { [101]=true, [102]=true, [103]=true }
local missing = { [101]=true, [102]=true }
local opened, notices, deferred = {}, {}, {}
local onNativeClick
local function NoSend() error("Only Blizzard's Share button may send the invitation") end
rawset(_G, "QuestLogPushQuest", NoSend)
rawset(_G, "SendChatMessage", NoSend)
_G.C_ChatInfo = { SendAddonMessage=NoSend }
hooksecurefunc = function(name, callback) assert(name == "QuestLogPushQuest"); onNativeClick = callback end
IsInGroup = function() return party end
IsInRaid = function() return raid end
InCombatLockdown = function() return combat end
print = function(s) notices[#notices+1] = s end
C_Timer = { After=function(_, cb) deferred[#deferred+1] = cb end }
C_QuestLog = {
    IsPushableQuest=function(id) return shareable[id] end,
    GetTitleForQuestID=function(id) return "Example " .. id end,
    GetInfo=function(index) return {questID=({102,101,103})[index]} end,
}
QuestLogPopupDetailFrame = {
    IsShown=function(self) return self.visible end,
    ShowQuest=function(self,id) self.visible=true; self.questID=id; opened[#opened+1]=id end,
    Hide=function(self) self.visible=false end,
}
C_Map = { OpenWorldMap=NoSend }
local inventory = { [101]={index=2}, [102]={index=1}, [103]={}, [104]={index=3} }
local addon = { QuestItems={GetActiveQuests=function() return inventory end},
    PartyProgress={MissingQuestCheck=function() return function(id) return missing[id] end end} }
assert(loadfile("PartyShare.lua"))("QuestLoom",addon)
local share=addon.PartyShare
share.ToggleFilter(nil) -- Exercise unrestricted sharing first.
assert(not share.StartAll() and share.Count()==0)
party, raid=true,true
share.OnEvent("QUEST_ACCEPTED",101,true)
assert(share.Count()==0)
raid=false
share.OnEvent("QUEST_ACCEPTED",101,false)
assert(share.Count()==0)
assert(share.StartAll()==102 and share.Count()==2 and opened[1]==102)
QuestLogPopupDetailFrame.visible=false
assert(share.OpenNext()==102 and share.Count()==2, "Closing details must keep the pending invitation")
onNativeClick(3)
assert(share.Count()==2, "An unrelated native share must not consume the queue")
onNativeClick(1)
assert(share.Count()==1 and #deferred==1)
table.remove(deferred,1)()
assert(opened[#opened]==101)
onNativeClick(2)
assert(share.Count()==0)
share.OnEvent("QUEST_ACCEPTED",103,true)
assert(share.Count()==0, "Everyone has this quest")
share.OnEvent("QUEST_ACCEPTED",101,true)
share.OnEvent("QUEST_ACCEPTED",101,true)
assert(share.Count()==1)
combat=true
assert(not share.OpenNext() and share.Count()==1)
combat=false
missing[101]=false
assert(not share.OpenNext() and share.Count()==0, "A member picked this up since queuing")
share.QueueActive()
InputUtil={IsGamepadUIEnabled=function() return true end}
local before=#opened
assert(share.OpenNext()==102 and #opened==before and share.Count()==1)
share.OnEvent("QUEST_REMOVED",102)
assert(share.Count()==0)
missing[101]=true
share.QueueActive()
party=false
share.OnEvent("GROUP_ROSTER_UPDATE")
assert(share.Count()==0)
io.write("Verified missing-only batch, genuine native Share clicks, interruption and gamepad handoff\n")

do
    InputUtil = nil
    assert(not share.OpenSingle(101))
    party, raid = true, true
    assert(not share.OpenSingle(101))
    raid, combat = false, true
    assert(not share.OpenSingle(101))
    combat = false
    assert(not share.OpenSingle(104))
    C_QuestLog.IsOnQuest = function(id) return id ~= 101 end
    assert(not share.OpenSingle(101), "A stale row cannot share a removed quest")
    C_QuestLog.IsOnQuest = nil
    assert(share.StartAll() == 102 and share.Count() == 2)
    onNativeClick(1)
    assert(share.OpenSingle(103) == 103, "Manual sharing works without a confirmed missing member")
    table.remove(deferred, 1)()
    assert(QuestLogPopupDetailFrame.questID == 103 and share.Count() == 1, "Manual choice pauses the batch")
    onNativeClick(3)
    assert(share.Count() == 1 and #deferred == 0)
    assert(share.OpenSingle(101) == 101 and share.Count() == 1)
    onNativeClick(2)
    assert(share.Count() == 0 and #deferred == 0, "Only the actual Share click consumes a queued quest")
end

-- Exercise both matchers with real location code and native log/map data, including a collapsed header.
party, InputUtil = true, nil
assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
local opts = {}
share.Init(opts)
assert(share.FilterLabel() == "Current region" and share.FilterSelected("currentRegion"))
assert(not share.FilterSelected(nil))
Enum = { UIMapType={Zone=3, Dungeon=4, Micro=5, Orphan=6} }
local maps = {
    [21]={name="West Vale", mapID=21, mapType=3}, [22]={name="East Vale", mapID=22, mapType=3},
    [23]={name="Small camp", mapType=5, parentMapID=21},
    [24]={name="Upper halls", mapType=4, parentMapID=22},
}
local indexBuilds = 0
local playerMap = 23
C_Map.GetBestMapForUnit = function() return playerMap end
C_Map.GetMapInfo = function(id) return maps[id] end
C_Map.GetMapChildrenInfo = function(_,kind,all)
    assert(kind==3 and all)
    indexBuilds = indexBuilds + 1
    return {maps[21], maps[22]}
end
inventory[101].header, inventory[102].header = "West Vale", "East Vale"
inventory[103].header, missing[103] = "Deadmines", true
inventory[105], shareable[105], missing[105] = {index=5, header="Camping"}, true, true
inventory[106], shareable[106], missing[106] = {index=6, header="Camping"}, true, true
C_QuestLog.GetNextWaypoint = function(id)
    if id == 105 then return {uiMapID=23} elseif id == 106 then return 24 end
end
local regions = share.Regions()
assert(#regions==2 and regions[1].id==22 and regions[2].id==21 and indexBuilds==1)
assert(share.StartAll()==101 and share.Count()==2, "Default follows the player's parent zone")
assert(share.OpenSingle(102)==102 and share.Count()==2, "Shift-click bypasses the region filter for one quest")
assert(share.OpenNext()==101, "The original queue remains available")
playerMap = 22
share.OnEvent("ZONE_CHANGED_NEW_AREA")
assert(share.Count()==0 and not QuestLogPopupDetailFrame:IsShown(), "Drop old-zone offers when travelling")
share.OnEvent("QUEST_ACCEPTED", 101, true)
share.OnEvent("QUEST_ACCEPTED", 102, true)
share.OnEvent("QUEST_LOG_UPDATE", nil, true)
assert(share.Count()==1 and share.OpenNext()==102, "Auto-queue follows the new zone after headers load")
playerMap = nil
assert(not share.OpenNext() and share.QueueActive()==0, "Unknown player zone never opens sharing to all quests")
share.ToggleFilter(nil)
share.Init(opts)
assert(share.FilterSelected(nil) and share.FilterLabel()=="All quests" and share.QueueActive()==5)
share.ToggleFilter("currentRegion")
assert(share.Count()==0 and not share.FilterSelected(nil))
share.Init({partyShareFilters={}})
assert(share.FilterSelected("currentRegion"), "Older empty filters adopt the new default")
share.Init(opts)
assert(share.FilterSelected("currentRegion"))
playerMap = 22
share.ToggleFilter(21)
assert(opts.partyShareFilters[21] and share.FilterLabel()=="West Vale")
assert(share.StartAll()==101 and share.Count()==2, "Exclude a different zone, a dungeon and an unknown region")
do
    inventory[104] = {index=3, header="The Deadmines", title="Rescue"}
    inventory[107] = {index=4, header="The Deadmines", title="The mine"}
    shareable[107], missing[107] = true, true
    local held, enabled = share.DungeonQuests("deadmines")
    assert(enabled and #held==3 and held[1].title=="Rescue" and held[3].title=="Example 103")
    assert(not share.StartDungeon(nil) and not share.StartDungeon("unknown") and share.Count()==2)
    party = false
    local solo, available = share.DungeonQuests("deadmines")
    assert(#solo==3 and not available and not share.StartDungeon("deadmines"))
    party, combat = true, true
    assert(not share.StartDungeon("deadmines"))
    combat = false
    missing[103], missing[107] = false, false
    assert(not share.StartDungeon("deadmines") and share.Count()==2, "An empty batch preserves the regular queue")
    missing[103], missing[107] = true, true
    assert(share.StartDungeon("deadmines")==107 and share.Count()==2 and share.FilterSelected(21))
    local native = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function(index) if index==4 then return {questID=107} end return native(index) end
    onNativeClick(4)
    table.remove(deferred,1)()
    assert(QuestLogPopupDetailFrame.questID==103 and share.Count()==1)
    onNativeClick(3)
    assert(#deferred==0 and share.Count()==2, "Dungeon sharing never advances into unrelated zone quests")
    assert(share.StartDungeon("deadmines")==107)
    onNativeClick(4)
    missing[103] = false
    table.remove(deferred,1)()
    assert(share.Count()==2 and opened[#opened]==107, "Recheck party needs before presenting the next quest")
    inventory[104], inventory[107], missing[103] = {index=3}, nil, true
    C_QuestLog.GetInfo = native
end
combat = true
assert(not share.StartZone() and share.Count()==2)
combat, playerMap = false, nil
assert(not share.StartZone() and share.Count()==2)
playerMap = 22
assert(share.StartZone()==102 and share.Count()==1 and share.FilterSelected(21))
onNativeClick(1)
assert(#deferred==0 and share.Count()==2, "Zone batch must stop before the regular queue")
playerMap = 23
assert(share.StartZone()==101 and share.Count()==2, "A camp shares its parent zone")
playerMap = 22
share.OnEvent("ZONE_CHANGED_NEW_AREA")
assert(not QuestLogPopupDetailFrame:IsShown() and share.FilterSelected(21))
assert(share.StartAll()==101 and share.Count()==2)
onNativeClick(2)
assert(#deferred==1)
share.ToggleFilter(21)
share.ToggleFilter("deadmines")
assert(share.Count()==0 and opts.partyShareFilters.deadmines)
local openings = #opened
table.remove(deferred,1)()
assert(#opened==openings, "A scheduled offer from an old filter must not open")
assert(share.StartAll()==103 and share.Count()==1, "Collapsed dungeon quest matches its alias without QuestieDB")
share.ToggleFilter("deadmines")
share.ToggleFilter(22)
assert(not QuestLogPopupDetailFrame:IsShown() and share.Count()==0)
assert(share.StartAll()==102 and share.Count()==1)
share.Clear()
share.OnEvent("QUEST_ACCEPTED", 102, true)
assert(share.Count()==0)
share.OnEvent("QUEST_ACCEPTED", 101, true)
share.OnEvent("QUEST_LOG_UPDATE", nil, true)
assert(share.Count()==1 and share.OpenNext()==102, "Only auto-queue the new pickup with the matching log header")
share.Clear()
local getInfo = C_QuestLog.GetInfo
C_QuestLog.GetHeaderIndexForQuest = function(id) if id==102 then return 20 end end
C_QuestLog.GetInfo = function(index) if index==20 then return {title="East Vale", isHeader=true} end return getInfo(index) end
share.OnEvent("QUEST_ACCEPTED", 102, true)
assert(share.Count()==1 and share.OpenNext()==102, "Use the native heading immediately when available")
share.ToggleFilter(nil)
assert(share.Count()==1 and share.StartAll()==102 and share.Count()==5, "All quests restores unclassified pickups")
share.Clear()
share.ToggleFilter(21)
share.ToggleFilter("deadmines")
assert(share.FilterLabel()=="2 selected")
assert(share.StartAll()==101 and share.Count()==3, "Queue the union of selected regions and dungeons")
share.ToggleFilter("deadmines")
assert(share.Count()==2 and share.FilterSelected(21) and not share.FilterSelected("deadmines"))
share.ToggleFilter(21)
assert(share.FilterSelected("currentRegion") and share.Count()==0, "Clearing the last checkbox restores the current region")
share.Clear()
-- Cold login with a selected scope and no inventory cache uses PartyProgress' log fallback.
opts = {partyShareFilter="deadmines"}
share.Init(opts)
assert(opts.partyShareFilter == nil and opts.partyShareFilters.deadmines, "Migrate the previous single selection")
addon.QuestItems = nil
addon.PartyProgress.ActiveQuests = function() return {{id=103,header="The Deadmines"}} end
assert(share.FilterLabel()=="The Deadmines" and share.StartAll()==103)
share.Clear()
opts = {partyShareFilters={["bad dungeon key"]=true, [21]=true, ["instance:Unlisted hall"]=true}}
share.Init(opts)
assert(share.FilterSelected(21) and share.FilterSelected("instance:Unlisted hall") and indexBuilds==1)
assert(not share.FilterSelected("bad dungeon key") and share.OtherDungeons()[1]=="instance:Unlisted hall")
-- Database categories work from outside a region or dungeon, including quests with a remote destination.
LibQuestieDB = {
    RequireContract=function(n) return n==4 end, flavor={name="Forever"},
    Support={Get=function() return {private={areaIdToUiMapId="return { [701]=21 }"}} end},
    Quest={zoneOrSort=function(id) return id==103 and 1581 or id==108 and 2437 or 701 end},
}
local locations = addon.QuestieLocations
assert(locations.QuestRegionMap(102, "East Vale")==21)
assert(not locations.QuestRegionMap(103, "West Vale"))
assert(locations.MatchesDungeon("deadmines",103,"West Vale"))
addon.PartyProgress.ActiveQuests = function()
    return {{id=103,header="The Deadmines"}, {id=108,header="Orgrimmar"}}
end
shareable[108], missing[108] = true, true
local ragefire = share.DungeonQuests("ragefirechasm")
assert(#ragefire==1 and ragefire[1].id==108 and share.StartDungeon("ragefirechasm")==108,
    "Ragefire Chasm includes held quests classified by the database outside the dungeon")
assert(locations.QuestListLocation(103, "Deadmines", 22) == 22,
    "Group a dungeon quest with an outdoor stop by its waypoint")
assert(locations.QuestListLocation(105, "East Vale") == 21,
    "A native waypoint on a subzone map beats the quest log heading")
assert(locations.QuestListLocation(106, "East Vale") == "instance:Upper halls",
    "A native dungeon waypoint beats the quest's assigned outdoor area")
io.write("Verified region and dungeon share filters, saved scopes, native fallback, delayed headers and batch switches\n")
