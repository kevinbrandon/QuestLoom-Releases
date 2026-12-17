local _, addon = ...
local Profiles = {}
addon.GuildProfile = Profiles

local manifests = addon.GuildManifest
local scope
local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

function Profiles.ServerTime()
    local now = GetServerTime and GetServerTime()
    if Plain(now, "number") and now >= 1500000000 and now < math.huge then return now end
end

function Profiles.SetScope(nextScope)
    if scope == nextScope then return end
    scope = nextScope
    if addon.GuildSync then addon.GuildSync.ScopeChanged() end
end

function Profiles.Reconcile(members, complete)
    if addon.GuildExchange then addon.GuildExchange.Roster(scope, members, complete) end
end

function Profiles.Migrate(options, account)
    account.guildDetailCache = nil
    local old = options.guildNotes
    if type(options.guildProfiles) ~= "table" then options.guildProfiles = {} end
    if type(old) == "table" and type(old.guilds) == "table" then
        for key, prefs in pairs(old.guilds) do
            if type(prefs) == "table" and type(key) == "string" then
                local kept = {}
                for _, field in ipairs({ "loginSummary", "planFlags", "questPins", "destination", "materialRequests",
                    "priority", "materialPriority", "reputationTargets", "shopping", "weights", "willingHelp", "willingSwitch" }) do
                    kept[field] = prefs[field]
                end
                options.guildProfiles[key] = options.guildProfiles[key] or kept
                for _, kind in ipairs({ "receipt", "manualBackup", "validationBackup", "attempt" }) do
                    local entry = prefs[kind]
                    local text = type(entry) == "table" and (entry.before or entry.backup)
                    if type(text) == "string" then
                        options.localRecovery = options.localRecovery or {}
                        options.localRecovery[key] = options.localRecovery[key] or {}
                        options.localRecovery[key][kind] = text
                    end
                    if entry then options.explainTransition = true end
                end
            end
        end
    end
    options.guildNotes = nil
end

function Profiles.Settings(options, key)
    if not key then return end
    options.guildProfiles = options.guildProfiles or {}
    local saved = options.guildProfiles
    if type(saved[key]) ~= "table" then saved[key] = {} end
    return saved[key]
end

function Profiles.Merge(row, member)
    row.identity = member and member.identity
    row.snapshot = addon.GuildExchange and addon.GuildExchange.Snapshot(member) or nil
    local profile = row.snapshot
    row.facts = {
        level = member and { value = member.level, source = "Guild roster", confidence = "reported" }
            or { value = row.level, source = row.live and "Live profile" or "Last shared profile", confidence = "reported" },
        presence = member and { value = member.online, source = "Guild roster", confidence = "reported" } or nil,
        zone = member and member.online and member.zone and { value = member.zone, source = "Guild roster", confidence = "reported" } or nil,
        xp = row.xp and { value = row.xp, source = row.live and "Live profile" or "Last shared profile",
            observedAt = row.observedAt or row.snapshotAt, confidence = "reported" } or nil,
    }
    if not profile then return end
    local manifest = manifests.Get(profile.revision)
    local combo = manifest.combos[profile.combo]
    local function Fact(value,section)
        if value then return { value = value, source = profile.source, observedAt = profile.times and profile.times[section] or profile.observedAt, confidence = "recorded" } end
    end
    row.facts.quests, row.facts.professions, row.facts.talents = Fact(profile.coverage,"history"), Fact(profile.professions,"professions"), Fact(profile.talents,"talents")
    row.facts.builds = Fact(profile.builds,"gear")
    row.facts.recipes, row.facts.reputation = Fact(profile.recipes,"recipes"), Fact(profile.blocks.D,"reputation")
    row.facts.materials, row.facts.recovery = Fact(profile.blocks.E,"materials"), Fact(profile.blocks.F,"pins")
    if combo then
        local matchesClass = not member.classID or member.classID == combo.classID
        row.classID = row.classID or combo.classID
        row.facts.gear = { value = profile.gear, source = profile.source, observedAt = profile.observedAt,
            level = profile.level, classID = combo.classID,
            confidence = matchesClass and profile.level == member.level and "estimated" or "stale" }
    end
    if not row.facts.zone and not row.live and profile.mapID then
        local id = profile.mapID
        local getter = C_Map and C_Map.GetMapInfo
        local info = getter and getter(id)
        if Plain(info, "table") and (not _G.issecrettable or not _G.issecrettable(info)) and Plain(info.name, "string") then
            row.zone = info.name
            row.facts.zone = { value = info.name, source = profile.source, observedAt = profile.observedAt, confidence = "last seen" }
        end
    end
end

local function Fill(count, value)
    local values = {}
    for i = 1, count do values[i] = value end
    return values
end

function Profiles.Identity(member, settings)
    settings = settings or {}
    local manifest = manifests.latest
    local _, race, raceID, faction
    if UnitRace then _, race, raceID = UnitRace("player") end
    if UnitFactionGroup then faction = UnitFactionGroup("player") end
    if not Plain(race, "string") then race = nil end
    if not Plain(raceID, "number") then raceID = nil end
    if not Plain(faction, "string") then faction = nil end
    local classID = member and member.classID
    if UnitClass and not classID then
        local _, _, id = UnitClass("player")
        if Plain(id, "number") then classID = id end
    end
    local level = member and member.level or (UnitLevel and UnitLevel("player"))
    local tree = settings.tree
    return {
        revision = manifest.revision, combo = manifests.Combo(race, raceID, faction, classID),
        owner = 0, tree = Plain(tree, "number") and tree % 1 == 0 and tree >= 0 and tree <= 3 and tree or 0,
        level = Plain(level, "number") and level or 0, flags = 0, gear = Fill(17, 63),
        talents = Fill(3, 63), professions = { { id = 15, skill = 511 }, { id = 15, skill = 511 } },
        zone = 0, blocks = {},
    }
end

function Profiles.Age(snapshot, now)
    now = now or Profiles.ServerTime()
    local observed = snapshot and snapshot.observedAt
    if not (observed and now) or observed > now then return "Age unknown" end
    local days = math.floor((now - observed) / 86400)
    if days == 0 then return "Scanned today" end
    if days == 1 then return "Scanned 1 day ago" end
    return ("Scanned %d days ago"):format(days)
end
