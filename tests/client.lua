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
local canvasScale = 1
local canvas={GetWidth=function() return 800 end,GetHeight=function() return 540 end,
    GetScale=function() return canvasScale end}
WorldMapFrame={IsShown=function() return true end,GetMapID=function() return map end,GetCanvas=function() return canvas end}
Minimap={IsShown=function() return true end,GetZoom=function() return 0 end,
    GetWidth=function() return 200 end,GetHeight=function() return 200 end}
C_Minimap={GetViewRadius=function() return 850 end}
C_Texture={GetAtlasInfo=function(name)
    if name == "QuestTurnin" then return {width=10, height=20} end
    if name == "QuestNormal" then return {width=9, height=18} end
end}
GetCVar=function() return "0" end
GameTooltip={IsOwned=function() return false end}
CreateFrame=function(_,_,parent)
    local f=widget({parent=parent,
        SetScript=function(self,key,fn) self[key]=fn end,
        Show=function(self) self.visible=true end,Hide=function(self) self.visible=false end,
        SetPoint=function(self,_,_,_,x,y) self.x,self.y=x,y end,
        SetScale=function(self,scale) self.scale=scale end,
        GetParent=function(self) return self.parent end, SetParent=function(self,value) self.parent=value end,
        CreateTexture=function()
            return widget({SetShown=function(self, shown) self.visible=shown end,
                SetAtlas=function(self, name, nativeSize) self.atlas, self.nativeSize=name,nativeSize end,
                SetTexture=function(self, path) self.path=path end,
                SetSize=function(self, width, height) self.width,self.height=width,height end})
        end,
        CreateFontString=function()
            return widget({SetText=function(self, value) self.text=value end,
                GetFont=function() return "mock font" end,
                SetFont=function(self, _, height) self.height=height end,
                SetFontObject=function(self) self.height=nil end,
                SetTextColor=function(self, r, g, b) self.color={r,g,b} end,
                SetPoint=function(self, side, anchor, relative, x, y) self.point={side,anchor,relative,x,y} end})
        end})
    TerrainFrames[#TerrainFrames+1]=f
    return f
end
C_Timer.NewTicker=function(_,tick) TerrainTick=tick return {Cancel=none} end
local routedDistanceSq
QL.Tracker={
    Init=function(options, actions)
        options.partyQuestSort, options.minimapInterests="xp",false
        TerrainActions=actions
    end,
    SetRouteState=function(_,route,dist,_,_,routed)
        TerrainRoute,TerrainDistance,routedDistanceSq=route,dist,routed
    end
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
-- Numeric elevation doesn't depend on a quest ID or a known floor label.
local unlabelled = {mapID=1420,elevationMap=0,elevation=110}
player.elevationMap, player.elevation = 0, 100
assert(O.ElevationHint(unlabelled, player)=="↑")
player.elevation=120
assert(O.ElevationHint(unlabelled, player)=="↓")
player.elevation=110
assert(O.ElevationHint(unlabelled, player)==nil)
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

-- The game pin for A New Plague is 2D. The turn-in is in the cellar,
-- including on characters that have never talked to the Mountaineer.
C_QuestLog.GetInfo = function() return { questID = 492, title = "A New Plague" } end
C_QuestLog.GetNextWaypoint = function() return 1420, .619, .514 end
C_Map.GetPlayerMapPosition = function() return vector(.618, .515) end
GetQuestID = function() return 492 end
UnitGUID = function(unit) return unit == "npc" and "Creature-0-1-2-3-2211-0000" end
UnitPosition = nil
rebuild()
update(nil, .2)
assert(TerrainRoute[1].floorNumber == 0 and minimapMarker.elevationSymbol == "B")
assert(minimapMarker.elevationLabel.visible and minimapMarker.elevationHint:find("Cellar"))
assert(worldMarker.elevationLabel == false)

-- Interaction from the floor above can record the player's height even when
-- the NPC height is unreadable. This must not suppress the known cellar.
playerZ = 105
UnitPosition = function(unit) if unit == "player" then return 30, 40, playerZ, 0 end end
assert(observe("QUEST_PROGRESS"))
rebuild()
update(nil, .2)
assert(TerrainRoute[1].elevationEstimated and minimapMarker.elevationSymbol == "B")

UnitPosition = function(unit) return 30, 40, unit == "npc" and 96 or playerZ, 0 end
assert(observe("QUEST_PROGRESS"))
rebuild()
update(nil, .2)
assert(not TerrainRoute[1].elevationEstimated and minimapMarker.elevationSymbol == "↓")
assert(minimapMarker.elevationHint == "About 9 yd below you")
playerZ = 96
update(nil, .2)
assert(not minimapMarker.elevationLabel.visible)
print("Verified A New Plague shows the cellar before visiting, down when measured and below, and hides the badge on the same level")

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
    Enum = {},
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

C_QuestLog.GetInfo = function(index)
    if index == 1 then return { questID = 99156, title = "Rear Guard Patrol" } end
    return { questID = 99157, title = "Second quest" }
end
C_QuestLog.GetNumQuestLogEntries = function() return 2, 2 end
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 2 end
C_QuestLog.GetQuestsOnMap = function()
    return { { questID = 99156, x = gameX, y = gameY }, { questID = 99157, x = .80, y = .60 } }
end
LibQuestieDB.Npc.rank = function() return 0 end
LibQuestieDB.Quest.objectives = function(id) if id == 99156 then return { [3] = { { 1 } } } end end
LibQuestieDB.Quest.GetAll = function() return { "Sample step", { 99155 } } end
LibQuestieDB.Quest.name = function() return "Prior step" end
rebuild()
local uninspectedRoute, frameCount = TerrainRoute, #TerrainFrames
local inspected = TerrainActions.inspectQuest(99156)
assert(inspected.source:find("QuestieDB") and inspected.alternatives[1]:find("^Game marker"))
assert(inspected.prerequisites[1] == "Prior step")
assert(TerrainRoute == uninspectedRoute and #TerrainFrames == frameCount)
assert(math.sqrt(routedDistanceSq[99156]) < 30, "The numbered row uses the nearby routed objective")
TerrainActions.preferGameMarker(99156, true)
inspected = TerrainActions.inspectQuest(99156)
assert(QuestLoomDB.options.preferGameWaypoints[99156] and inspected.source == "Game quest marker")
assert(math.sqrt(routedDistanceSq[99156]) > 350, "The distance follows the game marker once it is the routed stop")
assert(inspected.alternatives[1]:find("historical QuestieDB sighting",1,true))
TerrainActions.preferGameMarker(99156, false)
assert(not QuestLoomDB.options.preferGameWaypoints[99156])
assert(TerrainActions.inspectQuest(99156).source:find("QuestieDB"))

QuestLoomDB.options.partyQuestSort = "log"
rebuild()
assert(TerrainRoute[1].questID == 99156)
TerrainActions.makeNext(99157, true)
assert(TerrainRoute[1].questID == 99157 and TerrainRoute[1].manualNext)
assert(QL.Router.StopReason(TerrainRoute[1], "log") == "Chosen as next stop")
rebuild()
assert(TerrainRoute[1].questID == 99157 and QuestLoomDB.options.partyQuestSort == "log")
TerrainActions.makeNext(99157, false)
assert(TerrainRoute[1].questID == 99156)
TerrainActions.makeNext(99157, true)
C_QuestLog.GetNumQuestLogEntries = function() return 1, 2 end
rebuild()
assert(not TerrainActions.inspectQuest(99157).manual and not TerrainActions.inspectQuest(99157).canMakeNext)
print("Verified quest inspection provenance and alternatives, marker preference and temporary next-stop override")

-- Reload just the optional-provider adapter between configurations to model a
-- fresh session. The combined configuration gives another addon its own frames
-- and guards its globals so an accidental dependency or settings access fails.
local dbFixture = LibQuestieDB
local function NoQuestieAccess() error("QuestLoom must not use Questie internals") end
local viewedMap, loadedPOI, contextWrites = 1420, 1420, 0
WorldMapFrame.GetMapID = function() return viewedMap end
C_QuestLog.GetMapForQuestPOIs = function() return loadedPOI end
C_QuestLog.SetMapForQuestPOIs = function(id) loadedPOI, contextWrites = id, contextWrites + 1 end
local function PinCount(parent, questID)
    local count = 0
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == parent and type(frame.stop) == "table"
            and frame.stop.questID == questID then count = count + 1 end
    end
    return count
end
for profile = 1, 3 do
    LibQuestieDB = profile > 1 and dbFixture or nil
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", QL)
    local worldPin, miniPin, tooltips
    if profile == 3 then
        rawset(_G, "Questie", setmetatable({}, { __index = NoQuestieAccess, __newindex = NoQuestieAccess }))
        rawset(_G, "QuestieLoader", setmetatable({}, { __index = NoQuestieAccess, __newindex = NoQuestieAccess }))
        worldPin, miniPin = CreateFrame("Frame", nil, canvas), CreateFrame("Frame", nil, Minimap)
        tooltips = 0
        for _, frame in ipairs({worldPin, miniPin}) do
            frame:SetScript("OnEnter", function() tooltips = tooltips + 1 end)
            frame:Show()
        end
    end
    local complete = false
    viewedMap, loadedPOI, contextWrites = 1420, 1420, 0
    C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return 1 end
    C_QuestLog.IsComplete = function() return complete end
    C_QuestLog.GetQuestsOnMap = function(id)
        assert(id == 1420)
        return { { questID = 99156, x = gameX, y = gameY } }
    end
    C_QuestLog.GetNextWaypoint = function() if complete then return 1420, .68, .49 end end
    QuestLoomDB.options.partyQuestSort = "route"
    rebuild()
    update(nil, .2)
    assert(TerrainRoute[1].kind == "objective")
    assert(TerrainRoute[1].locationSource:find(profile > 1 and "QuestieDB" or "Game quest marker", 1, true))
    assert(PinCount(canvas, 99156) == 1 and PinCount(Minimap, 99156) == 1)
    viewedMap, loadedPOI = 1413, 1413
    complete = true
    events:OnEvent("QUEST_LOG_UPDATE")
    flush(Timers)
    update(nil, .2)
    assert(loadedPOI == 1413 and contextWrites == 0, "A route rebuild must not reset the viewed map's POI context")
    assert(TerrainRoute[1].kind == "turnIn" and TerrainRoute[1].x == .68)
    assert(PinCount(canvas, 99156) == 0 and PinCount(Minimap, 99156) == 1)
    viewedMap, loadedPOI = 1420, 1420
    update(nil, .2)
    assert(PinCount(canvas, 99156) == 1 and PinCount(Minimap, 99156) == 1)
    if worldPin then
        assert(worldPin.visible and miniPin.visible)
        worldPin.OnEnter()
        miniPin.OnEnter()
        assert(tooltips == 2, "The other addon's pins retain their hover handlers")
    end
end
print("Mocked all three addon configurations: route updates and both overlays coexist without changing other pins or POI context")

-- Proving Allegiance shows only its later combat objective in the game log.
-- The repeatable candle interaction is a required stop, not a new side quest.
LibQuestieDB = nil
assert(loadfile("QuestieLocations.lua"))("QuestLoom", QL)
local candles, defeated = 0, false
C_Item = { GetItemCount = function(id, includeBank)
    assert(id == 3080 and includeBank == false)
    return candles
end }
position.x, position.y = .682, .420
C_QuestLog.GetInfo = function() return { questID = 409, title = "Proving Allegiance" } end
C_QuestLog.GetQuestsOnMap = function() return { { questID = 409, x = .667, y = .450 } } end
C_QuestLog.GetNextWaypoint = function() if defeated then return 1420, .682, .42 end end
C_QuestLog.IsComplete = function() return defeated end
QuestLoomDB.options.partyQuestSort = "distance"
rebuild()
assert(TerrainRoute[1].x == .682 and TerrainRoute[1].label == "Pick up Candle of Beckoning")
assert(TerrainActions.inspectQuest(409).alternatives[1]:find("^Game marker"))
update(nil, .2)
local candlePin
for _, frame in ipairs(TerrainFrames) do
    if frame.visible and frame.parent == Minimap and frame.stop == TerrainRoute[1] then candlePin = frame end
end
assert(candlePin and candlePin.number.text == "1+" and candlePin.x >= 25, "Keep the label clear of a native marker at the crate")
assert(candlePin.itemFill.visible and candlePin.itemBorder.visible and not candlePin.texture.visible)
position.y = .470
update(nil, .2)
assert(candlePin.x >= 25 and candlePin.y > 0, "Offset the badge even when the objective isn't under the player")
local trailDots = 0
for _, frame in ipairs(TerrainFrames) do
    if frame.visible and frame.parent == Minimap and type(frame.stop) ~= "table" and type(frame.y) == "number" then
        assert(math.abs(frame.x) < .001, "The trail remains aimed at the crate, not shifted toward the badge")
        trailDots = trailDots + 1
    end
end
assert(trailDots > 0)
local edgeX, edgeY = O.ItemBadgePosition(87, 0, 100, 100, 28, 18)
assert(edgeX < 87 and edgeY == 0 and edgeX + 14 < 97)
local topX, topY = O.ItemBadgePosition(0, 89, 100, 100, 28, 18)
assert(topX == 0 and topY < 89 and topY + 9 < 97)
position.y = .420
TerrainActions.preferGameMarker(409, true)
assert(TerrainRoute[1].x == .667 and not TerrainRoute[1].fieldStep)
update(nil, .2)
assert(not candlePin.itemFill.visible and not candlePin.itemBorder.visible and candlePin.texture.visible)
TerrainActions.preferGameMarker(409, false)
assert(TerrainRoute[1].fieldStep.collect)
candles = 1
events:OnEvent("BAG_UPDATE_DELAYED")
flush(Timers)
assert(TerrainRoute[1].x == .666 and TerrainRoute[1].label == "Use Candle of Beckoning")
candles = 0
events:OnEvent("QUEST_TURNED_IN", 410)
flush(Timers)
assert(TerrainRoute[1].x == .667 and not TerrainRoute[1].fieldStep, "Don't send the player back after summoning")
defeated = true
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].kind == "turnIn" and not TerrainRoute[1].fieldStep)
print("Verified the off-center item badge, true trail target, small-rim placement, bag update, and summoning grace")

-- Simulate the Tirisfal → Undercity → Silverpine route. The client's inverse
-- can omit off-canvas points, even when their connecting leg crosses the map.
local mapBounds = {
    [1420] = { 0, 0, 1000, 1000, 1 },
    [1458] = { 600, 300, 400, 400, 1 },
    [1421] = { 1100, 0, 1000, 1000, 1 },
    [91001] = { 900, 400, 150, 200, 1 }, -- Route crosses this map with no stops.
    [91002] = { 900, 700, 150, 200, 1 }, -- Same continent but route misses the map.
    [91003] = { 900, 400, 150, 200, 2 }, -- Same numerical bounds, different continent.
}
C_Map.GetWorldPosFromMapPos = function(id, p)
    local bounds = mapBounds[id]
    if not bounds then return end
    local x, y = p:GetXY()
    return bounds[5], vector(bounds[2] + y * bounds[4], 4000 - bounds[1] - x * bounds[3])
end
C_Map.GetMapPosFromWorldPos = function(continent, p, id)
    local bounds = mapBounds[id]
    if not bounds or bounds[5] ~= continent then return end
    local wx, wy = p:GetXY()
    local x, y = (4000 - wy - bounds[1]) / bounds[3], (wx - bounds[2]) / bounds[4]
    if x >= 0 and x <= 1 and y >= 0 and y <= 1 then return id, vector(x, y) end
end
local waypoints = {
    { 1420, .45, .50 }, { 1458, .70, .50 }, { 1421, .42, .50 }, { 1420, .40, .32 },
}
position.x, position.y = .30, .50
C_QuestLog.GetInfo = function(index) return { questID = 92000 + index, title = "Quest " .. index } end
C_QuestLog.GetQuestsOnMap = function() return {} end
C_QuestLog.GetNumQuestLogEntries = function() return #waypoints, #waypoints end
C_QuestLog.GetNextWaypoint = function(id) return unpack(waypoints[id - 92000]) end
C_QuestLog.IsComplete = function(id) return id == 92002 or id == 92003 end
QuestLoomDB.options.partyQuestSort = "log"
QuestLoomDB.options.gatheringDetours = false
QuestLoomDB.options.terrainRouting = false
QuestLoomDB.options.routeTrailLegs = 2
rebuild()
assert(#TerrainRoute == 4 and TerrainRoute[2].questID == 92002 and TerrainRoute[3].questID == 92003)

local function WorldTrailOn(id)
    viewedMap = id
    update(nil, .2)
    local dots, pins = {}, {}
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == canvas then
            if type(frame.stop) == "table" then
                pins[frame.index] = frame
            elseif type(frame.x) == "number" then
                assert(math.abs(frame.x) <= 400 and math.abs(frame.y) <= 270, "No dots beyond the canvas")
                dots[#dots + 1] = frame
            end
        end
    end
    return dots, pins
end
local cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots > 0, "The second leg must enter the city map from the earlier outdoor stop")
assert(cityPins[2] and not cityPins[1] and not cityPins[3])
local cityPin = cityPins[2]
assert(cityPin.worldQuestIcon.visible and cityPin.worldQuestIcon.atlas == "QuestTurnin" and not cityPin.worldQuestIcon.nativeSize)
assert(cityPin.worldQuestIcon.height == 16 and cityPin.worldQuestIcon.width == 8)
assert(not cityPin.texture.visible and cityPin.number.text == "2" and cityPin.number.height == 14)
assert(cityPin.number.color[2] == .82 and cityPin.number.point[2] == cityPin.worldQuestIcon
    and cityPin.number.point[3] == "RIGHT", "The yellow route number should sit outside the stock question mark")
local cityMinimapPin
for _, frame in ipairs(TerrainFrames) do
    if frame.visible and frame.parent == Minimap and frame.stop == TerrainRoute[2] then cityMinimapPin = frame end
end
assert(cityMinimapPin and not cityMinimapPin.worldQuestIcon and cityMinimapPin.number.color[2] == .82)
assert(cityMinimapPin.number.text == "2" and math.abs(cityMinimapPin.number.point[5]) == 15,
    "On the minimap only the number moves clear of the game's icon")
local miniCityX, miniCityY = cityMinimapPin.x, cityMinimapPin.y
for _, dot in ipairs(cityDots) do
    assert(dot.x > -400 and dot.x < 160 and math.abs(dot.y) < .001, "Trail aims at the actual hand-in")
end
local cityX, cityY = cityPin.x, cityPin.y
for _, zoom in ipairs({ 3, .75, 1 }) do
    canvasScale = zoom
    WorldTrailOn(1458)
    assert(math.abs(cityPin.scale * zoom - 1) < .001, "The map zoom must not enlarge or shrink the marker")
    assert(math.abs(cityPin.x * cityPin.scale - cityX) < .001 and math.abs(cityPin.y * cityPin.scale - cityY) < .001,
        "Inverse scaling must not move the pin away from the trail endpoint")
end
position.x, position.y = .88, .20
C_Minimap.GetViewRadius = function() return 350 end
update(nil, .2)
assert(cityMinimapPin.y > 80 and cityMinimapPin.number.point[5] == -15,
    "Keep the number on the inside of the minimap near its rim")
position.x, position.y = .30, .50
C_Minimap.GetViewRadius = function() return 850 end
local forestDots, forestPins = WorldTrailOn(1421)
assert(#forestDots == 0 and forestPins[3], "A two-leg limit still ends at stop 2, regardless of map")
QuestLoomDB.options.routeTrailLegs = "all"
forestDots, forestPins = WorldTrailOn(1421)
assert(#forestDots > 0 and forestPins[3] and not forestPins[2] and not forestPins[4])
local crossingDots, crossingPins = WorldTrailOn(91001)
assert(#crossingDots > 0 and next(crossingPins) == nil, "A visible crossing doesn't need any in-zone endpoints")
assert(crossingDots[1].x < -350 and crossingDots[16].x > 350, "Clip both ends at the map edges")
assert(#WorldTrailOn(91002) == 0 and #WorldTrailOn(91003) == 0)
QuestLoomDB.options.routeTrailLegs = 0
cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots == 0 and cityPins[2], "No trail doesn't hide numbered pins")
C_QuestLog.IsComplete = function() return false end
rebuild()
cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots == 0 and cityPins[2] and not cityPins[2].worldQuestIcon.visible and cityPins[2].number.text == "2",
    "Reused markers must not keep a stale turn-in icon")
assert(cityPin.texture.visible and cityPin.number.color[2] == 1 and cityPin.number.point[1] == "CENTER")
assert(cityMinimapPin.x == miniCityX and cityMinimapPin.y == miniCityY and cityMinimapPin.number.point[5] == -1
    and cityMinimapPin.number.color[2] == 1, "Offset the label without shifting the waypoint")
print("Verified world trails entering city and zone maps, crossing with neither endpoint visible, and honoring the leg limit")

C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
C_QuestLog.IsOnQuest = function() return false end
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
QuestLoomDB.options.partyQuestSort = "route"
GetQuestID = function() return 92010 end
GetTitleText = function() return "Available quest" end
events:OnEvent("QUEST_DETAIL")
flush(Timers)
assert(TerrainRoute[1].kind == "pickup")
local _, pickupPins = WorldTrailOn(1420)
local offeredPin = pickupPins[1]
assert(offeredPin.worldQuestIcon.atlas == "QuestNormal" and offeredPin.number.text == "1")
C_Texture = nil
-- Switching through another style forces the renderer to pick its fallback.
QuestLoomDB.options.partyQuestSort = "log"
C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
rebuild()
WorldTrailOn(1420)
QuestLoomDB.options.partyQuestSort = "route"
C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
rebuild()
WorldTrailOn(1420)
assert(offeredPin.worldQuestIcon.path == "Interface\\GossipFrame\\AvailableQuestIcon"
    and offeredPin.worldQuestIcon.height == 16 and offeredPin.number.height == 14)
print("Verified compact world-map symbols at different zoom levels, stock texture fallback and minimap label offset")

-- A nearby offer and an untouched objective are tempting detours, but the
-- Completionist toggle should finish work in the log without replacing Sort.
local completionLog = { 92101, 92102, 92103, 92104 }
local completionX = { [92101] = .34, [92102] = .62, [92103] = .54, [92104] = .87 }
local ready = { [92104] = true }
C_QuestLog.GetNumQuestLogEntries = function() return #completionLog, #completionLog end
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end
C_QuestLog.GetInfo = function(index)
    return { questID = completionLog[index], title = "Quest " .. index }
end
C_QuestLog.GetNextWaypoint = function(id) return 1420, completionX[id], .50 end
C_QuestLog.IsComplete = function(id) return ready[id] == true end
C_QuestLog.GetQuestObjectives = function(id)
    if id == 92102 then return { { type = "event", finished = true }, { type = "event", finished = false } } end
    return { { type = "monster", numFulfilled = id == 92103 and 2 or 0, numRequired = 10 } }
end
local oldDetours, detourCalls = QL.Gathering.AddDetours, 0
QL.Gathering.AddDetours = function(...)
    detourCalls = detourCalls + 1
    return oldDetours(...)
end
QuestLoomDB.options.gatheringDetours = true
QuestLoomDB.options.partyQuestSort = "distance"
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92101 and detourCalls == 1)
QuestLoomDB.options.completionist = true
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92104 and TerrainRoute[2].questID == 92103
    and TerrainRoute[3].questID == 92102 and TerrainRoute[4].questID == 92101 and detourCalls == 1)
assert(TerrainActions.inspectQuest(92104).reason == "Completionist · Ready to turn in")
QuestLoomDB.options.partyQuestSort = "log"
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92104 and TerrainRoute[2].questID == 92102
    and TerrainRoute[3].questID == 92103, "Changing Sort changes the order within a completion tier")
TerrainActions.makeNext(92101, true)
assert(TerrainRoute[1].questID == 92101 and TerrainRoute[1].manualNext)
TerrainActions.makeNext(92101, false)
assert(TerrainRoute[1].questID == 92104)

for _, sort in ipairs({ "xp", "route" }) do
    QuestLoomDB.options.partyQuestSort = sort
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 4 and TerrainRoute[1].questID == 92104 and TerrainRoute[4].questID == 92101)
    assert(not TerrainRoute[1].xpQuick and not TerrainRoute[1].xpBatch and detourCalls == 1,
        "Completionist keeps discovery, XP batches and gathering from displacing active work")
