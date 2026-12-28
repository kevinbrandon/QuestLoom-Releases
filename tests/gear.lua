local addon = {}
assert(loadfile("LootAvailability.lua"))("QuestLoom",addon)
assert(loadfile("QuestGold.lua"))("QuestLoom",addon)
assert(loadfile("GearPlanner.lua"))("QuestLoom",addon)
local gear = addon.GearPlanner
local log = {{id=20, active=true, title="Marsh collection", order=1}, {id=21, title="River crossing", order=2}}
local records = {
    [1]={"Old helm","HEAD",5,1}, [2]={"Old shield","SHIELD",10,7}, [3]={"Worn axe","WEAPON",5,3},
    [10]={"Helm","HEAD",15,5}, [11]={"Boots","FEET",9,2}, [12]={"Staff","2HWEAPON",16,9},
    [13]={"Plain ring","FINGER",5,3}, [14]={"Unusable","CHEST",100,10}, [15]={"Future","LEGS",100,10,99},
    [16]={"Heavy band","FINGER",5,4}, [17]={"Bargain band","FINGER",5,3}, [18]={"Bound necklace","NECK",5,5},
    [19]={"Equal-level helm","HEAD",5,8}, [20]={"Weaker shield","SHIELD",9,6},
}
GetInventoryItemID=function(_,slot) return ({[1]=1,[16]=3,[17]=2})[slot] end
C_Item={
    GetItemInfo=function(id)
        local r=records[id]
        if r then return r[1],id,2,r[3],r[5] or 1,"","",1,"INVTYPE_"..r[2],0,0,4,0,id==18 and 1 or 2 end
    end,
    GetItemStats=function(id) return {ITEM_MOD_STRENGTH_SHORT=records[id][4]} end,
    GetItemUniquenessByID=function(id) if id==16 or id==17 then return true,"Matching bands",1,50 end end,
}
C_PlayerInfo={CanUseItem=function(id) return id~=14 end}
UnitLevel=function() return 10 end
GetMoney=function() return 100 end
GetServerTime=function() return 1000000 end
_G.GetNumQuestLogChoices=function() return 2 end
_G.GetQuestLogChoiceInfo=function(i) return "Choice",0,1,2,true,({10,11})[i] end
C_QuestLog={}
addon.QuestieLocations={VisitQuestGear=function(id,_,_,add)
    if id==20 then add(10,"possible"); add(11,"possible"); return end
    for i=12,20 do add(i,"drop","River beast") end
end}
local quotes, quoted = 0, {}
_G.AuctionDB={sv={}, PlayerHouse=function() return "Horde" end, LastPrice=function(_,id,house)
    assert(id~=18 and house=="Horde")
    quotes=quotes+1
    quoted[id] = true
    if id==17 then return {999500,90,95,1} end
    if id==16 then return {999500,0,20,1} end
end}
local plan=gear.Build(log,"Item level")
assert(plan.projected[1].id==10 and not plan.projected[8], "Count at most one reward choice")
assert(not plan.projected[5] and not plan.projected[7], "Respect usability and required level")
assert(plan.projected[16].id==12 and not plan.projected[17], "Two-hander replaces both hands")
assert(plan.projected[11].id==17 and plan.projected[12].id==13, "Affordable recent quote breaks ties; unique category respected")
assert(plan.chosen[11].source.quest.id==21 and plan.chosen[11].source.mob=="River beast")
assert(plan.projected[11].auction.cost==90 and quotes>0 and not plan.projected[2].auction)
assert(#plan.bySlot[1] == 1 and not plan.bySlot[17] and not quoted[19] and not quoted[20],
    "Ties and downgrades are not options or auction lookups")
