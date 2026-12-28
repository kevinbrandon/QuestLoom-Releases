-- Read-only inspection of a shared Forever build. Use the sender's ranks,
-- never the inspecting player's active talent config or pending changes.
local _, addon = ...
local View = {}
addon.GuildTalentView = View
local present = addon.GuildPresentation
local gold, green, grey = {1, .78, .12}, {.29, 1, .42}, {.38, .41, .44}

function View.Read(class, group, data)
    if type(data) ~= "table" or data.class ~= class or data.group ~= group then return end
    return View.FromTrees(class, data.trees)
end

function View.FromTrees(class, trees)
    local catalog = addon.GuildTalentCatalog[class]
    if not catalog then return end
    local ok, key, totals = pcall(addon.GuildWire.Ranks, class, trees)
    if not ok then return end
    local ranks = {}
    for t, tree in ipairs(catalog) do
        local cells = {}
        for _, cell in ipairs(trees[t]) do cells[cell[1]*100 + cell[2]] = cell[3] end
        ranks[t] = {}
        for i, node in ipairs(tree) do ranks[t][i] = cells[node.row*100 + node.col] end
    end
    return { class = class, key = key, totals = totals, ranks = ranks, catalog = catalog }
end

function View.MainTree(build)
    local main = 1
    for t=2,3 do
        if build.totals[t] > build.totals[main] then main = t end
    end
    return main
end

function View.Wide(width) return width >= 600 end

function View.LevelHint(build)
    local function Describe(pick)
        local node = build.catalog[pick.tree][pick.index]
        local name = present.Spell(node.spell, ("Row %d, column %d"):format(node.row, node.col))
        return ("%s %d/%d"):format(name, pick.rank, node.max)
    end
    if not build.pick then return "First point at level 10 · " .. Describe(build.upcoming) end
    local hint = "|cff66e6ffSuggested · " .. Describe(build.pick) .. "|r"
    if build.upcoming then hint = hint .. "    Next · " .. Describe(build.upcoming) end
    return hint
end

local function Talent(build, t, index, shared)
    local tree = build.catalog[t]
    local node = tree[index]
    local rank = build.ranks[t][index]
    local name, icon = present.Spell(node.spell, "Talent name unavailable")
    local parent = tree[node.parent]
    local requires
    if parent then
        local required = present.Spell(parent.spell, "talent in row " .. parent.row .. ", column " .. parent.col)
        requires = ("Requires %s (%d/%d)"):format(required, build.ranks[t][node.parent], parent.max)
    end
    local meta = ("Rank %d/%d · Row %d · Column %d"):format(rank, node.max, node.row, node.col)
    if build.name then
        meta = ("Level %d target %d/%d"):format(build.level or 60, rank, node.max)
        if shared then meta = meta .. (" · Shared %d/%d"):format(shared.ranks[t][index], node.max) end
    end
    return { title = name, icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
        meta = meta, selected = build.pick and build.pick.tree == t and build.pick.index == index,
        hint = requires, spell = node.spell, rank = rank, max = node.max }
end

function View.List(build, tree, shared)
    local rows = {}
    for i in ipairs(build.catalog[tree]) do
        local row = Talent(build, tree, i, shared)
        row.key, row.right = i, row.rank .. "/" .. row.max
        if shared then row.right = ("Shared %d · Target %d"):format(shared.ranks[tree][i], row.rank) end
        row.meta = row.hint or "Row " .. build.catalog[tree][i].row
        if row.selected then row.meta = "Level " .. build.level .. " pick · " .. row.meta end
        row.hint = "Column " .. build.catalog[tree][i].col
        rows[i] = row
    end
    return rows
end

local function Node(grid, tip, hide)
    local button = CreateFrame("Button", nil, grid)
    button.rim = button:CreateTexture(nil, "BACKGROUND")
    button.rim:SetAllPoints()
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 2, -2)
    button.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    button.icon:SetTexCoord(.07, .93, .07, .93)
    local badge = button:CreateTexture(nil, "OVERLAY")
    badge:SetColorTexture(.015, .018, .026, .96)
    badge:SetPoint("BOTTOMRIGHT", 1, -1)
    badge:SetSize(14, 14)
    button.badge = badge
    button.count = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.count:SetPoint("CENTER", badge)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, .92, .56, .22)
    button:SetScript("OnEnter", function(self)
        local model = self.model
        local api = _G.C_Spell
        if api and api.GetSpellDescription then
            local ok, text = pcall(api.GetSpellDescription, model.spell)
            if ok and addon.GuildWorkspace.Plain(text, "string") then model.right = text end
        end
        tip(self, model)
    end)
    button:SetScript("OnLeave", hide)
    button:SetScript("OnHide", hide)
    return button
