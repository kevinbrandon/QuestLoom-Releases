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
assert(model.faces[1].shown and #model.faces[1].vertices == 4)
local level = model.edges[1].start[2]
heading = math.pi/2
model.scripts.OnUpdate(model,.1)
assert(model.edges[1].start[1] > 35, "Facing west places a northern target on the right")
heading = 0
arrow.Update(player,point(15,0,20))
assert(model.edges[1].start[2] > level and hud.label.text == "Up · 15 yd")
arrow.Update(player,point(15,0,4))
assert(model.edges[1].start[2] < level and hud.label.text == "Down · 15 yd")
local path = {point(2,0),point(0,12),rise=4}
arrow.Update(player,stop,path)
assert(model.east == -12 and model.pitch > 0)
player.worldY = 11
arrow.Update(player,stop,path)
assert(model.north == 100, "Advance past the reached corner")
player.worldY = 0
local taxi = point(20,0)
arrow.Update(player,stop,{taxi,stop,breaks={[2]=true}}, {kind="flight",from=taxi})
assert(model.north == 20 and hud.label.text == "Flight · 20 yd")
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
