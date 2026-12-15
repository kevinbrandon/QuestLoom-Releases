local addonName, addon = ...
local Log = {}
addon.ActionLog = Log

local LIMIT, STACK_LIMIT = 12, 3072
local entries, firstBankTaint

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function Text(value)
    return Readable(value) and type(value) == "string" and value ~= ""
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

function Log.ObserveBankType(phase)
    local bank = _G.BankFrame
    local panel = PublicTable(bank) and bank.BankPanel
    if not (PublicTable(panel) and _G.issecurevariable) then return end
    local ok, secure = pcall(_G.issecurevariable, panel, "bankType")
    if not ok or not Readable(secure) then return end
    if secure == true then firstBankTaint = nil end
    if secure == false then firstBankTaint = firstBankTaint or phase end
    return secure == false and firstBankTaint or nil
end

local function Stack()
    if not _G.debugstack then return end
    local ok, trace = pcall(_G.debugstack, 3, 18, 0)
    if ok and Text(trace) then return trace:sub(1, STACK_LIMIT) end
end

local function InBagClick(trace)
    return trace and trace:find("ContainerFrameItemButton_OnClick", 1, true)
        and trace:find("%f[%w_]UseContainerItem%f[^%w_]")
end

local function InventoryTaint(bankPurchase)
    if not _G.issecurevariable then return end
    local findings, checked = {}, 0
    local function Check(object, key, label)
        if not PublicTable(object) then return end
        local ok, secure, owner = pcall(_G.issecurevariable, object, key)
        if not ok or not Readable(secure) or type(secure) ~= "boolean" then return end
        checked = checked + 1
        if not secure then
            local source = Text(owner) and owner:gsub("[%c]", " "):sub(1, 96) or "source unavailable"
            findings[#findings + 1] = (label or key) .. " (" .. source .. ")"
        end
    end

    local bank = _G.BankFrame
    Check(_G, "BankFrame")
    Check(bank, "GetActiveBankType", "BankFrame.GetActiveBankType")
    Check(bank, "BankPanel", "BankFrame.BankPanel")
    local panel = PublicTable(bank) and bank.BankPanel
    Check(panel, "GetActiveBankType", "BankFrame.BankPanel.GetActiveBankType")
    Check(panel, "bankType", "BankFrame.BankPanel.bankType")

    if bankPurchase then
        Check(_G, "ShowUIPanel")
        Check(_G, "OpenAllBags")
        Check(_G, "UpdateContainerFrameAnchors")
        Check(_G.C_Bank, "PurchaseBankTab", "C_Bank.PurchaseBankTab")
        Check(bank, "SetTab", "BankFrame.SetTab")
        Check(bank, "PurchaseFirstSlot", "BankFrame.PurchaseFirstSlot")
        Check(panel, "SetBankType", "BankFrame.BankPanel.SetBankType")
    else
        Check(_G, "ContainerFrameItemButton_OnClick")
        Check(_G, "C_Container")
        Check(_G.C_Container, "UseContainerItem", "C_Container.UseContainerItem")
        Check(_G.ItemButtonUtil, "MarkItemSelectionFromBag", "ItemButtonUtil.MarkItemSelectionFromBag")
        local ok, foci
        if _G.GetMouseFoci then ok, foci = pcall(_G.GetMouseFoci) end
        if ok and PublicTable(foci) then
            for _, focus in ipairs(foci) do
                if PublicTable(focus) and PublicTable(focus.containerFrame) then
                    Check(focus, "bagID", "Bag button.bagID")
                    Check(focus, "GetBagID", "Bag button.GetBagID")
                    Check(focus, "GetID", "Bag button.GetID")
                    break
                end
            end
        end
    end
    if #findings > 0 then return table.concat(findings, ", ") end
    if checked > 0 then return ("%d Lua fields checked, all report secure"):format(checked) end
end

function Log.Init(saved)
    entries = type(saved.blockedUIActions) == "table" and saved.blockedUIActions or {}
    saved.blockedUIActions = entries
    while #entries > LIMIT do table.remove(entries, 1) end
end

function Log.Record(event, blamed, action)
    if not entries or not Readable(blamed) or blamed ~= addonName then return end
    action = Text(action) and action:gsub("[%c]", " "):sub(1, 185) or "Unknown function"
    local combat = InCombatLockdown and InCombatLockdown()
    combat = Readable(combat) and (combat == true or combat == 1)
    local bank, trace = addon.BankWindow.Status(), Stack()
    local bagClickTaint, bankPurchaseTaint, bankTaintPhase
    if InBagClick(trace) then
        local ok, snapshot = pcall(InventoryTaint)
        if ok then bagClickTaint = snapshot end
        bankTaintPhase = Log.ObserveBankType("blocked right-click")
    elseif action == "PurchaseBankTab()" or (trace and trace:find("PurchaseFirstSlot", 1, true)) then
        local ok, snapshot = pcall(InventoryTaint, true)
        if ok then bankPurchaseTaint = snapshot end
        bankTaintPhase = Log.ObserveBankType("blocked bank tab purchase")
    end
    local at = GetServerTime and GetServerTime()
    if not Readable(at) or type(at) ~= "number" then at = time() end
    local last = entries[#entries]
    if last and at >= last.at and at - last.at <= 1 and last.action == action and last.event == event and last.stack == trace
        and last.combat == combat and last.bank == bank and last.bagClickTaint == bagClickTaint
        and last.bankPurchaseTaint == bankPurchaseTaint and last.bankTaintPhase == bankTaintPhase then
        last.at, last.count = at, last.count + 1
    else
        if #entries >= LIMIT then table.remove(entries, 1) end
        entries[#entries + 1] = { event = event, action = action, stack = trace,
            at = at, count = 1, combat = combat, bank = bank, bagClickTaint = bagClickTaint,
            bankPurchaseTaint = bankPurchaseTaint, bankTaintPhase = bankTaintPhase }
    end
end

function Log.LatestAction()
    local entry = entries and entries[#entries]
    if entry and InBagClick(entry.stack) then return "Bag right-click in UseContainerItem()" end
    return entry and entry.action
end

function Log.Report()
    if not entries or #entries == 0 then return "No blocked UI actions recorded for QuestLoom on this character." end
    local lines = {}
    if _G.GetBuildInfo then
        local version, build = _G.GetBuildInfo()
        lines[#lines + 1] = "WoW " .. version .. " · build " .. build
    end
    for index = #entries, 1, -1 do
        local entry = entries[index]
        local timestamp = date("!%Y-%m-%d %H:%M:%S UTC", entry.at)
        local repeats = entry.count > 1 and (" · " .. entry.count .. " occurrences") or ""
        lines[#lines + 1] = string.format("%s · %s%s", timestamp, entry.event, repeats)
        lines[#lines + 1] = entry.action .. " · " .. (entry.combat and "in combat lockdown" or "outside combat lockdown")
            .. " · bank " .. entry.bank
        if entry.bagClickTaint then lines[#lines + 1] = "Bag click taint · " .. entry.bagClickTaint end
        if entry.bankPurchaseTaint then lines[#lines + 1] = "Bank tab taint · " .. entry.bankPurchaseTaint end
        if entry.bankTaintPhase then lines[#lines + 1] = "Bank type taint first observed · " .. entry.bankTaintPhase end
        lines[#lines + 1] = entry.stack or "WoW provided no readable call stack."
        lines[#lines + 1] = ""
    end
    return table.concat(lines, "\n")
end

local function ClearReport()
    if entries then
        for key in pairs(entries) do entries[key] = nil end
    end
    Log.Show()
end

function Log.Show()
    addon.ShowCopyableReport("QuestLoom blocked UI actions", Log.Report(), ClearReport)
end
