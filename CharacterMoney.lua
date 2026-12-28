local _, addon = ...
local Money = {}
addon.CharacterMoney = Money

local storage = addon.CharacterStorage
local banks, visit, liveWallet, world

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Text(value)
    return Readable(value) and type(value) == "string" and value ~= "" and not value:find("[%c|]")
end

local function Copper(value)
    return Readable(value) and type(value) == "number" and value >= 0 and value < math.huge and value % 1 == 0
end

local function Snapshot(getter)
    if not getter then return end
    local ok, amount = pcall(getter)
    if not ok or not Copper(amount) then return end
    return { copper = amount, at = GetServerTime and GetServerTime() or time() }
end

-- A missing guild name during login is not evidence that the character left.
-- Never attribute a new balance to a guild remembered from a previous login.
local function Guild(record)
    local member = _G.IsInGuild and _G.IsInGuild()
    if not Readable(member) then return end
    if member == false then return false end
    if not member or not _G.GetGuildInfo then return end
    local name, _, _, realm = _G.GetGuildInfo("player")
    if not Text(name) then return end
    local club = addon.GuildRoster.ClubID()
    if club then return "club:" .. club, name end
    if not Text(realm) then realm = record.realmVerified and record.realm end
    if Text(realm) and Text(record.faction) then
        return table.concat({realm:lower():gsub("%s", ""), record.faction, name}, "\031"), name
    end
end

local function UpdateGuild(record)
    local key, name = Guild(record)
    if key == nil then return end
    key = key or nil
    if key ~= record.moneyGuildKey or name ~= record.moneyGuildName then
        record.moneyGuildKey, record.moneyGuildName = key, name
        storage.Changed("money")
    end
    return key
end

local function Recorded(money)
    return type(money) == "table" and Copper(money.copper)
end

local function Wallet(record)
    local money = Snapshot(GetMoney)
    -- A loading screen can briefly expose zero. Preserve a known wallet until
    -- the follow-up read, even if the inventory view refreshes during entry.
    if money and money.copper == 0 and not world.ready and Recorded(record.money) and record.money.copper > 0 then
        return
    end
    local changed = (money and money.copper) ~= (liveWallet and liveWallet.copper)
    liveWallet = money
    if money then record.money = money end
    if addon.CharacterProgress and money and (money.copper > 0 or world.ready) then
        addon.CharacterProgress.Record(record, "gold", money.copper, money.at)
    end
    if changed then storage.Changed("money") end
end

function Money.Refresh()
    if not world then return end
    local record = storage.Current()
    if not record then return end
    Wallet(record)
    UpdateGuild(record)
end

local function EnterWorld()
    local session = {}
    world, liveWallet = session, nil
    Money.Refresh()
    if liveWallet and liveWallet.copper > 0 then
        session.ready = true
        return
    end
    -- Retry an unavailable character, missing wallet or initial zero once.
    C_Timer.After(.5, function()
        if world ~= session then return end
        session.ready = true
        Money.Refresh()
    end)
end

local function ReadBank(session, confirmed)
    if visit ~= session then return end
    local record = storage.Current()
    local key = record and UpdateGuild(record)
    if not key or (session.key and session.key ~= key) then return end
    session.key = key
    local money = Snapshot(_G.GetGuildBankMoney)
    if not money then return end
    -- Opening can return a placeholder zero before the money update arrives.
    if not confirmed and money.copper == 0 and type(banks[key]) == "table" and banks[key].copper ~= 0 then return end
    session.updated = true
    banks[key] = money
    storage.Changed("money")
end

local function OpenBank()
    if visit then return end
    local record = storage.Current()
    local session = { key = record and UpdateGuild(record) }
    visit = session
    C_Timer.After(.25, function()
        if not session.updated then ReadBank(session, false) end
    end)
end

