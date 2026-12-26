local _, addon = ...
local Sync = {}
addon.GuildSync = Sync
local PREFIX, LIVE_FOR, HEARTBEAT = "QuestLoomGuild2", 120, 55
local options, context, changed, registered
local state, intents, lastSent, lastAt = nil, {}, nil, nil

local function Plain(value, kind)
    return (not issecretvalue or not issecretvalue(value)) and type(value) == kind
end

function Sync.Register()
    if registered then return true end
    local chat = _G.C_ChatInfo
    if not (chat and chat.RegisterAddonMessagePrefix and chat.SendAddonMessage) then return end
    local ok, result = pcall(chat.RegisterAddonMessagePrefix, PREFIX)
    registered = ok and ((Plain(result, "boolean") and result) or (Plain(result, "number") and (result == 0 or result == 1)))
    return registered
end

function Sync.Send(message, channel, target)
    if not Plain(message, "string") or #message > 255 or not Sync.Register() then return end
    local chat = _G.C_ChatInfo
    if chat.InChatMessagingLockdown then
        local blocked = chat.InChatMessagingLockdown()
        if not Plain(blocked, "boolean") or blocked then return end
    end
    local ok, result = pcall(chat.SendAddonMessage, PREFIX, message, channel, target)
    local codes = Enum and Enum.SendAddonMessageResult
    if channel == "WHISPER" and (not ok or not Plain(result,"number") and not (Plain(result,"boolean") and result)
        or Plain(result,"number") and result ~= (codes and codes.Success or 0) and
        not (codes and (result == codes.AddonMessageThrottle or result == codes.ChannelThrottle))) then
        return false,"unsupported"
    end
    return ok and ((Plain(result, "number") and result == (codes and codes.Success or 0))
        or (Plain(result, "boolean") and result))
end

function Sync.ScopeChanged()
    if addon.ProfilerShare then addon.ProfilerShare.Clear() end
    if addon.GuildExchange then addon.GuildExchange.Stop() end
    state, intents, lastSent, lastAt = nil, {}, nil, nil
end

function Sync.Seeking() return state ~= nil end
function Sync.Intent()
    return state
end

function Sync.NeedsTick()
    return addon.GuildExchange ~= nil or state ~= nil or (lastSent ~= nil and lastSent ~= "IX")
end

function Sync.SetIntent(value)
    state = value
    Sync.Tick(GetTime())
    if changed then changed() end
end

function Sync.Tick(now)
    if not options then return end
    if addon.GuildExchange then addon.GuildExchange.Tick() end
    if addon.ProfilerShare then addon.ProfilerShare.Prune() end
    if state or lastSent then
        local text = state and ("I%d,%d,%d,%d"):format(state.flags, state.dungeon or 0, state.access and 1 or 0,
            state.switching and 1 or 0) or "IX"
        if text ~= lastSent or (state and now - lastAt >= HEARTBEAT) then
            local engine = addon.GuildExchange and addon.GuildExchange.Current()
            if (not engine or engine.queue.Allow(#text,text=="IX")) and Sync.Send(text, "GUILD") then
                lastSent, lastAt = text, now
                if engine then engine.queue.sent=engine.queue.sent+#text end
            end
        end
    end
end

function Sync.Lookup(key, now)
    local record = intents[key]
    if record and now - record.at < LIVE_FOR then return record end
    intents[key] = nil
end

function Sync.Receive(prefix, body, channel, sender)
    if not Plain(prefix, "string") or prefix ~= PREFIX then return false end
    if not Plain(body, "string") or #body > 255 or not Plain(sender, "string") or not Plain(channel, "string") then return true end
    local scope, members = context()
    local key = addon.GuildRoster.Key(sender)
    local member = key and members and members[key]
    if not scope or not member or member.current or member.ambiguous or not (member.identityGUID or member.identity) then return true end
    if body:sub(1,2) == "P|" then
        if channel == "GUILD" and addon.ProfilerShare then addon.ProfilerShare.Receive(member, body) end
        return true
    end
    if channel == "WHISPER" or body:sub(1,2) == "H|" then
        if addon.GuildExchange then addon.GuildExchange.Receive(member,body,channel) end
        return true
    end
    local now = GetTime()
    if channel == "GUILD" and body == "IX" then
        intents[key] = nil
    elseif channel == "GUILD" and body:sub(1, 1) == "I" then
        local flags, dungeon, access, switching = body:match("^I(%d%d?),(%d%d?%d?%d?%d?),([01]),([01])$")
        flags, dungeon = tonumber(flags), tonumber(dungeon)
        if not flags or flags > 63 or not dungeon or dungeon > 32767 or member.online == false then return true end
        intents[key] = { flags = flags, dungeon = dungeon, access = access == "1", switching = switching == "1",
            at = now, identity = member.identityGUID }
    end
    if changed then changed() end
    return true
end

function Sync.Init(saved, getContext, onChanged)
    options, context, changed = saved, getContext, onChanged
    if addon.GuildExchange then addon.GuildExchange.Init(changed) end
end
