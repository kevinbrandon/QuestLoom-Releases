local _, addon = ...
local ui, present, finder = addon.GuildWorkspace, addon.GuildPresentation, addon.GuildFinder
local codec = addon.GuildFlags

local function Sharing(state)
    local guild, live, tag, quests, _, alts = finder.Status()
    local saved = finder.GuildSettings()
    local controls = {}
    if not guild or not saved then return { rows = { { title = "Join a guild to configure sharing." } }, controls = controls } end
    local rows = {}
    local panel = state.panel == "Character data" and "Character data" or "Live profile"
    if addon.GuildPermissions then
        for _, name in ipairs({"Live profile", "Character data"}) do
            controls[#controls+1] = {label=name,selected=panel == name,action=function()
                state.panel, state.anchor = name, {}
            end}
        end
    end
    if panel == "Live profile" then
        local seeking = addon.GuildSync.Seeking()
        rows = {
            { heading = true, title = "Live profile", meta = "See Character data for separate sharing and retention settings." },
            present.Check("Share my guild profile", live, function() finder.SetSharing(not live) end),
            present.Check("Share my BattleTag", tag, function() finder.SetAccountSharing(not tag) end,
                "Requires live profile sharing and an available BattleTag.", not live or finder.OwnBattleTag() == nil),
            present.Check("Link my guild alts", alts, function() finder.SetAltSharing(not alts) end, "Requires shared BattleTag.", not tag),
            present.Check("Share active quests", quests, function() finder.SetQuestSharing(not quests) end,
                "Live goals only.", not live),
            present.Check("Looking for partners", seeking, function()
                if seeking then finder.SetIntent(nil)
                else finder.SetIntent({ flags = codec.Has(saved.planFlags, 4) and saved.planFlags or (saved.planFlags or 0) + 4,
                    switching = saved.willingSwitch }) end
            end, "Your availability expires after you leave."),
            present.Check("Share my map position", finder.MapSharing and finder.MapSharing(), function()
                finder.SetMapSharing(not finder.MapSharing())
            end, "Send this character’s coordinates to the guild every 5 seconds while moving. Independent of profile sharing."),
        }
    elseif addon.GuildPermissions then addon.GuildPermissions.Sharing(rows,state) end
    return { rows = rows, controls = controls }
end
ui.Register("Sharing", Sharing)
