-- One price interface for the native scanner, AuctionDB and peer snapshots.
local _, addon = ...
local Market = { sv = true }
addon.AuctionMarket = Market
local options, store, external, scope, player
local listeners, observed, previews = {}, {}, {}
local DAY = 86400

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
    return nil
end
Market.Read = Read

local function Scope()
    local region = _G.GetCurrentRegionName and Read(_G.GetCurrentRegionName())
    if not region or region == "" then region = _G.GetCurrentRegion and Read(_G.GetCurrentRegion()) end
    if not region and _G.C_CVar and _G.C_CVar.GetCVar then region = Read(_G.C_CVar.GetCVar("portal")) end
    if not region or not tostring(region):match("^%w+$") then return end
    local rules, api = Enum and Enum.GameRule, _G.C_GameRules
    local mask = 0
    if rules and api and api.IsGameRuleActive and (rules.RPRuleset or rules.PvPRuleset or rules.HardcoreRuleset) then
        for i, name in ipairs({"RP", "PvP", "Hardcore"}) do
            local rule = rules[name .. "Ruleset"]
            if rule then
                local active = Read(api.IsGameRuleActive(rule))
                if type(active) ~= "boolean" then return end
                if active then mask = mask + 2^(i-1) end
            end
        end
        return tostring(region):lower() .. "-" .. mask
    end
    local realm = _G.GetRealmID and Read(_G.GetRealmID())
    if realm and realm > 0 then return tostring(region) .. "-r" .. realm end
end

function Market.Mode()
    return options and options.auctionMode or "Automatic"
end

function Market.Enabled()
    if not options or Market.Mode() == "Disabled" then return false end
    local restricted = _G.C_PlayerInfo and _G.C_PlayerInfo.IsSelfFoundActive
    return not restricted or Read(restricted()) == false
end

function Market.Native()
    return Market.Enabled() and not external
end

function Market.PlayerHouse(_)
    if not Market.Enabled() then return end
    if not player and UnitFactionGroup then
        local faction = Read(UnitFactionGroup("player"))
        if faction == "Horde" or faction == "Alliance" then player = faction end
    end
    return player
end

function Market.Scope(house)
    scope = scope or Scope()
    if scope and house then return scope .. "-" .. house end
end

function Market.Sharing()
    return Market.Enabled() and options.auctionNetwork == true and Market.Scope(Market:PlayerHouse())
end

function Market.NetworkIssue()
    if not options or options.auctionNetwork ~= true then
        return "Auction Network off · Enable in QuestLoom Config → Auction House"
    end
    if Market.Mode() == "Disabled" then return "Auction Network paused · Auction prices disabled" end
    if not Market.Enabled() then return "Auction Network unavailable · Character restrictions" end
    if not Market.Sharing() then return "Auction Network unavailable · Cannot identify faction market" end
end

function Market.Relay()
    return Market.Sharing() and options.auctionRelay == true
end

function Market.Listen(_, event, callback)
    listeners[event] = listeners[event] or {}
    listeners[event][callback] = true
end

function Market.Changed()
    if addon.GuildLootView then addon.GuildLootView.UpdateRoster() end
    for callback in pairs(listeners.SCAN_DATA or {}) do callback() end
end

function Market.LocalHouse(house)
    if not house or not Market.Enabled() then return end
    if external then return external:SavedHouse(house) end
    local data = store[Market.Scope(house)]
    if data and GetServerTime() - data.at < DAY * 30 then return data end
end

