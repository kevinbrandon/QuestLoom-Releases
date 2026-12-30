local _, addon = ...
local Sounds = {}
addon.QuestOfferSounds = Sounds

-- Forever 1.60.1 file IDs for iQuestLogCloseA and standard creature
-- farewells. Leave greetings, player emotes and the Dialog channel alone.
local closeFile = 567508
local farewells = {
    Dwarf = {
        547822, 547823, 547828, 547836, 547840, 547844, 547845, 547857, 547859, 547862,
        547864, 547867, 547872, 547877, 547881, 547884, 547886, 547896, 547897, 547898,
        547903,
    },
    Gnome = {
        550374, 550377, 550382, 550384, 550389, 550390, 550395, 550398, 550400, 550403,
        550410, 550414, 550415, 550418, 550420, 550434, 550439, 550443, 550444, 550448,
        550450, 550455, 550456, 550461, 550464, 550467, 550469, 550474,
    },
    Goblin = {
        550638, 550645, 550648, 550649, 550650, 550653, 550662, 550663, 550776, 550783,
        550787, 550788, 550791, 550794, 550796, 550798, 550804, 550807, 550808, 550812,
        550814,
    },
    Human = {
        552114, 552118, 552120, 552121, 552126, 552130, 552132, 552138, 552145, 552147,
        552154, 552158, 552159, 552161, 552175, 552180, 552183, 552189, 552199, 552205,
        552208, 552209, 552214, 552218, 552220, 552221, 552223,
    },
    NightElf = {
        556508, 556510, 556512, 556513, 556520, 556524, 556525, 556526, 556530, 556533,
        556547, 556552, 556553, 556554, 556555, 556557, 556559, 556564, 556569, 556571,
        556574, 556577, 556581, 556583, 556587, 556591, 556592, 556593, 556595, 556601,
    },
    Orc = {
        557754, 557758, 557762, 557763, 557771, 557773, 557775, 557778, 557779, 557783,
        557784, 557785, 557787, 557793, 557799, 557803, 557806, 557809, 557814, 557828,
        557831, 557833, 557838, 557841, 557849, 557850, 557851, 557855, 557857,
    },
    Scourge = {
        563089, 563095, 563096, 563098, 563099, 563106, 563108, 563110, 563117, 563119,
        563124, 563125, 563128, 563129, 563132, 563137, 563139, 563140, 563144, 563146,
        563147, 563148, 563152, 563154, 563155, 563165, 563167, 563173, 563176, 563177,
        563178, 563185, 563187, 563189, 563192, 563194, 563196, 563202, 563204, 563205,
    },
    Tauren = {
        561487, 561489, 561491, 561494, 561497, 561507, 561511, 561517, 561518, 561520,
        561528, 561529, 561530, 561537, 561540, 561543, 561546, 561547, 561551, 561555,
        561556, 561564, 561565, 561568, 561571, 561577, 561581, 561582, 561587,
    },
    Troll = {
        562806, 562808, 562809, 562813, 562817, 562828, 562829, 562831, 562832, 562837,
        562839, 562843, 562845, 562847, 562868, 562871, 562874, 562879, 562888, 562897,
        562898, 562899, 562901, 562908, 562909, 562911,
    },
}

local muted, closing, scope
local readingFiles, priorDialog
local dialogKey = "Sound_EnableDialog"
-- Quest page open, accept and writing effects. Close belongs to both
-- the offer and the reading, which can end in either order.
local pageFiles = {567504, 567400, 567396, 567445, 567503}
local closeMuted
local playback = "No reading yet"
local result = "No recorded offer yet"

function Sounds.Report()
    return result .. (closing and " · closing" or muted and " · active" or "") .. "\nNarrator · " .. playback
end

local function Mute(id)
    if not (_G.MuteSoundFile and _G.UnmuteSoundFile) then return false end
    if _G.IsSoundFileMuted and _G.IsSoundFileMuted(id) then return false end
    return pcall(_G.MuteSoundFile, id)
end

local function UpdateClose()
    if muted or readingFiles then
        if not closeMuted then closeMuted = Mute(closeFile) end
    elseif closeMuted then
        pcall(_G.UnmuteSoundFile, closeFile)
        closeMuted = nil
    end
end

local function Dialog()
    local get = _G.C_CVar and _G.C_CVar.GetCVar or _G.GetCVar
    if not get then return end
    local ok, value = pcall(get, dialogKey)
    if ok and not (issecretvalue and issecretvalue(value)) then return tonumber(value) end
end

local function SetDialog(value)
    local set = _G.C_CVar and _G.C_CVar.SetCVar or _G.SetCVar
    if set then pcall(set, dialogKey, value) end
end

-- Keep dialogue quiet through Accept, subsequent greetings and any
-- intervening window changes. Never change the player's volume sliders.
function Sounds.Narrating(active)
    if active and not readingFiles then
        readingFiles = {}
        if Dialog() == 1 then
            priorDialog = 1
            SetDialog(0)
        end
        playback = Dialog() == 0 and "Master · game dialogue off" or "Master · could not mute dialogue"
        for _, id in ipairs(pageFiles) do
            if Mute(id) then readingFiles[#readingFiles + 1] = id end
        end
    elseif not active and readingFiles then
        if priorDialog and Dialog() == 0 then SetDialog(priorDialog) end
        for _, id in ipairs(readingFiles) do pcall(_G.UnmuteSoundFile, id) end
        readingFiles, priorDialog = nil, nil
        playback = "Stopped"
    end
    UpdateClose()
end

function Sounds.Restore()
    if not muted then return end
    for _, id in ipairs(muted) do pcall(_G.UnmuteSoundFile, id) end
    muted, closing, scope = nil, nil, nil
    UpdateClose()
end

function Sounds.Finish()
    if not muted or closing then return end
    -- The NPC farewell can arrive after the local quest window closes.
    local token = {}
    closing = token
    C_Timer.After(1.5, function()
        if closing == token then Sounds.Restore() end
    end)
end

local function VoiceSet(unit)
    local _, race = UnitRace(unit)
    if issecretvalue and issecretvalue(race) then return end
    if farewells[race] then return race end
end

function Sounds.Begin(giver)
    if not (_G.MuteSoundFile and _G.UnmuteSoundFile) then
        result = "Sound muting unavailable"
        return
    end
    local race = VoiceSet("npc")
    if not race and giver then
        local target = UnitGUID("target")
        if not (issecretvalue and issecretvalue(target)) and target == giver then race = VoiceSet("target") end
    end
    if muted and scope == race then
        closing = nil
        return
    end
    Sounds.Restore()
    muted, scope = {}, race
    UpdateClose()
    -- NPCs can have no race token. In that case cover every standard
    -- farewell set for this interaction, without silencing other dialogue.
    for name, files in pairs(farewells) do
        if not race or name == race then
            for _, id in ipairs(files) do
                if Mute(id) then muted[#muted + 1] = id end
            end
        end
    end
    result = (race or "All standard races") .. " · " .. #muted .. " file mutes requested"
end
