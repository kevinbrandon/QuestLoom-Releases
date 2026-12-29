-- The two swords have the same base item ID. The saved GUIDs distinguish them.
local addon, settings, nextTick, combat, cursor, channel = {}, {}
local worn, carried, swaps, position = {}, {}, {}, {}
local function Move(x, y, space)
    position = {x=x, y=y, space=space or 1}
end
local function Distance(a, b)
    if a and b and a.space == b.space then return (a.x-b.x)^2 + (a.y-b.y)^2 end
end
C_Timer = {After=function(delay, callback)
    if delay == 0 then callback() return end
    assert(delay == .5 and not nextTick)
    nextTick = callback
end}
local function Tick()
    local callback = assert(nextTick)
    nextTick = nil
    callback()
end
_G.ItemLocation = {CreateFromEquipmentSlot=function(_, slot) return slot end}
function GetInventoryItemID(_, slot)
    if worn[slot] then return worn[slot]=="pole" and 100 or 200 end
end
function InCombatLockdown() return combat end
function _G.GetCursorInfo() return cursor end
function _G.UnitChannelInfo() return channel end
C_Item = {
    GetItemInfoInstant=function(id) return id, nil, nil, nil, nil, 2, id == 100 and 20 or 7 end,
    DoesItemExist=function(slot) return worn[slot] ~= nil end,
    GetItemGUID=function(slot) return worn[slot] end,
    GetItemLocation=function(guid)
        if carried[guid] then return {GetBagAndSlot=function() return 0, carried[guid] end} end
    end,
    EquipItemByName=function(guid, slot)
        assert(carried[guid] and not combat and not cursor and not channel)
        swaps[#swaps+1] = guid
        worn[slot], carried[guid] = guid, nil
        addon.FishingWeapons.EquipmentChanged(slot)
    end,
}
assert(loadfile("InventoryFavorites.lua"))("QuestLoom", addon)
assert(loadfile("FishingWeapons.lua"))("QuestLoom", addon)
local fish = addon.FishingWeapons
fish.Init(settings, function() return position end, Distance)
assert(settings.restoreFishingWeapons == false and not nextTick)
local function Begin(off)
    swaps, worn = {}, {[16]="sword", [17]=off}
    fish.SetEnabled(true)
    carried, worn = {sword=1, second=2}, {[16]="pole"}
    fish.EquipmentChanged(17)
    fish.EquipmentChanged(16)
    Move(0,0)
    fish.Spell("party1", 7620)
    fish.Spell("player", 2575)
    assert(not nextTick, "Equipping the pole alone must not start a timer")
    fish.Spell("player", 7620)
end
Begin("second")
Move(30,40)
Tick()
assert(#swaps == 0, "Exactly 50 yards remains in range")
fish.Spell("player", 18248)
Move(60,80)
Tick()
assert(#swaps == 0, "Another cast moves the origin")
Move(60,81,2)
Tick()
assert(#swaps == 0, "Never compare unrelated coordinate spaces")
Move(60,81)
combat = true
Tick()
combat, cursor = false, "item"
Tick()
cursor, channel = nil, "Fishing"
Tick()
channel = nil
assert(#swaps == 0)
Tick()
assert(worn[16]=="sword" and not worn[17])
Tick()
Tick()
assert(worn[17]=="second" and #swaps==2 and not nextTick)
Begin()
Move(51,0)
Tick()
Tick()
assert(worn[16]=="sword" and not worn[17] and #swaps==1 and not nextTick)
local laughs = 0
addon.SocialReactions = {Fishing=function() laughs = laughs + 1 end}
settings.fishingPoleJokes = true
Begin("second")
Move(60,0)
Tick()
Tick()
assert(laughs == 0)
Tick()
assert(laughs == 1 and not nextTick)
Begin()
Move(60,0)
Tick()
Tick()
assert(laughs == 2 and not nextTick)
Begin("second")
Move(60,0)
Tick()
worn[17] = "manual"
Tick()
assert(laughs == 2 and not nextTick)
Begin("second")
worn[16] = "manual"
fish.EquipmentChanged(16)
Tick()
assert(#swaps==0 and not nextTick)
Begin("second")
carried.second=nil
Move(60,0)
for _=1,6 do Tick() end
assert(#swaps==0 and not nextTick, "No partial restore when the off hand is missing")
Begin()
fish.SetEnabled(false)
Move(70,0)
Tick()
assert(not nextTick and #swaps==0)
assert(laughs == 2)
print("Verified fishing distance, recasts, combat deferral, exact weapons and manual cancellation")
