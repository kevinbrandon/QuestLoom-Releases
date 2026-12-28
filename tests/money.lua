-- A single account across synthetic logins. Only the current wallet and the
-- bank visited by the current character are readable in each session.
local addon, account = {}, {}
local guid, name, realm, guild, club, wallet, bank
local now, reads, changes = 1764520000, 0, 0
local secret, timers, events = {}, {}
issecretvalue = function(value) return value == secret end
date = os.date
GetServerTime = function() return now end
UnitGUID = function() return guid end
UnitFullName = function() return name end
UnitFactionGroup = function() return "Horde" end
_G.GetRealmName = function() return realm end
_G.IsInGuild = function() return guild ~= false end
_G.GetGuildInfo = function() return guild end
_G.C_Club = { GetGuildClubId = function() return club end }
GetMoney = function() return wallet end
_G.GetGuildBankMoney = function()
    reads = reads + 1
    if bank == "error" then error("Waiting for bank") end
    return bank
end
Enum = {PlayerInteractionType = {GuildBanker=10, Banker=1}}
CreateFrame = function()
    events = { RegisterEvent = function(self, event) self[event] = true end,
        SetScript = function(self, key, fn) self[key] = fn end }
    return events
end
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function Flush()
    for _, fn in ipairs(timers) do fn() end
    timers = {}
end
local function Fire(event, arg)
    assert(events[event], event)
    events:OnEvent(event, arg)
end
for _, module in ipairs({"CharacterStorage", "CharacterProgress", "GuildRoster", "QuestGold", "CharacterMoney"}) do
    assert(loadfile(module .. ".lua"))("QuestLoom", addon)
end
local storage, money = addon.CharacterStorage, addon.CharacterMoney
storage.Listen(function(kind) assert(kind == "money") changes = changes + 1 end)
local function Login(key, character, amount)
    guid, name, wallet = key, character, amount
    storage.Init(account)
    money.Init()
    Fire("PLAYER_ENTERING_WORLD")
    return storage.Current()
end

local function IconString(amount, size)
    assert(size == 12)
    return amount .. "|Tcoin|t"
end
_G.GetCoinTextureString = IconString
realm, guild, club = "Example Realm", "Test guild", 21
local main = Login("Player-1-A", "Main", 0)
assert(main.money.copper == 0 and money.Rows(main)[1].title == "On hand · 0|Tcoin|t" and money.Rows(main)[1].meta == "Live")
assert(money.Rows(main)[3].meta:find("Visit") and reads == 0)
wallet, now = 23456, now + 10
Fire("PLAYER_MONEY")
assert(main.money.copper == 23456 and main.money.at == now and money.Rows(main)[1].title == "On hand · 23456|Tcoin|t")
assert(main.progressHistory.gold[1].value == 23456)
wallet = secret
Fire("PLAYER_MONEY")
assert(main.money.copper == 23456 and money.Rows(main)[1].meta:find("Last seen"))
wallet = 23456
Fire("PLAYER_MONEY")
Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 1)
Fire("GUILDBANK_UPDATE_MONEY")
Flush()
assert(reads == 0, "A personal bank never supplies a guild balance")
bank = 9876543210
Fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 10)
Fire("GUILDBANKFRAME_OPENED")
Fire("GUILDBANK_UPDATE_MONEY")
Flush()
local key = main.moneyGuildKey
assert(reads == 1 and account.guildBankMoney[key].copper == bank)
assert(money.Rows(main)[3].title == "Guild bank · Test guild · 9876543210|Tcoin|t")
assert(money.Rows(main)[2].title == "Account total · 23456|Tcoin|t", "Exclude the guild bank")
local saved = account.guildBankMoney[key]
for _, value in ipairs({secret, -1, 1.25, "error", math.huge}) do
    bank = value
    Fire("GUILDBANK_UPDATE_MONEY")
    assert(account.guildBankMoney[key] == saved)
end
Fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 10)
bank = 0
Fire("GUILDBANK_UPDATE_MONEY")
assert(account.guildBankMoney[key] == saved)
Fire("GUILDBANKFRAME_OPENED")
Flush()
assert(account.guildBankMoney[key] == saved, "Opening zero must not erase a previously observed balance")
Fire("GUILDBANK_UPDATE_MONEY")
assert(account.guildBankMoney[key].copper == 0)
Fire("GUILDBANKFRAME_CLOSED")

-- Leaving the world can expose an empty wallet before the UI unloads.
local beforeSwitch = main.money
wallet, now = 0, now + 60
Fire("PLAYER_LEAVING_WORLD")
Fire("PLAYER_MONEY")
money.Refresh()
Fire("PLAYER_LOGOUT")
assert(main.money == beforeSwitch, "Keep the last in-world wallet and timestamp during logout")

