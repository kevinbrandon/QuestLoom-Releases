local addon, options, emotes = {}, {}, {}
assert(loadfile("AuraAccess.lua"))("QuestLoom", addon)
local now, combat, chatLock, inRange, known, current = 10, false, false, true, true, "Player-2"
local events, button, active
local nameplate = "Player-2"
local function noop() end
local function region()
    return {SetAllPoints=noop, SetColorTexture=noop, SetPoint=noop, SetSize=noop,
        SetTexture=noop, SetText=function(self, text) self.text = text end}
end
function _G.CreateFrame(kind, _, _, template)
    local frame = {SetScript=function(self, event, fn) self[event] = fn end, RegisterEvent=noop,
        RegisterUnitEvent=function(self, event, unit) self[event] = unit end,
        UnregisterEvent=function(self, event) self[event] = nil end}
    if kind == "Frame" then events = frame
    else
        assert(template == "SecureActionButtonTemplate")
        button = frame
        frame.Hide = function(self) self.shown = false end
        frame.SetAttribute = function(self, key, value) assert(not combat) self[key] = value end
        frame.SetPoint, frame.SetSize, frame.RegisterForClicks, frame.SetHighlightTexture = noop, noop, noop, noop
        frame.CreateTexture, frame.CreateFontString = region, region
    end
    return frame
end
function _G.RegisterStateDriver(frame, state, cond)
    assert(state == "visibility" and cond == "[combat] hide; show")
    button = frame
    frame.shown = true
end
_G.UnregisterStateDriver = noop
function _G.GetTime() return now end
function _G.InCombatLockdown() return combat end
function _G.IsInInstance() return false, "none" end
function _G.UnitIsDeadOrGhost() return false end
function _G.UnitGUID(token)
    if token == "nameplate1" then return nameplate end
    return token == "player" and "Player-1" or current
end
function _G.UnitFullName() return "Ari", "OtherRealm" end
function _G.UnitIsPlayer(unit) return unit ~= "npc" end
function _G.UnitCanAssist(_, unit) return unit ~= "enemy" end
function _G.UnitPowerType() return 0 end
function _G.issecretvalue(value) return value == "private" end
_G.C_UnitAuras = {GetAuraDataByIndex=function(_, i) if i == 1 and active then return {name=active} end end}
_G.C_SpellBook = {IsSpellKnown=function(id) return known and id == 1243 end}
_G.C_Spell = {GetSpellName=function(id) return id == 1243 and "Fortitude" or "Prayer" end,
    IsSpellUsable=function() return true end, GetSpellTexture=function() return 123 end,
    IsSpellInRange=function() return inRange end}