function Market.Stamp(data)
    local scans = data and data.scans
    local last = scans and scans[#scans]
    return last and last[1] or 0
end

local function Shared(house)
    if house and house == player then return addon.AuctionJournal.Current() end
end

function Market.SavedHouse(_, house)
    local data, shared = Market.LocalHouse(house), Shared(house)
    if shared and shared.at > Market.Stamp(data) then return shared end
    return data
end

function Market.Receive(at, items, source, revision)
    local now = GetServerTime()
    if not Market.Sharing() or not addon.AuctionNetwork.Allowed(source) or at > now or now - at >= DAY or at <= Market.Stamp(Market:SavedHouse(player)) then return end
    addon.AuctionJournal.Save({ at=at, scans={{at}}, items=items, shared=true, source=source, revision=revision })
    Market.Changed()
    return true
end

local function Decode(data, key)
    local packed = data.items[key]
    if packed then
        local low, median, count = packed:match("^(%d+),(%d+),(%d+)$")
        if low then return {data.at, tonumber(low), tonumber(median), tonumber(count), data.shared} end
    end
end

function Market.LocalPrice(key, house)
    if external and house and Market.Enabled() then return external:LastPrice(key, house) end
    local data = Market.LocalHouse(house)
    if not data then return end
    local now = GetServerTime()
    if data.at <= now and now - data.at < 30 * DAY then
        if data.items[key] then return Decode(data, key) end
        for _, day in ipairs(data.history) do
            if day.items[key] and now - day.at < 30 * DAY then return Decode(day, key) end
        end
    end
end

-- Tooltips can show provisional quotes. All trading consumers use LastPrice,
-- which falls back to first-hand data when the network lacks confidence.
function Market.Quote(_, key, house, display)
    local row = Market.LocalPrice(key, house)
    local shared = Shared(house)
    if house and house == player and Market.Sharing() and (shared or display) then
        local peer,confidence = addon.AuctionJournal.Price(key,Market.Native() and row)
        if peer and (display and not row or confidence ~= "Unverified") and (not row or peer[1] > row[1]) then return peer,confidence end
        if not row then return nil,confidence end
    end
    if row then return row, Market.Native() and GetServerTime()-row[1] < 900 and "Verified" or nil end
end

function Market.LastPrice(_, key, house)
    return (Market:Quote(key,house,false))
end

-- Only the selected provider's own records may be advertised. In particular,
-- a peer filling a hole in a graph cannot become a source for another peer.
function Market.NativeDays()
    local data = Market.Native() and Market.LocalHouse(Market:PlayerHouse())
    local days = {}
    if data then
        days[math.floor(data.at/DAY)] = data
        for _, day in ipairs(data.history) do days[math.floor(day.at/DAY)] = day end
    end
    return days
end

function Market.DailyHistory(_, key, house, graph)
    local data = Market.LocalHouse(house)
    local result = {}
    if external then
        if data and external.DailyHistory then result = external:DailyHistory(key, house) or {} end
    elseif data then
        for _, day in ipairs(data.history) do result[#result + 1] = Decode(day, key) end
        result[#result + 1] = Decode(data, key)
    end
    if house and house == player then result = addon.AuctionJournal.Merge(key, result, graph) end
    -- Add these after the journal merge, which collapses rows by UTC day.
    if graph and data and not external and data.localHistory then
        for _, day in ipairs(data.localHistory) do
            local row = Decode(day, key)
            if row then
                row.localOnly = true
                result[#result + 1] = row
            end
        end
    end
    return result
end

function Market.SuffixKey(_, link)
    if type(Read(link)) ~= "string" then return end
    if external and external.SuffixKey then return external:SuffixKey(link) end
    -- Forever random equipment stats are encoded as bonus IDs after field 13.
    local item = link:match("item:([%d:%-]+)")
    if not item then return end
    local field, remaining, key = 0, 0, item:match("^%d+")
    for value in (item .. ":"):gmatch("([^:]*):") do
        field = field + 1
        if field == 13 then remaining = tonumber(value) or 0
        elseif field > 13 then
            if remaining <= 0 then break end
            if value ~= "3524" and value:match("^%d+$") and key then key = key .. ":" .. value end
            remaining = remaining - 1
        end
    end
    if key and key:find(":") then return key end
end

function Market.Age(_, at)
    local minutes = math.max(0, math.floor((GetServerTime() - at) / 60))
    return minutes < 60 and minutes .. "m" or math.floor(minutes / 60) .. "h"
end

function Market.Money(_, amount)
    return addon.QuestGold.CoinIcons(amount)
end

-- Express the local calendar date as a day number. Compare dates at the
-- scan time so DST and year boundaries don't require a fixed UTC offset.
function Market.LocalDay(at)
    local utc = math.floor(at/DAY)
    if not date then return utc end
    local here, there = date("%Y%m%d", at), date("!%Y%m%d", at)
    return utc + (here == there and 0 or here < there and -1 or 1)
end

-- Preserve the last scan per UTC day for sharing. If another scan replaces
-- one across local midnight, retain that earlier snapshot for graphs only.
function Market.Commit(house, at, items)
    local key = Market.Scope(house)
    if not key or not Market.Native() or not next(items) then return end
    local old, history = store[key], {}
    local function Keep(day)
        local age = math.floor(at / DAY) - math.floor(day.at / DAY)
        if age >= 1 and age < 30 then
            history[#history + 1] = { at=day.at, items=day.items }
        end
    end
    local localHistory
    if old then
        if old.at >= at then return end
        local today = Market.LocalDay(at)
        local function KeepLocal(day)
            local age = today - Market.LocalDay(day.at)
            if age >= 1 and age < 30 then
                localHistory = localHistory or {}
                localHistory[#localHistory + 1] = {at=day.at, items=day.items}
            end
        end
        if math.floor(old.at/DAY) == math.floor(at/DAY) then KeepLocal(old) end
        if old.localHistory then
            for _, day in ipairs(old.localHistory) do KeepLocal(day) end
        end
        Keep(old)
        for _, day in ipairs(old.history) do Keep(day) end
    end
    previews[house] = nil
    store[key] = {at=at, items=items, scans={{at}}, history=history, localHistory=localHistory}
    if house == player then addon.AuctionJournal.Audit() end
    Market.Changed()
    if house == player then addon.AuctionPeers.Offer() end
end

-- Browser minimums have neither a distribution nor suffix-specific prices.
-- Never use these as medians, circulate them to peers or put them in history.
function Market.Preview(house, at, prices)
    if Market.Native() and next(prices) then previews[house] = {at=at, prices=prices} end
end

local function Preview(house)
    local snapshot = previews[house]
    if Market.Native() and snapshot and GetServerTime() - snapshot.at < 900 then return snapshot end
end

function Market.Configure(mode)
    local wasNative = Market.Native()
    options.auctionMode = mode
    local db = _G.AuctionDB
    external = nil
    if mode == "Automatic" and db and db.sv and db.LastPrice and db.SavedHouse and db.PlayerHouse then
        external = db
        if db.Listen and not observed[db] then
            observed[db] = true
            local function Refresh()
                if external == db then
                    Market.Changed()
                    addon.AuctionPeers.Offer()
                end
            end
            for _, event in ipairs({"LOGIN","SCAN_DATA","SCAN_TOTALS","SCAN_LINKS","HISTORY_MERGED"}) do
                db:Listen(event, Refresh)
            end
        end
    end
    if not Market.Native() then addon.AuctionScan.Cancel()
    elseif not wasNative then addon.AuctionScan.Resume() end
    addon.AuctionPeers.Reset()
    Market.Changed()
end

function Market.ProviderLoaded()
    if Market.Mode() == "Automatic" and _G.AuctionDB and _G.AuctionDB.sv and external ~= _G.AuctionDB then
        Market.Configure("Automatic")
    end
end

local function AddProfit(tip, spell, id, key, house)
    local details = addon.ProfessionKnowledge.SaleDetails(spell, id)
    if not details then return end
    local craft = addon.GuildCrafting
    local sale = craft.SaleEstimate(details, craft.SaleContext(house), key)
    if not sale then return end
    local label = "Est. profit per craft"
    if not sale.profit then
        tip:AddDoubleLine(label, sale.reason, .6,.9,1, .8,.8,.8)
        return
    end
    local profit = sale.profit
    local amount = profit == 0 and "Break even" or (profit < 0 and "-" or "+") .. Market:Money(math.abs(profit))
    local color = profit < 0 and "|cffff8585" or profit > 0 and "|cff8fe3a1" or "|cffffffff"
    tip:AddDoubleLine("Materials per craft", Market:Money(sale.cost), .6,.9,1)
    tip:AddDoubleLine(("AH cut (%d%%)"):format(sale.cut), Market:Money(sale.fee), .6,.9,1)
    tip:AddDoubleLine(label, color .. amount .. "|r", .6,.9,1)
end

local function AddPrices(tip, id, link, house, recipe)
    addon.AuctionGraph.Observe(id, link)
    -- AuctionDB adds its own lines to item tooltips, but recipe rows use plain text.
    if external and not recipe and not Shared(house) then return end
    local suffix = Market:SuffixKey(link)
    local key = suffix or id
    local row, confidence = Market:Quote(key,house,true)
    if suffix and not row and not confidence then
        key = id
        row,confidence = Market:Quote(key,house,true)
    end
    if confidence then
        local colors = {Verified="55ff77",High="55ff77",Moderate="ffdd44",Unverified="ff9933",Suspicious="ff5555"}
        tip:AddDoubleLine("AH confidence","|cff"..colors[confidence]..confidence.."|r",.6,.9,1)
        if confidence == "Suspicious" then return end
    end
    if not row then
        local snapshot = Preview(house)
        local low = snapshot and snapshot.prices[id]
        if low then
            tip:AddDoubleLine("AH browse min (" .. Market:Age(snapshot.at) .. " ago)", Market:Money(low), .6,.9,1)
        elseif recipe then
            tip:AddDoubleLine("Auction House", "No buyout recorded", .6,.9,1)
        end
        return
    end
    if external and not recipe and row[5] ~= true then return end
    local source = row[5] and "Peer AH" or house == "Neutral" and "Neutral AH" or "AH"
    tip:AddDoubleLine(("%s min (%s ago, %d listed)"):format(source, Market:Age(row[1]), row[4]), Market:Money(row[2]), .6,.9,1)
    tip:AddDoubleLine(source .. " median", Market:Money(row[3]), .6,.9,1)
    if recipe then AddProfit(tip, recipe, id, key, house) end
    if external then return end
    local low, median = {}, {}
    for _, point in ipairs(Market:DailyHistory(key, house) or {}) do
        if GetServerTime() - point[1] < DAY * 30 then
            low[#low+1], median[#median+1] = point[2], point[3]
        end
    end
    if #low > 1 then
        table.sort(low)
        table.sort(median)
        local mid = math.ceil(#low / 2)
        tip:AddDoubleLine("AH 30 days", Market:Money(low[mid]) .. " - " .. Market:Money(median[mid]), .6,.9,1)
    end
end

local function Tooltip(tip, data)
    if tip ~= GameTooltip or not Market.Enabled() or not Read(data) or (_G.issecrettable and _G.issecrettable(data))
        or (tip.IsForbidden and tip:IsForbidden()) then return end
    local id, link = Read(data.id), Read(data.hyperlink)
    if type(id) ~= "number" and type(link) == "string" then id = tonumber(link:match("item:(%d+)")) end
    local house = addon.AuctionScan.House() or Market:PlayerHouse()
    if type(id) ~= "number" or not house then return end
    AddPrices(tip, id, link, house)
    if addon.AuctionGraph.RefreshClick then addon.AuctionGraph.RefreshClick() end
end

local function PublicTable(value)
    return type(Read(value)) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

-- The recipe list supplies the hovered row, which can differ from the
-- selected craft. Its own OnLeave hides GameTooltip when the pointer moves.
local function RecipeTooltip(_, button, data)
    local tip = GameTooltip
    if not Market.Enabled() or not tip or (tip.IsForbidden and tip:IsForbidden())
        or not Read(button) or not PublicTable(data) or not PublicTable(data.recipeInfo) then return end
    local spell, name = Read(data.recipeInfo.recipeID), Read(data.recipeInfo.name)
    if type(spell) ~= "number" or spell <= 0 or type(name) ~= "string" then return end
    local id, link = addon.ProfessionKnowledge.RecipeOutput(spell)
    if not id then return end
    local house = addon.AuctionScan.House() or Market:PlayerHouse()
    if not house then return end
    tip:SetOwner(button, "ANCHOR_RIGHT")
    tip:SetText(name)
    AddPrices(tip, id, link, house, spell)
    tip:Show()
end

function Market.Init(account, settings)
    account.auctions = account.auctions or {}
    store, options = account.auctions, settings
    for key, data in pairs(store) do
        if GetServerTime and GetServerTime() - data.at >= DAY * 30 then store[key] = nil end
    end
    addon.AuctionScan.Init(account)
    addon.AuctionNetwork.Init(account)
    addon.AuctionJournal.Init(account)
    addon.AuctionPeers.Init()
    Market.Configure(Market.Mode())
    addon.AuctionGraph.Init()
    if _G.EventRegistry and _G.EventRegistry.RegisterCallback then
        _G.EventRegistry:RegisterCallback("Professions.RecipeListOnEnter", RecipeTooltip, Market)
    end
    local kind = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if kind and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
        TooltipDataProcessor.AddTooltipPostCall(kind, Tooltip)
    end
end

function Market.ShowDownloads()
    return options.showAuctionDownloads == true
end

function Market.Menu(menu)
    local provider = menu:CreateButton("Price source · " .. Market.Mode())
    for _, mode in ipairs({"Automatic","Native","Disabled"}) do
        provider:CreateRadio(mode, function(value) return Market.Mode() == value end, Market.Configure, mode)
    end
    provider:CreateTitle("Automatic uses AuctionDB when available.")
    local house = Market.Enabled() and (addon.AuctionScan.House() or Market:PlayerHouse())
    if house then
        local data = Market:SavedHouse(house)
        local source = data and data.shared and "Peer" or external and "AuctionDB" or "Native"
        local at = Market.Stamp(data)
        provider:CreateTitle(house .. " · " .. source .. (at > 0 and " · " .. Market:Age(at) .. " ago" or Preview(house) and " · Browse minimums only" or " · No scan"))
    end
    if Market.Native() then menu:CreateTitle(addon.AuctionScan.Status()) end
    if Market.Sharing() then
        local status = addon.AuctionPeers.Status()
        if status then menu:CreateTitle(status) end
    end
    menu:CreateTitle("Auction sharing · Account")
    menu:CreateCheckbox("QuestLoom Auction Network", function() return options.auctionNetwork == true end,
        function()
            if options.auctionNetwork then
                addon.AuctionNetwork.Leave()
                options.auctionRelay = nil
            end
            options.auctionNetwork = not options.auctionNetwork
            addon.AuctionPeers.Reset()
            Market.Changed()
        end)
    menu:CreateTitle("Auction Network shares native prices with your guild and home group.")
    if Market.Sharing() then menu:CreateTitle(addon.AuctionNetwork.Report()) end
    local relay = menu:CreateCheckbox("Allow one-hop graph sharing", function() return options.auctionRelay == true end,
        function()
            options.auctionRelay = not options.auctionRelay
            addon.AuctionPeers.Reset()
            Market.Changed()
        end)
    if relay then relay:SetEnabled(function() return options.auctionNetwork == true end) end
    local progress = menu:CreateCheckbox("Show peer download progress automatically", Market.ShowDownloads, function()
        options.showAuctionDownloads = not Market.ShowDownloads()
        addon.AuctionDownload.PreferenceChanged()
    end)
    if progress then progress:SetEnabled(function() return options.auctionNetwork == true end) end
    if not options.auctionNetwork then menu:CreateTitle("Enable the network to configure sharing and downloads.") end
    if Market.Sharing() then
        menu:CreateButton("View peer download", addon.AuctionDownload.Open)
    end
end
