local _, addon = ...
local ui, present = addon.GuildWorkspace, addon.GuildPresentation
local classes = {1, 2, 3, 4, 5, 7, 8, 9, 11}
local uses = {"Tanking", "Damage", "Healing", "Interrupts", "Control", "Defense", "Support", "Pets", "Utility"}
local catalog = {}

-- Plain text only. No macro slots, bindings or action bars are modified.
local function Add(class, use, title, tip, commands, targeting)
    local name = class == 0 and "General" or addon.GuildParties.Class(class).name
    local text = "#showtooltip\n" .. commands
    catalog[#catalog+1] = {
        class=class, name=name, use=use, title=title, tip=tip, text=text, targeting=targeting,
        key=name .. "/" .. title,
        search=table.concat({name, use, title, tip, commands, targeting or ""}, " "):lower(),
    }
end

local function Friendly(class, use, spell, tip)
    Add(class, use, spell, tip, "/cast [mod:shift,@player][@mouseover,help,nodead][help,nodead] " .. spell,
        "Hover a living ally or select one. Hold Shift to cast on yourself.")
end

local function Hostile(class, use, spell, tip)
    Add(class, use, spell, tip, "/cast [@mouseover,harm,nodead][harm,nodead] " .. spell,
        "A living enemy under the pointer takes priority over your target.")
end

local function Focus(class, use, spell, tip)
    Add(class, use, spell, tip, "/cast [mod:shift,@focus,harm,nodead][nomod:shift,harm,nodead] " .. spell,
        "Use on your target. Hold Shift for your focus only. Set one first with /focus.")
end

local function Revive(class, spell)
    Add(class, "Support", spell, "Resurrect a fallen ally out of combat.",
        "/cast [nocombat,@mouseover,help,dead][nocombat,help,dead] " .. spell,
        "Hover a dead party member’s frame or target their body.")
end

local function Melee(class, use, spell, tip)
    Add(class, use, spell, tip, "/startattack [harm,nodead]\n/cast [harm,nodead] " .. spell,
        "Starts swinging at your current enemy even when the ability is unavailable.")
end

local function Pet(class)
    Add(class, "Pets", "Send or recall pet", "Send your pet after your target. Hold Shift to call it back.",
        "/petattack [nomod:shift,harm,nodead]\n/petfollow [mod:shift]",
        "Requires an active pet. Follow leaves its behavior setting unchanged.")
end

-- Warrior
Melee(1, "Tanking", "Sunder Armor", "Keep swinging while building threat on a single enemy.")
Hostile(1, "Tanking", "Taunt", "Peel an enemy off a party member while keeping your target. Requires Defensive Stance.")
Add(1, "Interrupts", "Shield Bash or Pummel", "Use Pummel in Berserker Stance. In Battle or Defensive Stance, equip a shield for Shield Bash.",
    "/cast [stance:3,harm,nodead] Pummel; [stance:1/2,harm,nodead] Shield Bash")
Add(1, "Tanking", "Defensive Stance and block", "Enter Defensive Stance, then press again for Shield Block. Requires a shield.",
    "/cast [nostance:2] Defensive Stance; [stance:2] Shield Block")
Add(1, "Damage", "Charge from Battle Stance", "Out of combat, switch to Battle Stance if needed. Press again in range to Charge.",
    "/cast [nocombat,nostance:1] Battle Stance; [nocombat,stance:1,harm,nodead] Charge")
Melee(1, "Damage", "Heroic Strike", "Queue your next melee swing. Keep enough rage for your next interrupt.")
Hostile(1, "Control", "Hamstring", "Slow a fleeing enemy in melee range. Use Battle or Berserker Stance.")
Add(1, "Support", "Battle or Demoralizing Shout", "Buff nearby allies. Hold Shift to weaken nearby enemies instead.",
    "/cast [mod:shift] Demoralizing Shout; Battle Shout")

