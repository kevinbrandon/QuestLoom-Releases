local _, addon = ...

-- Forever can restrict auras independently of combat lockdown. Blizzard's
-- Edit Mode and objective tracker also read auras while laying out frames.
function addon.AurasRestricted()
    if InCombatLockdown and InCombatLockdown() then return true end
    local check = _G.C_Secrets and _G.C_Secrets.ShouldAurasBeSecret
    if not check then return false end
    local ok, secret = pcall(check)
    return not ok or (issecretvalue and issecretvalue(secret)) or secret ~= false
end
