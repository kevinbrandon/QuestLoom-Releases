local _, addon = ...
local Fishing = {}
addon.FishingWeapons = Fishing

local MAIN, OFF = 16, 17
local RADIUS = 50
local ranks = { [7620]=true, [7731]=true, [7732]=true, [18248]=true }
local options, playerPosition, distanceSq
local previous, trip, scheduled, equipmentQueued, wearingPole

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

-- Item IDs alone cannot distinguish two copies with different enchants.
local function Equipped(slot)
    local loc = _G.ItemLocation:CreateFromEquipmentSlot(slot)
    if Read(C_Item.DoesItemExist(loc)) then return Read(C_Item.GetItemGUID(loc)) end
end

local function Pole()
    local id = Read(GetInventoryItemID("player", MAIN))
    if not id then return end
    local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(id)
    class, subclass = Read(class), Read(subclass)
    if class and subclass then return class == 2 and subclass == 20 end
end

local function Enabled()
    return options and options.restoreFishingWeapons == true and _G.ItemLocation
        and _G.ItemLocation.CreateFromEquipmentSlot and C_Item and C_Item.GetItemInfoInstant
        and C_Item.GetItemGUID and C_Item.DoesItemExist and C_Item.GetItemLocation
        and (C_Item.EquipItemByName or _G.EquipItemByName)
end

local function Remember()
    equipmentQueued = nil
    if not Enabled() then return end
    local pole = Pole()
    wearingPole = pole
    local main = Equipped(MAIN)
    -- The main-hand change arrives before the off-hand restoration is done.
    if trip and trip.restoring and main == trip.weapons.main then return end
    if trip and main ~= trip.pole then trip = nil end
    if pole == false and main then
        previous = {main=main, off=Equipped(OFF)}
    elseif not main then
        previous = nil
    end
end

function Fishing.EquipmentChanged(slot)
    if not Enabled() or equipmentQueued or (slot and slot ~= MAIN and slot ~= OFF) then return end
    -- Equipping a pole can remove the off hand in the same frame.
    equipmentQueued = true
    C_Timer.After(0, Remember)
end

function Fishing.Init(settings, position, distance)
    options, playerPosition, distanceSq = settings, position, distance
    Fishing.SetEnabled(settings.restoreFishingWeapons == true)
end

function Fishing.SetEnabled(enabled)
    options.restoreFishingWeapons = enabled
    previous, trip = nil, nil
    Fishing.EquipmentChanged()
end

local function Busy(fn, ...)
    if not fn then return false end
    local result = fn(...)
    return (issecretvalue and issecretvalue(result)) or result
end

local function Available(guid)
    local _, _, location = addon.CarriedItemSlot(guid)
    return location and not Busy(C_Item.IsLocked, location)
end

local function Finish(failed)
    trip = nil
    if failed then print("QuestLoom: Could not restore your weapons after fishing. Check your weapons and bags.") end
    Remember()
end

local function Check()
    local weapons = trip.weapons
    local main = Equipped(MAIN)
    if trip.restoring then
        if main ~= weapons.main then return Finish(main == trip.pole) end
        local off = Equipped(OFF)
        if off or not weapons.off then
            local restored = off == weapons.off and trip.sent == (weapons.off and OFF or MAIN)
            Finish()
            if restored and options.fishingPoleJokes then addon.SocialReactions.Fishing() end
            return
        end
    elseif main ~= trip.pole then
        return Finish()
    end
    if Busy(InCombatLockdown) or Busy(UnitAffectingCombat, "player") or Busy(UnitIsDeadOrGhost, "player")
        or Busy(_G.GetCursorInfo) or Busy(_G.UnitCastingInfo, "player") or Busy(_G.UnitChannelInfo, "player") then return end
    if not trip.restoring then
        local d = distanceSq(playerPosition(), trip.origin)
        if not d or d <= RADIUS * RADIUS then return end
    end
    -- Resolve the original items in carried bags only at the threshold.
    -- Wait for the main hand before equipping a shield or second weapon.
    local slot = trip.restoring and OFF or MAIN
    local guid = trip.restoring and weapons.off or weapons.main
    if trip.sent == slot then return Finish(true) end
    if not Available(guid) or (slot == MAIN and weapons.off and not Available(weapons.off)) then
        trip.misses = (trip.misses or 0) + 1
        if trip.misses >= 6 then Finish(true) end
        return
    end
    trip.restoring, trip.sent, trip.misses = true, slot, nil
    if not pcall(C_Item.EquipItemByName or _G.EquipItemByName, guid, slot) then Finish(true) end
end

local function Tick()
    scheduled = nil
    if not trip or not Enabled() then return end
    Check()
    if trip then
        scheduled = true
        C_Timer.After(.5, Tick)
    end
end

function Fishing.Cast(position)
    if not previous or not Enabled() or not Pole() then return end
    local pole = Equipped(MAIN)
    trip = nil
    if not pole or not distanceSq(position, position) then return end
    trip = {weapons=previous, pole=pole, origin=position}
    if not scheduled then
        scheduled = true
        C_Timer.After(.5, Tick)
    end
end

function Fishing.Spell(unit, id)
    if not previous or Read(unit) ~= "player" or not Read(id) then return end
    if not ranks[id] then
        if not wearingPole or not (C_Spell and C_Spell.GetSpellName) then return end
        local fishing = Read(C_Spell.GetSpellName(7620))
        if not fishing or Read(C_Spell.GetSpellName(id)) ~= fishing then return end
    end
    Fishing.Cast(playerPosition())
end
