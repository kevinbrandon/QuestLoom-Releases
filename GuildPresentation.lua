local _, addon = ...
local View = {}
addon.GuildPresentation = View
local questRequests = {}

local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end
local function PublicTable(value)
    return Plain(value, "table") and not (_G.issecrettable and _G.issecrettable(value))
end

function View.Age(at)
    local now = addon.GuildProfile.ServerTime()
    if not (Plain(at, "number") and now and at <= now) then return "Seen time unknown" end
    local elapsed = now - at
    if elapsed < 60 then return "Now" end
    if elapsed < 3600 then return ("%d min ago"):format(math.floor(elapsed / 60)) end
    if elapsed < 86400 then return ("%d h ago"):format(math.floor(elapsed / 3600)) end
    return ("%d d ago"):format(math.floor(elapsed / 86400))
end

function View.Zone(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return PublicTable(info) and Plain(info.name, "string") and info.name or nil
end

function View.Item(id)
    if not id then return "Item unknown" end
    local api = C_Item
    local name = api and api.GetItemNameByID and api.GetItemNameByID(id)
    local icon = api and api.GetItemIconByID and api.GetItemIconByID(id)
    if not Plain(name, "string") and api and api.GetItemInfo then
        local _, itemIcon
        name, _, _, _, _, _, _, _, _, itemIcon = api.GetItemInfo(id)
        if not (Plain(icon, "number") or Plain(icon, "string")) then icon = itemIcon end
    end
    return Plain(name, "string") and name or "Loading item name…",
        (Plain(icon, "number") or Plain(icon, "string")) and icon or nil
end

function View.Spell(id, missing)
    local api = _G.C_Spell
    local name = api and api.GetSpellName and api.GetSpellName(id)
    local icon = api and api.GetSpellTexture and api.GetSpellTexture(id)
    return Plain(name, "string") and name ~= "" and name or missing,
        (Plain(icon, "number") or Plain(icon, "string")) and icon or nil
end

function View.Recipe(id)
    local name, icon = View.Spell(id)
    if name then return name, icon end
    local trades = _G.C_TradeSkillUI
    if trades and trades.GetRecipeInfo then
        local ok, info = pcall(trades.GetRecipeInfo, id)
        if ok and PublicTable(info) and Plain(info.name, "string") and info.name ~= "" then return info.name, icon end
    end
    return "Recipe #"..id, icon
end

local requestSecond, requests
function View.Quest(id)
    local name = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
    if Plain(name, "string") and name ~= "" then return name end
    local second = math.floor(GetTime and GetTime() or 0)
    if requestSecond ~= second then requestSecond, requests = second, 0 end
    if requests < 16 and not questRequests[id] and C_QuestLog and C_QuestLog.RequestLoadQuestByID then
        questRequests[id], requests = true, requests + 1
        pcall(C_QuestLog.RequestLoadQuestByID, id)
    end
    return "Quest name unavailable"
end

function View.QuestLoaded(id) return questRequests[id] == true end

function View.Faction(id)
    local api = _G.C_Reputation
    local info = api and api.GetFactionDataByID and api.GetFactionDataByID(id)
    local names = { [529] = "Argent Dawn", [609] = "Cenarion Circle", [576] = "Timbermaw Hold",
        [59] = "Thorium Brotherhood", [749] = "Hydraxian Waterlords", [270] = "Zandalar Tribe",
        [87] = "Bloodsail Buccaneers", [910] = "Brood of Nozdormu" }
    return PublicTable(info) and Plain(info.name, "string") and info.name or names[id] or "Unknown faction"
end

local trees = { [1] = { "Arms", "Fury", "Protection" }, [2] = { "Holy", "Protection", "Retribution" },
    [3] = { "Beast Mastery", "Marksmanship", "Survival" }, [4] = { "Assassination", "Combat", "Subtlety" },
    [5] = { "Discipline", "Holy", "Shadow" }, [7] = { "Elemental", "Enhancement", "Restoration" },
    [8] = { "Arcane", "Fire", "Frost" }, [9] = { "Affliction", "Demonology", "Destruction" },
    [11] = { "Balance", "Feral Combat", "Restoration" } }

function View.Build(class, tree)
    if tree == nil or tree == 0 then return "Leveling build" end
    if not trees[class] then return "Build unavailable" end
    local services = addon.GuildServices
    local name = services and services.TalentName and services.TalentName(class, tree)
    return name or trees[class][tree] or "Build unavailable"
end

function View.Class(classID)
    local class = addon.GuildParties.Class(classID)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class.file]
    local names = _G.LOCALIZED_CLASS_NAMES_MALE
    return (class and names and names[class.file]) or (class and class.name) or "Unknown class",
        color and { color.r, color.g, color.b }
end

function View.Presence(row)
    if row.availableNow and row.intent then return "Ready now" end
    if row.availableNow then return "Online" end
    if row.availableThrough then return "Offline · owner online" end
    return "Offline"
end

function View.NameMatches(query, value)
    if not Plain(value, "string") then return false end
    return value:lower():find((query or ""):lower(), 1, true) ~= nil
end

function View.CanWhisper(row)
    return row and not row.alt and (row.availableNow or row.live or row.contactable) and _G.ChatFrameUtil and _G.ChatFrameUtil.SendTell
end

function View.Whisper(row)
    if not View.CanWhisper(row) then return end
    local box = _G.ChatFrameUtil.GetActiveWindow and _G.ChatFrameUtil.GetActiveWindow()
    local text = box and box:GetText()
    if text == nil or (Plain(text, "string") and text == "") then _G.ChatFrameUtil.SendTell(row.name)
    else print("QuestLoom · Finish your current chat draft first.") end
end

function View.Result(key, title, meta, action, options)
    local row = options or {}
    row.key, row.title, row.meta, row.action = key, title, meta, action
    return row
end

function View.Action(label, fn, hint, disabled)
    return { key = label, title = label, meta = hint, wrap = hint ~= nil, action = fn, button = label, disabled = disabled }
end

function View.Check(label, checked, fn, hint, disabled)
    return { key = label, title = label, meta = hint, wrap = hint ~= nil, action = fn,
        checked = not not checked, disabled = disabled }
end
