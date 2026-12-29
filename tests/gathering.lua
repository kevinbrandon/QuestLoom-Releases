local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("Gathering.lua"))("QuestLoom", addon)
assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
assert(loadfile("MonsterIcons.lua"))("QuestLoom", addon)
assert(loadfile("MinimapOverlay.lua"))("QuestLoom", addon)
local gathering, overlay = addon.Gathering, addon.MinimapOverlay
_G.C_Map = { GetMapInfo = function() return { name = "Test zone" } end }
local function position(map, x, y)
    return { mapID = map, x = x, y = y, worldX = x * 1000, worldY = y * 1000, continentID = 1 }
end
local player = position(1, .5, .5)
local function loot(event)
    return gathering.Observe(event, nil, nil, nil, function() return player end, position)
end
local saved = {}
gathering.SetRecordedSpawns(saved)
gathering.SetProfessions({professions = {[182]={rank=1}, [186]={rank=1}, [356]={rank=1}}})
assert(not loot("LOOT_OPENED"))
_G.IsFishingLoot = function() error("unavailable") end
assert(not loot("LOOT_READY"))
_G.IsFishingLoot = function() return false end
assert(not loot("LOOT_OPENED") and not saved[1])
_G.IsFishingLoot = function() return true end
local fish = assert(loot("LOOT_READY"))
assert(fish == loot("LOOT_OPENED") and #saved[1] == 1 and saved[1][1].kind == "fish")
local herb = gathering.MarkHere("herb", position(1, .5, .45), position)
gathering.MarkHere("ore", position(1, .589, .5), position)
local nodes = gathering.GetNodes(1, position)
assert(#nodes == 3)

local areas, methods, changes = {}, {}, 0
local function widget() return setmetatable({}, { __index = methods }) end
function methods:SetSize(w, h) self.width, self.height, changes = w, h, changes + 1 end
function methods:SetColorTexture(...) self.color = {...} end
function methods:SetPoint(_, _, _, x, y) self.x, self.y, changes = x, y, changes + 1 end
function methods:SetFrameLevel(level) self.level = level end
function methods.SetAllPoints() end
function methods:Show() self.visible = true end
function methods:Hide() self.visible = false end
function methods.CreateTexture(_, _, layer)
    assert(layer == "BACKGROUND", "gathering areas should have no foreground markers")
    return widget()
end
local mx, my, tooltip, focus
UIParent = {}
Minimap = {
    GetFrameLevel = function() return 4 end,
    IsVisible = function() return true end,
    IsMouseOver = function() return mx ~= nil end,
    GetCenter = function() return 400, 500 end,
    GetEffectiveScale = function() return .75 end,
}
_G.GetCursorPosition = function() return mx, my end
_G.GetMouseFoci = function() return {focus or Minimap} end
local function newTooltip()
    return {
        SetFrameStrata = function(_, strata) assert(strata == "TOOLTIP") end,
        SetClampedToScreen = function(_, clamped) assert(clamped) end,
        IsShown = function(self) return self.visible end,
        SetOwner = function(self, owner, anchor) self.owner, self.anchor = owner, anchor end,
        SetText = function(self, text) self.lines = {text} end,
        AddLine = function(self, text) self.lines[#self.lines+1] = text end,
        Show = methods.Show,
        Hide = methods.Hide,
    }
end
GameTooltip = newTooltip()
local function hover(x, y)
    mx, my = x and (x + 400) * .75, y and (y + 500) * .75
    overlay.UpdateGatheringTooltip()
    return tooltip and tooltip:IsShown() and table.concat(tooltip.lines, "/")
end
_G.CreateFrame = function(kind, name, parent, template)
    if kind == "GameTooltip" then
        assert(not tooltip and name == "QuestLoomGatheringTooltip")
        assert(parent == UIParent and template == "GameTooltipTemplate")
        tooltip = newTooltip()
        return tooltip
    end
    assert(parent == Minimap)
    local frame = widget()
    areas[#areas + 1] = frame
    return frame
end
local occupied = {{x=50, y=0}}
local function draw(points, radius, cosine, sine)
    overlay.Update(nil, player, radius, cosine, sine, 100, 100, occupied, {}, points, {[herb]=true})
end
draw(nodes, 100, 1, 0)
assert(#areas == 3 and #occupied == 1 and not occupied.count, "areas must coexist with numbered pins")
local green, purple, orange = unpack(areas)
local function checkFill(area)
    local color = area.strips[1].color
    local mining = area.style == gathering.Styles.ore
    for _, strip in ipairs(area.strips) do
        if strip.visible then
            assert(strip.height == 2 and strip.width > 0)
            if mining then
                assert(strip.color[4] >= .15 and strip.color[4] <= .19, "keep mining visible and translucent")
            else
                assert(strip.color[4] == .075, "preserve herb and fishing opacity on reused strips")
            end
            local x, y = math.abs(strip.x) + strip.width / 2, math.abs(strip.y) + strip.height / 2
            assert(x*x + y*y <= 96^2 + .001, "shading leaked beyond minimap edge")
            assert(hover(strip.x - .49 * strip.width, strip.y) and hover(strip.x + .49 * strip.width, strip.y),
                "hover must cover both ends of every painted strip")
        end
    end
    return color
end
local g, p, o = checkFill(green), checkFill(purple), checkFill(orange)
assert(g[2] > g[1] and g[2] > g[3])
assert(p[3] > p[1] and p[1] > p[2])
assert(o[1] == 1 and o[2] >= .45 and o[2] <= .6 and o[3] < .1, "use saturated orange for ore")
assert(hover(50, 0):find("Herb spot") and hover(0, 0):find("Fishing spot"))
assert(hover(0, 89):find("Ore vein") and not hover(0, 98))
draw(nodes, 200, 0, 1)
assert(hover(0, -25):find("Herb spot") and hover(50, 0):find("Ore vein"))
local crowded = {unpack(nodes)}
for i = 1, 16 do
    local node = position(1, .5, .5)
    node.nodeKey, node.profession = "node" .. i, "ore"
    crowded[#crowded+1] = node
end
draw(crowded, 100, 1, 0)
assert(#areas == 4 and areas[1].members[1].nodeKey == herb and #areas[3].members == 16)
assert(hover(0, 0) == "Possible resources/Fishing spot/Ore vein")
gathering.SetProfessions({professions = {[356]={rank=2}}})
draw(gathering.GetNodes(1, position), 100, 1, 0)
assert(areas[1].visible and areas[1].members[1].nodeKey == fish and not areas[2].visible)
assert(hover(0, 0) == "Possible resources/Fishing spot")
overlay.Update()
assert(not areas[1].visible and not hover(0, 0))
print("Verified fishing loot, profession areas, pin overlap, rotation, zoom and cleanup")

-- A fresh character has never picked these herbs. Only the enabled profession
-- should visit its object IDs, including alternative Forever spawn records.
local reads = 0
player.mapID = 1421 -- Silverpine Forest has low-level fishing water.
local db = {
    [1622] = { "Bruiseweed", { [130] = {{50,47}, {50,46}, {50,48,3}, {0,0}}, [85] = {{51,40}} } },
    [657461] = { "Bruiseweed", { [130] = {{50,46.5}} } },
    [1621] = { "Briarthorn", { [130] = {{50,45}} } },
    [1731] = { "Copper Vein", { [130] = {{50,47}} } },
    [180663] = { "Sagefish School", { [130] = {{50,47}} } },
}
local touched = {}
local objects = {
    name = function(id)
        reads = reads + 1
        touched[id] = true
        return db[id] and db[id][1]
    end,
    spawns = function(id) return db[id][2] end,
}
local character = {professions = {[182] = {rank=100}}}
local records = {}
gathering.SetRecordedSpawns(records)
gathering.SetProfessions(character)
assert(#gathering.GetAreas(player, 100, position) == 0)
_G.LibQuestieDB = {
    RequireContract = function(contract) return contract == 4 end,
    flavor = { name = "Forever" },
    Support = { Get = function() return {private = {areaIdToUiMapId="return {[130]=1421, [85]=2}"}} end },
    Object = objects,
}
do
    gathering.SetProfessions({professions={[182]={rank=100}, [186]={rank=1}, [356]={rank=1}}})
    local tracked = {}
    local function visit(point) tracked[#tracked+1] = point end
    gathering.VisitTracked(player, 100, position, {ore=true}, visit)
    assert(#tracked == 1 and tracked[1].objectID == 1731)
    assert(touched[1731] and not touched[1622] and not touched[180663], "Index only tracked resources for the header")
    local first = reads
    gathering.VisitTracked(player, 100, position, {ore=true}, visit)
    assert(first == reads and tracked[1] == tracked[2], "Reuse the cached ore sites")
    touched = {}
    gathering.GetAreas(player, 100, position)
    assert(touched[1622] and touched[180663] and not touched[1731], "Minimap fills the other professions once")
    touched = {}
    gathering.SetProfessions(character)
end
local points = gathering.GetAreas(player, 100, position)
assert(#points == 4 and not touched[1731] and not touched[180663])
assert(not next(records) and #gathering.GetNodes(1421, position) == 0, "DB sites should not become personal detours")
local count = reads
assert(gathering.GetAreas(player, 100, position) == points and count == reads)
do
    local prefs, sounds = {}, 0
    gathering.Configure(prefs)
    db[179486] = {"Battered Footlocker", {[130]={{50,60},{50,60},{50,51,3}}}}
    db[2843] = {"Battered Chest", {[130]={{50,55}}, [85]={{50,50}}}}
    _G.PlaySoundFile = function(id, channel)
        assert(id == 567613 and channel == "SFX")
        sounds = sounds + 1
        return true
    end
    local function near(y, now)
        return gathering.GetTreasures(position(1421,.5,y), position, now)
    end
    local nearby = near(.5, 0)
    assert(#nearby == 2 and sounds == 1 and nearby[1].icon ~= nearby[2].icon)
    local loaded = reads
    assert(near(.5, 8) == nearby and #near(.499, 10) == 1 and #near(.5, 12) == 2)
    assert(sounds == 1 and reads == loaded, "No repeats from movement near the radius or map redraws")
    assert(#near(.4, 13) == 0 and #near(.5, 14) == 2 and sounds == 2)
    prefs.treasureSound = false
    assert(#near(.4, 20) == 0 and #near(.5, 21) == 2 and sounds == 2)
    gathering.SetTreasureRange(75)
    assert(#near(.5, 23) == 1)
    gathering.SetTreasureRange(0)
    assert(#near(.5, 24) == 0)
    db[179486], db[2843], _G.PlaySoundFile = nil, nil, nil
    gathering.Configure(saved)
    count = reads
end
draw(points, 100, 1, 0)
assert(areas[1].visible and not areas[2].visible)
local herbNames = "Possible resources/Briarthorn/Bruiseweed"
assert(hover(30, 0) == herbNames and hover(54, 0) == herbNames, "show the full set across the region")
assert(not hover(), "leaving the minimap clears the tooltip")
GameTooltip:SetOwner(Minimap)
GameTooltip:SetText("Native tracking")
GameTooltip:Show()
assert(hover(40, 0) == herbNames and tooltip.owner == Minimap and tooltip.anchor == "ANCHOR_LEFT")
assert(GameTooltip:IsShown() and GameTooltip.lines[1] == "Native tracking")
GameTooltip:SetText("New blip")
assert(hover(40, 0) == herbNames and GameTooltip.lines[1] == "New blip")
tooltip:Hide()
assert(hover(40, 0) == herbNames, "restore the region list if hidden during a stationary hover")
focus = widget()
assert(not hover(40, 0) and GameTooltip:IsShown(), "let pins and windows take focus")
focus = nil
assert(hover(40, 0) == herbNames and not hover() and GameTooltip:IsShown())
GameTooltip:Hide()
gathering.MarkHere("herb", position(1421, .5, .47), position)
points = gathering.GetAreas(player, 100, position)
assert(#points == 4 and reads == count and #gathering.GetNodes(1421, position) == 1, "unknown marks are detours only")
draw(points, 100, 1, 0)
assert(hover(30, 0) == herbNames and not areas[2].visible, "omit generic marks when specific names exist")
local function updateHerbs(rank, cap)
    local skill = character.professions[182]
    skill.rank, skill.cap = rank, cap
    assert(not gathering.SetProfessions(character), "rank changes should not replan personal detours")
    local filtered = gathering.GetAreas(player, 100, position)
    assert(reads == count, "rank changes should reuse the zone index")
    draw(filtered, 100, 1, 0)
    return hover(40, 0)
end
assert(updateHerbs(99, 150) == "Possible resources/Briarthorn")
assert(updateHerbs(100, 150) == herbNames)
assert(updateHerbs(135, 150) == "Possible resources/Bruiseweed")
assert(not updateHerbs(150, 150), "training cap reached")
assert(updateHerbs(150, 225) == "Possible resources/Bruiseweed", "training without gaining a point")
assert(updateHerbs(164, 225) == "Possible resources/Bruiseweed")
assert(not updateHerbs(165, 225), "green quality must not qualify")
assert(#gathering.GetNodes(1421, position) == 1)
do
    local options = {}
    gathering.Configure(options)
    assert(options.gatheringThreshold == 25 and not next(options.gatheringMinimums))
    gathering.SetThreshold(24)
    assert(updateHerbs(165, 225) == herbNames)
    gathering.SetThreshold(75)
    assert(updateHerbs(124, 150) == "Possible resources/Bruiseweed")
    assert(not updateHerbs(125, 150))
    gathering.SetThreshold(74)
    assert(updateHerbs(125, 150) == herbNames)
    gathering.SetThreshold(100)
    assert(not updateHerbs(100, 150))
    gathering.SetMinimum(2453, 20)
    assert(not updateHerbs(99, 150), "minimum cannot bypass skill requirement")
    assert(updateHerbs(100, 150) == "Possible resources/Bruiseweed")
    assert(not updateHerbs(99, 150), "a rank drop hides a previously eligible shortage and its hover")
    assert(updateHerbs(150, 150) == "Possible resources/Bruiseweed", "minimum overrides the cap")
    gathering.SetMinimum(10620, 7)
    gathering.SetDefaultMinimum(30)
    assert(options.gatheringMinimums[10620] == 7, "preserve settings for unlearned professions")
    assert(updateHerbs(150, 150) == herbNames, "bulk changes refresh cached areas at the same rank")
    assert(updateHerbs(99, 150) == "Possible resources/Briarthorn", "skill gates still apply")
    gathering.SetDefaultMinimum(0)
    assert(not updateHerbs(99, 150), "clearing minimums refreshes cached areas")
    assert(count == reads, "editing settings reuses QuestieDB cells")
    gathering.Configure({})
end
character.professions = {[186] = {rank=4}}
gathering.SetProfessions(character)
draw(gathering.GetAreas(player, 100, position), 100, 1, 0)
assert(hover(30, 0) == "Possible resources/Copper Vein" and checkFill(areas[1])[4] == o[4])
character.professions = {[186] = {rank=1}, [356] = {rank=1}}
gathering.SetProfessions(character)
draw(gathering.GetAreas(player, 100, position), 100, 1, 0)
assert(areas[1].visible and areas[2].visible and areas[1].style ~= areas[2].style)
assert(hover(30, 0) == "Possible resources/Copper Vein/Sagefish School")
assert(#gathering.GetAreas(position(2,.5,.5), 100, position) == 0)
gathering.SetRecordedSpawns({[1421]={{kind="herb", name="Bruiseweed", x=.5, y=.471}}})
gathering.SetProfessions({professions = {[182]={rank=120}}})
draw(gathering.GetAreas(player, 100, position), 100, 1, 0)
assert(hover(30, 0) == herbNames, "merge duplicate names from personal and database records")
assert(checkFill(areas[1])[4] == g[4], "switching back from copper restores the subtle herb tint")

-- Without a provider, use recorded object IDs, known legacy names and
-- the water's minimum skill. Changing a rank must also clear cached hovers.
_G.LibQuestieDB = nil
local function personal(kind, name, id)
    return { kind=kind, name=name, objectID=id, x=.5, y=.47 }
end
local personalSites = {
    personal("herb", "Bruiseweed"), personal("herb", "Unidentified"),
    personal("ore", "Copper Vein"), personal("ore", "Tin Vein"),
    personal("ore", "Small Thorium Vein"), personal("ore", "Rich Thorium Vein"),
    personal("fish", "Fishing spot"),
}
local savedSites = {[1421]=personalSites, [1424]=personalSites, [1445]=personalSites}
gathering.SetRecordedSpawns(savedSites)
local function filteredNames(id, rank, map)
    gathering.SetProfessions({professions={[id]={rank=rank, cap=300}}})
    local filtered = gathering.GetAreas(position(map or 1421,.5,.5), 100, position)
    local labels = {}
    for _, point in ipairs(filtered) do labels[#labels+1] = point.label end
    return table.concat(labels, "/")
end
assert(filteredNames(182, 99) == "" and filteredNames(182, 100) == "Bruiseweed")
assert(filteredNames(182, 165) == "")
assert(filteredNames(186, 64) == "Copper Vein" and filteredNames(186, 65) == "Tin Vein")
assert(filteredNames(186, 129) == "Tin Vein" and filteredNames(186, 130) == "")
assert(filteredNames(186, 274) == "Small Thorium Vein")
assert(filteredNames(186, 275) == "Small Thorium Vein/Rich Thorium Vein")
assert(filteredNames(186, 300) == "")
assert(filteredNames(356, 54, 1424) == "" and filteredNames(356, 55, 1424) == "Fishing spot")
assert(filteredNames(356, 129, 1445) == "" and filteredNames(356, 130, 1445) == "Fishing spot")
assert(filteredNames(356, 149) == "Fishing spot" and filteredNames(356, 150) == "")
assert(#gathering.GetNodes(1421, position) == 1, "low chance must not remove saved detours")

do
    local options = { gatheringThreshold = 0 }
    gathering.Configure(options)
    assert(filteredNames(182, 199) == "Bruiseweed" and filteredNames(182, 200) == "")
    gathering.SetThreshold(24)
    assert(filteredNames(356, 150) == "Fishing spot" and filteredNames(356, 155) == "")
    gathering.SetThreshold(100)
    gathering.SetMinimum(10620, 1)
    assert(filteredNames(186, 244) == "", "even a shortage needs the first accessible vein")
    assert(filteredNames(186, 245) == "Small Thorium Vein")
    assert(filteredNames(186, 274) == "Small Thorium Vein")
    assert(filteredNames(186, 275) == "Small Thorium Vein/Rich Thorium Vein")
    assert(filteredNames(186, 300) == "Small Thorium Vein/Rich Thorium Vein")
    gathering.SetMinimum(21071, 1)
    gathering.SetRecordedSpawns({[1446]={personal("fish","Sagefish School",180663),personal("fish","Fishing spot")}})
    assert(filteredNames(356, 204, 1446) == "" and filteredNames(356, 205, 1446) == "Sagefish School")

    gathering.SetRecordedSpawns({})
    _G.GetNumLootItems = function() return 1 end
    _G.GetLootSourceInfo = function() return "GameObject-0-1-2-3-180663-0001" end
    assert(loot("LOOT_READY") and filteredNames(356, 300) == "Raw Sagefish")
    _G.GetNumLootItems, _G.GetLootSourceInfo = nil, nil

    gathering.SetRecordedSpawns({[1421]={personal("herb","Peacebloom"), personal("herb","Silverleaf")}})
    gathering.SetMinimum(2447, 20)
    local function inventory(bags, bank)
        local function snapshot(n)
            if n then return {containers={{items={[3]={id=2447,count=n}, [7]={id=765,count=99}}}}} end
        end
        gathering.SetInventory({bags=snapshot(bags), bank=snapshot(bank)})
        return gathering.GetAreas(player, 100, position)
    end
    assert(filteredNames(186, 1) == "", "a minimum never enables an unlearned profession")
    assert(filteredNames(182, 300) == "Peacebloom")
    local low = inventory(8, 11)
    assert(#low == 1 and low[1].label == "Peacebloom" and low[1].belowMinimum and gathering.HasBankScan())
    assert(inventory(19, 0) == low, "moving stock preserves the stationary cache")
    local met = inventory(8, 12)
    assert(#met == 0 and inventory(9, 12) == met, "bags and personal bank together meet the minimum")
    assert(#inventory(7, 12) == 1, "using stock restores the area without movement")
    assert(#inventory(20) == 0 and not gathering.HasBankScan())
    assert(#inventory(19) == 1, "count bags alone before the first bank scan")
    gathering.Configure({})
    assert(filteredNames(182, 300) == "", "a fresh account has no minimums")
    gathering.Configure(options)
    assert(filteredNames(182, 300) == "Peacebloom", "saved minimum survives reload")
    gathering.SetMinimum(2447, 0)
    assert(filteredNames(182, 300) == "")
    gathering.SetThreshold(25)
    assert(filteredNames(182, 1) == "Peacebloom/Silverleaf", "normal skill filter still applies")
    gathering.Configure({})
end

-- Open water has no school object. Record known fish from the actual
-- fishing loot and keep a single route candidate when several species share a spot.
do
    local spots = {}
    gathering.SetRecordedSpawns(spots)
    gathering.Configure({gatheringThreshold=100, gatheringMinimums={[6291]=20, [6289]=5, [251524]=1}})
    gathering.SetInventory({})
    local links = {"|cffffffff|Hitem:6291:0:0|h[Fish]|h|r", "item:2447", "currency:42"}
    _G.GetNumLootItems = function() return #links + 1 end
    _G.GetLootSlotLink = function(slot)
        if slot == #links + 1 then error("item link unavailable") end
        return links[slot]
    end
    local key = assert(loot("LOOT_READY"))
    assert(loot("LOOT_OPENED") == key and #spots[1421] == 1)
    local caught = spots[1421][1].catches
    assert(caught[6291] and not caught[2447])
    assert(filteredNames(356, 7) == "Raw Brilliant Smallfish")
    links = {"item:6289", "item:6291"}
    assert(loot("LOOT_READY") == key and #spots[1421] == 1)
    assert(filteredNames(356, 7) == "Raw Brilliant Smallfish/Raw Longjaw Mud Snapper")
    local nodesBefore = gathering.GetNodes(1421, position)
    assert(#nodesBefore == 1 and loot("LOOT_OPENED") == key)
    assert(nodesBefore == gathering.GetNodes(1421, position), "duplicate loot should reuse the cached map")
    local function hoverHere()
        draw(gathering.GetAreas(player, 100, position),100,1,0)
        return hover(0,0)
    end
    assert(hoverHere() == "Possible resources/Raw Brilliant Smallfish/Raw Longjaw Mud Snapper")
    gathering.SetInventory({bank={containers={{items={{id=6291,count=20}}}}}})
    assert(hoverHere() == "Possible resources/Raw Longjaw Mud Snapper")
    gathering.SetRecordedSpawns(spots)
    assert(filteredNames(356, 300) == "Raw Longjaw Mud Snapper", "minimum survives reload at cap")
    gathering.SetMinimum(6289, 0)
    assert(not hoverHere(), "an unobserved species should never light up generic fishing spots")
    _G.GetNumLootItems, _G.GetLootSlotLink = nil, nil
    gathering.Configure({})
end

local observed = {}
gathering.SetRecordedSpawns(observed)
_G.GetTime = function() return 120 end
_G.UnitGUID = function() return "GameObject-0-1-2-3-1622-0001" end
_G.UnitName = function() return "Local herb name" end
_G.IsFishingLoot = function() return false end
gathering.Observe("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366, function() return player end, position)
assert(loot("LOOT_READY") and observed[1421][1].objectID == 1622)
assert(filteredNames(182, 100) == "Local herb name" and filteredNames(182, 165) == "")
print("Verified skill-up limits for active professions, training, recorded resources and water difficulty")

local function site(i, x, y, label, kind)
    local point = position(1, .5 + y/1000, .5 - x/1000)
    point.nodeKey, point.profession, point.label = "db:" .. i, kind or "herb", label or "Bruiseweed"
    return point
end
-- A chain of sites along the east and south edges with empty space between them.
local chain = {
    site(1, 66, 0), site(2, 73, -20), site(3, 50, -38), site(4, 32, -29),
    site(5, 7, -88), site(6, -25, -68, "Briarthorn"), site(7, -85, 25, "Silverleaf"),
}
draw(chain, 100, 1, 0)
assert(#areas[1].members == 4 and #areas[2].members == 2 and #areas[3].members == 1)
assert(not hover(20, -58), "do not bridge the long gap between the groups")
checkFill(areas[1])
changes = 0
draw(chain, 100, 1, 0)
assert(changes == 0, "a route refresh with unchanged gathering geometry should reuse strip positions and sizes")
for i = 0, 10 do
    assert(hover(7 - i*3.2, -88 + i*2) == herbNames, "no gaps between linked sites")
end
assert(hover(-85, 25) == "Possible resources/Silverleaf" and not hover(-25, 0))
draw(chain, 100, 0, 1)
assert(hover(-78, 9) == herbNames and not hover(-58, -20), "hover follows minimap rotation")
draw({chain[1]}, 100, 1, 0)
assert(hover(66, 0) == "Possible resources/Bruiseweed" and not hover(-56, -20))
for i = areas[1].rows * 2 + 1, #areas[1].strips do assert(not areas[1].strips[i].visible) end
do
    -- A single curved region needs two distinct strips on the same row.
    local bend = {
        site(1,-27,24), site(2,-27,0), site(3,-27,-24), site(4,0,-24),
        site(5,27,-24), site(6,27,0), site(7,27,24,"Briarthorn"),
    }
    draw(bend, 100, 1, 0)
    assert(#areas[1].members == 7 and not areas[2].visible)
    checkFill(areas[1])
    assert(hover(-27, 12) == herbNames and hover(27, 12) == herbNames and hover(0, -24) == herbNames)
    assert(not hover(0, 12) and not hover(0, 0), "a concave patch leaves its interior gap clear")
    for _, strip in ipairs(areas[1].strips) do
        if strip.visible and strip.y > 0 then
            assert(strip.right < 0 or strip.left > 0, "empty space must have no tint either")
        end
    end
    draw(bend, 100, 0, 1)
    assert(hover(-24, 0) == herbNames and not hover(12, 0))
    draw({bend[1]}, 100, 1, 0)
    assert(not hover(27, 12) and not hover(-27, 8), "a lone site has a smaller reach and no stale hit rows")
    draw({site(1, -30, 0), site(2, 30, 0)}, 233, 1, 0)
    assert(areas[2].visible and not hover(0, 0), "zooming out must not connect sites 60 yards apart")
end

do
    -- The middle site only connects the outer ones while it qualifies.
    local left, middle, right = personal("herb","Mageroyal"), personal("herb","Peacebloom"), personal("herb","Mageroyal")
    left.y, middle.y, right.y = .53, .50, .47
    gathering.SetRecordedSpawns({[1421]={left,middle,right}})
    gathering.SetProfessions({professions={[182]={rank=59, cap=75}}})
    gathering.Configure({gatheringThreshold=100, gatheringMinimums={[785]=20,[2447]=20}})
    local function inventory(bloom, royal)
        gathering.SetInventory({bags={containers={{items={{id=2447,count=bloom},{id=785,count=royal}}}}}})
        draw(gathering.GetAreas(player, 100, position), 100, 1, 0)
    end
    inventory(19, 19)
    assert(hover(0,0) == "Possible resources/Mageroyal/Peacebloom" and not areas[2].visible)
    inventory(20, 19)
    assert(not hover(0,0) and hover(30,0) == "Possible resources/Mageroyal" and areas[2].visible)
    inventory(20, 20)
    assert(not hover(30,0) and not areas[1].visible)
    gathering.SetThreshold(15)
    inventory(20, 20)
    assert(hover(0,0) == "Possible resources/Mageroyal/Peacebloom", "skill-up odds still qualify independently")
    gathering.SetThreshold(75)
    inventory(20, 20)
    assert(not hover(0,0) and hover(-30,0) == "Possible resources/Mageroyal")
end
local spread = {}
for i=1,12 do
    local angle = i * math.pi / 6
    spread[i] = site(i, 84*math.cos(angle), 84*math.sin(angle))
end
draw(spread, 100, 1, 0)
assert(areas[2].visible and not hover(0, 0), "a ring of sites should not fill the map")
for i = 1, 7 do
    local angle = i * math.pi * 2 / 7
    spread[i] = site(i, 88*math.cos(angle), 88*math.sin(angle))
end
for i = #spread, 8, -1 do spread[i] = nil end
draw(spread, 100, 1, 0)
assert(#areas == 6 and areas[6].visible, "Limit the number of distinct clusters in dense zones")
spread[7].belowMinimum = true
draw(spread, 100, 1, 0)
assert(areas[1].members[1].nodeKey == spread[7].nodeKey, "reserve space for resources below minimum first")
print("Verified QuestieDB resource regions, hover names, cached sites, and personal-only routing")
