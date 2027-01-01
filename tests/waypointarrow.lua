local addon, heading, frames = {}, 0, {}
for _, file in ipairs({"MonsterIcons","MinimapOverlay", "WindowMover", "WaypointArrow"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
local arrow = addon.WaypointArrow
local methods = {}
local function noop() end
for _, name in ipairs({"SetSize","SetHeight","SetMovable","SetClampedToScreen","ClearAllPoints","SetUserPlaced",
    "EnableMouse","RegisterForDrag","SetThickness","SetTexture","SetShadowOffset"}) do methods[name] = noop end
local function widget() return setmetatable({scripts={},vertices={}}, {__index=methods}) end
function methods:SetScript(key, fn) self.scripts[key] = fn end
function methods:SetPoint(...) self.point = {...} end
function methods:SetColorTexture(...) self.color = {...} end
function methods:SetStartPoint(_,_,x,y) self.start = {x,y} end
function methods:SetEndPoint(_,_,x,y) self.finish = {x,y} end
function methods:SetVertexOffset(index,x,y) self.vertices[index] = {x,y} end
function methods:SetText(text) self.text = text end
function methods:IsShown() return self.shown end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:StartMoving() self.moving = true end
function methods:StopMovingOrSizing() self.moving = false end
function methods.GetEffectiveScale() return 1 end
function methods:GetLeft() return self.left or 0 end
function methods:GetTop() return self.top or 900 end
methods.CreateFontString, methods.CreateTexture, methods.CreateLine = widget, widget, widget
UIParent = widget()
CreateFrame = function()
    frames[#frames+1] = widget()
    return frames[#frames]
end
GetPlayerFacing = function() return heading end
local settings = {}
addon.WindowMover.Init(settings)
local function point(x,y,z)
    return {mapID=1458, continentID=0, worldX=x, worldY=y, elevationMap=0, elevation=z}
end
local player, stop = point(0,0,12), point(100,0,50)
local x,y,r,g = arrow.Direction(0,1,0)
assert(x == 0 and y == 1 and r == 0 and g == 1)
x,y,r,g = arrow.Direction(1,0,0)
assert(x == 1 and y == 0 and r == 1 and g == 1)
x,y,r,g = arrow.Direction(0,-1,0)
assert(x == 0 and y == -1 and r == 1 and g == 0)
x,y,r,g = arrow.Direction(-1,0,math.pi/2)
assert(math.abs(x) < .001 and y > .999 and r < .001 and g == 1)
assert(select(3,arrow.Direction(1,1,0)) > .49 and select(4,arrow.Direction(1,-1,0)) < .51)

arrow.Update(player,stop)
local hud, grip = frames[1], frames[2]
local model = hud.model
assert(hud.shown and model.shown and model.pitch == 0 and hud.label.text == "100 yd")
local leader = point(100,0)
leader.kind = "join"
arrow.Update(player,leader)
assert(hud.label.text == "Join party · 100 yd")
arrow.Update(player,stop)
assert(model.faces[1].shown and #model.faces[1].vertices == 4)
local level = model.edges[1].start[2]
heading = math.pi/2
model.scripts.OnUpdate(model,.1)
assert(model.edges[1].start[1] > 35, "Facing west places a northern target on the right")
-- Face an eastbound road while the final stop is due south. Rotate in
-- place without asking the route planner or minimap to refresh.
local south = point(-887,0)
local road = {point(0,0),point(0,-25)}
arrow.Update(player,south,road)
local function turn(angle, right, forward, red, green)
    heading = angle
    model.scripts.OnUpdate(model,.04)
    local tip = model.edges[1].start
    assert(math.abs(tip[1]-37*right) < .01 and math.abs(tip[2]-37*.77*forward-3*.638) < .01)
    for _, face in ipairs(model.faces) do
        if face.shown then
            assert((face.color[1] > .01) == red and (face.color[2] > .01) == green)
        end
    end
end
turn(1.5*math.pi,0,1,false,true)
turn(0,1,0,true,true)
turn(.5*math.pi,0,-1,true,false)
turn(math.pi,-1,0,true,true)
-- A new path can still include a past approach point. Do not aim
-- backwards at it while standing on the outgoing stretch.
heading = 1.5*math.pi
arrow.Update(player,south,{point(1,12),point(1,-25)})
assert(model.edges[1].start[2] > 28, "Face along the road after passing its entry")
arrow.Update(player,south,{point(10,12),point(10,-25)})
assert(model.east == -12, "Do not cut across a separate parallel path")
arrow.Update(player,south,{point(1,12),point(1,-25),breaks={[2]=true}})
assert(model.east == -12, "Never skip a bend using the far side of a break")
heading = 0
arrow.Update(player,point(15,0,20))
assert(model.edges[1].start[2] > level and hud.label.text == "15 yd" and model.heightLabel.text == "Up")
arrow.Update(player,point(15,0,4))
assert(model.edges[1].start[2] < level and hud.label.text == "15 yd" and model.heightLabel.text == "Down")
local anchor = model.heightLabel.point
assert(anchor[1] == "LEFT" and anchor[2] == model and anchor[3] == "RIGHT" and anchor[4] > 0 and anchor[5] == 0)
local stairs = point(0,18)
stairs.floorNumber, stairs.floorSite = "lower", "sepulcher"
player.knownIndoors = true
for _, yards in ipairs({18,16}) do
    stairs.worldY = yards
    arrow.Update(player, stairs)
    assert(hud.label.text == yards .. " yd" and model.heightLabel.text == "Down")
    for i=0,4 do
        heading = i*math.pi/2
        model.scripts.OnUpdate(model,.04)
        local tip = model.edges[1].start
        assert(math.abs(tip[1]) < .01 and tip[2] < -28, "Changing facing must not reverse the stair cue")
    end
end
stairs.worldY = 10
arrow.Update(player, stairs)
assert(hud.label.text == "10 yd" and model.edges[1].start[1] < -35, "Resume bearing inside the room")
stairs.floorNumber, stairs.floorSite = "upper", "shop"
arrow.Update(player, stairs)
assert(hud.label.text == "10 yd" and model.heightLabel.text == "Up" and model.edges[1].start[2] > 28)
stairs.worldY = 40
arrow.Update(player, stairs)
assert(hud.label.text == "40 yd" and model.heightLabel.text == "" and not model.stairs)
player.knownIndoors, heading = nil, 0
local path = {point(2,0),point(0,12),rise=4}
arrow.Update(player,stop,path)
assert(model.east == -12 and model.pitch > 0 and model.heightLabel.text == "Up")
player.worldY = 11
arrow.Update(player,stop,path)
assert(model.north == 100, "Advance past the reached corner")
player.worldY = 0
local taxi = point(20,0)
arrow.Update(player,stop,{taxi,stop,breaks={[2]=true}}, {kind="flight",from=taxi})
assert(model.north == 20 and hud.label.text == "Flight · 20 yd" and model.heightLabel.text == "")
arrow.Update(player,stop,{stop,breaks={[1]=true}}, {kind="hearth"})
assert(hud.stone.shown and not model.shown and hud.label.text == "Hearthstone")
arrow.Update(player,stop,{taxi,breaks={[1]=true}}, {kind="flight",from=taxi})
assert(not hud.shown)
stop.cityPath = "pending"
arrow.Update(player,stop)
assert(not hud.shown)
stop.cityPath = nil
arrow.Update(player,stop)
grip.scripts.OnDragStart()
assert(hud.moving)
hud.left,hud.top = 420,700
grip.scripts.OnDragStop()
local saved = settings.windowPositions["QuestLoom:WaypointArrow"]
assert(not hud.moving and saved.x == 420 and saved.y == -200)
arrow.Reset(settings)
assert(not settings.windowPositions["QuestLoom:WaypointArrow"] and hud.point[1] == "CENTER")
stop.continentID = 1
arrow.Update(player,stop)
assert(not hud.shown)
stop.continentID = 0
issecretvalue = function(value) return value == 100 end
arrow.Update(player,stop)
assert(not hud.shown)
print("Verified HUD arrow orientation, color, slope, waypoint and transport selection, safe hiding, drag and reset")

-- Replay an approach beside the Sepulcher road with the live atlas. HUD
-- samples move between path builds, including delayed and reused routes.
issecretvalue = nil
for _, file in ipairs({"GroundTiles", "RoadTiles", "GroundPaths", "Terrain"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end
local tasks = {}
C_Timer = {After=function(_, f) tasks[#tasks + 1] = f end}
Enum = {UIMapType={Zone=3}}
C_Map = {GetMapInfo=function() return {mapType=3} end}
local function silverpine(map, u, v)
    return {mapID=map, x=u, y=v, continentID=0, worldX=1666.6666-v*2800, worldY=3450-u*4200}
end
local goal = silverpine(1421, .428, .409)
heading = math.atan2(.67, .18)
for _, interval in ipairs({5, 10, 20, 25, 40}) do
    addon.Terrain.Init({}, {stickToRoads=true}, silverpine)
    local plan
    for i=0,108 do
        local here = silverpine(1421, .448-i*.67/4200, .417-i*.18/2800)
        if i%interval == 0 then
            addon.Terrain.Plan(here, goal, true)
            while #tasks > 0 do table.remove(tasks, 1)() end
            plan = assert(addon.Terrain.Plan(here, goal, true))
            if i == 0 then assert(plan.usesRoad) end
        end
        arrow.Update(here, goal, plan.path)
        assert(model.shown and model.north*.18-model.east*.67 > 0,
            "Backwards road arrow at sample " .. i .. " with refresh interval " .. interval)
    end
end
print("Verified forward road guidance on a moving Silverpine approach across multiple refresh rates")
