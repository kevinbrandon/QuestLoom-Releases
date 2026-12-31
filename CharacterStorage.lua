local _, addon = ...
local Storage = {}
addon.CharacterStorage = Storage

local account, current, currentKey, verifiedRealm
local listeners = {}

local function Text(value)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == "string" and value ~= ""
end

local function RealmID(guid)
    return Text(guid) and guid:match("^Player%-(%d+)%-") or nil
end

function Storage.CharacterName(record)
    return record.name .. (Text(record.surname) and (" " .. record.surname) or "")
end

function Storage.Init(saved)
    account, current, currentKey, verifiedRealm = saved, nil, nil, nil
    if type(account.characters) ~= "table" then account.characters = {} end
end

-- These entries belong to a character's route, progress or guild identity.
-- New preferences default to the account unless explicitly listed here.
local personal = {
    customRoute = true, objectiveZones = true, preferGameWaypoints = true,
    trackerMapStops = true, partyStopLimit = true, routePaused = true, xpPaused = true,
    guildFinderGuild = true, guildFinderQuests = true, guildFinderBattleTag = true, guildFinderAlts = true,
    guildMapGuild = true,
    guildProfiles = true, guildNotes = true, localRecovery = true, explainTransition = true,
}

-- Only scalar, local preferences are eligible. Sharing permissions never
-- change when a character switches between an override and account settings.
local groups = {
    narration = {"narrateQuestOffers", "autoNarrateQuests", "narrationYards",
        "offerDelayMinutes", "narrationMinutes", "narrationDeparture"},
    dialogs = {"autoAcceptQuests", "autoTurnInQuests"},
}
local groupFor, overrides = {}
for name, keys in pairs(groups) do
    for _, key in ipairs(keys) do groupFor[key] = name end
end

function Storage.Overridden(name)
    return overrides and type(overrides[name]) == "table"
end

function Storage.ToggleOverride(name)
    if not overrides or not groups[name] then return end
    if Storage.Overridden(name) then
        overrides[name] = nil
    else
        local snapshot = {}
        for _, key in ipairs(groups[name]) do snapshot[key] = account.options[key] end
        overrides[name] = snapshot
    end
end

function Storage.BindOptions(character)
    local existing = type(character.options) == "table"
    local options = existing and character.options or {}
    local first = type(account.options) ~= "table"
    if first then account.options = {} end
    local shared = account.options
    if type(character.settingOverrides) ~= "table" then character.settingOverrides = {} end
    overrides = character.settingOverrides
    local localSettings = overrides
    for name in pairs(groups) do
        if type(localSettings[name]) ~= "table" then localSettings[name] = nil end
    end

    -- Only the logged-in character's saved variables are available. Keep the
    -- pre-upgrade value for existing alts until they get their own first login.
    local oldLimit = shared.trackerMapStops or shared.routeTrailLegs
    if oldLimit ~= nil then
        account.legacyWaypointLimit = addon.Router.NormalizeTrailLegs(oldLimit)
        shared.trackerMapStops, shared.routeTrailLegs = nil, nil
    end
    local limit = rawget(options, "trackerMapStops") or rawget(options, "routeTrailLegs")
    if existing and limit == nil then limit = account.legacyWaypointLimit end
    rawset(options, "trackerMapStops", addon.Router.NormalizeTrailLegs(limit))
    rawset(options, "routeTrailLegs", nil)

    -- Import the first login once. Later characters may contribute named themes,
    -- but even an absent option can be an intentional reset to the default.
    for key, value in pairs(options) do
        if not personal[key] then
            if first then
                shared[key] = value
            elseif key == "trackerSavedThemes" and type(value) == "table" then
                if type(shared[key]) ~= "table" then shared[key] = {} end
                for name, theme in pairs(value) do
                    if shared[key][name] == nil then shared[key][name] = theme end
                end
            end
            options[key] = nil
        end
    end

    -- WoW saves raw fields. Rebuild the lookup on each login so modules can
    -- read and edit both scopes without saving a second copy on the character.
    character.options = setmetatable(options, {
        __index = function(_, key)
            local values = localSettings[groupFor[key]] or shared
            return values[key]
        end,
        __newindex = function(t, key, value)
            if personal[key] then rawset(t, key, value)
            else
                local values = localSettings[groupFor[key]] or shared
                values[key] = value
            end
        end,
    })
end

local function UpdateRealm(record, key)
    if verifiedRealm then return end
    local realm = _G.GetRealmName and _G.GetRealmName()
    if not Text(realm) then return end
    record.realm, record.realmVerified, verifiedRealm = realm, true, realm
    local realmID = RealmID(key)
    if realmID then
        for guid, alt in pairs(account.characters) do
            if guid ~= key and RealmID(guid) == realmID and type(alt) == "table" then
                if not alt.realmVerified and not alt.surname and Text(alt.realm) and alt.realm ~= realm then
                    alt.surname = alt.realm
                end
                alt.realm, alt.realmVerified = realm, true
            end
        end
    end
end

function Storage.Current()
    if current then
        UpdateRealm(current, currentKey)
        return current, currentKey
    end
    if not account then return end
    local key = UnitGUID and UnitGUID("player")
    local name, surname
    if UnitFullName then name, surname = UnitFullName("player") end
    if not Text(name) and UnitName then name, surname = UnitName("player") end
    if not Text(key) or not Text(name) then return end
    local record = account.characters[key]
    if type(record) ~= "table" then record = {} account.characters[key] = record end
    -- Forever returns the surname in the second unit-name field.
    record.name, record.surname = name, Text(surname) and surname or nil
    if not record.realmVerified then record.realm = "" end
    UpdateRealm(record, key)
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if Text(faction) then record.faction = faction end
    if UnitClass then
        local _, _, classID = UnitClass("player")
        if (not issecretvalue or not issecretvalue(classID)) and type(classID) == "number" and classID > 0 then
            record.classID = classID
        end
    end
    current, currentKey = record, key
    return current, currentKey
end

function Storage.SameRealm(guid, realm)
    local player, key = Storage.Current()
    if not player then return false end
    if guid == key then return true end
    local first, second = RealmID(guid), RealmID(key)
    if first and second then return first == second end
    return player.realmVerified == true and player.realm == realm
end

function Storage.Characters()
    if not account then return {} end
    Storage.Current()
    local result = {}
    for key, record in pairs(account.characters) do
        if type(record) == "table" and Text(record.name) then
            result[#result + 1] = { key = key, record = record, current = key == currentKey }
        end
    end
    table.sort(result, function(a, b)
        if a.current ~= b.current then return a.current end
        if a.record.name ~= b.record.name then return a.record.name < b.record.name end
        if a.record.surname ~= b.record.surname then return (a.record.surname or "") < (b.record.surname or "") end
        if a.record.realm ~= b.record.realm then return (a.record.realm or "") < (b.record.realm or "") end
        return a.key < b.key
    end)
    return result
end

function Storage.Listen(callback)
    listeners[#listeners + 1] = callback
end

function Storage.Changed(kind)
    for _, callback in ipairs(listeners) do callback(kind) end
end

function Storage.RecordInventory(bags, bank)
    local character = Storage.Current()
    if not character then return end
    local updated
    if bags then
        character.bags = { at = GetServerTime and GetServerTime() or time(), containers = bags }
        updated = true
    end
    if bank and bank ~= character.bank and (not character.bank or bank.at >= character.bank.at) then
        character.bank = bank
        updated = true
    end
    if updated then Storage.Changed("inventory") end
end

function Storage.Account() return account end
