-- Simulate independent QuestLoomDB files and the same account SavedVariables
-- across logins. No client or guild traffic is needed.
local addon = {}
for _,name in ipairs({"GuildManifest","GuildProfile","GuildWire","GuildTransport","GuildCache","GuildConsent","GuildExchange"}) do
    assert(loadfile(name..".lua"))("QuestLoom",addon)
end
local C,X,W = addon.GuildConsent,addon.GuildExchange,addon.GuildWire
local function Clone(t)
    if type(t) ~= "table" then return t end
    local result = {}
    for k,v in pairs(t) do result[k]=Clone(v) end
    return result
end
local guild, other = "Guild\031Home\031101", "Guild\031Home\031102"
local account, files, settings = {}, {}
local now = 1800000000
GetTime = function() return 10 end
GetServerTime = function() return now end
addon.GuildRoster = { ClubID=function() end }
addon.GuildFinder = { GuildSettings=function() return settings end }
addon.GuildCapture = {
    Update=function(scope) return {scope=scope,dictionary=W.dictionary,sections={}} end,
    Saved=function(record) return record end,
}
local entries = {}
addon.CharacterStorage = {Account=function() return account end, Characters=function() return entries end}
local function Login(id,key)
    X.Init(function() end)
    account,files=Clone(account),Clone(files)
    files[id] = files[id] or {}
    settings = addon.GuildProfile.Settings(files[id],key)
    local roster = {}
    entries = {}
    for _,who in ipairs({"Mage","Paladin","Hunter","Newcomer","Peer"}) do
        roster[who] = {identity=who,current=who==id,alt=who~=id and who~="Peer"}
        local scan = {scope=X.Scope(key),dictionary=W.dictionary,sections={
            recipes={{raw="197:"..W.IDs({2963}),at=now,pages=1}}
        }}
        entries[#entries+1]={key=who,record=scan}
    end
    X.Roster(key,roster,true)
    return assert(X.Current())
end
local e = Login("Paladin",guild)
for _,name in ipairs(W.order) do
    if name=="outfit" or name=="training" then assert(not settings.grants.Paladin[name])
    else assert(C.Audience(settings,"Paladin",name)==(name=="compare" and "S" or "D"),name) end
end
assert(not C.Choices(settings).Mage and not settings.grants.Hunter and not settings.sendRelay)
-- Upgrade the previous default once without re-enabling an opt-out.
do
    local prior = Clone(account)
    local policy = prior.guildSharing[X.Scope(guild)]
    policy.progressConfigured,policy.choices.Paladin.progress = nil,nil
    local prefs = Clone(settings)
    prefs.grants.Paladin.progress = nil
    local custom,partial = Clone(prior),Clone(prefs)
    custom.guildSharing[X.Scope(guild)].choices.Paladin.recipes = nil
    C.Bind(partial,custom,X.Scope(guild),"Paladin",now)
    assert(not C.Audience(partial,"Paladin","progress"))
    C.Bind(prefs,prior,X.Scope(guild),"Paladin",now)
    assert(C.Audience(prefs,"Paladin","progress")=="D")
    C.Set(prefs,"Paladin","Paladin","progress","Private",false,now)
    C.Bind(prefs,prior,X.Scope(guild),"Paladin",now)
    assert(not C.Audience(prefs,"Paladin","progress"))
end
-- Upgrade the old full profile once, honoring saved choices and legacy withdrawals.
do
    local prior,prefs = Clone(account),Clone(settings)
    local scope = X.Scope(guild)
    local policy = prior.guildSharing[scope]
    policy.suppliesConfigured,policy.choices.Paladin.supplies,prefs.grants.Paladin.supplies = nil,nil,nil
    local custom,partial = Clone(prior),Clone(prefs)
    custom.guildSharing[scope].choices.Paladin.progress = nil
    C.Bind(partial,custom,scope,"Paladin",now)
    assert(not C.Audience(partial,"Paladin","supplies"))
    local withdrawn,private = Clone(prior),Clone(prefs)
    private.revoked["Paladin:supplies"] = {untilAt=now+100}
    C.Bind(private,withdrawn,scope,"Paladin",now)
    assert(not C.Audience(private,"Paladin","supplies"))
    C.Bind(prefs,prior,scope,"Paladin",now)
    assert(C.Audience(prefs,"Paladin","supplies")=="D")
    C.Set(prefs,"Paladin","Paladin","supplies","Private",false,now)
    prefs.revoked = {}
    C.Bind(prefs,prior,scope,"Paladin",now)
    assert(not C.Audience(prefs,"Paladin","supplies"))
end
-- A single private category must survive the next login without disabling others.
C.Set(settings,e.origin,"Paladin","recipes","Private",false,now)
C.Set(settings,e.origin,"Mage","recipes","Direct",true,now)
C.Set(settings,e.origin,"Mage","compare","Direct",false,now)
C.Set(settings,e.origin,"Paladin","zone","Direct",false,now)
X.Scan()
local _,offer = next(e.inventory)
assert(offer.subject=="Mage" and offer.origin=="Paladin" and offer.audience=="D")
local publisher,epoch = settings.publisher,settings.grants.Mage.recipes.epoch
local serial = settings.serial
Login("Paladin",guild)
assert(settings.serial==serial and settings.publisher==publisher and settings.grants.Mage.recipes.epoch==epoch)
assert(C.Audience(settings,"Mage","compare")=="S")
assert(not C.Audience(settings,"Paladin","recipes") and C.Audience(settings,"Paladin","exact")=="D")
e = Login("Mage",guild)
assert(e.origin=="Mage" and settings.publisher~=publisher)
assert(not C.Audience(settings,"Mage","exact"),"Do not broaden choices already made for this alt")
assert(C.Audience(settings,"Mage","recipes")=="D" and C.Audience(settings,"Mage","compare")=="S")
assert(C.Choices(settings).Paladin.zone and not settings.grants.Paladin, "An unrelated alt must not be linked")
local magePublisher = settings.publisher
C.Set(settings,e.origin,"Mage","recipes","Direct",false,now)
Login("Paladin",guild)
assert(C.Audience(settings,"Mage","recipes")=="S" and settings.publisher==publisher)
assert(settings.revoked["Mage:recipes"].epoch==epoch and settings.grants.Mage.recipes.epoch>epoch)
assert(C.Audience(settings,"Paladin","zone")=="S")
e = Login("Hunter",guild)
assert(not next(e.inventory) and settings.grants.Hunter and not settings.grants.Mage and not settings.grants.Paladin)
assert(C.Choices(settings).Mage.recipes.mode=="Direct" and not C.Choices(settings).Mage.recipes.retain)
C.Withdraw(settings,e.origin,"Mage",now)
assert(not next(settings.revoked), "A non-publisher should not announce a link by withdrawing")
Login("Mage",guild)
assert(settings.publisher==magePublisher and not settings.grants.Mage and settings.revoked["Mage:recipes"])
e = Login("Paladin",guild)
assert(not settings.grants.Mage and not next(e.inventory) and settings.grants.Paladin)
e = Login("Paladin",other)
assert(C.Audience(settings,"Paladin","recipes")=="D" and not C.Choices(settings).Mage,
    "Each guild has independent defaults and no inherited links")
C.Set(settings,e.origin,"Mage","basic","Direct",true,now)
e = Login("Mage",guild)
assert(not C.Choices(settings).Mage)
C.Withdraw(settings,e.origin,nil,now)
assert(not next(C.Choices(settings)))
Login("Paladin",guild)
assert(not next(settings.grants))
Login("Newcomer",guild)
assert(not next(settings.grants), "Withdraw all also blocks defaults for new characters in this guild")
Login("Mage",other)
assert(C.Audience(settings,"Mage","basic")=="D")
-- A legacy grant is adopted only on first contact. Later copies can never
-- overwrite an explicit choice, even when the last category was withdrawn.
local old = {}
C.Init(old,now)
C.Set(old,"Paladin","Mage","recipes","Direct",true,now)
local legacy,stale = {},Clone(old)
local unseen = Clone(old)
C.Withdraw(settings,"Mage",nil,now)
C.Bind(unseen,Clone(account),X.Scope(other),"Paladin",now)
assert(not next(C.Choices(unseen)) and not next(unseen.grants) and unseen.revoked["Mage:recipes"])
-- A saved forwarding choice cannot bypass the logged-in sender's switches.
local sender,owner,relay = {sendRelay=true,allowHints=true},{sendRelay=true},{}
C.Init(sender,now)
C.Bind(sender,relay,"home","Paladin",now)
C.Set(sender,"Paladin","Mage","basic","Guild-wide",false,now)
C.Init(owner,now)
C.Bind(owner,Clone(relay),"home","Mage",now)
assert(C.Choices(owner).Mage.basic.mode=="Guild-wide" and not C.Audience(owner,"Mage","basic"))
owner.allowHints=true
assert(C.Audience(owner,"Mage","basic")=="U")
owner.sendRelay=false
assert(not C.Audience(owner,"Mage","basic"))
C.Bind(old,legacy,"home","Paladin",now)
assert(C.Choices(old).Mage.recipes.retain and old.serial==1)
C.Set(old,"Paladin","Mage","recipes","Private",false,now)
C.Bind(stale,Clone(legacy),"home","Paladin",now)
assert(not next(C.Choices(stale)) and not next(stale.grants) and stale.revoked["Mage:recipes"])
print("Verified account character permissions, per-sender grants, login, withdrawal and guild isolation")
