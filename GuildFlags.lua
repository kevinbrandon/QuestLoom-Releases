local _, addon = ...
local Codec = {}
addon.GuildFlags = Codec

Codec.Flags = { tank = 32, healer = 16, damage = 8, questing = 4, dungeons = 2, completionist = 1 }
Codec.TravelFlags = { switching = 64, helping = 32, donating = 16, levelingProfessions = 8, bankAlt = 4, inactive = 2, pvp = 1 }
Codec.RecoveryFlags = { recover = 4, finish = 2, help = 1 }
local floor = math.floor
function Codec.Has(mask, flag)
    return mask and floor(mask / flag) % 2 == 1 or false
end