-- Paladin
Friendly(2, "Healing", "Holy Light", "Use a large heal when you have time to finish the cast.")
Friendly(2, "Healing", "Flash of Light", "Top up an ally without losing your current enemy.")
Friendly(2, "Support", "Purify", "Remove poison or disease from a party member.")
Friendly(2, "Support", "Blessing of Freedom", "Help a rooted or slowed ally move again.")
Friendly(2, "Defense", "Blessing of Protection", "Protect an ally from physical hits. This can interrupt their attacks and redirect enemies.")
Hostile(2, "Control", "Hammer of Justice", "Stun a nearby enemy that is susceptible to stuns.")
Add(2, "Support", "Might or Wisdom", "Bless a physical attacker with Might. Hold Shift for Wisdom on a mana user.",
    "/cast [mod:shift,@mouseover,help,nodead][mod:shift,help,nodead] Blessing of Wisdom; [nomod:shift,@mouseover,help,nodead][nomod:shift,help,nodead] Blessing of Might",
    "Hover a friendly frame or target an ally. A new blessing can replace your previous one.")
Revive(2, "Redemption")

-- Hunter
Pet(3)
Hostile(3, "Support", "Hunter's Mark", "Mark the next enemy without sending your pet.")
Hostile(3, "Control", "Concussive Shot", "Slow an enemy running toward the back line.")
Add(3, "Damage", "Start Auto Shot", "Start ranged attacks on your target. Repeated presses leave Auto Shot on.",
    "/cast [harm,nodead] !Auto Shot")
Add(3, "Pets", "Mend Pet", "Heal your living pet while another unit stays selected.", "/cast [@pet,exists,nodead] Mend Pet")
Add(3, "Pets", "Call or revive", "Call an absent pet. Hold Shift to attempt Revive Pet instead.",
    "/cast [mod:shift] Revive Pet; [nopet] Call Pet")
Add(3, "Utility", "Travel or ranged aspect", "Use Aspect of the Hawk for shooting. Hold Shift for Cheetah while traveling.",
    "/cast [mod:shift] !Aspect of the Cheetah; !Aspect of the Hawk")
Add(3, "Defense", "Feign Death and recall", "Stop attacking and call your pet back before attempting Feign Death.",
    "/stopattack\n/petfollow [pet]\n/cast Feign Death", "A pet that reengages can keep you in combat.")

-- Rogue
Melee(4, "Damage", "Sinister Strike", "Start melee attacks even when you are low on energy. Avoid this key while setting up Sap.")
Focus(4, "Interrupts", "Kick", "Interrupt a caster in melee range. Reserve enough energy.")
Hostile(4, "Control", "Blind", "Disable a second enemy. Damage can break the effect.")
Hostile(4, "Control", "Sap", "Use from Stealth on an eligible enemy before combat.")
Add(4, "Utility", "Enter Stealth", "Stop swinging and enter Stealth out of combat. Repeated presses keep you hidden.",
    "/stopattack [nocombat]\n/cast [nocombat,nostealth] Stealth")
Add(4, "Damage", "Ambush or Backstab", "Open from Stealth with Ambush. Otherwise use Backstab. Equip a dagger and get behind the enemy.",
    "/cast [stealth,harm,nodead] Ambush; [nostealth,harm,nodead] Backstab")
Add(4, "Defense", "Stop and Vanish", "Stop attacking before Vanish. Check your reagents and avoid incoming damage.",
    "/stopattack\n/cast Vanish")
Add(4, "Defense", "Sprint or Evasion", "Sprint to reposition. Hold Shift for Evasion against melee attacks.",
    "/cast [mod:shift] Evasion; Sprint")

-- Priest
Friendly(5, "Healing", "Lesser Heal", "A direct heal for your first groups.")
Friendly(5, "Healing", "Flash Heal", "Use the faster heal when a party member drops suddenly.")
Friendly(5, "Healing", "Renew", "Refresh a heal over time while moving.")
Friendly(5, "Defense", "Power Word: Shield", "Absorb a burst of damage. Check for Weakened Soul before recasting.")
Friendly(5, "Support", "Power Word: Fortitude", "Buff party frames or return a buff to a friendly player in the world.")
Add(5, "Support", "Dispel Magic", "Dispel a friendly mouseover or friendly target. Hold Shift to strip magic from your selected enemy.",
    "/cast [mod:shift,harm,nodead][nomod:shift,@mouseover,help,nodead][nomod:shift,help,nodead] Dispel Magic")
Focus(5, "Control", "Shackle Undead", "Keep an undead enemy controlled. Damage breaks the shackle.")
Revive(5, "Resurrection")

