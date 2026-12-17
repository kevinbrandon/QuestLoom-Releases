local _, addon = ...
local Owners = {}
addon.GuildOwners = Owners

-- A connected sender can claim alts for planning. A claim is never a grant.
function Owners.Attach(rows, own)
    local online, accounts = {}, {}
    for _, row in ipairs(rows) do
        local profile = row.snapshot
        if profile and profile.ownerKey and not profile.unverified and row.tag then
            accounts[profile.ownerKey] = row.partyAccount
        end
    end
    for _, row in ipairs(rows) do
        local profile = row.snapshot
        if profile and profile.ownerKey and not profile.unverified and not row.alt then
            row.ownerID = profile.ownerKey
            row.partyAccount = accounts[profile.ownerKey] or "linked:" .. profile.ownerKey
            if row.availableNow then online[row.ownerID] = row end
        elseif row.alt and own then row.partyAccount = own.partyAccount end
    end
    for _, row in ipairs(rows) do
        local owner = online[row.ownerID]
        if owner and not row.availableNow then
            row.availableThrough = row.availableThrough or owner.name
            row.ownerSwitching = row.ownerSwitching or (owner.intent and owner.intent.switching)
        end
    end
end
