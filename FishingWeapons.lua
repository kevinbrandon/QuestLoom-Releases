local _, addon = ...
local Fishing = {}
addon.FishingWeapons = Fishing

local MAIN, OFF = 16, 17
local RADIUS = 50
local ranks = { [7620]=true, [7731]=true, [7732]=true, [18248]=true }
local options, playerPosition, distanceSq, character, warning
local previous, trip, scheduled, equipmentQueued, wearingPole, settling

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

local function CursorEquipAvailable()
    return C_Container and C_Container.PickupContainerItem and _G.GetCursorInfo
        and _G.EquipCursorItem and _G.ClearCursor
end

local function Enabled()
    return options and options.restoreFishingWeapons == true and _G.ItemLocation
        and _G.ItemLocation.CreateFromEquipmentSlot and C_Item and C_Item.GetItemInfoInstant
        and C_Item.GetItemGUID and C_Item.DoesItemExist and C_Item.GetItemLocation
        and (CursorEquipAvailable() or C_Item.EquipItemByName or _G.EquipItemByName)
end

local function Warn(message)
    if warning ~= message then print("QuestLoom: " .. message) end
    warning = message
end

local function Remember(settled)
    equipmentQueued = nil
    if not Enabled() then return end
    local main = Equipped(MAIN)
    -- On login the equipment API may still be empty until PLAYER_ENTERING_WORLD.
    if not main and not previous then return end
    if trip and trip.sent and (not main or main == trip.weapons.main) then return end
    local off = Equipped(OFF)
    -- A pole can empty either hand before it appears in the main slot.
    -- Recheck an apparent removal after those events have settled.
    if not settled and previous and (not main or (main == previous.main and previous.off and not off)) then
        if settling then return end
        settling = true
        C_Timer.After(.5, function()
            settling = nil
            Remember(true)
        end)
        return
    end
    wearingPole = Pole()
    if trip and main ~= trip.pole then trip = nil end
    if wearingPole then
        local saved = character.fishingWeapons
        if not previous and saved and saved.pole == main then previous = saved end
        if previous then
            previous.pole = main
            character.fishingWeapons = previous
        end
    elseif wearingPole == false or not main then
        character.fishingWeapons, warning = nil, nil
        previous = main and {main=main, off=off} or nil
    end
end

function Fishing.EquipmentChanged(slot)
    if not Enabled() or equipmentQueued or (slot and slot ~= MAIN and slot ~= OFF) then return end
    equipmentQueued = true
    C_Timer.After(0, function() Remember(false) end)
end

function Fishing.Init(settings, position, distance, db)
    options, playerPosition, distanceSq, character = settings, position, distance, db or {}
    Fishing.SetEnabled(settings.restoreFishingWeapons == true)
end

function Fishing.SetEnabled(enabled)
    options.restoreFishingWeapons = enabled
    previous, trip, warning, wearingPole = nil, nil, nil, nil
    if not enabled or type(character.fishingWeapons) ~= "table" then character.fishingWeapons = nil end
    Fishing.EquipmentChanged()
end

local function Busy(fn, ...)
    if not fn then return false end
    local result = fn(...)
    return (issecretvalue and issecretvalue(result)) or result
end

local function Available(guid)
    local bag, slot, location = addon.CarriedItemSlot(guid)
    if location and not Busy(C_Item.IsLocked, location) and Read(C_Item.GetItemGUID(location)) == guid then
        return bag, slot
    end
end

local function Equip(guid, slot, bag, index)
    if not CursorEquipAvailable() then
        return pcall(C_Item.EquipItemByName or _G.EquipItemByName, guid, slot)
    end
    -- Use the exact bag slot even when both weapons have the same name.
    -- The cursor was empty on entry. Return any displaced item to its bag.
    local ok = pcall(C_Container.PickupContainerItem, bag, index)
    if Read(_G.GetCursorInfo()) ~= "item" then return false end
    if ok then ok = pcall(_G.EquipCursorItem, slot) end
    if Read(_G.GetCursorInfo()) == "item" then _G.ClearCursor() end
    return ok
end

local function Finish(failure)
    trip = nil
    Remember()
    if failure then Warn(failure) end
end