-- Shaman
Friendly(7, "Healing", "Healing Wave", "Heal a party member without switching away from the enemy.")
Friendly(7, "Healing", "Lesser Healing Wave", "Use a shorter cast when an ally needs help quickly.")
Focus(7, "Interrupts", "Earth Shock", "Interrupt a cast. Keep the shared shock cooldown available.")
Hostile(7, "Control", "Frost Shock", "Slow a runner. This also puts Earth Shock on cooldown.")
Hostile(7, "Support", "Purge", "Remove a beneficial magic effect from an enemy.")
Friendly(7, "Support", "Cure Poison", "Cleanse a poisoned ally from their party frame.")
Add(7, "Utility", "Earth totems", "Place Earthbind to slow enemies or hold Shift for Tremor against fear. Each replaces your current earth totem.",
    "/cast [mod:shift] Tremor Totem; Earthbind Totem")
Revive(7, "Ancestral Spirit")

-- Mage
Focus(8, "Control", "Polymorph", "Refresh control on a separate target. Damage can break the transformation.")
Focus(8, "Interrupts", "Counterspell", "Interrupt a caster without changing targets. Finish or cancel your own cast first.")
Friendly(8, "Support", "Remove Lesser Curse", "Cleanse a cursed party member.")
Friendly(8, "Support", "Arcane Intellect", "Refresh the buff on an ally from their frame.")
Add(8, "Defense", "Emergency Blink", "Cancel your current cast and Blink forward. Your cast stops even if Blink is unavailable.",
    "/stopcasting\n/cast Blink")
Add(8, "Damage", "Blizzard at cursor", "Start Blizzard at the pointer without a targeting circle. Aim at terrain in range before pressing.",
    "/cast [@cursor] Blizzard")
Hostile(8, "Control", "Frostbolt", "Slow an approaching enemy without changing targets.")
Add(8, "Utility", "Water or food", "Conjure water. Hold Shift for food. Leave room in your bags.",
    "/cast [mod:shift] Conjure Food; Conjure Water")

-- Warlock
Pet(9)
Focus(9, "Interrupts", "Spell Lock", "Requires an active Felhunter trained in Spell Lock and in range of the caster.")
Focus(9, "Control", "Seduction", "Requires a Succubus with Seduction. Use on a susceptible humanoid.")
Focus(9, "Control", "Banish", "Control an eligible demon or elemental while attacking another target.")
Hostile(9, "Control", "Fear", "Use where a fleeing enemy is unlikely to pull another pack.")
Hostile(9, "Damage", "Corruption", "Apply damage over time to a second enemy. Avoid controlled targets.")
Add(9, "Pets", "Health Funnel", "Channel health into your living demon. Watch your own health.",
    "/cast [@pet,exists,nodead] Health Funnel")
Add(9, "Support", "Devour Magic", "Have your Felhunter dispel a friendly mouseover or your living target. Train the pet ability first.",
    "/cast [@mouseover,help,nodead][exists,nodead] Devour Magic")

-- Druid
Friendly(11, "Healing", "Rejuvenation", "Apply a heal over time in caster form.")
Friendly(11, "Healing", "Healing Touch", "Deliver a direct heal in caster form.")
Friendly(11, "Support", "Remove Curse", "Remove a curse from an ally in caster form.")
Friendly(11, "Support", "Innervate", "Restore mana to a caster. Double-check the hovered frame before using this cooldown.")
Hostile(11, "Tanking", "Growl", "Taunt an enemy off a party member while in bear form.")
Focus(11, "Control", "Bash", "Stun a nearby enemy in bear form.")
Add(11, "Damage", "Bear attacks", "Use Maul against a single enemy. Hold Shift for Swipe near multiple enemies. Requires bear form.",
    "/cast [mod:shift,harm,nodead] Swipe; [harm,nodead] Maul")
Add(11, "Support", "Rebirth", "Resurrect a dead ally in combat. Bring the seed required by your trained rank.",
    "/cast [@mouseover,help,dead][help,dead] Rebirth", "Hover a fallen ally’s frame or target their body.")

