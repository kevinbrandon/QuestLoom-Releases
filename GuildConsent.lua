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

-- Save clicks immediately, but keep intermediate choices out of the exchange
-- while the player cycles. A replaced grant can never be reactivated by a timer.
local settling = setmetatable({}, {__mode="k"})
function C.Settle(settings,id,changes,refresh)
    if not (C_Timer and C_Timer.After) then return end
    local list = settings.grants[id]
    local waiting = {}
    for key in pairs(changes) do
        local grant = list and list[key]
        if grant then
            settling[grant] = true
            waiting[key] = grant
        end
    end
    if not next(waiting) then return end
    C_Timer.After(.5,function()
        local current = settings.grants[id]
        local ready = false
        for key,grant in pairs(waiting) do
            settling[grant] = nil
            if current and current[key] == grant then ready = true end
        end
        if ready then refresh() end
    end)
end

function C.Audience(settings,id,section)
    local grant = settings.grants[id] and settings.grants[id][section]
    if type(grant) ~= "table" or settling[grant] then return end
    local spec = W.sections[section]
    if grant.mode == "Direct" then return grant.retain and "D" or "S" end
    if grant.mode == "Guild-wide" and not spec.direct and settings.sendRelay then
        if not spec.low then return "G" end
        if settings.allowHints then return "U" end
    end
end

local function Issue(settings,origin,subject,name,mode,retain,now,outfit,version)
    local list = settings.grants[subject] or {}
    settings.grants[subject] = list
    local prior = list[name]
    if prior then
        local key = subject..":"..name
        settings.revoked[key] = { origin=origin,subject=subject,section=name,publisher=settings.publisher,
            generation=settings.generation,epoch=prior.epoch,untilAt=now+91*W.day,relay=prior.audience == "U" }
    end
    settings.serial = settings.serial+1
    list[name] = mode ~= "Private" and { mode=mode,retain=retain == true,epoch=settings.serial,version=version } or nil
    -- Permission applies to this specific imported appearance, including
    -- when another character on the same account later shares this alt.
    if name == "outfit" and list[name] then list[name].outfit = W.Outfit(outfit) end
    if not next(list) then settings.grants[subject] = nil end
end

-- SavedVariables for the account carry the player's choices, never the
-- publisher's identity, counters, scan signatures or withdrawal floors.
local bound = setmetatable({}, {__mode="k"})

function C.Choices(settings)
    return bound[settings] and bound[settings].choices or settings.grants
end

function C.Unconfigured(settings,id)
    local policy = bound[settings]
    return policy and not policy.withdrawnAll and not policy.managed[id]
end

local function SaveChoice(policy,origin,subject,name,mode,retain,outfit)
    local list = policy.choices[subject] or {}
    local previous = list[name]
    outfit = name=="outfit" and W.Outfit(outfit) or nil
    policy.managed[subject] = true
    if name == "progress" then policy.progressConfigured[subject] = true end
    if name == "supplies" then policy.suppliesConfigured[subject] = true end
    policy.serial = policy.serial + 1
    if mode == "Private" then
        list[name] = nil
    else
        local senders = previous and previous.outfit == outfit and previous.senders or {}
        if origin ~= subject then senders[origin] = true end
        list[name] = {mode=mode,retain=retain == true,senders=senders,version=policy.serial,
            outfit=outfit}
    end
    policy.choices[subject] = next(list) and list or nil
    return list[name]
end

function C.Set(settings,origin,subject,name,mode,retain,now,outfit)
    local policy = bound[settings]
    local choice = policy and SaveChoice(policy,origin,subject,name,mode,retain,outfit)
    Issue(settings,origin,subject,name,mode,retain,now,outfit,choice and choice.version)
end

-- Link an existing choice to an additional sender without rotating other
-- senders' epochs or making any new categories visible.
function C.Link(settings,origin,subject,name,now)
    if not bound[settings] or origin==subject then return end
    local list = C.Choices(settings)[subject]
    local choice = list and list[name]
    if not choice or choice.mode~="Direct" or choice.senders[origin] then return end
    choice.senders[origin] = true
    Issue(settings,origin,subject,name,choice.mode,choice.retain,now,choice.outfit,choice.version)
end

function C.Withdraw(settings,origin,subject,now)
    local policy = bound[settings]
    if policy then
        if subject then policy.managed[subject] = true else policy.withdrawnAll = true end
    end
    for id,list in pairs(C.Choices(settings)) do
        if not subject or id == subject then
            for name in pairs(list) do C.Set(settings,origin,id,name,"Private",false,now) end
        end
    end
