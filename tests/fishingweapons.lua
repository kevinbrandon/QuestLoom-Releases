-- The two swords have the same base item ID. The saved GUIDs distinguish them.
local addon, settings, nextTick, combat, cursor, channel = {}, {}
local worn, carried, swaps, position = {}, {}, {}, {}
local db, messages = {}, {}
local picked, pending, delayed, locked, rejected
local function Position() return position end
local output = print
function _G.print(line) messages[#messages+1] = line end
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
local function Confirm()
    local guid, slot = pending.guid, pending.slot
    pending = nil
    worn[slot], carried[guid] = guid, nil
    addon.FishingWeapons.EquipmentChanged(slot)
end
local function Request(guid, slot)
    assert(carried[guid] and not combat and not cursor and not channel and not pending)
    swaps[#swaps+1] = guid
    pending = {guid=guid, slot=slot}
    if not delayed then Confirm() end
end
C_Item = {
    GetItemInfoInstant=function(id) return id, nil, nil, nil, nil, 2, id == 100 and 20 or 7 end,
    DoesItemExist=function(slot) return worn[slot] ~= nil end,
    GetItemGUID=function(slot) return type(slot) == "table" and slot.guid or worn[slot] end,
    IsLocked=function(location) return locked == location.guid end,
    GetItemLocation=function(guid)
        if carried[guid] then return {guid=guid, GetBagAndSlot=function() return 0, carried[guid] end} end
    end,
    EquipItemByName=Request,
}
C_Container = {PickupContainerItem=function(bag, slot)
    assert(bag == 0 and not cursor)
    for guid, index in pairs(carried) do
        if index == slot then picked, cursor = guid, "item" return end
    end
    error("Slot missing")
end}
function _G.EquipCursorItem(slot)
    if rejected then error("Equip blocked") end
    local guid = picked
    picked = worn[slot]
    cursor = nil
    Request(guid, slot)
    if picked then cursor = "item" end
end
function _G.ClearCursor() picked, cursor = nil, nil end
assert(loadfile("InventoryFavorites.lua"))("QuestLoom", addon)
assert(loadfile("FishingWeapons.lua"))("QuestLoom", addon)
local fish = addon.FishingWeapons
fish.Init(settings, Position, Distance, db)
assert(settings.restoreFishingWeapons == false and not nextTick)
local function Begin(off, reload)
    swaps, worn = {}, {[16]="sword", [17]=off}
    fish.SetEnabled(true)
    carried, worn = {sword=1, second=2}, {[16]="pole"}
    fish.EquipmentChanged(17)
    fish.EquipmentChanged(16)
    if reload then
        assert(db.fishingWeapons.off == off)
        worn = {}
        fish.Init(settings, Position, Distance, db)
        worn[16] = "pole"
        fish.EquipmentChanged()
    end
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
-- Reload with the pole already equipped. Delay both hand confirmations and
-- move the shield between the two requests.
Begin("shield", true)
carried.shield = 3
Move(51,0)
fish.Report()
assert(messages[#messages]:find("Main and off hand saved. 51.0 yd", 1, true))
locked = "shield"
Tick()
assert(#swaps == 0)
locked, delayed = nil, true
Tick()
assert(not cursor and pending.guid == "sword" and pending.slot == 16)
Tick()
worn[16] = nil
fish.EquipmentChanged(16)
Tick()
assert(laughs == 2 and #swaps == 1)
Confirm()
carried.shield = 6
Tick()
assert(pending.guid == "shield" and pending.slot == 17)
Tick()
Tick()
assert(laughs == 2 and #swaps == 2)
Confirm()
Tick()
assert(laughs == 3 and not nextTick and not db.fishingWeapons)
assert(worn[16] == "sword" and worn[17] == "shield")
delayed = nil

-- The off hand is removed before the pole reaches the main hand.
worn, carried, swaps = {[16]="sword",[17]="second"}, {}, {}
fish.EquipmentChanged(17)
worn[17], carried.second = nil, 2
fish.EquipmentChanged(17)
worn[16], carried.sword = nil, 1
fish.EquipmentChanged(16)
worn[16] = "pole"
fish.EquipmentChanged(16)
Tick() -- Off-hand removal settles after the pole is equipped.
fish.Cast(position)
Move(110,0)
Tick()
Tick()
Tick()
assert(laughs == 4 and worn[16] == "sword" and worn[17] == "second" and not nextTick)

-- A real removal must persist, even on a client without cursor APIs.
worn[17], carried.second = nil, 2
fish.EquipmentChanged(17)
Tick()
worn[16], carried.sword = "pole", 1
fish.EquipmentChanged(16)
fish.Cast(position)
Move(170,0)
local equip = _G.EquipCursorItem
_G.EquipCursorItem = nil
Tick()
Tick()
_G.EquipCursorItem = equip
assert(laughs == 5 and not worn[17] and not nextTick)

Begin("second")
rejected = true
Move(51,0)
Tick()
assert(not nextTick and not cursor and not picked and laughs == 5)
rejected = false
fish.SetEnabled(false)
assert(not db.fishingWeapons)
fish.SetEnabled(true)
local before = #messages
fish.Cast(position)
fish.Cast(position)
assert(not nextTick and #messages == before+1 and messages[#messages]:find("Equip your usual weapons"))

Begin("second")
delayed = true
Move(51,0)
Tick()
for _=1,6 do Tick() end
assert(not nextTick and #swaps == 1 and laughs == 5 and messages[#messages]:find("not confirmed"))
_G.print = output
print("Verified fishing distance, reload, delayed hand changes, exact bag slots and manual cancellation")