local function WaitForGear(message)
    trip.waits = (trip.waits or 0) + 1
    trip.waiting = "Waiting for equipment updates."
    if trip.waits >= 6 then Finish(message) end
end

local function Check()
    local weapons = trip.weapons
    if Busy(InCombatLockdown) or Busy(UnitAffectingCombat, "player") or Busy(UnitIsDeadOrGhost, "player")
        or Busy(_G.GetCursorInfo) or Busy(_G.UnitCastingInfo, "player") or Busy(_G.UnitChannelInfo, "player") then
        trip.waiting = "Waiting for combat, casting or the cursor to clear."
        return
    end
    trip.waiting = nil
    local main, off = Equipped(MAIN), Equipped(OFF)
    local slot, guid = MAIN, weapons.main
    if off and off ~= weapons.off then return Finish() end
    if trip.sent and main == weapons.main then
        if off == weapons.off then
            Finish()
            if options.fishingPoleJokes then addon.SocialReactions.Fishing() end
            return
        end
        slot, guid = OFF, weapons.off
    elseif main and main ~= trip.pole then
        return Finish()
    elseif not trip.sent then
        local d = distanceSq(playerPosition(), trip.origin)
        if not d or d <= RADIUS * RADIUS then return end
    end
    if not main or (trip.sent and (main ~= weapons.main or trip.sent == OFF)) then
        -- Equipment changes may arrive several frames after an accepted request.
        return WaitForGear("Weapon swap was not confirmed. Check your equipped weapons.")
    end
    local bag, index = Available(guid)
    if not bag or (slot == MAIN and weapons.off and not off and not Available(weapons.off)) then
        return WaitForGear("Fishing swap stopped. Check that both original items are unlocked in your bags.")
    end
    trip.sent, trip.waits = slot, nil
    if not Equip(guid, slot, bag, index) then Finish("Could not equip your original weapons after fishing.") end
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
    if not options then return end
    if not options.restoreFishingWeapons then
        if options.fishingPoleJokes then Warn("Enable Restore weapons after fishing in Gathering for fishing jokes.") end
        return
    end
    if not Enabled() then return Warn("Fishing swap unavailable. Missing equipment APIs.") end
    if not Pole() then return Warn("Fishing swap needs a fishing pole in your main hand.") end
    local pole = Equipped(MAIN)
    if not previous or previous.pole ~= pole then Remember() end
    if not previous then return Warn("Equip your usual weapons once, then equip the pole and cast again.") end
    if trip and trip.sent then return end
    if not pole or not distanceSq(position, position) then
        trip = nil
        return Warn("Could not locate your fishing spot. Cast again when your map position is available.")
    end
    warning = nil
    trip = {weapons=previous, pole=pole, origin=position}
    if not scheduled then
        scheduled = true
        C_Timer.After(.5, Tick)
    end
end

function Fishing.Spell(unit, id)
    if not options or not (options.restoreFishingWeapons or options.fishingPoleJokes) then return end
    if Read(unit) ~= "player" or not Read(id) then return end
    if not ranks[id] then
        if not wearingPole or not (C_Spell and C_Spell.GetSpellName) then return end
        local fishing = Read(C_Spell.GetSpellName(7620))
        if not fishing or Read(C_Spell.GetSpellName(id)) ~= fishing then return end
    end
    Fishing.Cast(playerPosition())
end

function Fishing.Report()
    local status
    if not options.restoreFishingWeapons then
        status = "Restoration off. Enable it in Gathering."
    elseif not Enabled() then
        status = "Missing equipment APIs."
    elseif warning then
        status = warning
    elseif trip then
        local d = distanceSq(playerPosition(), trip.origin)
        status = trip.waiting or (trip.sent and "Restoring weapons.")
            or (d and ("%.1f yd from last cast. Move beyond 50 yd."):format(math.sqrt(d)))
            or "Waiting for map position."
    elseif not previous then
        status = "Equip your usual weapons before the pole."
    else
        status = wearingPole and "Waiting for a cast." or "Ready for the pole."
    end
    local hands = previous and (previous.off and "Main and off hand saved. " or "Main hand saved. ") or ""
    print("QuestLoom fishing: " .. hands .. status .. (options.fishingPoleJokes and " Jokes on." or " Jokes off."))
end
