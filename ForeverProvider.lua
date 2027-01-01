-- Read-only adapter for https://github.com/foreverfraddons/forever-db (schema 1).
-- Use the documented compact indexes for enumeration: GetNPC/GetSources also
-- copy unrelated tables, which gets expensive in the sliced world scans.
local _, addon = ...
local Provider, empty = {}, {}
addon.ForeverProvider = Provider
local defaults = {
    classKeys={WARRIOR=1,PALADIN=2,HUNTER=4,ROGUE=8,PRIEST=16,DEATH_KNIGHT=32,SHAMAN=64,MAGE=128,WARLOCK=256,MONK=512,DRUID=1024},
    raceMaskById={[95]=2^32,[96]=2^33},
    questFlags={DAILY=4096,WEEKLY=32768,MONTHLY=65536,RAID=64}, specialFlags={REPEATABLE=1},
    npcFlags={VENDOR=4,FLIGHT_MASTER=8,TRAINER=16,INNKEEPER=128,BANKER=256,AUCTIONEER=4096,REPAIR=16384},
    sortKeys={WARRIOR=-81,PALADIN=-141,HUNTER=-261,ROGUE=-162,PRIEST=-262,SHAMAN=-82,MAGE=-161,WARLOCK=-61,
        DRUID=-263,MONK=-1004,CAMPING=-666,FIRST_AID=-324,COOKING=-304,TAILORING=-264,ENGINEERING=-201,
        LEATHERWORKING=-182,ALCHEMY=-181,BLACKSMITHING=-121,FISHING=-101,HERBALISM=-24},
    professionKeys={FIRST_AID=129,COOKING=185,TAILORING=197,ENGINEERING=202,LEATHERWORKING=165,ALCHEMY=171,
        BLACKSMITHING=164,FISHING=356,HERBALISM=182},
}
for i=1,32 do defaults.raceMaskById[i]=2^(i-1) end
local services = {v="VENDOR",r="REPAIR",i="INNKEEPER",t="TRAINER",b="BANKER",a="AUCTIONEER",f="FLIGHT_MASTER"}

local function Read(old, field, id)
    if old[field] then return old[field](id) end
end

