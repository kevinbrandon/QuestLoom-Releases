local _, addon = ...
local Storage = {}
addon.CharacterStorage = Storage

local account, current, currentKey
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
    account, current, currentKey = saved, nil, nil
    if type(account.characters) ~= "table" then account.characters = {} end
end

function Storage.Current()
    if current then return current, currentKey end
    if not account then return end
    local key = UnitGUID and UnitGUID("player")
    local name, surname
    if UnitFullName then name, surname = UnitFullName("player") end
    if not Text(name) and UnitName then name, surname = UnitName("player") end
    -- The second unit-name field is the surname in Forever.
    local realm = _G.GetRealmName and _G.GetRealmName()
    if not Text(key) or not Text(name) then return end
    if _G.GetRealmName and not Text(realm) then return end
    local record = account.characters[key]
    if type(record) ~= "table" then record = {} account.characters[key] = record end
    local realmID = RealmID(key)
    if realmID and Text(realm) then
        for guid, alt in pairs(account.characters) do
            if guid ~= key and RealmID(guid) == realmID and type(alt) == "table" then
                if not alt.realmVerified and not alt.surname and Text(alt.realm) and alt.realm ~= realm then
                    alt.surname = alt.realm
                end
                alt.realm, alt.realmVerified = realm, true
            end
        end
    end
    record.name, record.surname = name, Text(surname) and surname or nil
    record.realm, record.realmVerified = Text(realm) and realm or record.realm or "", Text(realm)
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if Text(faction) then record.faction = faction end
    current, currentKey = record, key
    return current, currentKey
end

function Storage.SameRealm(guid, realm)
    local player, key = Storage.Current()
    if not player then return false end
    local first, second = RealmID(guid), RealmID(key)
    if first and second then return first == second end
    return player.realm == realm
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
