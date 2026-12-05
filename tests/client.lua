-- Load the real addon in manifest order. The core route test substitutes a
-- tracker adapter; tracker.lua exercises the actual UI callbacks separately.
local QL, manifest = {}, {}
for row in io.lines("QuestLoom.toc") do
    local filename = row:match("^([%w_]+%.lua)$")
    if filename then manifest[#manifest+1] = filename end
end
assert(manifest[#manifest] == "QuestLoom.lua")
for i=1,#manifest-1 do assert(loadfile(manifest[i]))("QuestLoom", QL) end
assert(not rawget(_G, "QuestLoomRouter"), "the router must use the addon namespace, not _G")
C_Map, C_QuestLog, C_Timer = {}, {}, {}
local function flush(timers)
    local i = 1
    while timers[i] do
        timers[i]()
        i = i + 1
        assert(i < 100, "timer callbacks failed to settle")
    end
    for key in pairs(timers) do timers[key] = nil end
end

local function v(x,y) return {GetXY=function() return x,y end} end
local map, position = 1424, {x=.595,y=.217}
CreateVector2D = v
C_Map.GetPlayerMapPosition=function() return v(position.x,position.y) end
C_Map.GetBestMapForUnit=function() return map end
C_Map.GetWorldPosFromMapPos=function(_, p) local x,y=p:GetXY();return 1,v(4200*x,2800*y) end
C_Map.GetMapInfo=function() return {name="Hillsbrad Foothills",mapType=3} end
C_QuestLog.GetNumQuestLogEntries=function() return 1,1 end
C_QuestLog.GetMaxNumQuestsCanAccept=function() return 1 end
C_QuestLog.GetInfo=function() return {questID=547,title="Humbert's Sword"} end
C_QuestLog.GetNextWaypoint=function() return map,.72,.22 end
C_QuestLog.IsComplete=function() return true end
GetQuestLogRewardXP=function() return 1000 end
QuestLoomDB={}
SlashCmdList={}
local Timers = {}
C_Timer.After=function(_, callback) Timers[#Timers+1]=callback end
local none=function() end
local function widget(properties) return setmetatable(properties,{__index=function() return none end}) end
TerrainFrames={}
local canvas={GetWidth=function() return 800 end,GetHeight=function() return 540 end}
WorldMapFrame={IsShown=function() return true end,GetMapID=function() return map end,GetCanvas=function() return canvas end}
Minimap={IsShown=function() return true end,GetZoom=function() return 0 end,
    GetWidth=function() return 200 end,GetHeight=function() return 200 end}
C_Minimap={GetViewRadius=function() return 850 end}
GetCVar=function() return "0" end
GameTooltip={IsOwned=function() return false end}
CreateFrame=function(_,_,parent)
    local f=widget({parent=parent,
        SetScript=function(self,key,fn) self[key]=fn end,
        Show=function(self) self.visible=true end,Hide=function(self) self.visible=false end,
        SetPoint=function(self,_,_,_,x,y) self.x,self.y=x,y end,
        GetParent=function(self) return self.parent end, SetParent=function(self,value) self.parent=value end,
        CreateTexture=function() return widget({}) end,CreateFontString=function() return widget({}) end})
    TerrainFrames[#TerrainFrames+1]=f
    return f
end
C_Timer.NewTicker=function(_,tick) TerrainTick=tick return {Cancel=none} end
QL.Tracker={
    Init=function(options, actions)
        options.partyQuestSort, options.minimapInterests="xp",false
        TerrainActions=actions
    end,
    SetRouteState=function(_,route,dist) TerrainRoute,TerrainDistance=route,dist end
}
local time=0
GetTime=function() return time end
function Walk(i)
    time=time+1
    position.x = position.x + i/4200
    TerrainTick()
end
function TrailStats()
    local bridgeDot, miniBridgeDot, miniPins, worldPins=false,false,0,0
    for _,f in ipairs(TerrainFrames) do
        if f.visible and f.parent==canvas then
            if type(f.stop)=="table" then worldPins=worldPins+1
            elseif type(f.y)=="number" and f.y < 90 then bridgeDot=true end
        elseif f.visible and f.parent==Minimap then
            if type(f.stop)=="table" then miniPins=miniPins+1
            elseif type(f.x)=="number" and f.x < -35 then miniBridgeDot=true end
        end
    end
    return bridgeDot,miniBridgeDot,miniPins,worldPins
end
assert(loadfile(manifest[#manifest]))("QuestLoom", QL)
TerrainFrames[#TerrainFrames]:OnEvent("ADDON_LOADED","QuestLoom")
flush(Timers)
local bridgeStop=TerrainRoute[1]
assert(bridgeStop.terrainHint=="Mapped Hillsbrad bridge")
assert(TerrainDistance>1000 and bridgeStop.estimate.terrain=="Terrain-aware travel")
local longSeconds=bridgeStop.estimate.seconds
TerrainFrames[1]:OnUpdate(.2)
local bridgeDot, miniBridgeDot, miniPins, worldPins=TrailStats()
assert(bridgeDot and miniBridgeDot and miniPins==1 and worldPins==1)
Walk(8) Walk(8) Walk(8) Walk(8)
assert(QuestLoomDB.terrainPaths.zones[1424] and #QuestLoomDB.terrainPaths.zones[1424].order>0)
QuestLoomDB.options.terrainRouting=false
TerrainActions.terrainChanged()
assert(not TerrainRoute[1].terrainHint and TerrainRoute[1].estimate.seconds<longSeconds)
TerrainFrames[1]:OnUpdate(.2)
bridgeDot, miniBridgeDot, miniPins, worldPins=TrailStats()
assert(not bridgeDot and not miniBridgeDot and miniPins==1 and worldPins==1)
print("Verified installed-style route tick records ground, bridge bends appear on both maps without extra pins, and toggle restores direct ETA and trail")

local O=QL.MinimapOverlay
local player={mapID=1420,elevationMap=0,elevation=100,worldX=190,worldY=196,continentID=0}
local stop={mapID=1420,elevationMap=0,elevation=107,worldX=191,worldY=196,continentID=0,
    floorNumber=2,floorSite="tavern",floorHint="Upstairs in Gallows' End Tavern"}
local sign,tip=O.ElevationHint(stop,player)
assert(sign=="↑" and tip=="About 7 yd above you")
player.elevation=114
assert(O.ElevationHint(stop,player)=="↓")
player.elevation=107
assert(O.ElevationHint(stop,player)==nil)
player.elevationMap=1
assert(O.ElevationHint(stop,player)=="2F")
assert(O.ElevationHint({mapID=1420,elevationMap=0,elevation=115},player)==nil)
local secret={}
issecretvalue=function(value) return value==secret end
UnitPosition=function() return 30,40,secret,0 end
assert(O.UnitElevation("player")==nil)
UnitPosition=function() error("unavailable") end
assert(O.UnitElevation("player")==nil)
UnitPosition=function() return 30,40,-7,0 end
local z,space=O.UnitElevation("player")
assert(z==-7 and space==0)
issecretvalue=nil
local samples={}
player.elevationMap=0
O.RememberGiver(samples,"1:2129",player,107,0)
O.RememberGiver(samples,"1:2129",player,nil,nil)
stop.elevation=nil
O.ApplyGiverElevation(stop,samples,"1:2129")
assert(stop.elevation==107 and samples["1:2129"].measured)
local other={mapID=1420,worldX=270,worldY=196}
O.ApplyGiverElevation(other,samples,"1:2129")
assert(other.elevation==nil)
player.elevation=114
assert(O.DifferentFloors(stop,player) and not O.DifferentFloors(stop,{mapID=1420,elevationMap=1,elevation=100}))
assert(O.DifferentFloors(stop,{mapID=1420,floorSite="tavern",floorNumber=1}))
print("Verified vertical signals, same-level reset, 2D fallback, coordinate-space checks and persistent NPC heights")

local function get(fn,name)
    for i=1,80 do local key,value=debug.getupvalue(fn,i); if key==name then return value,i end end
    error("missing "..name)
end
local update=TerrainFrames[1].OnUpdate
local events=TerrainFrames[2]
local rebuild=get(events.OnEvent,"Rebuild")
local function vector(x,y) return {GetXY=function() return x,y end} end
C_Map.GetBestMapForUnit=function() return 1420 end
C_Map.GetPlayerMapPosition=function() return vector(.617,.522) end
C_Map.GetMapInfo=function(id) return id==1420 and {name="Tirisfal Glades",mapType=3} end
C_QuestLog.GetInfo=function() return {questID=5650,title="Garments of Darkness"} end
C_QuestLog.GetNumQuestLogEntries=function() return 1,1 end
C_QuestLog.GetNextWaypoint=function() return 1420,.6157,.5219 end
C_QuestLog.IsComplete=function() return true end
QuestLoomDB.options.minimapInterests=false
QuestLoomDB.options.partyQuestSort="xp"
WorldMapFrame.GetMapID=function() return 1420 end
UnitPosition=nil
rebuild()
assert(TerrainRoute[1].floorNumber==2 and TerrainRoute[1].questID==5650)
update(nil,.2)
local minimapMarker, worldMarker
for _,f in ipairs(TerrainFrames) do
    if f.visible and type(f.stop)=="table" and f.stop.questID==5650 then
        if f.parent==Minimap then minimapMarker=f else worldMarker=f end
    end
end
assert(minimapMarker and minimapMarker.elevationSymbol=="2F" and minimapMarker.elevationHint:find("Upstairs"))
assert(worldMarker and worldMarker.elevationLabel==false)
local playerZ=102
GetQuestID=function() return 5650 end
UnitGUID=function(unit) return unit=="npc" and "Creature-0-1-2-3-2129-0000" end
UnitPosition=function(unit) return 30,40,unit=="npc" and 109 or playerZ,0 end
local observe=get(events.OnEvent,"ObserveQuestGiver")
assert(observe("QUEST_PROGRESS"))
assert(QuestLoomDB.questGiverElevations["1:2129"].height==109)
rebuild()
update(nil,.2)
assert(minimapMarker.elevationSymbol=="↑" and minimapMarker.elevationHint=="About 7 yd above you")
playerZ=115
update(nil,.2)
assert(minimapMarker.elevationSymbol=="↓" and minimapMarker.elevationHint=="About 6 yd below you")
playerZ=109
update(nil,.2)
assert(minimapMarker.elevationHint==false)
O.Update({{questID=375,kind="pickup",mapID=1420,worldX=190,worldY=196,continentID=0,
    floorNumber=2,floorHint="Upstairs"}}, {mapID=1420,worldX=190,worldY=196,continentID=0},
    200,1,0,100,100,{}, {},nil,{})
local pin=get(O.Update,"pins")[1]
assert(pin and pin.visible and pin.elevationSymbol=="2F" and pin.point.questID==375)
print("Verified Garments of Darkness in Brill shows 2F before visiting, arrows update with player height, no world-map badge, and above/below interests render directly overhead")

-- Rear Guard Patrol has a game marker in Venomweb Vale and a historical
-- elite sighting much closer to the player. The sighting isn't a live target.
local oldX, oldY, gameX, gameY = .753, .5066, .841, .438
position.x, position.y = .754, .499
C_Map.GetPlayerMapPosition = function() return vector(position.x, position.y) end
C_Map.GetWorldPosFromMapPos = function(_, p)
    local x, y = p:GetXY()
    return 1, vector(-2800 * y, -4200 * x)
end
C_QuestLog.GetInfo = function() return { questID = 99156, title = "Rear Guard Patrol" } end
C_QuestLog.GetQuestsOnMap = function() return { { questID = 99156, x = gameX, y = gameY } } end
C_QuestLog.GetNextWaypoint = function() return nil end
C_QuestLog.GetQuestObjectives = function()
    return { { type = "item", text = "0/1 Riptear's Heart", numFulfilled = 0, numRequired = 1, finished = false } }
end
C_QuestLog.IsComplete = function() return false end
UnitFactionGroup = function() return "Horde" end
UnitLevel = function() return 13 end
LibQuestieDB = {
    RequireContract = function(version) return version == 4 end,
    flavor = { name = "Forever" },
    Support = { Get = function(key)
        if key == "ZoneDB" then return { private = { areaIdToUiMapId = "return { [85] = 1420 }" } } end
    end },
    Quest = { objectives = function() return { [3] = { { 1 } } } end, finishedBy = function() return {} end },
    Item = { name = function() return "Riptear's Heart" end, npcDrops = function() return { 1 } end,
        objectDrops = function() return {} end },
    Npc = {
        spawns = function() return { [85] = { { oldX * 100, oldY * 100 } } } end,
        friendlyToFaction = function() return "AH" end,
        name = function() return "Riptear" end,
        minLevel = UnitLevel, maxLevel = UnitLevel, rank = function() return 1 end,
    },
}
for _, sort in ipairs({ "xp", "route" }) do
    QuestLoomDB.options.partyQuestSort = sort
    rebuild()
    local first = assert(TerrainRoute[1])
    assert(first.questID == 99156 and first.x == gameX and first.y == gameY and not first.spawnPlan,
        "An old sighting must not override the game's elite objective waypoint")
    update(nil, .2)
    local onWorld, onMini
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.stop == first then
            if frame.parent == canvas then
                onWorld = frame.index == 1 and frame.x == 800 * gameX and frame.y == -540 * gameY
            elseif frame.parent == Minimap then
                onMini = frame.index == 1 and frame.x > 0 and frame.y > 0
            end
        end
    end
    assert(onWorld and onMini, "Both maps should point stop #1 toward Venomweb Vale")
end
C_QuestLog.GetInfo = function() return { questID = 99156, title = "Rear Guard Patrol", suggestedGroup = 2 } end
LibQuestieDB.Npc.rank = function() return 0 end
rebuild()
assert(TerrainRoute[1].x == gameX and not TerrainRoute[1].spawnPlan, "Group quests also keep a valid game waypoint")
LibQuestieDB.Npc.rank = function() return 1 end
C_QuestLog.GetQuestsOnMap = function() return {} end
rebuild()
assert(math.abs(TerrainRoute[1].x - oldX) < 1e-6 and TerrainRoute[1].targetLabel:find("Riptear"))
print("Verified Rear Guard Patrol follows the native elite objective on both maps, with a DB fallback for missing pins")
