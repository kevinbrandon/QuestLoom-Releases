local _, addon = ...
local router = addon.Router
local Trainer = {WorldMarker = {fallback = "Interface\\Icons\\INV_Misc_Book_09"}}
addon.TrainerRoute = Trainer
local skippedLevel

local function EvenLevel()
    local level = UnitLevel and UnitLevel("player")
    if issecretvalue and issecretvalue(level) then return end
    if type(level) == "number" and level > 0 and level % 2 == 0 then return level end
end

local function Specialty()
    if not UnitClass then return end
    local name, token = UnitClass("player")
    if issecretvalue and (issecretvalue(name) or issecretvalue(token)) then return end
    local class = token or name
    if type(class) == "string" and class ~= "" then return class:lower() .. " trainer" end
end

function Trainer.Visit(db)
    local level = EvenLevel()
    if not level or db.lastClassTrainerLevel == level or not UnitGUID then return end
    local guid = UnitGUID("npc")
    if issecretvalue and issecretvalue(guid) or not guid then return end
    local locations = addon.QuestieLocations
    local key = locations.GiverKey(guid)
    local id = key and key:match("^1:(%d+)$")
    local title = id and locations.CreatureSpecialty(tonumber(id))
    if type(title) == "string" and title:lower() == Specialty() then
        db.lastClassTrainerLevel = level
        return true
    end
end

function Trainer.Skip(stop)
    skippedLevel = stop and stop.trainerLevel
end

function Trainer.Insert(route, start, db, project, ready)
    if not db.options.classTrainerRouting then return end
    local level = EvenLevel()
    if not level or skippedLevel == level or db.lastClassTrainerLevel == level then return end
    local title = Specialty()
    if not title then return end

    local locations = addon.QuestieLocations
    -- Look only in the current region and zones already on the itinerary.
    local maps = {[start.mapID] = true}
    maps[locations.RegionMap(start.mapID) or start.mapID] = true
    for _, stop in ipairs(route) do
        if stop.mapID then maps[stop.mapID] = true end
    end
    local sites = locations.GetTownService("TRAINER", maps, ready)
    if not sites or not sites[1] then return end
    local first = router.PersonalStopStart(route, start)
    local best, index, choice, trainer
    for _, site in ipairs(sites) do
        if site.specialty and site.specialty:lower() == title and site.name and site.npcID then
            local point = project(site.mapID, site.x, site.y)
            if point.mapID == start.mapID or point.worldX and start.worldX and point.continentID == start.continentID then
                local cost, slot = router.PersonalStopCost(route, start, point, first, router.Distance)
                if not best or cost < best then best, index, choice, trainer = cost, slot, point, site end
            end
        end
    end
    if not choice then return end
    local info = C_Map.GetMapInfo(choice.mapID)
    choice.kind, choice.npcID, choice.trainerLevel = "trainer", trainer.npcID, level
    choice.label, choice.title, choice.mapName = trainer.name, trainer.name, info and info.name or ("Map " .. choice.mapID)
    choice.detail = trainer.specialty .. " · Check level " .. level .. " skills"
    choice.questIDs, choice.questNames = {}, {trainer.name}
    choice.turnInCount, choice.pickupCount, choice.possiblePickupCount = 0, 0, 0
    table.insert(route, index, choice)
end
