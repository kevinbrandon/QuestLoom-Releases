-- Synthetic quest metadata exercises the advisor independently of any quest title or ID.
local addon = {}
local records = {
    { zoneOrSort=7 }, { zoneOrSort=-7 }, { zoneOrSort=-8 }, { requiredSkill={171,1} },
    { requiredSpecialization=123 }, { requiredRanks={{164,2}} }, { requiredClasses=1 },
    { nextQuestInChain=2 }, { parentQuest=4 }, { zoneOrSort=-12345 }, { zoneOrSort=8 },
    { zoneOrSort=-9 }, { nextQuestInChain=9 }, { zoneOrSort=0 },
}
local ids={}
for i=1,#records do ids[i]=i end
LibQuestieDB={
    RequireContract=function(n) return n==4 end, flavor={name="Forever"},
    Support={Get=function() return {private={areaIdToUiMapId="return { [8]=99 }"}} end},
    Enum={classKeys={MAGE=1,ALL_CLASSES=3}, raceMaskById={1}, questFlags={RAID=64},
        professionKeys={ALCHEMY=171}, sortKeys={ALCHEMY=-7,MAGE=-8,CAMPING=-9}},
    Quest={GetAllIds=function() return ids end,GetAll=function(id,fields)
        local record=records[id]
        local row={}
        for i,field in ipairs(fields) do row[i]=record[field] end
        row[1]="Example "..id
        row[2]=record.zoneOrSort or 7
        return row
    end},
}
UnitClass=function() return "Mage","MAGE" end
UnitRace=function() return "Human","Human",1 end
C_Timer={After=function(_,cb) cb() end}
C_Map={
    GetAreaInfo=function(area) if area==7 then return "Eastern vale" end end,
    GetMapInfo=function(id) return ({[99]={name="Western vale"},[98]={name="Foothills"}})[id] end,
}
_G.C_TradeSkillUI={GetTradeSkillDisplayName=function() return "Alchimie" end}
C_QuestLog={GetNextWaypoint=function() return 98 end}
Enum={QuestTag={Class=21},QuestTagType={Profession=3}}
assert(loadfile("QuestieLocations.lua"))("QuestLoom",addon)
local lib=addon.QuestieLocations
local ready=false
lib.PrepareQuestReview(function() ready=true end)
assert(ready and lib.QuestChainRisk(1)=="standalone")
for _,id in ipairs({2,4,5,6,8,9,12}) do assert(lib.QuestChainRisk(id)=="profession",id) end
for _,id in ipairs({3,7}) do assert(lib.QuestChainRisk(id)=="class",id) end
assert(lib.QuestChainRisk(13)=="chain")
assert(select(4,lib.QuestChainRisk(9))=="ancestor")
assert(lib.QuestChainRisk(10)=="unknown" and lib.QuestChainRisk(14)=="unknown")
assert(lib.QuestChainRisk(1,"Alchimie")=="profession" and lib.QuestChainRisk(1,"Mage")=="class")
C_QuestLog.GetQuestTagInfo=function() return {tradeskillLineID=171} end
assert(lib.QuestChainRisk(1)=="profession")
C_QuestLog.GetQuestTagInfo=function() return {tagID=21} end
assert(lib.QuestChainRisk(1)=="class")
assert(lib.QuestReviewRegion(1)=="Eastern vale" and lib.QuestReviewRegion(11)=="Western vale")
assert(lib.QuestReviewRegion(12)=="Foothills")
C_QuestLog.GetNextWaypoint=function() return 0 end
assert(not lib.QuestReviewRegion(12))
print("Verified quest regions and profession and class protection across metadata, headers, tags and chains")
