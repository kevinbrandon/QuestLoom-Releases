local events, lines, options = {}, {}, {}
local playerClass, active, fighting, locked, instance = "HUNTER", true, false, false, "none"
local frame, broadcasts, secret = nil, 0, {}
local guid = {target="A", nameplate1="A", nameplate2="B", nameplate3="C", nameplate4="D", nameplate5=secret}
local plates = {}
for i=1,5 do plates[i] = {namePlateUnitToken="nameplate"..i} end
function _G.issecretvalue(value) return value == secret end
function _G.UnitClass() return playerClass, playerClass end
function _G.UnitGUID(unit) return guid[unit] end
function _G.UnitExists(unit) return unit == "pet" end
function _G.UnitAffectingCombat(unit) return unit ~= "player" or fighting end
function _G.UnitCanAttack(_, unit) return guid[unit] ~= nil end
function _G.UnitIsDeadOrGhost() return false end
function _G.UnitThreatSituation(who, unit)
    if who == "player" and (guid[unit] == "A" or guid[unit] == "B") then return 0 end
    if unit == "nameplate4" then return secret end
end
local attackingPet = false
function _G.UnitIsUnit(token, who) return attackingPet and token == "nameplate3target" and who == "pet" end
function _G.IsInInstance() return instance ~= "none", instance end
_G.C_UnitAuras = {GetPlayerAuraBySpellID=function(spell)
    assert(spell == 5118)
    if active == secret then return secret end
    if active then return {} end
end}
_G.C_NamePlate = {GetNamePlates=function() return plates end}
local function Broadcast() broadcasts = broadcasts + 1 end
_G.C_ChatInfo = {
    PerformEmote=Broadcast, SendChatMessage=Broadcast,
    InChatMessagingLockdown=function() return locked end,
}
_G.DoEmote, _G.SendChatMessage = Broadcast, Broadcast
function _G.CreateFrame()
    assert(not frame)
    frame = {
        RegisterEvent=function(_, event) events[event] = true end,
        RegisterUnitEvent=function(_, event, unit) assert(unit == "player") events[event] = true end,
        UnregisterEvent=function(_, event) events[event] = nil end,
        UnregisterAllEvents=function() events = {} end,
        SetScript=function(self, name, handler) self[name] = handler end,
    }
    return frame
end
local function Fire(event, unit)
    if event == "PLAYER_REGEN_DISABLED" then fighting = true end
    if event == "PLAYER_REGEN_ENABLED" then fighting = false end
    if events[event] then frame:OnEvent(event, unit) end
end
local addon = {QuestCompletionVoice={SocialLine=Broadcast}}
local pack = {
    PlayJoke=function(line)
        assert(not fighting and line and #line < 250)
        lines[#lines+1] = line
        return true
    end,
}
assert(loadfile("SocialReactions.lua"))("QuestLoom", addon)
local social = addon.SocialReactions
social.Init(options)
social.Fishing()
assert(not frame and #lines == 0)
options.fishingPoleJokes = true
social.Fishing()
_G.C_AddOns = {
    IsAddOnLoaded=function(name) return name == "QuestLoomVoices" end,
    GetAddOnLocalTable=function() return {} end,
}
social.Fishing()
_G.C_AddOns.GetAddOnLocalTable = function() error("Unavailable") end
social.Fishing()
_G.C_AddOns.GetAddOnLocalTable = function() return {PlayJoke=function() error("Broken pack") end} end
social.Fishing()
assert(#lines == 0 and broadcasts == 0, "No chat fallback for absent or incompatible voice packs")
_G.C_AddOns.GetAddOnLocalTable = function() return pack end
social.Fishing()
social.Fishing()
assert(#lines == 2 and lines[1] ~= lines[2])
options.cheetahJokes, playerClass = true, "WARRIOR"
social.SettingsChanged()
assert(not frame)
playerClass = "HUNTER"
social.SettingsChanged()
assert(events.PLAYER_REGEN_DISABLED and not events.UNIT_TARGET)
Fire("PLAYER_REGEN_DISABLED")
Fire("UNIT_TARGET", secret)
Fire("UNIT_TARGET", "nameplate2")
Fire("PLAYER_REGEN_ENABLED")
assert(#lines == 2, "Duplicate tokens, other fights and unreadable units do not count")
Fire("PLAYER_REGEN_DISABLED")
attackingPet = true
Fire("UNIT_THREAT_SITUATION_UPDATE", "pet")
Fire("UNIT_TARGET", "nameplate3")
assert(#lines == 2)
active = false
Fire("UNIT_AURA", "player")
Fire("PLAYER_REGEN_ENABLED")
Fire("PLAYER_REGEN_ENABLED")
assert(#lines == 3 and not events.UNIT_TARGET, "Only one reaction after the fight")
Fire("PLAYER_REGEN_DISABLED")
active = secret
Fire("UNIT_AURA", "player")
Fire("PLAYER_REGEN_ENABLED")
assert(#lines == 3)
active, attackingPet = true, false
Fire("PLAYER_REGEN_DISABLED")
active = false
Fire("UNIT_AURA", "player")
guid.target, guid.nameplate1, attackingPet, active = nil, nil, true, true
Fire("UNIT_AURA", "player")
Fire("PLAYER_REGEN_ENABLED")
assert(#lines == 3, "Removing the aspect resets an incomplete count")
guid.target = "A"
Fire("PLAYER_REGEN_DISABLED")
Fire("PLAYER_REGEN_ENABLED")
assert(#lines == 4 and lines[3] ~= lines[4])
Fire("PLAYER_REGEN_DISABLED")
Fire("PLAYER_ENTERING_WORLD")
Fire("PLAYER_REGEN_ENABLED")
Fire("PLAYER_REGEN_DISABLED")
options.cheetahJokes = false
social.SettingsChanged()
Fire("PLAYER_REGEN_ENABLED")
assert(not next(events) and #lines == 4)
locked, instance = true, "party"
social.Fishing()
assert(#lines == 5, "Private audio in a dungeon does not require permission to chat")
locked, instance = false, "pvp"
social.Fishing()
instance = "arena"
social.Fishing()
assert(#lines == 5)
instance = "none"
_G.C_ChatInfo = nil
social.Fishing()
assert(#lines == 6 and broadcasts == 0)
print("Verified private fishing and Cheetah reactions, combat counting and silent fallback")