C_Item.GetItemCount=function(id) return id==16 and 1 or 0 end
assert(gear.Build(log,"Item level").projected[11].owned, "Already owned upgrades come before a purchase")
C_Item.GetItemCount=nil
do
    gear.ApplyLoadout(plan, {}, false)
    assert(plan.projected[1].id==1 and not next(plan.chosen))
    assert(gear.ApplyLoadout(plan, {[1]=19}, false)[1] and plan.projected[1].id == 1,
        "A stale selection cannot apply a sidegrade")
    local before, complete=gear.LoadoutStats(plan.equipped)
    assert(complete and before.ITEM_MOD_STRENGTH_SHORT==11)
    gear.ApplyLoadout(plan, {[8]=11,[16]=12}, false)
    local after, known=gear.LoadoutStats(plan.projected)
    assert(known and after.ITEM_MOD_STRENGTH_SHORT==12 and not plan.projected[17] and not plan.projected[1].owned)
    assert(plan.projected[8].id==11 and not plan.blocked[8])
    assert(gear.ApplyLoadout(plan, {[1]=10,[8]=11}, false)[8], "A manual loadout cannot take both quest choices")
    assert(gear.ApplyLoadout(plan, {[16]=12,[17]=0}, false)[16], "Preserve an explicitly retained shield")
    gear.ApplyLoadout(plan, {[8]=11}, true)
    assert(plan.projected[1].id==1 and plan.projected[8].id==11, "Pinning an alternative takes priority over auto choices")
    gear.ApplyLoadout(plan, {[1]=-1}, true)
    assert(not plan.projected[1] and plan.projected[8].id==11)
    local _, allKnown=gear.LoadoutStats({[1]={name="Pending item"}})
    assert(not allKnown, "Missing item data must not become a zero stat contribution")
    local suffix="|cff00ff00|Hitem:99:0:0:0:0:0:17|h[Random suffix]|h|r"
    assert(gear.ItemLink({id=99,link=suffix})==suffix and gear.ItemLink(plan.equipped[1]):find("|Hitem:1|h",1,true))
end
local stat=gear.Build(log,"Strength")
assert(stat.projected[16].id==3 and stat.projected[17].id==2, "A staff must beat the combined hand stats")
assert(stat.projected[1].id == 19 and not stat.bySlot[16] and not stat.bySlot[17],
    "An item can be an upgrade on one metric but not another")