local function Entity(rows, old, columns, excluded)
    local entity, ids = {}, nil
    function entity.GetAllIds()
        if ids then return ids end
        ids = {}
        for id in pairs(rows) do
            if not excluded or not excluded[id] then ids[#ids+1] = id end
        end
        if old.GetAllIds then
            for _, id in ipairs(old.GetAllIds()) do
                if not rows[id] and not (excluded and excluded[id]) then ids[#ids+1] = id end
            end
        end
        return ids
    end
    for field, column in pairs(columns) do
        entity[field] = function(id)
            return (rows[id] and rows[id][column]) or Read(old, field, id)
        end
    end
    return setmetatable(entity, {__index=old})
end

-- World-only records use server X/Y yards. Let the client resolve overlaps
-- (city/zone, coastline, etc.) instead of choosing a map by rectangle alone.
local function Project(world,x,y)
    local vector = CreateVector2D(x,y)
    local map, pos = C_Map.GetMapPosFromWorldPos(world,vector)
    -- Without an override WoW can return the parent continent. Resolve the
    -- child under that point, then project the same vector onto that child.
    for _=1,3 do
        if issecretvalue and (issecretvalue(map) or issecretvalue(pos)) then return end
        if type(map) ~= "number" or map<=0 or not pos or not pos.GetXY then return end
        local u,v = pos:GetXY()
        if issecretvalue and (issecretvalue(u) or issecretvalue(v)) then return end
        if type(u)~="number" or type(v)~="number" or not (u>=0 and u<=1 and v>=0 and v<=1 and u+v>0) then return end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        if issecretvalue and (issecretvalue(info) or info and issecretvalue(info.mapType)) then return end
        if not info or not info.mapType or info.mapType>=3 then return map,u*100,v*100 end
        local child = C_Map.GetMapInfoAtPosition and C_Map.GetMapInfoAtPosition(map,u,v)
        if issecretvalue and (issecretvalue(child) or child and issecretvalue(child.mapID)) then return end
        if not child or not child.mapID or child.mapID==map then return end
        map,pos = C_Map.GetMapPosFromWorldPos(world,vector,child.mapID)
    end
end

local function WorldSpots(groups, maps, result, areas, bounds)
    if not groups or not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return end
    for _, points in ipairs(groups) do
        local world = points[1]
        for i=2,#points-1,2 do
            local x,y = points[i],points[i+1]
            local near = not bounds
            if bounds then
                for _, box in ipairs(bounds) do
                    if world==box[2] and x>=box[8] and x<=box[11] and y>=box[9] and y<=box[12] then
                        near=true
                        break
                    end
                end
            end
            if near then
                local ok,map,u,v = pcall(Project,world,x,y)
                if ok and map then
                    if areas then
                        if areas[-map] then return true end
                    else
                        maps[-map] = map
                        local list = result[-map] or {}
                        list[#list+1], result[-map] = {u,v},list
                    end
                end
            end
        end
    end
end

-- ForeverDB 2026-12-29 includes a lone Dig Rat pin at Orgrimmar bank.
-- Its server spawns and the Dig Rat Stew quest marker are all at Bael Modan.
local function ValidMapSpots(key, map, coords)
    return not (key=="c3444" and map==1454 and #coords==2 and coords[1]==490 and coords[2]==690)
end

local function WithSpawns(db, maps, entity, old, prefix, instances)
    local spots, indoor = db.spm or empty, db.ind or empty
    local world = db.spw or empty
    local function Prepare(areas)
        local bounds = {}
        for _,box in pairs(db.umaa or empty) do
            if areas[-box[1]] and box[12] then bounds[#bounds+1] = box end
        end
        if #bounds>0 then return bounds end
        for area in pairs(areas) do if area<0 then return nil end end
        return false -- dungeon membership alone has no native map to project onto
    end
    local lastAreas, bounds
    local cache = setmetatable({}, {__mode="v"})
    -- A chest can have a few rounded map pins and many more server spawns.
    -- Only project the current treasure zone, once when its cache is built.
    local chestMap, chestBounds
    function entity.treasureSpawns(id, treasureMap)
        local key = prefix..id
        local source = spots[key]
        if chestMap ~= treasureMap then
            chestMap, chestBounds = treasureMap, Prepare({[-treasureMap]=true})
        end
        local result = {}
        WorldSpots(world[key],maps,result,nil,chestBounds)
        local positions = result[-treasureMap] or {}
        local projected = #positions
        local coords = source and source[treasureMap] or empty
        for i=1,#coords-1,2 do
            local u,v = coords[i]/10,coords[i+1]/10
            -- Map pins are rounded to 0.1 percent, world positions to a yard.
            local duplicate = false
            for j=1,projected do
                local point = positions[j]
                if math.abs(point[1]-u)<=.06 and math.abs(point[2]-v)<=.06 then
                    duplicate = true
                    break
                end
            end
            if not duplicate then positions[#positions+1] = {u,v} end
        end
        if #positions==0 then return Read(old,"spawns",id) end
        maps[-treasureMap] = treasureMap
        return {[-treasureMap]=positions}
    end
    function entity.spawns(id)
        local key = prefix..id
        local source = spots[key]
        if not source then
            if world[key] then
                if cache[id] then return cache[id] end
                local projected = {}
                WorldSpots(world[key],maps,projected)
                if next(projected) then cache[id]=projected return projected end
            end
            return Read(old,"spawns",id)
        end
        local result = {}
        for map, coords in pairs(source) do
            if ValidMapSpots(key,map,coords) then
                local positions = {}
                -- Negative keys are private to this adapter, never game map IDs.
                maps[-map], result[-map] = map, positions
                for i=1,#coords-1,2 do positions[#positions+1] = {coords[i]/10,coords[i+1]/10} end
            end
        end
        return result
    end
    function entity.inAreas(id, areas)
        local key = prefix..id
        for _, area in ipairs(indoor[key] or empty) do if areas[area] then return true end end
        for _, area in ipairs(instances[id] or empty) do if areas[area] then return true end end
        for map, coords in pairs(spots[key] or empty) do
            if areas[-map] and ValidMapSpots(key,map,coords) then return true end
        end
        if old.zoneID and areas[old.zoneID(id)] then return true end
        if not spots[key] and world[key] then
            if areas~=lastAreas then lastAreas,bounds=areas,Prepare(areas) end
            if bounds~=false and WorldSpots(world[key],maps,nil,areas,bounds) then return true end
        end
        if not spots[key] and old.spawns then
            for area in pairs(old.spawns(id) or empty) do if areas[area] then return true end end
        end
        return false
    end
end

local function Sources(rows, step, fallback)
    return function(id)
        local row = rows and rows[id]
        local others = fallback and fallback(id)
        if not row then return others end
        if step == 1 and not others then return row end
        local result, seen = {}, {}
        for i=1,#row,step do
            local source = row[i]
            if not seen[source] then result[#result+1], seen[source] = source, true end
        end
        for _, source in ipairs(others or empty) do
            if not seen[source] then result[#result+1], seen[source] = source, true end
        end
        return result
    end
end

local fields = {requiredRaces=1,requiredClasses=2,preQuestSingle=3,preQuestGroup=4,exclusiveTo=5,
    breadcrumbForQuestId=6,nextQuestInChain=7,zoneOrSort=11,questFlags=12,specialFlags=13,requiredSkill=14,
    parentQuest=17,requiredMinRep=19,breadcrumbs=20,requiredSourceItems=21}
local kinds = {c=1,o=2,i=3}
local function Givers(list, starter)
    if not list and not starter then return end
    local result = {}
    for _, code in ipairs(list or empty) do
        local kind, id = kinds[code:sub(1,1)], tonumber(code:sub(2))
        if kind and id then
            result[kind] = result[kind] or {}
            table.insert(result[kind], id)
        end
    end
    if starter then result[3] = {starter} end
    return result
end

local function Quests(db, old, dungeon)
    local excluded, extra, starters = {}, db.qx or empty, {}
    for id in pairs(db.qgone or empty) do excluded[id] = true end
    for id in pairs(db.qreplaced or empty) do excluded[id] = true end
    for item, id in pairs(db.start or empty) do starters[id] = item end
    local quest = Entity(db.quest, old, {name=1,questLevel=2,requiredLevel=3}, excluded)
    function quest.startedBy(id)
        if excluded[id] then return end
        return Givers(db.qg and db.qg[id], starters[id]) or Read(old,"startedBy",id)
    end
    function quest.finishedBy(id)
        return Givers(db.qe and db.qe[id]) or Read(old,"finishedBy",id)
    end
    function quest.guaranteedItems(id)
        local rewards = db.qrw and db.qrw[id]
        return rewards and rewards[4]
    end
    function quest.objectives(id)
        local row, other = extra[id], Read(old,"objectives",id)
        if not row or not (row[8] or row[9] or row[10]) then return other end
        local groups = {}
        for kind=1,3 do
            local entries = row[7+kind]
            if entries then
                local list = {}
                for _, target in ipairs(entries) do
                    local entry = {target}
                    for _, original in ipairs(other and other[kind] or empty) do
                        if original[1] == target then entry = original break end
                    end
                    list[#list+1] = entry
                end
                groups[kind] = list
            end
        end
        if other then groups[4],groups[5],groups[6] = other[4],other[5],other[6] end
        return groups
    end
    for field, index in pairs(fields) do
        quest[field] = function(id)
            local row = extra[id]
            if row then
                if field == "zoneOrSort" and not row[index] then return dungeon[id] or Read(old,field,id) end
                return row[index]
            end
            if field == "zoneOrSort" and dungeon[id] then return dungeon[id] end
            return Read(old,field,id)
        end
    end
    function quest.blocked(id)
        local flags = db.qflag and db.qflag[id] or ""
        local faction = UnitFactionGroup("player")
        return excluded[id] or flags:find("[uep]") or (flags:find("A") and faction ~= "Alliance")
            or (flags:find("H") and faction ~= "Horde") or (flags:find("c") and not quest.requiredClasses(id))
    end
    function quest.GetAll(id, requested)
        if excluded[id] then return end
        if not db.quest[id] then
            if old.GetAll then return old.GetAll(id,requested) end
            return
        end
        local result = {n=#requested}
        for i, field in ipairs(requested) do
            if quest[field] then result[i] = quest[field](id) end
        end
        return result
    end
    return quest
end

function Provider.Build(old, maps, dungeons)
    local api, db = _G.ForeverDBAPI, _G.ForeverDB
    if type(api) ~= "table" or api.VERSION ~= 1 or api.SCHEMA ~= 1 or type(db) ~= "table" then return end
    for _, key in ipairs({"quest","item","npc","obj","spm"}) do if type(db[key]) ~= "table" then return end end
    old = old or empty
    local enum = setmetatable({}, {__index=defaults})
    for key, value in pairs(old.Enum or empty) do enum[key] = value end
    local npc, obj, item = old.Npc or empty, old.Object or empty, old.Item or empty
    local result = {Support=old.Support or {Get=function() end},Enum=enum,bossItems={},
        Npc=Entity(db.npc,npc,{name=1,subName=2,minLevel=3,maxLevel=4,rank=5}),
        Object=Entity(db.obj,obj,{name=1}),Item=Entity(db.item,item,{name=1,requiredLevel=3,class=5,subClass=6})}
    for map in pairs(db.umap or empty) do maps[-map] = map end
    for _, area in pairs(db.umaa or empty) do
        if area[3] and area[3] > 0 and not maps[area[3]] then maps[area[3]] = area[1] end
    end
    local bosses, quests, instances = {}, {}, {}
    for area in pairs(dungeons or empty) do instances[area] = dungeons[area] end
    for area in pairs(db.dng or empty) do instances[area] = instances[area] or {} end
    result.dungeonEncounters = {}
    for instance, data in pairs(db.inst or empty) do
        result.dungeonEncounters[instance] = data.b
        local areas = data.a or empty
        for _, id in ipairs(data.q or empty) do quests[id] = areas[1] end
        for _, id in ipairs(data.r or empty) do bosses[id] = areas end
        for _, boss in ipairs(data.b or empty) do
            for _, id in ipairs(boss.n or empty) do
                bosses[id] = areas
                -- Encounter loot for multi-boss fights cannot be assigned to one corpse.
                if #boss.n == 1 then result.bossItems[id] = boss.i end
            end
        end
    end
    result.encounterNames = db.enc
    result.Quest = Quests(db, old.Quest or empty, quests)
    function result.neededChance(npcID,itemID)
        local samples = db.seenq and db.seenq["c"..npcID]
        local counts = samples and samples[itemID]
        if counts and counts[2]>=10 and counts[1]>0 and counts[1]<=counts[2] then
            return counts[1]/counts[2]
        end
    end
    WithSpawns(db,maps,result.Npc,npc,"c",bosses)
    WithSpawns(db,maps,result.Object,obj,"o",empty)
    function result.Npc.friendlyToFaction(id)
        return (db.nfac and db.nfac[id]) or Read(npc,"friendlyToFaction",id)
    end
    function result.Npc.eventIDs(id)
        return db.nevent and db.nevent[id]
    end
    function result.Npc.npcFlags(id)
        local letters = db.nsvc and db.nsvc[id]
        if not letters then return Read(npc,"npcFlags",id) end
        local mask = 0
        for letter, flag in pairs(services) do
            if letters:find(letter) then mask = mask + (enum.npcFlags[flag] or 0) end
        end
        return mask
    end
    local taught = {}
    for spell, recipe in pairs(db.recipe or empty) do
        for _, id in ipairs(recipe.i or empty) do taught[id] = spell end
    end
    function result.Item.teachesSpell(id) return taught[id] or Read(item,"teachesSpell",id) end
    result.Item.npcDrops = Sources(db.drop,2,item.npcDrops)
    result.Item.objectDrops = Sources(db.odrop,2,item.objectDrops)
    result.Item.vendors = Sources(db.vend,1,item.vendors)
    result.Item.questRewards = Sources(db.rew,1,item.questRewards)
    return result, maps, instances
end

-- Published estimates are independent of whether this player contributes.
function Provider.Respawn(id)
    local api,db = _G.ForeverDBAPI,_G.ForeverDB
    if type(api) ~= "table" or api.VERSION ~= 1 or api.SCHEMA ~= 1 or type(db) ~= "table" then return end
    local seconds = db.resp and db.resp["c"..id]
    if type(seconds) == "number" and seconds >= 10 and seconds <= 3600 then return seconds end
end

-- ForeverDB_Collector already owns the loot events, deduplication and relay.
-- Open its own prompt so it handles consent, including any existing opt-out.
local function Command(message)
    local handler = _G.SlashCmdList and _G.SlashCmdList.DBCOLLECTOR
    if type(handler) == "function" and pcall(handler, message) then return end
    print("QuestLoom · Use /dbc " .. message .. " in chat to manage ForeverDB.")
end

function Provider.CollectorMenu(parent)
    local menu = parent:CreateButton("ForeverDB contributions")
    local collector = _G.DBCollector
    if type(collector) ~= "table" or type(collector.Enabled) ~= "function" then
        menu:CreateTitle("ForeverDB Collector unavailable")
        menu:CreateTitle("Install or enable ForeverDB and its Collector.")
        return
    end
    local ok, enabled = pcall(collector.Enabled, collector)
    if ok and type(enabled) == "boolean" then
        menu:CreateTitle(enabled and "Recording enabled" or "Recording disabled")
    end
    menu:CreateButton("Review participation…", function() Command("ask") end)
    menu:CreateButton("Show contribution status", function() Command("") end)
    menu:CreateButton("Check installation", function() Command("check") end)
end
