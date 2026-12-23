local _, addon = ...
local Loot = {}
addon.LootAvailability = Loot

-- Forever's beta finale used separate NPC and item IDs. In particular, the
-- scaled raid items are also listed on ordinary starting-zone creatures.
-- Keep their live namesakes, including the original Hogger and raid gear.
local betaNPCs = {
    [278256]=true, -- Super Hogger
    [278677]=true, [278779]=true, [278857]=true, -- Kazzak, Azuregos, Thunderaan
    [278863]=true, -- starter zone Infernal
}
local betaItems = {
    [288358]=true, -- Super Hogger's Gnoll Greataxe
    [289292]=true, [289294]=true, [289295]=true, [289296]=true, [289297]=true,
    [289302]=true, [289303]=true, -- scaled special weapons, including Rhok'delar
    [289321]=true, [289329]=true, [289330]=true, [289334]=true, -- event consumables
}

function Loot.BetaItem(id)
    return betaItems[id] or (id >= 288823 and id <= 288894) -- Tier 1 copies
        or (id >= 288896 and id <= 288898) -- potions
        or (id >= 288900 and id <= 288931 and id ~= 288912) -- Molten Core copies
        or (id >= 289081 and id <= 289088 and id ~= 289085) -- elixirs and scrolls
end

function Loot.BetaSource(kind, id)
    return kind == 1 and betaNPCs[id]
end

-- The five egg objects share the same holiday wardrobe and candy.
function Loot.Egg(kind, id)
    return kind == 2 and id >= 113768 and id <= 113772
end

-- Vanilla holiday clothes have item levels despite offering no combat stats.
local outfits = {
    [6833]=true, [6834]=true, [6835]=true, -- tuxedo shirt, jacket and pants
    [7809]=true, [19028]=true, -- Easter Dress and Elegant Dress
}

function Loot.GearItem(id)
    return not outfits[id] and not Loot.BetaItem(id)
end

function Loot.HolidayOutfit(id)
    return outfits[id]
end

-- The holiday moves each year. Read the realm's current day without opening
-- the calendar, changing the viewed month, or changing any calendar filters.
local names = {
    Noblegarden=true, Nobelgarten=true, Jardinova=true, ["Jardín Noble"]=true,
    ["Le Jardin des nobles"]=true, ["귀족의 정원"]=true, ["Сад чудес"]=true,
    ["复活节"]=true, ["貴族花園"]=true,
}

local function Minute(t)
    return (((t.year * 12 + t.month) * 32 + t.monthDay) * 24 + (t.hour or 0)) * 60 + (t.minute or 0)
end

local function CheckCalendar(calendar, clock)
    local today = clock.GetCurrentCalendarTime()
    local base = calendar.GetMonthInfo()
    local offset = (today.year - base.year) * 12 + today.month - base.month
    local now = Minute(today)
    for i = 1, calendar.GetNumDayEvents(offset, today.monthDay) do
        local event = calendar.GetHolidayInfo(offset, today.monthDay, i)
        if event and names[event.name] and (not event.startTime or Minute(event.startTime) <= now)
            and (not event.endTime or now < Minute(event.endTime)) then return true end
    end
end

function Loot.NoblegardenActive()
    if not (_G.C_Calendar and _G.C_DateAndTime) then return false end
    local ok, active = pcall(CheckCalendar, _G.C_Calendar, _G.C_DateAndTime)
    return ok and active == true
end
