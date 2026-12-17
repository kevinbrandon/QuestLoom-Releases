local _,addon = ...
local Compare,W,T = {},addon.GuildWire,addon.GuildTransport
addon.GuildCompare = Compare
-- Only send a numeric item string to a selected online owner.
function Compare.Attach(e,changed)
    local sent,answered = {},{}
    function e.Check(subject,owner,link)
        local ref = link and link:match("(item:%d+[:%d%-]*)")
        local peer = e.peers[owner]
        if not ref or #ref > 140 or not peer or not e.members[subject] then return "Live check unavailable" end
        local token = W.Hash(subject..ref)
        local prior = sent[token]
        if prior and prior.peer == peer and e.clock()-prior.at < 30 then return prior.result or "Waiting for reply" end
        local request = T.Random()
        local job = { peer=peer,request=request,at=e.clock() }
        if not e.Tell(owner,table.concat({"Q",request,token,W.Encode(subject),ref},"|"),1,
            function() return e.members[subject] and not e.settings.ignore[subject] end) then return "Live check unavailable" end
        sent[token] = job
        return "Waiting for reply"
    end
    function e.Reply(subject,link)
        local ref = link and link:match("(item:%d+[:%d%-]*)")
        local job = ref and sent[W.Hash(subject..ref)]
        if job and e.clock()-job.at < 30 then return job.result or "Waiting for reply" end
    end
    function e.interactive(id,f)
        local peer = e.peers[id]
        if f[1] == "R" then
            local job = sent[f[3]]
            local results = { clear="Clear score upgrade",possible="Possible upgrade",none="No score gain",
                review="Needs review",unavailable="Comparison unavailable" }
            if job and peer == job.peer and job.request == f[2] and e.clock()-job.at < 30 and results[f[4]] then
                job.result = results[f[4]]
                changed()
            end
            return
        end
        assert(#f == 5 and #f[2] == 8 and #f[3] == 8 and #f[5] <= 140 and f[5]:match("^item:%d+[:%d%-]*$"))
        if answered[id] and answered[id]+5 > e.clock() then return end
        answered[id] = e.clock()
        local subject = W.Decode(f[4])
        local function Allowed()
            local m = e.members[subject]
            return m and (m.current or m.alt) and addon.GuildConsent.Audience(e.settings,subject,"compare")
        end
        local status = "unavailable"
        if Allowed() then
            local m = e.members[subject]
            local snapshot = addon.GuildExchange.Snapshot(m)
            local item = addon.GuildGear.Read(f[5],false,true)
            local results = addon.GuildGear.Candidates(item,{{name=m.name,level=m.level,classID=m.classID,snapshot=snapshot}})
            if results[1] then status = results[1].state end
        end
        e.Tell(id,table.concat({"R",f[2],f[3],status},"|"),1,function() return status=="unavailable" or Allowed() end)
    end
end
