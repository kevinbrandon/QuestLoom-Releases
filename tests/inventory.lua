-- Synthetic bank data and quest events. No local SavedVariables are loaded.
local addon = {}
assert(loadfile("BankWindow.lua"))("QuestLoom", addon)
assert(loadfile("CharacterStorage.lua"))("QuestLoom", addon)
assert(loadfile("QuestItems.lua"))("QuestLoom", addon)
local ids = {hide=6443, book=209843, use=19433, normal=12334}
local bagSlots = {[0]=16,[1]=6,[6]=48,[7]=8,[8]=0}
local bags = {
    [0] = {[4]={ids.hide,4}},
    [1] = {[2]={ids.hide,6}},
    [6] = {[25]={ids.hide,5},[10]={ids.book,1},[9]={ids.normal,2}},
    [7] = {[8]={ids.hide,9},[3]={ids.use,1}},
}
local labels = {[ids.hide]="Deviate Hide",[ids.book]="Nar'thalas Almanac",
    [ids.use]="Scrying Orb",[ids.normal]="Unrelated item"}
local unreadable
Enum = {BagIndex={Backpack=0,ReagentBag=5,Keyring=-1},BankType={Character=0,Account=1},
    PlayerInteractionType={CharacterBanker=8},ItemClass={Questitem=12}}
C_Container = {
    GetContainerNumSlots=function(bag) return bagSlots[bag] or 0 end,
    GetContainerItemInfo=function(bag,slot)
        local item = bags[bag] and bags[bag][slot]
        if item and not (unreadable and bag == 6 and slot == 25) then
            return {itemID=item[1],stackCount=item[2],iconFileID=bag < 6 and 11111 or nil,
                hyperlink="|cffaaffaa|Hitem:"..item[1].."|h["..labels[item[1]].."]|h|r"}
        end
    end,
    GetContainerItemID=function(bag,slot)
        local item = bags[bag] and bags[bag][slot]
        return item and item[1]
    end,
    GetContainerItemQuestInfo=function(bag,slot)
        local item = bags[bag] and bags[bag][slot]
        if item and item[1] == ids.book then return {questID=78124,isQuestItem=true} end
        return {isQuestItem=false}
    end,
}
C_Item = {GetItemNameByID=function(id) return id~=ids.hide and labels[id] or nil end,
    GetItemInfoInstant=function(id) return id,nil,nil,nil,22222,id==ids.use and 12 or 7 end}
local bankViewable = false
local bankVisible, nativeSlots, bankReads = false, 0, 0
local function BankVisible() return bankVisible end
local bankPanel = { bankType=0, currentPage=1, IsVisible=BankVisible,
    itemButtonPool={GetNumActive=function() return nativeSlots end} }
