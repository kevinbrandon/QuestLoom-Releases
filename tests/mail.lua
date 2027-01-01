local addon = {}
assert(loadfile("CharacterStorage.lua"))("QuestLoom",addon)
assert(loadfile("CharacterMail.lua"))("QuestLoom",addon)
local mail, storage = addon.CharacterMail,addon.CharacterStorage
local now, key, name, surname, realm = 500000, "one", "Test", "One", "Realm"
local secret = {}
issecretvalue = function(v) return v == secret end
GetServerTime = function() return now end
UnitGUID = function() return key end
UnitFullName = function() return name,surname end
_G.GetRealmName = function() return realm end
date = os.date
local ticker, send, callback, before, work, address
C_Timer = {
    NewTicker=function(delay,fn) assert(delay==60) ticker=fn end,
    After=function(_,fn) work=fn end,
}
CreateFrame=function()
    return {RegisterEvent=function() end,SetScript=function(_,_,fn) callback=fn end}
end
_G.SendMail=function() end
hooksecurefunc=function(target,fn) assert(target=="SendMail") send=fn end
_G.SendMailMailButton={HookScript=function(_,kind,fn) assert(kind=="PreClick") before=fn end}
_G.SendMailNameEditBox={GetText=function() return address end}
local items, cod = true,0
_G.GetSendMailItem=function(i)
    if items and i==3 then return "Test bolt",42,31,2,1 end
end
_G.GetSendMailItemLink=function(i) if items and i==3 then return "item:42" end end
_G.GetSendMailCOD=function() return cod end
local inbox, total = {},0
_G.GetInboxNumItems=function() return #inbox,total end
_G.GetInboxHeaderInfo=function(i)
    local m = inbox[i]
    return nil,nil,secret,secret,m.money or 0,m.cod or 0,m.days,m.id and 1 or nil
end
_G.GetInboxItem=function(i,slot)
    if slot==8 then return "Test bolt",inbox[i].id,31,2,1 end
end
local function fire(event) callback(nil,event) end
local function update()
    fire("MAIL_INBOX_UPDATE")
    local fn = work
    work=nil
    fn()
