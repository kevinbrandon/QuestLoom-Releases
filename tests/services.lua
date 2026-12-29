local addon, time, reads, pending = {}, 0, 0, nil
GetTime = function() return time end
C_Map = { GetMapInfo = function(id)
    return id == 91 and { parentMapID = 90 } or { mapType = 3 }
end }
local function project(map, x, y)
    return { mapID = map, worldX = 100 * x, worldY = 100 * y, continentID = 0 }
end
local function row(name, x)
    return { name = name, mapID = 90, x = x, y = .4 }
end
local learned = project(90, .3, .15)
learned.name, learned.known = "Native taxi", true
local duplicate = project(90, .35, .15)
duplicate.name = "Duplicate DB taxi"
local undisc = project(90, .9, .7)
undisc.name, undisc.known = "Undiscovered taxi", false
addon.FlightNetwork = {
    RefreshMaps = function(maps) assert(maps[90]) reads = reads + 1 end,
    Snapshot = function() return { nodes = { learned, duplicate, undisc } } end,
}
addon.Hearthstone = { KnownInns = function() return { row("Recorded inn", .20) } end }
local class, current = "HUNTER", {professions={[186]={rank=12}}}
UnitClass = function() return class, class end
UnitLevel = function() return 17 end
addon.CharacterStorage = {Current=function() return current end}
assert(loadfile("ProfessionKnowledge.lua"))("QuestLoom", addon)
assert(loadfile("TrainerRoute.lua"))("QuestLoom", addon)
addon.QuestieLocations = {
    GetBindInns = function(maps) assert(maps[90]) return { row("Duplicate innkeeper", .22) } end,
    GetTownService = function(flag, maps, cb)
        if flag == "TRAINER" then
            local a, b, c = row("Scout", .1), row("Smith", .14), row("Teacher", .85)
            a.specialty, b.specialty = "Hunter Trainer", "Mining Trainer"
            local sites = {a, b, a, c}
            for _, title in ipairs({"Pet Trainer", "Warlock Trainer", "Demon Master", "Journeyman Blacksmith", "First Aid Trainer"}) do
                local site = row("Other", .85)
                site.specialty = title
                sites[#sites+1] = site
            end
            return sites
        end
        assert(flag == "BANKER" and maps[90])
        if pending then return { row("DB banker", .5) } end
        pending = cb
    end,
}
assert(loadfile("MinimapServices.lua"))("QuestLoom", addon)
assert(loadfile("MonsterIcons.lua"))("QuestLoom", addon)
assert(loadfile("MinimapOverlay.lua"))("QuestLoom", addon)
local S = addon.MinimapServices
local options = { minimapServices = {} }
local player = project(91, .5, .5)
assert(not S.Enabled(options) and not S.Get(player, options, project) and reads == 0)
S.SetRecipeWaypoint({spell=501,name="Recipe",detail="Possible drop",mapID=90,x=.2,y=.3})
local pinned = S.WorldPoints(91, player, options, project, false)
assert(S.Enabled(options) and pinned[1].serviceKind == "recipeSource" and pinned[1].x == .2 and pinned[1].detail == "Possible drop")
assert(S.Get(player, options, project) == pinned)
S.SetRecipeWaypoint(nil)
assert(not S.Enabled(options) and not S.Get(player, options, project))
options.minimapServices = { inn = true, flight = true, bank = true }
local services = S.Get(player, options, project)
assert(S.Enabled(options) and #services == 3 and reads == 1)
assert(services[1].detail:find("Learned flight path", 1, true) or services[2].detail:find("Learned flight path", 1, true))
assert(S.Get(player, options, project) == services and reads == 1)
pending()
services = S.Get(player, options, project)
assert(#services == 4 and reads == 2 and services[4].label == "DB banker")
options.minimapServices = { bank = true }
services = S.Get(player, options, project)
assert(#services == 1 and reads == 2)

local frames = {}
local methods = {}
function methods:SetPoint(_, _, _, x, y) self.x, self.y = x, y end
function methods:SetTexture(texture) self.texture = texture end
function methods:Show() self.visible = true end
function methods:Hide() self.visible = false end
function methods:CreateFontString() return setmetatable({}, getmetatable(self)) end
methods.CreateTexture = methods.CreateFontString
local function Noop() end
Minimap, GameTooltip = {}, { IsOwned = function() return false end }
function CreateFrame(_, _, parent)
    local frame = setmetatable({}, { __index = function(_, key)
        if key == "point" then return end
        return methods[key] or Noop
    end })
    assert(parent == Minimap)
    frames[#frames + 1] = frame
    return frame
end
local O = addon.MinimapOverlay
O.Update(nil, player, 100, 1, 0, 100, 100, {}, {}, nil, nil, services)
local pin = assert(frames[1])
assert(pin.visible and pin.point == services[1] and pin.serviceIcon.visible and pin.serviceIcon.texture:find("INV_Misc_Bag", 1, true))
local function CheckAtPlayer(y)
    local at = project(91, .5, y)
    O.Update(nil, at, 100, 1, 0, 100, 100, {}, {}, nil, nil, services)
    assert(pin.visible and math.abs(pin.x - (at.worldY - services[1].worldY)) < .001 and pin.y == 0,
        "Bank pin must stay at its projected location while the player passes it")
end
CheckAtPlayer(.39)
CheckAtPlayer(.4)
CheckAtPlayer(.41)
O.Update(nil, player, 100, 1, 0, 100, 100, {}, {}, nil, nil, services)
local sameSpot = { { x = pin.x, y = pin.y } }
O.Update(nil, player, 100, 1, 0, 100, 100, sameSpot, {}, nil, nil, services)
assert(not pin.visible, "A route or quest pin at the same screen position wins")
O.Update(nil, player, 9, 1, 0, 100, 100, {}, {}, nil, nil, services)
assert(not pin.visible, "Out-of-range locations must not stick to the edge")
options.minimapServices = { trainer = true }
assert(S.Enabled(options))
local trainers = S.Get(player, options, project)
assert(#trainers == 2 and trainers[1].serviceKind == "trainer" and trainers[2].label == "Other · Pet Trainer")
local tooltip = trainers[1].label .. trainers[1].detail
assert(tooltip:find("Hunter Trainer") and tooltip:find("Smith") and tooltip:find("Mining Trainer"))
assert(not tooltip:find("Scout.*Scout"), "duplicate locations should not repeat a trainer")
O.Update(nil, player, 100, 1, 0, 100, 100, {}, {}, nil, nil, trainers)
assert(pin.visible and pin.point.serviceKind == "trainer" and pin.serviceIcon.texture:find("INV_Misc_Book"))
O.Update()
assert(not pin.visible)
local remote = S.WorldPoints(90, player, options, project)
assert(#remote==2 and remote[2].label == trainers[2].label)
local other = S.WorldPoints(92, player, options, project)
for _ = 1, 5 do
    assert(S.WorldPoints(90, player, options, project) == remote)
    assert(S.WorldPoints(92, player, options, project) == other)
    assert(S.Get(player, options, project) == trainers)
end
class, current.professions = "WARLOCK", {[164]={rank=1}, [129]={rank=12}, [186]={rank=0}}
S.Invalidate()
for _, pins in ipairs({S.Get(player, options, project), S.WorldPoints(90, player, options, project)}) do
    assert(#pins==1 and pins[1].detail:find("Warlock Trainer") and pins[1].detail:find("Demon Master"))
    assert(pins[1].detail:find("Journeyman Blacksmith") and pins[1].detail:find("First Aid Trainer"))
    assert(not pins[1].detail:find("Pet Trainer") and not pins[1].detail:find("Teacher"))
end
do
    local loads = 0
    addon.QuestieLocations.GetMailboxes = function(maps)
        loads = loads + 1
        if maps[90] then return {row("Mailbox",.5), row("Mailbox",.51), row("Mailbox",.6)} end
        return {}
    end
    options.minimapServices = {mailbox=true}
    local boxes = S.Get(player, options, project)
    assert(#boxes == 2 and boxes[1].label == "Mailbox" and boxes[1].serviceKind == "mailbox")
    assert(boxes[1].worldX==50 and boxes[1].worldY==40 and S.WorldPoints(91, player, options, project)==boxes)
    O.Update(nil, player, 100, 1, 0, 100, 100, {}, {}, nil, nil, boxes)
    assert(pin.visible and pin.serviceIcon.texture=="Interface\\Minimap\\Tracking\\Mailbox")
    assert(#S.WorldPoints(90, player, options, project)==2 and #S.WorldPoints(92, player, options, project)==0)
    assert(loads==3)
    options.minimapServices.mailbox=false
    assert(not S.Get(player, options, project) and not S.WorldPoints(90,player,options,project))
end
print("Verified optional service pins, cached discovery, deduplication, clipping and route priority")