end

local function ValidChoice(name,choice)
    local spec = W.sections[name]
    return spec and type(choice)=="table" and type(choice.senders)=="table"
        and type(choice.version)=="number" and type(choice.retain)=="boolean"
        and (choice.mode=="Direct" or choice.mode=="Guild-wide" and spec.low and not spec.direct)
        and (name~="outfit" or W.Outfit(choice.outfit))
end

function C.Bind(settings,account,scope,origin,now)
    if type(account.guildSharing)~="table" then account.guildSharing={} end
    local policy = account.guildSharing[scope]
    if type(policy)~="table" then policy={} account.guildSharing[scope]=policy end
    if type(policy.choices)~="table" then policy.choices={} end
    if type(policy.managed)~="table" then policy.managed={} end
    if type(policy.progressConfigured)~="table" then policy.progressConfigured={} end
    if type(policy.suppliesConfigured)~="table" then policy.suppliesConfigured={} end
    policy.serial = tonumber(policy.serial) or 0
    bound[settings] = policy
    for id,list in pairs(policy.choices) do
        if type(id)~="string" or type(list)~="table" then policy.choices[id]=nil
        else
            policy.managed[id] = true
            for name,choice in pairs(list) do
                if not ValidChoice(name,choice) then list[name]=nil end
            end
            if not next(list) then policy.choices[id]=nil end
        end
    end

    -- Import legacy choices once per subject. An explicit Private or Withdraw
    -- must win over an older per-character file loaded on a later login.
    for id,list in pairs(settings.grants) do
        if not policy.managed[id] and not policy.withdrawnAll then
            for name,g in pairs(list) do
                local audience = C.Audience(settings,id,name)
                if not g.version and audience and audience~="G" and (name~="outfit" or W.Outfit(g.outfit)) then
                    local choice = SaveChoice(policy,origin,id,name,g.mode,g.retain,g.outfit)
                    g.version = choice.version
                end
            end
        end
    end

    -- Seed only the verified character's first policy in this guild. A prior
    -- publisher may have withdrawn everything, leaving no grants to import.
    -- Privately imported looks require a choice for that specific appearance.
    if C.Unconfigured(settings,origin) and settings.serial == 0
        and not next(settings.grants) and not next(settings.revoked) then
        for _,name in ipairs(W.order) do
            if name ~= "outfit" and name ~= "training" then
                SaveChoice(policy,origin,origin,name,"Direct",name ~= "compare")
            end
        end
    end

    -- Upgrade the previous all-enabled default once for this character.
    -- Preserve partial profiles, explicit opt-outs and prior withdrawals.
    local function UpgradeDefault(category, configured)
        if configured[origin] or policy.withdrawnAll then return end
        configured[origin] = true
        local list = policy.choices[origin]
        if not list or list[category] or settings.revoked[origin..":"..category] then return end
        for _,name in ipairs(W.order) do
            -- Supplies did not exist when progress became a default.
            if name ~= "outfit" and name ~= "training" and name ~= "supplies" and name ~= category then
                local choice = list[name]
                if not choice or choice.mode ~= "Direct" or (name ~= "compare" and not choice.retain) then return end
            end
        end
        SaveChoice(policy,origin,origin,category,"Direct",true)
    end
    UpgradeDefault("progress",policy.progressConfigured)
    UpgradeDefault("supplies",policy.suppliesConfigured)

    -- A subject may publish itself. Other senders must have explicitly
    -- linked that category. Simply logging in on an alt creates no links.
    local function Allowed(id,choice)
        return choice and (id==origin or choice.senders[origin]==true)
    end
    for id,list in pairs(settings.grants) do
        for name in pairs(list) do
            local choice = policy.choices[id] and policy.choices[id][name]
            if not Allowed(id,choice) then Issue(settings,origin,id,name,"Private",false,now) end
        end
    end
    for id,list in pairs(policy.choices) do
        for name,choice in pairs(list) do
            local g = settings.grants[id] and settings.grants[id][name]
            if Allowed(id,choice) and (not g or g.version~=choice.version or g.mode~=choice.mode
                or g.retain~=choice.retain or g.outfit~=choice.outfit) then
                Issue(settings,origin,id,name,choice.mode,choice.retain,now,choice.outfit,choice.version)
            end
        end
    end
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