_G.AuctionDB=nil
assert(gear.Build(log,"Item level").projected[11].id==13)
do
    assert(not gear.AuctionScan())
    local house = {scans={}, items={}}
    local prices = {[10]=55,[11]=90,[12]=60,[13]=0,[14]=20,[15]=50,[16]=200,[17]=150,[18]=20,[19]=100,[20]=30,
        ["10:12721"]=55, ["10:12722:123"]=115}
    for key in pairs(prices) do house.items[key]=true end
    _G.AuctionDB = {
        sv={}, PlayerHouse=function() return "Horde" end,
        SavedHouse=function(_,name) assert(name=="Horde") return house end,
        LastPrice=function(_,key,name)
            assert(name=="Horde")
            return {key==11 and 998000 or 999500, prices[key], 155, 1}
        end,
    }
    assert(not gear.AuctionScan(), "Require a faction scan")
    house.scans[1]={999500,30,20}
    C_PlayerInfo.IsSelfFoundActive=function() return true end
    assert(not gear.AuctionScan(), "Skip auction gear in self-found mode")
    C_PlayerInfo.IsSelfFoundActive=nil
    local info, stats = C_Item.GetItemInfo, C_Item.GetItemStats
    local weak, strong = "item:10::::::::::::1:12721", "item:10::::::::::::2:12722:123"
    C_Item.GetItemInfo=function(ref)
        if ref==weak or ref==strong then return info(10) end
        assert(ref~=11 and ref~=13, "Ignore past listings and bid-only gear before requesting data")
        return info(ref)
    end
    C_Item.GetItemStats=function(ref)
        if ref==weak or ref==strong then return {ITEM_MOD_STRENGTH_SHORT=ref==weak and 1 or 8} end
        return stats(ref)
    end
    C_Item.GetItemCount=function(id,bank) assert(bank) return id==16 and 1 or 0 end
    local scan = assert(gear.AuctionScan())
    for _,id in ipairs(scan.ids) do gear.ReadAuction(scan,id,"Strength") end
    local picks, _, market = gear.AuctionUpgrades(scan,"Strength")
    assert(#picks==3 and picks[1].item.id==19 and picks[1].item.buyout==100, "Break equal gains by lowest buyout")
    assert(picks[2].item.link==strong and picks[2].item.buyout==115 and picks[2].gain==7,
        "Use the price and stats of the same roll, never a pooled minimum")
    assert(picks[3].item.id==17 and picks[3].slot=="Ring 1", "Show a ring only once and exclude owned gear")
    local shopping = gear.BestPurchase(market,265)
    assert(shopping.cost==250 and shopping.gain==10 and shopping.projected[1].id==19 and #shopping.picks==2)
    local variant = gear.BestPurchase(market,115,function(item) return item.id==10 end)
    assert(variant.gain==7 and variant.cost==115 and variant.projected[1].link==strong)
    C_Item.GetItemInfo, C_Item.GetItemStats, C_Item.GetItemCount = info, stats, nil
    _G.AuctionDB=nil
    print("Verified faction scans, gear variants, individual upgrade comparisons and auction prices")
end
do
    local function Item(id, loc, score, cost, category)
        return {id=id, link="item:"..id, loc=loc, score=score, buyout=cost, category=category, limit=1}
    end
    local function Shop(budget, items, equipped, metric, sets)
        return gear.BestPurchase({metric=metric or "Strength", labels={}, items=items, equipped=equipped or {}, sets=sets or {}}, budget)
    end
    local helmet, cheap, shoes = Item(31,"HEAD",10,100), Item(32,"HEAD",6,45), Item(33,"FEET",6,50)
    local items = {helmet,cheap,shoes,Item(34,"FEET",6,54)}
    local pair = Shop(100,items)
    assert(pair.cost==95 and pair.gain==12 and pair.projected[1]==cheap and pair.projected[8]==shoes,
        "Two cheaper replacements beat spending the whole budget on the biggest upgrade")
    assert(Shop(94,items).cost==45 and Shop(0,items).gain==0)
    local rings = {Item(41,"FINGER",9,25,3),Item(42,"FINGER",8,10,3),Item(43,"FINGER",7,20)}
    local jewelry = Shop(100,rings,{[11]=Item(40,"FINGER",2),[12]=Item(44,"FINGER",5)})
    assert(jewelry.cost==45 and jewelry.gain==9 and #jewelry.picks==2, "Compare both ring slots and respect category limits")
    local cross = Shop(100,{rings[1],rings[3],Item(45,"NECK",12,40,3)})
    assert(cross.gain==19 and cross.cost==60 and #cross.picks==2, "A unique category can span several slots")
    local rolls = Shop(100,{Item(46,"FINGER",8,10),Item(46,"FINGER",7,5),Item(47,"FINGER",2,5)})
    assert(rolls.gain==10 and rolls.cost==15, "One purchase per base item even with multiple rolls")
    local axe, shield, staff = Item(51,"WEAPON",7,30), Item(52,"SHIELD",6,50), Item(53,"2HWEAPON",12,60)
    local hands = Shop(80,{axe,shield,staff},{[16]=Item(50,"2HWEAPON",10)})
    assert(hands.gain==3 and hands.cost==80 and hands.projected[16]==axe and hands.projected[17]==shield,
        "A one-hand and off-hand pair can improve a two-hander together")
    local two = Shop(75,{axe,shield,staff},{[16]=Item(50,"WEAPON",5),[17]=Item(54,"SHIELD",3)})
    assert(two.gain==4 and two.cost==60 and two.projected[16]==staff and not two.projected[17])
    assert(Shop(80,{axe,shield,staff},{[16]=Item(50,"2HWEAPON",10)},"Item level").gain==4)
    _G.CanDualWield = function() return true end
    assert(Shop(80,{axe,Item(55,"WEAPON",8,20),staff}).gain==15)
    _G.CanDualWield = nil
    local worn = Item(61,"HEAD",4)
    worn.setID=1
    assert(Shop(100,items,{[1]=worn},nil,{[1]=2}).projected[1]==worn)
    print("Verified whole-loadout budgets, alternative purchases, sets, paired slots and two-hand comparisons")
end
do
    local first = {key="npc:1", rank=0}
    local second = {key="npc:2", rank=1}
    local function Drop(unit, chance)
        return {kind="drop", unit=unit, drop={chance=chance}}
    end
    local sources = {
        [10]={Drop(first, .03)}, [11]={Drop(first)}, [12]={Drop(second, .01)},
        [13]={Drop(first, .02)}, [16]={Drop(first, .10)}, [17]={Drop(second, .25)},
        [18]={Drop(first, .12)}, [14]={Drop(second)}, [15]={Drop(first)}, [99]={Drop(first, .5)},
    }
    local function Project()
        local items = {}
        for id in pairs(sources) do items[id] = gear.ReadItem(id, id, "Item level") end
        return gear.BuildDrops(sources, items, "Item level")
    end
    local drops = Project()
    assert(drops.pending[99] and #drops.targets == 2 and drops.targets[1].unit == first)
    assert(drops.targets[1].picks[1].previous.name == "Old helm" and drops.targets[1].picks[1].gain == 10)
    assert(drops.projected[16].id == 12 and not drops.projected[17], "The suggested set must leave both hands for a staff")
    assert(drops.projected[11].id == 17 and drops.projected[12].id == 13,
        "Prefer the better rate for equal gains and respect unique categories")
    assert(not drops.chosen[5] and not drops.chosen[7])
    print("Verified drop target grouping, ranking, unknown items, hand slots and unique categories")
end

do
    local originalInfo, originalInventory = C_Item.GetItemInfo, GetInventoryItemID
    local originalSources = addon.QuestieLocations.VisitQuestGear
    local setByItem = {[1]=44, [2]=44, [30]=44}
    records[30] = {"Set cap", "HEAD", 20, 6}
    C_Item.GetItemSetInfo = function(id) if id == 44 then return "Sample Vestments" end end
    C_Item.GetItemInfo = function(id)
        local info = {originalInfo(id)}
        info[16] = setByItem[id]
        return unpack(info, 1, 16)
    end
    addon.QuestieLocations.VisitQuestGear = function(id, active, level, add)
        originalSources(id, active, level, add)
        if id == 21 then add(30, "drop", "Set keeper") end
    end
    local choices, items = {}, {}
    for _, id in ipairs({10, 12, 30}) do
        choices[id] = {{kind="drop", unit={key="npc:1"}, drop={}}}
        items[id] = gear.ReadItem(id, id, "Item level")
    end
    local farm = gear.BuildDrops(choices, items, "Item level")
    assert(farm.chosen[1].item.id == 30 and not farm.chosen[16] and not next(farm.setLosses))
    local protected = gear.Build(log, "Item level")
    assert(protected.sets[44] == 2 and gear.SetLabel(44) == "Sample Vestments")
    assert(#protected.bySlot[1] == 1 and protected.projected[1].id == 30, "Same-set upgrades stay available")
    assert(not protected.bySlot[16] and protected.projected[17].id == 2 and not next(protected.setLosses),
        "A two-hander that would remove a set offhand is not an upgrade")
    assert(gear.ApplyLoadout(protected, {[17]=-1}, true)[17] and protected.projected[17].id == 2,
        "Manual empty slots also respect set protection")
    local upgrade = gear.RewardUpgradeCheck(10, function() end)
    assert(not upgrade(10) and not upgrade(12) and upgrade(30) == "Set cap",
        "Do not route a grey quest just to break a set")
    local swaps = gear.Build(log, "Item level", {}, {[1]=10}, true, true)
    assert(swaps.previewSetSwaps and swaps.projected[1].id == 10 and swaps.projected[16].id == 12)
    assert(swaps.setLosses[44] == 0, "Calculate the loss from the whole preview, including the offhand")
    GetInventoryItemID = function(unit, slot) if slot ~= 17 then return originalInventory(unit, slot) end end
    local lone = gear.Build(log, "Item level")
    assert(not next(lone.sets) and #lone.bySlot[1] == 2, "One worn piece does not protect a set")
    C_Item.GetItemInfo, C_Item.GetItemSetInfo, GetInventoryItemID = originalInfo, nil, originalInventory
    addon.QuestieLocations.VisitQuestGear = originalSources
    print("Verified worn-set protection, same-set gains, grey rewards, two-handed swaps and full preview losses")
end
C_Item.IsItemDataCachedByID=function() return false end
local requested=0
C_Item.RequestLoadItemDataByID=function() requested=requested+1 end
addon.QuestieLocations.VisitQuestGear=function(_,_,_,add) for id=100,199 do add(id,"drop","Mob") end end
local requests={}
assert(next(gear.Build(log,"Item level",requests).pending) and requested==24)
gear.Build(log,"Item level",requests)
assert(requested==48, "Advance uncached items in batches")
print("Verified gear comparisons, exclusive choices, class and level, two-handed loadouts, historical buyouts and bounded requests")

-- A database objective can point to a creature or to an item dropped by one.
local qdb = {flavor={name="Forever"}, RequireContract=function(n) return n==4 end,
    Support={Get=function() return {private={areaIdToUiMapId="return {}"}} end},
    Item={GetAllIds=function() return {201,202,203,288927,7809} end, class=function(id) return id==203 and 0 or 4 end,
        questRewards=function(id) if id==201 then return {20} end end,
        npcDrops=function(id) if id==202 or id==700 or id==288927 or id==7809 then return {77} end end,
        objectDrops=function() end, name=function() return "River stone" end, requiredLevel=function() return 8 end},
    Quest={objectives=function() return {[3]={{700}}} end}, Npc={name=function() return "River beast" end}}
LibQuestieDB=qdb
assert(loadfile("QuestieLocations.lua"))("QuestLoom",addon)
local tasks, callbacks={},0
C_Timer={After=function(_,cb) tasks[#tasks+1]=cb end}
C_QuestLog.IsComplete=function() return false end
local function ready() callbacks=callbacks+1 end
assert(addon.QuestieLocations.PrepareGear(ready)=="loading")
assert(addon.QuestieLocations.PrepareGear(ready)=="loading" and #tasks==1)
table.remove(tasks,1)()
assert(callbacks==1 and addon.QuestieLocations.PrepareGear(ready)=="ready")
local found={}
local function visit(id,kind,mob,npc)
    if mob then assert(npc == 77) end
    found[id]=mob or kind
end
addon.QuestieLocations.VisitQuestGear(20,true,10,visit)
assert(found[201]=="possible" and found[202]=="River beast" and not found[203])
assert(not found[288927] and not found[7809], "Event gear cannot enter the quest objective index")
found={}
C_QuestLog.IsComplete=function() return true end
addon.QuestieLocations.VisitQuestGear(20,true,10,visit)
assert(found[201] and not found[202])
print("Verified lazy QuestieDB reward and objective-drop indexes and turn-in handling")

do
    C_Item.IsItemDataCachedByID = function(id) return records[id] ~= nil end
    C_Item.GetItemCount = function(id, bank) assert(bank); return id == 10 and 1 or 0 end
    local pending = {}
    local upgrade = gear.RewardUpgradeCheck(10, function(id) pending[id] = true end)
    assert(upgrade(11) == "Boots" and upgrade(12) == "Staff")
    assert(not upgrade(1) and not upgrade(10) and not upgrade(14) and not upgrade(15))
    records[7809], records[288927], records[18821] = records[11], records[13], records[13]
    assert(not upgrade(7809) and not upgrade(288927) and upgrade(18821) == "Plain ring")
    assert(not upgrade(9999) and pending[9999])
    print("Verified pickup gear exception uses wearable, unowned upgrades and handles uncached item data")
end