end

-- The catalog has vertical and rightward prerequisites. Keep all three
-- strokes behind the buttons, with the point touching the destination rim.
local function Arrow(grid, index, from, to, size, color)
    local edge = grid.edges[index]
    if not edge then
        edge = {}
        for i = 1, 3 do
            edge[i] = grid:CreateLine(nil, "ARTWORK")
            edge[i]:SetThickness(2)
        end
        grid.edges[index] = edge
    end
    local function Stroke(line, x, y, u, v)
        line:SetColorTexture(color[1], color[2], color[3], 1)
        line:SetStartPoint("TOPLEFT", grid, x, -y)
        line:SetEndPoint("TOPLEFT", grid, u, -v)
        line:Show()
    end
    local dx, dy = from.x == to.x and 0 or 1, from.y == to.y and 0 or 1
    local x, y = to.x - dx * size/2, to.y - dy * size/2
    local length = math.min(5, size/5)
    Stroke(edge[1], from.x, from.y, x, y)
    Stroke(edge[2], x, y, x - (dx + dy)*length, y - (dy - dx)*length)
    Stroke(edge[3], x, y, x - (dx - dy)*length, y - (dy + dx)*length)
end

local function CreateGrid(modal)
    local grid = CreateFrame("Frame", nil, modal)
    grid.nodes, grid.edges = {}, {}
    local ground = grid:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints()
    ground:SetColorTexture(.045, .075, .10, 1)
    grid.art = grid:CreateTexture(nil, "BORDER")
    grid.art:SetAllPoints()
    grid.art:SetAlpha(.72)
    return grid
end

function View.Draw(modal, build, selected, width, height, tip, hide, shared, top)
    local grid = modal.talentGrid or CreateGrid(modal)
    modal.talentGrid = grid
    local wide = View.Wide(width)
    local focus = not wide and selected or 0
    local compared = shared and shared.key
    grid:Show()
    if grid.class == build.class and grid.key == build.key and grid.focus == focus and grid.compared == compared
        and grid.guide == build.name and grid.level == build.level
        and grid:GetWidth() == width and grid:GetHeight() == height then return end
    grid.class, grid.key, grid.focus, grid.compared = build.class, build.key, focus, compared
    grid.guide, grid.level = build.name, build.level
    grid:SetPoint("TOPLEFT", 12, -(top or 102))
    grid:SetSize(width, height)
    local atlas = "talent-background-" .. addon.GuildParties.Class(build.class).file:lower()
    local art = wide and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    grid.art:SetShown(art ~= nil and art ~= false)
    if art then grid.art:SetAtlas(atlas, false) end

    local panel = width / (wide and 3 or 1)
    local step = math.floor(math.min((height - 8) / 7, (panel - 12) / 4, 60))
    local size = math.max(12, math.floor(step * .68))
    local used, arrows = 0, 0
    for t, tree in ipairs(build.catalog) do
        if wide or selected == t then
            local center = wide and (t - .5) * panel or width/2
            local offset = used
            for i, node in ipairs(tree) do
                used = used + 1
                local button = grid.nodes[used] or Node(grid, tip, hide)
                grid.nodes[used] = button
                hide(button)
                local model = Talent(build, t, i, shared)
                local color = model.selected and {.4, .9, 1} or model.rank == 0 and grey or model.rank == node.max and gold or green
                button.model, button.tree = model, t
                button.x = math.floor(center + (node.col - 2.5) * step)
                button.y = math.floor(height/2 + (node.row - 4) * step)
                button:ClearAllPoints()
                button:SetPoint("CENTER", grid, "TOPLEFT", button.x, -button.y)
                button:SetSize(size, size)
                button.rim:SetColorTexture(color[1], color[2], color[3], 1)
                button.icon:SetTexture(model.icon)
                button.icon:SetDesaturated(model.rank == 0)
                local brightness = model.rank == 0 and .48 or 1
                button.icon:SetVertexColor(brightness, brightness, brightness)
                button.badge:SetShown(model.rank > 0)
                button.count:SetText(model.rank > 0 and tostring(model.rank) or "")
                button.count:SetTextColor(unpack(color))
                button:Show()
                if node.parent > 0 then
                    arrows = arrows + 1
                    Arrow(grid, arrows, grid.nodes[offset + node.parent], button, size, model.rank > 0 and gold or grey)
                end
            end
        end
    end
    for i = used + 1, #grid.nodes do grid.nodes[i]:Hide() end
    for i = arrows + 1, #grid.edges do
        for _, line in ipairs(grid.edges[i]) do line:Hide() end
    end
end
