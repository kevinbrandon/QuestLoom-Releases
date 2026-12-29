local addon = {}
for _,name in ipairs({"GearPlanner","GuildManifest","GuildGearCatalog","GuildGearCardinality","GuildGearModel","GuildGear",
    "GuildTalentCatalog","GuildBuildReader","GuildWire","GuildCache","GuildTransport","GuildConsent","GuildCapture","GuildExchange"}) do
    assert(loadfile(name..".lua"))("QuestLoom",addon)
end
local W,C,T,X = addon.GuildWire,addon.GuildConsent,addon.GuildTransport,addon.GuildExchange
math.randomseed(197)
local time,start = 1800000000,1800000000
local function Now() return time end
local function Clone(v)
    if type(v) ~= "table" then return v end
    local c = {}
    for k,x in pairs(v) do c[k]=Clone(x) end
    return c
end
local players,wire,online = {},{},{}
local function Roster()
    for name,e in pairs(players) do
        local map = {}
        for _,id in ipairs({"A","B","C","D","Mage","Priest","B2"}) do
            map[id] = { name=id,identity=id,online=online[id]==true,current=id==name,
                alt=name=="A" and (id=="Mage" or id=="Priest") or name=="B2" and id=="B" }
        end
        e.Roster(map,true)
    end
end
local function Join(id,account,prefs,verifier)
    online[id] = true
    local e = X.New({ scope="guild",origin=id,clock=Now,now=Now,cache=addon.GuildCache.New(account,Now,verifier),
        settings=prefs or {},jitter=function() return .3 end,changed=function() end,
        send=function(body,to)
            assert(#body<=255 and (to or body:sub(1,2)=="H|"))
            wire[#wire+1]={ id,body,to }
            return true
        end })
    players[id] = e
    Roster()
    return e
end
local function Advance(seconds)
    for _=1,seconds*4 do
        time = time+.25
        for _,e in pairs(players) do e.Tick() end
        for _,msg in ipairs(wire) do
            for id,e in pairs(players) do
                if id~=msg[1] and (not msg[3] or id==msg[3]) then e.Receive(msg[1],msg[2],msg[3] and "WHISPER" or "GUILD") end
            end
        end
        wire = {}
    end
end
local function Leave(id)
    players[id].Leave()
    players[id],online[id]=nil,nil
    Roster()
end
local function Scan()
    local combo = addon.GuildManifest.Combo("Human",1,"Alliance",1)
    local scan = { scope="guild",dictionary=W.dictionary,active=1,combo=combo,sections={},builds={} }
    for i=1,2 do
        local codes = {}
        for j=1,17 do codes[j]=63 end
        codes[4]=0
        scan.builds[i]={ at=start-i,tree=i,level=28,codes=codes }
    end
    local function Add(name,raw) scan.sections[name]={{at=start,raw=raw,pages=1}} end
    Add("gear",addon.GuildCapture.GearPage(scan))
    Add("basic",combo..",28")
    Add("talents","1,1,18,0,0")
    local ids = {}
    for i=1,512 do ids[i]=i*21745 end
    Add("history",W.IDs(ids))
    Add("recipes","197:"..W.IDs({2963,2964}))
    return scan
end
local data = {A=Scan(),Mage=Scan(),Priest=Scan()}
local aPrefs,account = {},{}
local a = Join("A",{},aPrefs)
a.Publish(data)
assert(not next(a.inventory))
for subject,scan in pairs(data) do
    for name in pairs(scan.sections) do C.Set(aPrefs,"A",subject,name,"Direct",name~="talents",time) end
end
a.Publish(data)
assert(addon.GuildCache.Count(a.inventory)==15)
Advance(8)
local b = Join("B",account)
Advance(55)
assert(b.queue.invalid==0 and b.Pending()==0 and a.queue.invalid==0)
for id in pairs(data) do
    local sections,source = b.cache.Get(id)
    assert(source and source.trust=="Direct" and sections.talents and sections.gear and sections.history)
end
do
    local raw = "2"..string.rep("0",addon.GuildManifest.latest.supplyCount-1)..",6291,11"
    assert(not pcall(W.Parse,"supplies","7"..raw:sub(2)))
    assert(not pcall(W.Parse,"supplies",raw..",6291,1"))
    assert(not pcall(W.Parse,"supplies",raw..",9000,99"))
    assert(not pcall(W.Parse,"supplies",raw..",9000"))
    data.A.sections.supplies={{raw=raw,at=time,pages=1}}
    C.Set(aPrefs,"A","A","supplies","Guild-wide",true,time)
    assert(not C.Audience(aPrefs,"A","supplies"))
    C.Set(aPrefs,"A","A","supplies","Direct",false,time)
    local caps = a.peers.B.caps
    a.peers.B.caps="OTPG"
    a.Publish(data)
    Advance(3)
    assert(not b.cache.Get("A").supplies)
    a.peers.B.caps=caps
    C.Set(aPrefs,"A","A","supplies","Direct",true,time)
    a.Publish(data)
    Advance(5)
    local sections,source = b.cache.Get("A")
    local supply = addon.GuildCapture.View(sections,source,time).supplies
    assert(supply.needs:sub(1,1)=="2" and supply.materials[6291]==185)
    assert(not addon.GuildCapture.View(sections,{trust="Hint"},time).supplies)
    C.Set(aPrefs,"A","A","supplies","Private",false,time)
    data.A.sections.supplies=nil
    a.Publish(data)
    Advance(5)
    assert(not b.cache.Get("A").supplies)
end
-- New clients exchange the validated numeric body directly. An older
-- client should never be offered a section it cannot decode.
do
    local raw = "0,100001,100001,100002,100003,100004,0,100005,100006,100007,100008,100009,100010,-1,0,0,0,0"
    local page = {raw=raw,at=time,pages=1}
    data.Mage.sections.outfit={page}
    assert(not pcall(W.Parse,"outfit",raw.."|H"))
    C.Set(aPrefs,"A","Mage","outfit","Guild-wide",false,time,raw)
    assert(not C.Audience(aPrefs,"Mage","outfit"))
    C.Set(aPrefs,"A","Mage","outfit","Direct",true,time,raw)
    local caps = a.peers.B.caps
    assert(caps:find("O",1,true))
    a.peers.B.caps="0"
    a.Publish(data)
    for _,r in pairs(a.inventory) do if r.section=="outfit" then assert(not a.Advertise("B",r)) end end
    Advance(3)
    assert(not b.cache.Get("Mage").outfit)
    a.peers.B.caps=caps
    C.Set(aPrefs,"A","Mage","outfit","Direct",false,time,raw)
    a.Publish(data)
    Advance(6)
    local sections,source=b.cache.Get("Mage")
    assert(sections.outfit and addon.GuildCapture.View(sections,source,time).outfit==raw)
    page.raw=raw:gsub("100001","88")
    a.Publish(data)
    assert(addon.GuildCache.Count(a.inventory)==15)
    C.Set(aPrefs,"A","Mage","outfit","Private",false,time)
    data.Mage.sections.outfit=nil
    a.Publish(data)
    Advance(5)
    assert(not b.cache.Get("Mage").outfit)
end
do
    local raw = "3,2,17,15,1,200,2,100,101,102"
    assert(not pcall(W.Parse,"training",raw..",103"))
    assert(not pcall(W.Parse,"training","3,2,17,0,1,0,2,100,pet"))
    data.A.sections.training={{raw=raw,at=time,pages=1}}
    C.Set(aPrefs,"A","A","training","Guild-wide",false,time)
    assert(not C.Audience(aPrefs,"A","training"))
    C.Set(aPrefs,"A","A","training","Direct",false,time)
    local caps = a.peers.B.caps
    a.peers.B.caps="0O"
    a.Publish(data)
    Advance(3)
    assert(not b.cache.Get("A").training)
    a.peers.B.caps=caps
    C.Set(aPrefs,"A","A","training","Direct",true,time)
    a.Publish(data)
    Advance(5)
    local sections,source = b.cache.Get("A")
    local companion = addon.GuildCapture.View(sections,source,time).training
    assert(companion.hunter and companion.points==15 and companion.spells[2]==101 and companion.offers[1]==102)
    C.Set(aPrefs,"A","A","training","Private",false,time)
    data.A.sections.training=nil
    a.Publish(data)
    Advance(5)
    assert(not b.cache.Get("A").training)
end
do
    local history = {gold={}, xp={{at=time-1, level=28, xp=37, maximum=100}},
        [197]={{at=time-3,value=81},{at=time,value=83}}, [164]={{at=time,value=23}}}
    for i=1,120 do history.gold[i] = {at=time-120+i,value=2^34+i} end
    local raw,at = W.Progress({progressHistory=history,professions={[197]={}}},time)
    assert(at == time and #raw < 3200)
    local page = {raw=raw,at=at,pages=1}
    assert(not pcall(W.Parse,"progress",raw,time-1))
    assert(not pcall(W.Parse,"progress",raw..raw,time))
    assert(not pcall(W.Parse,"progress",raw:sub(1,-2),time))
    assert(not pcall(W.Parse,"progress",string.char(1,13),time))
    assert(not pcall(W.Parse,"progress",string.char(1,1,1,10,38,37),1))
    data.A.sections.progress={page}
    C.Set(aPrefs,"A","A","progress","Guild-wide",false,time)
    assert(not C.Audience(aPrefs,"A","progress"))
    C.Set(aPrefs,"A","A","progress","Direct",false,time)
    local caps = a.peers.B.caps
    assert(caps:find("G",1,true) and #caps <= 6)
    a.peers.B.caps="OT"
    a.Publish(data)
    Advance(3)
    assert(not b.cache.Get("A").progress)
    a.peers.B.caps=caps
    C.Set(aPrefs,"A","A","progress","Direct",true,time)
    a.Publish(data)
    Advance(8)
    local sections,source=b.cache.Get("A")
    local shared=assert(addon.GuildCapture.View(sections,source,time).progress)
    assert(#shared.gold==12 and shared.gold[1].value==2^34+1 and shared.gold[12].value==2^34+120)
    assert(shared.xp[1].value==28.37 and shared[197][2].value==83 and not shared[164])
    assert(not addon.GuildCapture.View(sections,{trust="Hint"},time).progress)
    C.Set(aPrefs,"A","A","progress","Private",false,time)
    data.A.sections.progress=nil
    a.Publish(data)
    Advance(5)
    assert(not b.cache.Get("A").progress)
end
Leave("A")
Leave("B")
time = math.floor(time)
b=Join("B2",Clone(account))
C_Item={
    GetItemInfo=function(link) return "Fixture",link,3,31,26,nil,nil,1,"INVTYPE_CHEST",nil,117,4,3,2 end,
    GetItemStats=function() return {ITEM_MOD_STRENGTH_SHORT=20,ITEM_MOD_AGILITY_SHORT=15,ITEM_MOD_STAMINA_SHORT=6,ITEM_MOD_ARMOR_SHORT=185} end,
}
for id in pairs(data) do
    local sections,source = b.cache.Get(id)
    assert(sections and sections.gear and not sections.talents)
    local snapshot = addon.GuildCapture.View(sections,source,time)
    assert(snapshot.observedAt==start and #snapshot.coverage.order==512 and snapshot.recipes[2963]==197)
    local item = assert(addon.GuildGear.Read("item:1488:0:0:0:0:0:12718",false))
    local results = addon.GuildGear.Candidates(item,{{name=id,snapshot=snapshot,level=28,classID=1}})
    assert(#results==2 and results[1].state=="clear" and results[2].at==start-2)
end
local codes={}
for i=1,34 do codes[i]=i end
assert(#W.Gear(codes)==26 and table.concat(W.Scores(W.Gear(codes)),",")==table.concat(codes,","))
assert(W.Encode("abc")=="YWJj" and W.Decode("YWJj")=="abc")
assert(W.IDs({1,2,3,4,5,6,7,8})=="b\001\255" and W.IDs({1,10000}):sub(1,1)=="d")
assert(not pcall(W.ReadIDs,"d\000"))
local packet={token="token",parts={},have=0,record={digest=W.Hash(string.rep("x",200))}}
local function Part(i,s) return T.Part(packet,{"D","id","token",i,2,200,s},time) end
assert(not Part(2,string.rep("x",20)) and not Part(2,string.rep("x",20)))
assert(not pcall(Part,2,string.rep("y",20)))
assert(#Part(1,string.rep("x",180))==200)
local store=b.cache
local set=store.Get("A")
local r=Clone(set.gear[1])
assert(store.Put(r,"A"))
local changed=Clone(r)
changed.expiresAt=changed.expiresAt-1
assert(not store.Put(changed,"A") and not store.Get("A").gear)
assert(store.Put(r,"A"))
assert(store.Withdraw({ origin="A",publisher=r.publisher,subject="A",section="gear",epoch=r.epoch,generation=r.generation },"A",false))
assert(not store.Put(r,"A"))
store.Forget("A")
assert(not store.Get("A") and not store.Put(r,"A"))
time=start+31*86400
store.Maintain(20)
assert(not store.Get("Mage"))
print("Direct discovery, multi-page history, offline dual-build comparison, restart, expiry and withdrawal verified")

assert(loadfile("GuildRelay.lua"))("QuestLoom",addon)
local function Relay(id,saved,preferences,verifier)
    local e=Join(id,saved,preferences or {accept=true,hints=true,forward=true},verifier)
    addon.GuildRelay.Attach(e,function() return .1 end)
    return e
end
players,wire,online,time = {},{},{},start
local grants,bridge,recipient={sendRelay=true,allowHints=true},{},{}
a=Join("A",{},grants)
for subject,scan in pairs(data) do
    for section in pairs(scan.sections) do
        C.Set(grants,"A",subject,section,section=="recipes" and "Direct" or "Guild-wide",true,time)
    end
end
a.Publish(data)
b=Relay("B",bridge)
Advance(50)
assert(b.cache.Get("Mage").history and b.cache.Get("Mage").recipes)
Leave("A")
local c=Relay("C",recipient)
assert(not c.cache.Get("A"))
Advance(45)
assert(c.queue.invalid==0 and b.queue.invalid==0)
for id in pairs(data) do
    local sections,source=c.cache.Get(id)
    assert(source and source.trust=="Hint" and sections.basic and sections.gear and sections.talents)
    assert(not sections.history and not sections.recipes and sections.gear[1].observedAt==start)
    local view=addon.GuildCapture.View(sections,source,time)
    assert(view.unverified and not view.ownerKey and view.source=="Via guildmate · unverified")
    local results=addon.GuildGear.Candidates(assert(addon.GuildGear.Read("item:1488:0:0:0:0:0:12718",false)),
        {{name=id,snapshot=view,level=28,classID=1}})
    for _,result in ipairs(results) do assert(result.state~="clear") end
end
assert(b.lastRepair and b.relay.cursors.C>0)
Leave("B")
Leave("C")
c=Relay("C",Clone(recipient))
assert(c.cache.Get("A").gear[1].observedAt==start)
local d=Relay("D",{})
Advance(40)
assert(d.cache.Get("Mage").gear[1].origin=="A" and d.cache.Get("Mage").gear[1].peer=="C")
Leave("C")
Leave("D")
b=Relay("B",bridge)
local noHints=Relay("D",{},{accept=true})
Advance(20)
assert(not noHints.cache.Get("A"))
Leave("D")
a=Join("A",{},grants)
C.Set(grants,"A","Mage","gear","Private",false,time)
a.Publish(data)
Advance(15)
assert(not b.cache.Get("Mage").gear)
Leave("A")
c=Relay("C",recipient)
local replay=Clone(c.cache.Get("Mage").gear[1])
Advance(45)
assert(not c.cache.Get("Mage").gear and not c.cache.Put(replay,"B"))
assert(c.cache.Get("Mage").basic and b.queue.invalid==0 and c.queue.invalid==0)
Leave("C")
c=Relay("C",Clone(recipient))
assert(not c.cache.Put(replay,"B"))
Advance(330)
assert(b.relay.repairs>=1)
time=start+7*W.day+1
assert(not c.cache.Get("A") and b.cache.Get("A").basic)
-- A pre-established fixture binding checks exact bytes. Never provide it to the live adapter.
players,wire,online,time={},{},{},start
local vector={}
local verifier={verify=function(scope,publisher,canonical,signature)
    return scope=="guild" and publisher==grants.publisher and signature=="fixture" and vector[canonical]==true
end}
b=Relay("B",{},{forward=true},verifier)
local signed
for _,r0 in pairs(a.inventory) do
    if r0.subject=="A" and r0.section=="history" then signed=Clone(r0) break end
end
signed.signature="fixture"
vector[W.Canonical("guild",signed)]=true
assert(b.cache.Put(signed,"A"))
c=Relay("C",{},{accept=true},verifier)
Advance(50)
local sec,src=c.cache.Get("A")
assert(sec and sec.history and src.trust=="Verified relay")
local forged=Clone(signed)
forged.revision=forged.revision+1
assert(not c.cache.Put(forged,"B"))
local other=Relay("D",{},{accept=true,hints=true})
assert(not other.cache.Put(signed,"B"))
print("Staggered relay, isolated hints, offline renewal boundary, delayed withdrawal and trusted fixture verified")

-- Loading damaged saved data must leave personal observations and neighboring pages alone.
time=start+50
local broken=Clone(account)
broken.characters={saved=true}
local records=broken.guildProfileCache.guilds.guild.records
records.invalid={payload="broken"}
broken.guildProfileCache.guilds.guild.floors.malformed={untilAt=time+500}
local loaded=addon.GuildCache.New(broken,Now)
assert(loaded.invalid==1 and broken.characters.saved and not records.invalid)
loaded.Scope("guild",{})
loaded.Roster({B={current=true},A={},Mage={},Priest={}},true)
assert(loaded.Get("Mage").gear)
loaded.Roster({B={current=true}},false)
assert(not loaded.Get("Mage") and next(records))
loaded.Roster({B={current=true},A={},Mage={}},true)
assert(not loaded.index.Priest and loaded.Get("Mage"))
local beforeTrim=loaded.bytes
loaded.limit=beforeTrim-1
loaded.Trim()
assert(loaded.bytes<beforeTrim and loaded.Get("Mage").gear and loaded.Get("A").gear)
loaded.Scope("other",{})
assert(not loaded.Get("A"))
loaded.Roster({B={current=true}},true)
assert(not loaded.root.guilds.guild and broken.characters.saved)
-- Missing packets cause one retry, never mutation of pending while iterating.
players,online,wire,time={},{},{},start
local prefs={}
a=Join("A",{},prefs)
for _,section in ipairs({"basic","gear","history"}) do C.Set(prefs,"A","A",section,"Direct",true,time) end
a.Publish(data)
b=Join("B",{})
local send=b.Receive
local lost={}
b.Receive=function(id,body,channel)
    if body:find("|D|",1,true) then lost[#lost+1]=body return end
    send(id,body,channel)
end
Advance(13)
assert(#lost>0 and not b.cache.Get("A"))
b.Receive=send
C.Set(prefs,"A","A","history","Private",false,time)
a.Publish(data)
Advance(40)
assert(b.queue.retries>0 and b.cache.Get("A").gear and not b.cache.Get("A").history)
b.cache.Forget()
b.Reset()
for _,packetBody in ipairs(lost) do b.Receive("A",packetBody,"WHISPER") end
assert(not b.cache.Get("A"))
local invalid=b.queue.invalid
b.Receive("A","H|3|12345678|future|0","GUILD")
assert(b.queue.invalid==invalid+1 and not b.peers.A)
b.Receive("A",("x"):rep(256),"WHISPER")
assert(b.queue.invalid==invalid+1)
local attempts=0
local queue=T.New(function()
    attempts=attempts+1
    if attempts==1 then return false end
    return false,"unsupported"
end,Now,function() return 0 end)
queue.Queue(1,"B","hello",function() return true end)
queue.Pump()
queue.Pump()
assert(attempts==1)
time=time+2
queue.Pump()
assert(queue.blocked and attempts==2)
-- A reconnect storm and competing guild traffic must respect the same budget.
local total=0
queue=T.New(function(body) total=total+#body return true end,Now,function() return 0 end)
for i=1,120 do queue.Queue(24,"P"..i,("x"):rep(220),function() return true end) end
assert(queue.Allow(200))
queue.Pump()
assert(total<=550)
for _=1,60 do time=time+1 queue.Pump() end
assert(total==120*220 and queue.depth==0)
print("Verified damaged saves, guild switching, replay, lost transfers, permission narrowing and throttle backoff")

-- Exercise all nine rank tables and validate the real slot ordering and boundaries.
local classes=0
for class,trees in pairs(addon.GuildTalentCatalog) do
    if type(class)=="number" then
        classes=classes+1
        local ranks={{},{},{}}
        for i,tree in ipairs(trees) do
            for j,node in ipairs(tree) do ranks[i][j]={node.row,node.col,0,node.max} end
        end
        ranks[1][1][3]=1
        local encoded,spent=W.Ranks(class,ranks)
        assert(spent[1]==1 and spent[2]==0)
        local decoded=W.Parse("ranks",string.char(class,2)..encoded)
        assert(decoded.trees[1][1][3]==1 and decoded.group==2)
        ranks[1][1][3]=9
        assert(not pcall(W.Ranks,class,ranks))
    end
end
assert(classes==9)
assert(table.concat(addon.GuildManifest.latest.slots,",")=="1,2,3,5,6,7,8,9,10,11,12,13,14,15,16,17,18")
local invalidGear=string.rep("\255",40)
assert(not pcall(W.Parse,"gear",invalidGear,start))
assert(not pcall(W.ReadHeader,W.Header(replay):gsub("^[^,]+","8"),time))
assert(not pcall(W.Decode,string.rep("x",10000)))
assert(not pcall(W.Parse,"materials","2,2589,0"))
local function Data(i,n,len,payload) return {"D","12345678","12345678",i,n,len,payload} end
local mock={token="12345678",parts={},have=0,record={digest="01234567"}}
assert(not pcall(T.Part,mock,Data(1,33,5761,"x"),0))
assert(not pcall(T.Part,mock,Data(1,1,1,"x"),0))
-- A trusted direct contact must not be removed by another member's unsigned withdrawal.
local safety=addon.GuildCache.New({},Now)
safety.Scope("guild",{accept=true,hints=true})
safety.Roster({A={},B={},Mage={},C={current=true}},true)
assert(safety.Put(replay,"A"))
local withdrawal={origin="A",subject="Mage",publisher=replay.publisher,generation=replay.generation,section="gear",epoch=replay.epoch}
assert(safety.Withdraw(withdrawal,"B",true))
assert(safety.Get("Mage").gear and not safety.Put(replay,"B"))
assert(safety.Withdraw(Clone(withdrawal),"A",false))
safety.Forget()
assert(not safety.Put(replay,"A"))
local renewed=Clone(replay)
renewed.epoch,renewed.revision=renewed.epoch+25,renewed.revision+25
assert(safety.Put(renewed,"A") and safety.Get("Mage").gear[1].observedAt==start)
time=start+30*W.day
assert(not safety.Get("Mage"))
print("Verified all talent dictionaries, malformed pages, isolated withdrawal authority, renewal and exact retention boundaries")

assert(loadfile("GuildCompare.lua"))("QuestLoom",addon)
players,online,wire,time={},{},{},start
local controls={}
a=Join("A",{},controls)
b=Join("B",{})
addon.GuildCompare.Attach(a,function() end)
addon.GuildCompare.Attach(b,function() end)
local previous=X.Snapshot
X.Snapshot=function() return {revision=1,combo=1,tree=1,level=28,gear={[4]=0}} end
Advance(5)
a.members.A.level,a.members.A.classID=28,1
local link="item:1488:0:0:0:0:0:12718"
assert(b.Check("A","A",link)=="Waiting for reply")
Advance(2)
assert(b.Reply("A",link)=="Comparison unavailable")
C.Set(controls,"A","A","compare","Direct",false,time)
Advance(30)
assert(b.Check("A","A",link)=="Waiting for reply")
local pending=b.Pending()
b.Check("A","A",link)
assert(b.Pending()==pending)
Advance(2)
assert(b.Reply("A",link)=="Clear score upgrade")
X.Snapshot=previous
print("Targeted, deduplicated item checks require explicit live permission")

-- Interoperability example in docs/GUILD_PROTOCOL.md
local header="2,ids,0123456789abcdef,1800000000,QQ,QQ,basic,1,1,1,2,1800000000,1800000000,1800086400,D,c19d7d45,"
local golden=W.ReadHeader(header,1800000000)
golden.payload=W.Encode("1,28")
assert(W.Validate(golden)[2]==28 and #header==98 and W.Hash(header)=="96ed1c93")
assert(T.Fragments("44444444",W.Hash(header),golden)[1]=="D|44444444|96ed1c93|1|1|6|MSwyOA")
assert(W.Hash("96ed1c93")=="45eba5fd")
