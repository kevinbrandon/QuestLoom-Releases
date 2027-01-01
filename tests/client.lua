-- Load the real addon in manifest order. The core route test substitutes a
-- tracker adapter; tracker.lua exercises the actual UI callbacks separately.
local QL, manifest = {}, {}
local profilingClock = 0
GetTimePreciseSec = function()
    profilingClock = profilingClock + .001
    return profilingClock
end
for row in io.lines("QuestLoom.toc") do
    local filename = row:match("^([%w_]+%.lua)$")
    if filename then manifest[#manifest+1] = filename end
end
assert(manifest[#manifest] == "QuestLoom.lua")
for i=1,#manifest-1 do assert(loadfile(manifest[i]))("QuestLoom", QL) end
assert(not rawget(_G, "QuestLoomRouter"), "the router must use the addon namespace, not _G")
do
    local storage, account = QL.CharacterStorage, {}
    local main = { options = {
        partyQuestSort = "xp", gatheringPins = false, questDifficulty = "yellow",
        windowPositions = { bank = { x = 123 } }, trackerSavedThemes = { dusk = { name = "Dusk" } },
        guildFinderGuild = "Main guild", guildProfiles = { main = {} },
        customRoute = { first = 1 }, objectiveZones = { [547] = 1424 }, preferGameWaypoints = {},
    } }
    local alt = { options = {
        partyQuestSort = "route", gatheringPins = true, questDifficulty = "green",
        trackerSavedThemes = { dusk = { name = "Alt dusk" }, dawn = { name = "Dawn" } },
        guildFinderGuild = "Alt guild", routePaused = true,
    } }
    local function login(character)
        -- SavedVariables persist the table entries without their metatable.
        if character.options then setmetatable(character.options, nil) end
        storage.Init(account)
        storage.BindOptions(character)
        return character.options
    end
    local a = login(main)
    assert(account.options.partyQuestSort == "xp" and rawget(a, "partyQuestSort") == nil)
    assert(not account.options.guildProfiles and not account.options.customRoute and not account.options.objectiveZones)
    a.questDifficulty, a.trackerQuestPadding = nil, 0
    local b = login(alt)
    assert(b.partyQuestSort == "xp" and b.gatheringPins == false and b.questDifficulty == nil and b.trackerQuestPadding == 0)
    assert(b.trackerSavedThemes.dusk.name == "Dusk" and b.trackerSavedThemes.dawn.name == "Dawn")
    assert(b.guildFinderGuild == "Alt guild" and not b.guildProfiles and not b.customRoute and not b.objectiveZones)
    b.customRoute, b.guildFinderBattleTag = { second = 1 }, true
    b.windowPositions.bank.x, b.partyQuestSort = 456, "distance"
    b.trackerSavedThemes.dawn = nil
    a = login(main)
    assert(a.partyQuestSort == "distance" and a.windowPositions.bank.x == 456)
    assert(a.customRoute.first == 1 and a.guildProfiles.main and not a.guildFinderBattleTag and not a.routePaused)
    assert(login(alt).trackerSavedThemes.dawn == nil and not account.options.guildFinderBattleTag)
    local fresh = login({})
    assert(fresh.trackerQuestPadding == 0 and fresh.gatheringPins == false and not fresh.guildFinderGuild)
    assert(fresh.trackerMapStops == 2 and account.options.trackerMapStops == nil)

    fresh.autoNarrateQuests, fresh.narrationYards = true, 100
    a = login(main)
    storage.ToggleOverride("narration")
    assert(storage.Overridden("narration") and a.autoNarrateQuests and a.narrationYards == 100)
    a.autoNarrateQuests, a.narrationYards = false, 25
    storage.ToggleOverride("dialogs")
    a.autoAcceptQuests = true
    b = login(alt)
    assert(not storage.Overridden("narration") and b.autoNarrateQuests and b.narrationYards == 100)
    assert(not b.autoAcceptQuests)
    b.narrationYards = 200
    a = login(main)
    assert(not a.autoNarrateQuests and a.narrationYards == 25 and a.autoAcceptQuests)
    storage.ToggleOverride("narration")
    assert(a.autoNarrateQuests and a.narrationYards == 200 and not main.settingOverrides.narration)
    storage.ToggleOverride("dialogs")
    assert(not a.autoAcceptQuests)

    -- Upgrade two existing characters, logging into the second only after
    -- changing the first character's slider. The old limit must be stable.
    account = {options = {trackerMapStops = "all", trailOpacity = 65}}
    main, alt = {options = {}}, {options = {}}
    a = login(main)
    assert(rawget(a, "trackerMapStops") == "all" and account.options.trackerMapStops == nil)
    a.trackerMapStops, a.trailOpacity, a.partyStopLimit = 0, 45, 19
    b = login(alt)
    assert(rawget(b, "trackerMapStops") == "all" and b.trailOpacity == 45)
    assert(b.partyStopLimit == nil and login(main).partyStopLimit == 19)
    b.trackerMapStops = 3
    assert(login(main).trackerMapStops == 0 and login(alt).trackerMapStops == 3)
    assert(login({}).trackerMapStops == 2 and account.options.trackerMapStops == nil)
    assert(login({options={routeTrailLegs=1}}).trackerMapStops == 1)
    assert(login({options={trackerMapStops=4}}).trackerMapStops == 4)
    account = {options = {routeTrailLegs = 0}}
    assert(login({options={}}).trackerMapStops == 0 and account.options.routeTrailLegs == nil)
end
C_Map, C_QuestLog, C_Timer = {}, {}, {}
local taxiHooks = {}
_G.TakeTaxiNode = function() error("The addon must never board a taxi") end
_G.TaxiRequestEarlyLanding = function() error("The addon must never end a taxi trip") end
hooksecurefunc = function(name, fn) taxiHooks[name] = fn end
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
QuestLoomDB={options={gatheringTypes={herb=true, ore=true, fish=true}}}
SlashCmdList={}
local Timers = {}
C_Timer.After=function(_, callback) Timers[#Timers+1]=callback end
local none=function() end
local function widget(properties) return setmetatable(properties,{__index=function() return none end}) end
function _G.SetPortraitTextureFromCreatureDisplayID(texture, id) texture:SetTexture("display-" .. id) end
TerrainFrames={}
local canvasScale = 1
local canvas={GetWidth=function() return 800 end,GetHeight=function() return 540 end,
    GetLeft=function() return 100 end,GetTop=function() return 700 end,
    GetEffectiveScale=function() return .8 * canvasScale end,
    GetScale=function() return canvasScale end, GetFrameLevel=function() return 10 end}
WorldMapFrame={IsShown=function() return true end,GetMapID=function() return map end,GetCanvas=function() return canvas end}
local mapLayers = {GetFrameLevelStart=function(_, name)
    if name == "PIN_FRAME_LEVEL_MAP_HIGHLIGHT" then return 2008 end
    if name == "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST" then return 2766 end
    error("Unexpected map layer " .. name)
end}
WorldMapFrame.GetPinFrameLevelsManager=function() return mapLayers end
Minimap={IsShown=function() return true end,GetZoom=function() return 0 end,
    GetWidth=function() return 200 end,GetHeight=function() return 200 end}
C_Minimap={GetViewRadius=function() return 850 end}
C_Texture={GetAtlasInfo=function(name)
    if name == "QuestTurnin" then return {width=10, height=20} end
    if name == "QuestNormal" then return {width=9, height=18} end
    if name == "Quest-In-Progress-Icon-yellow" then return {width=14, height=4} end
    if name == "UI-QuestPoi-QuestNumber" then return {width=18, height=18} end
end}
GetCVar=function() return "0" end
GameTooltip={IsOwned=function() return false end}
CreateFrame=function(kind,_,parent)
    local f=widget({parent=parent, registered={}, frameKind=kind, line=false,
        RegisterForClicks=function(self, ...) self.clicks={...} end,
        RegisterForDrag=function(self, ...) self.dragButtons={...} end,
        CreateLine=function() return widget({
            SetStartPoint=function(self, _, _, x, y) self.x1, self.y1 = x, y end,
            SetEndPoint=function(self, _, _, x, y) self.x2, self.y2 = x, y end,
            Show=function(self) self.visible=true end, Hide=function(self) self.visible=false end,
        }) end,
        SetClampedToScreen=function(self, enabled) self.clamped=enabled end,
        SetClampRectInsets=function(self, l, r, t, b) self.insets={l,r,t,b} end,
        EnableMouse=function(self, enabled) self.mouse=enabled end,
        EnableMouseMotion=function(self, enabled) self.motion=enabled end,
        RegisterEvent=function(self, event) self.registered[event]=true end,
        SetScript=function(self,key,fn) self[key]=fn end,
        Show=function(self) self.visible=true end,
        Hide=function(self)
            if self.visible and rawget(self, "OnHide") then self:OnHide() end
            self.visible=false
        end,
        SetPoint=function(self,point,relative,relativePoint,x,y)
            self.x,self.y,self.anchor,self.relative = x,y,point,relative
            self.relativePoint = relativePoint
        end,
        SetScale=function(self,scale) self.scale=scale end,
        SetFrameLevel=function(self,level) self.level=level end,
        GetFrameLevel=function(self) return rawget(self,"level") or 1 end,
        SetFrameStrata=function(self,strata) self.strata=strata end,
        SetSize=function(self,w,h) self.width,self.height=w,h end,
        GetWidth=function(self) return rawget(self,"width") or 0 end,
        GetHeight=function(self) return rawget(self,"height") or 0 end,
        SetAlpha=function(self,alpha) self.alpha=alpha end,
        GetParent=function(self) return self.parent end, SetParent=function(self,value) self.parent=value end,
        CreateTexture=function()
            return widget({SetShown=function(self, shown) self.visible=shown end,
                Show=function(self) self.visible=true end, Hide=function(self) self.visible=false end,
                SetVertexColor=function(self, r, g, b) self.tint={r,g,b} end,
                SetAtlas=function(self, name, nativeSize) self.atlas, self.nativeSize=name,nativeSize end,
                SetTexture=function(self, path) self.path=path end,
                SetAlpha=function(self, alpha) self.alpha=alpha end,
                SetSize=function(self, width, height) self.width,self.height=width,height end})
        end,
        CreateFontString=function()
            return widget({SetText=function(self, value) self.text=value end,
                SetAlpha=function(self, alpha) self.alpha=alpha end,
                GetFont=function() return "mock font" end,
                GetStringWidth=function(self) return #self.text * 7 end,
                SetFont=function(self, _, height, flags) self.height,self.flags=height,flags end,
                SetFontObject=function(self) self.height=nil end,
                SetTextColor=function(self, r, g, b) self.color={r,g,b} end,
                SetPoint=function(self, side, anchor, relative, x, y) self.point={side,anchor,relative,x,y} end})
        end})
    if parent == canvas and (kind == "Frame" or kind == "Button") then
        setmetatable(f, {__index=function(_, key) if key:match("^[A-Z]") then return none end end})
    end
    if kind == "PlayerModel" then
        function f:SetAllPoints(target) self.cover = target end
        function f:EnableMouse(enabled) self.mouseEnabled = enabled end
        function f:SetUnit(unit) self.unit = unit end
        function f:ClearModel() self.unit, self.creature = false, false end
        function f:SetCreature(id) self.creature = id end
        function f:GetModelFileID() return rawget(self, "unit") and 98765 or self.creature + 100 end
        function f:GetDisplayInfo() return self.creature + 200 end
        function f:SetPortraitZoom(zoom) self.zoom = zoom end
    elseif kind == "QuestPOIFrame" then
        function f:SetFillTexture(path) self.fillPath = path end
        function f:SetFillAlpha(value) self.fillOpacity = value end
        function f:SetBorderAlpha(value) self.borderOpacity = value end
        function f:SetMapID(id) self.areaMap = id end
        function f:DrawNone() self.areaQuest = nil end
        function f:DrawBlob(id, draw) if draw then self.areaQuest = id end end
        function f:UpdateMouseOverTooltip(x, y)
            if QL.areaHit then return QL.areaHit(self.areaMap, self.areaQuest, x, y) end
        end
    end
    TerrainFrames[#TerrainFrames+1]=f
    return f
end
C_Timer.NewTicker=function(_,tick) TerrainTick=tick return {Cancel=none} end
local routedDistanceSq, hearthHint, objectiveProximity
QL.Tracker={
    AddStopEntries=QL.Tracker.AddStopEntries,
    ExpandedQuests=function() return QL.Tracker.expanded end,
    PartySettingsChanged=none,
    RefreshGearWaypoints=none,
    RefreshBooks=none,
    PartyAreas=none,
    Init=function(options, actions)
        options.partyQuestSort, options.minimapInterests="xp",false
        TerrainActions=actions
    end,
    SetRouteState=function(_,route,dist,_,_,routed,travel,proximity)
        TerrainRoute,TerrainDistance,routedDistanceSq=route,dist,routed
        objectiveProximity = proximity
        hearthHint = travel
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
            elseif type(f.color)=="table" and f.y < 90 then bridgeDot=true end
        elseif f.visible and f.parent==Minimap then
            if type(f.stop)=="table" then miniPins=miniPins+1
            elseif type(f.x)=="number" and f.x < -35 then miniBridgeDot=true end
        end
    end
    return bridgeDot,miniBridgeDot,miniPins,worldPins
end
assert(loadfile(manifest[#manifest]))("QuestLoom", QL)
local inventoryChanged
do
    local init = QL.QuestItems.Init
    QL.QuestItems.Init = function(storage, callback)
        inventoryChanged = callback
        init(storage, callback)
    end
end
TerrainFrames[#TerrainFrames]:OnEvent("ADDON_LOADED","QuestLoom")
flush(Timers)
assert(QuestLoomDB.options.gatheringTypes == nil and QuestLoomDB.options.gatheringDetours)
assert(QuestLoomDB.options.minimapServices.mailbox == true)
assert(QL.CharacterStorage.Account().options.partyQuestSort == "xp" and QL.CharacterStorage.Account().options.minimapInterests == false)
assert(QuestLoomDB.options.objectiveZones and not QL.CharacterStorage.Account().options.objectiveZones)
do
    assert(QuestLoomDB.options.transitTimers)
    local report, kind = QL.Transit.Report
    QL.Transit.Report = function(filter) kind = filter or "both" end
    SlashCmdList.QUESTLOOM("boats")
    assert(kind == "Boat")
    SlashCmdList.QUESTLOOM("zeppelins")
    assert(kind == "Zeppelin")
    SlashCmdList.QUESTLOOM("transit")
    assert(kind == "both")
    QL.Transit.Report = report
end
local bridgeStop=TerrainRoute[1]
assert(bridgeStop.terrainHint=="Mapped Hillsbrad bridge")
assert(TerrainDistance>1000 and bridgeStop.estimate.terrain=="Terrain-aware travel")
local longSeconds=bridgeStop.estimate.seconds
TerrainFrames[1]:OnUpdate(.2)
local bridgeDot, miniBridgeDot, miniPins, worldPins=TrailStats()
assert(bridgeDot and miniBridgeDot and miniPins==1 and worldPins==1)
do
    local shown = WorldMapFrame.IsShown
    local preview = {art={id=map}, stopLimit=2, GetWidth=function() return 300 end, GetHeight=function() return 200 end,
        GetFrameLevel=function() return 15 end, IsVisible=function() return true end}
    preview.player = CreateFrame("Frame", nil, preview)
    preview.player.icon = preview.player:CreateTexture()
    QL.Tracker.routeMap = preview
    do
        local lookup, reads = C_Map.GetPlayerMapPosition, 0
        C_Map.GetPlayerMapPosition = function(id, unit)
            if unit == "player" then reads = reads + 1 end
            return lookup(id, unit)
        end
        TerrainFrames[1]:OnUpdate(.2)
        assert(reads == 1, "All three visible maps share one player position per tick")
        TerrainFrames[1]:OnUpdate(.2)
        assert(reads == 2, "Refresh movement on the next tick")
        QL.Tracker.RedrawRouteMap(preview)
        assert(reads == 3, "Immediate redraws must not use a stale sample")
        C_Map.GetPlayerMapPosition = lookup
    end
    assert(preview.player.visible and select(4, TrailStats()) == 1)
    local marker, dot
    for _, f in ipairs(TerrainFrames) do
        if f.parent == preview and f.visible then
            if f.stop == bridgeStop then marker = f
            elseif f.level == 16 then dot = dot or f end
        end
    end
    assert(marker and marker.level == 20 and marker.number.text == "1" and dot)
    assert(marker.texture.path:find("TempPortraitAlphaMask") and marker.texture.tint[1] == 1)
    assert(marker.number.color[1] == 0 and marker.number.flags == "" and marker.number.height == 12 and marker.width == 15)
    assert(marker.scale == 1 and not rawget(marker, "worldQuestIcon"))
    local worldLayer = QL.Tracker.worldRouteMap
    assert(not rawget(worldLayer, "player") and worldLayer.parent == canvas
        and worldLayer.playerX == position.x and worldLayer.playerY == position.y,
        "Only Blizzard draws the world map player, but party and guild overlays retain its coordinates")
    worldLayer:OnEvent("UNIT_PORTRAIT_UPDATE", "player")
    worldLayer:OnEvent("GROUP_ROSTER_UPDATE")
    local firstWorld, secondWorld
    for _, f in ipairs(TerrainFrames) do
        if f.parent == canvas and f.stop == bridgeStop then firstWorld = f end
    end
    assert(firstWorld.texture.path == marker.texture.path and firstWorld.width == marker.width
        and firstWorld.number.text == marker.number.text and firstWorld.number.color[1] == 0)
    do
        local mini, mover = nil, QL.WindowMover
        for _, f in ipairs(TerrainFrames) do
            if f.parent == Minimap and f.visible and f.stop == bridgeStop then mini = f end
        end
        assert(mini and mini.texture.visible and mini.number.color[1] == 0)
        QL.WindowMover = {MinimapEmbedded=function() return true end}
        for _ = 1, 2 do
            TerrainFrames[1]:OnUpdate(.2)
            assert(mini.visible and mini.texture.visible == false and mini.number.text == "1"
                and mini.number.flags == "THICKOUTLINE" and mini.number.color[1] == 1,
                "Docking removes the filled disc even without moving or changing zoom")
            assert(marker.texture.visible == false and marker.number.flags == "THICKOUTLINE"
                and marker.giverLabel.text == "?" and firstWorld.texture.visible,
                "The header turn-in keeps its sign without a second disc, the world map stays independent")
        end
        local kind, count = bridgeStop.kind, bridgeStop.turnInCount
        bridgeStop.kind, bridgeStop.turnInCount = "objective", 0
        TerrainFrames[1]:OnUpdate(.2)
        assert(marker.texture.visible and marker.number.color[1] == 0 and mini.texture.visible == false,
            "The same header number regains its disc when the turn-in clears")
        bridgeStop.kind, bridgeStop.turnInCount = kind, count
        TerrainFrames[1]:OnUpdate(.2)
        assert(marker.texture.visible == false and marker.giverLabel.text == "?")
        QL.WindowMover = mover
        TerrainFrames[1]:OnUpdate(.2)
        assert(mini.texture.visible and mini.number.flags == "" and mini.number.color[1] == 0
            and marker.texture.visible and marker.number.flags == "",
            "Folding the inset restores standalone minimap markers")
    end
    do
        local header, world = marker.giverLabel, firstWorld.giverLabel
        assert(header.text=="?" and world.text=="?" and header.flags=="THICKOUTLINE")
        assert(header.point[2]==marker and world.point[2]==firstWorld)
        assert(header.point[4]==0 and header.point[5]==0 and world.point[4]==0 and world.point[5]==0)
        local savedTime, nextScan = time, preview.skillTracking.nextScan
        local x, y = marker.x, marker.y
        for _, phase in ipairs({{0,1},{math.pi/4,.5},{math.pi/2,0},{math.pi,1}}) do
            time = phase[1]
            TerrainFrames[1]:OnUpdate(.2)
            for _, token in ipairs({marker,firstWorld}) do
                assert(math.abs(token.number.alpha-phase[2])<.001 and token.texture.alpha==token.number.alpha)
                assert(math.abs(token.giverLabel.alpha+token.number.alpha-1)<.001)
                assert(token.motion and token.visible, "A faded number still owns its tooltip")
            end
            assert(marker.x==x and marker.y==y, "Fading keeps the same button position")
        end
        time, preview.skillTracking.nextScan = savedTime, nextScan
        local kind, turnIns, pickups = bridgeStop.kind, bridgeStop.turnInCount, bridgeStop.pickupCount
        bridgeStop.kind, bridgeStop.turnInCount, bridgeStop.pickupCount = "possiblePickup", 0, 1
        TerrainFrames[1]:OnUpdate(.2)
        assert(header.text=="!" and world.text=="!", "Possible offers use the same map sign as confirmed offers")
        preview.playerX, preview.playerY = marker.routeX, marker.routeY
        QL.Tracker.RedrawRouteMap(preview)
        assert((marker.x-preview.playerX*300)^2+(marker.y+preview.playerY*200)^2>=26^2
            and header.point[2]==marker, "Clear the portrait with the sign and number together")
        preview.playerX, preview.playerY = nil, nil
        bridgeStop.turnInCount = 1
        TerrainFrames[1]:OnUpdate(.2)
        assert(header.text=="?!" and world.text=="?!")
        bridgeStop.kind, bridgeStop.turnInCount, bridgeStop.pickupCount = "objective", 0, 0
        TerrainFrames[1]:OnUpdate(.2)
        assert(header.text=="" and world.text=="", "Reusing a number for an objective clears its sign")
        assert(marker.number.alpha==1 and marker.texture.alpha==1 and firstWorld.number.alpha==1)
        bridgeStop.kind, bridgeStop.turnInCount, bridgeStop.pickupCount = kind, turnIns, pickups
        TerrainFrames[1]:OnUpdate(.2)
    end
    do
        local locations, library = QL.QuestieLocations, LibQuestieDB
        local oldLookup, oldCreatures = locations.GatheringSpawns, locations.TrackedCreatureSpawns
        local oldUnit, oldGUID, oldName, oldDead = UnitExists, UnitGUID, UnitName, UnitIsDeadOrGhost
        local oldPosition, oldTime = C_Map.GetPlayerMapPosition, time
        local spell, live, kind = 2580, true, 6
        LibQuestieDB = {}
        locations.GatheringSpawns = function(_, id)
            if id == 1731 then return {{x=.7, y=.2}, {x=.95, y=.2}}, "Copper Vein" end
            if id == 1617 then return {{x=.6, y=.5}}, "Silverleaf" end
            return {}
        end
        local onMap, scans, tracked, visits = true, 0, 0, 0
        local visit = QL.Gathering.VisitTracked
        QL.Gathering.VisitTracked = function(...)
            visits = visits + 1
            return visit(...)
        end
        C_Minimap.GetNumTrackingTypes = function() return 1 end
        C_Minimap.GetTrackingInfo = function()
            tracked = tracked + 1
            return {active=spell~=nil, spellID=spell}
        end
        local function Event(event)
            local listener = preview.skillTracking.events
            assert(listener.registered[event])
            listener:OnEvent(event)
        end
        local lastSpell
        local function Scan()
            if lastSpell ~= spell then
                Event("MINIMAP_UPDATE_TRACKING")
                lastSpell = spell
            end
            time = time + .3
            QL.Tracker.RedrawRouteMap(preview)
            return preview.skillTracking.pins[1]
        end
        local pin = assert(Scan())
        assert(pin.visible and not pin.fill.visible and pin.x == 210 and pin.y == -40 and pin.label == "Copper Vein")
        assert(pin.alpha < .5 and not pin.halo.visible, "Unconfirmed veins stay faint by default")
        QuestLoomDB.options.hidePossibleGathering = true
        assert(not Scan().visible, "Hiding possible sites leaves a candidate available for confirmation")
        assert(#preview.skillTracking.pins == 1 and not worldLayer.skillTracking, "Only nearby nodes on the header")
        _G.C_VignetteInfo = {GetVignettes=function() scans = scans + 1 return {"test"} end,
            GetVignetteInfo=function() return {objectGUID="GameObject-0-1-2-3-1731-a", name="Live ore", onMinimap=onMap} end,
            GetVignettePosition=function() return v(.7,.2) end}
        for _=1,100 do Event("VIGNETTE_MINIMAP_UPDATED") end
        assert(scans == 0)
        assert(Scan().label == "Live ore" and pin.fill.visible and #preview.skillTracking.pins == 1)
        assert(pin.visible and pin.alpha == 1 and pin.halo.visible and pin.fill.tint[2] > .9)
        local show, draws = pin.Show, 0
        pin.Show = function(self) draws = draws + 1 show(self) end
        for _=1,10 do Scan() end
        assert(draws == 0, "Unchanged header tracking pins need no relayout")
        pin.Show = show
        assert(scans == 1 and visits == 2 and tracked == 1, "Idle redraws reuse skill, spawn and vignette data")
        local width = preview.GetWidth
        preview.GetWidth = function() return 400 end
        QL.Tracker.RedrawRouteMap(preview)
        assert(pin.x == 280, "Resize reprojects cached nodes between scans")
        preview.GetWidth = width
        onMap = false
        Event("VIGNETTES_UPDATED")
        assert(not Scan().visible and scans == 2)
        -- No loot or interaction is needed for either tracking spell.
        local vignettes = _G.C_VignetteInfo
        local originalInfo, originalPos = vignettes.GetVignetteInfo, vignettes.GetVignettePosition
        local resourceName, guid = "Copper Vein", nil
        vignettes.GetVignetteInfo = function() return {name=resourceName,objectGUID=guid,onMinimap=true} end
        vignettes.GetVignettePosition = function() return v(.66,.3) end
        Event("VIGNETTES_UPDATED")
        assert(Scan().visible and pin.live and pin.x == 198 and pin.y == -60 and pin.label == resourceName)
        guid = "Creature-0-1-2-3-22-b"
        Event("VIGNETTES_UPDATED")
        assert(not Scan().visible, "A creature named after a resource cannot confirm it")
        guid, resourceName, spell = nil, "Silverleaf", 2383
        assert(Scan().visible and pin.live and pin.halo.visible and pin.label == resourceName)
        vignettes.GetVignetteInfo, vignettes.GetVignettePosition = originalInfo, originalPos
        QuestLoomDB.options.hidePossibleGathering, spell = false, 2580
        assert(Scan().label == "Copper Vein" and not pin.fill.visible and pin.alpha < .5)
        do
            local reads, hover, visible, label = 0, false, true, "Copper Vein"
            local oldCVar, oldFacing = GetCVar, GetPlayerFacing
            Minimap.IsVisible = function() return visible end
            Minimap.IsMouseOver = function() return hover end
            Minimap.GetCenter = function() return 300, 200 end
            Minimap.GetEffectiveScale = function() return .8 end
            local mx, my = 0, 0
            GetCursorPosition = function() return (300+mx)*.8, (200+my)*.8 end
            C_TooltipInfo = {GetMinimapMouseover=function()
                reads = reads + 1
                return {lines={{leftText=label}}}
            end}
            Scan()
            hover = true
            Scan()
            assert(reads == 0, "No tooltip reads away from a candidate")
            local point = preview.skillTracking.points[1].point
            local player = {worldX=4200*position.x, worldY=2800*position.y, continentID=1}
            local x, y = QL.MinimapOverlay.Project(point, player, 850, 1, 0)
            mx, my = 100*x, 100*y
            visible = false
            Scan()
            assert(reads == 0)
            visible, label = true, "Tin Vein"
            assert(not Scan().fill.visible and reads == 1)
            label = "Copper Vein"
            issecretvalue = function(value) return value == label end
            assert(not Scan().fill.visible)
            issecretvalue = nil
            local other = {worldX=point.worldX+25,worldY=point.worldY,continentID=1}
            preview.skillTracking.points[2] = {kind="ore",point=other,label=label,distance=1}
            assert(not Scan().fill.visible, "Two nearby sites with the same name are ambiguous")
            preview.skillTracking.points[2] = nil
            label = "Vendor\n  |cffffff00Copper Vein|r  "
            QuestLoomDB.options.hidePossibleGathering = true
            assert(Scan().recent == true and pin.fill.visible and not rawget(pin, "live"))
            assert(pin.visible and pin.alpha == 1 and pin.halo.visible)
            hover = false
            time = time + 4
            assert(not Scan().visible, "Mouseover evidence expires")
            QuestLoomDB.options.hidePossibleGathering = false
            assert(Scan().visible and not pin.fill.visible and not pin.halo.visible and pin.alpha < .5)
            local oldTip, oldLine, owner = GameTooltip, _G.GameTooltipTextLeft1, UIParent
            C_TooltipInfo = nil
            GameTooltip = {IsOwned=function(_, frame) return owner == frame end, IsShown=function() return true end,
                NumLines=function() return 1 end}
            _G.GameTooltipTextLeft1 = {GetText=function() return "Copper Vein" end}
            hover = true
            assert(not Scan().fill.visible, "An unrelated tooltip cannot confirm a vein")
            owner = Minimap
            assert(Scan().recent and pin.halo.visible, "Classic minimap tooltip confirms without mining")
            hover = false
            time = time + 4
            assert(not Scan().fill.visible)
            GameTooltip, _G.GameTooltipTextLeft1 = oldTip, oldLine
            C_TooltipInfo = {GetMinimapMouseover=function() return {lines={{leftText=label}}} end}
            GetCVar, GetPlayerFacing = function() return "1" end, function() return math.pi/2 end
            mx, my, hover = 100*y, -100*x, true
            assert(Scan().recent == true, "Match the rotated minimap at the current UI scale")
            GetCVar, GetPlayerFacing = oldCVar, oldFacing
            Minimap.IsVisible, Minimap.IsMouseOver, Minimap.GetCenter, Minimap.GetEffectiveScale = nil,nil,nil,nil
            C_TooltipInfo, GetCursorPosition = nil, nil
        end
        QL.Gathering.VisitTracked = visit
        spell = 2383
        assert(Scan().label == "Silverleaf" and not pin.fill.visible)
        _G.C_VignetteInfo = nil
        UnitExists = function(unit) return unit == "nameplate1" end
        UnitGUID = function(unit) return unit == "player" and "Player-1" or "Creature-0-1-2-3-22-b" end
        UnitName = function() return "Skeleton" end
        UnitIsDeadOrGhost = function() return false end
        _G.UnitCreatureType = function() return "Localized", kind end
        _G.C_NamePlate = {GetNamePlates=function() return {{namePlateUnitToken="nameplate1"}} end}
        C_Map.GetPlayerMapPosition = function(id, unit)
            if unit == "nameplate1" then return live and v(.65,.3) or nil end
            return oldPosition(id, unit)
        end
        locations.TrackedCreatureSpawns = function(_, id) assert(id == 22) return {{x=.64,y=.3}} end
        spell = 5502
        assert(Scan().label == "Skeleton" and pin.fill.visible and pin.x == 195)
        spell = 1494
        assert(not Scan().visible, "Track Beasts does not show undead")
        kind, live = 1, false
        assert(Scan().visible and not pin.fill.visible and pin.x == 192, "Recorded creature sites are hollow")
        spell = nil
        assert(not Scan().visible, "Clear stale tracking pins on disable")
        _G.UnitCreatureType, _G.C_NamePlate = nil, nil
        C_Minimap.GetNumTrackingTypes, C_Minimap.GetTrackingInfo = nil, nil
        UnitExists, UnitGUID, UnitName, UnitIsDeadOrGhost = oldUnit, oldGUID, oldName, oldDead
        C_Map.GetPlayerMapPosition, time = oldPosition, oldTime
        locations.GatheringSpawns, locations.TrackedCreatureSpawns, LibQuestieDB = oldLookup, oldCreatures, library
    end
    do
        local lookup, library = QL.QuestieLocations.GatheringSpawns, LibQuestieDB
        QL.QuestieLocations.GatheringSpawns = function(_, object)
            if object == 2843 then return {{x=position.x+.01, y=position.y}}, "Battered Chest" end
            return {}
        end
        LibQuestieDB = {}
        TerrainFrames[1]:OnUpdate(.2)
        local pins = {}
        for _, f in ipairs(TerrainFrames) do
            if f.visible and type(f.info) == "table" and f.info.title == "Battered Chest" then pins[f.parent] = f end
        end
        assert(pins[Minimap] and pins[canvas] and pins[preview])
        QL.Gathering.SetTreasureRange(20)
        TerrainFrames[1]:OnUpdate(.2)
        for _, pin in pairs(pins) do assert(not pin.visible) end
        QL.Gathering.SetTreasureRange(100)
        QL.QuestieLocations.GatheringSpawns, LibQuestieDB = lookup, library
        TerrainFrames[1]:OnUpdate(.2)
    end
    do
        local zoomed = {viewport=preview, panX=.5, panY=.5, zoom=2, layer={x=0,y=0},
            playerX=.5, playerY=.5, GetWidth=function() return 600 end, GetHeight=function() return 400 end}
        local tokens = {{diameter=15}}
        local x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 300, 200)
        assert(x == 300 and math.abs(y-200) >= 26, "A token at the player's feet clears the header portrait")
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 300, 390)
        assert(x == 300 and y == 292, "The first stop stays at the visible edge when zoomed in")
        -- A nearby vendor just west of the player used to jump south of the portrait.
        for _, delta in ipairs({{-12,-2}, {-5,0}, {5,0}, {0,-3}, {0,3}, {8,7}, {-3,7}, {4,-9}}) do
            local dx, dy = delta[1], delta[2]
            x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 300+dx, 200+dy)
            assert(math.abs((x-300)*dy - (y-200)*dx) < .001 and (x-300)*dx + (y-200)*dy > 0,
                "Clearing the portrait should preserve the waypoint bearing")
            assert((x-300)^2 + (y-200)^2 >= 26^2 and tokens[1].previewX == x and tokens[1].previewY == y)
        end
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 250, 200)
        assert(x == 250 and y == 200, "Leave unobstructed stops at their projected position")
        tokens[2] = {diameter=15}
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 2, 250, 200)
        assert(y == 200 and x < 300 and math.abs(x-250) >= 16, "Separate coincident stops on the same bearing")
        local overlay = QL.MinimapOverlay
        overlay.BeginTokens(tokens)
        overlay.ReserveGiver(tokens, {kind="pickup"}, 290, 200)
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 290, 200)
        assert(x <= 268 and y == 200, "Keep the western pickup number west while clearing its giver")
        overlay.BeginTokens(tokens)
        overlay.ReserveGiver(tokens, {kind="turnIn"}, 440, 200)
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 440, 200)
        assert(x <= 418 and x > 326 and y == 200, "Move inward along the bearing near a viewport edge")
        overlay.BeginTokens(tokens)
        zoomed.sitePins = {{point={questID=7}, siteX=306, siteY=200, GetWidth=function() return 18 end}}
        tokens[1].stop = {questID=7}
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 306, 200, {[7]=true})
        assert(x >= 326 and y == 200, "An expanded spawn east of the player cannot push the number west")
        zoomed.sitePins = nil
        zoomed.playerX = .1
        x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 300, 390)
        assert(x == 300 and y == 390, "Browsing away from the player leaves offscreen stops alone")
        for _, stop in ipairs({{kind="pickup"}, {kind="possiblePickup"}, {kind="objective", turnInCount=1}}) do
            overlay.BeginTokens(tokens)
            overlay.ReserveGiver(tokens, stop, 445, 105)
            x, y = QL.TrackerTokenPosition(zoomed, tokens, 1, 445, 105)
            assert(x <= 442 and y >= 108 and (445-x)^2 + (105-y)^2 >= 22^2, "Clear a giver in a corner")
        end
    end
    local function CheckGiver(x, width, height)
        assert(math.abs(marker.routeX - x) < .0001)
        assert(marker.giverLabel.text=="?" and marker.giverLabel.point[2]==marker)
        local gap = math.sqrt((marker.x * marker.scale - x * width)^2 + (marker.y * marker.scale + marker.routeY * height)^2)
        assert(gap < .001, "The number and hand-in share the destination")
    end
    CheckGiver(bridgeStop.x, 300, 200)
    assert(preview.player.visible and preview.player.x == position.x * 300)
    preview.art.id = 1415
    preview.Project = function(_, point) return .25 + point.x / 4, .5 + point.y / 4 end
    QL.Tracker.RedrawRouteMap(preview)
    CheckGiver(.25 + bridgeStop.x / 4, 300, 200)
    assert(preview.player.x == (.25 + position.x / 4) * 300 and dot.visible)
    preview.waypointAlpha = .5
    QL.Tracker.RedrawRouteMap(preview)
    assert(marker.alpha == .5 and dot.alpha > 0 and dot.alpha <= .5)
    preview.waypointAlpha = 0
    QL.Tracker.RedrawRouteMap(preview)
    assert(not marker.visible and not dot.visible and preview.tokenCount == 0, "Hidden stops cannot intercept clicks")
    assert(preview.player.visible and firstWorld.visible and preview.stopLimit == 2)
    do
        local info, entries = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
        local active, region = QL.QuestItems.GetActiveQuests, QL.QuestieLocations.QuestRegionMap
        local mapInfo, worldID, tooltip = C_Map.GetMapInfo, WorldMapFrame.GetMapID, GameTooltip
        local log = {{isHeader=true,title="Hillsbrad"}, info(), info(), {questID=548,title="Far quest"},
            {questID=549,title="Hidden",isHidden=true}}
        C_QuestLog.GetNumQuestLogEntries = function() return #log, 3 end
        local logReads = 0
        C_QuestLog.GetInfo = function(index) logReads = logReads + 1 return log[index] end
        QL.QuestItems.GetActiveQuests = function(snapshot)
            for index = 1, #log do assert(QL.QuestItems.LogInfo(index, snapshot) == log[index]) end
            return {[550]={header="Hillsbrad",title="Collapsed"}}
        end
        local reads = 0
        QL.QuestieLocations.QuestRegionMap = function(id, header)
            reads = reads + 1
            if id == 548 then return 1420, "Tirisfal" end
            assert((id == 547 or id == 550) and header == "Hillsbrad")
            return map, header
        end
        preview.TrackUnits, preview.party = worldLayer.TrackUnits, {}
        local project = preview.Project
        preview.Project = function(self, point)
            if point.mapID == 1420 then return .82, .3 end
            return project(self, point)
        end
        QL.Tracker.RedrawRouteMap(preview)
        local badge, other = unpack(preview.regionPins)
        assert(logReads == #log, "Collapsed quest lookup shares the visible log scan")
        assert(badge.visible and badge.label.text == "2" and other.label.text == "1" and reads == 3)
        assert(badge.alpha == 1 and other.motion and not rawget(other, "mouse"))
        local lines = {}
        GameTooltip = {SetOwner=none, Show=none, IsOwned=function() return false end,
            SetText=function(_, title) lines[1]=title end, AddLine=function(_, title) lines[#lines+1]=title end}
        badge:OnEnter()
        assert(lines[1]=="Hillsbrad" and lines[3]==info().title and lines[4]=="Collapsed" and #lines==4)
        GameTooltip = tooltip
        preview.waypointAlpha = .5
        QL.Tracker.RedrawRouteMap(preview)
        assert(badge.alpha == .5 and marker.alpha == .5 and reads == 3)
        WorldMapFrame.GetMapID = function() return 947 end
        C_Map.GetMapInfo = function(id) if id == 947 then return {mapType=1} end return mapInfo(id) end
        local worldProject = worldLayer.Project
        worldLayer.Project = preview.Project
        QL.Tracker.RedrawRouteMap(worldLayer)
        assert(worldLayer.regionPins[1].label.text == "2" and reads == 3, "Both maps reuse the same log")
        QL.QuestItems.GetActiveQuests = function() return {} end
        TerrainFrames[2]:OnEvent("QUEST_LOG_UPDATE")
        QL.Tracker.RedrawRouteMap(preview)
        assert(badge.label.text == "1" and reads == 5, "Log changes update a pooled badge")
        QL.QuestItems.GetActiveQuests, QL.QuestieLocations.QuestRegionMap = active, region
        C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = info, entries
        C_Map.GetMapInfo, WorldMapFrame.GetMapID, worldLayer.Project = mapInfo, worldID, worldProject
        preview.waypointAlpha, preview.Project = 1, project
        QL.Tracker.RedrawRouteMap(preview)
        QL.Tracker.RedrawRouteMap(worldLayer)
        assert(not badge.visible and not other.visible and not worldLayer.regionPins[1].visible)
        preview.TrackUnits, preview.party, preview.playerX, preview.playerY = nil, nil, nil, nil
    end
    preview.waypointAlpha = 1
    preview.art.id, preview.Project = map, nil
    local oldWidth, oldHeight, oldScale = preview.GetWidth, preview.GetHeight, marker.scale
    preview.GetWidth, preview.GetHeight = function() return 900 end, function() return 600 end
    QL.Tracker.RedrawRouteMap(preview)
    assert(marker.visible and marker.alpha == 1 and preview.tokenCount == 1)
    assert(marker.scale == oldScale)
    CheckGiver(bridgeStop.x, 900, 600)
    assert(preview.player.x == position.x * 900 and preview.player.y == -position.y * 600)
    assert(dot.visible and dot.relative == preview and select(4, TrailStats()) == 1)
    preview.GetWidth, preview.GetHeight = oldWidth, oldHeight
    TerrainRoute[2] = bridgeStop
    TerrainFrames[1]:OnUpdate(.2)
    local second
    for _, f in ipairs(TerrainFrames) do
        if f.parent == preview and f.visible and f.index == 2 then second = f end
    end
    assert(second and ((second.x - marker.x)^2 + (second.y - marker.y)^2) * marker.scale^2 >= 14^2)
    assert(not second.giverSign, "Only one hand-in sign at a shared location")
    for _, f in ipairs(TerrainFrames) do
        if f.parent == canvas and f.visible and f.index == 2 then secondWorld = f end
    end
    assert(secondWorld and ((secondWorld.x - firstWorld.x)^2 + (secondWorld.y - firstWorld.y)^2) * firstWorld.scale^2 >= 14^2)
    local shared = {}
    for key, value in pairs(bridgeStop) do shared[key] = value end
    shared.questIDs, shared.questNames = {547, 548}, {"Closed quest", "Expanded quest"}
    TerrainRoute[2] = shared
    QL.Tracker.expanded = {[548]=true}
    TerrainFrames[1]:OnUpdate(.2)
    assert(marker.visible and dot.visible and second.visible and second.number.text == "2")
    assert(select(4, TrailStats()) == 2, "Folding rows must leave world map stops alone")
    local tooltip, lines = GameTooltip, {}
    GameTooltip = {SetOwner=none, Show=none, IsOwned=function() return false end, SetText=function(_, text) lines[1] = text end,
        AddLine=function(_, line) lines[#lines+1] = line end}
    second:OnEnter()
    assert(lines[1] == "Expanded quest" and lines[2] == "Stop 2" and lines[3]:find("Right%-click")
        and lines[4]:find("pin the highlight"))
    second:OnLeave()
    GameTooltip = tooltip
    QL.Tracker.expanded = nil
    TerrainFrames[1]:OnUpdate(.2)
    assert(marker.visible and dot.visible and second.visible and preview.player.visible)
    local function previewDots(limit)
        preview.stopLimit = limit
        QL.Tracker.RedrawRouteMap(preview)
        local count = 0
        for _, frame in ipairs(TerrainFrames) do
            if frame.parent == preview and frame.visible and frame.level == 16 then count = count + 1 end
        end
        return count
    end
    shared.x = .12
    local oldLimit = QuestLoomDB.options.trackerMapStops
    QuestLoomDB.options.trackerMapStops = 0
    local firstDots = previewDots(1)
    assert(firstDots > 0 and marker.visible and not second.visible)
    local allDots = previewDots("all")
    assert(allDots > firstDots and second.visible)
    do
        local options = QuestLoomDB.options
        options.trailColor, options.trailOpacity, options.trailPulse = {1,.5,.1}, 35, false
        options.trailSpacing, options.trailSize = 200, 150
        assert(previewDots("all") < allDots and dot.alpha == .35 and dot.width == 6.75 and dot.color == options.trailColor)
        options.trailColor, options.trailOpacity, options.trailPulse = nil, 100, true
        options.trailSpacing, options.trailSize = 100, 100
        assert(previewDots("all") == allDots and dot.width == 4.5)
    end
    do
        -- Compare a panned header against the same full-size trail. Hidden
        -- dots still contribute to the pulse and spacing across bends.
        preview.GetWidth, preview.GetHeight = function() return 2400 end, function() return 1600 end
        local total = previewDots("all")
        local expected = {}
        for _, frame in ipairs(TerrainFrames) do
            if frame.parent == preview and frame.visible and frame.level == 16 then
                expected[frame.x] = frame.alpha
            end
        end
        preview.layer, preview.viewport = {x=0,y=0,w=1,h=1}, {GetWidth=oldWidth,GetHeight=oldHeight}
        preview.zoom, preview.panX, preview.panY = 8, 3.5, 1.3
        local visible = previewDots("all")
        assert(visible > 0 and visible < total, "Only draw the visible stretch of a crossing leg")
        for _, frame in ipairs(TerrainFrames) do
            if frame.parent == preview and frame.visible and frame.level == 16 then
                assert(math.abs(frame.x) <= 182 and frame.alpha == expected[frame.x])
            end
        end
        preview.panY = 6
        assert(previewDots("all") == 0, "Hide all dots when panned away")
        preview.panY = 1.3
        assert(previewDots("all") == visible, "Panning back restores the trail")
        preview.layer, preview.viewport, preview.zoom, preview.panX, preview.panY = nil, nil, nil, nil, nil
        preview.GetWidth, preview.GetHeight = oldWidth, oldHeight
        assert(previewDots("all") == allDots)
    end
    local plan, inside = bridgeStop.spawnPlan, bridgeStop.inSearchArea
    bridgeStop.spawnPlan, bridgeStop.inSearchArea = {searchArea = {}, path = {}}, true
    assert(previewDots("all") == allDots and previewDots(1) == firstDots,
        "The header previews every selected leg even after arriving in a hunting area")
    bridgeStop.spawnPlan, bridgeStop.inSearchArea = plan, inside
    assert(previewDots(1) == firstDots and not second.visible and select(4, TrailStats()) == 2)
    assert(previewDots(0) == 0 and not marker.visible and not second.visible and preview.player.visible)
    preview.stopLimit = 2
    QuestLoomDB.options.trackerMapStops = oldLimit
    QL.Tracker.expanded = {[547]=true}
    TerrainRoute[2] = nil
    WorldMapFrame.IsShown = function() return false end
    TerrainFrames[1]:OnUpdate(.2)
    assert(marker.visible and dot.visible and select(4, TrailStats()) == 0 and not worldLayer.visible)
    preview.art.id = 999
    TerrainFrames[1]:OnUpdate(.2)
    assert(not marker.visible and not preview.player.visible)
    preview.art.id, preview.IsVisible = map, function() return false end
    TerrainFrames[1]:OnUpdate(.2)
    assert(not marker.visible, "A folded tracker should skip the preview redraw")
    QL.Tracker.routeMap, QL.Tracker.expanded, WorldMapFrame.IsShown = nil, nil, shown
    flush(Timers)
end
do
    local before = #TerrainRoute
    local service = {label="Mage Trainer", serviceIcon=1234,detail="Trainers · Magic Quarter"}
    QL.Tracker.AddMapWaypoint(map,.21,.32,service)
    flush(Timers)
    local trainer = TerrainRoute[1]
    assert(#TerrainRoute == before+1 and trainer.kind == "mapPin" and trainer.label == service.label
        and trainer.mapIcon == service.serviceIcon and trainer.detail:find("Magic Quarter") and trainer.x == .21)
    QL.Tracker.AddMapWaypoint(map,.21,.32,service)
    QL.Tracker.AddMapWaypoint(map,.25,.32)
    flush(Timers)
    assert(#TerrainRoute == before+2 and TerrainRoute[1].x == .25 and TerrainRoute[2] == trainer)
    assert(not QL.Router.SameWaypoint(trainer, TerrainRoute[1]))
    TerrainFrames[1]:OnUpdate(.2)
    local marker
    for _, f in ipairs(TerrainFrames) do
        if f.parent == canvas and f.visible and f.stop == trainer then marker = f end
    end
    assert(marker and marker.clicks[2] == "RightButtonUp")
    marker:OnMouseDown("RightButton")
    marker:OnClick("RightButton")
    flush(Timers)
    assert(#TerrainRoute == before+1 and TerrainRoute[1].x == .25)
    QL.Tracker.RemoveMapWaypoint(trainer)
    local pin = TerrainRoute[1]
    assert(QL.Tracker.CanMoveDestination(pin))
    QL.Tracker.MoveDestination(pin, map, .35, .45)
    flush(Timers)
    assert(TerrainRoute[1].mapKey == pin.mapKey and TerrainRoute[1].x == .35)
    QL.Tracker.RemoveMapWaypoint(TerrainRoute[1])
    flush(Timers)
    assert(#TerrainRoute == before and not TerrainRoute[1].mapKey)
end
do
    local oldPosition, oldWorld, oldInfo = C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos, C_Map.GetMapInfo
    local oldMap, oldLimit = map, QuestLoomDB.options.trackerMapStops
    local oldRoute = {unpack(TerrainRoute)}
    map = 1454
    QuestLoomDB.options.trackerMapStops = "all"
    C_Map.GetPlayerMapPosition = function() return v(.797, .308) end
    C_Map.GetMapInfo = function() return {name="Orgrimmar"} end
    C_Map.GetWorldPosFromMapPos = function(_, point)
        local x,y = point:GetXY()
        return 1,v(2273.877-y*935.417,-3680.601-x*1402.604)
    end
    local function stop(id,x,y)
        local continent, world = C_Map.GetWorldPosFromMapPos(map, v(x,y))
        local wx, wy = world:GetXY()
        return {mapID=map,x=x,y=y,worldX=wx,worldY=wy,continentID=continent,
            questID=id, questIDs={id},questNames={"Quest"},label="Quest",kind="turnIn",
            turnInCount=1,pickupCount=0,possiblePickupCount=0}
    end
    local preview = {art={id=map},stopLimit="all", GetWidth=function() return 480 end,
        GetHeight=function() return 320 end, GetFrameLevel=function() return 15 end, IsVisible=function() return true end}
    preview.player = CreateFrame("Frame",nil,preview)
    preview.player.icon = preview.player:CreateTexture()
    QL.Tracker.routeMap = preview
    TerrainRoute[1], TerrainRoute[2], TerrainRoute[3] = stop(8566,.804,.308), stop(5726,.318,.378), stop(123,.44,.70)
    -- WoW can provide the city coordinates without the zone-type enum.
    -- A direct line crosses the eastern wall at x=.66, y=.33.
    local function easternDots()
        local detour, shortcut = false, false
        for _, f in ipairs(TerrainFrames) do
            if f.visible and f.parent == preview and type(f.color) == "table" and f.x > 70 and f.x < 90 then
                if f.y < 40 then detour = true else shortcut = true end
            end
        end
        return detour, shortcut
    end
    TerrainTick()
    TerrainFrames[1]:OnUpdate(.2)
    local detour, shortcut = easternDots()
    assert(TerrainRoute[2].cityPath == "pending" and not detour and not shortcut)
    flush(Timers)
    TerrainTick()
    TerrainFrames[1]:OnUpdate(.2)
    detour, shortcut = easternDots()
    assert(TerrainRoute[2].cityPath == "mapped" and TerrainRoute[2].terrainHint:find("ForeverDB Nav"))
    assert(detour and not shortcut, "The Warbringer to Thrall trail must bend south on the expanded map")
    local report, output = {}, print
    print = function(line) report[#report+1] = line end
    SlashCmdList.QUESTLOOM("path")
    print = output
    assert(report[2]:find("cell") and report[4]:find("ForeverDB Nav"))

    local buckets, oldUnitPosition = QL.Orgrimmar.buckets, UnitPosition
    UnitPosition = function() return 1665, -4459, 0, 1 end
    C_Map.GetPlayerMapPosition = function() return v(.555, .651) end
    for _, live in ipairs({true, false}) do
        QL.Orgrimmar.buckets = live and buckets or {}
        TerrainRoute[1], TerrainRoute[2] = stop(3400,.574,.532), stop(4949,.318,.378)
        TerrainRoute[3], TerrainRoute[4] = stop(787,.344,.392), stop(3320,.490,.690)
        TerrainTick()
        flush(Timers)
        TerrainTick()
        TerrainFrames[1]:OnUpdate(.2)
        local source = live and "ForeverDB Nav" or "landmark"
        for i=1,4 do assert(TerrainRoute[i].cityPath == "mapped" and TerrainRoute[i].terrainHint:find(source)) end
        if live then
            report = {}
            print = function(line) report[#report+1] = line end
            SlashCmdList.QUESTLOOM("path")
            print = output
            assert(report[2]:find("map only · cell") and report[3]:find("ForeverDB Nav"))
        end
        local west
        for _, f in ipairs(TerrainFrames) do
            if f.visible and f.parent == preview and type(f.color) == "table" and f.x < 10 and f.y < -32 then west = true end
        end
        assert(west and TerrainDistance > 200, "The header must draw the western auction-house exit")
    end
    QL.Orgrimmar.buckets = buckets
    map, preview.art.id = 1458, 1458
    C_Map.GetMapInfo = function() return {name="Undercity"} end
    C_Map.GetPlayerMapPosition = function() return v(.524,.647) end
    C_Map.GetWorldPosFromMapPos = function(_, point)
        local x,y = point:GetXY()
        return 0,v(1877.95-y*640.11,873.19-x*959.37)
    end
    UnitPosition = function() return 1464,370,-60,0 end
    TerrainRoute[1] = stop(5725,.563,.919)
    for i=#TerrainRoute,2,-1 do TerrainRoute[i] = nil end
    TerrainTick()
    assert(TerrainRoute[1].cityPath == "pending")
    flush(Timers)
    TerrainTick()
    TerrainFrames[1]:OnUpdate(.2)
    assert(TerrainRoute[1].cityPath == "mapped" and TerrainRoute[1].terrainHint:find("Undercity walking path"))
    local passage, direct = false, false
    for _, f in ipairs(TerrainFrames) do
        if f.visible and f.parent == preview and type(f.color) == "table" and f.y < -78 and f.y > -105 then
            if f.x < -10 then passage = true elseif f.x > 10 then direct = true end
        end
    end
    assert(passage and not direct and TerrainDistance > 290, "Use the western passage to Varimathras")
    do
        local guide, oldGuide = QL.WaypointArrow, QL.WaypointArrow.Update
        local received
        guide.Update = function(player, target, path, advice)
            received = player.mapID == 1458 and target == TerrainRoute[1] and path and #path > 1 and not advice
        end
        QuestLoomDB.options.waypointArrow = true
        TerrainFrames[1]:OnUpdate(.2)
        assert(received, "The HUD follows the same city bends as the map")
        QuestLoomDB.options.waypointArrow, guide.Update = nil, oldGuide
    end
    -- The map and HUD both sample the player independently between ranks.
    -- With no reported height, stay on the bridge across the lower passage.
    UnitPosition = function() return 1464,370,0,0 end
    for _, xy in ipairs({{.515,.661},{.5,.68},{.49,.691},{.48,.706},{.46769,.72558},{.463,.734}}) do
        C_Map.GetPlayerMapPosition = function() return v(xy[1],xy[2]) end
        TerrainTick()
        flush(Timers)
        TerrainTick()
        assert(TerrainRoute[1].cityPath == "mapped" and TerrainDistance < 320, "Stay on the upper walk to the giver")
    end
    local remote = stop(446,.429,.409)
    remote.mapID, remote.worldX, remote.worldY = 1421, 1666.67-.409*2800, 3450-.429*4200
    TerrainRoute[2] = remote
    TerrainTick()
    assert(remote.cityPath == "pending", "Suppress the line through the wall while finding the way out")
    flush(Timers)
    TerrainTick()
    assert(remote.cityPath == "mapped" and remote.terrainHint:find("ForeverDB Nav"))
    TerrainRoute[2] = nil
    UnitPosition = oldUnitPosition
    QL.Tracker.routeMap = nil
    for i=1,#oldRoute do TerrainRoute[i] = oldRoute[i] end
    C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos, C_Map.GetMapInfo = oldPosition, oldWorld, oldInfo
    map, QuestLoomDB.options.trackerMapStops = oldMap, oldLimit
    TerrainTick()
end
Walk(8) Walk(8) Walk(8) Walk(8)
assert(QuestLoomDB.terrainPaths.zones[1424] and #QuestLoomDB.terrainPaths.zones[1424].order>0)
QuestLoomDB.options.terrainRouting=false
TerrainActions.terrainChanged()
assert(not TerrainRoute[1].terrainHint and TerrainRoute[1].estimate.seconds<longSeconds)
TerrainFrames[1]:OnUpdate(.2)
bridgeDot, miniBridgeDot, miniPins, worldPins=TrailStats()
assert(not bridgeDot and not miniBridgeDot and miniPins==1 and worldPins==1)
print("Verified installed-style route tick records ground, bridge bends appear on both maps without extra pins, and toggle restores direct ETA and trail")

do
    local spawns = QL.QuestieLocations.GearSpawns
    QL.QuestieLocations.GearSpawns = function() return {{mapID=map, x=position.x+.01, y=position.y}} end
    local picks = {}
    for id=1,2 do
        picks[id] = {item={id=id, name="Gear " .. id}, source={kind="drop", npcID=10, mob="River beast"}}
    end
    picks[1].item.score, picks[1].item.loc = 10, "FEET"
    QL.GearRoute.Add(picks)
    flush(Timers)
    assert(#TerrainRoute==2 and TerrainRoute[1].kind=="gear" and #TerrainRoute[1].gearItems==2)
    QL.Tracker.MoveDestination(TerrainRoute[1], map, position.x+.012, position.y)
    assert(TerrainRoute[1].kind=="gear" and TerrainRoute[1].x==position.x+.012)
    TerrainFrames[1]:OnUpdate(.2)
    local _,_,mini,world = TrailStats()
    assert(mini==2 and world==2)
    local inventoryID, api = GetInventoryItemID, C_Item
    GetInventoryItemID = function(_,slot) if slot == 8 then return 90 end end
    C_Item = {GetItemInfo=function() return "Better boots", 90, 2, 12, 1, "", "", 1, "INVTYPE_FEET" end}
    TerrainFrames[2]:OnEvent("PLAYER_EQUIPMENT_CHANGED", 8, true)
    flush(Timers)
    GetInventoryItemID, C_Item = inventoryID, api
    assert(#TerrainRoute==2 and #TerrainRoute[1].gearItems==1 and TerrainRoute[1].gearItems[1].id==2)
    TerrainActions.skip(TerrainRoute[1])
    flush(Timers)
    assert(#TerrainRoute == 1 and #QL.GearRoute.List() == 1)
    TerrainActions.rebuild()
    flush(Timers)
    assert(#TerrainRoute == 2 and TerrainRoute[1].kind == "gear")
    assert(TerrainRoute[1].x==position.x+.012, "Recalculate preserves the gear farming spot")
    _G.IsShiftKeyDown = function() return true end
    QL.Tracker.ToggleTokenGlow(nil, {stop=TerrainRoute[1]})
    _G.IsShiftKeyDown = nil
    assert(TerrainRoute[1].x==position.x+.01 and not TerrainRoute[1].movedDestination)
    TerrainActions.skip()
    flush(Timers)
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==547 and #QL.GearRoute.List()==0)
    QL.QuestieLocations.GearSpawns = spawns
    TerrainFrames[1]:OnUpdate(.2)
end
print("Verified personal gear stops on the tracker route and both maps, source grouping and skip")

do
    local update = TerrainFrames[1].OnUpdate
    local services, project = QL.MinimapServices, QL.MinimapOverlay.Project
    local worldShown, miniShown = WorldMapFrame.IsShown, Minimap.IsShown
    local radius, getCVar, facing = C_Minimap.GetViewRadius, GetCVar, GetPlayerFacing
    local originalGet, points = services.Get, {}
    local projections = 0
    WorldMapFrame.IsShown = function() return false end
    QL.MinimapOverlay.Project = function(...)
        projections = projections + 1
        return project(...)
    end
    local marker, dot
    for _, frame in ipairs(TerrainFrames) do
        if frame.parent == Minimap and frame.visible then
            if type(frame.stop) == "table" then marker = frame
            elseif type(frame.alpha) == "number" then dot = frame end
        end
    end
    assert(marker and dot)
    local alpha = dot.alpha
    time = time + .4
    update(nil, .2)
    assert(projections == 0 and dot.alpha ~= alpha, "Stationary dots pulse without repeating geometry")

    local options = QuestLoomDB.options
    options.trailColor, options.trailSize = {1,.3,.4}, 200
    options.trailPulse, options.trailOpacity = false, 40
    update(nil, .2)
    assert(dot.alpha == .4 and dot.width == 4 and dot.color == options.trailColor)
    options.trailOpacity = 0
    update(nil, .2)
    assert(dot.alpha == 0 and marker.visible)
    options.trailColor, options.trailSize, options.trailPulse, options.trailOpacity = nil, 100, true, 100
    update(nil, .2)
    assert(dot.width == 2 and dot.alpha > 0)
    projections = 0
    local x, y = marker.x, marker.y
    C_Minimap.GetViewRadius = function() return 425 end
    update(nil, .2)
    assert(projections > 0 and (marker.x ~= x or marker.y ~= y), "Zoom changes reproject stationary pins")
    x, y = marker.x, marker.y
    GetCVar, GetPlayerFacing = function() return "1" end, function() return math.pi / 2 end
    update(nil, .2)
    assert(marker.x ~= x and marker.y ~= y, "Rotating the minimap reprojects pins")

    C_Minimap.GetViewRadius, GetCVar, GetPlayerFacing = radius, getCVar, facing
    services.Get = function() return points end
    QuestLoomDB.options.minimapServices.bank = true
    update(nil, .2)
    local bank = { serviceKind = "bank", serviceKey = "Test bank", serviceIcon = "Test icon", label = "Test bank",
        continentID = 1, worldX = 4200 * position.x, worldY = 2800 * position.y + 200 }
    points = { bank }
    update(nil, .2)
    local bankPin
    for _, frame in ipairs(TerrainFrames) do if frame.visible and frame.point == bank then bankPin = frame end end
    assert(bankPin, "Service data arriving while stationary refreshes the minimap")
    -- Hiding the parent cluster should clear the old layout once and
    -- skip even the data reads for the following hidden ticks.
    Minimap.IsVisible = function() return false end
    services.Get = function() error("Collected services for a hidden minimap") end
    projections = 0
    update(nil, .2)
    update(nil, .2)
    assert(not marker.visible and not dot.visible and not bankPin.visible and projections == 0)
    Minimap.IsVisible = nil
    services.Get = function() return points end
    update(nil, .2)
    assert(marker.visible and dot.visible and bankPin.visible)
    Minimap.IsShown = function() return false end
    update(nil, .2)
    assert(not marker.visible and not dot.visible and not bankPin.visible)
    Minimap.IsShown = miniShown
    update(nil, .2)
    assert(marker.visible and dot.visible and bankPin.visible, "Reopening the minimap restores the same layout")

    QuestLoomDB.options.minimapServices.bank = nil
    services.Get, QL.MinimapOverlay.Project, WorldMapFrame.IsShown = originalGet, project, worldShown
end

do
    assert(profilingClock == 0, "Addon startup and redraws do not sample the disabled profiler")
    local chat, originalPrint = {}, print
    print = function(message) chat[#chat + 1] = message end
    SlashCmdList.QUESTLOOM("profile")
    SlashCmdList.QUESTLOOM("profile  start")
    SlashCmdList.QUESTLOOM("rebuild")
    flush(Timers)
    TerrainFrames[1]:OnUpdate(.2)
    TerrainTick()
    local previousParent = UIParent
    UIParent = widget({GetWidth=function() return 1600 end, GetHeight=function() return 900 end})
    SlashCmdList.QUESTLOOM("profile stop")
    UIParent = previousParent
    print = originalPrint
    assert(chat[1]:find("profiler off", 1, true) and chat[2]:find("profiler recording", 1, true))
    local report = QL.Profiler.Report()
    for _, label in ipairs({"Rebuild route", "Collect accepted quest stops", "Rank route stops",
        "Read quest pins from game", "Scan accepted quest log", "Read native quest waypoint",
        "XP route ordering", "Route update tick", "Build route trail", "Minimap redraw", "World map redraw"}) do
        assert(report:find(label, 1, true), label .. " missing from the live callback capture")
    end
    assert(report:find("stopped", 1, true))
    assert(not QuestLoomDB.profiler and not QuestLoomDB.options.profiler)
end

do
    local opened, openConfig = nil, QL.SettingsPanel.Open
    local openGuild = QL.GuildFinderView.Show
    QL.SettingsPanel.Open = function() opened = "config" return true end
    QL.GuildFinderView.Show = function() opened = "guild finder" end
    SlashCmdList.QUESTLOOM("options")
    assert(opened == "config")
    SlashCmdList.QUESTLOOM("config")
    assert(opened == "config")
    SlashCmdList.QUESTLOOM("guild")
    assert(opened == "guild finder")
    QL.SettingsPanel.Open = openConfig
    QL.GuildFinderView.Show = openGuild
end

do
    local originalPrint, status = print
    print = function(line) status = line end
    SlashCmdList.QUESTLOOM("scan")
    assert(status == "QuestLoom · Native scanning unavailable on this client")
    local show = QL.ShowCopyableReport
    QL.ShowCopyableReport = function(_, text) status = text end
    SlashCmdList.QUESTLOOM("scan debug")
    assert(status:find("No full scan timed"))
    QL.ShowCopyableReport = show
    local open, selected = QL.AuctionGraph.Open
    QL.AuctionGraph.Open = function(arg) selected = arg end
    SlashCmdList.QUESTLOOM("Graph |Hitem:3820|h[Stranglekelp]|h")
    assert(selected == "|Hitem:3820|h[Stranglekelp]|h")
    QL.AuctionGraph.Open = open
    SlashCmdList.QUESTLOOM("fishing")
    print = originalPrint
    assert(status:find("Restoration off", 1, true) and status:find("Jokes off", 1, true))
end

do
    local voice, requested = QL.QuestCompletionVoice, false
    local sayNext = voice.SayNext
    voice.SayNext = function() requested = true end
    SlashCmdList.QUESTLOOM("say")
    assert(requested, "The slash command dispatches the pending Say line")
    voice.SayNext = sayNext
end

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
do
    local priorItem, priorLog, opened = C_Item, C_QuestLog.GetNumQuestLogEntries, false
    local open = QL.SettingsPanel.Open
    QL.SettingsPanel.Open = function(section) opened = section end
    SlashCmdList.QUESTLOOM("books")
    assert(opened == "Questing")
    QL.SettingsPanel.Open = open
    C_QuestLog.GetNumQuestLogEntries = function() return 0,0 end
    QL.LibraryBooks.SetAuto(true)
    flush(Timers)
    assert(#TerrainRoute == 1 and TerrainRoute[1].bookID == 79095 and routedDistanceSq[TerrainRoute[1]])
    update(nil,.2)
    local mini, world
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.stop == TerrainRoute[1] then
            if frame.parent == Minimap then mini = frame end
            if frame.parent == canvas then world = frame end
        end
    end
    assert(mini and world and world.number.text == mini.number.text and world.texture.path == mini.texture.path)
    SlashCmdList.QUESTLOOM("next")
    flush(Timers)
    assert(#TerrainRoute == 0 and not QL.LibraryBooks.Selected(79095))
    QL.LibraryBooks.SetAuto(false)
    QL.LibraryBooks.SetAuto(true)
    flush(Timers)
    C_Item = {GetItemCount = function(id) return id == 208185 and 1 or 0 end}
    events:OnEvent("BAG_UPDATE_DELAYED")
    flush(Timers)
    assert(#TerrainRoute == 0 and not QL.LibraryBooks.Selected(79095))
    C_Item = priorItem
    local priorMap = C_Map.GetBestMapForUnit
    local zone = 1424
    C_Map.GetBestMapForUnit = function() return zone end
    QL.LibraryBooks.SetAuto(true)
    SlashCmdList.QUESTLOOM("stop")
    zone = 1420
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    assert(QuestLoomDB.options.routePaused and QL.LibraryBooks.Selected(79095))
    SlashCmdList.QUESTLOOM("start")
    flush(Timers)
    assert(#TerrainRoute == 1 and TerrainRoute[1].bookID == 79095)
    SlashCmdList.QUESTLOOM("next")
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    assert(#TerrainRoute == 0)
    zone = 1424
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    zone = nil
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    zone = 1420
    flush(Timers)
    assert(#TerrainRoute == 1 and TerrainRoute[1].bookID == 79095, "retry when the new map becomes available")
    QL.LibraryBooks.SetAuto(false)
    flush(Timers)
    assert(#TerrainRoute == 0)
    C_Map.GetBestMapForUnit, C_QuestLog.GetNumQuestLogEntries = priorMap, priorLog
end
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
local badge = minimapMarker.elevationLabel
assert(badge.text.text == "" and #badge.arrow == 3 and badge.arrow[2].y2 > badge.arrow[2].y1)
playerZ=115
update(nil,.2)
assert(minimapMarker.elevationSymbol=="↓" and minimapMarker.elevationHint=="About 6 yd below you")
assert(badge.text.text == "" and badge.arrow[2].y2 < badge.arrow[2].y1 and badge.arrow[2].visible)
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
assert(not badge.arrow[2].visible and badge.text.text == "B", "Reused badges hide the arrow for floor labels")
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

do
    local oldMap, oldInfo, oldPosition = C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetPlayerMapPosition
    local oldQuest, oldWaypoint, oldUnit = C_QuestLog.GetInfo, C_QuestLog.GetNextWaypoint, UnitPosition
    C_Map.GetBestMapForUnit = function() return 1421 end
    C_Map.GetMapInfo = function() return {name="Silverpine Forest", mapType=3} end
    C_Map.GetPlayerMapPosition = function() return vector(.432, .409) end
    C_QuestLog.GetInfo = function() return {questID=449, title="The Deathstalkers' Report"} end
    C_QuestLog.GetNextWaypoint = function() return 1421, .4346, .409 end
    UnitPosition = nil
    rebuild()
    update(nil, .2)
    local handin = TerrainRoute[1]
    assert(handin.turnInGiver == "1:1952" and handin.floorHint:find("Downstairs") and minimapMarker.elevationSymbol == "↓")
    local preview = {art={id=1421}, stopLimit=1, GetWidth=function() return 600 end,
        GetHeight=function() return 400 end, GetFrameLevel=function() return 15 end}
    preview.player = CreateFrame("Frame", nil, preview)
    preview.player.icon = preview.player:CreateTexture()
    QL.Tracker.routeMap = preview
    QL.Tracker.RedrawRouteMap(preview)
    assert(preview.tokens[1].elevationSymbol == "↓" and preview.tokens[1].elevationLabel.visible)
    assert(preview.tokens[1].elevationLabel.arrow[2].y2 < 0)
    assert(not QL.Tracker.CanMoveDestination(handin), "The quest giver is a fixed location")
    local oldIndoors, oldExpanded = IsIndoors, QL.Tracker.ExpandedStops
    local expanded = {[handin]=true}
    QL.Tracker.ExpandedStops = function() return expanded end
    local cryptZ = 115
    UnitPosition = function() return 30,40,cryptZ,0 end
    preview.IsVisible = function() return true end
    local function CheckFloor(arrived)
        update(nil, .2)
        assert(minimapMarker.elevationLabel.visible == not arrived)
        assert(preview.tokens[1].elevationLabel.visible == not arrived)
        assert(minimapMarker.pulsing == not arrived and (not arrived or minimapMarker.alpha == 1))
    end
    CheckFloor(false)
    cryptZ = 105
    CheckFloor(true)
    CheckFloor(true)
    cryptZ = 112
    CheckFloor(false)
    -- At the back of the Sepulcher crypt, the player can see Hadrec while
    -- UnitPosition still disagrees with the approximate height.
    IsIndoors = function() return true end
    CheckFloor(true)
    CheckFloor(true)
    C_Map.GetPlayerMapPosition = function() return vector(.429, .409) end
    CheckFloor(false)
    C_Map.GetPlayerMapPosition = function() return vector(.432, .409) end
    cryptZ = nil
    CheckFloor(true)
    IsIndoors = function() return false end
    CheckFloor(false)
    local oldZoom, oldRadius = Minimap.GetZoom, C_Minimap.GetViewRadius
    cryptZ = 112
    Minimap.GetZoom = function() return 5 end
    C_Minimap.GetViewRadius = function() return 25 end
    CheckFloor(true)
    handin.elevation, handin.elevationMap = 105, 0
    C_Minimap.GetViewRadius = function() return 40 end
    Minimap.GetZoom = function() return 4 end
    CheckFloor(true)
    C_Minimap.GetViewRadius = function() return 100 end
    CheckFloor(false)
    Minimap.GetZoom, C_Minimap.GetViewRadius = oldZoom, oldRadius
    handin.elevation, handin.elevationMap = nil, nil
    IsIndoors, QL.Tracker.ExpandedStops = oldIndoors, oldExpanded
    QL.Tracker.routeMap = nil
    C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetPlayerMapPosition = oldMap, oldInfo, oldPosition
    C_QuestLog.GetInfo, C_QuestLog.GetNextWaypoint, UnitPosition = oldQuest, oldWaypoint, oldUnit
end

do
    local oldMap, oldInfo = C_Map.GetBestMapForUnit, C_Map.GetMapInfo
    local oldCount, oldPosition = C_QuestLog.GetNumQuestLogEntries, UnitPosition
    local options = QuestLoomDB.options
    local accepted, completed, faction = false, false, "Horde"
    C_Map.GetBestMapForUnit = function() return 1454 end
    C_Map.GetMapInfo = function() return {name="Orgrimmar", mapType=3} end
    C_Map.GetPlayerMapPosition = function() return vector(.557, .721) end
    C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
    C_QuestLog.IsOnQuest = function(id) return id == 97246 and accepted end
    C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 97246 and completed end
    UnitLevel = function() return 15 end
    UnitFactionGroup = function() return faction end
    UnitPosition = nil
    options.minimapInterests = true
    local function check()
        rebuild()
        update(nil, .2)
        return pin.visible and pin.point.questID == 97246
    end
    assert(check() and pin.elevationSymbol == "↑" and pin.elevationHint:find("Armory"))
    assert(#TerrainRoute == 0 and pin.point.kind == "possiblePickup" and pin.point.pickupGiverName == "Thatog")
    assert(pin.x == 16 and pin.elevationLabel.visible)
    do
        -- In Orgrimmar the header still needs city services and recipe
        -- sellers with no waypoints, no minimap and a closed world map.
        local oldWorld, oldVisible = WorldMapFrame.IsShown, Minimap.IsVisible
        local oldTown, recipes = QL.QuestieLocations.GetTownService, QL.ProfessionRoutes
        local scans, width = 0, 480
        WorldMapFrame.IsShown, Minimap.IsVisible = function() return false end, function() return false end
        local preview = {art={id=1454}, stopLimit=0, GetWidth=function() return width end,
            GetHeight=function() return 320 end, GetFrameLevel=function() return 15 end, IsVisible=function() return true end}
        preview.player = CreateFrame("Frame", nil, preview)
        preview.player.icon = preview.player:CreateTexture()
        QL.Tracker.routeMap = preview
        options.minimapServices.bank = true
        QL.QuestieLocations.GetTownService = function(kind, maps)
            assert(kind == "BANKER" and maps[1454])
            scans = scans + 1
            return {{mapID=1454, x=.25, y=.75, name="City bank"}}
        end
        local vendors = {{mapID=1454, x=.5, y=.25, label="City cook", recipeItems={{name="Soup"}, {name="Stew"}}}}
        QL.ProfessionRoutes = {Enabled=function() return true end, MinimapSites=function() return vendors end,
            ItemIcon=function() return "Recipe" end}
        update(nil, .2)
        local bank, cook = preview.serviceLayout.services[1], preview.serviceLayout.recipes[1]
        assert(bank.visible and bank.motion and bank.x == 120 and bank.y == -240 and bank.point.label == "City bank")
        assert(cook.visible and cook.x == 240 and cook.y == -80 and cook.text.text == "2")
        assert(cook.serviceIcon.path == "Recipe" and cook.level == 17 and bank.level == 17)
        width = 960
        QL.Tracker.RedrawRouteMap(preview)
        assert(scans == 1 and bank.x == 240 and cook.x == 480 and bank.width == 16)
        do
            local city = {{mapID=1458, serviceIcon="Mailbox"}, {mapID=1420, serviceIcon="Inn"}}
            vendors[1].mapID = 1458
            local function project() return .5, .5 end
            local function floorPins(surface)
                preview.aboveUndercity = surface
                O.WorldServices(preview, city, vendors, project, preview)
            end
            floorPins(false)
            local second = preview.serviceLayout.services[2]
            assert(bank.point == city[1] and second.visible and cook.visible)
            floorPins(true)
            assert(bank.point == city[2] and not second.visible and not cook.visible)
            O.WorldServices(preview, city, vendors, project)
            assert(second.visible and cook.visible, "The world map can browse the underground city")
            floorPins(true)
            floorPins(false)
            assert(bank.point == city[1] and second.visible and cook.visible, "Restore cached city pins")
        end
        options.minimapServices.bank, vendors = nil, nil
        update(nil, .2)
        assert(not bank.visible and not cook.visible)
        QL.Tracker.routeMap, QL.ProfessionRoutes = nil, recipes
        QL.QuestieLocations.GetTownService = oldTown
        WorldMapFrame.IsShown, Minimap.IsVisible = oldWorld, oldVisible
        QL.MinimapServices.Invalidate()
        update(nil, .2)
    end
    local at = pin.point
    O.Update({at}, at, 200, 1, 0, 100, 100, {{x=16, y=0}}, {}, nil, {})
    assert(pin.visible and pin.x == -16 and pin.elevationLeft, "Clear the numbered stop on the right")
    local crowd = {at}
    for i = 1, 6 do
        crowd[#crowd + 1] = {questID=i, kind="turnIn", continentID=at.continentID,
            worldX=at.worldX + i * 24, worldY=at.worldY}
    end
    O.Update(crowd, {continentID=at.continentID, worldX=at.worldX, worldY=at.worldY + 60},
        200, 1, 0, 100, 100, {}, {}, nil, {})
    assert(pin.visible and pin.point == at, "The six-pin limit must not hide the upstairs pickup")
    accepted = true
    assert(not check(), "The upstairs hint is for the pickup, never the delivery")
    accepted, completed = false, true
    assert(not check())
    completed, faction = false, "Alliance"
    assert(not check())
    faction, options.questDifficulty = "Horde", "green"
    assert(not check())
    options.questDifficulty, options.minimapInterests = nil, false
    assert(not check())
    C_QuestLog.GetQuestsOnMap = function()
        return {{questID=97246, isQuestStart=true, x=.557, y=.721, title="Meal Appeal", level=15}}
    end
    check()
    assert(#TerrainRoute == 1 and TerrainRoute[1].nativeOffer and minimapMarker.elevationSymbol == "↑")
    assert(minimapMarker.elevationLabel.visible and not pin.visible)
    UnitPosition = function() return 30, 40, 100, 1 end
    at.elevationMap = 1
    O.RememberGiver(QuestLoomDB.questGiverElevations, at.pickupGiver, at, 111, 1)
    check()
    assert(minimapMarker.elevationHint == "About 11 yd above you")
    C_Map.GetBestMapForUnit, C_Map.GetMapInfo = oldMap, oldInfo
    C_QuestLog.GetNumQuestLogEntries, UnitPosition = oldCount, oldPosition
    C_QuestLog.IsOnQuest, C_QuestLog.IsQuestFlaggedCompleted = nil, nil
end
print("Verified Thatog's upstairs minimap fallback, quest filters, pin clearance, native offer and measured height")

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
local spawnReads = 0
local originalSpawns = LibQuestieDB.Npc.spawns
LibQuestieDB.Npc.spawns = function(...)
    spawnReads = spawnReads + 1
    return originalSpawns(...)
end
rebuild()
assert(TerrainRoute[1].x == gameX and not TerrainRoute[1].spawnPlan and spawnReads == 0,
    "A valid group waypoint needs no database spawn scan")
LibQuestieDB.Npc.rank = function() return 1 end
C_QuestLog.GetQuestsOnMap = function() return {} end
rebuild()
assert(math.abs(TerrainRoute[1].x - oldX) < 1e-6 and TerrainRoute[1].targetLabel:find("Riptear") and spawnReads == 0,
    "When the native pin disappears, a local fallback should reuse the recorded location")
LibQuestieDB.Npc.spawns = originalSpawns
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
assert(inspected.mapTarget.x == TerrainRoute[1].x and inspected.sites[1].recorded
    and inspected.sites[1].detail:find("Riptear") and not QL.Tracker.expanded)
for _, point in ipairs(inspected.sites) do assert(point.questID == 99156) end
assert(TerrainRoute == uninspectedRoute and #TerrainFrames == frameCount)
assert(math.sqrt(routedDistanceSq[99156]) < 30, "The numbered row uses the nearby routed objective")
TerrainActions.preferGameMarker(99156, true)
inspected = TerrainActions.inspectQuest(99156)
assert(QuestLoomDB.options.preferGameWaypoints[99156] and inspected.source == "Game quest marker")
assert(inspected.mapTarget.x == gameX and inspected.sites[1].recorded)
assert(math.sqrt(routedDistanceSq[99156]) > 350, "The distance follows the game marker once it is the routed stop")
assert(inspected.alternatives[1]:find("historical QuestieDB sighting",1,true))
do
    local settings, priorRoute = QuestLoomDB.options, TerrainRoute
    local radius, read = C_Minimap.GetViewRadius, QL.QuestieLocations.GetObjectives
    local calls = 0
    QL.QuestieLocations.GetObjectives = function(...)
        calls = calls + 1
        return read(...)
    end
    local function Pins()
        update(nil, .2)
        local pins = {}
        for _, f in ipairs(TerrainFrames) do
            local point = rawget(f, "point")
            if f.visible and point and point.questLocation and f.parent == Minimap then
                pins[#pins+1] = f
            end
        end
        return pins
    end
    C_Minimap.GetViewRadius = function() return 100 end
    assert(not settings.minimapQuests and #Pins()==0)
    QL.Tracker.expanded = {[99156]=true}
    local site = assert(Pins()[1])
    local worldLayer = QL.Tracker.worldRouteMap
    local worldSite = assert(worldLayer.sitePins[1])
    assert(worldSite.visible and worldSite.point == site.point and worldSite.stopPortrait.creature == 1
        and worldSite.stopPortrait.visible and not worldSite.motion, "World models yield native area hover")
    canvasScale = 2
    Pins()
    assert(worldLayer.scale == .5 and math.abs(worldSite.x * worldLayer.scale - oldX * 800) < .01
        and worldSite.width == 15, "World models stay at the same location and size as the canvas zooms")
    canvasScale = 1
    local previous = QL.Tracker.expanded
    QL.Tracker.expanded = nil
    assert(#Pins()==0 and not worldSite.visible and not worldSite.stopPortrait.visible,
        "Collapsing the tracker hides extra pins")
    QL.Tracker.expanded = previous
    assert(Pins()[1]==site)
    assert(site.point.detail:find("Riptear") and site.point.label=="Rear Guard Patrol")
    assert(site.width==15 and site.alpha==.85 and math.abs(site.x + 4.2)<.01)
    local model = assert(site.stopPortrait)
    assert(site.point.single and site.portraitReady and model.creature == 1 and model.zoom == 1
        and model.visible and not site.serviceIcon.visible and model.cover == site and not model.mouseEnabled)
    local alpha = model.alpha
    time = time + .2
    assert(Pins()[1] == site and alpha ~= model.alpha, "Single model pulses on a cached minimap")
    do
        local preview = {art={id=1420}, stopLimit=1, GetWidth=function() return 600 end,
            GetHeight=function() return 400 end, GetFrameLevel=function() return 15 end}
        preview.player = CreateFrame("Frame", nil, preview)
        preview.player.icon = preview.player:CreateTexture()
        QL.Tracker.routeMap = preview
        QL.Tracker.RedrawRouteMap(preview)
        local headerSite = preview.sitePins[1]
        assert(headerSite.visible and headerSite.point == site.point and headerSite.stopPortrait.creature == 1)
        do
            local signs = {{x=headerSite.siteX, y=headerSite.siteY, spacing=6}}
            for _, phase in ipairs({{0,1}, {math.pi,.5}, {2*math.pi,0}}) do
                O.FadeNPCs(preview, signs, O.GiverAlpha(phase[1]))
                assert(math.abs(headerSite.alpha - .85*phase[2]) < .001 and headerSite.stopPortrait.visible)
            end
            signs[1].x = headerSite.siteX + 20
            O.FadeNPCs(preview, signs, 0)
            assert(headerSite.alpha == .85, "A displaced sign restores the configured NPC opacity")
        end
        do
            QL.Tracker.HoveredQuest = function() return 99156 end
            QL.Tracker.RedrawRouteMap(preview)
            local area = assert(preview.questArea)
            assert(area.visible and area.areaMap == 1420 and area.areaQuest == 99156 and area.width == 600)
            assert(headerSite.questGlow.visible and not rawget(worldSite, "questGlow") and not rawget(site, "questGlow"))
            QL.Tracker.HoveredQuest = nil
            QL.Tracker.RedrawRouteMap(preview)
            assert(area.visible and headerSite.questGlow.visible and calls == 1,
                "The open quest keeps its region when the cursor moves away")
            QuestLoomDB.options.keepQuestAreaHighlights = false
            QL.Tracker.RedrawRouteMap(preview)
            assert(not area.visible and not headerSite.questGlow.visible and calls == 1,
                "Disabling persistent highlights leaves hover-only mode")
            QuestLoomDB.options.keepQuestAreaHighlights = true
        end
        QL.MonsterIcons.SetStyle("sword")
        assert(headerSite.stopPortrait.visible and model.visible and not headerSite.serviceIcon.visible
            and not site.serviceIcon.visible, "Single destinations keep their models in sword mode")
        local oldGUID = UnitGUID
        UnitGUID = function(unit) return unit == "target" and "Creature-0-1-2-3-1-0000" end
        QL.MinimapOverlay.RefreshQuestModels()
        assert(model.unit == "target" and headerSite.stopPortrait.unit == "target" and worldSite.stopPortrait.unit == "target")
        UnitGUID = oldGUID
        QL.MinimapOverlay.RefreshQuestModels()
        assert(not model.unit and model.creature == 1 and headerSite.stopPortrait.creature == 1)
        QL.MonsterIcons.SetStyle("portrait")
        assert(headerSite.serviceIcon.path == "display-201" and site.serviceIcon.path == "display-201")
        assert(math.abs(headerSite.x - oldX * 600) < .01)
        settings.questIconSize, settings.questIconOpacity = 19, 32
        QL.Tracker.RedrawRouteMap(preview)
        assert(headerSite.width == 15 and headerSite.alpha == .32, "Keep solo models token-sized through slider changes")
        settings.questIconOpacity = 0
        QL.Tracker.RedrawRouteMap(preview)
        assert(not headerSite.visible and not headerSite.stopPortrait.visible)
        settings.questIconSize, settings.questIconOpacity = 14, 85
        QL.Tracker.RedrawRouteMap(preview)
        assert(headerSite.visible and headerSite.width == 15 and headerSite.alpha == .85)
        local function Project(p) return p.x, p.y end
        QL.DrawTrackerSites(preview, {site.point}, Project, 14, 85, {[99156]=19})
        assert(headerSite.width == 19 and headerSite.stopPortrait.cover == headerSite, "Match wider route tokens")
        local sites = {}
        for _, x in ipairs({.50,.51,.52,.69,.70}) do
            sites[#sites+1] = {x=x, y=.5, worldX=x*4200, worldY=120, continentID=1, mapID=1420,
                questID=99156, questLocation=true, npcID=23, locationKind="fight"}
        end
        QL.DrawTrackerSites(preview, sites, Project, 14, 85)
        assert(headerSite.point == sites[2] and headerSite.serviceIcon.path == "display-223"
            and headerSite.serviceIcon.visible and not headerSite.stopPortrait.visible)
        assert(headerSite.spawnCount == 3 and headerSite.badge.label.text == "×3")
        assert(preview.sitePins[2].spawnCount == 2 and headerSite.halo.width > preview.sitePins[2].halo.width)
        assert(not preview.sitePins[3] or not preview.sitePins[3].visible)
        do
            local projections = 0
            local function count(point) projections = projections+1 return point.x, point.y end
            preview.layer, preview.viewport = {x=0,y=0}, {GetWidth=function() return 300 end,GetHeight=function() return 200 end}
            preview.zoom, preview.panX, preview.panY = 2, .5, .5
            local function pan(x)
                preview.panX = x
                QL.DrawTrackerSites(preview, sites, count, 14, 85)
            end
            pan(.50)
            pan(.48)
            pan(.45)
            assert(projections == #sites and headerSite.spawnCount == 3)
            pan(.35)
            assert(projections == 2*#sites and not preview.sitePins[2].visible, "An edge crossing must refresh the cluster layout")
            pan(.50)
            assert(preview.sitePins[2].visible, "Panning back brings hidden sites into view")
            preview.layer, preview.viewport, preview.zoom, preview.panX, preview.panY = nil, nil, nil, nil, nil
        end
        preview.GetWidth = function() return 3600 end
        QL.DrawTrackerSites(preview, sites, Project, 14, 85)
        assert(preview.sitePins[5].visible and headerSite.spawnCount == 1 and not headerSite.badge.visible
            and not headerSite.halo.visible, "Zooming separates camps and clears old badges on pooled pins")
        preview.GetWidth = function() return 600 end
        local compact = {}
        for i, p in ipairs(sites) do compact[i] = {point=p, x=i, y=0} end
        sites[1].npcID = 25
        QL.MinimapOverlay.ClusterSites(compact, 14)
        assert(compact[1].spawnCount == 1 and compact[2].spawnCount == 2 and compact[4].spawnCount == 2,
            "Group only the same creature in one camp, even at continent scale")
        QL.Tracker.expanded = nil
        QL.Tracker.RedrawRouteMap(preview)
        assert(not headerSite.visible)
        do
            local previousTip, reads = GameTooltip, calls
            local hint
            local tipOwner, shown
            GameTooltip = widget({IsOwned=function(_, f) return f == tipOwner end,
                IsShown=function() return shown end, Show=function() shown=true end,
                SetOwner=function(_, f) tipOwner=f end, Hide=function() tipOwner,shown=nil,false end,
                AddLine=function(_, line) if line:find("lick to") then hint = line end end})
            preview.stopLimit = 2
            QL.Tracker.RedrawRouteMap(preview)
            local token
            for _, f in ipairs(TerrainFrames) do
                if f.parent == preview and f.visible and f.stop == TerrainRoute[2] then token = f end
            end
            assert(token and token.stop.questID == 99156 and token.frameKind == "Button")
            local tx, ty = token.previewX, token.previewY
            token:OnEnter()
            QL.Tracker.RedrawRouteMap(preview)
            QL.Tracker.RedrawRouteMap(preview)
            assert(preview.questArea.visible and token.questGlow.visible and headerSite.visible
                and headerSite.questGlow.visible and calls == reads + 1 and not QL.Tracker.expanded,
                "Hovering a folded waypoint previews its area and sites without opening it")
            assert(token.previewX == tx and token.previewY == ty, "Previewing spawns cannot move the hovered token")
            QL.Tracker.ToggleTokenGlow(preview, token)
            assert(hint:find("Highlight pinned"))
            token.previewQuests = {}
            QL.Tracker.RedrawRouteMap(preview)
            assert(shown and tipOwner == token, "Rebinding the quest list keeps the tooltip open")
            GameTooltip:Hide()
            QL.Tracker.RedrawRouteMap(preview)
            assert(shown and tipOwner == token, "Restore a dismissed tooltip during a stationary hover")
            token:OnLeave()
            assert(not shown and not tipOwner)
            QL.Tracker.RedrawRouteMap(preview)
            assert(preview.questArea.visible and headerSite.questGlow.visible and token.questGlow.visible)
            QL.Tracker.RedrawRouteMap(worldLayer)
            local world
            for _, f in ipairs(TerrainFrames) do
                if f.parent == canvas and f.visible and f.stop == token.stop then world = f end
            end
            assert(world and world.frameKind == "Button" and world.clicks[1] == "LeftButtonUp"
                and world.dragButtons[1] == "LeftButton" and world.motion)
            assert(worldLayer.questArea.visible and worldSite.questGlow.visible and world.questGlow.visible,
                "The pinned highlight follows the quest onto the world map")
            do
                local options = QuestLoomDB.options
                assert(preview.questArea.fillOpacity == 128 and preview.questArea.borderOpacity == 192)
                options.questAreaColor, options.questAreaOpacity = "Teal", 20
                for _, layer in ipairs({preview, worldLayer}) do
                    QL.Tracker.RedrawRouteMap(layer)
                    assert(layer.questArea.fillOpacity == 51 and layer.questArea.fillPath:find("AreaTeal.tga",1,true))
                end
                options.questAreaOpacity = 0
                QL.Tracker.RedrawRouteMap(preview)
                assert(not preview.questArea.visible and headerSite.questGlow.visible and token.questGlow.visible)
                options.questAreaColor, options.questAreaOpacity = "Blue", 50
                QL.Tracker.RedrawRouteMap(preview)
                assert(preview.questArea.visible and preview.questArea.fillPath:find("UI-QuestBlob-Inside",1,true))
            end
            local wx, wy = world.x, world.y
            local function ClickWorld()
                world:OnMouseDown("LeftButton")
                world:OnClick("LeftButton")
                QL.Tracker.RedrawRouteMap(preview)
            end
            world:OnEnter()
            ClickWorld()
            assert(not worldLayer.questArea.visible and not world.questGlow.visible and not worldSite.visible)
            assert(not preview.questArea.visible and not token.questGlow.visible and not headerSite.visible)
            world:OnLeave()
            world:OnEnter()
            QL.Tracker.RedrawRouteMap(worldLayer)
            assert(worldLayer.questArea.visible and worldSite.questGlow.visible and world.x == wx and world.y == wy)
            ClickWorld()
            world:OnLeave()
            QL.Tracker.RedrawRouteMap(worldLayer)
            assert(worldLayer.questArea.visible and preview.questArea.visible and calls == reads + 1)
            token:OnEnter()
            QL.Tracker.ToggleTokenGlow(preview, token)
            token:OnLeave()
            QL.Tracker.RedrawRouteMap(worldLayer)
            assert(not worldLayer.questArea.visible and not preview.questArea.visible)
            GameTooltip = previousTip
        end
        QL.Tracker.expanded = previous
        QL.Tracker.routeMap = nil
    end
    settings.questIconSize, settings.questIconOpacity = 20, 35
    assert(Pins()[1]==site and site.width==15 and site.serviceIcon.width==15 and site.alpha==.35)
    assert(worldSite.width == 15 and worldSite.alpha == .35)
    settings.questIconOpacity = 0
    assert(#Pins()==0 and not site.visible and not model.visible and not model.creature)
    settings.questIconOpacity = 85
    assert(#Pins()==1 and calls==2 and TerrainRoute==priorRoute, "Stationary style changes reuse world coordinates")
    C_Minimap.GetViewRadius = radius
    local beside = Pins()
    assert(#beside==1 and beside[1].point.detail=="Game quest marker")
    local markerX = (gameX-position.x) * 4200 * 100 / radius()
    assert(math.abs(beside[1].x-markerX)>20, "A selected location at its own numbered stop fits beside the number")
    do
        QL.areaHit = function(zone, id, x, y)
            if zone == 1420 and id == 99156 and x == gameX and y == gameY then return id end
        end
        events:OnEvent("QUEST_POI_UPDATE")
        local clipped = Pins()
        assert(#clipped == 1 and clipped[1].point.native and clipped[1].point.single,
            "Only the live game pin remains when the quest area excludes every sighting")
        local drops, spawns = LibQuestieDB.Item.npcDrops, LibQuestieDB.Npc.spawns
        LibQuestieDB.Item.npcDrops = function() return {1, 3272} end
        LibQuestieDB.Npc.spawns = function(id)
            if id == 3272 then return {[85]={{gameX*100+1,gameY*100}}} end
            return spawns(id)
        end
        events:OnEvent("QUEST_POI_UPDATE")
        local itemPin = Pins()[1]
        assert(itemPin.point.native and itemPin.portraitReady and itemPin.stopPortrait.creature == 3272,
            "A single game marker shows a nearby dropper without adding excluded spawn pins")
        LibQuestieDB.Item.npcDrops, LibQuestieDB.Npc.spawns = drops, spawns
        events:OnEvent("QUEST_POI_UPDATE")
        local sites = TerrainActions.inspectQuest(99156).sites
        for _, point in ipairs(sites) do assert(point.native and not point.recorded) end
        assert(#sites > 0 and Pins()[1] == clipped[1], "The inspector respects the quest area without disturbing the minimap")
        C_Minimap.GetViewRadius = function() return 100 end
        assert(#Pins() == 0, "The nearby historical spawn outside the quest area stays hidden")
        QL.areaHit = nil
        events:OnEvent("QUEST_POI_UPDATE")
        assert(#Pins() == 1, "Refresh spawns when the quest area changes")
    end
    do
        local original, objectives = QL.QuestieLocations.GetObjectives, C_QuestLog.GetQuestObjectives
        QL.QuestieLocations.GetObjectives = function(_, zone)
            return {{mapID=zone, x=oldX, y=oldY, name="Guard", npcID=34, locationKind="talk"}}
        end
        QL.Tracker.expanded = {[99156]=true}
        local talk = assert(Pins()[1])
        assert(talk.serviceIcon.visible and talk.serviceIcon.path:find("GossipGossipIcon") and not model.visible,
            "A single conversation marker takes precedence over a reused creature model")
        assert(worldSite.serviceIcon.visible and worldSite.serviceIcon.path == talk.serviceIcon.path)
        QL.QuestieLocations.GetObjectives = function() return {} end
        C_QuestLog.GetQuestObjectives = function() return {{type="object", text="Lever pulled", finished=false}} end
        QL.Tracker.expanded = {[99156]=true}
        Pins()
        assert(worldSite.point.native and worldSite.serviceIcon.path:find("BinderGossipIcon"),
            "A game-only object marker gets the cog")
        QL.QuestieLocations.GetObjectives, C_QuestLog.GetQuestObjectives = original, objectives
    end
    do
        local original = QL.QuestieLocations.GetObjectives
        QL.QuestieLocations.GetObjectives = function(_, zone)
            return {{mapID=zone, x=oldX, y=oldY, name="Wolf", npcID=34, locationKind="fight"},
                {mapID=zone, x=oldX-.002, y=oldY, name="Wolf", npcID=34, locationKind="fight"},
                {mapID=zone, x=oldX+.017, y=oldY, name="Bundle", locationKind="loot"}}
        end
        QL.Tracker.expanded = {[99156]=true}
        local group = Pins()
        assert(#group == 2 and group[1].serviceIcon.alpha == 1 and group[2].serviceIcon.alpha == 1,
            "Multiple sites stay steady when a pulsing pin is reused")
        assert(group[2].serviceIcon.path:find("INV_Misc_Bag"))
        assert(group[1].spawnCount == 2 and group[1].serviceIcon.path == "display-234"
            and group[1].serviceIcon.visible and not model.visible)
        assert(worldSite.spawnCount == 2 and worldSite.badge.label.text == "×2" and worldSite.serviceIcon.visible
            and not worldSite.stopPortrait.visible and worldSite.serviceIcon.path == "display-234")
        QL.MonsterIcons.SetStyle("sword")
        assert(worldSite.serviceIcon.path == QL.MonsterIcons.sword and group[2].serviceIcon.path:find("INV_Misc_Bag"))
        QL.MonsterIcons.SetStyle("portrait")
        QL.QuestieLocations.GetObjectives = original
    end
    local native, complete = C_QuestLog.GetQuestsOnMap, C_QuestLog.IsComplete
    C_QuestLog.GetQuestsOnMap = function()
        return {{questID=99157, x=.766, y=.50}, {questID=99157, x=.7661, y=.50},
            {questID=99157, x=.77, y=.52, isQuestStart=true}}
    end
    QL.Tracker.expanded = {[99156]=true,[99157]=true}
    assert(#Pins()==2, "Selected quests can combine nearby game and historical sites without duplicate icons")
    SlashCmdList.QUESTLOOM("stop")
    assert(#TerrainRoute==0 and #Pins()==2, "Personal quest pins stay visible with routing paused")
    TerrainActions.toggleWaypointAdvice()
    flush(Timers)
    assert(not QuestLoomDB.options.routePaused and #TerrainRoute > 0, "The header can resume a slash-command pause")
    TerrainActions.toggleWaypointAdvice()
    flush(Timers)
    assert(QuestLoomDB.options.routePaused and #TerrainRoute == 0 and #Pins() == 2,
        "The header pauses routing without hiding tracked quest sites")
    C_QuestLog.IsComplete = function(id) return id==99156 end
    local findTurnIn = QL.QuestieLocations.FindTurnIn
    QL.QuestieLocations.FindTurnIn = function() return {mapID=1420, x=oldX, y=oldY, giver="1:123"} end
    events:OnEvent("QUEST_LOG_UPDATE")
    assert(Pins()[1].stopPortrait.creature == 123, "An expanded turn-in shows its NPC")
    do
        local prior, npc = time, Pins()[1]
        time = math.pi/2
        assert(Pins()[1] == npc and npc.stopPortrait.alpha == 0 and npc.serviceIcon.alpha == 0,
            "A cached minimap portrait fully reveals the native turn-in even when routing is paused")
        time = math.pi
        assert(Pins()[1] == npc and npc.stopPortrait.alpha == 1 and npc.alpha == settings.questIconOpacity/100)
        local styles, enumerate = _G.POIButtonUtil, WorldMapFrame.EnumeratePinsByTemplate
        _G.POIButtonUtil = {Style={QuestComplete=2, QuestAvailable=3}}
        local nativePin = {IsForbidden=function() return false end, IsVisible=function() return true end,
            GetPosition=function() return oldX, oldY end, GetStyle=function() return 2 end}
        WorldMapFrame.EnumeratePinsByTemplate = function()
            local nextSign = nativePin
            return function()
                local result = nextSign
                nextSign = nil
                return result
            end
        end
        time = math.pi/2
        Pins()
        assert(worldSite.alpha==0 and worldSite.visible, "Native hand-in stays readable with no route numbers")
        nativePin.GetStyle = function() return 3 end
        Pins()
        assert(worldSite.alpha==0, "Offer signs get the same protection")
        _G.POIButtonUtil, WorldMapFrame.EnumeratePinsByTemplate = styles, enumerate
        Pins()
        assert(worldSite.alpha==settings.questIconOpacity/100, "Cached site recovers after native sign disappears")
        time = prior
        local layer = {GetWidth=function() return 300 end, GetHeight=function() return 200 end,
            GetFrameLevel=function() return 1 end}
        QL.DrawTrackerQuestArea(layer, 1420, {[99156]=true}, "Gold", 50)
        assert(not layer.questArea.visible, "Completed quests need no area outside the giver marker")
        QL.DrawTrackerQuestArea(layer, 1420, {[99156]=true,[99157]=true}, "Gold", 50)
        assert(layer.questArea.visible and layer.questArea.areaQuest == 99157)
    end
    QL.QuestieLocations.FindTurnIn = findTurnIn
    events:OnEvent("QUEST_LOG_UPDATE")
    local remaining = Pins()
    assert(#remaining==1 and remaining[1].point.questID==99157, "Ready quests no longer draw objective sites")
    events:OnEvent("QUEST_REMOVED", 99157)
    QL.Tracker.expanded = {[99156]=true}
    assert(#Pins()==0)
    events:OnEvent("QUEST_TURNED_IN", 99156)
    QL.Tracker.expanded = nil
    assert(#Pins()==0)
    C_QuestLog.GetQuestsOnMap, C_QuestLog.IsComplete = native, complete
    QL.QuestieLocations.GetObjectives, C_Minimap.GetViewRadius = read, radius
    settings.questIconSize = 14
    SlashCmdList.QUESTLOOM("start")
    flush(Timers)
end
TerrainActions.preferGameMarker(99156, false)
assert(not QuestLoomDB.options.preferGameWaypoints[99156])
assert(TerrainActions.inspectQuest(99156).source:find("QuestieDB"))

QuestLoomDB.options.partyQuestSort = "log"
rebuild()
assert(TerrainRoute[1].questID == 99156)
do
    -- Use the same numbered marker pool, map camera, and destination handler as the header.
    local oldCreate, oldCursor, oldControl = CreateFrame, GetCursorPosition, IsControlKeyDown
    CreateFrame = function(...)
        local f = oldCreate(...)
        return setmetatable(f, {__index=function(_, key) if key:match("^[A-Z]") then return none end end})
    end
    local preview = QL.CreateRouteMap({})
    local view = preview.viewport
    QL.Tracker.routeMap = preview
    view.GetLeft, view.GetTop, view.GetEffectiveScale = canvas.GetLeft, canvas.GetTop, canvas.GetEffectiveScale
    preview:Fit({id=TerrainRoute[1].mapID, w=600, h=400, rows=1, cols=1, tw=600, th=400, files={1}}, .75)
    local token = preview.tokens[1]
    assert(token.stop == TerrainRoute[1] and token.dragButtons[1] == "LeftButton")
    local x, y = token.previewX, token.previewY
    IsControlKeyDown = function() return false end
    GetCursorPosition = function()
        return (view:GetLeft()+x)*view:GetEffectiveScale(), (view:GetTop()-y)*view:GetEffectiveScale()
    end
    assert(preview:CursorToken() == token)
    token:OnMouseDown("LeftButton")
    x, y = view:GetWidth()*.65, view:GetHeight()*.35
    view:OnUpdate(.02)
    assert(preview.movingToken == token, "A real objective pin should follow the mouse")
    rebuild()
    QL.Tracker.RedrawRouteMap(preview)
    token:OnMouseUp("LeftButton")
    assert(not preview.movingToken and math.abs(TerrainRoute[1].x-.65)<.0001 and math.abs(TerrainRoute[1].y-.35)<.0001)
    assert(TerrainActions.inspectQuest(99156).source == "Custom farming location")
    _G.IsShiftKeyDown = function() return true end
    token:OnMouseDown("LeftButton")
    token:OnMouseUp("LeftButton")
    token:OnClick("LeftButton")
    assert(not TerrainRoute[1].movedDestination)
    _G.IsShiftKeyDown, QL.Tracker.routeMap = nil, nil
    CreateFrame, GetCursorPosition, IsControlKeyDown = oldCreate, oldCursor, oldControl
end
do
    local original = TerrainRoute[1]
    local oldCursor, oldScroll = GetCursorPosition, WorldMapFrame.ScrollContainer
    local layer, token = QL.Tracker.worldRouteMap
    canvasScale = 2
    QL.Tracker.RedrawRouteMap(layer)
    for _, f in ipairs(TerrainFrames) do
        if f.parent == canvas and f.visible and f.stop == original then token = f end
    end
    assert(token and token.scale == .5)
    local inside = false
    WorldMapFrame.ScrollContainer = {IsMouseOver=function() return inside end}
    GetCursorPosition = function()
        local scale = canvas:GetEffectiveScale()
        return (canvas:GetLeft()+.70*800)*scale, (canvas:GetTop()-.56*540)*scale
    end
    local function DragWorld()
        token:OnMouseDown("LeftButton")
        token:OnDragStart()
        assert(layer.movingToken == token)
        token:OnUpdate()
        if inside then
            -- An insertion can renumber the route while the button is held.
            table.insert(TerrainRoute, 1, {kind="vendor", questIDs={}, label="Shop", mapID=original.mapID, x=.3, y=.3})
            QL.Tracker.RedrawRouteMap(layer)
            assert(layer.movingToken == token and token.stop == original, "Keep the dragged pin through a rerank")
            table.remove(TerrainRoute, 1)
        end
        QL.Tracker.RedrawRouteMap(layer)
        assert(math.abs(token.x - .70*1600) < .001 and math.abs(token.y + .56*1080) < .001)
        token:OnDragStop()
        token:OnClick("LeftButton")
        assert(not layer.movingToken and not layer.questArea.visible)
    end
    DragWorld()
    assert(TerrainRoute[1] == original, "Cancel drops outside the scroll window even inside the zoomed canvas")
    inside = true
    TerrainActions.toggleRouteLock()
    DragWorld()
    assert(QL.Tracker.routeLock and TerrainRoute[1].x == .70)
    TerrainActions.toggleRouteLock()
    GetCursorPosition, WorldMapFrame.ScrollContainer, canvasScale = oldCursor, oldScroll, 1
    assert(math.abs(TerrainRoute[1].x - .70) < .00001 and math.abs(TerrainRoute[1].y - .56) < .00001
        and not TerrainRoute[1].spawnPlan)
    assert(TerrainActions.inspectQuest(99156).source == "Custom farming location")
    assert(math.abs(routedDistanceSq[99156] - ((position.x-.70)*4200)^2 - ((position.y-.56)*2800)^2) < .01)
    rebuild()
    assert(TerrainRoute[1].x == .70, "Routine refresh preserves the farming spot")
    TerrainActions.rebuild()
    flush(Timers)
    assert(TerrainRoute[1].x == .70 and TerrainRoute[1].y == .56, "Recalculate keeps manual destinations")
    TerrainActions.makeNext(99157, true)
    assert(TerrainRoute[1].questID == 99157 and TerrainRoute[2].x == .70)
    TerrainActions.makeNext(99157, false)
    QL.Tracker.RedrawRouteMap(layer)
    _G.IsShiftKeyDown = function() return true end
    token:OnMouseDown("LeftButton")
    token:OnClick("LeftButton")
    _G.IsShiftKeyDown = nil
    assert(TerrainRoute[1].x == original.x and TerrainRoute[1].y == original.y)
end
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
do
    local shown, lockdown = WorldMapFrame.IsShown, _G.InCombatLockdown
    local combat = true
    WorldMapFrame.IsShown = function() return false end
    _G.InCombatLockdown = function() return combat end
    loadedPOI = 1413
    rebuild()
    assert(TerrainRoute[1].kind == "turnIn" and loadedPOI == 1413 and contextWrites == 0)
    combat = false
    events:OnEvent("PLAYER_REGEN_ENABLED")
    flush(Timers)
    assert(loadedPOI == 1420 and contextWrites == 1)
    WorldMapFrame.IsShown, _G.InCombatLockdown = shown, lockdown
end
print("Verified both overlays with Blizzard, QuestieDB and Questie, and combat-safe POI reads")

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
assert(candlePin and candlePin.number.text == "1+" and math.abs(candlePin.x) < .001)
assert(candlePin.texture.path:find("TempPortraitAlphaMask") and candlePin.number.color[1] == 0)
assert(candlePin.width == 19 and candlePin.height == 19 and candlePin.number.flags == "" and candlePin.number.height == 12)
position.y = .470
update(nil, .2)
assert(math.abs(candlePin.x) < .001 and candlePin.y > 0, "Item waypoint stays on the trail endpoint")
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
assert(candlePin.texture.path:find("TempPortraitAlphaMask") and candlePin.number.point[5] == 0)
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
print("Verified the centered item badge, true trail target, small-rim placement, bag update, and summoning grace")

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
do
    local l, r, t, b = QL.Tracker.ParentBounds(1458, 1420)
    assert(math.abs(l - .6) < .001 and math.abs(r - 1) < .001 and math.abs(t - .3) < .001 and math.abs(b - .7) < .001)
    assert(not QL.Tracker.ParentBounds(91003, 1420))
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
QuestLoomDB.options.trackerMapStops = 2
do
    local locations, options = QL.QuestieLocations, QuestLoomDB.options
    local oldClass, oldLevel, oldGUID = UnitClass, UnitLevel, UnitGUID
    local oldService, oldSpecialty = locations.GetTownService, locations.CreatureSpecialty
    local level, visits, ready, npc = 13, 0
    UnitClass = function() return "Mage", "MAGE" end
    UnitLevel = function() return level end
    UnitGUID = function(unit) if unit == "npc" and npc then return "Creature-0-1-2-3-" .. npc .. "-0000" end end
    local sites = {}
    for i, title in ipairs({"Mining Trainer", "Priest Trainer", "Mage Trainer", "Mage Trainer"}) do
        sites[i] = {mapID=1420, x=.30+i*.01, y=i==3 and .95 or .50, name="Trainer "..i, specialty=title, npcID=i}
    end
    locations.CreatureSpecialty = function(id) return sites[id].specialty end
    locations.GetTownService = function(kind, maps, callback)
        if kind ~= "TRAINER" then return oldService(kind, maps, callback) end
        assert(maps[1420])
        visits = visits + 1
        if not ready then ready = callback return end
        return sites
    end
    local function trainer()
        local match
        for _, entry in ipairs(TerrainRoute) do
            if entry.kind == "trainer" then assert(not match) match = entry end
        end
        return match
    end
    local function ding(value)
        level = value
        events:OnEvent("PLAYER_LEVEL_UP", value)
        flush(Timers)
    end
    rebuild()
    assert(options.classTrainerRouting and not trainer() and visits == 0)
    ding(14)
    assert(ready and not trainer())
    ready()
    flush(Timers)
    assert(trainer() == TerrainRoute[1] and trainer().npcID == 4)
    TerrainActions.skip()
    flush(Timers)
    assert(not trainer())
    TerrainActions.rebuild()
    flush(Timers)
    assert(trainer())
    ding(15)
    assert(not trainer())
    ding(16)
    npc = 1
    events:OnEvent("TRAINER_SHOW")
    flush(Timers)
    assert(trainer() and not QuestLoomDB.lastClassTrainerLevel)
    npc = 3
    events:OnEvent("TRAINER_SHOW")
    flush(Timers)
    assert(not trainer() and QuestLoomDB.lastClassTrainerLevel == 16)
    local services = {
        {"Frostbolt", "available", 0, 16, "Rank 3"},
        {"Fireball", "unavailable", 0, 17, "Rank 4"},
    }
    _G.GetNumTrainerServices = function() return #services end
    _G.GetTrainerServiceInfo = function(i) return unpack(services[i]) end
    _G.GetTrainerServiceCost = function() return 200 end
    events:OnEvent("TRAINER_UPDATE")
    flush(Timers)
    assert(#trainer().training == 1 and trainer().training[1].name == "Frostbolt Rank 3")
    ding(17)
    assert(#trainer().training == 2 and trainer().training[2].check)
    services = {{"Fireball", "Rank 4", "available"}, {"Frostbolt", "Rank 3", "used"}}
    events:OnEvent("TRAINER_UPDATE")
    flush(Timers)
    assert(#trainer().training == 1 and trainer().training[1].name == "Fireball Rank 4")
    services = {}
    _G.GetTrainerServiceTypeFilter = function() return false end
    events:OnEvent("TRAINER_UPDATE")
    flush(Timers)
    assert(trainer(), "Hiding available skills cannot clear the trainer")
    _G.GetTrainerServiceTypeFilter = function() return true end
    events:OnEvent("TRAINER_UPDATE")
    flush(Timers)
    assert(not trainer())
    _G.GetNumTrainerServices, _G.GetTrainerServiceInfo = nil, nil
    _G.GetTrainerServiceCost, _G.GetTrainerServiceTypeFilter = nil, nil
    QuestLoomDB.trainerSkills = nil
    ding(18)
    assert(trainer())
    options.classTrainerRouting = false
    rebuild()
    assert(not trainer())
    options.classTrainerRouting, QuestLoomDB.lastClassTrainerLevel = true, nil
    locations.GetTownService, locations.CreatureSpecialty = oldService, oldSpecialty
    UnitClass, UnitLevel, UnitGUID = oldClass, oldLevel, oldGUID
end
print("Verified class trainer detours, async data, even levels, skipping and visits")
do
    local options, locations = QuestLoomDB.options, QL.QuestieLocations
    local getInventory, service = QL.QuestItems.Get, locations.GetTownService
    local state = {bagsKnown=true, pickups={}, bankQuests={}}
    QL.QuestItems.Get = function() return state end
    local ready, sites
    locations.GetTownService = function(kind, maps, callback)
        if kind ~= "BANKER" then return service(kind, maps, callback) end
        assert(not maps)
        ready = callback
        return sites
    end
    local function visit()
        local result
        for i, entry in ipairs(TerrainRoute) do
            if entry.kind == "bank" then assert(not result) result = i end
        end
        return result
    end
    local function changed()
        inventoryChanged(state)
        flush(Timers)
    end
    rebuild()
    assert(options.bankRouting and not visit() and not ready)
    local id = TerrainRoute[1].questIDs[1]
    local item = {id=777, name="Stored hides", pickup=4, quests={[id]={required=6,collect=6}}, bags=2,bank=8}
    state.pickups, state.bankQuests = {item}, {[id]={items={{item=item,count=4}}}}
    changed()
    assert(ready and not visit())
    sites = {
        {name="Remote banker",mapID=91003,x=.5,y=.5,npcID=101},
        {name="Far banker",mapID=1421,x=.9,y=.95,npcID=102},
        {name="Local banker",mapID=1420,x=.32,y=.50,npcID=103},
    }
    ready()
    flush(Timers)
    assert(visit() == 1 and TerrainRoute[1].npcID == 103 and TerrainRoute[2].questIDs[1] == id)
    assert(TerrainRoute[1].detail == "Withdraw 4 × Stored hides" and #TerrainRoute[1].questIDs == 0)
    local originalWithdraw, selected = QL.BankRoute.Withdraw
    QL.BankRoute.Withdraw = function(waypoint, ignored)
        assert(ignored == QuestLoomDB.skipped and waypoint.bankItems[1].id == 777 and waypoint.bankItems[1].count == 4)
        selected = waypoint
    end
    TerrainActions.withdrawBank(TerrainRoute[1])
    assert(selected == TerrainRoute[1])
    QL.BankRoute.Withdraw = originalWithdraw
    TerrainActions.skip()
    flush(Timers)
    changed()
    assert(not visit() and not QuestLoomDB.skipped[id])
    TerrainActions.rebuild()
    flush(Timers)
    assert(visit() == 1)
    item.pickup, item.bags = 2, 4
    changed()
    assert(TerrainRoute[1].detail == "Withdraw 2 × Stored hides")
    options.bankRouting = false
    TerrainActions.sortChanged()
    assert(not visit())
    options.bankRouting = true
    TerrainActions.sortChanged()
    assert(visit())
    state.pickups, state.bankQuests = {}, {}
    changed()
    assert(not visit() and TerrainRoute[1].questIDs[1] == id)
    do
        local oldSort, oldAreas, complete = options.partyQuestSort, options.trackerAllAreas, C_QuestLog.IsComplete
        options.partyQuestSort, options.trackerAllAreas = "items", true
        state.turnIns, state.turnInsChanged = {[92003]="bags", [id]="bank"}, true
        state.pickups, state.bankQuests = {item}, {[id]={items={{item=item,count=2}}}}
        changed()
        assert(TerrainRoute[1].questID == 92003 and visit() == 2, "Deliver carried items before visiting the bank")
        for _, entry in ipairs(TerrainRoute) do assert(entry.questID ~= id, "Do not farm the banked items") end
        local savedSites = sites
        sites = {}
        rebuild()
        assert(not visit() and #TerrainRoute == 4, "Keep the objective when there is no reachable banker")
        sites = savedSites
        options.bankRouting = false
        TerrainActions.sortChanged()
        assert(not visit() and #TerrainRoute == 4 and TerrainRoute[1].questID == 92003)
        options.bankRouting = true
        C_QuestLog.IsComplete = function(q) return q == id or complete(q) end
        changed()
        assert(visit() == 2 and TerrainRoute[3].questID == id, "The banker must precede the hand-in")
        state.pickups, state.bankQuests, state.turnIns = {}, {}, {[id]="bags"}
        changed()
        assert(not visit() and TerrainRoute[1].questID == id and TerrainRoute[1].kind == "turnIn")
        state.turnIns = {[92003]="bags"}
        changed()
        assert(TerrainRoute[1].questID == 92003, "Carried deliveries refresh independently of bank pickups")
        options.partyQuestSort, options.trackerAllAreas, C_QuestLog.IsComplete = oldSort, oldAreas, complete
        state.turnIns, state.turnInsChanged = nil, nil
        rebuild()
    end
    -- A delivery can lack a mapped objective. Remember the bank on a visit
    -- and combine its withdrawals even without the service database.
    local panel, oldGuid, oldName = QL.BankWindow.GetPersonalPanel, UnitGUID, UnitName
    QL.BankWindow.GetPersonalPanel = function() return {} end
    UnitGUID = function() return "Creature-0-1-2-3-104-0000" end
    UnitName = function() return "Remembered banker" end
    local db = {options={bankRouting=true}, skipped={[91999]=true}}
    local function project(m,x,y) return {mapID=m,x=x,y=y} end
    local start = project(1420,.3,.5)
    local second = {id=778,name="Orb",pickup=1,quests={[id]={required=1,collect=0}},bags=0,bank=2}
    item.quests[91999] = {required=4,collect=4}
    item.pickup = 6
    state.pickups, state.bankQuests, state.bankLive = {item,second}, {[id]={},[91999]={}}, true
    sites = {}
    QL.BankRoute.InventoryChanged(state, db, function() return start end)
    QL.BankWindow.GetPersonalPanel, UnitGUID, UnitName = panel, oldGuid, oldName
    local solo = {}
    QL.BankRoute.Insert(solo, start, db, project)
    assert(#solo == 1 and solo[1].npcID == 104 and solo[1].detail == "Withdraw 2 × Stored hides\nWithdraw 1 × Orb")
    assert(solo[1].bankItems[1].count == 2 and solo[1].bankItems[2].count == 1)
    db.skipped[id] = true
    local skippedRoute = {}
    QL.BankRoute.Insert(skippedRoute, start, db, project)
    assert(#skippedRoute == 0)
    state.pickups, state.bankQuests, state.bankLive = {}, {}, false
    changed()
    QL.QuestItems.Get, locations.GetTownService = getInventory, service
end
print("Verified one personal bank stop, service lookup, skipping, updated withdrawals and removal")
do
    local options, oldPoints, oldEnum = QuestLoomDB.options, waypoints, Enum
    local best, info, rect, locate = C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetMapRectOnMap, C_Map.GetMapInfoAtPosition
    local live, oldAreas = 1413, options.trackerAllAreas
    mapBounds[1413], mapBounds[1442], mapBounds[91004] = mapBounds[1420], mapBounds[1421], mapBounds[1458]
    Enum = {UIMapType={Zone=3, Micro=5}}
    C_Map.GetBestMapForUnit = function() return live end
    C_Map.GetMapInfo = function(id)
        if id == 91004 then return {name="Crossroads inn", mapType=5, parentMapID=1413} end
        if id == 1413 then return {name="The Barrens", mapType=3, parentMapID=1414} end
        if id == 1442 then return {name="Stonetalon Mountains", mapType=3} end
        return info(id)
    end
    C_Map.GetMapRectOnMap = function(id, parent)
        if id == 1413 and parent == 1414 then return .2, .6, .3, .7 end
    end
    C_Map.GetMapInfoAtPosition = function(id, x, y)
        if id == 1414 then return {mapID=x < .34 and y < .38 and 1442 or 1413} end
    end
    waypoints = {{1442,.42,.5}, {1413,.62,.39}, {1442,.25,.5}, {1413,.309,.044}, {91004,.7,.5}}
    options.trackerAllAreas = nil
    rebuild()
    assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92002 and TerrainRoute[2].questID == 92005,
        "Keep a local turn-in and child map, excluding remote objectives, deliveries and projected Stonetalon pins")
    do
        local db, log = QL.QuestieLocations, C_QuestLog
        local check = db.ChainReturns
        local revision, saved = db.PrerequisiteRevision, options.customRoute
        options.customRoute = {["quest:92003:turnIn"]=1, ["quest:92002:turnIn"]=2}
        db.PrerequisiteRevision = function() return 1 end
        db.ChainReturns = function() return false end
        rebuild()
        assert(options.customRoute["quest:92003:turnIn"] == 1, "Keep the remote rank while building the chain index")
        db.PrerequisiteRevision = function() return 2 end
        db.ChainReturns = function(id) return id == 92003 end
        rebuild()
        assert(TerrainRoute[1].questID == 92003, "Restore the returning chain at the original dragged rank")
        db.PrerequisiteRevision, options.customRoute = revision, saved
        rebuild()
        assert(#TerrainRoute == 3 and TerrainActions.inspectQuest(92003).mapTarget.mapID == 1442,
            "Admit the returning chain without opening the rest of Stonetalon")
        db.ChainReturns = check
        rebuild()
        local chain, linked = db.ChainPickups, db.AcceptedFollowUps
        local max, on, done, native = log.GetMaxNumQuestsCanAccept, log.IsOnQuest, log.IsQuestFlaggedCompleted, log.GetQuestsOnMap
        local oldStrategies, oldSort = options.sortThen, options.partyQuestSort
        local capacity, turned, accepted = 5, false, false
        options.partyQuestSort, options.sortThen = "route", {"distance"}
        log.GetMaxNumQuestsCanAccept = function() return capacity end
        log.IsOnQuest = function(id) return waypoints[id-92000] ~= nil end
        log.IsQuestFlaggedCompleted = function(id) return turned and id == 92002 end
        db.ChainPickups = function(parents, include, inRegion)
            if #parents == 0 then return {} end
            assert(#parents == 1 and parents[1].questID == 92002 and not inRegion({mapID=1442,x=.45,y=.50}))
            assert(include(92006) and include(92007))
            return {
                {id=92006, rank=1, title="Ratchet follow-up", point={mapID=1413, x=.62, y=.39}},
                {id=92007, rank=1, title="Crossroads follow-up", point={mapID=1413, x=.52, y=.30}},
            }
        end
        rebuild()
        local function CheckProjection()
            local hub, away
            for i, entry in ipairs(TerrainRoute) do
                if entry.questID == 92002 then hub = i end
                if entry.questID == 92007 then away = i end
            end
            assert(hub and TerrainRoute[hub].pickups[1].chainParent == 92002)
            assert(not TerrainActions.inspectQuest(92006).canMakeNext)
            return hub, away
        end
        local _, extra = CheckProjection()
        assert(#TerrainRoute == 2 and not extra, "A full log gains one slot at the hand-in")
        capacity = 6
        rebuild()
        local hub, away = CheckProjection()
        assert(#TerrainRoute == 3 and away > hub, "A separate giver must follow the turn-in")
        TerrainActions.toggleRouteLock()
        assert(#QL.Tracker.routeLock.pickups == 0, "Do not freeze predicted offers in a lock")
        rebuild()
        CheckProjection()
        db.AcceptedFollowUps = function(previous, candidates)
            return {[92006]=previous[92002] and candidates[92006]}
        end
        log.GetQuestsOnMap = function()
            return turned and not accepted and {{questID=92006,title="Ratchet follow-up",x=.62,y=.39,isQuestStart=true}} or {}
        end
        turned, waypoints[2] = true, {1442,.41,.51}
        events:OnEvent("QUEST_TURNED_IN", 92002)
        flush(Timers)
        assert(#TerrainRoute == 2 and TerrainActions.inspectQuest(92006).canMakeNext and
            not TerrainActions.inspectQuest(92007).canMakeNext, "Replace guesses with the confirmed pickup while locked")
        TerrainActions.makeNext(92006, true)
        assert(TerrainRoute[1].questID == 92006 and TerrainRoute[1].manualNext)
        accepted, waypoints[6] = true, {1413,.56,.44}
        events:OnEvent("QUEST_ACCEPTED", 92006)
        flush(Timers)
        local stage
        for _, entry in ipairs(TerrainRoute) do if entry.questID == 92006 then stage = entry end end
        assert(#TerrainRoute == 2 and stage and stage.kind == "objective" and stage.x == .56)
        waypoints[2], waypoints[6] = {1413,.62,.39}, nil
        db.ChainPickups, db.AcceptedFollowUps = chain, linked
        log.GetMaxNumQuestsCanAccept, log.IsOnQuest, log.IsQuestFlaggedCompleted, log.GetQuestsOnMap = max, on, done, native
        options.partyQuestSort, options.sortThen = oldSort, oldStrategies
        TerrainActions.toggleRouteLock()
    end
    options.trackerAllAreas = true
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 5, "All areas restores cross-zone planning")
    TerrainActions.toggleRouteLock()
    options.trackerAllAreas = false
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92002)
    live = 1442
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92001 and TerrainRoute[2].questID == 92003,
        "A locked route follows region changes without reordering the remaining local stops")
    live = 1420
    TerrainTick()
    assert(#TerrainRoute == 0, "A late map change into an empty region must not fall back to remote quests")
    C_Map.GetBestMapForUnit, C_Map.GetMapInfo, C_Map.GetMapRectOnMap, C_Map.GetMapInfoAtPosition = best, info, rect, locate
    Enum, waypoints, options.trackerAllAreas = oldEnum, oldPoints, oldAreas
    mapBounds[1413], mapBounds[1442], mapBounds[91004] = nil, nil, nil
    TerrainActions.toggleRouteLock()
end
do
    local originalPoints, originalComplete = waypoints, C_QuestLog.IsComplete
    waypoints = {{1420, .95, .5}, {1420, .40, .5}, {1420, .55, .5}}
    C_QuestLog.IsComplete = function() return true end
    C_QuestLog.HaveQuestRewardData = function() return true end
    _G.GetQuestLogRewardMoney = function(id) return ({1000, 700, 0})[id - 92000] end
    _G.GetNumQuestLogRewards = function() return 0 end
    _G.GetNumQuestLogChoices = function() return 0 end
    QuestLoomDB.options.partyQuestSort = "gold"
    rebuild()
    assert(#TerrainRoute == 3 and TerrainRoute[1].questID == 92002 and TerrainRoute[2].questID == 92001)
    assert(TerrainRoute[1].estimate.gold and TerrainRoute[1].estimate.rate > TerrainRoute[2].estimate.rate)
    assert(TerrainRoute[3].estimate.rate == 0 and TerrainActions.inspectQuest(92002).reason:find("/hr", 1, true))
    position.x = .94
    time = time + 4
    TerrainTick()
    assert(TerrainRoute[1].questID == 92001, "Approaching the larger payout changes the best gold rate")
    position.x = .30
    waypoints, C_QuestLog.IsComplete = originalPoints, originalComplete
    C_QuestLog.HaveQuestRewardData, _G.GetQuestLogRewardMoney, _G.GetNumQuestLogRewards, _G.GetNumQuestLogChoices = nil, nil, nil, nil
end
do
    local originalPoints, originalComplete = waypoints, C_QuestLog.IsComplete
    local originalObjectives, originalReward = C_QuestLog.GetQuestObjectives, C_QuestLog.GetQuestLogRewardXP
    local originalTurnIn = QL.QuestieLocations.FindTurnIn
    waypoints = {{1420,.440,.5}, {1420,.521,.5}, {1420,.601,.5}, {1420,.70,.5}, {1420,.346,.5}}
    C_QuestLog.IsComplete = function() return false end
    C_QuestLog.GetQuestObjectives = function(id)
        return {{type="item", numFulfilled=0, numRequired=id == 92005 and 6 or 1}}
    end
    C_QuestLog.GetQuestLogRewardXP = function(id) return (92006 - id) * 320 end
    QL.QuestieLocations.FindTurnIn = function() return {mapID=1420, x=.44, y=.5} end
    QuestLoomDB.options.partyQuestSort = "xp"
    rebuild()
    assert(#TerrainRoute == 5 and TerrainRoute[1].questID == 92001
        and TerrainRoute[1].estimate.rate > 320 * 60 / 180,
        "A small detour saving doesn't justify delaying XP for a slow nearby objective")
    TerrainActions.makeNext(92001, true)
    assert(TerrainRoute[1].questID == 92001 and TerrainRoute[1].manualNext)
    TerrainActions.makeNext(92001, false)
    QuestLoomDB.options.partyQuestSort = "log"
    rebuild()
    assert(TerrainRoute[1].questID == 92001 and TerrainRoute[5].questID == 92005)
    waypoints, C_QuestLog.IsComplete = originalPoints, originalComplete
    C_QuestLog.GetQuestObjectives, C_QuestLog.GetQuestLogRewardXP = originalObjectives, originalReward
    QL.QuestieLocations.FindTurnIn = originalTurnIn
end
rebuild()
assert(#TerrainRoute == 4 and TerrainRoute[2].questID == 92002 and TerrainRoute[3].questID == 92003)

do
    local options, router = QuestLoomDB.options, QL.Router
    local optimize, calls = router.Optimize, 0
    router.Optimize = function(...)
        calls = calls + 1
        return optimize(...)
    end
    assert(not QL.Tracker.routeLock)
    local objectives, originalX = C_QuestLog.GetQuestObjectives, waypoints[1][2]
    C_QuestLog.GetQuestObjectives = function() return {{type="item", numFulfilled=0, numRequired=3}} end
    TerrainActions.toggleRouteLock()
    waypoints[1][2] = .85
    options.partyQuestSort = "route"
    rebuild()
    assert(TerrainRoute[1].questID == 92001 and TerrainRoute[4].questID == 92004 and calls == 0)
    assert(TerrainRoute[1].x == originalX, "A routine refresh should keep the farming site")
    C_QuestLog.GetQuestObjectives, waypoints[1][2] = objectives, originalX
    local dragged, target = TerrainRoute[4], TerrainRoute[1]
    rebuild()
    assert(dragged ~= TerrainRoute[4] and target ~= TerrainRoute[1])
    TerrainActions.moveWaypoint(dragged, target, false)
    rebuild()
    assert(TerrainRoute[1].questID == 92004 and TerrainRoute[2].questID == 92001 and not options.customRoute)
    local complete = C_QuestLog.IsComplete
    C_QuestLog.IsComplete = function(id) return id == 92001 or complete(id) end
    rebuild()
    assert(TerrainRoute[1].questID == 92004 and TerrainRoute[2].questID == 92002
        and TerrainRoute[4].questID == 92001 and TerrainRoute[4].kind == "turnIn")
    C_QuestLog.IsComplete = complete
    local vendor, recipes = QL.VendorRoute.Insert, QL.ProfessionRoutes.Insert
    local function InsertShop(kind)
        return function(stops)
            local shop = {}
            for key, value in pairs(stops[1]) do shop[key] = value end
            shop.kind, shop.questIDs, shop.questID, shop.label = kind, {}, nil, kind
            shop.recipeItems, shop.vendorFree = {}, 3
            table.insert(stops, 2, shop)
        end
    end
    QL.VendorRoute.Insert, QL.ProfessionRoutes.Insert = InsertShop("vendor"), InsertShop("recipe")
    rebuild()
    rebuild()
    assert(#TerrainRoute == 6 and TerrainRoute[1].questID == 92004 and TerrainRoute[2].kind == "recipe"
        and TerrainRoute[3].kind == "vendor" and TerrainRoute[4].questID == 92002)
    TerrainActions.moveWaypoint(TerrainRoute[2], TerrainRoute[6], true)
    rebuild()
    assert(TerrainRoute[6].kind == "recipe" and TerrainRoute[1].questID == 92004)
    QL.VendorRoute.Insert, QL.ProfessionRoutes.Insert = vendor, recipes
    rebuild()
    assert(#TerrainRoute == 4 and calls == 0)
    TerrainActions.rebuild()
    flush(Timers)
    assert(QL.Tracker.routeLock and calls > 0, "Explicit Recalculate replaces the locked order")
    calls = 0
    rebuild()
    assert(calls == 0 and QL.Tracker.routeLock)
    local oldCombat = _G.UnitAffectingCombat
    _G.UnitAffectingCombat = function() return true end
    events:OnEvent("PLAYER_REGEN_DISABLED")
    TerrainActions.rebuild()
    flush(Timers)
    assert(calls == 0 and QL.Tracker.routeLock.refresh)
    _G.UnitAffectingCombat = oldCombat
    events:OnEvent("PLAYER_REGEN_ENABLED")
    flush(Timers)
    assert(calls > 0 and QL.Tracker.routeLock and not QL.Tracker.routeLock.refresh)
    calls = 0
    TerrainActions.toggleRouteLock()
    assert(not QL.Tracker.routeLock and calls > 0)
    router.Optimize, options.partyQuestSort = optimize, "log"
    rebuild()
end

do
    local originalPoints, complete, follows = waypoints, C_QuestLog.IsComplete, QL.QuestieLocations.AcceptedFollowUps
    waypoints = {{1420,.45,.5}, {1420,.75,.5}, {1420,.90,.5}, {1420,.32,.5}}
    C_QuestLog.IsComplete = function(id) return id == 92004 end
    QL.QuestieLocations.AcceptedFollowUps = function(previous, candidates)
        return {[92005] = candidates[92005] and previous[92004]}
    end
    rebuild()
    TerrainActions.toggleRouteLock()
    events:OnEvent("QUEST_TURNED_IN", 92004)
    local info = C_QuestLog.GetInfo
    C_QuestLog.GetInfo = function(i) if i ~= 4 then return info(i) end end
    waypoints[5], waypoints[6] = {1420,.60,.5}, {1420,.38,.5}
    events:OnEvent("QUEST_ACCEPTED", 92005)
    events:OnEvent("QUEST_ACCEPTED", 92006)
    flush(Timers)
    local function Check()
        assert(#TerrainRoute == 5 and QL.Tracker.routeLock)
        for i, id in ipairs({92001,92005,92002,92003,92006}) do
            assert(TerrainRoute[i].questID == id, "Unexpected locked quest at " .. i .. ": " .. TerrainRoute[i].questID)
        end
    end
    Check()
    position.x = .65
    rebuild()
    Check()
    position.x = .30
    waypoints, C_QuestLog.IsComplete, QL.QuestieLocations.AcceptedFollowUps = originalPoints, complete, follows
    C_QuestLog.GetInfo = info
    TerrainActions.toggleRouteLock()
end

local function WorldTrailOn(id)
    viewedMap = id
    update(nil, .2)
    local dots, pins = {}, {}
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == canvas then
            if type(frame.stop) == "table" then
                pins[frame.index] = frame
            elseif type(frame.color) == "table" then
                assert(math.abs(frame.x) <= 400 and math.abs(frame.y) <= 270, "No dots beyond the canvas")
                dots[#dots + 1] = frame
            end
        end
    end
    return dots, pins
end
do
    local options, locations = QuestLoomDB.options, QL.QuestieLocations
    local original, calls = locations.GetTownService, 0
    locations.GetTownService = function(kind, maps)
        assert(kind == "BANKER")
        calls = calls + 1
        if not maps[1458] then return {} end
        local banks = {}
        for i = 1, 8 do banks[i] = {name="Bank "..i, mapID=1458, x=i/10, y=.25} end
        -- One on the city waypoint and one inside the old edge padding.
        banks[7].y, banks[8].x = .5, .0025
        return banks
    end
    options.minimapServices.bank = true
    WorldTrailOn(1458)
    local pins = QL.Tracker.worldRouteMap.serviceLayout.services
    assert(#pins == 8 and pins[8].visible and pins[1].x == 80 and pins[1].point.label == "Bank 1")
    assert(pins[1].motion and pins[1].serviceIcon.path:find("INV_Misc_Bag"))
    assert(pins[7].x == 560 and pins[7].y == -270 and pins[8].x == 2, "Exact coordinates near tokens and edges")
    local layer = QL.Tracker.worldRouteMap
    local crowded = {
        {serviceKind="trainer", serviceIcon="Book", x=.5, y=.5},
        {serviceKind="bank", serviceIcon="Bag", x=.51, y=.5},
    }
    local function project(point) return point.x, point.y end
    layer.playerX, layer.playerY = .5, .5
    QL.MinimapOverlay.WorldServices(layer, crowded, nil, project)
    assert(pins[1].x == 400 and pins[2].x == 408 and pins[1].y == -270 and pins[2].y == -270)
    layer.playerX, layer.playerY = .8, .8
    QL.MinimapOverlay.WorldServices(layer, crowded, nil, project)
    assert(pins[1].x == 400 and pins[2].x == 408 and pins[1].y == -270 and pins[2].y == -270)
    local lookups = calls
    canvasScale = 2
    WorldTrailOn(1458)
    assert(pins[1].x == 160 and pins[1].width == 16 and calls == lookups, "Browsing must not evict local services")
    assert(pins[7].x == 1120 and pins[7].y == -540 and pins[8].x == 4)
    canvasScale = 1
    WorldTrailOn(1420)
    assert(not pins[1].visible and not pins[8].visible)
    WorldTrailOn(1458)
    assert(pins[1].visible)
    options.worldMapWaypoints = false
    local hiddenDots, hiddenPins = WorldTrailOn(1458)
    assert(pins[1].visible and #hiddenDots == 0 and not next(hiddenPins))
    assert(pins[7].x == 560 and pins[7].y == -270, "Waypoint visibility cannot change bank coordinates")
    options.worldMapWaypoints = true
    options.minimapServices.bank = nil
    WorldTrailOn(1458)
    assert(not pins[1].visible and not pins[8].visible)
    locations.GetTownService = original
    QL.MinimapServices.Invalidate()
    options.trailSpacing, options.trailSize, options.trailPulse, options.trailOpacity = 200, 150, false, 62
    local dots = WorldTrailOn(1420)
    assert(dots[1].alpha == .62 and dots[1].width == 6.75 and math.abs(dots[2].x - dots[1].x - 20) < .01)
    options.trailSpacing, options.trailSize, options.trailPulse, options.trailOpacity = 100, 100, true, 100
end
local function HearthPin(parent)
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == parent and type(frame.info) == "table" and frame.info.atPlayer then
            return frame
        end
    end
end
do
    local locations, oldPoints = QL.QuestieLocations, waypoints
    local probe, checks = locations.InQuestArea, 0
    waypoints = {{1420,.45,.5}, {1420,.6,.5}, {1421,.42,.5}, {1420,.597,.5}, {1420,.8,.5}}
    locations.InQuestArea = function(id, at)
        assert(id ~= 92002 and id ~= 92003, "Do not probe ready quests")
        checks = checks + 1
        return (id == 92004 or id == 92005) and at.x == .30
    end
    rebuild()
    assert(objectiveProximity[92004] == 0 and objectiveProximity[92005] == 0 and not objectiveProximity[92001],
        "Overlapping quest areas open independently of the first stop and the distance to each marker")
    assert(routedDistanceSq[92004] > 290^2 and TerrainRoute[1].questID == 92001 and not TerrainRoute[1].inSearchArea,
        "Keep the real distance and trail to the first waypoint")
    local before = checks
    TerrainTick()
    assert(checks == before and objectiveProximity[92004] == 0, "Reuse area checks while stationary")
    position.x = .31
    TerrainTick()
    assert(not objectiveProximity[92004] and not objectiveProximity[92005], "Clear area hits on departure")
    local range = QuestLoomDB.options.trackerDetailRangeMeters
    QuestLoomDB.options.trackerDetailRangeMeters, position.x, before = 0, .30, checks
    TerrainTick()
    assert(checks == before and not objectiveProximity[92004], "Manual only skips area checks")
    local options, social = QuestLoomDB.options, QL.SocialReactions
    local oldTransport = QL.Transit.OnTransport
    QL.Transit.OnTransport = function() return false end
    local oldPack, oldAuto, oldCollapsed = social.VoicePack, options.autoNarrateQuests, options.trackerCollapsed
    local played = {}
    social.VoicePack = function()
        return {HasNarration=function(id) return id == 92004 end,
            PlayNarration=function(id) played[#played+1] = id return true end}
    end
    options.autoNarrateQuests, options.trackerCollapsed = true, true
    social.Init(options, {})
    position.x = .31
    TerrainTick()
    assert(#played == 0)
    position.x = .30
    TerrainTick()
    TerrainTick()
    assert(#played == 1 and played[1] == 92004 and routedDistanceSq[92004] > 290^2,
        "Entering a later objective area narrates it once with a collapsed, manual-only tracker")
    social.VoicePack, options.autoNarrateQuests, options.trackerCollapsed = oldPack, oldAuto, oldCollapsed
    social.Init(options, QuestLoomDB)
    QL.Transit.OnTransport = oldTransport
    QuestLoomDB.options.trackerDetailRangeMeters = range
    locations.InQuestArea, waypoints = probe, oldPoints
end
-- An item can drop all around the player. Keep the estimated sweep for
-- ranking without drawing its zigzags or a premature leg to the next stop.
do
    local locations, options = QL.QuestieLocations, QuestLoomDB.options
    local objectives, spawn = locations.GetObjectives, locations.SpawnPlan
    local points, complete = waypoints, C_QuestLog.IsComplete
    waypoints = {{1420,.45,.5}, {1420,.90,.80}}
    C_QuestLog.IsComplete = function() return false end
    options.partyQuestSort, options.trackerMapStops = "route", "all"
    locations.GetObjectives = function(id) return id == 92001 and {true} or {} end
    locations.SpawnPlan = function(_, start, native, _, project)
        local raw = {}
        for _, xy in ipairs({{.45,.5}, {.52,.6}, {.59,.5}, {.66,.6}}) do
            raw[#raw+1] = { at=project(1420, xy[1], xy[2]), index=1, npcID=1, level=7,
                label="Duskbat", item=true, credit=.5, amount=4 }
        end
        return QL.Router.PlanSpawnSweep(raw, start, native, 7, 1, false)
    end
    local function CheckTrail(inside)
        TerrainTick()
        local dots, pins = WorldTrailOn(1420)
        assert(pins[1] and pins[2] and #TerrainRoute == 2 and TerrainRoute[1].questID == 92001)
        assert(#dots > 0, "The world map keeps the full preview through a farming area")
        local mini = 0
        for _, frame in ipairs(TerrainFrames) do
            if frame.visible and frame.parent == Minimap and type(frame.color) == "table" then
                mini = mini + 1
            end
        end
        assert((mini == 0) == inside, "The minimap still pauses on arrival")
        return dots
    end
    rebuild()
    local first = TerrainRoute[1]
    assert(first.spawnPlan and #first.spawnPlan.searchArea == 4 and #first.spawnPlan.path > 0)
    assert(first.npcID == 1 and first.spawnPlan.npcID == first.npcID, "Use the farming enemy for item objectives")
    local approach = CheckTrail(false)
    assert(approach[#approach].x > (first.x - .5) * 800, "The preview includes the next leg")
    position.x = first.x - .025
    CheckTrail(true)
    position.x = first.x - .048
    CheckTrail(true)
    position.x = first.x - .060
    CheckTrail(false)
    position.x, position.y = .66, .60
    CheckTrail(true)
    TerrainActions.makeNext(92002, true)
    assert(TerrainRoute[2].spawnPlan and objectiveProximity[92001] == 0 and not TerrainRoute[1].inSearchArea,
        "Later farming stops also check sightings without changing the first leg")
    TerrainActions.makeNext(92002, false)
    position.x, position.y = .30, .50
    waypoints, C_QuestLog.IsComplete = points, complete
    locations.GetObjectives, locations.SpawnPlan = objectives, spawn
    options.partyQuestSort, options.trackerMapStops = "log", 2
    rebuild()
end
print("Verified broad objective arrival, departure, alternate sites and world route preview through the hunt")
local cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots > 0, "The second leg must enter the city map from the earlier outdoor stop")
assert(cityPins[2] and not cityPins[1] and not cityPins[3])
local cityPin = cityPins[2]
assert(cityPin.motion == true, "Turn-ins keep their route tooltip")
assert(cityPin.texture.path:find("TempPortraitAlphaMask") and cityPin.number.text == "2")
assert(cityPin.number.color[2] == 0 and cityPin.number.height == 12 and cityPin.number.point[1] == "CENTER")
local cityMinimapPin
for _, frame in ipairs(TerrainFrames) do
    if frame.visible and frame.parent == Minimap and frame.stop == TerrainRoute[2] then cityMinimapPin = frame end
end
assert(cityMinimapPin and not rawget(cityMinimapPin, "worldQuestIcon") and cityMinimapPin.number.color[2] == 0)
assert(cityMinimapPin.texture.tint[1] == 1 and cityMinimapPin.texture.tint[2] == .84)
assert(cityMinimapPin.width == 15 and cityMinimapPin.height == 15 and cityMinimapPin.number.flags == "" and cityMinimapPin.number.height == 12)
assert(cityMinimapPin.number.text == "2" and cityMinimapPin.number.point[5] == 0, "Centered turn-in number")
local miniCityX, miniCityY = cityMinimapPin.x, cityMinimapPin.y
for _, dot in ipairs(cityDots) do
    assert(dot.level == 2008 and cityPin.level == 2766 and not rawget(dot, "strata") and not rawget(cityPin, "strata"),
        "World dots and waypoints inherit the map layer, with the trail below the pins")
    assert(dot.x > -400 and dot.x < 160 and math.abs(dot.y) < .001, "Trail aims at the actual hand-in")
end
local cityX, cityY = cityPin.x, cityPin.y
for _, zoom in ipairs({ 3, .75, 1 }) do
    canvasScale = zoom
    local dots = WorldTrailOn(1458)
    local gap = (dots[2].x - dots[1].x) * zoom
    assert(gap >= 9 and gap <= 20 and dots[1].alpha >= .72,
        "Keep long trails legible on parchment across zoom levels")
    assert(math.abs(dots[1].width * zoom - 4.5) < .001 and math.abs(dots[1].texture.width * zoom - 2.75) < .001,
        "Preserve the dot and its contrasting outline at each zoom level")
    assert(math.abs(cityPin.scale * zoom - 1) < .001, "The map zoom must not enlarge or shrink the marker")
    assert(cityPin.giverLabel.text=="?" and cityPin.giverLabel.point[2]==cityPin)
    assert(math.abs(cityPin.x - cityX*zoom) < .001 and math.abs(cityPin.y * cityPin.scale - cityY) < .001,
        "Center the number over the hand-in at every zoom")
end
position.x, position.y = .88, .20
C_Minimap.GetViewRadius = function() return 350 end
update(nil, .2)
assert(cityMinimapPin.y > 80 and cityMinimapPin.number.point[5] == 0,
    "Keep the number centered near the minimap rim")
position.x, position.y = .30, .50
C_Minimap.GetViewRadius = function() return 850 end
local forestDots, forestPins = WorldTrailOn(1421)
assert(#forestDots == 0 and not forestPins[3], "A two-leg limit still ends at stop 2, regardless of map")
QuestLoomDB.options.trackerMapStops = "all"
forestDots, forestPins = WorldTrailOn(1421)
assert(#forestDots > 0 and forestPins[3] and not forestPins[2] and not forestPins[4])
local crossingDots, crossingPins = WorldTrailOn(91001)
assert(#crossingDots > 0 and next(crossingPins) == nil, "A visible crossing doesn't need any in-zone endpoints")
do
    local x = -400
    for _, dot in ipairs(crossingDots) do
        assert(dot.x > x and dot.x - x <= 11, "Clipped trail should be visible all the way across the map")
        x = dot.x
        if x > 390 then break end
    end
    assert(x > 390, "Reach the opposite map edge when both stops are outside the zone")
end
assert(#WorldTrailOn(91002) == 0 and #WorldTrailOn(91003) == 0)
do
    local originalPoints, originalComplete, originalInfo = waypoints, C_QuestLog.IsComplete, C_Map.GetMapInfo
    local originalSort, originalCompletion = QuestLoomDB.options.partyQuestSort, QuestLoomDB.options.completionist
    local playerMap = C_Map.GetBestMapForUnit
    C_Map.GetMapInfo = function(id)
        if id == 91003 then return {name="Far Shore", mapType=3} end
        return originalInfo(id)
    end
    waypoints = {{91003,.4,.5}, {1420,.45,.5}, {1421,.25,.5}}
    C_QuestLog.IsComplete = function(id) return id == 92001 end
    QuestLoomDB.options.partyQuestSort, QuestLoomDB.options.completionist = "distance", true
    QuestLoomDB.options.trackerMapStops = 1
    rebuild()
    assert(#TerrainRoute == 3 and TerrainRoute[1].questID == 92002 and TerrainRoute[2].questID == 92003
        and TerrainRoute[3].questID == 92001, "A remote ready turn-in cannot strand nearby or cross-zone work")
    local function AssertOrigin(playerX)
        local dots = WorldTrailOn(1420)
        assert(#dots > 0 and math.abs(dots[1].x - ((playerX - .5) * 800 + 5)) < .01
            and math.abs(dots[1].y) < .01, "The world trail must start at the moving player's arrow")
        for _, dot in ipairs(TerrainFrames) do
            if dot.visible and dot.parent == Minimap and type(dot.stop) ~= "table"
                and type(dot.x) == "number" and math.abs(dot.x - 3) < .01 and math.abs(dot.y) < .01 then return end
        end
        error("Missing minimap trail from the center toward stop 1")
    end
    AssertOrigin(.30)
    position.x = .35
    AssertOrigin(.35)
    TerrainActions.makeNext(92001, true)
    assert(TerrainRoute[1].questID == 92001 and TerrainRoute[1].manualNext and #WorldTrailOn(1420) == 0)
    assert(TerrainActions.inspectQuest(92001).reason == "Travel to Far Shore")
    TerrainActions.makeNext(92001, false)
    assert(TerrainRoute[1].questID == 92002)
    waypoints = {waypoints[1]}
    rebuild()
    assert(TerrainRoute[1].approachHint == "Travel to Far Shore" and #WorldTrailOn(1420) == 0)
    C_Map.GetBestMapForUnit = function() return 91003 end
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    assert(not TerrainRoute[1].approachHint and #WorldTrailOn(91003) > 0,
        "Arrival on the destination continent restores the walking trail")
    position.x = .30
    waypoints, C_QuestLog.IsComplete, C_Map.GetMapInfo = originalPoints, originalComplete, originalInfo
    QuestLoomDB.options.partyQuestSort, QuestLoomDB.options.completionist = originalSort, originalCompletion
    C_Map.GetBestMapForUnit = playerMap
    rebuild()
end
do
    -- Relatively short terrain bends individually span less than one dot spacing.
    -- The rendered polyline should have the same density as a straight route.
    local originalPlan, originMap = QL.Terrain.Plan, C_Map.GetBestMapForUnit("player")
    QuestLoomDB.options.terrainRouting, QuestLoomDB.options.trackerMapStops = true, 1
    QL.Terrain.Plan = function(a, b, request)
        if not request or not a or not b or a.mapID ~= originMap or b.mapID ~= originMap then return end
        local path = {}
        for i = 1, 39 do
            path[i] = {mapID=originMap, x=a.x+(b.x-a.x)*i/40, y=a.y+(b.y-a.y)*i/40,
                continentID=a.continentID, worldX=a.worldX+(b.worldX-a.worldX)*i/40,
                worldY=a.worldY+(b.worldY-a.worldY)*i/40}
        end
        return {path=path, yards=150, seconds=30, source="Estimated outdoor terrain path"}
    end
    rebuild()
    local dots = WorldTrailOn(originMap)
    assert(#dots == 12, "Forty three-unit terrain segments must render as one 120-unit trail")
    for i = 2, #dots do assert(math.abs(dots[i].x - dots[i-1].x - 10) < .001) end
    local miniDots = 0
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == Minimap and type(frame.stop) ~= "table" and type(frame.x) == "number" then
            miniDots = miniDots + 1
            assert(math.abs(frame.x - (3 + (miniDots - 1) * 6)) < .01 and math.abs(frame.y) < .01)
        end
    end
    assert(miniDots == 3, "The minimap must carry dot spacing across sub-pixel terrain bends")
    QL.Terrain.Plan, QuestLoomDB.options.terrainRouting = originalPlan, false
    rebuild()
end
QuestLoomDB.options.trackerMapStops = 0
cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots == 0 and not cityPins[2], "Zero hides both the route tokens and trail on the world map")
QuestLoomDB.options.trackerMapStops = 2
C_QuestLog.IsComplete = function() return false end
rebuild()
cityDots, cityPins = WorldTrailOn(1458)
assert(#cityDots > 0 and cityPins[2] and cityPins[2].number.text == "2")
assert(cityPin.texture.tint[2] == .84 and cityPin.number.color[2] == 0 and cityPin.number.point[1] == "CENTER")
do
    assert(QuestLoomDB.options.keepQuestAreaHighlights == true)
    assert(cityPin.motion and cityMinimapPin.motion, "World waypoint buttons remain interactive with native areas enabled")
    _G.IsShiftKeyDown = function() return true end
    WorldTrailOn(1458)
    assert(cityPin.motion == true, "Shift exposes the route tooltip at the same location")
    _G.IsShiftKeyDown = nil
    WorldTrailOn(1458)
    assert(cityPin.motion == true)
    QuestLoomDB.options.keepQuestAreaHighlights = false
    WorldTrailOn(1458)
    assert(cityPin.motion == true, "Opting out restores QuestLoom hover")
    QuestLoomDB.options.keepQuestAreaHighlights = true
end
assert((cityMinimapPin.x-miniCityX)^2 + (cityMinimapPin.y-miniCityY)^2 >= 21^2
    and cityMinimapPin.number.point[5] == 0
    and cityMinimapPin.number.color[2] == 0, "Reused pins keep the black number centered")
print("Verified world trails entering city and zone maps, crossing with neither endpoint visible, and honoring the leg limit")

do
    local stock = { visible = true, x = .74, y = .50, id = TerrainRoute[2].questID, style = 1 }
    local unrelated = { visible = true, x = .70, y = .50, id = 99600, style = 1 }
    local far = { visible = true, x = .86, y = .50, id = stock.id, style = 1 }
    for _, stockPin in ipairs({stock, unrelated, far}) do
        stockPin.IsForbidden = function() return false end
        stockPin.IsVisible = function(self) return self.visible end
        stockPin.GetQuestID = function(self) return self.id end
        stockPin.GetStyle = function(self) return self.style end
        stockPin.alpha, stockPin.clicks, stockPin.motion = .86, true, true
        stockPin.GetAlpha = function(self) return self.alpha end
        stockPin.SetAlpha = function(self, value) self.alpha = value end
        stockPin.IsMouseEnabled = function(self) return self.clicks or self.motion end
        stockPin.IsMouseClickEnabled = function(self) return self.clicks end
        stockPin.IsMouseMotionEnabled = function(self) return self.motion end
        stockPin.SetMouseClickEnabled = function(self, value) self.clicks = value end
        stockPin.SetMouseMotionEnabled = function(self, value) self.motion = value end
    end
    local stockPins = {[stock] = true, [unrelated] = true, [far] = true}
    _G.POIButtonUtil = { Style = { QuestInProgress = 1, QuestComplete = 2 } }
    local originalTooltip = GameTooltip
    GameTooltip = {
        SetOwner = function(self, owner) self.owner = owner end,
        IsOwned = function(self, owner) return self.owner == owner end,
        SetText = function(self, title) self.title, self.lines = title, {} end,
        AddLine = function(self, line) self.lines[#self.lines + 1] = line end,
        Show = none,
        Hide = function(self) self.owner = nil end,
    }
    QuestLoomDB.options.trackerMapStops = 2
    local before = WorldTrailOn(1458)
    local lastX, dotCount = before[#before].x, #before
    WorldMapFrame.EnumeratePinsByTemplate = function(_, template)
        assert(template == "QuestPinTemplate")
        return next, stockPins
    end
    local dots = WorldTrailOn(1458)
    assert(cityPin.visible and cityPin.number.text == "2" and cityPin.anchor == "CENTER"
        and cityPin.relative == canvas and cityPin.relativePoint == "TOPLEFT")
    miniCityX, miniCityY = cityMinimapPin.x, cityMinimapPin.y
    assert(cityPin.x == cityX and stock.alpha == 0 and not stock.clicks and not stock.motion)
    assert(far.alpha == 0 and unrelated.alpha == .86 and unrelated.clicks and unrelated.motion,
        "Replace only in-progress pins represented by visible route numbers")
    assert(cityPin.texture.tint[2] == .84 and #dots == dotCount and dots[#dots].x == lastX)
    assert(cityPin.motion and stock.visible and cityMinimapPin.x == miniCityX and cityMinimapPin.y == miniCityY)

    QuestLoomDB.options.worldMapWaypoints = false
    assert(#WorldTrailOn(1458) == 0 and not cityPin.visible and stock.alpha == .86 and stock.clicks and stock.motion)
    assert(cityMinimapPin.visible and QuestLoomDB.options.trackerMapStops == 2)
    QuestLoomDB.options.worldMapWaypoints = true
    assert(#WorldTrailOn(1458) == dotCount and cityPin.visible and stock.alpha == 0)

    local objective, originalEstimate = cityPin.stop, cityPin.stop.estimate
    objective.estimate = { xp = 1280, seconds = 120, rate = 640 }
    cityPin:OnEnter()
    assert(GameTooltip.title == TerrainRoute[2].title and GameTooltip.lines[1] == "Stop 2")
    local summary = table.concat(GameTooltip.lines, "\n")
    assert(summary:find("Hold Shift for details", 1, true) and not summary:find("XP/min", 1, true))
    _G.IsShiftKeyDown = function() return true end
    events:OnEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    local detailed = table.concat(GameTooltip.lines, "\n")
    assert(detailed:find("~640 XP/min", 1, true) and not detailed:find("Hold Shift", 1, true))
    _G.IsShiftKeyDown = nil
    events:OnEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 0)
    assert(table.concat(GameTooltip.lines, "\n") == summary)
    cityPin:OnLeave()
    assert(not GameTooltip.owner)
    objective.estimate = originalEstimate

    QuestLoomDB.options.trackerMapStops = 1
    WorldTrailOn(1458)
    assert(stock.alpha == .86 and stock.clicks and stock.motion and far.alpha == .86,
        "Lowering the waypoint limit restores the native buttons")
    QuestLoomDB.options.trackerMapStops = 2
    WorldTrailOn(1458)
    assert(stock.alpha == 0)
    stock.style = 2
    WorldTrailOn(1458)
    assert(cityPin.x == cityX and stock.alpha == .86 and stock.motion, "A recycled turn-in is restored")
    stock.GetPosition = function() return cityPin.routeX, cityPin.routeY end
    WorldTrailOn(1458)
    assert(math.abs(cityPin.x - cityX) >= 21 and stock.motion and stock.clicks,
        "An objective number clears another visible hand-in without hiding its tooltip")
    objective.turnInCount = 1
    WorldTrailOn(1458)
    assert(not cityPin.giverSign and cityPin.x==cityX and not cityPin.mouse and not cityPin.motion
        and stock.motion and stock.clicks, "A number over a native hand-in passes clicks and hover through")
    local savedTime = time
    time = math.pi / 2
    WorldTrailOn(1458)
    assert(cityPin.number.alpha==0 and cityPin.texture.alpha==0 and stock.alpha==.86)
    time = savedTime
    objective.pickupCount = 1
    WorldTrailOn(1458)
    assert(cityPin.giverSign=="!" and cityPin.mouse and cityPin.motion and math.abs(cityPin.x-cityX)>=20,
        "A new offer beside a native hand-in leaves both visible")
    objective.pickupCount = 0
    stock.visible = false
    WorldTrailOn(1458)
    assert(cityPin.giverLabel.text=="?", "Restore the sign when the native pin disappears")
    stock.visible, objective.turnInCount = true, 0
    stock.style, canvasScale = 1, 2
    WorldTrailOn(1458)
    assert(cityPin.x == cityX * 2 and stock.alpha == 0, "Zoom keeps the token on its own coordinates")
    canvasScale = 1
    objective.fieldStep = { collect = true }
    WorldTrailOn(1458)
    assert(cityPin.relative == canvas and cityPin.x == cityX and cityPin.number.text == "2+")
    objective.fieldStep = nil
    local shown = WorldMapFrame.IsShown
    WorldMapFrame.IsShown = function() return false end
    TerrainFrames[1]:OnUpdate(.2)
    assert(stock.alpha == .86 and stock.clicks and stock.motion and far.alpha == .86)
    WorldMapFrame.IsShown = shown
    WorldMapFrame.EnumeratePinsByTemplate, _G.POIButtonUtil, GameTooltip = nil, nil, originalTooltip
    QuestLoomDB.options.trackerMapStops = "all"
end
print("Verified native objective deduplication, route numbers and trail positions, zoom, and live Shift tooltips")

C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
C_QuestLog.IsOnQuest = function() return false end
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
QuestLoomDB.options.partyQuestSort = "route"
do
    local id, inventory = 91999, QuestLoomDB.questInventory
    GetQuestID = function() return id end
    GetTitleText = function() return "Restart me" end
    events:OnEvent("QUEST_DETAIL")
    flush(Timers)
    local x, y = TerrainRoute[1].x, TerrainRoute[1].y
    events:OnEvent("QUEST_ACCEPTED", id)
    flush(Timers)
    local original = inventory.starts[id]
    assert(original and original.x == x and original.y == y and original.giver)
    inventory.abandoned[id] = {title="Restart me", items={}, start=original}
    inventory.starts[id] = nil
    events:OnEvent("QUEST_REMOVED", id)
    flush(Timers)
    assert(#TerrainRoute == 0, "Abandoning a quest alone must not force a return")
    QuestLoomDB.skipped[id] = true
    assert(not TerrainActions.restartQuest(id))
    assert(TerrainRoute[1].manualQuestID == id and TerrainRoute[1].pickups[1].recordedStart)
    assert(TerrainActions.inspectQuest(id).source == "Previously accepted here")
    rebuild()
    local _, pins = WorldTrailOn(1420)
    assert(#TerrainRoute == 1 and pins[1].stop.questID == id and TerrainRoute[1].x == x)
    TerrainActions.makeNext(id, false)
    assert(#TerrainRoute == 0 and inventory.abandoned[id])
    inventory.abandoned[id].start = nil
    assert(TerrainActions.restartQuest(id):find("unknown") and #TerrainRoute == 0)
    local previous = QL.QuestieLocations.FindQuestStart
    QL.QuestieLocations.FindQuestStart = function(quest)
        assert(quest == id)
        return {mapID=1420,x=.25,y=.66,giver="1:2129"}
    end
    TerrainActions.restartQuest(id)
    assert(TerrainRoute[1].manualQuestID == id and TerrainRoute[1].x == .25)
    assert(TerrainRoute[1].possiblePickupCount == 1 and TerrainRoute[1].floorNumber == 2)
    QL.QuestieLocations.FindQuestStart = previous
    events:OnEvent("QUEST_DETAIL")
    flush(Timers)
    assert(#TerrainRoute == 1 and TerrainRoute[1].kind == "pickup", "Reuse the living offer")
    events:OnEvent("QUEST_ACCEPTED",id)
    inventory.abandoned[id] = nil
    flush(Timers)
    assert(#TerrainRoute == 0 and not TerrainActions.inspectQuest(id).manual)
    inventory.starts[id] = nil
end
print("Verified optional abandoned quest waypoints, observed and database starts, deduplication and reacceptance")
GetQuestID = function() return 92010 end
GetTitleText = function() return "Available quest" end
events:OnEvent("QUEST_DETAIL")
flush(Timers)
assert(TerrainRoute[1].kind == "pickup")
local _, pickupPins = WorldTrailOn(1420)
local offeredPin = pickupPins[1]
assert(offeredPin.giverLabel.text=="!")
assert(offeredPin.texture.tint[2] == .84 and offeredPin.number.text == "1+")
assert(offeredPin.motion == true, "The reused world marker handles hover again for a pickup")
C_Texture = nil
-- Reuse the token without the native atlas API.
QuestLoomDB.options.partyQuestSort = "log"
C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
rebuild()
WorldTrailOn(1420)
QuestLoomDB.options.partyQuestSort = "route"
C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
rebuild()
WorldTrailOn(1420)
assert(offeredPin.number.text == "1+" and offeredPin.number.height == 12)
print("Verified shared waypoint tokens at different zoom levels, including pickup markers")

do
    local oldDead, oldGhost, oldAPI = UnitIsDeadOrGhost, UnitIsGhost, C_DeathInfo
    local prior, x, ghost, dead, corpsePin = TerrainRoute, position.x, false, true
    UnitIsDeadOrGhost = function() return dead end
    UnitIsGhost = function() return ghost end
    C_DeathInfo = {GetCorpseMapPosition = function(id) if id == 1420 then return corpsePin end end}
    events:OnEvent("PLAYER_DEAD")
    assert(TerrainRoute[1].kind == "corpse" and TerrainRoute[1].x == x and TerrainRoute[2] == prior[1])
    position.x, ghost = .61, true
    events:OnEvent("PLAYER_ALIVE")
    TerrainActions.skip()
    flush(Timers)
    assert(TerrainRoute[1].x == x and #TerrainRoute == #prior + 1)
    corpsePin = {GetXY = function() return .39, .49 end}
    TerrainTick()
    local _, pins = WorldTrailOn(1420)
    assert(pins[1].number.text == "1" and pins[1].stop.x == .39 and pins[2].stop == prior[1])
    ghost, dead, position.x = false, false, x
    events:OnEvent("PLAYER_UNGHOST")
    assert(TerrainRoute == prior and not next(QuestLoomDB.skipped))
    flush(Timers)
    assert(TerrainRoute[1].kind == "pickup")
    ghost, dead = true, true
    events:OnEvent("PLAYER_ENTERING_WORLD")
    assert(TerrainRoute[1].kind == "corpse" and TerrainRoute[1].x == .39)
    ghost, dead = false, false
    TerrainTick()
    flush(Timers)
    assert(TerrainRoute[1].kind == "pickup")
    UnitIsDeadOrGhost, UnitIsGhost, C_DeathInfo = oldDead, oldGhost, oldAPI
end

-- Completionist orders accepted quests without replacing Sort. Isolate the
-- ordering check from the nearby offer used to test the stock pin above.
local completionLog = { 92101, 92102, 92103, 92104 }
local completionX = { [92101] = .315, [92102] = .62, [92103] = .54, [92104] = .325 }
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
do
    local logInfo, oldLevel, oldRange = C_QuestLog.GetInfo, UnitLevel, C_QuestLog.GetTrivialRange
    local oldCapacity, oldReward = C_QuestLog.GetMaxNumQuestsCanAccept, C_QuestLog.GetQuestLogRewardXP
    local oldGroup = IsInGroup
    IsInGroup = function() return false end
    local level = 15
    UnitLevel = function() return level end
    C_QuestLog.GetTrivialRange = function() return 5 end
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return #completionLog end
    C_QuestLog.GetQuestLogRewardXP = function(id) return id == 92104 and 100 or 2500 end
    local levels = {20, 18, 16, 10}
    C_QuestLog.GetInfo = function(index)
        local info = logInfo(index)
        info.level = levels[index]
        return info
    end
    for _, completing in ipairs({false, true}) do
        QuestLoomDB.options.completionist = completing
        for _, sort in ipairs({"xp", "gold", "route", "travel", "areas", "region", "difficulty", "log", "distance", "name", "teammates"}) do
            QuestLoomDB.options.partyQuestSort = sort
            TerrainActions.sortChanged()
            for i, expected in ipairs({92104, 92103, 92102, 92101}) do
                assert(TerrainRoute[i].questID == expected, "Difficulty order for " .. sort)
            end
            assert(TerrainRoute[1].difficulty == "green" and QL.Router.UrgentTurnIn(TerrainRoute[1]))
        end
    end
    local routing = QuestLoomDB.options
    do
        local previous = C_QuestLog.GetQuestObjectives
        local progress = 0
        C_QuestLog.GetQuestObjectives = function(id)
            return {{type="monster", numRequired=id == 92101 and 10 or 3,
                numFulfilled=id == 92101 and progress or 0, finished=false}}
        end
        levels = {15, 12, 15, 17}
        routing.completionist, routing.partyQuestSort = false, "difficulty"
        TerrainActions.sortChanged()
        for i, id in ipairs({92104, 92102, 92103, 92101}) do assert(TerrainRoute[i].questID == id) end
        assert(TerrainActions.inspectQuest(92101).reason:find("10 kills left", 1, true))
        progress = 9
        events:OnEvent("QUEST_LOG_UPDATE")
        flush(Timers)
        assert(TerrainRoute[3].questID == 92101 and TerrainRoute[4].questID == 92103)
        assert(TerrainActions.inspectQuest(92101).reason:find("1 kill left", 1, true))
        levels, C_QuestLog.GetQuestObjectives = {20, 18, 16, 10}, previous
    end
    routing.ignoreGreenPriority, routing.completionist, routing.partyQuestSort = true, false, "log"
    TerrainActions.sortChanged()
    assert(TerrainRoute[1].questID == 92103 and TerrainRoute[2].questID == 92104)
    assert(TerrainRoute[2].nearGrey and not QL.Router.UrgentTurnIn(TerrainRoute[2]))
    routing.ignoreGreenPriority, routing.completionist, routing.partyQuestSort = nil, true, "teammates"
    TerrainActions.sortChanged()
    assert(TerrainRoute[1].questID == 92104)
    TerrainActions.makeNext(92101, true)
    assert(TerrainRoute[1].questID == 92101 and TerrainRoute[1].manualNext)
    TerrainActions.makeNext(92101, false)
    level = 16
    events:OnEvent("PLAYER_LEVEL_UP", level)
    flush(Timers)
    for _, entry in ipairs(TerrainRoute) do
        assert(entry.questID ~= 92104, "A ready turn-in without an exception drops out after it goes grey")
        if entry.questID == 92101 then assert(entry.difficulty == "orange") end
    end
    local grey = TerrainActions.inspectQuest(92104)
    assert(grey.reason == "Grey quest left off the route" and not grey.canMakeNext)
    C_QuestLog.GetInfo, UnitLevel, C_QuestLog.GetTrivialRange = logInfo, oldLevel, oldRange
    C_QuestLog.GetMaxNumQuestsCanAccept, C_QuestLog.GetQuestLogRewardXP = oldCapacity, oldReward
    IsInGroup = oldGroup
    QuestLoomDB.options.completionist = false
end
print("Verified green turn-in deadlines, hard objectives, manual override and level-up across all route sorts")
C_QuestLog.IsOnQuest = function(id) return id == 92010 end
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
    assert(#TerrainRoute == 4 and TerrainRoute[1].questID == 92104)
    if sort == "route" then
        assert(TerrainRoute[4].questID == 92101)
    else
        assert(TerrainRoute[2].questID == 92101, "For unknown rates, use travel from the prior stop")
    end
    assert(not TerrainRoute[1].xpQuick and not TerrainRoute[1].xpRoutePlan and detourCalls == 1,
        "Completionist keeps XP batches and gathering from displacing accepted work")
end
table.remove(completionLog, 4)
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].completionStarted and TerrainRoute[1].questID ~= 92101)
ready[92102] = true
position.x = .60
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
position.x = .30
C_QuestLog.IsOnQuest = function() return false end
events:OnEvent("QUEST_LOG_UPDATE")
flush(Timers)
assert(TerrainRoute[1].questID == 92010 and TerrainRoute[1].kind == "pickup",
    "Once there are no active waypoints the normal pickup behavior resumes")
print("Verified Completionist tiers, sort tiebreaks, manual next, progress updates, deferred detours and normal discovery fallback")

-- Recreate the two ready hand-ins across different zones, with a better
-- XP/min rate at the hub but less travel if we do the isolated one first.
mapBounds[1421] = { 800, 0, 1000, 1000, 1 }
completionLog = { 92104, 92102 }
completionX[92104], completionX[92102] = .05, .82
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
    if canInclude(92302, true) then
        visit(92302, { mapID = mapID, x = .52, y = .42 })
        if secondOffer then visit(92302, { mapID = mapID, x = .08, y = .50 }) end
    end
end
QuestLoomDB.options.minimapInterests = false
QuestLoomDB.options.partyQuestSort = "xp"
TerrainActions.sortChanged()
assert(scannedRemote and TerrainRoute[1].questID == 92102 and not TerrainRoute[2].completionHub,
    "Duplicate sightings and distant offers aren't a hub")
secondOffer = true
QuestLoomDB.options.includeDungeonQuests = false
TerrainActions.sortChanged()
QuestLoomDB.options.includeDungeonQuests = true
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
local evidence
for _, entry in ipairs(TerrainRoute) do
    if entry.questID == 92104 then evidence = entry.completionHub end
end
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
local function FirstHandIn()
    for _, entry in ipairs(TerrainRoute) do
        if entry.turnInCount > 0 then return entry end
    end
end
assert(FirstHandIn().questID == 92104, "Don't make a large detour just to put a hub last")
C_QuestLog.GetNextWaypoint = function(id) return id == 92104 and 1421 or 1420, completionX[id], .50 end
QuestLoomDB.options.completionist = false
TerrainActions.sortChanged()
assert(FirstHandIn().questID == 92104 and not FirstHandIn().completionHub,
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
assert(TerrainRoute[3].questID == 92101, "Don't promote a group objective as a quick local stop")
suggestedGroup, objectiveY = nil, .085
TerrainActions.sortChanged()
assert(TerrainRoute[3].questID == 92101, "Don't promote a local objective outside the work radius")
objectiveY = .595
table.remove(completionLog, 1)
position.x, position.y = .22, .448
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92101 and TerrainRoute[2].questID == 92104,
    "Keep the local objective first after finishing the original nearby hand-in")
assert(TerrainActions.inspectQuest(92101).reason == "Clear this objective before leaving")
print("Verified Completionist local objective before leaving for a cross-zone hub, including after the first hand-in")

-- A hand-in freshly made ready by accepting a delivery must not displace
-- cheaper local work, even when its destination has no pickup offers.
QL.QuestieLocations.VisitPickupPoints = function() end
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92101 and TerrainRoute[2].questID == 92104 and not TerrainRoute[2].completionHub)
assert(TerrainRoute[1].completionTravel.seconds > 0 and not TerrainRoute[1].completionBeforeHub)

-- Turning in can reveal several offers at the same giver. Use gold for
-- observed offers even when extra minimap interests are disabled.
C_GossipInfo = { GetAvailableQuests = function()
    return { { questID = 92401, title = "Offer one" }, { questID = 92402, title = "Offer two" },
        { questID = 92403, title = "Offer three" } }
end }
events:OnEvent("QUEST_TURNED_IN", 92102)
events:OnEvent("GOSSIP_SHOW")
flush(Timers)
assert(TerrainRoute[1].recentFollowUp and TerrainRoute[1].pickupCount == 3 and TerrainRoute[1].possiblePickupCount == 0)
assert(TerrainActions.inspectQuest(92401).reason == "Pick up quests near your turn-in")
C_QuestLog.GetMaxNumQuestsCanAccept = function() return #completionLog + 1 end
TerrainActions.sortChanged()
assert(TerrainRoute[1].recentFollowUp and TerrainRoute[1].pickupCount == 1, "Don't route more offers than free slots")
C_QuestLog.GetMaxNumQuestsCanAccept = function() return #completionLog end
TerrainActions.sortChanged()
assert(not TerrainRoute[1].recentFollowUp, "A full log excludes these pickups")
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end
TerrainActions.sortChanged()
position.x = .25
TerrainTick()
flush(Timers)
assert(not TerrainRoute[1].recentFollowUp, "Drop the offer when the player leaves the hand-in area")
position.x = .22
C_GossipInfo.GetAvailableQuests = function() return {{questID=787, title="The New Horde"}} end
events:OnEvent("GOSSIP_SHOW")
flush(Timers)
assert(TerrainRoute[1].questID == 787 and TerrainRoute[1].possiblePickupCount == 0,
    "A live offer of The New Horde can still be routed")
C_GossipInfo.GetAvailableQuests = function() return {} end
events:OnEvent("GOSSIP_SHOW")
flush(Timers)
assert(TerrainRoute[1].questID ~= 787, "An empty greeting clears the live offer")
local unlocked = false
QL.QuestieLocations.GetPickups = function(start, canInclude)
    if unlocked and start.mapID == 1420 and canInclude(92404) then
        return { { id = 92404, title = "Possible offer", point = { mapID = 1420, x = .222, y = .448 } } }
    end
    return {}
end
TerrainActions.sortChanged()
assert(not TerrainRoute[1].recentFollowUp)
unlocked = true
events:OnEvent("QUEST_TURNED_IN", 92102)
flush(Timers)
assert(TerrainRoute[1].recentFollowUp and TerrainRoute[1].possiblePickupCount == 1)
assert(TerrainActions.inspectQuest(92404).reason == "Possible pickup near your turn-in")
time = time + 91
TerrainTick()
flush(Timers)
assert(not TerrainRoute[1].recentFollowUp, "The local recheck expires even if you stay put")
print("Verified regular deliveries, nearby post-turn-in offers, quest log capacity and leaving the hand-in area")

-- Observe the actual binder prompt, then plan a return to that area.
GetBindLocation = function() return "Test Inn" end
C_Item.GetItemCount = function() return 1 end
C_Container = { GetItemCooldown = function() return 0, 0, 1 end }
local playerMapForHearth = C_Map.GetBestMapForUnit
C_Map.GetBestMapForUnit = function() return 1421 end
position.x, position.y = .06, .44
events:OnEvent("CONFIRM_BINDER", "Test Inn")
events:OnEvent("HEARTHSTONE_BOUND")
C_Map.GetBestMapForUnit = playerMapForHearth
position.x, position.y = .05, .20
QuestLoomDB.options.completionist = false
QuestLoomDB.options.partyQuestSort = "log"
flush(Timers)
assert(TerrainRoute[1].questID == 92104 and hearthHint and hearthHint.index == 1 and hearthHint.savings > 200)
do
    local options = QuestLoomDB.options
    local trailLegs, mapBefore = options.trackerMapStops, viewedMap
    local originMap = C_Map.GetBestMapForUnit("player")
    options.trackerMapStops = 1
    assert(#WorldTrailOn(originMap) == 0, "The ground trail starts at the bind point")
    local world, mini = assert(HearthPin(canvas)), assert(HearthPin(Minimap))
    assert(world.travelText.text == "Hearth to Test Inn" and mini.texture.path == "Interface\\Icons\\INV_Misc_Rune_01")
    assert(math.abs(world.x - position.x * 800) < .01 and math.abs(world.y + position.y * 540 + 18) < .01)
    assert(mini.x == 18 and mini.y == 0 and mini.info.detail == "Use your Hearthstone here.")
    position.x = .10
    assert(#WorldTrailOn(originMap) == 0 and math.abs(world.x - position.x * 800) < .01,
        "Move the Hearthstone marker with the player between route refreshes")
    assert(#WorldTrailOn(1421) > 0 and not HearthPin(canvas), "Show the post-Hearthstone walk on the destination map")
    options.trackerMapStops = 0
    assert(#WorldTrailOn(originMap) == 0 and world.visible and mini.visible, "Travel markers also work with dots off")
    position.x, viewedMap, options.trackerMapStops = .05, mapBefore, trailLegs
end
do
    local oldCombat = _G.UnitAffectingCombat
    local cooldown = C_Container.GetItemCooldown
    _G.UnitAffectingCombat = function() return true end
    events:OnEvent("PLAYER_REGEN_DISABLED")
    events:OnEvent("PLAYER_REGEN_ENABLED")
    flush(Timers)
    assert(hearthHint and hearthHint.index == 1, "Keep the plan until the game clears combat")
    _G.UnitAffectingCombat = oldCombat
    C_Container.GetItemCooldown = function() return time, 1800, 1 end
    TerrainTick()
    assert(not hearthHint, "Replan for a real cooldown once combat clears")
    C_Container.GetItemCooldown = cooldown
    TerrainActions.hearthstoneChanged()
    assert(hearthHint and hearthHint.index == 1)
end
QuestLoomDB.options.hearthstoneRouting = false
TerrainActions.hearthstoneChanged()
assert(not hearthHint and TerrainRoute[1].questID == 92104, "Hearth advice doesn't alter the walkable route or its indices")
update(nil, .2)
assert(not HearthPin(canvas) and not HearthPin(Minimap))
print("Verified the live Hearthstone marker, the trail from the bind point and removal when advice clears")

do
    local previous, departureX, departureY = QL.Tracker.routeMap, position.x, position.y
    local landing
    QL.Tracker.routeMap = { RecenterAfterHearth = function(_, point) landing = point end }
    events:OnEvent("UNIT_SPELLCAST_START", "player", "test-hearth", 8690)
    events:OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "test-hearth", 8690)
    assert(not landing, "Wait for the arrival even with a known bind")
    C_Map.GetBestMapForUnit = function() return 1421 end
    position.x, position.y = .06, .44
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    assert(landing and landing.mapID == 1421 and landing.x == .06 and landing.y == .44,
        "The live player landing reaches the map with Hearthstone route advice disabled")
    QL.Tracker.routeMap, position.x, position.y = previous, departureX, departureY
    C_Map.GetBestMapForUnit = playerMapForHearth
    flush(Timers)
end

-- The near-grey Silverpine delivery used to send us out of Undercity and
-- straight back for the ready hand-in (143 yd) and possible pickup (259 yd).
do
    local oldLevel, oldRange = UnitLevel, C_QuestLog.GetTrivialRange
    local oldInfo, oldReady = C_QuestLog.GetInfo, C_QuestLog.IsComplete
    local oldView, oldGroup = viewedMap, IsInGroup
    local options = QuestLoomDB.options
    C_Map.GetBestMapForUnit = function() return 1458 end
    position.x, position.y, viewedMap = .80, .40, 1458
    UnitLevel = function() return 14 end
    IsInGroup = function() return false end
    C_QuestLog.GetTrivialRange = function() return 5 end
    completionLog = { 92701, 92702, 92704 }
    local titles = { [92701]="Return to Podrig", [92702]="Leonid's Letter", [92704]="Next zone" }
    C_QuestLog.GetInfo = function(index)
        local id = completionLog[index]
        return {questID=id, title=titles[id], level=id == 92701 and 10 or 12}
    end
    C_QuestLog.IsComplete = function() return true end
    C_QuestLog.IsOnQuest = function(id) return id == 92701 or id == 92704 or id == 92702 and #completionLog == 3 end
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    C_QuestLog.GetNextWaypoint = function(id)
        if id == 92701 then return 1421, .06, .45 end
        if id == 92704 then return 1420, .06, .153 end
        return 1458, .4425, .40
    end
    QL.QuestieLocations.GetPickups = function(anchor, include)
        if anchor.mapID == 1458 and include(92703) then
            return {{id=92703, title="Prompt Potion Runner", point={mapID=1458, x=.1525, y=.40}}}
        end
        return {}
    end
    options.partyQuestSort = "distance"
    TerrainActions.sortChanged()
    assert(not hearthHint and TerrainRoute[1].questID == 92701, "Without a hearth, keep the deadline order")
    options.hearthstoneRouting = true
    local floors = QL.MinimapOverlay.DifferentFloors
    QL.MinimapOverlay.DifferentFloors = function() return true end
    TerrainActions.hearthstoneChanged()
    assert(TerrainRoute[1].questID == 92701 and hearthHint.index == 1, "Do not promote quests on other floors")
    QL.MinimapOverlay.DifferentFloors = floors
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 4 and TerrainRoute[1].questID == 92702 and TerrainRoute[2].questID == 92703
        and QL.Router.UrgentTurnIn(TerrainRoute[3]), "Visit both Undercity stops before the near-grey delivery")
    assert(hearthHint and hearthHint.index == 3 and hearthHint.kind == "hearth")
    assert(TerrainActions.inspectQuest(92702).reason == "Nearby quest before leaving")
    assert(math.abs(TerrainDistance - 143) < 1)
    update(nil, .2)
    assert(not HearthPin(canvas) and not HearthPin(Minimap))
    TerrainActions.moveWaypoint(TerrainRoute[3], TerrainRoute[1], false)
    assert(TerrainRoute[1].questID == 92701 and hearthHint.index == 1,
        "Hearth advice must never reorder a custom itinerary")
    options.customRoute = nil
    TerrainActions.sortChanged()
    TerrainActions.makeNext(92701, true)
    assert(TerrainRoute[1].manualNext and hearthHint.index == 1)
    TerrainActions.makeNext(92701, false)
    position.x, completionLog = .4425, {92701, 92704}
    events:OnEvent("QUEST_TURNED_IN", 92702)
    flush(Timers)
    assert(#TerrainRoute == 3 and TerrainRoute[1].questID == 92703 and hearthHint.index == 2,
        "Keep the scheduled pickup after handing in the local quest")
    local preview = {art={id=1458}, stopLimit=1, GetWidth=function() return 300 end, GetHeight=function() return 200 end,
        GetFrameLevel=function() return 15 end, IsVisible=function() return true end}
    preview.player = CreateFrame("Frame", nil, preview)
    preview.player.icon = preview.player:CreateTexture()
    QL.Tracker.routeMap = preview
    update(nil, .2)
    local badges = {}
    for _, marker in ipairs(TerrainFrames) do
        if marker.visible and rawget(marker, "hearthBadge") and marker.hearthBadge.visible then
            assert(marker.index == 1 and marker.hearthBadge.path == "Interface\\Icons\\INV_Misc_Rune_01")
            badges[marker.parent] = marker
        end
    end
    assert(badges[preview] and badges[Minimap] and badges[canvas], "Mark the last stop before hearthing on all maps")
    do
        local before, plan, yards, x = TerrainRoute, hearthHint, TerrainDistance, position.x
        local oldCombat, stoneReady, solves = _G.UnitAffectingCombat, QL.Hearthstone.Ready, 0
        QL.Hearthstone.Ready = function()
            solves = solves + 1
            return stoneReady()
        end
        events:OnEvent("QUEST_LOG_UPDATE") -- queued before combat, delivered during the fight
        _G.UnitAffectingCombat = function(unit) return unit == "player" end
        assert(not stoneReady(), "The actual stone is unavailable")
        events:OnEvent("PLAYER_REGEN_DISABLED")
        flush(Timers)
        events:OnEvent("QUEST_LOG_UPDATE")
        events:OnEvent("QUEST_POI_UPDATE")
        TerrainActions.sortChanged()
        TerrainActions.hearthstoneChanged()
        time = time + 4
        Walk(24)
        flush(Timers)
        update(nil, .2)
        assert(TerrainRoute == before and hearthHint == plan and solves == 0,
            "Queued, direct and movement refreshes keep the pre-combat itinerary")
        assert(TerrainDistance ~= yards and badges[preview].hearthBadge.visible and badges[Minimap].hearthBadge.visible,
            "Distances update without dropping the hearth-after-stop badge")
        position.x = x
        _G.UnitAffectingCombat = oldCombat
        events:OnEvent("PLAYER_REGEN_ENABLED")
        events:OnEvent("QUEST_LOG_UPDATE")
        flush(Timers)
        assert(TerrainRoute ~= before and hearthHint.index == 2 and solves == 1,
            "Recheck the Hearthstone once after combat and coalesce the quest update")
        QL.Hearthstone.Ready = stoneReady
    end
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 3 and TerrainRoute[1].questID == 92703, "Keep the offer through repeated rebuilds")
    TerrainActions.skip()
    flush(Timers)
    update(nil, .2)
    assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92701 and hearthHint.index == 1
        and HearthPin(Minimap) and HearthPin(canvas), "Resume hearth guidance once local work is done or skipped")
    for _, marker in pairs(badges) do assert(not marker.visible or not marker.hearthBadge.visible) end
    for _, frame in ipairs(TerrainFrames) do
        if frame.parent == preview then frame:Hide() end
    end
    QL.Tracker.routeMap = nil
    UnitLevel, C_QuestLog.GetTrivialRange = oldLevel, oldRange
    C_QuestLog.GetInfo, C_QuestLog.IsComplete = oldInfo, oldReady
    viewedMap, IsInGroup, options.hearthstoneRouting = oldView, oldGroup, false
end
print("Verified nearby quests before a cross-zone hearth, pickup continuity, overrides and both map pins")

-- Before any turn-in, a nearby possible quest should enter the actual route
-- even with extra minimap interests off. Use the walking geometry of a
-- pickup beside the player and a delivery farther down the zone.
C_Map.GetBestMapForUnit = function() return 1421 end
completionLog = { 92104 }
C_QuestLog.GetNextWaypoint = function() return 1421, .429, .409 end
position.x, position.y = .576, .105
local inLog, completed = false, false
C_QuestLog.IsOnQuest = function(id) return id == 92104 or (id == 92501 and inLog) end
C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 92501 and completed end
QL.QuestieLocations.GetPickups = function(start, canInclude)
    if start.mapID ~= 1421 then return {} end
    local offers = {}
    for _, entry in ipairs({ { 92501, .562, .092 }, { 92502, .85, .10 } }) do
        if canInclude(entry[1]) then
            offers[#offers + 1] = { id = entry[1], title = "Travel offer", isDungeonQuest = true,
                point = { mapID = 1421, x = entry[2], y = entry[3] } }
        end
    end
    return offers
end
QuestLoomDB.options.minimapInterests = false
IsInGroup = function() return false end
do
    local api, locations, opts = QL.DungeonPickups, QL.QuestieLocations, QuestLoomDB.options
    local prior, normal = locations.VisitDungeonPickups, locations.GetPickups
    local originalRegion = locations.RegionMap
    locations.RegionMap = function(regionID) return regionID end
    local all, region, priorOn = opts.trackerAllAreas, locations.RegionFilter, C_QuestLog.IsOnQuest
    opts.trackerAllAreas = false
    locations.RegionFilter = function() return function(p) return p.mapID == 1421 end end
    locations.GetPickups = function() return {} end
    locations.VisitDungeonPickups = function(key, include, _, visit)
        assert(key == "shadowfangkeep")
        for id=92511,92513 do
            if include(id) then
                visit(id, {mapID=id == 92513 and 1420 or 1421, x=.85, y=.70}, "Dungeon pickup " .. id)
            end
        end
    end
    rebuild()
    local rows, _, marked = api.List("shadowfangkeep", none)
    assert(#rows == 3 and #marked == 0 and #TerrainRoute == 1 and rows[3].outside)
    api.Set("shadowfangkeep", rows, true)
    flush(Timers)
    local function Stops()
        local result = {}
        for _, waypoint in ipairs(TerrainRoute) do
            for _, pickup in ipairs(waypoint.pickups or {}) do
                assert(not result[pickup.questID])
                result[pickup.questID] = waypoint
            end
        end
        return result
    end
    local stops = Stops()
    assert(#TerrainRoute == 2 and stops[92511] and stops[92511] == stops[92512] and not stops[92513],
        "Group shared givers and queue out-of-region pickups")
    opts.trackerAllAreas = true
    rebuild()
    assert(Stops()[92513], "Resume remote pickups in All areas")
    local originalCapacity = C_QuestLog.GetMaxNumQuestsCanAccept
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return 1 end
    rebuild()
    assert(not next(Stops()), "No pickup waypoints with a full quest log")
    C_QuestLog.GetMaxNumQuestsCanAccept = originalCapacity
    rebuild()
    assert(Stops()[92513], "Resume selected pickups when space is available")
    TerrainActions.toggleRouteLock()
    api.Set("shadowfangkeep", {rows[2]}, false)
    flush(Timers)
    assert(QL.Tracker.routeLock and not Stops()[92512] and Stops()[92511])
    C_QuestLog.IsOnQuest = function(id) return id == 92511 or priorOn(id) end
    events:OnEvent("QUEST_ACCEPTED", 92511)
    flush(Timers)
    local _, _, left = api.List("shadowfangkeep", none)
    assert(#left == 1 and left[1].questID == 92513 and not Stops()[92511])
    api.Set("shadowfangkeep", left, false)
    flush(Timers)
    assert(not next(Stops()) and #TerrainRoute == 1, "Clearing selected pickups leaves the locked quest intact")
    TerrainActions.toggleRouteLock()
    locations.RegionMap = originalRegion
    opts.trackerAllAreas, locations.RegionFilter, C_QuestLog.IsOnQuest = all, region, priorOn
    locations.VisitDungeonPickups, locations.GetPickups = prior, normal
    rebuild()
end
-- The dungeon toggle filters accepted work. A new dungeon quest on the way
-- still gets a possible pickup pin, then a confirmed pin when the game reports it.
QuestLoomDB.options.includeDungeonQuests = false
for _, sort in ipairs({ "xp", "gold", "route", "travel", "areas", "region", "distance", "log", "name", "teammates" }) do
    QuestLoomDB.options.partyQuestSort = sort
    QuestLoomDB.options.completionist = true
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92501 and TerrainRoute[2].questID == 92104, sort)
    assert(TerrainRoute[1].possiblePickupCount == 1 and TerrainRoute[1].pickupDetour < 20)
end
do
    local locations = QL.QuestieLocations
    local previous, getCount = locations.GetPickups, C_Item.GetItemCount
    local carried, banked = 0, 0
    C_Item.GetItemCount = function(id, bank)
        if id == 209851 then return carried + (bank and banked or 0) end
        return getCount(id, bank)
    end
    locations.GetPickups = function(anchor, include)
        if anchor.mapID == 1421 and include(78149) and locations.BookPickupAvailable(78149, "2:123") then
            return {{id=78149, title="Fury of the Land", point={mapID=1421, x=.562, y=.092, giver="2:123"}}}
        end
        return {}
    end
    local function Bags(bag, bank)
        carried, banked = bag, bank
        events:OnEvent("BAG_UPDATE_DELAYED")
        flush(Timers)
    end
    rebuild()
    assert(TerrainRoute[1].questID == 78149 and TerrainRoute[1].possiblePickupCount == 1)
    Bags(1, 0)
    assert(#TerrainRoute == 1 and TerrainRoute[1].questID == 92104, "Looting a library book clears a possible pickup")
    Bags(0, 1)
    assert(#TerrainRoute == 1, "Depositing a collected book does not restore its pickup")
    Bags(0, 0)
    assert(TerrainRoute[1].questID == 78149)
    TerrainActions.toggleRouteLock()
    rebuild() -- Locked routes skip pickup discovery with minimap interests off.
    Bags(1, 0)
    assert(QL.Tracker.routeLock and #TerrainRoute == 1 and TerrainRoute[1].questID == 92104,
        "Remove collected books from a locked plan without unlocking other stops")
    locations.GetPickups, C_Item.GetItemCount = previous, getCount
    TerrainActions.toggleRouteLock()
    rebuild()
end
local _, pins = WorldTrailOn(1421)
assert(pins[1].number.text == "1+" and pins[1].number.color[1] == 0)
assert(TerrainActions.inspectQuest(92501).reason:match("^Possible pickup along your route"))
QuestLoomDB.options.completionist = false
TerrainActions.sortChanged()
assert(TerrainRoute[1].questID == 92501, "Fixed sorts also consider pickups with Completionist off")
TerrainActions.makeNext(92104, true)
assert(TerrainRoute[1].questID == 92104 and TerrainRoute[1].manualNext)
TerrainActions.makeNext(92104, false)
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 1 end
TerrainActions.sortChanged()
assert(#TerrainRoute == 1 and TerrainRoute[1].questID == 92104)
C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end
inLog = true
TerrainActions.sortChanged()
assert(#TerrainRoute == 1, "Do not route offers already accepted")
inLog, completed = false, true
TerrainActions.sortChanged()
assert(#TerrainRoute == 1, "Do not route offers already completed")
completed = false
position.x, position.y = .53, .20
TerrainActions.sortChanged()
assert(#TerrainRoute == 1)
position.x, position.y, time = .576, .105, time + 4
TerrainTick()
flush(Timers)
assert(TerrainRoute[1].questID == 92501, "Reconsider offers on approach without a quest or settings event")
C_QuestLog.GetQuestsOnMap = function()
    return { { questID = 92501, x = .562, y = .092, isQuestStart = true, isDungeonQuest = true },
        { questID = 92502, x = .57, y = .103, isQuestStart = true, inProgress = true },
        { questID = 92503, x = .57, y = .103 } }
end
TerrainActions.sortChanged()
assert(#TerrainRoute == 2 and TerrainRoute[1].questID == 92501 and TerrainRoute[1].possiblePickupCount == 0)
assert(TerrainActions.inspectQuest(92501).source == "Game map · quest start")
QuestLoomDB.options.includeDungeonQuests = true
print("Verified dungeon pickups with accepted dungeon routing off, all sorts, movement, capacity and native precedence")

-- An undiscovered station is never a travel instruction. After unlocking it,
-- the character can use a ticket that the taxi UI actually offers.
do
    assert(events.registered.TAXIMAP_OPENED and events.registered.TAXIMAP_CLOSED
        and events.registered.TAXI_NODE_STATUS_CHANGED and events.registered.PLAYER_MONEY)
    C_Map.GetBestMapForUnit = function() return 1421 end
    mapBounds[1415] = {0, 0, 20000, 15000, 1}
    local landingBounds = mapBounds[1421]
    local remoteMap = 91004
    -- The remote map's artwork includes a strip of its neighbor, including
    -- the landing. There is no learned flight master in the quest's zone.
    mapBounds[remoteMap] = {landingBounds[1] + .8 * landingBounds[3], landingBounds[2],
        .3 * landingBounds[3], landingBounds[4], 1}
    C_Map.GetMapInfo = function(id)
        if id == 1415 then return {name="Eastern Kingdoms", mapType=2} end
        return {name=id == remoteMap and "East Fen" or "Silverpine Forest", mapType=3, parentMapID=1415}
    end
    local wallet, unlockedStation = 200, false
    GetMoney = function() return wallet end
    GetTaxiMapID = function() return 1415 end
    local function nativeNode(id, name, slot, x, state, undiscovered, mapID)
        local positionOnMap = vector(x, .5)
        if mapID == 1415 then
            local _, world = C_Map.GetWorldPosFromMapPos(1421, positionOnMap)
            _, positionOnMap = C_Map.GetMapPosFromWorldPos(1, world, 1415)
        end
        return {nodeID=id, name=name, slotIndex=slot, position=positionOnMap, faction=1,
            state=state, isUndiscovered=undiscovered, useSpecialIcon=false, isMapLayerTransition=false}
    end
    local function atlas(id)
        return {
            nativeNode(141, "West Post, Silverpine Forest", 1, .15, 0, not unlockedStation, id),
            nativeNode(142, "East Post, Silverpine Forest", 2, .85, 1, false, id),
        }
    end
    C_TaxiMap = {
        GetTaxiNodesForMap = function(id) if id == 1421 or id == 1415 then return atlas(id) end end,
        GetAllTaxiNodes = function(id) assert(id == 1415) return atlas(id) end,
    }
    TaxiNodeCost = function(slot) assert(slot == 2) return 75 end
    GetNumRoutes = function(slot) assert(slot == 2) return 1 end
    TaxiNodePosition = function(slot) return slot == 1 and .15 or .85, .5 end
    local opt = QuestLoomDB.options
    local trailLegs = opt.trackerMapStops
    opt.partyQuestSort, opt.completionist, opt.gatheringDetours = "log", false, false
    opt.flightRouting, opt.hearthstoneRouting, opt.trackerMapStops = true, false, 2
    position.x, position.y = .14, .5
    C_QuestLog.GetQuestsOnMap = function()
        return {{questID=92104, x=.15, y=.50, isQuestStart=true}}
    end
    C_QuestLog.GetNextWaypoint = function() return 1421, .86, .5 end
    QL.QuestieLocations.GetPickups = function() return {} end
    QL.QuestieLocations.GetFlightMasters = function() return {} end

    viewedMap = 1421
    local function checkMarkers(title, landing)
        update(nil, .2)
        local mini, board, land, overflight = false, false, false, false
        for _, marker in ipairs(TerrainFrames) do
            local info = marker.info
            if marker.visible and type(info) == "table" then
                assert(title, "No stale station pins after the advice is cleared")
                if marker.parent == Minimap then
                    mini = info.station.id == 141 and info.title == title
                elseif marker.parent == canvas then
                    board = board or (info.station.id == 141 and info.title == title)
                    land = land or (info.station.id == 142 and info.title == "Continue on foot")
                end
            elseif marker.visible and marker.parent == canvas and type(marker.color) == "table"
                and type(marker.x) == "number" and math.abs(marker.x) < 100 then
                overflight = true
            end
        end
        if title then assert(mini and board and land == landing, "Station guidance on both maps") end
        if landing then assert(not overflight, "The flight must not be drawn as a walk between the two masters") end
    end
    events:OnEvent("QUEST_LOG_UPDATE")
    events:OnEvent("TAXI_NODE_STATUS_CHANGED")
    flush(Timers)
    assert(not hearthHint, "An undiscovered station must not become a planned stop")
    checkMarkers(nil, false)
    unlockedStation = true
    position.x = .15
    events:OnEvent("TAXI_NODE_STATUS_CHANGED")
    flush(Timers)
    assert(not hearthHint, "Two learned stations do not establish an offered ticket")
    events:OnEvent("TAXIMAP_OPENED", 1)
    flush(Timers)
    assert(hearthHint and hearthHint.kind == "flight" and hearthHint.from.id == 141
        and hearthHint.to.id == 142 and hearthHint.fare == 75 and hearthHint.walkAfter > 0)
    assert(#TerrainRoute == 1 and TerrainRoute[1].questID == 92104 and TerrainRoute[1].x == .86,
        "The accepted quest routes to its destination, not a POI marking where it started")
    checkMarkers("Board flight to East Post, Silverpine Forest", true)
    do
        -- Like The Sepulcher to Undercity for Rot Hide Origins, the turn-in
        -- and the landing are outside the current region on a custom route.
        local db, log = QL.QuestieLocations, C_QuestLog
        local oldEnum, all, custom = Enum, opt.trackerAllAreas, opt.customRoute
        local chain, waypoint, complete = db.ChainReturns, log.GetNextWaypoint, log.IsComplete
        local landing = QL.FlightNetwork.Snapshot().nodes[142]
        local landingMapID, landingX = landing.mapID, landing.x
        landing.mapID, landing.x = remoteMap, (.85 - .8) / .3
        Enum = {UIMapType={Zone=3, Micro=5}}
        opt.trackerAllAreas, opt.customRoute = false, {["quest:92104:turnIn"]=1}
        log.GetNextWaypoint = function() return remoteMap, .2, .5 end
        log.IsComplete = function(id) return id == 92104 end
        db.ChainReturns = function(id, _, _, objective) return id == 92104 and not objective end
        rebuild()
        assert(#TerrainRoute == 1 and TerrainRoute[1].mapID == remoteMap and opt.customRoute,
            "Current Region admits the returning chain's custom turn-in")
        assert(hearthHint and hearthHint.kind == "flight" and hearthHint.from.id == 141
            and hearthHint.to.id == 142 and hearthHint.fare == 75, "Use a learned flight to the remote turn-in")
        log.GetNextWaypoint = waypoint
        rebuild()
        assert(#TerrainRoute == 1 and not hearthHint, "Local-only routes still exclude out-of-region flights")
        local network = QL.FlightNetwork.Snapshot()
        local oldBest, oldTicker, oldTaxi = C_Map.GetBestMapForUnit, C_Timer.NewTicker, UnitOnTaxi
        local taxiTick, flying
        C_Timer.NewTicker = function(_, tick)
            taxiTick = tick
            return {Cancel=function() taxiTick = nil end}
        end
        UnitOnTaxi = function() return flying end
        local stone = QL.Hearthstone
        local bind, readyStone = stone.CurrentBind, stone.Ready
        stone.Ready = function() return true end
        opt.hearthstoneRouting = true
        stone.CurrentBind = function() return "East Post", landing end
        wallet = 74
        rebuild()
        assert(not hearthHint, "Keep an unrelated out-of-region inn out of travel advice")
        log.GetNextWaypoint = function() return remoteMap, .2, .5 end
        rebuild()
        assert(hearthHint and hearthHint.kind == "hearth", "Allow the inn in a returning chain's destination region")
        wallet = 200
        stone.CurrentBind = function() return "West Post", network.nodes[141] end
        network.edges[142] = {[141]={fare=75, seconds=106, measured=true}}
        completionLog = {92104, 92102}
        log.GetNextWaypoint = function(id)
            if id == 92104 then return remoteMap, .2, .5 end
            return 1421, .1, .5
        end
        opt.customRoute["quest:92102:objective"] = 2
        rebuild()
        update(nil, .2)
        assert(hearthHint.nextTravel and hearthHint.nextTravel.to.id == 141 and TerrainRoute[2].terrainHint == "Via flight path")
        local dots, returns = WorldTrailOn(1421), 0
        assert(#dots > 0, "Walk between the landing and the quest")
        for _, dot in ipairs(dots) do assert(math.abs(dot.x) > 100, "Both flights break the walking trail") end
        for _, marker in ipairs(TerrainFrames) do
            local info = marker.info
            if marker.visible and marker.parent == canvas and type(info) == "table" and info.station == landing then
                returns = returns + 1
                assert(info.label == "After #1, fly to West Post")
            end
        end
        assert(returns == 1, "One return label at the shared landing and boarding master")
        taxiHooks.TakeTaxiNode(2)
        flying, time = true, time + 1
        assert(taxiTick)()
        C_Map.GetBestMapForUnit = function() return remoteMap end
        flying, time, position.x = false, time + 80, landing.x
        assert(taxiTick)()
        flush(Timers)
        assert(TerrainRoute[1].questID == 92104 and hearthHint and hearthHint.index == 2 and hearthHint.to.id == 141,
            "Keep the flight back after landing in the other region")
        completionLog = {92102}
        local oldOnQuest = log.IsOnQuest
        log.IsOnQuest = function(id) return id == 92102 end
        events:OnEvent("QUEST_LOG_UPDATE")
        flush(Timers)
        assert(hearthHint and hearthHint.index == 1 and hearthHint.to.id == 141, "Return after the hand-in")
        wallet = 74
        events:OnEvent("PLAYER_MONEY")
        flush(Timers)
        assert(hearthHint and hearthHint.kind == "hearth", "Fall back to the original region's inn after spending money")
        wallet = 200
        do
            local previousMap, previousWaypoint = C_Map.GetBestMapForUnit, log.GetNextWaypoint
            local previousComplete, previousOn = log.IsComplete, log.IsOnQuest
            C_Map.GetBestMapForUnit = function() return 1458 end
            log.GetNextWaypoint = function() return 1421, .1, .5 end
            log.IsComplete, log.IsOnQuest = function() return true end, function() return true end
            completionLog = {446, 92102}
            db.ChainReturns = function(id, inside, _, objective)
                return id == 446 and not objective and inside({mapID=1458,x=.84,y=.17})
            end
            rebuild()
            assert(#TerrainRoute == 1 and TerrainRoute[1].questID == 446,
                "In Undercity, keep the scroll delivery to the Sepulcher without admitting other Silverpine stops")
            C_Map.GetBestMapForUnit, log.GetNextWaypoint = previousMap, previousWaypoint
            log.IsComplete, log.IsOnQuest = previousComplete, previousOn
        end
        opt.hearthstoneRouting = false
        stone.CurrentBind, stone.Ready = bind, readyStone
        C_Map.GetBestMapForUnit, C_Timer.NewTicker, UnitOnTaxi = oldBest, oldTicker, oldTaxi
        position.x, completionLog, network.edges[142] = .15, {92104}, nil
        log.IsOnQuest = oldOnQuest
        db.ChainReturns = function() return false end
        events:OnEvent("QUEST_LOG_UPDATE")
        flush(Timers)
        assert(#TerrainRoute == 0 and not hearthHint, "An unrelated turn-in and its flight stay out of scope")
        log.GetNextWaypoint = waypoint
        landing.mapID, landing.x = landingMapID, landingX
        db.ChainReturns, log.IsComplete = chain, complete
        Enum, opt.trackerAllAreas, opt.customRoute = oldEnum, all, custom
        rebuild()
    end
    do
        local oldBind, oldCooldown = GetBindLocation, C_Container.GetItemCooldown
        GetBindLocation = function() return "West Post" end
        opt.hearthstoneRouting = true
        events:OnEvent("CONFIRM_BINDER", "West Post")
        events:OnEvent("HEARTHSTONE_BOUND")
        position.y = .005
        rebuild()
        assert(hearthHint and hearthHint.kind == "hearth" and hearthHint.from.id == 141 and hearthHint.to.id == 142)
        local dots = WorldTrailOn(1421)
        local hearthMarker = HearthPin(Minimap)
        assert(HearthPin(canvas) and hearthMarker
            and hearthMarker.info.detail == "Use your Hearthstone here. Then fly to East Post, Silverpine Forest.")
        assert(#dots > 0, "Show the walk to the quest after the flight")
        for _, dot in ipairs(dots) do assert(dot.x >= 280, "Resume the trail at the flight landing") end
        position.y = .5
        C_Container.GetItemCooldown = function() return GetTime(), 3600, 1 end
        events:OnEvent("PLAYER_ENTERING_WORLD")
        flush(Timers)
        assert(hearthHint and hearthHint.kind == "flight")
        checkMarkers("Board flight to East Post, Silverpine Forest", true)
        opt.hearthstoneRouting = false
        GetBindLocation, C_Container.GetItemCooldown = oldBind, oldCooldown
    end
    C_QuestLog.GetNextWaypoint = function() return remoteMap, .55, .5 end
    viewedMap = remoteMap
    rebuild()
    update(nil, .2)
    assert(hearthHint and hearthHint.to.mapID ~= remoteMap and TerrainRoute[1].mapID == remoteMap)
    local boardTooltip, walkTooltip, walkingDots
    local oldTooltip = GameTooltip
    GameTooltip = {
        SetOwner=none, Show=none, IsOwned=function() return false end,
        SetText=function(self, title) self.title=title end, AddLine=function(self, detail) self.detail=detail end,
    }
    for _, marker in ipairs(TerrainFrames) do
        local info = marker.info
        if marker.visible and type(info) == "table" then
            marker:OnEnter()
            if marker.parent == Minimap then
                assert(GameTooltip.title == "Board flight to East Post, Silverpine Forest")
                assert(GameTooltip.detail == "Board here at West Post, Silverpine Forest. After landing, walk to East Fen.")
                boardTooltip = true
            elseif marker.parent == canvas then
                assert(GameTooltip.title == "Walk to East Fen" and marker.travelText.text == GameTooltip.title)
                assert(GameTooltip.detail == "Start walking here after landing at East Post, Silverpine Forest.")
                assert(marker.texture.path == "Interface\\Icons\\INV_Boots_05")
                walkTooltip = true
            end
        elseif marker.visible and marker.parent == canvas and type(marker.color) == "table"
            and type(marker.x) == "number" and marker.x < 400 * (.55 * 2 - 1) then
            walkingDots = true
        end
    end
    GameTooltip = oldTooltip
    assert(boardTooltip and walkTooltip and walkingDots, "The adjacent zone shows a walk, not a flight into the quest zone")
    C_QuestLog.GetNextWaypoint = function() return 1421, .86, .5 end
    viewedMap = 1421
    rebuild()
    events:OnEvent("TAXIMAP_CLOSED")
    local reads, originalLogCount = 0, C_QuestLog.GetNumQuestLogEntries
    C_QuestLog.GetNumQuestLogEntries = function() reads = reads + 1 return originalLogCount() end
    wallet = 50
    events:OnEvent("PLAYER_MONEY")
    flush(Timers)
    assert(not hearthHint and reads == 0, "Requote fares without scanning accepted quests")
    checkMarkers(nil, false)
    wallet = 200
    events:OnEvent("PLAYER_MONEY")
    events:OnEvent("QUEST_LOG_UPDATE")
    local beforeFlush = reads
    flush(Timers)
    assert(hearthHint and hearthHint.kind == "flight" and reads == beforeFlush + 2,
        "Quest changes take precedence over a queued rerank")
    C_QuestLog.GetNumQuestLogEntries = originalLogCount
    opt.flightRouting = false
    TerrainActions.flightsChanged()
    flush(Timers)
    assert(not hearthHint)
    local chat, originalPrint = {}, print
    print = function(msg) chat[#chat + 1] = msg end
    SlashCmdList.QUESTLOOM("flights")
    print = originalPrint
    local output = table.concat(chat, " ")
    assert(output:find("West Post", 1, true) and output:find("East Post", 1, true))
    C_QuestLog.GetQuestsOnMap = function() return {} end

    do
        local delivery, localHandIn = 92104, 92105
        local oldInfo, oldCount = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries
        local oldWaypoint, oldComplete = C_QuestLog.GetNextWaypoint, C_QuestLog.IsComplete
        local oldReward, oldOnQuest = C_QuestLog.GetQuestLogRewardXP, C_QuestLog.IsOnQuest
        local mainTick, taxiTick, previousTicker = TerrainTick, nil, C_Timer.NewTicker
        C_Timer.NewTicker = function(_, tick)
            taxiTick = tick
            return { Cancel = function() taxiTick = nil end }
        end
        local flying, dropDelivery = false, false
        UnitOnTaxi = function() return flying end
        opt.flightRouting, opt.partyQuestSort = true, "xp"
        C_QuestLog.GetInfo = function(i)
            local id = not dropDelivery and i == 1 and delivery or localHandIn
            return { questID = id, title = id == delivery and "Distant delivery" or "Local hand-in" }
        end
        C_QuestLog.GetNumQuestLogEntries = function()
            local count = dropDelivery and 1 or 2
            return count, count
        end
        -- Land beside the small turn-in, with the much larger payout a few
        -- steps away. Either order uses the flight and their travel is comparable.
        C_QuestLog.GetNextWaypoint = function(id) return 1421, id == delivery and .845 or .85, .5 end
        C_QuestLog.GetQuestLogRewardXP = function(id) return id == delivery and 18000 or 100 end
        C_QuestLog.IsComplete = function() return true end
        C_QuestLog.IsOnQuest = function(id) return id == localHandIn or id == delivery and not dropDelivery end
        local function board()
            position.x, position.y = .15, .5
            TerrainActions.sortChanged()
            events:OnEvent("TAXIMAP_OPENED", 1)
            flush(Timers)
            assert(TerrainRoute[1].questID == delivery and hearthHint and hearthHint.index == 1
                and hearthHint.to.id == 142, "XP mode must start with the farther delivery and a bookable flight")
            events:OnEvent("TAXIMAP_CLOSED")
            taxiHooks.TakeTaxiNode(2)
            flying, time = true, time + 1
            assert(taxiTick)()
            mainTick()
        end
        local function land()
            flying, position.x, time = false, .85, time + 80
            mainTick()
            flush(Timers)
        end
        board()
        events:OnEvent("PLAYER_MONEY")
        flush(Timers)
        assert(TerrainRoute[1].questID == delivery, "A rebuild during flight must not retarget the journey")
        land()
        assert(TerrainRoute[1].questID == delivery, "The route ticker may detect landing before the taxi ticker")
        assert(taxiTick)()
        flush(Timers)
        assert(TerrainRoute[1].questID == delivery and TerrainRoute[1].taxiContinuation and not hearthHint)
        time = time + 4
        mainTick()
        flush(Timers)
        assert(TerrainRoute[1].questID == delivery, "Normal movement reevaluation keeps the confirmed flight's quest")
        assert(QL.Router.StopReason(TerrainRoute[1], "xp"):find("flew here", 1, true))
        TerrainActions.rebuild()
        flush(Timers)
        assert(TerrainRoute[1].questID == localHandIn and not TerrainRoute[1].taxiContinuation,
            "A fresh XP route ranks the now-adjacent hand-in first without flight intent")

        board()
        taxiHooks.TaxiRequestEarlyLanding()
        land()
        assert(not taxiTick and TerrainRoute[1].questID == localHandIn and not TerrainRoute[1].taxiContinuation)

        board()
        land()
        assert(taxiTick)()
        flush(Timers)
        dropDelivery = true
        events:OnEvent("QUEST_TURNED_IN", delivery)
        flush(Timers)
        assert(TerrainRoute[1].questID == localHandIn and not TerrainRoute[1].taxiContinuation)
        C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries = oldInfo, oldCount
        C_QuestLog.GetNextWaypoint, C_QuestLog.IsComplete = oldWaypoint, oldComplete
        C_QuestLog.GetQuestLogRewardXP, C_QuestLog.IsOnQuest = oldReward, oldOnQuest
        C_Timer.NewTicker, UnitOnTaxi = previousTicker, nil
    end
    opt.trackerMapStops = trailLegs
end
print("Verified bookable flight pin destinations, separate cross-zone walking guidance, fare changes, and /ql flights")
print("Verified a followed XP flight preserves its quest at landing, while rebuilding, early landing and turn-in release it")

do
    -- A ready reward and several DB-only starts in one hub. The game's quest
    -- distance points somewhere else for the second accepted quest.
    mapBounds[1421] = {0, 0, 1000, 1000, 1}
    position.x, position.y = .30, .50
    local ids, x = {92601, 92602}, {.573, .85}
    C_QuestLog.GetNumQuestLogEntries = function() return #ids, #ids end
    C_QuestLog.GetInfo = function(index) return {questID=ids[index], title="Hub test " .. index} end
    C_QuestLog.GetNextWaypoint = function(id) return 1421, x[id - 92600], .50 end
    C_QuestLog.GetDistanceSqToQuest = function(id) return id == 92601 and 500^2 or 75^2, true end
    C_QuestLog.IsComplete = function() return true end
    C_QuestLog.IsOnQuest = function(id) return id == 92601 or id == 92602 end
    C_QuestLog.IsQuestFlaggedCompleted = function() return false end
    QL.QuestieLocations.GetPickups = function(start)
        return {
            {id=92610, title="West giver", point={mapID=start.mapID, x=.538, y=.50}},
            {id=92611, title="East giver", point={mapID=start.mapID, x=.62, y=.50}},
            {id=92612, title="Northeast giver", point={mapID=start.mapID, x=.624, y=.52}},
        }
    end
    QuestLoomDB.options.partyQuestSort = "distance"
    for _, completionist in ipairs({false, true}) do
        QuestLoomDB.options.completionist = completionist
        TerrainActions.sortChanged()
        assert(TerrainRoute[1].questID == 92601 and routedDistanceSq[92601] < routedDistanceSq[92602],
            "Nearest first uses the actual routed waypoint and hands in before visiting the hub's possible pickups")
        assert(TerrainRoute[2].pickupCount > 0 and TerrainRoute[3].pickupCount > 0
            and TerrainRoute[#TerrainRoute].questID == 92602, "Keep the possible pickups on the same visit")
    end
    position.x = .50
    TerrainActions.sortChanged()
    assert(TerrainRoute[1].questID == 92610, "A cheap offer right in front of the player can still go first")

    -- A long objective on the opposite side saves a return walk on paper,
    -- but delays a much faster payout. The same geography works for quick work.
    position.x, x[2] = .30, .12
    C_QuestLog.IsComplete = function(id) return id == 92601 end
    C_QuestLog.GetQuestLogRewardXP = function(id) return id == 92601 and 3300 or 9500 end
    QL.QuestieLocations.GetPickups = function() return {} end
    QL.QuestieLocations.FindTurnIn = function() return {mapID=1421, x=.574, y=.50} end
    local items = 190
    C_QuestLog.GetQuestObjectives = function()
        return {{type="item", numFulfilled=0, numRequired=items}}
    end
    QuestLoomDB.options.partyQuestSort = "xp"
    TerrainActions.sortChanged()
    assert(TerrainRoute[1].questID == 92601 and TerrainRoute[2].estimate.seconds > 90 * 60
        and TerrainRoute[2].estimate.rate < TerrainRoute[1].estimate.rate,
        "Completionist counts objective time before delaying the next XP payout")
    items = 1
    TerrainActions.sortChanged()
    assert(TerrainRoute[1].questID == 92602 and TerrainRoute[1].estimate.rate > TerrainRoute[2].estimate.rate,
        "Quick objectives can beat a ready delivery when they pay out faster")
    TerrainActions.moveWaypoint(TerrainRoute[2], TerrainRoute[1], false)
    assert(QuestLoomDB.options.customRoute and TerrainRoute[1].questID == 92601)
    TerrainActions.skip(TerrainRoute[2], 92602)
    flush(Timers)
    assert(TerrainActions.isSkipped(92602) and #TerrainRoute == 1 and TerrainRoute[1].questID == 92601)
    TerrainActions.rebuild()
    flush(Timers)
    assert(not TerrainActions.isSkipped(92602) and #TerrainRoute == 2)
    ids = {92602}
    C_QuestLog.IsOnQuest = function(id) return id == 92602 end
    events:OnEvent("QUEST_TURNED_IN", 92601)
    flush(Timers)
    assert(QuestLoomDB.options.customRoute and TerrainRoute[1].customOrder)
    C_QuestLog.IsComplete = function() return true end
    events:OnEvent("QUEST_LOG_UPDATE")
    flush(Timers)
    assert(not QuestLoomDB.options.customRoute and QuestLoomDB.options.partyQuestSort == "xp"
        and TerrainRoute[1].kind == "turnIn" and not TerrainRoute[1].customOrder,
        "The last ordered objective is done. Its hand-in uses the previous XP sort")
end
print("Verified waypoint-based Nearest first, pickups after a hub hand-in, and work-aware Completionist ordering")

do
    local entries = {
        {isHeader=true, title="City of Dalaran"}, {questID=92621, title="Dungeon objective", isDungeonQuest=true},
        {isHeader=true, title="Shadowfang Keep"}, {questID=92622, title="Other dungeon objective", isDungeonQuest=true},
        {isHeader=true, title="Hillsbrad Foothills"}, {questID=92623, title="Outdoor objective"},
    }
    C_QuestLog.GetNumQuestLogEntries = function() return #entries, 3 end
    C_QuestLog.GetInfo = function(index) return entries[index] end
    C_QuestLog.GetNextWaypoint = function(id) return 1421, (id - 92620) * .2, .5 end
    C_QuestLog.IsComplete = function() return false end
    local opts = QuestLoomDB.options
    opts.dungeonFocus, opts.includeDungeonQuests, opts.partyQuestSort = "shadowfangkeep", false, "log"
    local zoneName, zoneType = "Hillsbrad Foothills", "none"
    GetInstanceInfo = function() return zoneName, zoneType end
    local function CheckRoute(event, focus, quest)
        events:OnEvent(event)
        flush(Timers)
        assert(TerrainActions.getDungeonFocus() == focus)
        assert(#TerrainRoute == 1 and TerrainRoute[1].questID == quest)
    end
    CheckRoute("PLAYER_ENTERING_WORLD", "shadowfangkeep", 92622)
    zoneName, zoneType = "Dalaran", "party"
    CheckRoute("PLAYER_ENTERING_WORLD", "cityofdalaran", 92621)
    assert(opts.dungeonFocus == "shadowfangkeep", "Automatic focus leaves the saved manual choice intact")
    TerrainActions.dungeonFocusChanged(nil)
    CheckRoute("ZONE_CHANGED_NEW_AREA", nil, 92623)
    assert(opts.dungeonFocus == "shadowfangkeep", "All quests is temporary inside an automatically focused dungeon")
    zoneName, zoneType = "Hillsbrad Foothills", "none"
    CheckRoute("PLAYER_ENTERING_WORLD", "shadowfangkeep", 92622)
    zoneName, zoneType = "Dalaran", "party"
    CheckRoute("PLAYER_ENTERING_WORLD", "cityofdalaran", 92621)
    opts.autoDungeonFocus = false
    TerrainActions.autoDungeonFocusChanged()
    CheckRoute("ZONE_CHANGED_NEW_AREA", "shadowfangkeep", 92622)
    opts.dungeonFocus, opts.autoDungeonFocus = nil, true
    TerrainActions.autoDungeonFocusChanged()
    CheckRoute("ZONE_CHANGED_NEW_AREA", "cityofdalaran", 92621)
    zoneName, zoneType = "Test Raid", "raid"
    CheckRoute("PLAYER_ENTERING_WORLD", nil, 92623)
    local inside, minimap = IsInInstance, _G.GetMinimapZoneText
    events:OnEvent("PLAYER_ENTERING_WORLD")
    zoneName, zoneType = "", "none"
    IsInInstance = function() return true,"party" end
    _G.GetMinimapZoneText = function() return "Ragefire Chasm" end
    flush(Timers)
    assert(QL.DungeonRun.CurrentKey()=="ragefirechasm", "Recover late instance info after the portal")
    _G.GetMinimapZoneText = nil
    events:OnEvent("ZONE_CHANGED_NEW_AREA")
    flush(Timers)
    assert(QL.DungeonRun.CurrentKey()=="ragefirechasm", "Keep the known floor while party instance details are unavailable")
    IsInInstance = function() return false,"none" end
    events:OnEvent("PLAYER_ENTERING_WORLD")
    flush(Timers)
    assert(not QL.DungeonRun.CurrentKey())
    IsInInstance, _G.GetMinimapZoneText = inside, minimap
end
print("Verified automatic dungeon entry and exit, temporary manual overrides, restored preferences, and raid exclusion")

do
    -- The only globally reported waypoint is a ready delivery. Two other
    -- quests have objectives outside the player's zone, one hidden by a
    -- collapsed log heading. The continent preview should show them all.
    local delivery, hunt, supplies = 92801, 92802, 92803
    local otherZone, supplyZone = 91012, 91013
    local continent = 1415
    mapBounds[otherZone] = { 2100, 750, 2000, 1000, 1 }
    mapBounds[supplyZone] = { 4750, 1400, 1000, 1500, 1 }
    C_Map.GetMapInfo = function(id)
        if mapBounds[id] then return {name="Map " .. id, mapType=id == continent and 2 or 3} end
    end
    C_Map.GetBestMapForUnit = function() return 1421 end
    GetInstanceInfo = function() return "Home", "none" end
    C_QuestLog.GetNumQuestLogEntries = function() return 3, 3 end
    local entries = {
        {questID=delivery,title="Delivery"}, {questID=hunt,title="Remote hunt"}, {isHeader=true,title="Collapsed zone"},
    }
    C_QuestLog.GetInfo = function(index) return entries[index] end
    C_QuestLog.GetNumQuestWatches = function() return 1 end
    C_QuestLog.GetQuestIDForQuestWatchIndex = function() return supplies end
    C_QuestLog.GetLogIndexForQuestID = function() end
    C_QuestLog.GetTitleForQuestID = function() return "Supplies past the pass" end
    C_QuestLog.IsOnQuest = function(id) return id == delivery or id == hunt or id == supplies end
    C_QuestLog.IsComplete = function(id) return id == delivery end
    C_QuestLog.GetNextWaypoint = function(id) if id == delivery then return 1421, .9, .5 end end
    C_QuestLog.GetNextWaypointForMap = function(id, mapID)
        if id == hunt and mapID == otherZone then return .67, .5 end
    end
    C_QuestLog.GetQuestsOnMap = function() return {} end
    C_QuestLog.SetMapForQuestPOIs = function() error("Don't change the game's open map context") end
    C_QuestLog.GetQuestObjectives = function(id)
        if id == hunt then return {{type="monster",text="0/8 Ridge Hunter",finished=false}} end
        if id == supplies then
            return {{type="object",text="1/1 Old Cache",finished=true},
                {type="object",text="0/1 Remote Cache",finished=false}}
        end
    end
    LibQuestieDB = {
        RequireContract=function() return true end, flavor={name="Forever"},
        Support={Get=function(key)
            if key == "ZoneDB" then return {private={areaIdToUiMapId="return {[1]=1421,[2]=91012,[3]=91013}"}} end
        end},
        Quest={finishedBy=function() return {} end, objectives=function(id)
            if id == hunt then return { {{91}} } end
            if id == supplies then return {[2]={{92},{93}}} end
        end},
        Npc={name=function() return "Ridge Hunter" end, friendlyToFaction=function() return "AH" end,
            minLevel=function() return 20 end, maxLevel=function() return 20 end,
            spawns=function() return {[2]={{60,50}}} end},
        Object={name=function(id) return id == 92 and "Old Cache" or "Remote Cache" end,
            spawns=function(id) return id == 92 and {[1]={{35,50}}} or {[3]={{75,50}}} end},
    }
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", QL)
    local opts = QuestLoomDB.options
    opts.includeDungeonQuests, opts.completionist = true, false
    opts.terrainRouting, opts.flightRouting, opts.trackerMapStops = false, false, "all"
    local oldAreas, oldEnum, oldLevel = opts.trackerAllAreas, Enum, UnitLevel
    Enum = {UIMapType={Zone=3}}
    opts.trackerAllAreas = true
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return 3 end
    viewedMap = continent
    position.x, position.y = .25, .5
    local function ContinentDots()
        local count = 0
        for _, frame in ipairs(TerrainFrames) do
            if frame.parent == canvas and frame.visible and type(frame.color) == "table"
                and type(frame.x) == "number" then count = count + 1 end
        end
        return count
    end
    for _, primary in ipairs({"route", "travel", "areas", "region", "xp", "gold", "teammates", "distance", "log", "name"}) do
        opts.partyQuestSort, opts.sortThen = primary, {primary == "areas" and "teammates" or "areas", "distance"}
        if primary == "distance" then opts.sortThen[2] = "name" end
        rebuild()
        assert(#TerrainRoute == 3, "Combined strategies retain every mapped quest with " .. primary)
    end
    opts.sortThen = nil
    for _, sort in ipairs({"route", "travel", "region", "distance"}) do
        opts.partyQuestSort = sort
        rebuild()
        update(nil, .2)
        local remotePins = {}
        for _, frame in ipairs(TerrainFrames) do
            if frame.parent == canvas and frame.visible and type(frame.stop) == "table" then
                remotePins[frame.stop.questID] = frame
            end
        end
        assert(#TerrainRoute == 3 and remotePins[delivery] and remotePins[hunt] and remotePins[supplies],
            "Every accepted quest with a waypoint, including collapsed rows, joins the continent route")
        assert(remotePins[hunt].stop.mapID == otherZone and remotePins[hunt].stop.x == .67
            and remotePins[hunt].stop.locationSource == "Game quest marker", "Prefer the game once the objective map is known")
        assert(remotePins[supplies].stop.mapID == supplyZone and remotePins[supplies].stop.x == .75
            and remotePins[supplies].stop.fromQuestieDB, "Use the unfinished remote object, not the completed local one")
        local all = ContinentDots()
        opts.trackerMapStops = 1
        update(nil, .2)
        assert(all > ContinentDots(), "All legs draws walking dots past the first numbered stop")
        opts.trackerMapStops = "all"
    end
    do
        LibQuestieDB.Quest.GetAllIds = function() return {} end
        local rows, getRows = {{type="object", text="0/1 Old Cache", finished=false},
            {type="object", text="0/1 Remote Cache", finished=false}}, C_QuestLog.GetQuestObjectives
        C_QuestLog.GetQuestObjectives = function(id) if id == supplies then return rows end return getRows(id) end
        local function objectives()
            local result = {}
            for _, entryPoint in ipairs(TerrainRoute) do
                if entryPoint.questID == supplies then
                    assert(entryPoint.objectiveIndex and not result[entryPoint.objectiveIndex])
                    result[entryPoint.objectiveIndex] = entryPoint
                end
            end
            return result
        end
        for _, primary in ipairs({"route","xp","log","distance"}) do
            opts.partyQuestSort, opts.sortThen = primary, nil
            TerrainActions.sortChanged()
            local objectivePins = objectives()
            assert(#TerrainRoute == 4 and objectivePins[1].mapID == 1421 and objectivePins[2].mapID == supplyZone)
            assert(objectivePins[1].targetLabel == "Old Cache" and objectivePins[2].targetLabel == "Remote Cache")
            assert(not QL.Router.SameWaypoint(objectivePins[1], objectivePins[2]))
        end
        local objectivePins = objectives()
        TerrainActions.skip(objectivePins[1], supplies)
        flush(Timers)
        assert(not objectives()[1] and objectives()[2] and not QuestLoomDB.skipped[supplies])
        TerrainActions.rebuild()
        flush(Timers)
        objectivePins = objectives()
        QL.Tracker.MoveDestination(objectivePins[2], 1421, .351, .5)
        objectivePins = objectives()
        assert(objectivePins[1].x == .35 and objectivePins[2].x == .351, "A manual move affects just one objective, even inside merge range")
        WorldTrailOn(1421)
        for _, surface in ipairs({canvas, Minimap}) do
            local shown = {}
            for _, token in ipairs(TerrainFrames) do
                if token.visible and token.parent == surface and type(token.stop) == "table" and token.stop.questID == supplies then
                    shown[#shown+1] = token
                end
            end
            assert(#shown == 2 and (shown[1].x-shown[2].x)^2 + (shown[1].y-shown[2].y)^2 >= 15^2,
                "Adjacent objectives keep separate readable tokens on both maps")
        end
        viewedMap = continent
        TerrainActions.moveWaypoint(objectivePins[2], objectivePins[1], false)
        assert(opts.customRoute["quest:" .. supplies .. ":objective:2"] < opts.customRoute["quest:" .. supplies .. ":objective:1"])
        TerrainActions.toggleRouteLock()
        rebuild()
        assert(#objectives() == 2, "A locked route retains both objectives")
        rows[1].finished = true
        rebuild()
        objectivePins = objectives()
        assert(not objectivePins[1] and objectivePins[2].x == .351, "Only completed rows drop off a locked route")
        TerrainActions.toggleRouteLock()
        opts.customRoute = nil
        QL.Tracker.MoveDestination(objectivePins[2], supplyZone, .75, .5)
        C_QuestLog.GetQuestObjectives = getRows
    end
    opts.trackerAllAreas = false
    TerrainActions.sortChanged()
    assert(#TerrainRoute == 1 and TerrainRoute[1].questID == delivery, "Leave remote objectives for their regions")
    UnitLevel = function() return 30 end
    entries[2].level = 30
    LibQuestieDB.Quest.GetAllIds = function() return {} end
    LibQuestieDB.Quest.objectives = function(id)
        if id == hunt then return { [5]={{{91,94},91,"Ridge Hunter"}} } end
    end
    LibQuestieDB.Npc.spawns = function(id)
        if id == 91 then return {[1]={{26,50}}} end
        return {[2]={{60,50}}}
    end
    LibQuestieDB.Npc.minLevel = function(id) return id == 91 and 34 or 29 end
    LibQuestieDB.Npc.maxLevel = LibQuestieDB.Npc.minLevel
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", QL)
    opts.partyQuestSort = "route"
    rebuild()
    local function huntStop()
        for _, entry in ipairs(TerrainRoute) do if entry.questID == hunt then return entry end end
    end
    assert(huntStop() and huntStop().mapID == 1421, "Use eligible local spawns before safer remote alternatives")
    opts.questDifficulty = "yellow"
    rebuild()
    assert(not huntStop(), "A blocked local spawn cannot send Current Region into another zone")
    opts.questDifficulty, opts.trackerAllAreas = nil, true
    TerrainActions.sortChanged()
    local choice = TerrainActions.inspectQuest(hunt)
    assert(choice.mapTarget.mapID == otherZone and choice.sites[1].mapID == otherZone)
    assert(#choice.zones==2 and huntStop().mapID==otherZone, "Prefer a safer alternative to a close orange enemy")
    local a, b = TerrainRoute[1], TerrainRoute[2]
    rebuild()
    assert(a ~= TerrainRoute[1] and b ~= TerrainRoute[2])
    TerrainActions.moveWaypoint(b, a, false)
    local function checkCustom()
        assert(opts.customRoute and TerrainRoute[1].questID == b.questID and TerrainRoute[2].questID == a.questID,
            "Reorder the route and keep it through recalculations")
    end
    checkCustom()
    TerrainActions.selectZone(hunt, 1421)
    assert(TerrainActions.inspectQuest(hunt).sites[1].mapID == 1421)
    assert(huntStop().mapID==1421 and opts.objectiveZones[hunt]==1421, "Selecting a zone rebuilds immediately")
    checkCustom()
    rebuild()
    checkCustom()
    opts.customRoute = nil
    assert(huntStop().mapID==1421)
    opts.questDifficulty="yellow"
    rebuild()
    assert(huntStop().mapID==otherZone and TerrainActions.inspectQuest(hunt).zones[2].blocked)
    opts.questDifficulty=nil
    TerrainActions.selectZone(hunt, false)
    assert(huntStop().mapID==otherZone and not opts.objectiveZones[hunt])
    Enum, UnitLevel, opts.trackerAllAreas = oldEnum, oldLevel, oldAreas
end
print("Verified remote quest objectives and collapsed log entries extend the numbered trail in both route and distance order")

do
    LibQuestieDB = nil
    assert(loadfile("QuestieLocations.lua"))("QuestLoom", QL)
    local plain, readyGrey, class, gear, green, offer = 92901, 92902, 92903, 92904, 92905, 92906
    local yellow, readyOrange, red, hardOffer = 92907, 92908, 92909, 92910
    local ids, levels = {plain, readyGrey, class, gear, green, yellow, readyOrange, red}, {12,12,12,12,26,30,34,36}
    UnitLevel = function() return 30 end
    C_QuestLog.GetTrivialRange = function() return 6 end
    C_QuestLog.GetNumQuestLogEntries = function() return #ids, #ids end
    C_QuestLog.GetMaxNumQuestsCanAccept = function() return 40 end
    C_QuestLog.GetInfo = function(index)
        return { questID=ids[index], level=levels[index], title="Quest " .. index }
    end
    C_QuestLog.IsOnQuest = function(id) return id >= plain and id <= red and id ~= offer end
    C_QuestLog.IsComplete = function(id) return id == readyGrey or id == readyOrange end
    C_QuestLog.GetQuestTagInfo = function(id) if id == class then return {tagID=21} end end
    C_QuestLog.GetNextWaypoint = function(id) return 1421, .1 * (id - 92900), .5 end
    C_QuestLog.GetQuestsOnMap = function()
        return {
            {questID=offer, title="Old offer", x=.25, y=.5, isQuestStart=true, level=10},
            {questID=hardOffer, title="Hard offer", x=.25, y=.5, isQuestStart=true, level=36},
        }
    end
    _G.GetNumQuestLogRewards = function(id) return id == gear and 1 or 0 end
    _G.GetQuestLogRewardInfo = function(_, id)
        assert(id == gear)
        return "Armguards", nil, 1, nil, true, 91
    end
    local isUpgrade = true
    QL.GearPlanner.RewardUpgradeCheck = function()
        return function(id) if id == 91 and isUpgrade then return "Armguards" end end
    end
    local function Routed()
        local routed = {}
        for _, entry in ipairs(TerrainRoute) do
            for _, id in ipairs(entry.questIDs) do routed[id] = true end
        end
        return routed
    end
    local function Check(skippedGear)
        local routed = Routed()
        assert(not routed[plain] and not routed[readyGrey] and not routed[offer])
        assert(routed[class] and routed[green] and (not not routed[gear]) ~= skippedGear)
    end
    for _, sort in ipairs({"route", "xp", "distance", "log"}) do
        QuestLoomDB.options.partyQuestSort = sort
        rebuild()
        Check(false)
        assert(TerrainActions.inspectQuest(class).selection == "Kept on route · Class quest")
        assert(TerrainActions.inspectQuest(gear).selection == "Kept on route · Gear upgrade · Armguards")
    end
    isUpgrade = false
    events:OnEvent("PLAYER_EQUIPMENT_CHANGED")
    flush(Timers)
    Check(true)
    assert(Routed()[hardOffer] and Routed()[readyOrange])
    QuestLoomDB.options.questDifficulty = "yellow"
    TerrainActions.difficultyChanged()
    local routed = Routed()
    assert(routed[plain] and routed[readyGrey] and routed[offer] and routed[green] and routed[yellow])
    assert(not routed[readyOrange] and not routed[red] and not routed[hardOffer])
    assert(TerrainActions.inspectQuest(plain).canMakeNext)
    QuestLoomDB.options.questDifficulty = "grey"
    TerrainActions.difficultyChanged()
    routed = Routed()
    assert(routed[plain] and routed[readyGrey] and not routed[green] and not routed[yellow])
    QuestLoomDB.options.questDifficulty = nil
    TerrainActions.difficultyChanged()
    Check(true)
end
print("Verified inclusive difficulty caps for active quests, hand-ins and native offers alongside Automatic grey exceptions")

do
    -- A pair of starter-area objectives followed by ready deliveries and
    -- possible pickups at the next hub. The best individual rate is north.
    local town, nextTown, collect, chief, offer = 93201, 93202, 93203, 93204, 93205
    local ids = { town, nextTown, collect, chief }
    local function Point(x, y)
        return { mapID = 1421, x = .5 + x / 4000, y = .5 + y / 4000 }
    end
    local targets = { Point(-210, 454), Point(-183, 600), Point(18, 35), Point(618, 85) }
    local handIns = { [collect] = Point(-293, 5), [chief] = Point(-306, 26) }
    local complete = { [town] = true, [nextTown] = true }
    local rewards = { 410, 450, 440, 747 }
    local sweepExit = Point(118, -75)
    mapBounds[1421] = { 0, 0, 4000, 4000, 1 }
    position.x, position.y = .5, .5
    C_Map.GetBestMapForUnit = function() return 1421 end
    C_QuestLog.GetQuestsOnMap = function() return {} end
    C_QuestLog.GetNumQuestLogEntries = function() return #ids, #ids end
    C_QuestLog.GetInfo = function(index) return { questID = ids[index], title = "Quest " .. index } end
    C_QuestLog.IsComplete = function(id) return complete[id] == true end
    C_QuestLog.IsOnQuest = function(id) return id >= town and id <= chief end
    C_QuestLog.GetNextWaypoint = function(id)
        local at = complete[id] and handIns[id] or targets[id - town + 1]
        return at.mapID, at.x, at.y
    end
    C_QuestLog.GetQuestLogRewardXP = function(id) return rewards[id - town + 1] end
    C_QuestLog.GetQuestObjectives = function(id)
        return { { type = "item", numFulfilled = 0, numRequired = id == collect and 15 or 4 } }
    end
    QL.QuestieLocations.FindTurnIn = function(id) return handIns[id] end
    QL.QuestieLocations.GetObjectives = function(id) return id == collect and { targets[3] } or {} end
    QL.QuestieLocations.SpawnPlan = function(_, _, entry, _, project)
        local exit = project(sweepExit.mapID, sweepExit.x, sweepExit.y)
        return { entry = entry, exit = exit, path = { exit }, label = "Collection area",
            seconds = 440, killXP = 875, covered = { true } }
    end
    QL.QuestieLocations.GetPickups = function()
        return { { id = offer, title = "Village offer", point = Point(-202, 470) } }
    end
    local options = QuestLoomDB.options
    options.partyQuestSort, options.completionist = "xp", false
    options.flightRouting, options.hearthstoneRouting, options.gatheringDetours = false, false, false
    rebuild()
    assert(TerrainRoute[1].questID == collect and TerrainRoute[2].questID == chief
        and TerrainRoute[1].xpRoutePlan.travelSaved > 60, "Route local quests before the trip to the next hub")
    local townRate
    for _, entry in ipairs(TerrainRoute) do if entry.questID == town then townRate = entry.estimate.rate end end
    assert(townRate and TerrainRoute[1].estimate.rate < townRate, "The combined route can beat the best individual rate")
    assert(TerrainRoute[1].turnInCount == 0 and TerrainRoute[2].turnInCount == 0 and #TerrainRoute == 5)

    complete[collect] = true
    position.x, position.y = sweepExit.x, sweepExit.y
    events:OnEvent("QUEST_LOG_UPDATE")
    flush(Timers)
    assert(TerrainRoute[1].questID == chief, "Finish the adjacent work before collecting both local rewards")
    complete[chief] = true
    position.x, position.y = targets[4].x, targets[4].y
    events:OnEvent("QUEST_LOG_UPDATE")
    flush(Timers)
    assert(TerrainRoute[1].turnInCount > 0 and (TerrainRoute[1].questID == collect or TerrainRoute[1].questID == chief),
        "The planned hand-in becomes an active waypoint after quest completion")
end
print("Verified starter-area XP route, possible pickups and promotion of live hand-ins after progress")

do
    local locations = QL.QuestieLocations
    local previous = locations.PickupTrainingChanged
    local received, changed = {}, false
    locations.PickupTrainingChanged = function(event)
        received[#received + 1] = event
        return changed
    end
    flush(Timers)
    for _, event in ipairs({"SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "SPELLS_CHANGED"}) do
        assert(events.registered[event])
        events:OnEvent(event)
    end
    assert(#received == 3 and #Timers == 0, "Unchanged training does not rebuild the route")
    changed = true
    events:OnEvent("SKILL_LINES_CHANGED")
    events:OnEvent("SPELLS_CHANGED")
    assert(#received == 5 and #Timers == 1, "Training refreshes the route through the existing event debounce")
    locations.PickupTrainingChanged = previous
    flush(Timers)
end

do
    local mover, actions = QL.WindowMover, {}
    QL.WindowMover = {
        Enable = function() actions[#actions + 1] = "on" end,
        SetEnabled = function(value) assert(value == false) actions[#actions + 1] = "off" end,
        Report = function() actions[#actions + 1] = "status" end,
    }
    for _, suffix in ipairs({ "", " on", " off", " status" }) do
        SlashCmdList.QUESTLOOM("windows" .. suffix)
    end
    assert(table.concat(actions, ",") == "on,on,off,status")
    QL.WindowMover = mover
end

do
    local options = QuestLoomDB.options
    local dances, locked, instance = 0, false, "none"
    _G.IsInInstance = function() return instance ~= "none", instance end
    _G.C_ChatInfo = {
        InChatMessagingLockdown = function() return locked end,
        PerformEmote = function(token, target, suppressMoveError)
            assert(token == "DANCE" and target == nil and suppressMoveError)
            dances = dances + 1
            return true
        end,
    }
    assert(options.danceOnLevelUp == false and events.registered.PLAYER_LEVEL_UP)
    SlashCmdList.QUESTLOOM("stop")
    events:OnEvent("PLAYER_LEVEL_UP", 31)
    assert(dances == 0)
    options.danceOnLevelUp = true
    events:OnEvent("QUEST_LOG_UPDATE")
    assert(dances == 0)
    events:OnEvent("PLAYER_LEVEL_UP", 32)
    assert(dances == 1, "Dance on an actual level-up while routing is paused")
    for _, kind in ipairs({ "pvp", "arena" }) do
        instance = kind
        events:OnEvent("PLAYER_LEVEL_UP", 33)
        assert(dances == 1)
    end
    instance, locked = "none", true
    events:OnEvent("PLAYER_LEVEL_UP", 34)
    assert(dances == 1, "Respect chat lockdown")
    locked = false
    events:OnEvent("PLAYER_LEVEL_UP", 35)
    assert(dances == 2)
    options.danceOnLevelUp = false
    events:OnEvent("PLAYER_LEVEL_UP", 36)
    assert(dances == 2)
end
print("Verified opt-in level-up dancing, paused routes, PvP and chat lockdown")

do
    local options = QuestLoomDB.options
    local oldGathering, oldExists, oldPosition, oldSecret = options.gatheringPins, UnitExists, UnitPosition, issecretvalue
    local oldRadius, oldCVar, oldFacing = C_Minimap.GetViewRadius, GetCVar, GetPlayerFacing
    local oldMap, oldWorld = C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos
    local selected, north, targetSpace, reads = true, 120, 1, 0
    options.gatheringPins = false
    assert(options.routePaused and not options.minimapTarget)
    UnitExists = function(unit) return unit=="target" and selected end
    UnitPosition = function(unit)
        if unit == "player" then return 100, 200, 5, 1 end
        reads = reads + 1
        return north, 170, 3, targetSpace
    end
    C_Minimap.GetViewRadius = function() return 100 end
    GetCVar = function() return "0" end
    update(nil,.2)
    assert(reads == 0, "Target tracking is opt-in")
    options.minimapTarget = true
    update(nil,.2)
    local targetPin = TerrainFrames[#TerrainFrames]
    assert(targetPin.visible and targetPin.parent == Minimap and targetPin.x == 30 and targetPin.y == 20)
    north = 150
    update(nil,.2)
    assert(targetPin.y == 50, "a moving target must refresh independently of the cached layout")
    GetCVar, GetPlayerFacing = function() return "1" end, function() return math.pi/2 end
    update(nil,.2)
    assert(math.abs(targetPin.x-50)<.001 and math.abs(targetPin.y+30)<.001)
    C_Minimap.GetViewRadius = function() return 40 end
    update(nil,.2)
    assert(not targetPin.visible, "Out-of-range targets must clear")
    C_Minimap.GetViewRadius = function() return 100 end
    targetSpace = 2
    update(nil,.2)
    assert(not targetPin.visible, "Do not cross instance spaces")
    targetSpace, north = 1, secret
    issecretvalue = function(value) return value == secret end
    update(nil,.2)
    assert(not targetPin.visible)
    assert(TerrainFrames[#TerrainFrames] == targetPin, "no corner badge for unknown positions")
    local oldIsUnit, oldRaid, oldGroup, oldPlates = UnitIsUnit, UnitInRaid, IsInGroup, C_NamePlate
    local oldParent = UIParent
    UIParent = widget({GetWidth=function() return 1600 end, GetHeight=function() return 900 end})
    C_Map.GetPlayerMapPosition = function(id, unit)
        if unit == "player" then return oldMap(id, unit) end
    end
    UnitPosition = function() error("restricted") end
    local plate = { IsVisible=function() return true end }
    C_NamePlate = { GetNamePlateForUnit=function(unit) assert(unit=="target") return plate end }
    update(nil,.2)
    local overhead = TerrainFrames[#TerrainFrames]
    assert(overhead.visible and overhead.relative == plate and overhead.anchor == "BOTTOM")
    assert(overhead.clamped and overhead.insets[1] < 0 and overhead.insets[2] > 0, "keep the diamond inside the screen")
    assert(not targetPin.visible and overhead.parent == UIParent, "only the visible nameplate gets a diamond")
    plate.IsVisible = function() return false end
    update(nil,.2)
    assert(not overhead.visible, "hidden nameplates cannot keep a diamond")
    plate.IsVisible = function() return true end
    plate.IsForbidden = function() return true end
    update(nil,.2)
    assert(not overhead.visible, "never anchor to a forbidden plate")
    plate = { IsVisible=function() return true end }
    update(nil,.2)
    assert(overhead.visible and overhead.relative == plate)
    events:OnEvent("PLAYER_TARGET_CHANGED")
    assert(not overhead.visible and not targetPin.visible)
    UnitPosition = function(unit)
        if unit == "player" then return 100, 200, 5, 1 end
        if unit == "party3" then return 115, 180, 5, 1 end
        if unit == "raid12" then return 120, 150, 5, 1 end
    end
    GetCVar = function() return "0" end
    update(nil,.2)
    assert(overhead.visible and not targetPin.visible, "a stranger has no known bearing")
    IsInGroup = function() return true end
    UnitIsUnit = function(a, b) return a == "target" and b == "party3" end
    update(nil,.2)
    assert(overhead.visible and targetPin.visible and targetPin.x == 20 and targetPin.y == 15)
    do
        local groupPosition = UnitPosition
        local east, south, heading = 200, 0, 0
        GetPlayerFacing = function() return heading end
        UnitPosition = function(unit)
            if unit == "player" then return 100, 200, 5, 1 end
            if unit == "party3" then return 100-south, 200-east, 5, 1 end
        end
        plate.IsVisible = function() return false end
        update(nil,.2)
        local edge = TerrainFrames[#TerrainFrames]
        assert(edge.visible and edge.parent == UIParent and edge.x == 776 and edge.y == 0)
        assert(not overhead.visible and not targetPin.visible, "right edge even beyond minimap range")
        UIParent.GetWidth = function() return 3440 end
        east, south = 160, 80
        update(nil,.2)
        assert(edge.x == 1696 and edge.y == -170, "diagonal on ultrawide stays on the right edge")
        UIParent.GetWidth = function() return 1600 end
        east, south = -25, 0
        update(nil,.2)
        assert(edge.visible and edge.x == -776 and targetPin.visible and targetPin.x == -25)
        heading = math.pi/2
        update(nil,.2)
        assert(not edge.visible and targetPin.x == -25, "turning toward target clears the edge on a north-up minimap")
        east = 25
        update(nil,.2)
        assert(edge.visible and math.abs(edge.x) < .001 and edge.y == -340, "behind the character")
        heading = secret
        update(nil,.2)
        assert(not edge.visible and targetPin.visible, "unreadable facing clears only the edge")
        heading = 0
        update(nil,.2)
        assert(edge.visible)
        UnitPosition = function() error("restricted") end
        update(nil,.2)
        assert(not edge.visible and not targetPin.visible, "never reuse a lost bearing")
        UnitPosition = groupPosition
        update(nil,.2)
        assert(edge.visible)
        events:OnEvent("PLAYER_TARGET_CHANGED")
        assert(not edge.visible)
        update(nil,.2)
        assert(edge.visible)
        plate.IsVisible = function() return true end
        update(nil,.2)
        assert(overhead.visible and not edge.visible, "a visible plate takes priority")
    end
    local oldShown = Minimap.IsShown
    Minimap.IsShown = function() return false end
    update(nil,.2)
    assert(overhead.visible and not targetPin.visible, "nameplate tracking is independent of minimap visibility")
    Minimap.IsShown = oldShown
    UnitInRaid = function(unit) if unit == "target" then return 12 end end
    update(nil,.2)
    assert(overhead.visible and targetPin.visible and targetPin.x == 50 and targetPin.y == 20)
    UnitIsUnit, UnitInRaid, IsInGroup = oldIsUnit, oldRaid, oldGroup
    update(nil,.2)
    assert(overhead.visible and not targetPin.visible)
    selected = false
    update(nil,.2)
    assert(not overhead.visible and not targetPin.visible)
    C_NamePlate, UIParent = oldPlates, oldParent
    selected = true
    UnitPosition = nil
    GetCVar = function() return "0" end
    C_Map.GetPlayerMapPosition = function(_, unit) return vector(.5, unit=="target" and .25 or .5) end
    C_Map.GetWorldPosFromMapPos = function(_, p) local x,y=p:GetXY() return 1,vector(100*x,100*y) end
    update(nil,.2)
    assert(targetPin.visible and targetPin.x == 25 and targetPin.y == 0, "use the current map when unit positions are absent")
    selected = false
    update(nil,.2)
    assert(not targetPin.visible, "Clearing selection hides the target")
    selected = true
    update(nil,.2)
    assert(targetPin.visible)
    options.minimapTarget = false
    update(nil,.2)
    assert(not targetPin.visible)
    options.gatheringPins, UnitExists, UnitPosition, issecretvalue = oldGathering, oldExists, oldPosition, oldSecret
    C_Minimap.GetViewRadius, GetCVar, GetPlayerFacing = oldRadius, oldCVar, oldFacing
    C_Map.GetPlayerMapPosition, C_Map.GetWorldPosFromMapPos = oldMap, oldWorld
end
print("Verified live target movement, rotation, zoom, restricted positions and deselection with routing paused")

do
    local id = 93300
    map, position.x, position.y = 1421, .49, .5
    C_Map.GetBestMapForUnit = function() return map end
    C_QuestLog.GetQuestsOnMap = function() return {} end
    C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
    C_QuestLog.GetInfo = function() return {questID=id,title="Hunt in the hills"} end
    C_QuestLog.GetNextWaypoint = function() return map, .65, .5 end
    C_QuestLog.IsComplete = function() return false end
    C_QuestLog.IsOnQuest = function(questID) return questID==id end
    C_QuestLog.GetQuestObjectives = function() return {{type="monster",numFulfilled=0,numRequired=15}} end
    QL.QuestieLocations.GetObjectives = function() return {} end
    QL.QuestieLocations.GetPickups = function() return {} end
    QL.QuestieLocations.GetTownService = function() return {} end
    QL.QuestItems.GetActiveQuests = function() return {} end
    UnitGUID = function(unit) if unit=="npc" then return "Creature-0-0-0-0-1000-000ABC" end end
    UnitName = function(unit) if unit=="npc" then return "Roadside merchant" end end
    local free = 8
    C_Container = {
        GetContainerNumSlots=function(bag) return bag==0 and 16 or 0 end,
        GetContainerNumFreeSlots=function() return free,0 end,
        GetContainerItemInfo=function(_,slot)
            if slot==1 then return {itemID=71,hasNoValue=false} end
        end,
    }
    local options = QuestLoomDB.options
    options.partyQuestSort, options.vendorRouting = "xp", true
    local oldPosition = UnitPosition
    UnitPosition = function(unit) return 30, 40, unit == "npc" and 100 or 116, 1 end
    assert(events.registered.MERCHANT_SHOW and events.registered.BAG_UPDATE_DELAYED)
    events:OnEvent("MERCHANT_SHOW")
    assert(QuestLoomDB.vendorLocations["1:1000@1421"].name=="Roadside merchant")
    position.x = .45
    SlashCmdList.QUESTLOOM("start")
    flush(Timers)
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==id)

    free = 0
    events:OnEvent("BAG_UPDATE_DELAYED")
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor" and TerrainRoute[1].vendorFree==0 and TerrainRoute[2].questID==id)
    assert(routedDistanceSq[TerrainRoute[1]] == TerrainDistance^2, "Pass the merchant distance to the tracker")
    TerrainFrames[1]:OnUpdate(.2)
    local worldPin, miniPin
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.stop==TerrainRoute[1] then
            if frame.parent==canvas then worldPin=frame end
            if frame.parent==Minimap then miniPin=frame end
        end
    end
    assert(worldPin and worldPin.number.text == "1" and worldPin.texture.tint[2] == .84)
    assert(miniPin and miniPin.number.text=="1")
    assert(miniPin.elevationHint == "About 16 yd below you")

    position.x = .49
    events:OnEvent("MERCHANT_SHOW")
    UnitPosition = oldPosition
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor", "Arriving at a merchant preserves the stop until there is room")
    free = 6
    events:OnEvent("BAG_UPDATE_DELAYED")
    flush(Timers)
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==id)
    free = 2
    events:OnEvent("BAG_UPDATE_DELAYED")
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor" and TerrainRoute[1].vendorFree==2)
    TerrainActions.skip()
    flush(Timers)
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==id and not QuestLoomDB.skipped[id])
    free = 0
    events:OnEvent("BAG_UPDATE_DELAYED")
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor")
    position.x = .49 + 40/4000
    TerrainTick()
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor", "Keep the vendor at the 40-yard boundary")
    position.x = .49 + 41/4000
    TerrainTick()
    flush(Timers)
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==id, "Walking away skips the sale even with full bags")
    position.x = .49
    SlashCmdList.QUESTLOOM("rebuild")
    flush(Timers)
    assert(TerrainRoute[1].kind=="vendor", "Rebuild restores the skipped vendor")
    options.vendorRouting = false
    TerrainActions.vendorRoutingChanged()
    assert(#TerrainRoute==1 and TerrainRoute[1].questID==id)
end
print("Verified native merchant observation and bag-event vendor waypoints, both maps, selling, skip and the Travel setting")

do
    local oldGUID, oldName, oldServerTime = UnitGUID, UnitName, GetServerTime
    UnitGUID = function(unit) return unit == "player" and "Player-7-Test" or oldGUID(unit) end
    UnitName = function(unit) return unit == "player" and "Test character" or oldName(unit) end
    GetServerTime = function() return 1764520000 end
    local options = QuestLoomDB.options
    local character = QL.CharacterStorage.Current()
    assert(options.gatheringThreshold == 25 and not next(options.gatheringMinimums))
    local previousBags, previousBank = character.bags, character.bank
    QL.CharacterStorage.RecordInventory({{items={{id=2447,count=12}}}},
        {at=1764520000,containers={{items={{id=2447,count=8}}}}})
    local carried, stored = QL.Gathering.Counts(2447)
    assert(carried == 12 and stored == 8)
    character.bags, character.bank = previousBags, previousBank
    QL.CharacterStorage.Changed("inventory")
    SlashCmdList.QUESTLOOM("mark ore")
    assert(#QL.Gathering.GetNodes(map, v) == 0)
    character.professions = {[186]={name="Mining",rank=1,cap=75}}
    QL.CharacterStorage.Changed("professions")
    assert(#QL.Gathering.GetNodes(map, v) == 1)
    character.professions = {}
    QL.CharacterStorage.Changed("professions")
    assert(#QL.Gathering.GetNodes(map, v) == 0)
    flush(Timers)
    character.professions = {[185]={name="Cooking",rank=22,cap=75,scannedAt=1,recipes={}}}
    local vendorLookup, freeSlots = QL.QuestieLocations.GetRecipeVendors, C_Container.GetContainerNumFreeSlots
    QL.QuestieLocations.GetRecipeVendors = function()
        return {{mapID=map,x=.495,y=.50,name="Roadside merchant",giver="1:1000",
            recipes={{id=6325,name="Recipe: Brilliant Smallfish",skill=185},
                {id=6325,name="Recipe: Brilliant Smallfish",skill=185},
                {id=6326,name="Recipe: Test Soup",skill=185}}}}
    end
    C_Container.GetContainerNumFreeSlots = function() return 6,0 end
    events:OnEvent("PLAYER_ENTERING_WORLD")
    assert(options.recipeProfessions[185], "Pick up cached skills when the player becomes available at world entry")
    SlashCmdList.QUESTLOOM("start")
    flush(Timers)
    assert(TerrainRoute[1].kind == "recipe" and TerrainRoute[2].questID == 93300)
    assert(routedDistanceSq[TerrainRoute[1]] == TerrainDistance^2, "Pass the merchant distance to the tracker")
    TerrainFrames[1]:OnUpdate(.2)
    local worldPin, miniPin, recipePin
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.parent == Minimap and type(frame.point) == "table"
            and frame.point.recipeItems then recipePin = frame end
        if frame.visible and frame.stop == TerrainRoute[1] then
            if frame.parent == canvas then worldPin = frame end
            if frame.parent == Minimap then miniPin = frame end
        end
    end
    assert(worldPin and worldPin.number.text == "1" and worldPin.texture.tint[2] == .84)
    assert(miniPin and miniPin.number.text == "1")
    assert(recipePin and recipePin.text.text == "2", "Count distinct recipes per merchant")
    assert(recipePin.serviceIcon.path == QL.ProfessionRoutes.ItemIcon(TerrainRoute[1]))
    local shop = QL.Tracker.worldRouteMap.serviceLayout.recipes[1]
    assert(viewedMap == 1415 and shop and shop.visible, "Keep active sellers on the continent overview")
    WorldTrailOn(map)
    assert(shop and shop.visible and shop.text.text == "2" and shop.serviceIcon.path == recipePin.serviceIcon.path)
    assert(shop.x == .495 * 800 and shop.y == -.5 * 540, "Anchor the recipe icon at its merchant")
    assert(worldPin.x > shop.x and worldPin.y == shop.y, "The nearby merchant is just east of the player")
    position.x = .50
    WorldTrailOn(map)
    assert(worldPin.x < shop.x and worldPin.y == shop.y, "After passing the merchant the number points west")
    position.x = .49
    WorldTrailOn(map)
    assert(recipePin.x == miniPin.x and recipePin.y == miniPin.y, "No minimap offset for a routed merchant")
    assert(TerrainRoute[1].elevation == 100, "A recipe stop reuses the merchant's measured height")
    local oldPosition = UnitPosition
    UnitPosition = function() return 30, 40, 125, 1 end
    TerrainFrames[1]:OnUpdate(.2)
    assert(miniPin.elevationHint == "About 25 yd below you")
    UnitPosition = oldPosition
    position.x = .51
    TerrainTick()
    flush(Timers)
    assert(TerrainRoute[1].questID == 93300 and not QuestLoomDB.skipped[93300], "Walking away skips only the recipe stop")
    position.x = .49
    SlashCmdList.QUESTLOOM("rebuild")
    flush(Timers)
    assert(TerrainRoute[1].kind == "recipe")
    TerrainActions.skip()
    flush(Timers)
    assert(TerrainRoute[1].questID == 93300 and not QuestLoomDB.skipped[93300])
    TerrainFrames[1]:OnUpdate(.2)
    assert(recipePin.visible and recipePin.text.text == "2", "A skipped vendor still sells recipes")
    QL.ProfessionRoutes.ToggleWaypoints()
    SlashCmdList.QUESTLOOM("rebuild")
    flush(Timers)
    TerrainFrames[1]:OnUpdate(.2)
    assert(not options.recipeWaypoints and TerrainRoute[1].questID == 93300 and recipePin.visible)
    options.recipeProfessions[185] = false
    QL.ProfessionRoutes.ToggleWaypoints()
    flush(Timers)
    TerrainFrames[1]:OnUpdate(.2)
    assert(not recipePin.visible and not shop.visible)
    QL.QuestieLocations.GetRecipeVendors, C_Container.GetContainerNumFreeSlots = vendorLookup, freeSlots
    UnitGUID, UnitName, GetServerTime = oldGUID, oldName, oldServerTime
end
print("Verified automatic recipe routing through the live route entry points, both map pins, and skip")

do
    local ids, x = {93301, 93302, 93303}, {.23, .85, .21}
    local titles = {"Meet the scout", "Find the supplies", "Return to camp"}
    local inn = {name="Route Inn", mapID=1421, x=.22, y=.50, possible=true}
    local options = QuestLoomDB.options
    options.partyQuestSort, options.flightRouting, options.hearthstoneRouting = "log", false, false
    options.terrainRouting, options.gatheringDetours, options.completionist = false, false, false
    local innsReady, onReady, innReads = false, nil, 0
    local readInns, tooltip = QL.QuestieLocations.GetBindInns, GameTooltip
    QL.QuestieLocations.GetBindInns = function(maps, callback)
        assert(maps[1421])
        innReads = innReads + 1
        if not innsReady then onReady = callback return end
        return { inn }
    end
    GameTooltip = {
        SetOwner=function(self, owner) self.owner=owner end,
        IsOwned=function(self, owner) return self.owner==owner end,
        SetText=function(self, title) self.title, self.lines=title, {} end,
        AddLine=function(self, line) self.lines[#self.lines+1]=line end,
        Show=none,
        Hide=function(self) self.owner=nil end,
    }
    C_QuestLog.GetNumQuestLogEntries = function() return #ids, #ids end
    C_QuestLog.GetInfo = function(index)
        if ids[index] then return {questID=ids[index], title=titles[index]} end
    end
    C_QuestLog.IsOnQuest = function(id) return x[id - ids[1] + 1] ~= nil end
    C_QuestLog.GetNextWaypoint = function(id) return 1421, x[id - ids[1] + 1], .50 end

    local bindName = "Old Inn"
    GetBindLocation = function() return bindName end
    position.x, position.y = .45, .50
    events:OnEvent("CONFIRM_BINDER", bindName)
    events:OnEvent("HEARTHSTONE_BOUND")
    position.x = .20
    rebuild()
    flush(Timers)
    assert(#TerrainRoute==3 and TerrainRoute[1].questID==ids[1] and TerrainRoute[3].questID==ids[3] and innReads==0)

    local function BindPin(parent)
        for _, frame in ipairs(TerrainFrames) do
            if frame.visible and frame.parent==parent and type(frame.info)=="table" and frame.info.label=="Bind here" then
                return frame
            end
        end
    end
    options.hearthstoneBindSuggestions = true
    local beforeAdvice = TerrainRoute
    TerrainActions.hearthstoneBindChanged()
    WorldTrailOn(1421)
    assert(onReady and not BindPin(canvas), "Wait for the inn data before showing a suggestion")
    innsReady = true
    onReady()
    flush(Timers)
    assert(TerrainRoute==beforeAdvice, "Loading inn advice does not reorder quest stops")
    WorldTrailOn(1421)
    local world, mini = assert(BindPin(canvas)), assert(BindPin(Minimap))
    assert(world.texture.path=="Interface\\Icons\\INV_Misc_Rune_01" and mini.texture.path==world.texture.path)
    assert(not HearthPin(canvas) and not HearthPin(Minimap), "Bind advice works with travel hearth hints off")
    assert(world.travelText.text=="Bind here" and math.abs(world.x - inn.x * 800) < .01)
    assert(world.y > -inn.y * 540, "Leave room for the nearby numbered quest")
    local originalSize, originalOpacity = options.questIconSize, options.questIconOpacity
    options.questIconSize, options.questIconOpacity = 9, 4
    WorldTrailOn(1421)
    assert(mini.width * mini.scale == 9 and mini.alpha == .04 and world.width == 16)
    mini:OnEnter()
    options.questIconOpacity = 0
    WorldTrailOn(1421)
    assert(not BindPin(Minimap) and not GameTooltip.owner and BindPin(canvas) == world)
    options.questIconSize, options.questIconOpacity = originalSize, originalOpacity
    WorldTrailOn(1421)
    assert(BindPin(Minimap) == mini and mini.width * mini.scale == originalSize and mini.alpha == originalOpacity / 100)
    mini:OnEnter()
    local reason = table.concat(GameTooltip.lines, "\n")
    assert(GameTooltip.title=="Bind at Route Inn" and reason:find("Bind on the way to stop 1", 1, true)
        and reason:find("Return to camp (stop 3)", 1, true) and reason:find("detour and bind", 1, true)
        and reason:find("keeping your bind at Old Inn", 1, true))
    local alpha, calls = mini.glow.alpha, innReads
    time = time + .4
    WorldTrailOn(1421)
    assert(mini.glow.alpha ~= alpha and GameTooltip.owner == mini and innReads == calls,
        "Keep the bind glow and open tooltip active with a stationary layout")
    alpha = mini.glow.alpha
    position.x, time = .55, time + .4
    WorldTrailOn(1458)
    assert(not BindPin(canvas) and mini.visible and mini.x * mini.scale >= -89.01 and mini.x * mini.scale < -60,
        "Keep the marker on the inn's side of the minimap even when it is out of range")
    assert(mini.glow.alpha ~= alpha and GameTooltip.owner==mini and innReads==calls, "Animate without recomputing the route")

    options.hearthstoneBindSuggestions = false
    TerrainActions.hearthstoneBindChanged()
    onReady()
    flush(Timers)
    WorldTrailOn(1421)
    assert(not BindPin(canvas) and not BindPin(Minimap) and not GameTooltip.owner and #TerrainRoute==3)

    position.x = .20
    options.hearthstoneBindSuggestions = true
    TerrainActions.hearthstoneBindChanged()
    WorldTrailOn(1421)
    assert(BindPin(canvas))
    position.x, bindName = inn.x, inn.name
    events:OnEvent("CONFIRM_BINDER", bindName)
    events:OnEvent("HEARTHSTONE_BOUND")
    flush(Timers)
    WorldTrailOn(1421)
    assert(not BindPin(canvas) and not BindPin(Minimap), "Remove the suggestion after binding at the recommended inn")
    assert(options.hearthstoneBindSuggestions and #TerrainRoute==3)
    QL.QuestieLocations.GetBindInns, GameTooltip = readInns, tooltip
end
print("Verified bind toggle, async inn lookup, pulsing markers, hover rationale and removal after binding")

do
    assert(events.registered.ADDON_ACTION_BLOCKED and events.registered.ADDON_ACTION_FORBIDDEN)
    local logTime, combat, bankStatus = 1764520000, false, "closed"
    _G.date = os.date
    GetServerTime = function() return logTime end
    _G.debugstack = function() return "[Interface/AddOns/QuestLoom/Example.lua]:52: in function <Example.lua:48>" end
    _G.InCombatLockdown = function() return combat end
    QL.BankWindow.Status = function() return bankStatus end
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "AnotherAddon", "OtherAction()")
    assert(not QL.ActionLog.LatestAction())
    events:OnEvent("ADDON_ACTION_BLOCKED", "QuestLoom", "BlockedAction()")
    assert(QL.ActionLog.LatestAction() == "BlockedAction()")
    combat, bankStatus = true, "opening"
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "BankAction()")
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "BankAction()")
    assert(#QuestLoomDB.blockedUIActions == 2 and QuestLoomDB.blockedUIActions[2].count == 2)
    local report
    QL.ShowCopyableReport = function(title, text)
        assert(title == "QuestLoom blocked UI actions")
        report = text
    end
    QL.ActionLog.Init(QuestLoomDB)
    SlashCmdList.QUESTLOOM("errors")
    assert(report:find("BankAction() · in combat lockdown · bank opening", 1, true))
    assert(report:find("2 occurrences", 1, true) and report:find("Example.lua]:52", 1, true))
    assert(not report:find("OtherAction", 1, true))
    local previousPrint, lines = print, {}
    print = function(line) lines[#lines + 1] = line end
    SlashCmdList.QUESTLOOM("debug")
    print = previousPrint
    assert(lines[1] == "QuestLoom · Last blocked UI action · BankAction()")
    for index = 1, 20 do
        logTime = logTime + 2
        events:OnEvent("ADDON_ACTION_BLOCKED", "QuestLoom", "Action " .. index)
    end
    assert(#QuestLoomDB.blockedUIActions == 12 and QuestLoomDB.blockedUIActions[1].action == "Action 9")
    assert(QL.ActionLog.LatestAction() == "Action 20")
    _G.debugstack = function() error("The client can hide its stack") end
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", nil)
    assert(QL.ActionLog.LatestAction()=="Unknown function")
    assert(QL.ActionLog.Report():find("WoW provided no readable call stack.", 1, true))

    local panel = { bankType = 7 }
    local button = { containerFrame = {}, bagID = 0, itemLink = "Private item link" }
    local tainted = { [panel] = { bankType = "BankAddon" }, [button] = { bagID = "BagAddon" } }
    _G.BankFrame = { BankPanel = panel }
    _G.GetMouseFoci = function() return { {}, button } end
    _G.issecurevariable = function(object, key)
        local source = tainted[object] and tainted[object][key]
        return source == nil, source
    end
    _G.debugstack = function()
        return "[C]: in function 'UseContainerItem'\n[ContainerFrame.lua]:1611: in function 'ContainerFrameItemButton_OnClick'"
    end
    combat, bankStatus = false, "closed"
    QL.ActionLog.ObserveBankType("bank opening")
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "UNKNOWN()")
    assert(QL.ActionLog.LatestAction() == "Bag right-click in UseContainerItem()")
    report = QL.ActionLog.Report()
    assert(report:find("UNKNOWN() · outside combat lockdown · bank closed", 1, true))
    assert(report:find("BankFrame.BankPanel.bankType (BankAddon)", 1, true))
    assert(report:find("Bank type taint first observed · bank opening", 1, true))
    assert(report:find("Bag button.bagID (BagAddon)", 1, true))
    assert(not report:find("Private item link", 1, true))

    tainted = {}
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "UNKNOWN()")
    local newest = QuestLoomDB.blockedUIActions[12]
    assert(newest.count == 1 and newest.bagClickTaint:find("all report secure", 1, true))
    QL.ActionLog.Init(QuestLoomDB)
    assert(QL.ActionLog.Report():find("Bag button.bagID (BagAddon)", 1, true))

    bankStatus = "opening"
    tainted = { [panel] = { bankType = "BankAddon" }, [_G] = { UpdateContainerFrameAnchors = "BagAddon" } }
    _G.GetMouseFoci = function() error("A bank open does not need bag mouse focus") end
    _G.debugstack = function()
        return "[C]: in function 'PurchaseBankTab'\n[BankFrame.lua]:204: in function 'PurchaseFirstSlot'"
    end
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "PurchaseBankTab()")
    events:OnEvent("ADDON_ACTION_FORBIDDEN", "QuestLoom", "PurchaseBankTab()")
    newest = QuestLoomDB.blockedUIActions[12]
    assert(newest.count == 2 and newest.bankPurchaseTaint:find("UpdateContainerFrameAnchors (BagAddon)", 1, true))
    assert(not newest.bagClickTaint and newest.bankTaintPhase == "blocked bank tab purchase")
    assert(QL.ActionLog.Report():find("Bank tab taint · BankFrame.BankPanel.bankType (BankAddon)", 1, true))
end
print("Verified copyable blocked-action reports, bag and bank taint snapshots, repeat counts, bounded history and reloads")

do
    local plan = QL.PartyPlan
    local ownID, peerID = 94001, 94002
    local grouped = true
    LE_PARTY_CATEGORY_INSTANCE, _G.LE_PARTY_CATEGORY_HOME = 2, 1
    IsInGroup = function(category) return grouped and category ~= 2 end
    IsInRaid = function() return false end
    UnitGUID = function(unit)
        if unit == "player" then return "Test-party-guest" end
        if unit == "party1" then return "Test-party-leader" end
    end
    UnitFullName = function(unit)
        if unit == "player" then return "Rowan", "Bark" end
        if unit == "party1" then return "Skye", "Vale" end
    end
    _G.UnitIsGroupLeader = function(unit) return unit == "party1" end
    local prefix, proposal
    _G.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(name) prefix = name return 0 end,
        AreOutgoingAddonChatMessagesRestricted = function() return true end,
        SendAddonMessage = function(_, message, channel)
            assert(channel == "PARTY")
            if message:sub(1, 1) == "Q" then proposal = message end
            return 0
        end,
    }
    map, position.x, position.y = 1421, .5, .5
    C_Map.GetMapInfo = function() return { name = "Test zone", mapType = 3 } end
    C_Map.GetWorldPosFromMapPos = function(_, point) local x, y = point:GetXY() return 1, v(4200*x, 2800*y) end
    C_QuestLog.GetNumQuestLogEntries = function() return 1, 1 end
    C_QuestLog.GetInfo = function() return { questID = ownID, title = "Guest objective" } end
    C_QuestLog.GetNextWaypoint = function() return map, .56, .5 end
    C_QuestLog.GetQuestsOnMap = function() return {} end
    C_QuestLog.IsOnQuest = function(id) return id == ownID end
    C_QuestLog.IsComplete = function() return false end
    C_QuestLog.GetTitleForQuestID = function(id) return id == peerID and "Leader hand-in" or "Guest objective" end
    QL.QuestieLocations.GetObjectives = function() return {} end
    QL.QuestieLocations.GetPickups = function() return {} end
    QL.QuestieLocations.RouteQuestReason = function() return true end
    local preferences = QuestLoomDB.options
    preferences.terrainRouting, preferences.trackerMapStops = false, 2
    SlashCmdList.QUESTLOOM("rebuild")
    preferences.partyRoute = true
    plan.SettingsChanged()
    flush(Timers)
    assert(TerrainRoute[1].questID == ownID)
    TerrainTick()
    local header = assert(proposal):match("^Q(%x+):")
    local relay
    for _, frame in ipairs(TerrainFrames) do if frame.registered.CHAT_MSG_ADDON then relay = frame break end end
    assert(relay, "The manifest loads a party plan listener")
    relay:OnEvent("CHAT_MSG_ADDON", prefix, "S" .. header .. ":80c,xp,1500,1,0,0,,", "PARTY", "Skye Vale")
    flush(Timers)
    assert(plan.LeaderOptions().partyQuestSort == "xp" and plan.ControlsLocked())
    assert(preferences.trackerMapStops == 2)
    local row = ("%x,%x,%03x%03x,t2"):format(peerID, map, math.floor(.52 * 4095 + .5), 2048)
    relay:OnEvent("CHAT_MSG_ADDON", prefix, "P" .. header .. ":" .. row, "PARTY", "Skye Vale")
    flush(Timers)
    local partyStop = TerrainRoute[1]
    assert(partyStop.questID == peerID and partyStop.partyMembers == "Skye Vale" and partyStop.partyColor
        and TerrainRoute == plan.Current())
    assert(#partyStop.questIDs == 0 and not routedDistanceSq[peerID] and not hearthHint)
    WorldTrailOn(map)
    local world, mini
    for _, frame in ipairs(TerrainFrames) do
        if frame.visible and frame.color == partyStop.partyColor then
            if frame.parent == canvas then world = true end
            if frame.parent == Minimap then mini = true end
        end
    end
    assert(world and mini, "The incoming party stop colors the trail on both maps")
    do
        local guide, oldArrow = QL.WaypointArrow, preferences.waypointArrow
        local oldUpdate, oldPosition, oldOnline = guide.Update, C_Map.GetPlayerMapPosition, UnitIsConnected
        local target, leaderX, online = nil, .60, true
        preferences.waypointArrow = true
        UnitIsConnected = function() return online end
        C_Map.GetPlayerMapPosition = function(id, unit)
            if unit == "party1" then
                if leaderX then return v(leaderX, .5) end
                return
            end
            return oldPosition(id, unit)
        end
        guide.Update = function(_, destination, path, advice)
            if destination.kind == "join" then assert(not path and not advice) end
            target = destination
        end
        local function sample(x)
            leaderX, target = x, nil
            TerrainTick()
            flush(Timers)
            local dots, numbered = WorldTrailOn(map)
            assert(#TerrainRoute == 1 and TerrainRoute == plan.Current() and numbered[1].stop == TerrainRoute[1])
            assert(target)
            return dots
        end
        local dots = sample(.6)
        assert(target.kind == "join" and target.title == "Join Skye Vale" and math.abs(target.distance - 420) < .01)
        assert(dots[1] and dots[1].color == target.color)
        local crown, edge
        for _, frame in ipairs(TerrainFrames) do
            if frame.visible and frame.info == target then
                if frame.parent == canvas then crown = frame end
                if frame.parent == Minimap then edge = frame end
            end
        end
        assert(crown and edge, "Leader has a separate map crown and minimap edge pin")
        sample(.515)
        assert(target.kind == "join" and target.x == .515, "Keep following a moving leader until close")
        sample(.505)
        assert(target == TerrainRoute[1] and not crown.visible and not edge.visible)
        sample(.515)
        assert(target == TerrainRoute[1], "After regrouping, stay on the plan in the buffer zone")
        sample(.6)
        assert(target.kind == "join")
        sample(nil)
        assert(target == TerrainRoute[1] and not crown.visible, "Drop an unavailable position immediately")
        online = false
        sample(.6)
        assert(target == TerrainRoute[1])
        online, preferences.guideToLeader = true, false
        sample(.6)
        assert(target == TerrainRoute[1], "Following the leader is a personal choice")
        preferences.guideToLeader, preferences.waypointArrow = nil, oldArrow
        guide.Update, C_Map.GetPlayerMapPosition, UnitIsConnected = oldUpdate, oldPosition, oldOnline
    end
    do
        local sounds, camera, oldSound, oldMap = 0, nil, _G.PlaySound, QL.Tracker.routeMap
        _G.PlaySound = function() sounds = sounds + 1 end
        QL.Tracker.routeMap = {FocusWaypoint=function(_, placed) camera = placed end}
        local packet = "M" .. header .. ":s51,1;51,2," .. map .. ",0.550000,0.410000,Mailbox,111,"
        for _=1,2 do relay:OnEvent("CHAT_MSG_ADDON", prefix, packet, "PARTY", "Skye Vale") end
        _G.PlaySound, QL.Tracker.routeMap = oldSound, oldMap
        flush(Timers)
        assert(camera == TerrainRoute[1] and camera.label == "Mailbox" and camera.flashAt and sounds == 1)
        assert(QL.Tracker.CanMoveDestination(camera) and #plan.Current() == 1)
        relay:OnEvent("CHAT_MSG_ADDON", prefix, "M" .. header .. ":s52,0", "PARTY", "Skye Vale")
        flush(Timers)
        partyStop = TerrainRoute[1]
        assert(partyStop.questID == peerID)
    end
    SlashCmdList.QUESTLOOM("next")
    assert(not QuestLoomDB.skipped[peerID] and TerrainRoute[1] == partyStop)
    -- While the leader is locked, movement and log events must not
    -- re-optimize the proposal we send back to the leader.
    local originalOptimize = QL.Router.Optimize
    QL.Router.Optimize = function() error("Follower replanned under the leader's lock") end
    relay:OnEvent("CHAT_MSG_ADDON", prefix, "S" .. header .. ":80c,route,1500,1,1000,0,,", "PARTY", "Skye Vale")
    flush(Timers)
    assert(QL.Tracker.partyRouteLock and not QL.Tracker.routeLock)
    position.x = .85
    rebuild()
    assert(TerrainRoute[1].questID == peerID)
    position.x, QL.Router.Optimize = .5, originalOptimize
    -- Switch to the leader's view of the same roster. The peer proposes
    -- a hand-in while the leader still has an unfinished farming objective.
    grouped = false
    relay:OnEvent("GROUP_ROSTER_UPDATE")
    flush(Timers)
    assert(TerrainRoute[1].questID == ownID and not plan.Current() and not QL.Tracker.partyRouteLock)
    grouped = true
    local guid, name = UnitGUID, UnitFullName
    local function swap(unit)
        return unit == "player" and "party1" or unit == "party1" and "player" or unit
    end
    UnitGUID = function(unit) return guid(swap(unit)) end
    UnitFullName = function(unit) return name(swap(unit)) end
    _G.UnitIsGroupLeader = function(unit) return unit == "player" end
    relay:OnEvent("PARTY_LEADER_CHANGED")
    flush(Timers)
    relay:OnEvent("CHAT_MSG_ADDON", prefix, "Q" .. header .. ":" .. row:sub(1,-2) .. "0", "PARTY", "Rowan Bark")
    flush(Timers)
    assert(plan.Current() and not plan.ControlsLocked())
    local function own()
        for _, partyPin in ipairs(TerrainRoute) do
            if partyPin.questID == ownID then return partyPin end
        end
    end
    assert(own().partyForYou and QL.Tracker.CanMoveDestination(own()))
    QL.Tracker.MoveDestination(own(), map, .7, .6)
    assert(own().movedDestination and math.abs(own().x-.7)<.001)
    TerrainActions.toggleRouteLock()
    assert(QL.Tracker.routeLock and QL.Tracker.CanMoveDestination(own()))
    QL.Tracker.MoveDestination(own(), map, .63, .6)
    TerrainActions.rebuild()
    flush(Timers)
    assert(own().movedDestination and math.abs(own().x-.63)<.001)
    TerrainActions.toggleRouteLock()
    -- The party shortlist must not replace the underlying personal order.
    local oldInfo, oldCount, oldWaypoint = C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetNextWaypoint
    C_QuestLog.GetNumQuestLogEntries = function() return 12, 12 end
    C_QuestLog.GetInfo = function(i) return {questID = 95000+i, title = "Barrens "..i} end
    C_QuestLog.GetNextWaypoint = function(id) return map, .04*(id-95000), .5 end
    preferences.partyQuestSort = "distance"
    rebuild()
    assert(#plan.Current() == 13, "An eight-stop peer cannot cap the leader's itinerary")
    plan.SetStopLimit(8)
    flush(Timers)
    local originalPlan = plan.Current()
    assert(#originalPlan == 8)
    TerrainActions.toggleRouteLock()
    for _, x in ipairs({.05, .94, .32}) do
        position.x = x
        rebuild()
        for i, prior in ipairs(originalPlan) do
            assert(plan.Current()[i].questID == prior.questID, "Movement replaced a locked Barrens stop")
        end
    end
    local outside
    for i = 1, 12 do
        local present
        for _, entry in ipairs(plan.Current()) do if entry.questID == 95000+i then present = true end end
        if not present then outside = 95000+i break end
    end
    assert(outside)
    TerrainActions.moveWaypoint({zoneQuestID=outside, kind="turnIn"}, originalPlan[1], false)
    assert(plan.Current()[1].questID == originalPlan[1].questID, "Cancel a stale stage")
    TerrainActions.moveWaypoint({zoneQuestID=outside, kind="objective"}, originalPlan[1], false)
    rebuild()
    assert(plan.Current()[1].questID == outside and QL.Tracker.routeLock, "Drag a zone quest onto the locked plan")
    relay:OnEvent("CHAT_MSG_ADDON", prefix, "X" .. header .. ":" .. row:sub(1,-2) .. "0", "PARTY", "Rowan Bark")
    flush(Timers)
    assert(#plan.Current() == 8, "A peer upgrade must respect the leader's limit")
    plan.SetStopLimit(40)
    flush(Timers)
    assert(#plan.Current() == 13 and plan.Current()[1].questID == outside,
        "Expanded pairing keeps the leader's edit and admits the remaining Barrens quests")
    C_QuestLog.GetInfo, C_QuestLog.GetNumQuestLogEntries, C_QuestLog.GetNextWaypoint = oldInfo, oldCount, oldWaypoint
    position.x = .5
    TerrainActions.toggleRouteLock()
    grouped = false
    relay:OnEvent("GROUP_ROSTER_UPDATE")
    flush(Timers)
    assert(TerrainRoute[1].questID == ownID and not plan.Current())
    assert(TerrainRoute[1].x == .56 and not TerrainRoute[1].movedDestination, "Party moves stay out of the solo route")
end
print("Verified received party routes reach the tracker and both map trails, and leaving restores the solo route")