local function OnEvent(_, event, kind)
    local types = Enum and Enum.PlayerInteractionType
    local banker = types and types.GuildBanker
    if event == "PLAYER_ENTERING_WORLD" then
        EnterWorld()
    elseif event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_LOGOUT" then
        -- The wallet is already saved in QuestLoomAccount. Never sample it during teardown.
        world, visit, liveWallet = nil, nil, nil
    elseif not world then
        return
    elseif event == "GUILDBANKFRAME_OPENED" or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW"
        and banker and Readable(kind) and kind == banker) then
        OpenBank()
    elseif event == "GUILDBANKFRAME_CLOSED"
        or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and banker and Readable(kind) and kind == banker) then
        visit = nil
    elseif event == "GUILDBANK_UPDATE_MONEY" then
        if visit then ReadBank(visit, true) end
    elseif event == "PLAYER_GUILD_UPDATE" then
        local record = storage.Current()
        local key = record and UpdateGuild(record)
        if visit and visit.key and key ~= visit.key then
            visit = nil
        elseif visit and key and not visit.updated then
            ReadBank(visit, false)
        end
    elseif event == "PLAYER_MONEY" then
        local record = storage.Current()
        if record then Wallet(record) end
    end
end

function Money.Init()
    local account = storage.Account()
    if type(account.guildBankMoney) ~= "table" then account.guildBankMoney = {} end
    banks, visit, liveWallet, world = account.guildBankMoney, nil, nil, nil
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_MONEY", "PLAYER_LOGOUT",
        "PLAYER_GUILD_UPDATE", "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "GUILDBANK_UPDATE_MONEY",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
        pcall(events.RegisterEvent, events, event)
    end
    events:SetScript("OnEvent", OnEvent)
end

local function Coins(amount)
    local api = _G.C_CurrencyInfo
    local format = _G.GetCoinTextureString or (api and api.GetCoinTextureString)
    if format then
        local ok, value = pcall(format, amount, 12)
        if ok and Readable(value) and type(value) == "string" and value ~= "" then return value end
    end
    -- Keep the same artwork if the client formatter rejects a large total.
    local parts = {}
    local function Add(count, kind)
        parts[#parts + 1] = count .. "|TInterface\\MoneyFrame\\UI-" .. kind .. "Icon:12:12:2:0|t"
    end
    if amount >= 10000 then Add(math.floor(amount / 10000), "Gold") end
    if amount % 10000 >= 100 then Add(math.floor(amount / 100) % 100, "Silver") end
    if amount % 100 > 0 or amount == 0 then Add(amount % 100, "Copper") end
    return table.concat(parts, " ")
end

local function Balance(label, money, missing)
    if not Recorded(money) then return { title = label, meta = missing } end
    local status = money == liveWallet and "Live" or "Last known"
    if money ~= liveWallet and type(money.at) == "number" then
        status = "Last seen " .. date("%b %d at %H:%M", money.at)
    end
    return { title = label .. " · " .. Coins(money.copper), meta = status }
end

local function AccountTotal(characters)
    local total, known = 0, 0
    for _, entry in ipairs(characters) do
        local wallet = entry.record.money
        if Recorded(wallet) then
            total = total + wallet.copper
            known = known + 1
        end
    end
    local title = "Account total"
    if known > 0 then title = title .. " · " .. Coins(total) end
    local meta = ("%d of %d characters recorded"):format(known, #characters)
    if known < #characters then meta = meta .. " · Log in on each remaining character" end
    return { title = title, meta = meta }
end

function Money.Rows(record, characters)
    local hint = record == storage.Current() and "Waiting for your balance." or "Log in to record this character's money."
    local rows = { Balance("On hand", record.money, hint), AccountTotal(characters or storage.Characters()) }
    if record.moneyGuildKey and Text(record.moneyGuildName) then
        rows[3] = Balance("Guild bank · " .. record.moneyGuildName, banks[record.moneyGuildKey],
            "Visit the guild bank to record its balance.")
    end
    return rows
end