end
table.remove(completionLog, 4)
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].completionStarted and TerrainRoute[1].questID ~= 92101)
ready[92102] = true
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].questID == 92102 and TerrainRoute[1].kind == "turnIn")
QuestLoomDB.options.partyQuestSort = "log"
QuestLoomDB.options.completionist = false
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92101 and detourCalls == 2, "Turning Completionist off immediately restores Sort")
QuestLoomDB.options.partyQuestSort = "route"
QuestLoomDB.options.completionist = true
completionLog = {}
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].questID == 92010 and TerrainRoute[1].kind == "pickup",
    "Once there are no active waypoints the normal pickup behavior resumes")
print("Verified Completionist tiers, sort tiebreaks, manual next, progress updates, deferred detours and normal discovery fallback")

-- Recreate the two ready hand-ins across different zones, with the higher
-- XP/min hand-in a little closer but near two quest offers.
mapBounds[1421] = { 800, 0, 1000, 1000, 1 }
completionLog = { 92104, 92102 }
completionX[92104], completionX[92102] = .05, .91
GetQuestLogRewardXP = function(id) return id == 92104 and 625 or 460 end
C_QuestLog.GetNextWaypoint = function(id)
    return id == 92104 and 1421 or 1420, completionX[id], .50
end
C_QuestLog.IsOnQuest = function(id) return id == 92010 or id == 92303 end
local secondOffer = false
local scannedRemote = false
QL.QuestieLocations.VisitPickupPoints = function(mapID, canInclude, _, visit)
    if mapID ~= 1421 then return end
    scannedRemote = true
    assert(not canInclude(92303, false), "An accepted quest cannot inflate hub counts")
    if canInclude(92301, false) then
        visit(92301, { mapID = mapID, x = .06, y = .49 })
        visit(92301, { mapID = mapID, x = .06, y = .51 })
    end
    if canInclude(92302, false) then
        visit(92302, { mapID = mapID, x = .52, y = .42 })
        if secondOffer then visit(92302, { mapID = mapID, x = .08, y = .50 }) end
    end