_G.BankFrame = { BankPanel=bankPanel, IsVisible=BankVisible }
C_Bank = {
    CanViewBank=function(kind)
        assert(bankVisible and nativeSlots > 0, "Leave the bank API alone while the native grid is unpopulated")
        bankReads = bankReads + 1
        return bankViewable and kind==0
    end,
    FetchPurchasedBankTabIDs=function() return {6,7,8} end,
    FetchNumPurchasedBankTabs=function() return 3 end,
    BankBagTypeAndIDToInvSlot=function(_, index) return 60+index end,
    ShouldUsePlayerBagsInBank=function() return true end,
}
function GetInventoryItemID(_, slot) assert(slot == 64, "bank bag inventory index"); return nil end
local hideLog, hideComplete, hideOn, useOn = false, true, true, true
local data = {
    {questID=1486,title="Deviate Hides"},
    {questID=999001,title="Use the Orb"},
    {questID=999002,title="No fuzzy names"},
}
C_QuestLog = {
    GetNumQuestLogEntries=function() return {numShownEntries=hideLog and 1 or #data} end,
    GetInfo=function(index) return hideLog and {isHeader=true} or data[index] end,
    IsOnQuest=function(id) return (hideOn and id==1486) or (useOn and id==999001) or id==999002 end,
    IsComplete=function(id) return id==1486 and hideComplete end,
    GetTitleForQuestID=function(id) for _, entry in ipairs(data) do if id==entry.questID then return entry.title end end end,
    GetQuestObjectives=function(id)
        if id==1486 then return {{type="item",text="10/20 Deviate Hide",numRequired=20,finished=true}} end
        if id==999002 then return {{type="item",text="0/1 Unrelated item with a different name",numRequired=1}} end
        return {}
    end,
}
function GetQuestLogSpecialItemInfo(index)
    if index==2 then return "|Hitem:"..ids.use.."|h[Scrying Orb]|h" end
end

local events, timers, timestamp = {}, {}, 1764520000
local bankEvents
C_Timer = {After=function(_,cb) timers[#timers+1]=cb end}
function GetServerTime() return timestamp end
function CreateFrame()
    local frame = {registered={},RegisterEvent=function(self, event) self.registered[event] = true end,
        SetScript=function(self, script, handler) self[script == "OnEvent" and "event" or script] = handler end}
    events[#events+1] = frame
    return frame
end
local function flush()
    local i=1
    while i <= #timers do local cb=timers[i]; i=i+1; cb() end
    timers={}
end
local function fire(event, arg)
    if event == "BANKFRAME_OPENED" then bankVisible, nativeSlots = true, 48
    elseif event == "BANKFRAME_CLOSED" then bankVisible, nativeSlots = false, 0 end
    if bankEvents.registered[event] then bankEvents:event(event, arg) end
    local f=events[#events]
    if f.registered[event] then f:event(event, arg) end
    if bankEvents.OnUpdate then bankEvents:OnUpdate(.2) end
    flush()
end
local function find(state,id)
    for _,item in ipairs(state.items) do if item.id==id then return item end end
end
local storage, state = {}
local currentID, altID = "Player-1-AAAA", "Player-1-BBBB"
local account = {characters={[altID]={name="Alt",realm="Oldsurname",bags={containers={{items={{id=ids.hide,count=100}}}}}}}}
function UnitGUID() return currentID end
function UnitFullName() return "Current", "Surname" end
local realmName
_G.GetRealmName = function() return realmName end
addon.CharacterStorage.Init(account)
local onItemTooltip, primaryInfo
Enum.TooltipDataType = {Item=0}
Enum.TooltipDataLineType = {QuestTitle=17}
TooltipDataProcessor = {AddTooltipPostCall=function(kind, callback)
    assert(kind==Enum.TooltipDataType.Item)
    onItemTooltip=callback
end}
GameTooltip = {IsForbidden=function() return false end, GetPrimaryTooltipInfo=function() return primaryInfo end,
    AddLine=function(self, text) self.lines[#self.lines+1]=text end}
local function bagTooltip(id, getter, lines, link)
    local payload = {id=id, lines=lines, hyperlink=link}
    primaryInfo = {getterName=getter or "GetBagItem", tooltipData=payload}
    GameTooltip.lines = {"Native use text"}
    onItemTooltip(GameTooltip, payload)
    return table.concat(GameTooltip.lines, "\n")
end
addon.BankWindow.Init()
bankEvents = events[#events]
addon.QuestItems.Init(storage,function(s) state=s end)
flush()
assert(state.bagsKnown and state.at==nil and #state.pickups==0)
do
    local snapshot = {}
    local active = addon.QuestItems.GetActiveQuests(snapshot)
    assert(active[1486].index == 1 and addon.QuestItems.LogInfo(1, snapshot).questID == 1486)
    assert(addon.QuestItems.GetActiveQuests(snapshot) == active)
    hideLog = true
    local nextRefresh = {}
    assert(not addon.QuestItems.GetActiveQuests(nextRefresh)[1486].index)
    assert(addon.QuestItems.LogInfo(1, nextRefresh).isHeader, "A collapsed heading replaces the earlier quest row")
    hideLog = false
end
do
    local observed
    addon.GearRoute = {BagsChanged=function(before, after)
        assert(not before[1].items[5] and after[1].items[5].id == ids.normal)
        assert(after[1].items[5].link:find("item:" .. ids.normal, 1, true))
        observed = true
    end}
    bags[0][5] = {ids.normal,1}
    fire("BAG_UPDATE_DELAYED")
    assert(observed, "The farming route receives bag changes even with the drawer closed")
    addon.GearRoute, bags[0][5] = nil, nil
    fire("BAG_UPDATE_DELAYED")
end
local current = account.characters[currentID]
assert(current.bags.containers[1].items[4].id == ids.hide)
assert(current.bags.containers[1].size == 16 and #addon.CharacterStorage.Characters() == 2)
assert(not current.realmVerified and addon.CharacterStorage.Characters()[1].current,
    "Register the current character and bags before the realm name is ready")
realmName = "Test Realm"
assert(addon.CharacterStorage.Current() == current)
assert(current.realm == "Test Realm" and addon.CharacterStorage.CharacterName(current) == "Current Surname")
assert(account.characters[altID].realm == "Test Realm" and account.characters[altID].surname == "Oldsurname")
assert(addon.CharacterStorage.SameRealm(altID, "Oldsurname") and not addon.CharacterStorage.SameRealm("Player-2-BBBB", "Test Realm"))
assert(find(state,ids.hide).name=="Deviate Hide", "extract a localized name from the hyperlink")
bankViewable=true
bankEvents:event("BANKFRAME_OPENED")
bankEvents:OnUpdate(.2)
assert(bankReads == 0 and not state.bankLive)
bankVisible = true
fire("BANK_TABS_CHANGED")
fire("BAG_UPDATE_DELAYED")
assert(bankReads == 0 and storage.bank == nil and addon.BankWindow.IsOpening())
nativeSlots = 48
bankEvents:OnUpdate(.2)
flush()
assert(bankReads == 1, "Use the first populated native page to start bank reads")
assert(state.bankLive and state.at==timestamp and #state.pickups==2)
local hides=find(state,ids.hide)
assert(hides.icon==11111 and find(state,ids.use).icon==22222, "Prefer bag art and resolve missing snapshot icons by ID")
assert(bagTooltip(ids.use)=="Native use text\nQuest · Use the Orb")
assert(bagTooltip(nil, nil, nil, "|Hitem:19433|h[Scrying Orb]|h")=="Native use text\nQuest · Use the Orb")
assert(bagTooltip(ids.hide, nil, {{type=17,leftText="Deviate Hides"}})=="Native use text")
assert(bagTooltip(ids.book)=="Native use text", "An unaccepted quest starter has no active quest title")
assert(bagTooltip(ids.normal)=="Native use text" and bagTooltip(ids.hide, "GetHyperlink")=="Native use text")
onItemTooltip(GameTooltip, {id=ids.hide})
assert(#GameTooltip.lines==1, "Ignore appended item data")
local secret = {}
issecretvalue = function(value) return value==secret end
assert(bagTooltip(secret)=="Native use text")
issecretvalue = nil
assert(hides.bank==14 and hides.bags==10 and hides.pickup==10)
assert(state.turnIns[1486]=="bank" and not state.turnIns[999001], "Only deliveries count, not usable quest tools")
do
    local objectives = C_QuestLog.GetQuestObjectives
    local extra = {type="monster", finished=false}
    hideComplete = false
    C_QuestLog.GetQuestObjectives = function(id)
        local rows = objectives(id)
        if id==1486 then rows[1].finished, rows[2] = false, extra end
        return rows
    end
    fire("QUEST_LOG_UPDATE")
    assert(not state.turnIns[1486], "An unfinished kill still requires field work")
    extra.finished = true
    fire("QUEST_LOG_UPDATE")
    assert(state.turnInsChanged and state.turnIns[1486]=="bank")
    fire("QUEST_LOG_UPDATE")
    assert(not state.turnInsChanged)
    extra = {type="item", itemID=77777, numRequired=2}
    fire("QUEST_LOG_UPDATE")
    assert(not state.turnIns[1486], "A missing second item prevents bank priority")
    hideComplete, C_QuestLog.GetQuestObjectives = true, objectives
    fire("QUEST_LOG_UPDATE")
end
assert(current.bank.containers[1].items[25].link:find("item:6443", 1, true))
assert(account.characters[altID].bags.containers[1].items[1].count == 100, "the alt's snapshot is for display only")
assert(hides.bagsSlots[1].bag=="Backpack" and hides.bagsSlots[1].slot==4 and hides.bagsSlots[2].bag=="Bag 1")
assert(hides.bankSlots[1].bag=="Main bank" and hides.bankSlots[1].slot==25)
assert(hides.bankSlots[2].bag=="Bank bag 1" and hides.bankSlots[2].slot==8)
assert(state.byQuest[1486].items[1].count==10 and state.byQuest[999001].items[1].count==1)
assert(find(state,ids.book).pickup==0, "unaccepted book quests must not cause warnings")
assert(not find(state,ids.normal), "unrelated materials must not show")
do
    local entryFor = addon.QuestItems.EntryForObjective
    local hideGroup = state.byQuest[1486]
    local entry = hideGroup.items[1]
    assert(entryFor(hideGroup, {type="item", text="Deviate Hide: 14/20"}) == entry)
    assert(not entryFor(hideGroup, {type="monster", text="10/20 Deviate Hide"}))
    assert(not entryFor(hideGroup, {type="item", itemID=ids.normal, text="10/20 Deviate Hide"}),
        "A conflicting native ID must not fall back to the displayed name")
    local ambiguous = {items={entry, {item={id=ids.normal, name="Deviate Hide"}}}}
    assert(not entryFor(ambiguous, {type="item", text="10/20 Deviate Hide"}))
    assert(entryFor(ambiguous, {type="item", itemID=ids.hide}) == entry)

    local sourceObjectives = C_QuestLog.GetQuestObjectives
    C_QuestLog.GetQuestObjectives = function(id)
        if id == 1486 then
            return {{type="item", itemID=ids.hide, text="10/20 Intact Hides", numRequired=20}}
        end
        return sourceObjectives(id)
    end
    fire("QUEST_LOG_UPDATE")
    hideGroup = state.byQuest[1486]
    assert(entryFor(hideGroup, {type="item", text="12/20 Intact Hides"}) == hideGroup.items[1],
        "Keep the native objective alias independently of its progress count")
    C_QuestLog.GetQuestObjectives = sourceObjectives
    fire("QUEST_LOG_UPDATE")
end
do
    local oldProvider, oldComplete = LibQuestieDB, C_QuestLog.IsComplete
    local deliveryID = 999005
    local instruction = "Bring the Unrelated item to the courier on the road to town."
    data[#data+1] = {questID=deliveryID, title="Courier dispatch"}
    LibQuestieDB = {flavor={name="Forever"}, RequireContract=function() return true end, Quest={
        objectives=function() return {} end,
        sourceItemId=function(id) if id==deliveryID then return ids.normal end end,
        objectivesText=function() return {instruction} end,
    }}
    C_QuestLog.IsComplete = function(id) return id==deliveryID or oldComplete(id) end
    fire("QUEST_LOG_UPDATE")
    assert(state.turnIns[deliveryID]=="bank")
    assert(state.bankQuests[deliveryID].items[1].count==1, "A ready delivery may lack a native item objective")
    bags[1][1] = {ids.normal,1}
    fire("BAG_UPDATE_DELAYED")
    assert(state.turnIns[deliveryID]=="bags")
    assert(not state.bankQuests[deliveryID], "One carried copy satisfies the delivery even with more in the bank")
    bags[1][1] = nil
    instruction = "Use the Unrelated item to open the door."
    fire("BAG_UPDATE_DELAYED")
    assert(not state.turnIns[deliveryID])
    assert(state.byQuest[deliveryID] and not state.bankQuests[deliveryID], "An already-used source item is not a delivery")
    table.remove(data)
    LibQuestieDB, C_QuestLog.IsComplete = oldProvider, oldComplete
    fire("QUEST_LOG_UPDATE")
end
do
    assert(loadfile("BankRoute.lua"))("QuestLoom", addon)
    local oldBags, oldSlots = bags, bagSlots
    local cursor, rejected, combat, moves = nil, false, false, 0
    local stop = {bankItems={{id=ids.hide,count=10},{id=ids.use,count=1}}}
    _G.InCombatLockdown = function() return combat end
    _G.GetCursorInfo = function() if cursor then return "item", cursor.id end end
    _G.ClearCursor = function()
        local src = bags[cursor.bag]
        src[cursor.slot] = {cursor.id, cursor.original}
        cursor = nil
    end
    C_Item.GetItemInfo = function() return nil,nil,nil,nil,nil,nil,nil,20 end
    C_Container.GetContainerNumFreeSlots = function(bag) return 0, bag == 1 and 32 or 0 end
    local function Take(bag, slot, count)
        assert(bag == 6 or bag == 7)
        local src = bags[bag][slot]
        cursor = {id=src[1], count=count, original=src[2], bag=bag, slot=slot}
        if count == src[2] then bags[bag][slot] = nil else src[2] = src[2] - count end
    end
    C_Container.SplitContainerItem = Take
    C_Container.PickupContainerItem = function(bag, slot)
        if not cursor then return Take(bag, slot, bags[bag][slot][2]) end
        assert(bag == 0, "Never use a specialized bag as an empty destination")
        if rejected then return end
        local item = bags[bag][slot] or {cursor.id,0}
        assert(item[1] == cursor.id and item[2] + cursor.count <= 20)
        item[2] = item[2] + cursor.count
        bags[bag][slot], cursor, moves = item, nil, moves+1
    end
    local function withdraw(skips) return addon.BankRoute.Withdraw(stop, skips) end
    bags = {[0]={[2]={ids.hide,12}}, [1]={}, [6]={[12]={ids.hide,5},[25]={ids.normal,4}},
        [7]={[6]={ids.hide,9},[3]={ids.use,1}}}
    bagSlots = {[0]=2,[1]=6,[6]=48,[7]=8,[8]=0}
    bankPanel.bankType = Enum.BankType.Account
    assert(withdraw():find("personal bank"))
    bankPanel.bankType = Enum.BankType.Character
    combat = true
    assert(withdraw():find("combat"))
    combat, cursor = false, {id=ids.normal}
    assert(withdraw():find("cursor") and cursor.id == ids.normal)
    cursor, unreadable = nil, true
    assert(withdraw():find("loading"))
    unreadable, rejected = false, true
    assert(withdraw():find("interrupted") and not cursor and bags[6][12][2]==5 and moves==0)
    rejected = false
    assert(not withdraw({[1486]=true}) and moves == 1 and bags[0][1][1] == ids.use)
    assert(not withdraw() and moves==3 and not cursor)
    assert(bags[0][2][2] == 20 and bags[7][6][2] == 6 and not bags[6][12] and bags[6][25][2] == 4,
        "Rescan live slots, merge stacks and leave the surplus in the bank")
    assert(not withdraw() and moves==3, "Repeated clicks cannot overdraw a stale waypoint")
    bags[7][3], bags[0][1] = {ids.use,1}, {ids.normal,1}
    assert(withdraw():find("room") and moves==3 and not cursor)
    bags[0][2], bags[6][12] = nil, {ids.hide, 5}
    assert(not withdraw({[999001]=true}) and moves == 5 and not cursor)
    assert(bags[0][2][1] == ids.hide and bags[0][2][2] == 10 and bags[7][6][2] == 1,
        "Two bank stacks can fill a single free bag slot without exceeding the listed quantity")
    bags, bagSlots = oldBags, oldSlots
    C_Container.SplitContainerItem, C_Container.PickupContainerItem, C_Container.GetContainerNumFreeSlots = nil,nil,nil
    C_Item.GetItemInfo, _G.InCombatLockdown, _G.GetCursorInfo, _G.ClearCursor = nil,nil,nil,nil
    flush()
    print("Verified personal bank pickup, exact stack splits, blocked transfers, stale slots and repeat clicks")
end

local last = storage.bank
unreadable = true
timestamp = timestamp + 1
fire("PLAYERBANKSLOTS_CHANGED")
assert(not state.bankLive and storage.bank==last and state.at<timestamp, "partial bank read must preserve last good scan")
unreadable=false
bags[0][4][2]=14
bags[6][25]=nil
bags[7][8][2]=4
fire("BAG_UPDATE_DELAYED")
assert(state.bankLive and find(state,ids.hide).bags==20 and find(state,ids.hide).bank==4)
assert(state.turnIns[1486]=="bags")
assert(find(state,ids.hide).pickup==0 and not state.bankQuests[1486] and state.byQuest[1486].items[1].item.bags==20)
bags[0][4][2]=6
fire("BAG_UPDATE_DELAYED")
assert(not state.turnIns[1486], "A partial stack must not promote the turn-in")
assert(find(state,ids.hide).pickup==4, "only warn for the quantity actually available")
bankViewable=false
fire("BANKFRAME_CLOSED")
assert(not state.bankLive and find(state,ids.hide).pickup==4)
hideLog=true
fire("QUEST_LOG_UPDATE")
assert(state.byQuest[1486].items[1].count==4, "seen active quest must survive collapsed log")
local function newSession()
    local fresh = {}
    assert(loadfile("BankWindow.lua"))("QuestLoom",fresh)
    fresh.BankWindow.Init()
    bankEvents = events[#events]
    assert(loadfile("QuestItems.lua"))("QuestLoom",fresh)
    fresh.QuestItems.Init(storage,function(s) state=s end)
    flush()
    return fresh
end
newSession()
assert(state.at==timestamp and not state.bankLive and find(state,ids.hide).pickup==4)
local previousProvider=LibQuestieDB
LibQuestieDB=nil
fire("QUEST_LOG_UPDATE")
assert(state.byQuest[1486].items[1].count==4, "exact native objective should also work without QuestieDB")
LibQuestieDB=previousProvider
hideOn=false
fire("QUEST_TURNED_IN",1486)
assert(not state.byQuest[1486], "turned in quest must not create reminders")
assert(bagTooltip(ids.hide)=="Native use text", "Turn-in must clear tooltip titles")
print("Verified QuestieDB and native matching, exact bag and bank slots, carried quantities, partial and stale scans, hidden quests, save/reload, and removal")
local hooks, timeouts = {}, {}
function hooksecurefunc(api, name, callback)
    assert(api == C_QuestLog)
    hooks[name] = callback
end
C_Timer.After = function(delay, callback)
    local list = delay < 5 and timers or timeouts
    list[#list + 1] = callback
end
local selectedID
C_QuestLog.SetAbandonQuest = function() hooks.SetAbandonQuest() end
C_QuestLog.GetAbandonQuest = function() return selectedID end
C_QuestLog.GetAbandonQuestItems = function() return {ids.normal} end
C_QuestLog.AbandonQuest = function()
    hooks.AbandonQuest()
    selectedID = nil -- the client may clear this before the post-hook on some builds
end
local previousObjective = C_QuestLog.GetQuestObjectives
local previousOnQuest = C_QuestLog.IsOnQuest
local alsoActive = true
data[#data + 1] = {questID=999004,title="Other active hide quest"}
C_QuestLog.IsOnQuest = function(id) return id==999004 and alsoActive or previousOnQuest(id) end
C_QuestLog.GetQuestObjectives = function(id)
    if id==999004 then return {{type="item",text="0/2 Deviate Hide",numRequired=2}} end
    return previousObjective(id)
end
hideOn, hideLog, bankViewable = true, false, true
newSession()
fire("BANKFRAME_OPENED")
assert(state.abandonedCount == 0)
assert(bagTooltip(ids.hide)=="Native use text\nQuest · Deviate Hides\nQuest · Other active hide quest")
selectedID = 1486
C_QuestLog.SetAbandonQuest()
flush()
assert(state.abandonedCount == 0 and not storage.abandoned[1486], "opening the abandon dialog is not an abandonment")
hideOn, hideLog = false, true
fire("QUEST_TURNED_IN",1486)
fire("QUEST_REMOVED",1486)
assert(state.abandonedCount == 0, "a turned-in quest must not count after a canceled abandon")
hideOn, hideLog = true, false
fire("QUEST_ACCEPTED",1486)
selectedID = 1486
C_QuestLog.SetAbandonQuest()
C_QuestLog.AbandonQuest()
flush()
assert(state.abandonedCount==0, "the request does not prove the server accepted it")
hideOn, hideLog = false, true
bags[6][9] = nil -- removed by the game when quest is abandoned
local f=events[#events]
f:event("QUEST_REMOVED",1486)
f:event("BAG_UPDATE_DELAYED")
flush()
assert(state.abandonedCount==1 and #state.abandoned==1)
local group=state.abandoned[1]
assert(group.title=="Deviate Hides" and #group.items==1)
assert(group.items[1].item.id==ids.hide and group.items[1].item.bags==12 and group.items[1].item.bank==4)
assert(group.items[1].alsoActive and group.items[1].count==0 and not state.bankQuests[1486])
assert(bagTooltip(ids.hide)=="Native use text\nQuest · Other active hide quest")
bankViewable=false
fire("BANKFRAME_CLOSED")
local activeSession = newSession()
assert(state.abandonedCount==1 and state.abandoned[1].items[1].item.bank==4, "leftovers survive reload")
hideOn, hideLog = true, false
fire("QUEST_ACCEPTED",1486)
assert(state.abandonedCount==0 and not storage.abandoned[1486], "re-accepting removes abandonment")
selectedID=1486
C_QuestLog.SetAbandonQuest()
C_QuestLog.AbandonQuest()
flush()
hideOn, hideLog=false,true
fire("QUEST_REMOVED",1486)
assert(state.abandonedCount==1)
bankViewable = true
fire("BANKFRAME_OPENED")
bags[0][4], bags[1][2], bags[7][8] = nil,nil,nil
fire("BAG_UPDATE_DELAYED")
assert(state.abandonedCount==0 and not next(storage.abandoned[1486].items)
    and state.abandoned[1].title=="Deviate Hides", "gone items prune only the item references")
bags[0][4]={ids.hide,1}
fire("BAG_UPDATE_DELAYED")
assert(state.abandonedCount==0, "newly looted copies must not reappear after the record is pruned")
print("Verified explicit abandonment, canceled dialog and turn-in separation, retained bag and bank items, overlap, persistence, re-acceptance and pruning")

do
    local itemless, observed, onQuest = 999006, nil, true
    local prior, items = C_QuestLog.IsOnQuest, C_QuestLog.GetAbandonQuestItems
    C_QuestLog.IsOnQuest = function(id) if id == itemless then return onQuest end return prior(id) end
    C_QuestLog.GetAbandonQuestItems = function() return {} end
    activeSession.GuildQuestHistory = { Abandoned = function(id) observed = id end, Seed = function() end,
        Observe = function() end }
    activeSession.QuestItems.RememberStart(itemless, {mapID=101,x=.35,y=.61,pickupGiver="1:22",pickupGiverName="Scout"})
    selectedID = itemless
    C_QuestLog.SetAbandonQuest()
    C_QuestLog.AbandonQuest()
    flush()
    assert(observed == nil)
    onQuest = false
    fire("QUEST_REMOVED", itemless)
    local record = storage.abandoned[itemless]
    assert(observed == itemless and record and not next(record.items) and #state.abandoned == 2)
    assert(not storage.starts[itemless] and record.start.giver == "1:22" and record.start.x == .35)
    local session = newSession()
    assert(#state.abandoned == 2 and state.abandonedCount == 0, "itemless quests survive reload")
    session.CharacterStorage = {Current=function() return {} end, RecordInventory=function() end}
    session.GuildQuestHistory = {Seed=function() end, Observe=function() end, Records=function() return {
        [777]={title="Lost quest",abandonedAt=10,activeAt=9},
        [778]={abandonedAt=10,acceptedAt=11},
        [779]={abandonedAt=10,completed=true},
    } end}
    fire("PLAYER_ENTERING_WORLD")
    assert(#state.abandoned == 3 and storage.abandoned[777].title == "Lost quest")
    session.GuildQuestHistory = nil
    fire("QUEST_TURNED_IN",777)
    fire("QUEST_ACCEPTED",itemless)
    assert(#state.abandoned == 1 and not storage.abandoned[itemless] and not storage.abandoned[777])
    activeSession.GuildQuestHistory, C_QuestLog.IsOnQuest, C_QuestLog.GetAbandonQuestItems = nil, prior, items
end

do
    fire("BANKFRAME_CLOSED")
    local cached, before = storage.bank, bankReads
    bankEvents:event("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.CharacterBanker)
    assert(bankEvents.OnUpdate)
    bankVisible, nativeSlots = true, 48
    bankEvents:OnUpdate(.05)
    assert(bankReads == before, "Wait past the opening callback even when the prior layout is still visible")
    bankEvents:event("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", Enum.PlayerInteractionType.CharacterBanker)
    flush()
    assert(not bankEvents.OnUpdate and bankReads == before and storage.bank == cached and not state.bankLive)
    bankEvents:event("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.CharacterBanker)
    bankEvents:OnUpdate(.2)
    flush()
    assert(bankReads == before + 1 and state.bankLive)
end
print("Verified first-open and interaction-event readiness, cancellation and the last-good bank snapshot")