Add(0, "Utility", "Set or clear focus", "Save the unit under the pointer or your current target. Hold Shift to clear your focus.",
    "/clearfocus [mod:shift]\n/focus [nomod:shift,@mouseover,exists][nomod:shift,exists]")
Add(0, "Utility", "Assist focus", "Select your focus’s target. Set your tank as focus before a pull.", "/assist [@focus,help,nodead]")
Add(0, "Utility", "Previous target", "Return to your previous target after briefly selecting another unit.", "/targetlasttarget")
Add(0, "Utility", "Stop casting", "Cancel your own spell or channel immediately. Useful before moving or interrupting.", "/stopcasting")

local function Setup()
    ui.Popup("Set up a macro", {
        {title="1. Choose your class and a macro", heading=true},
        {title="Check your spellbook for the abilities and read the targeting notes. These examples use English spell names.", wrap=true},
        {title="2. Copy the commands", heading=true},
        {title="Click Copy macro, press Ctrl+C on the selected text, then press Escape.", wrap=true},
        {title="3. Open /macro in chat", heading=true},
        {title="Choose the character tab for class spells or General for shared shortcuts. Click New, name it, choose an icon and paste with Ctrl+V. Use the question mark for a spell icon.", wrap=true},
        {title="4. Drag it to your action bar", heading=true},
        {title="Try it on a safe target first. A Shift keybind can take priority over a macro modifier. A mouseover outside spell range can block the target fallback.", wrap=true},
    })
end

local function Detail(entry)
    local rows = {
        {title=entry.name .. "  ·  " .. entry.use, heading=true},
        {title=entry.tip, wrap=true},
    }
    if entry.targeting then rows[#rows+1] = {title=entry.targeting, wrap=true} end
    rows[#rows+1] = {title=#entry.text .. " / 255 characters", button="Copy macro", action=function()
        ui.Copy("Copy macro  ·  Ctrl+C", entry.text)
    end}
    for line in entry.text:gmatch("[^\n]+") do
        rows[#rows+1] = {title=line, wrap=true, compact=true, color={.62,.89,.94}}
    end
    rows[#rows+1] = {title="Paste into a new /macro entry with Ctrl+V, then drag it to your action bar.", wrap=true}
    return {title=entry.title, rows=rows}
end

local function Macros(state)
    if not state.class then
        local _, file = UnitClass("player")
        state.class = ui.Plain(file, "string") and addon.GuildParties.ClassID(file) or "all"
    end
    local function Filter(field, title, choices)
        local label
        for _, choice in ipairs(choices) do
            choice.checked = choice.value == state[field]
            if choice.checked then label = choice.label end
        end
        return {label=label, action=function()
            ui.Picker(title, choices, function(value)
                state[field], state.selected, state.returned, state.anchor = value, nil, nil, {}
            end)
        end}
    end
    local classChoices = {{label="All classes",value="all"}, {label="General",value=0}}
    for _, id in ipairs(classes) do
        classChoices[#classChoices+1] = {label=addon.GuildParties.Class(id).name, value=id}
    end
    local useChoices = {{label="All uses"}}
    for _, use in ipairs(uses) do useChoices[#useChoices+1] = {label=use, value=use} end
    local controls = {
        Filter("class", "Choose a class", classChoices),
        Filter("use", "Choose a use", useChoices),
        {label="How to set up",action=Setup},
    }
    local rows, detail = {}, nil
    local query = (state.query or ""):lower():match("^%s*(.-)%s*$")
    for _, entry in ipairs(catalog) do
        if (state.class == "all" or state.class == entry.class or entry.class == 0)
            and (not state.use or state.use == entry.use) and entry.search:find(query, 1, true) then
            local selected = state.selected == entry.key
            if selected then detail = Detail(entry) end
            rows[#rows+1] = present.Result(entry.key, entry.title, entry.name .. "  ·  " .. entry.use, function()
                state.selected, state.returned = entry.key, nil
            end, {selected=selected, classID=entry.class ~= 0 and entry.class or nil, hint=entry.tip})
        end
    end
    if #rows == 0 then
        rows[1] = {title="No matching macros. Try All classes or All uses, or clear the search.", wrap=true}
    end
    return {title="Macros", search="Search spell, target or command and press Enter", controls=controls, rows=rows, detail=detail}
end

ui.Register("Macros", Macros)
