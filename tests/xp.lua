local QL = { Tracker = {} }
assert(loadfile("XPMonitor.lua"))("QuestLoom", QL)
-- Waypoint activity, death and quest reward ordering
do
    local m=QL.XPMonitor
    local t, xp, level, max, speed, life=100,120,20,1000,7,"alive"
    GetTime=function() return t end
    UnitLevel=function() return level end
    UnitXP=function() return xp end
    UnitXPMax=function() return max end
    GetUnitSpeed=function() return speed end
    UnitAffectingCombat=function() return false end
    UnitIsAFK=function() return false end
    UnitIsDeadOrGhost=function() return life~="alive" end
    local w, state, checked, measuring
    QL.Tracker.SetXPState=function(stop,status,target,last) w,state,checked,measuring=stop,status,last,target end
    local saved,prefs={xp=800,seconds=900},{}
    local function quest(id,kind)
        return {questID=id,title="Quest "..id,kind=kind or "objective",estimate={xp=200,seconds=30,rate=400}}
    end
    local function tick(now) t=now m.Tick() end
    local function gain(amount) xp=xp+amount m.OnEvent("PLAYER_XP_UPDATE","player") end
    m.Init(saved,prefs)
    m.SetRouteEnabled(true)
    assert(not w and not saved.xp and not saved.seconds)
    m.SetTarget(quest(432),"xp")
    assert(w and w.xp==0 and w.seconds==0)
    for i=101,120 do tick(i) end
    gain(40)
    assert(w.xp==40 and w.seconds==20 and measuring=="Quest 432")
    local first=w
    local rebuilt=quest(432)
    rebuilt.worldX=203
    m.SetTarget(rebuilt,"xp")
    assert(w==first and w.xp==40 and w.seconds==20)
    t=121
    m.OnEvent("PLAYER_DEAD")
    assert(state=="dead" and w==first and w.seconds==20)
    life="dead"
    tick(135) gain(25)
    life="ghost"
    m.OnEvent("PLAYER_ALIVE") -- Spirit release isn't resurrection.
    m.SetTarget(quest(999),"xp") -- A reroute from the graveyard must not reset the paused stopwatch.
    tick(140)
    assert(w==first and w.xp==40 and w.seconds==20 and state=="dead")
    life="alive"
    t=150 m.OnEvent("PLAYER_UNGHOST")
    assert(w==first and w.seconds==20 and w.xp==40)
    tick(153)
    assert(w.seconds==23 and state=="tracking")
    rebuilt.objectiveIndex = 1
    m.SetTarget(rebuilt,"xp")
    local priorObjective = w
    rebuilt.objectiveIndex = 2
    m.SetTarget(rebuilt,"xp")
    assert(w~=priorObjective and w.seconds==0 and measuring=="Quest 432")
    m.SetTarget(quest(432,"turnIn"),"xp")
    assert(w~=first and w.xp==0 and w.seconds==0)
    tick(154) tick(155)
    assert(w.seconds==2)
    m.OnEvent("QUEST_TURNED_IN",432,200)
    t=155.4
    m.SetTarget(quest(433),"xp")
    assert(w.seconds==0 and w.xp==0 and not checked)
    tick(156) gain(200)
    tick(157)
    assert(w.xp==0 and saved.last and saved.last==checked and checked.xp==240 and checked.seconds==25)
    assert(checked.estimatedSeconds==30 and checked.title=="Quest 432")
    gain(30)
    assert(w.xp==30 and math.abs(w.seconds-1.6)<0.0001)
    -- The same rescue logic does not swallow the next kill when turn-in XP already arrived.
    tick(160) gain(200)
    m.OnEvent("QUEST_TURNED_IN",433,200)
    t=160.4 m.SetTarget({nodeKey="herb",label="Gather herb"},"xp")
    tick(161) gain(17)
    assert(w.key=="gather:herb" and w.xp==17 and checked.title=="Quest 433")
    local last=checked
    m.SetTarget({nodeKey="herb",label="Gather herb"},"xp")
    assert(w.xp==17)
    m.SetTarget(quest(435,"possiblePickup"),"xp")
    assert(w.xp==0 and w.seconds==0 and checked==last)
    local pickup=w
    m.SetTarget(quest(435,"pickup"),"xp")
    assert(w==pickup)
    -- A short death and ghost run never count as active, even if ticked under the idle grace.
    t=162 life="dead" m.OnEvent("PLAYER_DEAD")
    t=163 life="alive" m.OnEvent("PLAYER_ALIVE")
    tick(164)
    assert(w.seconds==1 and state=="tracking")
    -- Clear yesterday's direction and keep the completed comparison on a fresh addon load.
    m.Init(saved,prefs)
    m.SetRouteEnabled(true)
    assert(not w and checked==last)
    m.SetTarget(quest(436),"xp")
    m.Reset()
    assert(w.xp==0 and w.seconds==0 and not checked)
    print("Verified fresh waypoint totals, stable rebuild identity, death and ghost exclusion, resurrection, prior estimate check, and quest reward attribution")
end

-- Next-level forecast and level-up event ordering
do
    local monitor=QL.XPMonitor
    local time,xp,cap,level,max,dead=100,650,60,20,1000,false
    GetTime=function() return time end
    UnitLevel=function() return level end
    UnitXP=function() return xp end
    UnitXPMax=function() return max end
    GetMaxPlayerLevel=function() return cap end
    GetUnitSpeed=function() return 7 end
    UnitIsDeadOrGhost=function() return dead end
    local forecast
    QL.Tracker.SetXPState=function(_,_,_,_,value) forecast=value end
    local function tick(now) time=now monitor.Tick() end
    monitor.Init({}, {})
    monitor.SetRouteEnabled(true)
    monitor.SetTarget({questID=1},"xp")
    assert(forecast.level==21 and forecast.remaining==350 and not forecast.seconds)
    for now=101,115 do tick(now) end
    assert(forecast.remaining==350 and not forecast.seconds, "Zero rate must not make an ETA")
    for now=116,129 do tick(now) end
    time=130 xp=750
    monitor.OnEvent("PLAYER_XP_UPDATE","player")
    assert(forecast.remaining==250 and forecast.seconds==75, "250 XP at 200 XP/min takes 75 seconds")
    dead=true
    monitor.OnEvent("PLAYER_DEAD")
    tick(155)
    assert(forecast.remaining==250 and forecast.seconds==75, "A paused ETA must not tick down")
    dead=false
    monitor.OnEvent("PLAYER_UNGHOST")
    assert(forecast.seconds==75)
    monitor.SetTarget({questID=2},"xp")
    assert(forecast.remaining==250 and not forecast.seconds,"Changing waypoint must clear its rate")
    monitor.OnEvent("PLAYER_LEVEL_UP",21)
    assert(not forecast, "Old level projection stayed visible during level-up")
    tick(156)
    assert(not forecast,"Stale level getters must not republish previous forecast")
    level,xp,max=21,100,1400
    tick(157)
    assert(forecast.level==22 and forecast.remaining==1300 and not forecast.seconds)
    GetMaxPlayerLevel=function() return 21 end
    tick(158)
    assert(not forecast,"Capped characters should not show a next level")
    GetMaxPlayerLevel=function() return 60 end
    xp,max=0,0
    tick(159)
    assert(not forecast)
    print("Verified next-level ETA arithmetic, 15-second warmup, zero rate, paused time, new waypoints, level-up refresh, and max level")
end
