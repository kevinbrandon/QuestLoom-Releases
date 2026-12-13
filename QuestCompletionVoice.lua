local _, addon = ...
local Voice = {}
addon.QuestCompletionVoice = Voice

Voice.Modes = {
    { id = "off", label = "Off" },
    { id = "standard", label = "Standard" },
    { id = "funny", label = "Funny" },
}

local options, frame, scanQueued, draftQueued
local tracked, pending = {}, {}
local SAY_LIMIT = 250 -- Leave space for the /say prefix in the native chat edit box.

-- Quest IDs keep the lines specific even when a chain reuses its title.
local custom = {
    [364] = { -- The Mindless Ones
        "The mindless ones are gone. Some of them still seem qualified for management.",
        "The dead have returned to their regularly scheduled lying down.",
        "The graveyard is quiet. The property listing can finally say restful.",
        "That's a much more reasonable number of people walking out of graves.",
        "The graveyard watch said to keep an eye out. Some of the locals took that very literally.",
    },
    [444] = { -- Rot Hide Origins
        "The mystery is solved. The wet dog smell remains unexplained.",
        "The evidence is ready. Please keep the sample jar closed until I leave the room.",
        "The Rot Hides have a backstory. Unfortunately, it also has a smell.",
        "The investigation was scientifically rigorous if you overlook how fast I ran from the samples.",
        "I'd write up the findings, but I think the parchment would dissolve.",
    },
    [447] = { -- A Recipe For Death
        "The first step of the recipe is done. Finally, a cook who tells you it's poison up front.",
        "Recipe notes updated. In this kitchen, you definitely don't lick the spoon.",
        "The recipe says season to taste. I have some concerns about who wrote that.",
        "Everything is in order. This is one meal I hope nobody sends back.",
        "First step complete. I'd give it five stars if there were anyone left to write the review.",
    },
    [451] = { -- A Recipe For Death
        "Berard's journal is in the bag. Most cookbooks don't require an investigation.",
        "Book recovered. Next time I'm asking whether the apothecary accepts an audiobook.",
        "Whoever shelved Berard's journal put it under Highly Inconvenient.",
        "Berard kept excellent notes. The one titled Where I Left My Journal would have helped.",
        "Journal secured. Apparently this is what counts as interlibrary loan around here.",
    },
    [479] = { -- Ambermill Investigations
        "Evidence collected. The Dalaran pendants have invoked their right to remain shiny.",
        "We've got the pendants. The jewelers swear this isn't what their loyalty program meant.",
        "The evidence bag is full of jewelry. Very undercover of us.",
        "The pendants all match. Good thing the suspects agreed on a dress code.",
        "I was told to follow the evidence. The evidence kept trying to follow me home.",
    },
    [491] = { -- Wand to Bethor
        "Bethor's wand is ready. The warranty does not cover what he's about to do with it.",
        "Wand secured. The label says fragile. Around here that usually means reality.",
        "Do not test the wand on the way back. That advice arrives surprisingly late.",
        "Express delivery for Bethor. If the wand can track its own package, I'd appreciate the heads-up.",
        "Bethor's wand comes with a carrying case. The carrying case is called my problem.",
    },
    [544] = { -- Prison Break In
        "We broke into jail. That feels like taking the long way around a very simple rule.",
        "They advertised maximum security. The tour was very hands-on.",
        "Mission accomplished. We are calling this a reverse escape.",
        "They can't charge me with escaping. I was trying very hard to get in.",
        "If the prison wanted fewer visitors, they could start by taking the quest marker down.",
    },
    [552] = { -- Helcular's Revenge
        "Helcular's rod is accounted for. Please keep the revenge in the upright position.",
        "The rod is ready. Maybe label the hot end before handing it over.",
        "Charge complete. The instructions spent too much time on revenge and too little on handling.",
        "Helcular's rod now has enough charge to make this somebody else's problem.",
        "If revenge is served cold, why did we spend so much time heating this stick?",
    },
    [553] = { -- Helcular's Revenge
        "Some people leave flowers at a grave. You brought a whole situation.",
        "Helcular is making a dramatic entrance, which is impressive for somebody starting underground.",
        "Paid my respects. He immediately spent them on revenge.",
        "The grave visit was going beautifully until the guest of honor got up.",
        "Some graves have a visitor book. This one seems to have an incident report.",
    },
    [555] = { -- Soothing Turtle Bisque
        "The ingredients are ready. For a turtle recipe, this sure involved a lot of running.",
        "The turtle finally stopped arguing with the recipe. The spices are still undecided.",
        "The recipe says simmer gently. Nothing else about getting dinner was gentle.",
        "The bisque is ready to cook. Do I tip myself for catching dinner?",
        "The soup gets to rest for ten minutes. Where do I sign up for that part?",
    },
    [556] = { -- Stone Tokens
        "Stone tokens collected. Finally, a loyalty program with worse perks than my inn.",
        "Stone tokens acquired. Still waiting for the pocket change to be pocket-sized.",
        "We collected enough rocks to earn one rock-related favor.",
        "Tokens sorted. My backpack has officially become a quarry.",
        "The quest giver wanted a handful. I think they meant a stone giant's hand.",
    },
    [788] = { -- Cutting Teeth
        "The boars are taking it surprisingly well, considering the circumstances.",
        "Basic training complete. The boars are writing less enthusiastic reviews.",
        "I learned to fight boars. The boars taught a surprisingly physical class.",
        "The boars have asked for a different starter zone.",
        "It's called Cutting Teeth, but the tusks made most of the cuts.",
    },
    [789] = { -- Sting of the Scorpid
        "The scorpid tails are in the bag. Let's agree to open that bag outdoors.",
        "All tails accounted for. The safety briefing will be held considerably later.",
        "Scorpid tails ready. Finally, a shopping list that actively resists shopping.",
        "We got the tails. The scorpids now have a very awkward way of pointing.",
        "Pack the stingers point-down. That's advice I wish I'd heard before filling the bag.",
    },
    [790] = { -- Sarkoth, the hunt
        "Sarkoth has been dealt with. The stinger will look great on a desk nobody visits.",
        "Sarkoth's stinger is secured. Mark the trophy as handle only in emergencies.",
        "Sarkoth greeted me with his tail. I think we have different ideas about hospitality.",
        "We brought proof. Next time can the proof be something with fewer sharp ends?",
        "Victory over Sarkoth. The review says exciting but bring thicker boots.",
    },
    [792] = { -- Vile Familiars
        "Those familiars were a little too familiar. We're seeing other demons now.",
        "We met the familiars. They will not be coming over for dinner.",
        "The demon population is down. The cave's reviews should improve.",
        "I cleared out the familiars. The cave has a vacancy sign now.",
        "The familiars came in groups. Apparently they never learned to take turns.",
    },
    [794] = { -- Burning Blade Medallion
        "That medallion is going in the pocket labeled Probably Cursed.",
        "Medallion secured. The next person who touches it gets to call it jewelry or evidence.",
        "I found the medallion. It goes with absolutely everything if your look is bad omens.",
        "The medallion is ready. The jeweler declined to put a clasp on whatever this is.",
        "The Burning Blade medallion is one souvenir I'm happy to give away.",
    },
    [804] = { -- Sarkoth, the report
        "The Sarkoth report is ready. Please file the parts that sound like screaming under field notes.",
        "News from the field. The stinger was exactly as advertised.",
        "I rehearsed the report. It came out as one long sentence about the tail.",
        "Message ready. I would have written it down, but my hands were still shaking.",
        "A courier fee seems fair when the postage is this much adrenaline.",
    },
    [817] = { -- Practical Prey
        "The tiger fur is ready. The tigers object to being part of the craft supply chain.",
        "I can confirm tiger stripes are very effective until the tiger moves.",
        "The fur is ready. I suddenly understand why people buy coats indoors.",
        "My contribution to tailoring is every part before the tailoring.",
        "The tiger fur looks great. I wouldn't ask where it came from at dinner.",
    },
    [818] = { -- A Solvent Spirit
        "Mucus and eyeballs, safely in the bag. Azeroth has a very different idea of a shopping list.",
        "The ingredients are ready. The cleaning solution for my bag is the next quest.",
        "The shopping is done. The eyeballs stared the whole way back.",
        "We can call this alchemy. It sounds much better than mucus delivery.",
        "Mucus secured. For the first time in my career, the collection bag needs a drip pan.",
    },
    [4402] = { -- Galgar's Cactus Apple Surprise
        "Cactus apples acquired. Galgar's surprise is that the garnish fights back.",
        "If the apples are still prickly, Galgar can call that texture.",
        "I got the apples. The cactus got a surprisingly detailed map of my forearm.",
        "The recipe says peel them first. There's a lot of wisdom hiding in that sentence.",
        "The surprise is the number of bandages you need to make a fruit salad.",
    },
    [5441] = { -- Lazy Peons
        "The peons are awake. Productivity is still on cooldown.",
        "Everyone's up. The nap schedule has been moved to an undisclosed location.",
        "All peons accounted for. We can call the blackjack a performance review.",
        "Work has resumed. In a shocking development, the tree is still there.",
        "I got them out of bed. Starting the actual shift is somebody else's quest.",
    },
    [6394] = { -- Thazz'ril's Pick
        "Pick recovered. Thazz'ril should really try putting his name on these things.",
        "The pick's back. I propose a string from the handle to Thazz'ril's belt.",
        "We found a pick in a cave. Someone is going to call that mining experience.",
        "The pick turned up under Lost and Found, in the Dangerous section.",
        "Put it somewhere safe, Thazz'ril. Somewhere different from where you put it last time.",
    },
    [7321] = { -- Soothing Turtle Bisque
        "The bisque ingredients are ready. The recipe left out the part where they chase you.",
        "Turtle meat and spices ready. My cooking skill has mostly been running.",
        "The bisque is finally ready to simmer. I'm finally ready to sit.",
        "The recipe gives a prep time. It's silent about how fast the ingredients can move.",
        "Shortest step in the recipe is serve. I've been training for that since breakfast.",
    },
    [92465] = { -- Agitators
        "The winds have calmed down. Finally, a weather forecast we can take credit for.",
        "The air is clear. The captain can go back to blaming us for the turbulence.",
        "The winds were roiling. Our plan was mostly to wait for a break in the roiling.",
        "I filed the report under Strong Wind, Poor Attitude.",
        "The agitators are quiet. I'm looking forward to a disturbance with an indoor voice.",
    },
}