end
QuestLoomDB.options.minimapInterests = false
QuestLoomDB.options.partyQuestSort = "xp"
TerrainActions.sortChanged()
assert(scannedRemote and TerrainRoute[1].questID == 92104 and not TerrainRoute[1].completionHub,
    "Duplicate sightings and distant offers aren't a hub")
secondOffer = true
TerrainActions.sortChanged()
assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92102 and TerrainRoute[2].questID == 92104)
assert(TerrainRoute[2].estimate.rate > TerrainRoute[1].estimate.rate and TerrainRoute[2].completionHub.possible == 2)
assert(TerrainActions.inspectQuest(92102).reason == "Finish this before the pickup hub")
TerrainActions.makeNext(92104, true)
assert(TerrainRoute[1].questID == 92104 and TerrainRoute[1].manualNext)
TerrainActions.makeNext(92104, false)
secondOffer = false
local playerMap = C_Map.GetBestMapForUnit
C_Map.GetBestMapForUnit = function() return 1421 end
position.x, position.y = .05, .50
GetQuestID = function() return 92304 end
events:OnEvent("QUEST_DETAIL")
C_Map.GetBestMapForUnit = playerMap
position.x, position.y = .30, .50
flush(Timers)
local evidence = TerrainRoute[2].completionHub
assert(TerrainRoute[1].questID == 92102 and evidence.confirmed == 1 and evidence.possible == 1)
position.x = .84
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92104 and not TerrainRoute[2].completionBeforeHub, "Don't leave a hand-in already in reach")
position.x = .30
completionX[92102] = .96
C_QuestLog.GetNextWaypoint = function(id)
    if id == 92102 then return 1420, completionX[id], .99 end
    return 1421, completionX[id], .50
