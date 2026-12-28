local _, addon = ...
local Progress = {}
addon.CharacterProgress = Progress

-- Full histories stay local. Guild sharing uses a sampled copy. Numeric keys
-- are skill line IDs, so renamed professions keep their own history.
local LIMIT, HEIGHT = 120, 55
local colors = { gold={1,.77,.25}, xp={.72,.56,1}, skill={.28,.86,.78} }

local function Valid(n)
    return (not issecretvalue or not issecretvalue(n)) and type(n) == "number" and n >= 0 and n < math.huge
end

function Progress.Record(record, key, value, at, level, xp, maximum)
    if not record or not Valid(value) or not Valid(at) or at == 0 then return end
    local history = record.progressHistory or {}
    local samples = history[key] or {}
    local last = samples[#samples]
    if last and (last.at > at or (last.value == value and last.level == level and last.maximum == maximum)) then return end
    -- The XP counter can roll over before the character level changes.
    if key == "xp" and last and (level < last.level or (level == last.level and xp < last.xp)) then return end
    if last and last.at == at then
        samples[#samples] = nil
    elseif #samples >= LIMIT then
        -- Thin older changes and preserve the first observation and recent detail.
        local half = LIMIT / 2
        for i = 1, half / 2 do samples[i] = samples[i * 2 - 1] end
        for i = half + 1, LIMIT do samples[i - half / 2] = samples[i] end
        for i = LIMIT - half / 2 + 1, LIMIT do samples[i] = nil end
    end
    samples[#samples+1] = {at=at, value=value, level=level, xp=xp, maximum=maximum}
    history[key], record.progressHistory = samples, history
    if addon.GuildExchange then addon.GuildExchange.Mark("progress") end
    local ui = addon.GuildWorkspace
    if ui and ui.Current() == "Characters" then ui.Refresh() end
end

function Progress.ObserveXP()
    if not (UnitLevel and UnitXP and UnitXPMax) then return end
    local level, xp, maximum = UnitLevel("player"), UnitXP("player"), UnitXPMax("player")
    if not Valid(level) or level < 1 or not Valid(xp) or not Valid(maximum) or xp > maximum then return end
    local cap = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if Valid(cap) and cap > 0 and level == cap then
        xp, maximum = 0, 0
    elseif maximum == 0 then return end
    local value = level + (maximum > 0 and xp / maximum or 0)
    Progress.Record(addon.CharacterStorage.Current(), "xp", value, GetServerTime(), level, xp, maximum)
end

local function Value(key, point)
    if key == "gold" then
        local n = point.value
        return ("%dg %ds %dc"):format(math.floor(n/10000), math.floor(n/100)%100, n%100)
    elseif key == "xp" then
        return "Lv "..point.level..(point.maximum > 0 and (" · %d / %d XP"):format(point.xp, point.maximum) or " · Max level")
    end
    return tostring(point.value)
end

local function Stamp(point)
    return date("%b %d %H:%M:%S", point.at)
end

function Progress.AddRows(rows, record, shared, age)
    local history = shared or record.progressHistory
    rows[#rows+1] = {key="progress", heading=true, title="Progress over time", right=shared and ("Shared · "..age) or "Local history"}
    if not history then
        rows[#rows+1] = {title="Log in on this character to start tracking.", wrap=true}
        return
    end
    local function Add(key, title)
        local points = history[key]
        if not points or not points[1] then return end
        local last = points[#points]
        local model = {key="progress:"..key, title=title.." · "..Value(key,last)}
        if #points == 1 then
            model.meta = "First observation · "..Stamp(last)
        else
            model.height = 116
            model.trend = {points=points, key=key}
            model.hint = "First · "..Stamp(points[1]).." · "..Value(key,points[1]).."\nLatest · "..Stamp(last).." · "..Value(key,last)
        end
        rows[#rows+1] = model
    end
    Add("gold", "Gold")
    Add("xp", "Experience")
    if shared then
        for _, id in ipairs(addon.GuildManifest.latest.professions) do
            if history[id] then Add(id, addon.ProfessionKnowledge.SkillLabel(id) or "Profession "..id) end
        end
    else
        for _, skill in ipairs(addon.ProfessionKnowledge.List(record)) do Add(skill.id, skill.name) end
    end
end

local function Label(graph, anchor, x, y, align)
    local text = graph:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint(align, graph, anchor, x, y)
    text:SetTextColor(.72,.79,.82)
    return text
end

local function Create(row)
    local graph = CreateFrame("Frame", nil, row)
    graph:SetPoint("BOTTOMLEFT", 64, 25)
    graph.lines = {}
    graph.high = Label(graph, "TOPLEFT", -6, 0, "RIGHT")
    graph.low = Label(graph, "BOTTOMLEFT", -6, 0, "RIGHT")
    graph.first = Label(graph, "BOTTOMLEFT", 0, -6, "TOPLEFT")
    graph.last = Label(graph, "BOTTOMRIGHT", 0, -6, "TOPRIGHT")
    for i=0,2 do
        local grid = graph:CreateTexture(nil, "BACKGROUND")
        grid:SetPoint("BOTTOMLEFT", 0, i*HEIGHT/2)
        grid:SetPoint("BOTTOMRIGHT", 0, i*HEIGHT/2)
        grid:SetHeight(1)
        grid:SetColorTexture(.47,.65,.76,.25)
    end
    graph.dot = graph:CreateTexture(nil, "OVERLAY")
    graph.dot:SetSize(5,5)
    return graph
end

local function Tick(key, value)
    if key == "gold" then
        if value >= 10000 then return ("%.2fg"):format(value/10000) end
        if value >= 100 then return ("%.2fs"):format(value/100) end
        return value.."c"
    end
    return key == "xp" and ("%.3f"):format(value) or tostring(value)
end

function Progress.Draw(row, trend, width)
    local graph = row.graph or Create(row)
    row.graph = graph
    local w = math.max(1, width-80)
    graph:SetSize(w, HEIGHT)
    local key, points = trend.key, trend.points
    local color = colors[key] or colors.skill
    local first, last = points[1], points[#points]
    local lo, hi = first.value, first.value
    for _, p in ipairs(points) do lo, hi = math.min(lo,p.value), math.max(hi,p.value) end
    graph.high:SetText(Tick(key,hi))
    graph.low:SetText(lo == hi and "" or Tick(key,lo))
    local format = last.at-first.at < 60 and "%H:%M:%S" or w < 225 and "%m/%d %H:%M" or "%b %d %H:%M"
    graph.first:SetText(date(format,first.at))
    graph.last:SetText(date(format,last.at))
    local x, y
    for i, p in ipairs(points) do
        local px = w*(p.at-first.at)/(last.at-first.at)
        local py = hi == lo and HEIGHT/2 or HEIGHT*(p.value-lo)/(hi-lo)
        if i > 1 then
            local line = graph.lines[i-1] or graph:CreateLine(nil,"ARTWORK")
            graph.lines[i-1] = line
            line:SetThickness(2)
            line:SetColorTexture(color[1], color[2], color[3], 1)
            line:SetStartPoint("BOTTOMLEFT", graph, x, y)
            line:SetEndPoint("BOTTOMLEFT", graph, px, py)
            line:Show()
        end
        x,y = px,py
    end
    for i=#points,#graph.lines do graph.lines[i]:Hide() end
    graph.dot:SetPoint("CENTER",graph,"BOTTOMLEFT",x,y)
    graph.dot:SetColorTexture(color[1],color[2],color[3],1)
    graph:Show()
end