local general = {
    "The paperwork is ready. Somehow that was the dangerous part.",
    "Another checkbox defeated. Your pen gains one weapon skill.",
    "Put that on my resume under things I definitely knew how to do.",
    "Job done. Time to pretend we brought the receipt.",
    "And to think, the quest giver said this would only take a minute.",
    "Glad we got that sorted. I was starting to worry this was a full-time job.",
    "Someone tell the quest giver I only got lost the right number of times.",
    "Put it down as a clean finish. Leave out the parts involving the bushes.",
    "That's the hard part done. Now I have to remember who asked for it.",
    "We finished just in time for someone nearby to need almost exactly the same thing.",
}

local collection = {
    "%s, secured. The backpack would like a word.",
    "We got %s. Remind me to invoice the quest giver for mileage.",
    "That's it for %s. Next time, let's check if there's a delivery option.",
    "%s goes in the bag with the other things I hope pass inspection.",
    "That's all the %s we need. I hope the quest giver kept the receipt.",
    "I got %s. The amount of pocket space that took should be on the quest briefing.",
    "Found %s. I checked every obvious spot right after checking every ridiculous one.",
}
local combat = {
    "The report on %s is ready. The rebuttal should be brief.",
    "We dealt with %s. The quest giver wants to know if you can do it again for an identical hat.",
    "That's the last of %s. Our complaints department is expecting a quiet afternoon.",
    "%s crossed off the list. The list now wants us to do the laundry.",
    "The situation with %s is settled. We are going to call that diplomacy for tax purposes.",
    "The job with %s is done. The tactical diagram is a very accurate picture of me running in circles.",
    "We can take %s off patrol duty. They seemed ready for a break anyway.",
}
local objectiveLines = {
    item = collection,
    monster = combat, killcredit = combat, player = combat,
    object = {
        "The instructions for %s made sense after we touched it. Excellent system.",
        "Someone should really label %s before they send the next adventurer.",
        "We figured out %s. The only tool we needed was unjustified confidence.",
        "%s is sorted. If it starts humming again, it's someone else's turn.",
        "We tried the usual approach to %s. It was the wrong approach, but it worked.",
    },
    event = {
        "About %s. If anyone asks, it went exactly to plan.",
        "The report will say we handled %s with confidence. The report was not there.",
        "%s went smoothly. By smoothly, I mean we're still here to talk about it.",
        "We can close the file on %s. Ignore the part marked Estimated.",
        "Whoever scheduled %s did not budget for all that running.",
    },
    spell = {
        "%s worked. Now let's agree never to reproduce those exact conditions.",
        "We can cross off %s. I think that counts as reading the instructions.",
        "The directions for %s said to improvise. At least, that's how I remember them.",
        "Somehow %s worked on the first try we plan to tell anyone about.",
        "%s accomplished. For the record, that was the right amount of smoke.",
    },
}