_G.C_ChatInfo = {
    InChatMessagingLockdown=function() return chatLock end,
    PerformEmote=function(token, name, quiet)
        assert(token == "THANK" and quiet and name == nil)
        emotes[#emotes+1] = _G.UnitGUID("target")
        return true
    end,
}
local mockMath = setmetatable({}, {__index = math})
local chunk = assert(loadfile("BuffThanks.lua"))
setfenv(chunk, setmetatable({math=mockMath}, {__index=_G}))("QuestLoom", addon)
local thanks = addon.BuffThanks
thanks.Init(options)
assert(not events and not options.autoThankBuffs)
options.autoThankBuffs = true
thanks.SettingsChanged()
assert(events.UNIT_AURA == "player")
local function buff(source, duration, full)
    local aura = {isHelpful=true, duration=duration or 1800, sourceUnit=source}
    events:OnEvent("UNIT_AURA", "player", {addedAuras={aura}, isFullUpdate=full})
end
do
    local api, reads = _G.C_UnitAuras, 0
    _G.C_UnitAuras = {GetAuraDataByIndex=function() reads = reads + 1 end}
    _G.C_Secrets = {ShouldAurasBeSecret=function() return true end}
    thanks.SettingsChanged()
    events:OnEvent("PLAYER_ENTERING_WORLD")
    events:OnEvent("PLAYER_REGEN_ENABLED")
    buff("target", 1800, true)
    buff("target")
    assert(reads == 0 and #emotes == 0 and not button, "Skip secret aura reads and return buff offers")
    _G.C_Secrets, _G.C_UnitAuras = nil, api
end
buff("target", 1800, true)
buff("player")
buff("npc")
buff("enemy")
buff(nil)
buff("private")
buff("target", 10)
buff("target", "private")
chatLock = true
buff("target")
chatLock, combat = false, true
buff("target")
assert(not button and #emotes == 0)
combat = false
buff("target")
assert(#emotes == 1 and emotes[1] == "Player-2" and button.shown and button.type == "spell" and button.unit == "target"
    and button.spell == "Fortitude" and button.label.text:find("Ari"))
current = "Player-3"
button:PreClick()
assert(not button.type and not button.shown, "Do not cast on a different player")
buff("target")
current, now = "Player-2", 15
buff("target")
assert(#emotes == 1, "Throttle rapid buffs and repeated buffs from one player")
now, active = 80, "Prayer"
buff("target")
assert(#emotes == 2 and not button.shown, "Skip equivalent group buffs")
now, active, inRange = 150, nil, false
buff("target")
assert(#emotes == 3 and not button.shown)
now, inRange, known = 220, true, false
buff("target")
assert(#emotes == 4 and not button.shown)
now, known, current = 290, true, "Player-3"
buff("nameplate1")
local target = button
assert(target.shown and target.type == "target" and target.unit == "nameplate1"
    and target.label.text:find("Ari") and #emotes == 4, "Wait for the player to select the caster")
current = "Player-4"
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(target.shown and #emotes == 4, "Do not thank an unrelated target")
target:PreClick()
current = _G.UnitGUID(target.unit)
events:OnEvent("PLAYER_TARGET_CHANGED")
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(not target.shown and button ~= target and #emotes == 5 and emotes[5] == nameplate)
button:PreClick()
assert(button.type == "spell" and button.unit == "nameplate1")
button:PostClick("LeftButton", false)
assert(not button.shown and not button.type)
now = 360
buff("target")
now = now + 13
button:OnUpdate()
assert(not button.shown)
now, current = 430, nil
buff("nameplate1")
assert(target.shown and #emotes == 6, "No untargeted thanks")
nameplate = "Player-5"
target:PreClick()
assert(not target.shown and not target.type, "Never select a reused nameplate")
buff("nameplate1")
current, nameplate = nameplate, "Player-6"
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(#emotes == 7 and emotes[7] == "Player-5" and button.unit == "target",
    "The selected caster remains identifiable if the source token changes during targeting")
button:PostClick("LeftButton", false)
current, now = nil, now + 5
buff("nameplate1")
now = now + 13
target:OnUpdate()
current = nameplate
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(not target.shown and #emotes == 7, "An expired prompt cannot thank a later target")
current = nil
buff("nameplate1")
chatLock, current = true, nameplate
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(not target.shown and #emotes == 7, "Recheck chat restrictions after switching targets")
chatLock = false
buff("target")
assert(#emotes == 8 and button.type == "spell", "Only successful thanks start the cooldown")
combat, options.autoThankBuffs = true, false
thanks.SettingsChanged()
assert(not events.UNIT_AURA)
combat = false
events:OnEvent("PLAYER_REGEN_ENABLED")
assert(not button.shown and not button.unit)
print("Verified target-first thanks, stale targets, throttling, return buffs, expiration and combat cleanup")

-- A passing druid can have a readable caster GUID but no friendly unit
-- token. Resolve the emote by name while leaving an unrelated target alone.
local druid, available, later = "Player-Druid",true,nil
local thorns = {name="Thorns", auraInstanceID=51, duration=600, isHelpful=true}
local mark = {name="Mark of the Wild", auraInstanceID=52, duration=1800, isHelpful=true}
local list = {}
_G.C_Timer = {After=function(_,fn) later=fn end}
_G.C_UnitAuras.GetAuraDataByIndex=function(unit,i) if unit=="player" then return list[i] end end
_G.C_UnitAuras.GetAuraCasterGUID=function(unit,id)
    assert(unit=="player")
    if id==51 or id==52 then return druid end
end
_G.UnitNameFromGUID=function(guid)
    if guid=="Player-Druid" and available then return "Test Druid","Realm" end
end
_G.C_ChatInfo.PerformEmote=function(token, name, quiet)
    assert(token=="THANK" and quiet)
    emotes[#emotes+1]=name or "unexpected"
    return false
end
current, now, options.autoThankBuffs = "Player-Unrelated",600,true
thanks.SettingsChanged()
local function pair()
    thorns.expirationTime,mark.expirationTime=now+600,now+1800
    list={thorns,mark}
end
pair()
events:OnEvent("UNIT_AURA","player",{addedAuras={thorns}})
events:OnEvent("UNIT_AURA","player",{addedAuras={mark}})
assert(#emotes==9 and emotes[9]=="Test Druid" and current=="Player-Unrelated" and not button.shown)
now=now+65
events:OnEvent("UNIT_AURA","player",{isFullUpdate=true})
assert(#emotes==9,"Old buffs on a full update must be silent")
pair()
events:OnEvent("UNIT_AURA","player",{updatedAuraInstanceIDs={51,52}})
assert(#emotes==10 and emotes[10]=="Test Druid","Refresh an existing instance and thank once")
now=now+65
pair()
events:OnEvent("PLAYER_ENTERING_WORLD")
events:OnEvent("UNIT_AURA","player")
assert(#emotes==10,"Entering the world must baseline existing buffs")
now=now+65
pair()
events:OnEvent("UNIT_AURA","player")
assert(#emotes==11 and emotes[11]=="Test Druid","A fresh buff is detectable without an incremental payload")
now=now+65
available=false
pair()
events:OnEvent("UNIT_AURA","player",{addedAuras=list})
assert(later and #emotes==11)
available=true
later()
assert(#emotes==12 and emotes[12]=="Test Druid","Retry a delayed player name once available")
now=now+65
for _,invalid in ipairs({"Player-1","Creature-Other","private"}) do
    druid=invalid
    events:OnEvent("UNIT_AURA","player",{addedAuras=list})
end
assert(#emotes==12)
druid,available="Player-Druid",false
events:OnEvent("UNIT_AURA","player",{addedAuras=list})
options.autoThankBuffs=false
thanks.SettingsChanged()
available=true
later()
assert(#emotes==12,"Disabling thanks cancels pending lookups")
print("Verified direct druid thanks without selection, refreshed buffs, silent baselines and name retries")

-- A priest may only have a higher rank in the book. The passer-by
-- has a name but no usable token until the player selects them.
local hint = region()
function hint:Show() self.shown = true end
function hint:Hide() self.shown = false end
_G.UIParent = {CreateFontString=function() return hint end}
_G.C_SpellBook.FindSpellBookSlotForSpell = function(name) if name == "Fortitude" then return 8 end end
known, options.autoThankBuffs, now = false, true, now+65
thanks.SettingsChanged()
pair()
events:OnEvent("UNIT_AURA","player",{addedAuras=list})
assert(hint.shown and hint.text:find("Test Druid") and not button.shown)
current = "Player-Wrong"
later()
assert(hint.shown and not button.shown)
current, inRange = druid, false
later()
assert(not hint.shown and not button.shown)
inRange = true
later()
assert(button.shown and button.unit == "target" and button.spell == "Fortitude" and #emotes == 13)
current = "Player-Wrong"
button:PreClick()
assert(not button.shown, "Late selection still requires the same caster on click")
now = now+65
pair()
events:OnEvent("UNIT_AURA","player",{addedAuras=list})
assert(hint.shown)
now, current = now+13, druid
later()
assert(not hint.shown and not button.shown, "Don't extend the original deadline while retrying")
now, current = now+65, "Player-Wrong"
pair()
events:OnEvent("UNIT_AURA","player",{addedAuras=list})
assert(hint.shown)
combat, current = true, druid
later()
assert(not hint.shown and not button.shown)
combat, options.autoThankBuffs = false, false
thanks.SettingsChanged()
print("Verified delayed caster, higher spell rank, range recovery, wrong targets, expiration and combat cancellation")

-- The same player can be a group member, a nameplate and a target.
local levels = {["Player-Guest"]=17, ["Player-Friend"]=14, ["Player-Stranger"]=11}
local range, groupRange, hidden = 1600, false, false
local reactions = {}
current, nameplate = "Player-Stranger", "Player-Guest"
function _G.UnitGUID(unit)
    if unit == "player" then return "Player-1" end
    if unit == "nameplate1" then return nameplate end
    if unit == "target" then return current end
    if unit == "party1" then return "Player-Guest" end
    if unit == "npc" then return "Creature-Other" end
end
function _G.UnitLevel(unit) return levels[UnitGUID(unit)] end
function _G.UnitNameFromGUID(guid) if guid == "Player-Guest" then return "Test Guest" end end
function _G.UnitDistanceSquared() return range, range ~= nil end
function _G.UnitInRange() return groupRange, groupRange end
function _G.UnitIsVisible() return not hidden end
function _G.GetNumGroupMembers() return 2 end
_G.C_NamePlate = {GetNamePlates=function() return {{namePlateUnitToken="nameplate1"}} end}
_G.C_ChatInfo.PerformEmote = function(token, name, quiet)
    assert(quiet and (token == "CLAP" or token == "CHEER"))
    reactions[#reactions+1] = {token, name or current}
    return true
end
local function Level(unit, value)
    levels[UnitGUID(unit)] = value
    events:OnEvent("UNIT_LEVEL", unit)
end
options.nearbyLevelEmote = "CLAP"
thanks.SettingsChanged()
assert(not events.UNIT_AURA and not options.autoThankBuffs)
Level("nameplate1", 17)
Level("player", 19)
Level("npc", 15)
events:OnEvent("UNIT_LEVEL", "private")
assert(#reactions == 0, "Login, unchanged levels, self and non-players stay silent")
Level("nameplate1", 18)
Level("party1", 18)
assert(#reactions == 1 and reactions[1][1] == "CLAP" and reactions[1][2] == "Test Guest")
assert(current == "Player-Stranger", "The named emote must not use the unrelated target")
range = 1601
Level("nameplate1", 19)
range, hidden = 400, true
Level("nameplate1", 20)
hidden, combat = false, true
Level("nameplate1", 21)
combat, chatLock = false, true
Level("nameplate1", 22)
chatLock, range = false, nil
Level("nameplate1", 23)
Level("nameplate1", "private")
assert(#reactions == 1, "Skip distant, invisible, combat, locked and unknown-range players")
options.nearbyLevelEmote = "CHEER"
levels["Player-Guest"] = 23
thanks.SettingsChanged()
groupRange = true
Level("party1", 24)
assert(#reactions == 2 and reactions[2][1] == "CHEER" and reactions[2][2] == "Test Guest")
nameplate = "Player-Friend"
events:OnEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
Level("nameplate1", 15)
assert(button.shown and button.type == "target" and button.unit == "nameplate1" and #reactions == 2)
nameplate = "Player-Guest"
button:PreClick()
assert(not button.shown and #reactions == 2, "A recycled nameplate cannot redirect a queued cheer")
nameplate = "Player-Friend"
Level("nameplate1", 16)
assert(button.shown and #reactions == 2)
current = nameplate
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(not button.shown and #reactions == 3 and reactions[3][2] == "Player-Friend")
Level("target", 17)
assert(#reactions == 4 and reactions[4][2] == "Player-Friend")
options.nearbyLevelEmote = nil
thanks.SettingsChanged()
Level("target", 18)
assert(#reactions == 4)
print("Verified nearby level-ups, named clap and cheer targets, secure selection, range and duplicate guards")

local rolls = 0
mockMath.random = function(n)
    assert(n == 2)
    rolls = rolls + 1
    return rolls
end
options.nearbyLevelEmote = "RANDOM"
thanks.SettingsChanged()
Level("party1", 25)
Level("party1", 25)
assert(rolls == 1 and reactions[5][1] == "CLAP" and reactions[5][2] == "Test Guest")
current = "Player-Stranger"
Level("nameplate1", 19)
assert(rolls == 2 and button.shown and button.label.text:find("Target & cheer", 1, true))
button:PreClick()
assert(button.shown)
current = nameplate
events:OnEvent("PLAYER_TARGET_CHANGED")
assert(rolls == 2 and #reactions == 6 and reactions[6][1] == "CHEER" and reactions[6][2] == current)
mockMath.random = nil
print("Verified one random reaction per level-up, including during secure targeting")
