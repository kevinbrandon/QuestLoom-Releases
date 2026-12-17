-- Synthetic stress runner. No WoW client or account files are accessed.
local addon = {}
for _,n in ipairs({"GearPlanner","GuildManifest","GuildGearCatalog","GuildGearCardinality","GuildGearModel","GuildGear","GuildWire","GuildCache",
    "GuildTransport","GuildConsent","GuildCapture","GuildExchange"}) do
    assert(loadfile(n..".lua"))("QuestLoom",addon)
end
local X,C,W=addon.GuildExchange,addon.GuildConsent,addon.GuildWire
C_Item={
    GetItemInfo=function(link) return "Fixture",link,3,31,26,nil,nil,1,"INVTYPE_CHEST",nil,117,4,3,2 end,
    GetItemStats=function() return {ITEM_MOD_STRENGTH_SHORT=20,ITEM_MOD_AGILITY_SHORT=15,ITEM_MOD_STAMINA_SHORT=6,ITEM_MOD_ARMOR_SHORT=185} end,
}
local item=assert(addon.GuildGear.Read("item:1488:0:0:0:0:0:12718",false))
local function Serialize(t)
    if type(t)=="string" then return string.format("%q",t) end
    if type(t)~="table" then return tostring(t) end
    local out={"{"}
    for k,v in pairs(t) do out[#out+1]="["..Serialize(k).."]="..Serialize(v).."," end
    return table.concat(out).."}"
end
local function Heap()
    collectgarbage("collect")
    return collectgarbage("count")
end
local function Run(count)
    local start,t=1800000000,0
    local function Clock() return t end
    local function Now() return start+math.floor(t) end
    local wire,peers={},{}
    local function Client(id,account)
        local e=X.New({scope="load",clock=Clock,now=Now,origin=id,settings={},cache=addon.GuildCache.New(account,Now),
            jitter=function() return 0 end,changed=function() end,send=function(msg,to)
                wire[#wire+1]={id,msg,to}
                return true
            end})
        peers[id]=e
        return e
    end
    local account,scans={},{}
    local a,b=Client("Sender",{}),Client("Reader",account)
    local sender={Sender={current=true},Reader={}}
    local reader={Sender={},Reader={current=true}}
    local codes={}
    for i=1,17 do codes[i]=i==4 and 0 or 63 end
    local raw=addon.GuildCapture.GearPage({combo=1,active=1,builds={{at=start,level=28,tree=1,codes=codes},
        {at=start,level=28,tree=2,codes=codes}}})
    for i=1,count do
        local id="Player-1234-"..("%08d"):format(i)
        sender[id],reader[id]={alt=true},{}
        local scan={scope="load",dictionary=W.dictionary,sections={}}
        scans[id]=scan
        for name,text in pairs({basic="1,28",gear=raw,zone="1421"}) do
            scan.sections[name]={{raw=text,at=start,pages=1}}
            C.Set(a.settings,"Sender",id,name,"Direct",true,start)
        end
    end
    a.Roster(sender,true)
    b.Roster(reader,true)
    local buildStart=os.clock()
    a.Publish(scans)
    local buildTime=os.clock()-buildStart
    local base=Heap()
    local first,slowest,peak=nil,0,0
    local function Measure(quiet)
        local before=a.queue.sent+b.queue.sent
        local started=t
        repeat
            t=t+.25
            local stamp=os.clock()
            a.Tick()
            b.Tick()
            for _,m in ipairs(wire) do
                local id=m[3] or (m[1]=="Sender" and "Reader" or "Sender")
                peers[id].Receive(m[1],m[2],m[3] and "WHISPER" or "GUILD")
            end
            wire={}
            slowest=math.max(slowest,os.clock()-stamp)
            peak=math.max(peak,a.queue.depth,b.queue.depth)
            if not first then
                for id,set in pairs(b.cache.index) do
                    for _,r in pairs(set) do
                        if r.section=="gear" then
                            local sections,src=b.cache.Get(id)
                            local view=addon.GuildCapture.View(sections,src,Now())
                            local matches=addon.GuildGear.Candidates(item,{{name=id,snapshot=view,classID=1,level=28}})
                            assert(matches[1].state=="clear")
                            first=t
                            break
                        end
                    end
                    if first then break end
                end
            end
            assert(t-started<9000)
        until t-started>=quiet and a.Pending()+b.Pending()==0
        return a.queue.sent+b.queue.sent-before
    end
    local cold=Measure(5)
    assert(addon.GuildCache.Count(b.cache.index)==count and b.queue.invalid==0 and a.queue.invalid==0)
    local heap=Heap()-base
    local mark=os.clock()
    local bytes=#Serialize(account)
    local logout=os.clock()-mark
    a.Publish(scans)
    local unchanged=Measure(1)
    local function Revise(n)
        for i=1,n do
            local page=scans["Player-1234-"..("%08d"):format(i)].sections.zone[1]
            page.at,page.raw=Now(),"1422"
        end
        a.Publish(scans)
        return Measure(1)
    end
    local sparse=Revise(math.ceil(count/100))
    local dense=Revise(count)
    print(("%d | %d | %.0f | %.2f | %.2f | %d | %d | %d | %d | %.2f | %d | %d | %d | %.2f"):format(
        count,bytes,heap,slowest*1000,logout*1000,cold,unchanged,sparse,dense,first,peak,b.queue.peakParts,b.queue.retries,buildTime*1000))
end
math.randomseed(41)
print("Subjects | Lua bytes | Heap KiB | Peak tick ms | Serialize ms | Cold B | Idle B | 1% B | All B | First match s | Queue | Assemblies | Retries | Produce ms")
for _,count in ipairs({50,100,250,500,1000}) do Run(count) end
