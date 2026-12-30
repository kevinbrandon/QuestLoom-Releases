-- Three independent clients with the real discovery, whisper and packet queues.
local t, clients, timers, messages = 0, {}, {}, {}
local function Clock() return t end
local function Now() return 1800000000 + math.floor(t) end
GetTimePreciseSec = Clock
C_Timer = { After = function(delay, run)
    timers[#timers + 1] = {at=t+delay, run=run}
end }
local function Client(name)
    local a = {}
    for _, file in ipairs({"Profiler","GuildManifest","GuildWire","GuildCache","GuildConsent",
        "GuildTransport","GuildExchange","ProfilerShare","ProfilerRequests"}) do
        assert(loadfile(file..".lua"))("QuestLoom",a)
    end
    if name ~= "Cleo" then
        local function Enabled() return true end
        a.AuctionMarket = {Mode=function() return "Native" end, Enabled=Enabled, Native=Enabled}
        assert(loadfile("AuctionScan.lua"))("QuestLoom",a)
        a.AuctionPeers = {Report=function() return "Receiving peer prices · 4372 entries" end}
        a.AuctionScan.Request = function() error("A diagnostic request must never start a scan") end
    end
    local e = a.GuildExchange.New({
        scope="guild",origin=name,settings={},cache=a.GuildCache.New({},Now),
        clock=Clock,now=Now,jitter=function() return 0 end,changed=function() end,
        send=function(body,to)
            assert(#body <= 255)
            if body:sub(19,20) == "P|" then
                assert(to and to ~= "Cleo", "Profile traffic must be private")
            end
            messages[#messages+1] = {body=body,from=name,to=to}
            return true
        end,
    })
    local roster = {}
    for _, id in ipairs({"Ada","Ben","Cleo"}) do
        roster[id] = {identity=id, name=id, online=true, current=id==name}
    end
    e.Roster(roster,true)
    a.GuildExchange.Current = function() return e end
    a.engine = e
    a.ShowCopyableReport = function(title,text,_,config,owner)
        assert(title:find("Ben") and config)
        a.text, a.owner, a.title = text, owner, title
    end
    a.CloseCopyableReport = function(owner)
        if owner and a.owner == owner then a.text, a.owner = nil, nil end
    end
    a.CreateContextMenu = function(owner,build)
        build(owner,{
            CreateTitle=function() end,
            CreateButton=function(_,label,click) owner[label] = click end,
        })
    end
    clients[name] = a
    return a
end
local function Advance(seconds)
    for _=1,seconds*4 do
        t=t+.25
        for i=#timers,1,-1 do
            if timers[i].at<=t then table.remove(timers,i).run() end
        end
        for _,c in pairs(clients) do c.engine.Tick() end
        for _,m in ipairs(messages) do
            for id,c in pairs(clients) do
                if id~=m.from and (not m.to or id==m.to) then
                    c.engine.Receive(m.from,m.body,m.to and "WHISPER" or "GUILD")
                end
            end
        end
        messages = {}
    end
end
local a,b,c = Client("Ada"),Client("Ben"),Client("Cleo")
local function Menu()
    local options = {}
    a.ProfilerRequests.Menu(options)
    return options
end
local function ScanMenu()
    local options = {}
    a.ProfilerRequests.ScanMenu(options)
    return options
end
local function Request()
    local menu = Menu()
    assert(menu.Ben and not menu.Ada)
    menu.Ben()
    Advance(1)
end
local function Status()
    local _,_,status = a.ProfilerRequests.Status()
    return status
end
Advance(4)
assert(Menu().Cleo and ScanMenu().Ben and not ScanMenu().Cleo and not ScanMenu().Ada)
a.engine.peers.Cleo.caps="0O"
assert(not Menu().Cleo, "Hide old clients")
a.engine.settings.ignore.Ben=true
assert(not Menu().Ben and not ScanMenu().Ben)
a.engine.settings.ignore.Ben=nil
b.Profiler.Start()
b.Profiler.Wrap("Old local data", function() end)()
b.Profiler.Stop()
local previous = b.Profiler.Report()
a.Profiler.Start()
Request()
assert(Status():find("Recording") and b.engine.profileAnswer and #timers == 1)
for i=1,26 do b.Profiler.Wrap("Remote scope "..i,function() end)() end
assert(b.Profiler.Report()==previous and not b.Profiler.Snapshot().running)
Advance(8)
assert(b.engine.profileAnswer and a.ProfilerShare.Status()==0)
Advance(30)
assert(Status():find("Ready"))
assert(a.ProfilerShare.Status()==1 and c.ProfilerShare.Status()==0 and b.ProfilerShare.Status()==0)
assert(b.Profiler.Report()==previous and a.Profiler.Snapshot().running)
a.ProfilerShare.Menu(nil,{CreateTitle=function() end,CreateButton=function(_,label,open)
    assert(label:find("Private"))
    open()
end})
assert(a.text:find("10.0 s",1,true) and a.text:find("Remote scope 26  x1  self",1,true)
    and a.text:find("Remote scope 26  x1  up",1,true))
assert(not a.text:find("Old local data") and a.engine.queue.invalid==0 and b.engine.queue.invalid==0)
Request()
assert(Status():find("Cooling") and not b.engine.profileAnswer)
Advance(23)
b.ProfilerRequests.SetAllowed(false)
Request()
assert(Status():find("disabled") and not b.engine.profileAnswer)
ScanMenu().Ben()
Advance(1)
assert(Status():find("disabled") and not b.engine.profileAnswer and a.ProfilerShare.Status()==1)
b.ProfilerRequests.SetAllowed(true)
Advance(5)
b.Profiler.Start()
Request()
assert(Status():find("Already recording") and b.Profiler.Snapshot().running)
-- Snapshot while both players are recording. Keep the previous private profile.
local original, expected = a.text, b.AuctionScan.Report()
assert(#expected > 144 and expected:find("4372 entries"))
ScanMenu().Ben()
assert(Status():find("Requesting scan debug") and not a.ProfilerRequests.Status())
Advance(3)
assert(Status():find("Scan debug ready") and a.ProfilerShare.Status()==2 and a.text==original)
assert(b.ProfilerShare.Status()==0 and c.ProfilerShare.Status()==0)
assert(a.Profiler.Snapshot().running and b.Profiler.Snapshot().running and #timers==0)
local reports = {}
a.ProfilerShare.Menu(nil,{CreateTitle=function() end,CreateButton=function(_,label,open)
    assert(label:find("Ben") and label:find("Private"))
    reports[label:find("Scan debug") and "scan" or "profile"] = open
end})
reports.scan()
assert(a.text==expected and a.title:find("scan debug"))
reports.profile()
assert(a.text==original)
ScanMenu().Ben()
Advance(1)
assert(Status():find("Cooling") and not b.engine.profileAnswer)
b.Profiler.Stop()
Advance(5)
Request()
assert(b.engine.profileAnswer)
b.Profiler.Start()
b.Profiler.Wrap("New local data", function() end)()
Advance(12)
assert(Status():find("interrupted") and b.Profiler.Snapshot().running and b.Profiler.Report():find("New local data"))
b.Profiler.Stop()
Advance(50)
Request()
b.ProfilerRequests.SetAllowed(false)
Advance(12)
assert(Status():find("interrupted") and not b.engine.profileAnswer and a.text:find("Remote scope 26"))
b.ProfilerRequests.SetAllowed(true)
Advance(50)
Request()
b.engine.Reset()
Advance(12)
assert(not b.engine.profileAnswer and b.Profiler.Report():find("New local data"))
Advance(600)
assert(a.ProfilerShare.Status()==0 and not a.text)
-- Turning off automatic replies after snapshot creation also cancels queued fragments.
ScanMenu().Ben()
Advance(.25)
assert(b.engine.profileAnswer and b.engine.profileAnswer.scan)
b.ProfilerRequests.SetAllowed(false)
Advance(4)
assert(Status():find("interrupted") and a.ProfilerShare.Status()==0)
local function Packet(text) return a.ProfilerShare.Packets(text,Now())[1] end
local member = a.engine.members.Ben
local header = "QuestLoom · Auction scan · Native"
assert(not a.ProfilerShare.Receive(member, Packet(header)))
assert(not a.ProfilerShare.Receive(member, Packet(header), false, true))
assert(not a.ProfilerShare.Receive(member, Packet(header.."|Hitem:1"), true, true))
assert(not a.ProfilerShare.Receive(member, Packet("QuestLoom profiler · stopped · 10s"), true, true))
assert(a.ProfilerShare.Status()==0)
print("Verified private profile and auction debug requests, compatibility, consent, session reset and expiry")
