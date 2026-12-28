local _, addon = ...
local router = addon.Router
local Trainer = {WorldMarker = {fallback = "Interface\\Icons\\INV_Misc_Book_09"}}
addon.TrainerRoute = Trainer
local pets = addon.CompanionTraining
local skipped, active, shared = {}, nil, nil
local labels = {class="Class trainer", pet="Pet trainer", demon="Demon trainer"}

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

local function Player()
    if not UnitClass or not UnitLevel then return end
    local name, token = UnitClass("player")
    local level = Read(UnitLevel("player"))
    local class = Read(token) or Read(name)
    if type(level) ~= "number" or level < 1 or type(class) ~= "string" then return end
    return level, class:lower() .. " trainer", class == "HUNTER" and "pet" or class == "WARLOCK" and "demon" or nil
end

function Trainer.CompanionKind(title)
    if type(title) ~= "string" then return end
    title = title:lower()
    if title == "pet trainer" then return "pet" end
    if title == "demon trainer" or title == "demon master" then return "demon" end
end

local function Match(title, specialty, companion)
    if type(title) == "string" and title:lower() == specialty then return "class" end
    if companion and Trainer.CompanionKind(title) == companion then return companion end
end

-- Build once per service collection, before grouping nearby trainers.
function Trainer.MapFilter()
    local _, specialty, companion = Player()
    local current = addon.CharacterStorage.Current()
    local skills = current and current.professions
    return function(title)
        if type(title) ~= "string" then return false end
        if Match(title, specialty, companion) then return true end
        local skill = skills and skills[addon.ProfessionKnowledge.TrainerSkill(title)]
        return skill and (skill.rank or 0) > 0
    end
end

-- A filtered or partially loaded list cannot prove that a purchase was made.
local function Services(level, kind)
    if not _G.GetNumTrainerServices or not _G.GetTrainerServiceInfo then return end
    local count = Read(_G.GetNumTrainerServices())
    if not count then return end
    if _G.GetTrainerServiceTypeFilter then
        local visible = Read(_G.GetTrainerServiceTypeFilter("available"))
        if not visible or visible == 0 then return end
    end
    local list = {}
    for i=1,count do
        local name, rank, state, fourth, fifth = _G.GetTrainerServiceInfo(i)
        if not Read(name) or issecretvalue and (issecretvalue(state) or issecretvalue(rank)) then return end
        -- Forever puts the service state second and the rank fifth.
        local required = Read(fifth)
        if rank == "available" or rank == "unavailable" or rank == "used" or rank == "header" then
            rank, state, required = required, rank, Read(fourth)
        elseif _G.GetTrainerServiceLevelReq then
            required = Read(_G.GetTrainerServiceLevelReq(i))
        end
        if state == "header" and not Read(fourth) then return end
        if not state then return end
        local future = state == "unavailable" and type(required) == "number" and required > level
        if state == "available" or future then
            local cost = _G.GetTrainerServiceCost and Read(_G.GetTrainerServiceCost(i))
            local tip = kind == "pet" and C_TooltipInfo and C_TooltipInfo.GetTrainerService
                and Read(C_TooltipInfo.GetTrainerService(i))
            local id = tip and Enum and Enum.TooltipDataType and Read(tip.type) == Enum.TooltipDataType.Spell and Read(tip.id)
            list[#list+1] = {name=name .. (rank and rank ~= "" and " "..rank or ""), cost=cost, id=id or nil,
                level=future and required or level, check=future or nil}
        end
    end
    return list
end

function Trainer.Visit(db, merchant)
    local level, specialty, companion = Player()
    if not level or not UnitGUID then return end
    local guid = Read(UnitGUID("npc"))
    if not guid then return end
    local locations = addon.QuestieLocations
    local key = locations.GiverKey(guid)
    local id = key and tonumber(key:match("^1:(%d+)$"))
    local kind = id and Match(locations.CreatureSpecialty(id), specialty, companion)
    if not kind then return end
    if merchant then
        if kind == "demon" then return pets.Books(db, id, level) end
        return
    end
    local list = Services(level, kind)
    local prior = db.trainerSkills and db.trainerSkills[kind]
    if not list then
        if not prior and kind == "class" and not _G.GetTrainerServiceInfo then
            db.lastClassTrainerLevel = level
            return true
        end
        return
    end
    if prior and prior.level == level and #prior.list == #list then
        local same = true
        for i,offer in ipairs(list) do
            local old = prior.list[i]
            if old.name ~= offer.name or old.cost ~= offer.cost or old.id ~= offer.id
                or old.level ~= offer.level or old.check ~= offer.check then same = false break end
        end
        if same then return end
    end
    db.trainerSkills = db.trainerSkills or {}
    db.trainerSkills[kind] = {level=level, list=list}
    if kind == "class" then db.lastClassTrainerLevel = level end
    return true
end