end
local db = {characters={
    two={name="Test",surname="Two",realm="Realm",realmVerified=true},
    three={name="Test",surname="Two",realm="Other Realm",realmVerified=true},
}}
local alt, other = db.characters.two,db.characters.three
local opts, refresh = {},0
storage.Init(db)
mail.Init(opts)
mail.Listen(function() refresh=refresh+1 end)
assert(mail.Hours()==72 and #mail.Warnings()==0)
fire("MAIL_SHOW")
local function post(to, success)
    address,items=to,true
    fire("MAIL_SEND_INFO_UPDATE")
    before()
    items=false
    fire("MAIL_SEND_INFO_UPDATE")
    send(address)
    fire(success and "MAIL_SEND_SUCCESS" or "MAIL_FAILED")
end
post("Test Two",false)
post("Stranger",true)
post("Test",true)
post(secret,true)
assert(not alt.mail and not other.mail)
post("Test Two",true)
assert(alt.mail.messages[1].items[1].count==2 and alt.mail.messages[1].sent==now)
assert(not other.mail and #mail.Warnings()==0)
post("Test Two",true)
cod=150
post("Test Two-OtherRealm",true)
assert(#mail.Warnings()==1 and mail.Warnings()[1].entry.record==other)
assert(mail.Snapshot(other).containers[1].label:find("COD"))
assert(mail.Snapshot(alt).containers[1].label:find("unconfirmed"))
fire("MAIL_CLOSED")

-- Switch to a character with pending packages. A single visible message
-- consumes only one of two identical sends. A partial scan keeps the rest.
key,surname="two","Two"
storage.Init(db)
fire("MAIL_SHOW")
now=now+4000
inbox,total={{id=42,days=.5}},2
update()
assert(alt.mail.partial and #alt.mail.messages==2 and not alt.mail.messages[1].sent)
assert(mail.HasItem("two",42) and not mail.HasItem("two",43))
assert(not alt.mail.messages[1].sender and not alt.mail.messages[1].subject)
assert(mail.Snapshot(alt).containers[1].items[1].id==42)
assert(#mail.Warnings()==2 and mail.Warnings()[1].entry.key=="two")
inbox[1].days=secret
update()
assert(#alt.mail.messages==2,"Do not replace a good scan on restricted data")
inbox,total={{id=42,days=.5},{money=50,days=2}},2
update()
assert(not alt.mail.partial and #alt.mail.messages==2 and #mail.Warnings()==3)
assert(mail.Snapshot(alt).containers[2].label:find("50c"))
mail.SetHours(6)
assert(#mail.Warnings()==0 and opts.mailWarningHours==6)
local previous = refresh
now=now+21600
ticker()
assert(refresh>previous and #mail.Warnings()==1 and mail.Warnings()[1].remaining=="6h 0m")
mail.SetHours(0)
assert(#mail.Warnings()==0)
mail.SetHours(72)
inbox,total={},0
update()
assert(#mail.Warnings()==1 and mail.Warnings()[1].entry.record==other)
assert(#alt.mail.messages==0 and not mail.HasItem("two",42))
fire("MAIL_CLOSED")
now=now+4*86400
assert(#mail.Warnings()==0 and mail.Snapshot(other).containers[1].label:find("No known"))
print("Verified mail tracking, partial inboxes, delivery matching and account-wide expiry warnings")

do
    assert(loadfile("GuildRoster.lua"))("QuestLoom",addon)
    local roster = {["fern leaf"]={identity="fern"}, ["fern other"]={identity="other"},
        ["ambiguous"]={identity="ambiguous",ambiguous=true}}
    addon.GuildFinder = { GuildRoster=function() return "guild", roster end }
    C_Item = {GetItemInfoInstant=function(id) return id,nil,nil,nil,nil,id==42 and 7 or 9 end}
    local oldItem = _G.GetSendMailItem
    _G.GetSendMailItem = function(i)
        if items and (i==1 or i==5) then return "Recipe",100+i,31,1,1 end
        return oldItem(i)
    end
    fire("MAIL_SHOW")
    cod = 0
    post("Fern Leaf",false)
    post("Ambiguous",true)
    post("Fern Leaf-WrongRealm",true)
    assert(not next(db.mailedGuildRecipes))
    post("Fern Leaf-Realm",true)
    assert(mail.HasItem("fern",101) and mail.HasItem("fern",105) and not mail.HasItem("fern",42))
    assert(not mail.HasItem("other",101) and #mail.Warnings()==0)
    -- A final address change must not credit the original suggestion.
    address,items,cod = "Fern Leaf",true,100
    fire("MAIL_SEND_INFO_UPDATE")
    before()
    send("Fern Other")
    fire("MAIL_SEND_SUCCESS")
    assert(mail.HasItem("other",101))
    now = now + 3*86400
    ticker()
    assert(not mail.HasItem("other",101) and mail.HasItem("fern",101))
    now = now + 27*86400
    ticker()
    assert(not next(db.mailedGuildRecipes))
    print("Verified recipe-only guild mail, multiple attachments, recipient edits, failures and expiry")
end

do
    fire("MAIL_CLOSED")
    work, items, cod = nil, false, 0
    local function field()
        return {text="", GetText=function(self) return self.text end, SetText=function(self,s) self.text=s end}
    end
    local to, title, body = field(), field(), field()
    _G.SendMailNameEditBox, _G.SendMailSubjectEditBox, _G.SendMailBodyEditBox = to,title,body
    _G.MailFrame = {IsShown=function() return true end}
    _G.MailFrameTab2 = {IsShown=function() return true end}
    local visible = false
    _G.SendMailFrame = {IsShown=function() return visible end}
    _G.MailFrameTab_OnClick = function(tab,id)
        assert(tab==_G.MailFrameTab2 and id==2)
        visible=true
    end
    _G.SendMail = function() error("QuestLoom must never send the mail") end
    local function flush()
        local task = assert(work)
        work=nil
        task()
    end
    local function reset()
        to.text,title.text,body.text="","",""
    end
    local function visit()
        fire("MAIL_CLOSED")
        visible=false
        fire("MAIL_SHOW")
        flush()
    end
    mail.QueueCraftRequest(71,"Bronze Boots","Fern Leaf")
    mail.QueueCraftRequest(71,"Bronze Boots","Other Maker")
    mail.QueueCraftRequest(72,"Copper Belt","Test One")
    assert(not work and #mail.CraftRequests()==2)
    key,surname="one","One"
    storage.Init(db)
    assert(#mail.CraftRequests()==0, "Only the requesting character should draft mail")
    key,surname="two","Two"
    storage.Init(db)
    assert(#mail.CraftRequests()==2)
    body.text="My own message"
    visit()
    assert(not visible and to.text=="" and body.text=="My own message")
    reset()
    items=true
    visit()
    assert(not visible and to.text=="")
    items,cod=false,100
    visit()
    assert(not visible and to.text=="")
    cod=0
    fire("MAIL_CLOSED")
    fire("MAIL_SHOW")
    fire("MAIL_CLOSED")
    flush()
    assert(not visible and to.text=="")
    visit()
    assert(visible and to.text=="Fern Leaf" and title.text:find("Bronze Boots") and body.text:find("Bronze Boots"))
    assert(#mail.CraftRequests()==2 and not work)
    before()
    send(to.text,title.text,body.text)
    fire("MAIL_FAILED")
    assert(#mail.CraftRequests()==2 and not work and not alt.mailHistory)
    before()
    send("Other Maker",title.text,body.text)
    fire("MAIL_SEND_SUCCESS")
    assert(#mail.CraftRequests()==2 and not work)
    reset()
    visit()
    body.text="Could you craft Bronze Boots? Thank you!"
    before()
    send(to.text,title.text,body.text)
    assert(#alt.mailHistory==1 and alt.mailHistory[1].name=="Other Maker")
    fire("MAIL_SEND_SUCCESS")
    assert(alt.mailHistory[1].sent and alt.mailHistory[1].body==body.text and alt.mailHistory[1].name=="Fern Leaf")
    reset()
    flush()
    assert(#mail.CraftRequests()==1 and to.text=="Test One" and body.text:find("Copper Belt"))
    before()
    send(to.text,title.text,body.text)
    fire("MAIL_SEND_SUCCESS")
    assert(#mail.CraftRequests()==0 and not work)
    print("Verified editable craft requests, draft isolation, safe retries and one manual send per item")
end

do
    fire("MAIL_CLOSED")
    local show, refreshLetter, visible, text
    _G.OpenMailFrame={
        IsShown=function() return visible end, Update=function() end,
        HookScript=function(_,kind,fn) assert(kind=="OnShow" and not show) show=fn end,
    }
    hooksecurefunc=function(target,method,fn)
        assert(target==_G.OpenMailFrame and method=="Update" and not refreshLetter)
        refreshLetter=fn
    end
    _G.InboxFrame={openMailID=1}
    local received = now
    _G.OpenMailBodyText={GetText=function() return text end}
    _G.GetInboxHeaderInfo=function(i)
        return nil,nil,"Sample Sender","Request "..i,0,0,30-(now-received)/86400
    end
    inbox,total={{},{}},2
    fire("MAIL_SHOW")
    update()
    text="Please make me some pants.\nThanks!"
    refreshLetter()
    assert(#alt.mailHistory==3)
    visible=true
    show()
    now=now+900
    refreshLetter()
    assert(#alt.mailHistory==4 and alt.mailHistory[1].body==text and not alt.mailHistory[1].sent)
    _G.InboxFrame.openMailID=2
    text=secret
    refreshLetter()
    assert(#alt.mailHistory==4)
    text="And boots!"
    refreshLetter()
    inbox,total={},0
    update()
    assert(#alt.mail.messages==0 and #alt.mailHistory==5 and alt.mailHistory[1].subject=="Request 2")
    fire("MAIL_CLOSED")
    fire("MAIL_SHOW")
    for _=1,101 do
        send("Outside","Hello","Same message")
        fire("MAIL_SEND_SUCCESS")
    end
    assert(#alt.mailHistory==100 and alt.mailHistory[100].name=="Outside" and not other.mailHistory)
    mail.ClearHistory(alt)
    assert(not alt.mailHistory and alt.mail)
    print("Verified local message history, visible letters, rereads, successful sends, retention and clearing")
end
