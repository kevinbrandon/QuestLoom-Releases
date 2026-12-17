local _,addon = ...
local C,W = {},addon.GuildWire
addon.GuildConsent = C

function C.Init(settings,now)
    if type(settings.grants) ~= "table" then settings.grants = {} end
    if type(settings.publisher) ~= "string" or #settings.publisher ~= 16 or type(settings.generation) ~= "number" then
        settings.publisher = addon.GuildTransport.Random()..addon.GuildTransport.Random()
        settings.generation = now
    end
    settings.serial = tonumber(settings.serial) or 0
    if type(settings.revoked)~="table" then settings.revoked={} end
    for subject,list in pairs(settings.grants) do
        if type(subject)~="string" or type(list)~="table" then settings.grants[subject]=nil
        else
            for section,g in pairs(list) do
                if not W.sections[section] or type(g)~="table" or type(g.epoch)~="number" then list[section]=nil
                elseif type(g.issued)~="number" or type(g.revision)~="number" then g.key=nil end
            end
        end
    end
    for k,f in pairs(settings.revoked) do
        if type(f)~="table" or type(f.untilAt)~="number" or type(f.epoch)~="number" or type(f.subject)~="string"
            or type(f.generation)~="number" or type(f.publisher)~="string" or not W.sections[f.section] then settings.revoked[k]=nil end
    end
end

function C.Audience(settings,id,section)
    local grant = settings.grants[id] and settings.grants[id][section]
    if type(grant) ~= "table" then return end
    local spec = W.sections[section]
    if grant.mode == "Direct" then return grant.retain and "D" or "S" end
    if grant.mode == "Guild-wide" and not spec.direct and settings.sendRelay then
        return spec.low and settings.allowHints and "U" or "G"
    end
end

function C.Set(settings,origin,subject,name,mode,retain,now,outfit)
    local list = settings.grants[subject] or {}
    settings.grants[subject] = list
    local prior = list[name]
    if prior then
        local key = subject..":"..name
        settings.revoked[key] = { origin=origin,subject=subject,section=name,publisher=settings.publisher,
            generation=settings.generation,epoch=prior.epoch,untilAt=now+91*W.day,relay=prior.audience == "U" }
    end
    settings.serial = settings.serial+1
    list[name] = mode ~= "Private" and { mode=mode,retain=retain == true,epoch=settings.serial } or nil
    -- Permission applies to this specific imported appearance, including
    -- when another character on the same account later shares this alt.
    if name == "outfit" and list[name] then list[name].outfit = W.Outfit(outfit) end
    if not next(list) then settings.grants[subject] = nil end
end

function C.Inventory(scope,settings,origin,roster,scans,now)
    local inventory = {}
    for subject,list in pairs(settings.grants) do
        local member,scan = roster[subject],scans[subject]
        if member and (member.current or member.alt) and scan and scan.scope == scope and scan.dictionary == W.dictionary then
            for section,grant in pairs(list) do
                local spec,pages = W.sections[section],scan.sections[section]
                local audience = spec and C.Audience(settings,subject,section)
                if pages and audience then
                    grant.audience = audience
                    local records,signature = {},{}
                    for page,value in pairs(pages) do
                        local at = value.at
                        local expiry = at+(spec.short and 1 or 90)*W.day
                        if at <= now and expiry > now and (section ~= "outfit" or grant.outfit == value.raw) then
                            local payload = W.Encode(value.raw)
                            local r = { publisher=settings.publisher,generation=settings.generation,origin=origin,
                                subject=subject,section=section,page=page,pages=value.pages,observedAt=at,
                                expiresAt=expiry,epoch=grant.epoch,dictionary=spec.dictionary and W.dictionary or "ids",
                                payload=payload,digest=W.Hash(payload),audience=audience }
                            if pcall(W.Validate,r) then
                                records[#records+1] = r
                                signature[#signature+1] = table.concat({page,r.pages,r.digest,at,audience},":")
                            end
                        end
                    end
                    table.sort(signature)
                    local key = W.Hash(table.concat(signature,","))
                    if key ~= grant.key then
                        settings.serial = settings.serial+1
                        grant.key,grant.issued,grant.revision = key,now,settings.serial
                    end
                    for _,r in ipairs(records) do
                        r.revision,r.issuedAt = grant.revision,grant.issued
                        inventory[W.Key(r)] = r
                    end
                end
            end
        end
    end
    return inventory
end
