local addon = {GuildManifest={latest={}}, Router={
    PersonalStopStart=function() return 1 end,
    PersonalStopCost=function(_,_,point) return point.x,1 end,
}}
for _,file in ipairs({"GuildWire", "CompanionTraining", "TrainerRoute"}) do
    assert(loadfile(file..".lua"))("QuestLoom",addon)
end
local trainer, wire = addon.TrainerRoute, addon.GuildWire
local sites = {}
for i,title in ipairs({"Hunter Trainer","Pet Trainer","Demon Trainer","Warlock Trainer","Stable Master"}) do
    sites[i] = {mapID=1,x=i*.05,y=.1,specialty=title,name="Test "..i,npcID=i}
end
local class, level, npc, family, petLevel = "HUNTER",16,2,"Cat",14
addon.QuestieLocations = {
    GiverKey=function() return "1:"..npc end,
    CreatureSpecialty=function(id) return sites[id].specialty end,
    RegionMap=function() return 1 end,
    GetTownService=function() return sites end,
}
UnitGUID = function() return "npc" end
UnitClass = function() return class,class end
UnitLevel = function(unit) return unit == "pet" and petLevel or level end
_G.UnitCreatureFamily = function() return family end
_G.GetPetTrainingPoints = function() return 30,14 end
Enum = {SpellBookSpellBank={Pet=1}, TooltipDataType={Spell=1}}
local rank = 1
_G.C_SpellBook = {
    HasPetSpells=function() return 1 end,
    GetSpellBookItemInfo=function(i,bank) assert(i==1 and bank==1) return {spellID=901} end,
    GetSpellBookItemName=function() return class=="HUNTER" and "Bite" or "Firebolt","Rank "..rank end,
}
C_Map = {GetMapInfo=function() return {name="Test area"} end}
local db = {options={classTrainerRouting=true}}
local function Route()
    local route, found = {}, {}
    trainer.Insert(route, {mapID=1}, db, function(id,x,y) return {mapID=id,x=x,y=y} end)
    for _,stop in ipairs(route) do
        assert(not found[stop.trainerKind])
        found[stop.trainerKind] = stop
    end
    return found
end
local function Shared()
    return wire.Parse("training",assert(trainer.Shared()))
end
trainer.Event(db,"PLAYER_ENTERING_WORLD")
assert(Route().class and Route().pet and not Route().demon)
trainer.Skip(Route().pet)
assert(Route().class and not Route().pet)
trainer.Skip(nil)
assert(Shared().hunter and Shared().points==16 and Shared().pending==-1)
_G.GetNumTrainerServices = function() return 1 end
_G.GetTrainerServiceInfo = function() return "Growl","available",nil,10,"Rank 2" end
_G.GetTrainerServiceCost = function() return 300 end
C_TooltipInfo = {GetTrainerService=function() return {type=1,id=902} end}
trainer.Event(db,"TRAINER_SHOW")
level = 17
assert(Route().pet.npcID==2 and not Route().class and Route().pet.training[1].name=="Growl Rank 2")
assert(Shared().cost==300 and Shared().offers[1]==902 and Shared().spells[1]==901)
npc = 5
_G.GetTrainerServiceInfo = function() return "Growl","used",nil,0,"Rank 2" end
trainer.Event(db,"TRAINER_SHOW")
assert(Route().pet)
npc = 2
trainer.Event(db,"TRAINER_UPDATE")
assert(not Route().pet and Shared().pending==0)
class, family, npc, petLevel = "WARLOCK","Imp",3,17
db = {options={classTrainerRouting=true}}
local items = {"Firebolt (Rank 1)","Firebolt (Rank 2)","Firebolt (Rank 3)","Torment (Rank 2)","Blood Pact (Rank 2)"}
_G.GetMerchantNumItems = function() return #items end
_G.GetMerchantItemID = function(i) return 500+i end
_G.C_MerchantFrame = {GetItemInfo=function(i) return {name="Grimoire of "..items[i],price=i*100,numAvailable=-1} end}
local owned = 0
C_Item = {
    GetItemInfo=function(id) return "Book",nil,nil,nil,id==503 and 20 or 12 end,
    GetItemCount=function(id) return id==502 and owned or 0 end,
}
C_TooltipInfo.GetMerchantItem=function(i) return {lines={{leftText=i==5 and "Already known" or ""}}} end
trainer.Event(db,"MERCHANT_SHOW")
local demon = Route().demon
assert(demon.npcID==3 and #demon.training==1 and demon.training[1].id==502)
assert(not Shared().hunter and Shared().pending==1 and Shared().offers[1]==502)
owned = 1
trainer.UpdatePet(db)
assert(not Route().demon and Shared().pending==0)
owned, rank = 0, 2
trainer.UpdatePet(db)
assert(not Route().demon)
level, petLevel = 21, 21
trainer.UpdatePet(db)
assert(Route().demon.training[1].id==503)
family = "Voidwalker"
trainer.UpdatePet(db)
assert(Route().demon.training[1].id==504)
family = nil
trainer.UpdatePet(db)
assert(not trainer.Shared() and not Route().demon)
print("Verified independent pet training, grimoire ranks, inventory, active family and bounded guild data")
