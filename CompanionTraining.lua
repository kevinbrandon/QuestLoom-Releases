local _, addon = ...
local Pets = {}
addon.CompanionTraining = Pets

local function Read(value)
    if not issecretvalue or not issecretvalue(value) then return value end
end

-- Match the book's ability to the summoned demon. A merchant may sell
-- several families' books, including ranks below the pet's current rank.
local demons = {
    Imp = {"Firebolt", "Fire Shield", "Blood Pact", "Phase Shift"},
    Voidwalker = {"Torment", "Sacrifice", "Consume Shadows", "Suffering"},
    Succubus = {"Lash of Pain", "Soothing Kiss", "Seduction", "Lesser Invisibility"},
    Felhunter = {"Devour Magic", "Tainted Blood", "Spell Lock", "Paranoia"},
}
local familyIDs = {Imp=23, Voidwalker=16, Succubus=17, Felhunter=15, Incubus=17}
local bySpell = {}
for family, spells in pairs(demons) do
    for _, name in ipairs(spells) do bySpell[name] = family end
end

local function Spells(pet)
    local book = _G.C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
    local modern = book and bank and book.HasPetSpells and book.GetSpellBookItemInfo
    local count = Read(modern and book.HasPetSpells() or _G.HasPetSpells and _G.HasPetSpells())
    if type(count) ~= "number" then return end
    for i=1,math.min(count,64) do
        local id, name, rank
        if modern then
            local info = Read(book.GetSpellBookItemInfo(i, bank))
            if info then id = Read(info.spellID) or Read(info.actionID) end
            if book.GetSpellBookItemName then name, rank = book.GetSpellBookItemName(i, bank) end
        elseif _G.GetSpellBookItemInfo then
            id = Read(select(2, _G.GetSpellBookItemInfo(i, "pet")))
            if _G.GetSpellBookItemName then name, rank = _G.GetSpellBookItemName(i, "pet") end
        end
        if type(id) == "number" and id > 0 then
            pet.spells[#pet.spells+1] = id
            name = Read(name) or C_Spell and C_Spell.GetSpellName and Read(C_Spell.GetSpellName(id))
            rank = Read(rank) or C_Spell and C_Spell.GetSpellSubtext and Read(C_Spell.GetSpellSubtext(id))
            if name then
                pet.ranks[name] = math.max(pet.ranks[name] or 0, tonumber(tostring(rank):match("%d+")) or 1)
            end
        end
    end
    table.sort(pet.spells)
end

function Pets.Active(kind)
    if not kind or not _G.UnitCreatureFamily then return end
    local family, id = _G.UnitCreatureFamily("pet")
    local level = Read(UnitLevel("pet"))
    if type(Read(family)) ~= "string" or family == "" or not level or level < 1 or level > 60 then return end
    if type(Read(id)) ~= "number" then id = familyIDs[family] or 0 end
    local pet = {family=family, id=id, level=level, spells={}, ranks={}}
    if kind == "pet" and _G.GetPetTrainingPoints then
        local total, spent = _G.GetPetTrainingPoints()
        if Read(total) and Read(spent) then pet.points = total - spent end
    end
    Spells(pet)
    return pet
end

local function AlreadyKnown(i)
    local tip = C_TooltipInfo and C_TooltipInfo.GetMerchantItem and Read(C_TooltipInfo.GetMerchantItem(i))
    if not tip or not Read(tip.lines) then return end
    for _, line in ipairs(tip.lines) do
        local text = Read(line.leftText)
        if text and (text == _G.ITEM_SPELL_KNOWN or text == _G.ITEM_ALREADY_KNOWN or text == "Already known") then
            return true
        end
    end
end

function Pets.Books(db, npc, level)
    local api = _G.C_MerchantFrame
    local count = _G.GetMerchantNumItems and Read(_G.GetMerchantNumItems())
    if not count or count < 1 or not api or not api.GetItemInfo or not C_Item or not C_Item.GetItemInfo then return end
    local books, seen = {}, {}
    for i=1,count do
        local info = Read(api.GetItemInfo(i))
        local name = info and Read(info.name)
        if not name then return end
        local spell = name:match("^Grimoire of (.+)")
        if spell then
            local rank = tonumber(spell:match("%(Rank (%d+)%)$")) or 1
            spell = spell:gsub(" %(Rank %d+%)$", "")
            local family = bySpell[spell]
            if family then
                local id = _G.GetMerchantItemID and Read(_G.GetMerchantItemID(i))
                if not id then return end
                local required = Read(select(5, C_Item.GetItemInfo(id)))
                if not required then return end
                seen[family] = true
                if Read(info.numAvailable) ~= 0 and not AlreadyKnown(i) then
                    books[id] = {name=name, spell=spell, rank=rank, family=family, level=required,
                        cost=Read(info.price), id=id, npc=npc}
                end
            end
        end
    end
    if not next(seen) then return end
    db.demonBooks = db.demonBooks or {}
    for id, book in pairs(db.demonBooks) do
        if book.npc == npc then db.demonBooks[id] = nil end
    end
    for id, book in pairs(books) do db.demonBooks[id] = book end
    db.demonVisits = db.demonVisits or {}
    for family in pairs(seen) do db.demonVisits[family] = level end
    return true
end

function Pets.Pending(db, pet, level)
    local family = pet.family == "Incubus" and "Succubus" or pet.family
    local visits = db.demonVisits
    if not visits or not visits[family] or not db.demonBooks then return end
    local best, pending, bought = {}, {}, {}
    for id, book in pairs(db.demonBooks) do
        if book.family == family and book.level <= math.min(level, pet.level) then
            local owned = C_Item and C_Item.GetItemCount and Read(C_Item.GetItemCount(id, true))
            local previous = best[book.spell]
            if not previous or previous.rank < book.rank then best[book.spell] = book end
            if owned and owned > 0 then bought[book.spell] = math.max(bought[book.spell] or 0, book.rank) end
        end
    end
    for spell, book in pairs(best) do
        if math.max(pet.ranks[spell] or 0, bought[spell] or 0) < book.rank then pending[#pending+1] = book end
    end
    table.sort(pending, function(a,b) return a.id < b.id end)
    return pending, visits[family]
end
