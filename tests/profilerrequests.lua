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
        a.text, a.owner = text, owner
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
a.engine.peers.Cleo.caps="0O"
assert(not Menu().Cleo, "Hide old clients")
a.engine.settings.ignore.Ben=true
assert(not Menu().Ben)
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
b.ProfilerRequests.SetAllowed(true)
Advance(5)
b.Profiler.Start()
Request()
assert(Status():find("Already recording") and b.Profiler.Snapshot().running)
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
print("Verified private 10s profiler requests, discovery, cooldown, opt-out, preemption, session reset and expiry")