local alt = Login("Player-1-B", "Alt", 10000)
assert(money.Rows(main)[1].title == "On hand · 23456|Tcoin|t", "The alt sees the saved wallet by default")
assert(money.Rows(alt)[2].title == "Account total · 33456|Tcoin|t")
assert(main.money.copper == 23456 and alt.money.copper == 10000 and money.Rows(main)[1].meta:find("Last seen"))
assert(alt.moneyGuildKey == key and money.Rows(alt)[3].title:find("0|Tcoin"))
bank = 705
Fire("GUILDBANKFRAME_OPENED")
Flush()
assert(money.Rows(main)[3].title:find("705|Tcoin") and account.guildBankMoney[key].at == now)
Fire("GUILDBANKFRAME_CLOSED")
Fire("GUILDBANKFRAME_OPENED")
Fire("PLAYER_LEAVING_WORLD")
bank = 11
Flush()
assert(account.guildBankMoney[key].copper == 705, "A delayed read cannot survive leaving the world")
Fire("PLAYER_ENTERING_WORLD")
Fire("GUILDBANKFRAME_OPENED")
club = 22
Fire("PLAYER_GUILD_UPDATE")
Fire("GUILDBANK_UPDATE_MONEY")
Flush()
assert(alt.moneyGuildKey ~= key and money.Rows(alt)[3].meta:find("Visit") and account.guildBankMoney[key].copper == 705)
guild = false
Fire("PLAYER_GUILD_UPDATE")
assert(not money.Rows(alt)[3] and money.Rows(main)[3])
guild, club = "Test guild", nil
Fire("PLAYER_GUILD_UPDATE")
Fire("GUILDBANKFRAME_OPENED")
Flush()
assert(money.Rows(alt)[3].title:find("11|Tcoin"))
realm = "Another Realm"
local other = Login("Player-2-C", "Other", nil)
assert(other.moneyGuildKey ~= alt.moneyGuildKey and money.Rows(other)[3].meta:find("Visit"))
assert(money.Rows(other)[1].meta:find("Waiting") and changes > 0)
wallet = 24
Flush()
assert(other.money.copper == 24 and money.Rows(other)[1].meta == "Live")
guild = nil
Fire("GUILDBANKFRAME_OPENED")
Fire("GUILDBANK_UPDATE_MONEY")
Flush()
assert(money.Rows(other)[3].meta:find("Visit"), "A stale guild association cannot authorize a fresh reading")
guild = "Test guild"
Fire("PLAYER_GUILD_UPDATE")
assert(money.Rows(other)[3].title:find("11|Tcoin"))
Fire("GUILDBANKFRAME_CLOSED")
wallet = 31
Fire("PLAYER_MONEY")
wallet = 0
Fire("PLAYER_LOGOUT")
assert(other.money.copper == 31)
assert(money.Rows(alt)[2].title == "Account total · 33487|Tcoin|t", "Include each wallet once across realms")
assert(money.Rows(main)[2].meta == "3 of 3 characters recorded")
guild = false
other = Login("Player-2-C", "Other", 0)
money.Refresh()
assert(other.money.copper == 31 and money.Rows(other)[1].meta:find("Last seen"))
assert(money.Rows(other)[2].title == "Account total · 33487|Tcoin|t", "Guild membership is optional")
Fire("PLAYER_LEAVING_WORLD")
Flush()
assert(other.money.copper == 31, "A delayed login read cannot overwrite the wallet after exit")
Fire("PLAYER_ENTERING_WORLD")
wallet = 31
Flush()
assert(money.Rows(other)[1].meta == "Live" and other.money.copper == 31)
wallet = 0
Fire("PLAYER_MONEY")
assert(money.Rows(main)[2].title == "Account total · 33456|Tcoin|t")
assert(money.Rows(main)[2].meta == "3 of 3 characters recorded", "Zero is a recorded balance")
alt.money = nil
assert(money.Rows(main)[2].meta == "2 of 3 characters recorded · Log in on each remaining character")
_G.GetCoinTextureString = nil
_G.C_CurrencyInfo = { GetCoinTextureString = IconString }
assert(money.Rows(other)[2].title == "Account total · 23456|Tcoin|t")
_G.C_CurrencyInfo.GetCoinTextureString = function() error("Unsupported") end
local icons = money.Rows(other)[2].title
for _, coin in ipairs({"2|TInterface\\MoneyFrame\\UI-GoldIcon", "34|TInterface\\MoneyFrame\\UI-SilverIcon",
    "56|TInterface\\MoneyFrame\\UI-CopperIcon"}) do assert(icons:find(coin, 1, true)) end
assert(money.Rows(other)[1].title:find("UI-CopperIcon", 1, true))
main.money, other.money = {copper=-1}, nil
assert(money.Rows(other)[2].title == "Account total" and money.Rows(other)[2].meta:find("0 of 3 characters recorded"))
print("Verified local wallet snapshots and shared, guild-scoped bank balances across character switches and delayed events")
