local _, addon = ...
local Capture, W = {}, addon.GuildWire
addon.GuildCapture = Capture
local manifest, reader = addon.GuildManifest.latest, addon.GuildBuildReader
local EMPTY = {}
local function Sorted(set)
    local list = {}
    for id,present in pairs(set) do if present then list[#list+1] = id end end
    table.sort(list)
    return list
end
local function Stamp(t)
    return string.char(math.floor(t/16777216),math.floor(t/65536)%256,math.floor(t/256)%256,t%256)
end
local function GearPage(scan)
    local codes,metadata = {},{string.char(scan.combo,scan.active)}
    for group=1,2 do
        local build = scan.builds[group]
        metadata[group+1] = string.char(build and build.level or 0,build and build.tree or 0)..Stamp(build and build.at or 0)
        for i=1,17 do codes[#codes+1] = build and build.codes[i] or 63 end
    end
    return table.concat(metadata)..W.Gear(codes)
end
Capture.GearPage = GearPage

local function Put(scan,section,raw,at,page,pages)
    if not at or not raw or #raw == 0 or #raw > 3200 then return end
    local list = scan.sections[section] or {}
    scan.sections[section] = list
    list[page or 1] = { raw=raw,at=at,pages=pages or 1 }
end

-- Validate each saved personal page once. A damaged scan must not break login
-- or hide neighboring inventory and profession observations.
local checked = setmetatable({}, {__mode="k"})
local function SavedPage(name,i,p,now)
    assert(type(i)=="number" and i%1==0 and i>=1 and i<=p.pages and p.pages<=65535)
    assert(p.pages%1==0 and p.at>0 and p.at<=now+120 and p.at%1==0)
    assert(type(p.raw)=="string" and #p.raw<=3200)
    local payload=W.Encode(p.raw)
    return W.Validate({section=name,page=i,payload=payload,digest=W.Hash(payload),observedAt=p.at})
end
function Capture.Saved(record,now)
    local scan=record.guildScan
    if type(scan)~="table" or scan.dictionary~=W.dictionary or type(scan.sections)~="table" then return end
    if checked[scan] then return scan end
    checked[scan]=true
    scan.builds={}
    for name,pages in pairs(scan.sections) do
        if type(pages)~="table" or not W.sections[name] then scan.sections[name]=nil
        else
            for i,p in pairs(pages) do
                local ok,value=pcall(SavedPage,name,i,p,now)
                if not ok then pages[i]=nil
                elseif name=="gear" and value.combo==scan.combo then
                    for group,b in pairs(value.builds) do
                        scan.builds[group]={at=b.observedAt,level=b.level,tree=b.tree,codes=b.gear}
                    end
                end
            end
        end
    end
    return scan
end

local function Build(scan,identity,now)
    local ok, group = pcall(reader.Group)
    scan.active = ok and group or 0
    local slot = scan.active == 0 and 1 or scan.active
    local class = manifest.combos[identity.combo].classID
    if scan.active == 0 or scan.unknownGroup then
        scan.builds,scan.sections.ranks,scan.sections.talents,scan.sections.exact = {},nil,nil,nil
    end
    scan.unknownGroup = scan.active == 0
    for _,name in ipairs({"ranks","talents","exact"}) do
        if scan.sections[name] then scan.sections[name][slot] = nil end
    end
    local totals,reason = addon.GuildServices.Talents()
    local valid, ranks, counted = pcall(function() return W.Ranks(class,reader.Talents(class)) end)
    if valid and (not reason or not reason:find("Apply")) then
        if reason or table.concat(totals,",") == "0,0,0" then totals,reason = counted,nil end
        if table.concat(totals,",") == table.concat(counted,",") then
            Put(scan,"ranks",string.char(class,slot)..ranks,now,slot,2)
        end
    end
    if not reason then
        Put(scan,"talents",table.concat({slot,scan.active,unpack(totals)},","),now,slot,2)
        for i=1,3 do
            if totals[i] > 0 and (identity.tree == 0 or totals[i] > totals[identity.tree]) then identity.tree = i end
        end
    end
    local equipment = addon.GuildGear.Equipment(identity,manifest,true,true)
    local codes,links = {},{slot}
    for i,row in ipairs(equipment.rows) do
        codes[i] = row.code
        links[i+1] = row.state == "Empty" and "-" or row.link and row.link:match("(item:%d+[:%d%-]*)") or "?"
    end
    scan.builds[slot] = { at=now,level=identity.level,tree=identity.tree,codes=codes }
    for i,old in pairs(scan.builds) do
        if now-old.at>=90*W.day then scan.builds[i]=nil end
    end
    Put(scan,"gear",GearPage(scan),now)
    Put(scan,"exact",table.concat(links,","),now,slot,2)
end

local function IDPages(scan,section,batches)
    local pages = {}
    for _,batch in ipairs(batches) do
        for i=1,#batch.ids,512 do
            local ids = {}
            for j=i,math.min(i+511,#batch.ids) do ids[#ids+1] = batch.ids[j] end
            pages[#pages+1] = { raw=(batch.prefix or "")..W.IDs(ids),at=batch.at }
        end
    end
    scan.sections[section] = nil
    for i,p in ipairs(pages) do Put(scan,section,p.raw,p.at,i,#pages) end
end

-- Bag changes only affect the fixed-length consumable prefix. Reuse the
-- skill-up list until the profession scan changes and skip unchanged updates.
function Capture.Supplies(scan, record, now, level, bagsOnly)
    local craft = addon.GuildCrafting
    if not craft or not craft.SupplyNeeds then return end
    local old = scan.sections.supplies and scan.sections.supplies[1]
    local raw = craft.SupplyNeeds(record, now, level, manifest.combos[scan.combo].classID)
    if bagsOnly and old then
        raw = raw .. old.raw:sub(manifest.supplyCount + 1)
    else
        local materials, codes = craft.SkillMaterials(record), manifest.professionIndex
        local fields = { raw }
        for _, id in ipairs(Sorted(materials)) do
            local code = codes[materials[id]]
            if code then
                fields[#fields+1], fields[#fields+2] = id, code
                if #fields >= 441 then break end
            end
        end
        raw = table.concat(fields, ",")
    end
    if old and old.raw == raw and now - old.at < 3600 then return end
    Put(scan, "supplies", raw, now)
    return true
end

function Capture.Update(scope,member,settings,now,dirty)
    local record = addon.CharacterStorage.Current()
    if not record or not member or not now then return end
    local id = addon.GuildProfile.Identity(member)
    if not manifest.combos[id.combo] or id.level < 1 or id.level > 60 then return end
    local scan = Capture.Saved(record,now)
    if type(scan) ~= "table" or scan.dictionary ~= W.dictionary or scan.scope ~= scope or scan.combo ~= id.combo then
        scan = { scope=scope,dictionary=W.dictionary,combo=id.combo,builds={},sections={} }
        checked[scan] = true
        record.guildScan = scan
        dirty = { all=true }
    end
    local all = dirty.all
    if all or dirty.gear then Build(scan,id,now) end
    if all or dirty.zone then
        Put(scan,"basic",id.combo..","..id.level,now)
        local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        if (not issecretvalue or not issecretvalue(map)) and type(map) == "number" then Put(scan,"zone",tostring(map),now) end
    end
    if all or dirty.professions then
        local skills,batches = {},{}
        scan.sections.professions = nil
        for i,skillID in ipairs(manifest.professions) do
            local skill = record.professions and record.professions[skillID]
            if skill and skill.rank then
                skills[#skills+1],skills[#skills+2] = i,skill.rank
                local learned = {}
                for spell,recipe in pairs(skill.recipes or EMPTY) do
                    if recipe.learned and type(spell) == "number" then learned[spell] = true end
                end
                if skill.recipePageScan and skill.recipePageScan.at and skill.recipePageScan.learned then
                    batches[#batches+1] = { prefix=skillID..":",ids=Sorted(skill.recipePageScan.learned),at=skill.recipePageScan.at }
                elseif skill.scannedAt then
                    batches[#batches+1] = { prefix=skillID..":",ids=Sorted(learned),at=skill.scannedAt }
                end
            end
        end
        Put(scan,"professions",table.concat(skills,","),now)
        IDPages(scan,"recipes",batches)
    end
    if all or dirty.quests then
        local completed,goals = {},{}
        for q,entry in pairs(addon.GuildQuestHistory.Records()) do if entry.completed then completed[q] = true end end
        local previous=scan.sections.history
        IDPages(scan,"history",{{ ids=Sorted(completed),at=now }})
        for page,old in pairs(previous or EMPTY) do
            local current=scan.sections.history and scan.sections.history[page]
            if current and current.raw==old.raw and now-old.at<W.day then current.at=old.at end
        end
        for _,goal in ipairs(addon.GuildFinder.PrivateQuestGoals()) do
            goals[#goals+1],goals[#goals+2],goals[#goals+3] = goal.id,goal.stage == "t" and 1 or 0,goal.mask or 0
        end
        local raw=table.concat(goals,",")
        local prior=scan.sections.active and scan.sections.active[1]
        if not prior or prior.raw~=raw or now-prior.at>=3600 then
            scan.sections.active = nil
            Put(scan,"active",raw,now)
        end
    end
    if all or dirty.progress or dirty.professions then
        local ok, raw, at = pcall(W.Progress,record,now)
        scan.sections.progress = nil
        if ok then Put(scan,"progress",raw,at) end
    end
    if all or dirty.professions or dirty.supplies then Capture.Supplies(scan, record, now, id.level) end
    if all or dirty.training then
        local raw = addon.TrainerRoute and addon.TrainerRoute.Shared()
        scan.sections.training = nil
        if raw and pcall(W.Parse,"training",raw) then Put(scan,"training",raw,now) end
    end
    if all or dirty.outfit then
        scan.sections.outfit = nil
        local outfit = settings.outfit
        if type(outfit) == "table" and W.Outfit(outfit.raw) and type(outfit.at) == "number"
            and outfit.at > 0 and outfit.at <= now and outfit.at%1 == 0 then
            Put(scan,"outfit",outfit.raw,outfit.at)
        end
    end
    if all or dirty.settings then
        Put(scan,"roles",(settings.planFlags or 0)..","..((settings.willingSwitch and 64 or 0)+(settings.willingHelp and 32 or 0)),now)
        IDPages(scan,"pins",{{ids=Sorted(settings.questPins or EMPTY),at=now}})
        local requests = { settings.materialPriority or 1 }
        for _,request in ipairs(settings.materialRequests or EMPTY) do
            local index = request.item
            if index and not request.fulfilled then requests[#requests+1],requests[#requests+2] = index,request.quantity end
        end
        scan.sections.materials = nil
        if #requests > 1 then Put(scan,"materials",table.concat(requests,","),settings.requestsAt) end
        local standings = addon.GuildServices.Standings(addon.GuildServices.Reputation())
        if standings then
            local mask = 0
            for i,faction in ipairs(manifest.factions) do
                if settings.reputationTargets and settings.reputationTargets[faction] then mask = mask+2^(8-i) end
            end
            Put(scan,"reputation",mask..","..table.concat(standings,","),now)
        end
    end
    return scan
end

function Capture.View(sections,source,now,days)
    local p = { revision=manifest.revision, combo=0, flags=0, zone=0, gear={}, talents={63,63,63}, tree=0, blocks={},
        builds={}, professions={}, observedAt=0, times={}, trees={}, ranks={}, exact={}, source=source.trust,
        publisher=source.publisher, origin=source.origin, unverified=source.trust=="Hint" }
    if p.unverified then p.source = "Via guildmate · unverified"
    else p.ownerKey = source.publisher end
    for section,list in pairs(sections) do
        local first = list[1]
        if not first and (section=="history" or section=="pins" or section=="recipes") then p.incomplete=true end
        for i,r in pairs(list) do
            local independent = section == "talents" or section == "ranks" or section == "exact"
            if independent or first and first.revision == r.revision and first.pages == r.pages and r.epoch == first.epoch then
                local value = W.Validate(r)
                p.observedAt = math.max(p.observedAt,r.observedAt)
                p.times[section] = math.min(p.times[section] or r.observedAt,r.observedAt)
                if section == "basic" then p.combo,p.level = value[1],value[2]
                elseif section == "zone" then p.mapID = value[1]
                elseif section == "gear" then
                    p.builds,p.active = value.builds,value.active
                    for group,build in pairs(p.builds) do
                        if days and now-build.observedAt >= days*W.day then p.builds[group]=nil
                        elseif now-build.observedAt >= 7*W.day then build.stale = true end
                    end
                elseif section == "talents" then
                    p.trees[i] = {value[3],value[4],value[5]}
                    if not p.talentAt or r.observedAt > p.talentAt then
                        p.talentActive,p.talentAt = value[2],r.observedAt
                    end
                elseif section == "ranks" then p.ranks[i] = value
                elseif section == "progress" and not p.unverified then p.progress = value
                elseif section == "supplies" and not p.unverified then p.supplies = value
                elseif section == "training" then p.training = value
                elseif section == "outfit" then p.outfit = value
                elseif section == "exact" then p.exact[i] = { at=r.observedAt,value=value }
                elseif section == "professions" then
                    for j=1,#value,2 do p.professions[#p.professions+1] = {id=value[j],skill=value[j+1]} end
                elseif section == "roles" then p.flags,p.blocks.C = value[1],{flags=value[2]}
                elseif section == "history" then
                    p.coverage = p.coverage or { order={},facts={} }
                    for _,q in ipairs(value) do
                        p.coverage.order[#p.coverage.order+1],p.coverage.facts[q] = q,true
                    end
                elseif section == "pins" then
                    p.blocks.F = p.blocks.F or {quests={}}
                    for _,id in ipairs(value) do table.insert(p.blocks.F.quests,id) end
                elseif section == "recipes" then
                    p.recipes,p.recipeTimes = p.recipes or {},p.recipeTimes or {}
                    for _,spell in ipairs(value.ids) do p.recipes[spell],p.recipeTimes[spell] = value.skill,r.observedAt end
                elseif section == "active" then
                    p.goals = {}
                    for j=1,#value,3 do p.goals[#p.goals+1] = { id=value[j],stage=value[j+1]==1 and "t" or "o",mask=value[j+2] } end
                elseif section == "reputation" then p.blocks.D = { pursuit=value[1],standings={unpack(value,2)} }
                elseif section == "materials" then
                    local requests = {}
                    for j=2,#value,2 do requests[#requests+1] = {item=value[j],quantity=value[j+1]} end
                    p.blocks.E = {priority=value[1],requests=requests}
                end
            else p.incomplete = true end
        end
        if first and first.pages > 1 and (section == "history" or section == "recipes" or section == "pins") and addon.GuildCache.Count(list) < first.pages then p.incomplete = true end
    end
    for i,tree in pairs(p.ranks) do
        local combo = manifest.combos[p.combo]
        if combo and tree.class~=combo.classID then p.ranks[i]=nil p.incomplete=true end
    end
    local slot = p.active or p.talentActive or 1
    if slot == 0 then slot = 1 end
    local b = p.builds[slot]
    if b then p.gear,p.tree,p.combo,p.level = b.gear,b.tree,b.combo,b.level end
    p.talents = p.trees[slot] or p.talents
    if p.unverified then p.flags,p.blocks,p.ownerKey = 0,{},nil end
    return p
end