local function Readable(value)
    return not issecretvalue or not issecretvalue(value)
end

local function PublicTable(value)
    return Readable(value) and type(value) == "table" and not (_G.issecrettable and _G.issecrettable(value))
end

local function Number(value)
    if Readable(value) and type(value) == "number" and value > -math.huge and value < math.huge then return value end
end

local function Fit(text, limit)
    if #text <= limit then return text end
    local nextByte = limit - 2
    while nextByte > 1 and text:byte(nextByte) >= 128 and text:byte(nextByte) < 192 do nextByte = nextByte - 1 end
    return text:sub(1, nextByte - 1) .. "..."
end

local function PlainText(value)
    if not Readable(value) or type(value) ~= "string" then return end
    local text = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", "")
        :gsub("|H.-|h%[?(.-)%]?|h", "%1"):gsub("|T.-|t", " "):gsub("|A.-|a", " ")
        :gsub("[<>|]", " "):gsub("&", " and "):gsub("[%c%s]+", " "):match("^%s*(.-)%s*$")
    if text ~= "" then return Fit(text, 100) end
end

local function Pick(lines)
    local player, offset = UnitGUID and UnitGUID("player"), 0
    if Readable(player) and type(player) == "string" then
        offset = tonumber(player:match("%-(%x+)$") or "", 16) or 0
    end
    -- A character offset lets identical random draws produce different lines.
    local index = (math.random(#lines) - 1 + offset) % #lines + 1
    return lines[index]
end

local function FunnyLine(id, limit)
    if custom[id] then return Pick(custom[id]) end
    local objectives = C_QuestLog.GetQuestObjectives and C_QuestLog.GetQuestObjectives(id)
    if PublicTable(objectives) then
        for _, objective in ipairs(objectives) do
            if PublicTable(objective) and Readable(objective.type) then
                local lines = objectiveLines[objective.type]
                local text = lines and PlainText(objective.text)
                if text then
                    text = text:gsub("^%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+$", "")
                        :gsub("%s+[Ss]lain$", ""):gsub("[.!?]+$", "")
                    if text ~= "" then
                        local template = Pick(lines)
                        return template:format(Fit(text, limit - #template + 2))
                    end
                end
            end
        end
    end
    return Pick(general)
end

local function Say(line)
    local chat = _G.C_ChatInfo
    local locked = chat and chat.InChatMessagingLockdown and chat.InChatMessagingLockdown()
    if not Readable(locked) or locked then return false end
    local send = chat and chat.SendChatMessage or _G.SendChatMessage
    if not send then return false end
    local ok, result = pcall(send, line, "SAY")
    return ok and result ~= false
end

local function OpenSayDraft(line)
    local chat = _G.ChatFrameUtil
    local editBox = chat and chat.GetActiveWindow and chat.GetActiveWindow()
    local current = editBox and editBox:GetText()
    if not Readable(current) or (current and current ~= "") then return false end
    local open = chat and chat.OpenChat or _G.ChatFrame_OpenChat
    return open and pcall(open, (_G.SLASH_SAY1 or "/say") .. " " .. line)
end

local function PreviewNextSay()
    local line = pending[1]
    if line then print("QuestLoom · Use /ql say to post “" .. line .. "”") end
end

local function AdvanceSayQueue()
    table.remove(pending, 1)
    PreviewNextSay()
end

local function SayFromUserAction(line, fromQueue)
    if draftQueued then return end
    if Say(line) then
        if fromQueue then AdvanceSayQueue() end
        return
    end
    local function Draft()
        if draftQueued ~= Draft then return end
        draftQueued = nil
        if OpenSayDraft(line) then
            if fromQueue then AdvanceSayQueue() end
        else
            print("QuestLoom · Could not open /say. Finish any open chat message and try again.")
        end
    end
    -- The edit box clears the submitted /ql command when the slash handler returns.
    draftQueued = Draft
    C_Timer.After(0, Draft)
end

function Voice.GetMode()
    local mode = options and options.questCompletionVoice
    if mode == "standard" or mode == "funny" then return mode end
    return "off"
end

local function CompletionLine(mode, id, title, turnedIn)
    title = PlainText(title)
    if mode == "standard" then
        return (title or "Quest") .. (turnedIn and " complete." or " is ready to turn in.")
    end
    local prefix = title and (title .. (title:match("[.!?]$") and " " or ". ")) or ""
    return Fit(prefix .. FunnyLine(id, SAY_LIMIT - #prefix), SAY_LIMIT)
end

local function Announce(id, quest, turnedIn)
    quest.announced = true
    local line = CompletionLine(Voice.GetMode(), id, quest.title, turnedIn)
    local inside = IsInInstance and IsInInstance()
    -- Outdoor /say requires a hardware event. Quest log events never send it there.
    if Readable(inside) and inside == true and Say(line) then return end
    pending[#pending + 1] = line
    if #pending == 1 then PreviewNextSay() end
end

function Voice.PendingCount()
    return #pending
end

function Voice.SayNext()
    if #pending == 0 then
        print("QuestLoom · No quest completion waiting to be said.")
    else
        SayFromUserAction(pending[1], true)
    end
end

function Voice.SaySample()
    local mode = Voice.GetMode()
    if mode ~= "off" then SayFromUserAction(CompletionLine(mode, 5441, "Lazy Peons")) end
end

local function Scan(acceptedID)
    local active = addon.QuestItems.GetActiveQuests()
    if not active then return end
    local nextLog = {}
    for id, entry in pairs(active) do
        local info = entry.index and C_QuestLog.GetInfo(entry.index)
        if not info or (PublicTable(info) and Readable(info.isHidden) and not info.isHidden) then
            local quest = tracked[id] or {}
            if id == acceptedID then quest = { ready = false } end
            if Readable(entry.title) and type(entry.title) == "string" then quest.title = entry.title end
            quest.seen = true
            local ready = C_QuestLog.IsComplete(id)
            if Readable(ready) and type(ready) == "boolean" then
                if ready and not quest.announced then
                    if quest.ready == false then Announce(id, quest) end
                    quest.announced = true -- An already ready quest is a silent baseline.
                end
                quest.ready = ready
            end
            nextLog[id] = quest
        end
    end
    if acceptedID and not active[acceptedID] then nextLog[acceptedID] = { ready = false } end
    tracked = nextLog
end

local function QueueScan()
    if scanQueued then return end
    local function Refresh()
        if scanQueued ~= Refresh then return end
        scanQueued = nil
        Scan()
    end
    scanQueued = Refresh
    C_Timer.After(0, Refresh)
end

local function OnEvent(_, event, id)
    id = Number(id)
    if event == "QUEST_ACCEPTED" and id then
        Scan(id)
    elseif event == "QUEST_TURNED_IN" and id then
        local quest = tracked[id]
        if quest and quest.seen and quest.ready == false and not quest.announced then Announce(id, quest, true) end
    end
    -- Defer removal so a same-frame turn-in can still find the quest's title and ready state.
    QueueScan()
end

local function Configure()
    tracked, pending, scanQueued, draftQueued = {}, {}, nil, nil
    if Voice.GetMode() == "off" then
        if frame then frame:UnregisterAllEvents() end
        return
    end
    if not frame then
        frame = CreateFrame("Frame")
        frame:SetScript("OnEvent", OnEvent)
    end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "QUEST_WATCH_UPDATE",
        "QUEST_TURNED_IN", "QUEST_REMOVED" }) do frame:RegisterEvent(event) end
    Scan()
end

function Voice.SetMode(mode)
    if mode ~= "standard" and mode ~= "funny" and mode ~= "off" then return end
    local wasOff = Voice.GetMode() == "off"
    options.questCompletionVoice = mode
    if wasOff ~= (mode == "off") then Configure() end
end

function Voice.Init(saved)
    options = saved
    Configure()
end