local function Pending(db, kind, level, pet)
    if kind == "demon" and pet then
        local books, seen = pets.Pending(db, pet, level)
        if books then return books, seen end
    end
    local scan = db.trainerSkills and db.trainerSkills[kind]
    local list = {}
    if scan then
        for _, offer in ipairs(scan.list) do
            if offer.level <= level then list[#list+1] = offer end
        end
    end
    return list, scan and scan.level or kind == "class" and db.lastClassTrainerLevel or nil
end

local function Cost(list)
    local total = 0
    for _, offer in ipairs(list) do
        if not offer.cost then return end
        total = total + offer.cost
    end
    return total
end

function Trainer.Shared() return shared end

function Trainer.UpdatePet(db)
    local level, _, kind = Player()
    if not kind then return end
    active = pets.Active(kind)
    local raw
    if active then
        local list, seen = Pending(db, kind, level, active)
        local fields = {kind=="pet" and 3 or 9, active.id, active.level, active.points or -10000,
            seen and #list or -1, seen and Cost(list) or -1, #active.spells}
        for _, id in ipairs(active.spells) do fields[#fields+1] = id end
        for _, offer in ipairs(list) do
            if offer.id and #fields < 39+#active.spells then fields[#fields+1] = offer.id end
        end
        raw = table.concat(fields,",")
    end
    if raw ~= shared then
        shared = raw
        if addon.GuildExchange then addon.GuildExchange.Mark("training") end
        return true
    end
end

function Trainer.Skip(stop)
    if not stop then skipped = {}
    else skipped[stop.trainerKind or "class"] = stop.trainerLevel end
end

local function InsertOne(route, start, project, sites, specialty, level, kind, list)
    local first = router.PersonalStopStart(route, start)
    local best, index, choice, trainer, coverage
    local sellers = {}
    for _, offer in ipairs(list) do
        if offer.npc then sellers[offer.npc] = (sellers[offer.npc] or 0) + 1 end
    end
    for _, site in ipairs(sites) do
        if Match(site.specialty, specialty, kind) == kind and site.name and site.npcID
            and (not start.inRegion or start.inRegion(site)) then
            local point = project(site.mapID, site.x, site.y)
            if point.mapID == start.mapID or point.worldX and start.worldX and point.continentID == start.continentID then
                local cost, slot = router.PersonalStopCost(route, start, point, first, router.Distance)
                local known = sellers[site.npcID] or 0
                if not best or known > coverage or known == coverage and cost < best then
                    best, index, choice, trainer, coverage = cost, slot, point, site, known
                end
            end
        end
    end
    if not choice then return end
    local info = C_Map.GetMapInfo(choice.mapID)
    choice.kind, choice.npcID, choice.trainerLevel = "trainer", trainer.npcID, level
    choice.label, choice.title, choice.mapName = trainer.name, trainer.name, info and info.name or ("Map " .. choice.mapID)
    choice.trainerKind, choice.trainerLabel = kind, labels[kind]
    local text = "Check level " .. level .. " skills"
    if #list > 0 then
        local cost = Cost(list)
        local noun = kind == "demon" and "grimoire" or "skill"
        text = #list .. " " .. noun .. (#list == 1 and "" or "s") .. " to check"
        if cost and cost > 0 then text = text .. " · " .. (_G.GetCoinTextureString and _G.GetCoinTextureString(cost) or cost.."c") end
        choice.training = list
    end
    choice.detail = trainer.specialty .. " · " .. text
    choice.questIDs, choice.questNames = {}, {trainer.name}
    choice.turnInCount, choice.pickupCount, choice.possiblePickupCount = 0, 0, 0
    table.insert(route, index, choice)
end

function Trainer.Insert(route, start, db, project, ready)
    if not db.options.classTrainerRouting then return end
    local level, specialty, companion = Player()
    if not level then return end
    local sites
    local function Consider(kind)
        if skipped[kind] == level then return end
        local list, seen = Pending(db, kind, level, active)
        if #list == 0 and (seen == level or level % 2 ~= 0) then return end
        if not sites then
            local locations = addon.QuestieLocations
            local maps = {[start.mapID] = true}
            maps[locations.RegionMap(start.mapID) or start.mapID] = true
            for _, stop in ipairs(route) do
                if stop.mapID then maps[stop.mapID] = true end
            end
            sites = locations.GetTownService("TRAINER", maps, ready) or {}
        end
        if sites[1] then InsertOne(route, start, project, sites, specialty, level, kind, list) end
    end
    Consider("class")
    if companion and active and (companion ~= "pet" or level >= 10) then Consider(companion) end
end

local queued, merchant
function Trainer.Event(db, event, unit, changed)
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" or event == "TRAINER_SERVICE_INFO_NAME_UPDATE" then
        if Trainer.Visit(db) then
            Trainer.UpdatePet(db)
            if changed then changed("rank") end
        end
        return true
    end
    if event == "MERCHANT_CLOSED" then merchant = nil return true end
    if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        local _, _, kind = Player()
        merchant = kind == "demon" and UnitGUID and Read(UnitGUID("npc"))
        if merchant and Trainer.Visit(db, true) and Trainer.UpdatePet(db) and changed then changed("rank") end
        return event == "MERCHANT_UPDATE"
    end
    local petEvent = event == "UNIT_PET" or event == "PET_BAR_UPDATE" or event == "PET_TRAINING_POINTS"
        or event == "UNIT_LEVEL"
    if event == "UNIT_LEVEL" and Read(unit) ~= "pet" then return true end
    if event == "UNIT_PET" and Read(unit) ~= "player" then return true end
    if event == "PLAYER_ENTERING_WORLD" then
        Trainer.UpdatePet(db)
    elseif petEvent or event == "PLAYER_LEVEL_UP" or event == "SPELLS_CHANGED"
        or event == "BAG_UPDATE_DELAYED" or merchant and event == "ITEM_DATA_LOAD_RESULT" then
        local _, _, kind = Player()
        if kind and not queued then
            queued = true
            C_Timer.After(.2, function()
                queued = nil
                if merchant and merchant == Read(UnitGUID("npc")) then Trainer.Visit(db, true) end
                if Trainer.UpdatePet(db) and changed then changed("rank") end
            end)
        end
    end
    return petEvent
end