end
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92104, "Don't make a large detour just to put a hub last")
C_QuestLog.GetNextWaypoint = function(id) return id == 92104 and 1421 or 1420, completionX[id], .50 end
QuestLoomDB.options.completionist = false
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92104 and not TerrainRoute[1].completionHub,
    "Turning Completionist off restores ordinary XP ordering")
print("Verified Completionist clears comparable isolated hand-ins before remote pickup hubs without routing those offers")

-- Approximate the screenshot geometry at zone scale: Bandarion Keep in
-- northwest Tirisfal, Shadowvale west of it, and the hub well to the south.
mapBounds[1420] = { 0, 0, 4500, 3000, 1 }
mapBounds[1421] = { 1052.4, 2090, 4400, 2600, 1 }
completionLog = { 92102, 92104, 92101 }
position.x, position.y = .47, .595
local objectiveX, objectiveY, suggestedGroup = .086, .595, nil
C_QuestLog.GetNextWaypoint = function(id)
    if id == 92102 then return 1420, .22, .448 end
    if id == 92104 then return 1421, .06, .45 end
    return 1420, objectiveX, objectiveY
end
C_QuestLog.GetInfo = function(index)
    local id = completionLog[index]
    return { questID = id, title = "Quest " .. index, suggestedGroup = id == 92101 and suggestedGroup or nil }
end
QL.QuestieLocations.VisitPickupPoints = function(mapID, canInclude, _, visit)
    if mapID ~= 1421 then return end
    if canInclude(92301, false) then visit(92301, { mapID = mapID, x = .06, y = .45 }) end
    if canInclude(92302, false) then visit(92302, { mapID = mapID, x = .07, y = .45 }) end
end
QuestLoomDB.options.completionist = true
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92102 and TerrainRoute[2].questID == 92101 and TerrainRoute[3].questID == 92104,
    "Clear the local objective after the nearby hand-in, before a trip out to the hub")
assert(TerrainRoute[2].completionBeforeHub == TerrainRoute[3].completionHub and #TerrainRoute == 3)
suggestedGroup = 3
TerrainActions.sortChanged()
assert(TerrainRoute[2].questID == 92104, "Don't promote a group objective as a quick local stop")
suggestedGroup, objectiveY = nil, .085
TerrainActions.sortChanged()
assert(TerrainRoute[2].questID == 92104, "Don't promote a local objective that needs a large detour")
objectiveY = .595
table.remove(completionLog, 1)
position.x, position.y = .22, .448
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92101 and TerrainRoute[2].questID == 92104,
    "Keep the local objective first after finishing the original nearby hand-in")
assert(TerrainActions.inspectQuest(92101).reason == "Clear this objective before leaving")
print("Verified Completionist local objective before leaving for a cross-zone hub, including after the first hand-in")
