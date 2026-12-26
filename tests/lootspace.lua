local addon, tasks = {}, {}
for _, file in ipairs({"BankWindow", "VendorRoute", "GuildCrafting", "LootSpace"}) do
    assert(loadfile(file .. ".lua"))("QuestLoom", addon)
end

local function noop() end
local function visible() return true end
local events, combat, opened = {}, false, 0
CreateFrame = function()
    return {RegisterEvent=function(_, name) events[name] = true end,
        SetScript=function(self, name, fn) self[name] = fn events.frame = self end}
end
C_Timer = {After=function(_, fn) tasks[#tasks+1] = fn end}
GetServerTime = function() return 900000 end
InCombatLockdown = function() return combat end
local function fire(name, ...)
    assert(events[name], name)
    events.frame:OnEvent(name, ...)
end
local function flush()
    while #tasks > 0 do table.remove(tasks, 1)() end
end
local function update()
    fire("BAG_UPDATE_DELAYED")
    flush()
end

local function texture(parent)
    local t = {SetTexture=noop, SetPoint=noop, SetAllPoints=noop, SetColorTexture=noop,
        SetVertexColor=function(_, r, g, b) assert(r == 1 and g < .2 and b < .2) end,
        Show=function(self) self.shown = true end, Hide=function(self) self.shown = false end}
    function t:CreateAnimationGroup()
        return { SetLooping=noop, GetParent=function() return self end,
            Play=function() self.playing = true end, Stop=function() self.playing = false end,
            CreateAnimation=function() return {SetFromAlpha=noop, SetToAlpha=noop, SetDuration=noop, SetSmoothing=noop} end }
    end
    parent.texture = t
    return t
end

local function unit(id, count)
    return {itemID=id, stackCount=count, isLocked=false, isBound=false, hasNoValue=false}
end
local items = { unit(1, 10), unit(2, 1), unit(765, 18) }
local data = { [1]={price=1}, [2]={price=5}, [765]={price=2, reagent=true}, [3]={price=1} }
local quest, favorites, active, free = {}, {}, {}, 0
local specialty, specialFree, family = {}, 0, 0
Enum = {BagIndex={ReagentBag=2}}
_G.NUM_TOTAL_BAG_FRAMES = 2
_G.bit = {band=function(a,b) return a == b and a or 0 end}
C_Container = {
    GetContainerNumSlots=function(bag) return bag == 0 and #items or #specialty + specialFree end,
    GetContainerNumFreeSlots=function(bag)
        if bag == 0 then return free, 0 end
        return specialFree, family
    end,
    GetContainerItemInfo=function(bag, slot)
        if bag == 0 then return items[slot] end
        return specialty[slot]
    end,
    GetContainerItemQuestInfo=function(_, slot) return quest[slot] end,
}
C_Item = {
    GetItemInfo=function(id)
        local d = data[id]
        if not d then return end
        return "Item", nil, d.quality or 0, 1, 1, nil, nil, 20, d.equip or "", nil, d.price, d.class or 15, 0, 0, nil, nil, d.reagent
    end,
    GetItemFamily=function(id) return id == 765 and 32 or 0 end,
}
addon.InventoryFavorites = {IsFavorite=function(_, slot) return favorites[slot] end}
addon.QuestItems = {Get=function() return {questTitlesByItem=active} end}
addon.Gathering = {Counts=function() return 10, 0 end}
local settings = {gatheringMinimums={}}
local bag = {Items={}, IsVisible=function(self) return self.visible end}
_G.ContainerFrameCombinedBags = bag
_G.OpenAllBags = function() opened = opened+1 bag.visible = true end
local function buttons()
    bag.size = #items
    for i = 1, #items do
        bag.Items[i] = {GetBagID=function() return 0 end, GetID=function() return i end,
            IsVisible=visible, CreateTexture=texture}
    end
end
buttons()
local function glowing(slot)
    local t = bag.Items[slot].texture
    return t and t.shown and t.playing
end
local loot = { {id=765, count=5}, {id=3, count=5}, {} }
GetNumLootItems = function() return #loot end
_G.GetLootSlotLink = function(i) return loot[i].id and ("|Hitem:%d:0|h"):format(loot[i].id) end
_G.GetLootSlotInfo = function(i)
    local l = loot[i]
    return 1, "Loot", l.count, nil, 1, l.locked, l.quest, l.questID
end
local row = {IsVisible=visible, CreateTexture=texture, slot=2, GetElementData=function(self) return {slotIndex=self.slot} end}
local box = {Event={OnUpdate="OnUpdate"}, RegisterCallback=function(self, key, fn) self[key] = fn end,
    ForEachFrame=function(_, callback) callback(row) end}
_G.LootFrame = {IsVisible=visible, ScrollBox=box}
local function dimmed() return row.texture and row.texture.shown end
addon.LootSpace.Init(settings)
assert(settings.lootSpaceHints)
fire("LOOT_OPENED")
flush()
assert(opened == 1 and glowing(2) and not glowing(1), "Compare whole stacks, not unit prices")
assert(dimmed(), "Equal value is not worth a swap")
row.slot = 1
box:OnUpdate()
assert(not dimmed(), "Recycled loot row must lose gray tint")
row.slot = 2
loot[1].count = 2
update()
assert(not glowing(2) and dimmed() and opened == 1, "Two herbs fit. The other loot is still a poor swap")
loot[2].quest = true
fire("LOOT_SLOT_CHANGED", 2)
flush()
assert(not dimmed() and glowing(2))
loot[2].quest, loot[2].count = false, 1
settings.gatheringMinimums[3] = 12
update()
assert(glowing(2) and not dimmed(), "Understocked herbs should be kept")
settings.gatheringMinimums[3] = nil
loot[2].locked, loot[1].count = true, 5
fire("LOOT_CLOSED")
specialty = {unit(765, 10)}
fire("LOOT_OPENED")
flush()
assert(opened == 1 and not glowing(2), "Existing specialty stacks can hold the rest")
specialty, specialFree = {}, 1
update()
assert(opened == 1, "Reagent bag has space")
data[765].reagent, family = false, 32
update()
assert(opened == 1, "Herb bag has space")
specialFree, family = 0, 0
update()
assert(opened == 2 and glowing(2))
free = 1
update()
assert(not glowing(2))
free = 0
loot[1].count = 10
favorites[2] = true
update()
assert(glowing(1) and not glowing(2))
settings.gatheringMinimums[1] = 1
update()
assert(not glowing(1), "Do not break a gathering minimum")
favorites[2] = nil
for _, flag in ipairs({"isBound", "isLocked", "hasNoValue", "hasLoot", "isReadable"}) do
    items[2][flag] = true
    update()
    assert(not glowing(2), flag)
    items[2][flag] = false
end
quest[2] = {questID=123}
update()
assert(not glowing(2))
quest[2], active[2] = nil, {"Quest"}
update()
assert(not glowing(2))
active[2] = nil
for _, protected in ipairs({{quality=2}, {equip="INVTYPE_HEAD"}, {class=9}, {class=12}}) do
    data[2] = protected
    data[2].price = 1
    update()
    assert(not glowing(2))
end
data[2] = nil
update()
assert(not glowing(2) and not dimmed())
data[2] = {price=5}
fire("ITEM_DATA_LOAD_RESULT", 2, true)
flush()
assert(glowing(2))
_G.AuctionDB = {PlayerHouse=function() return "Horde" end,
    LastPrice=function(_, id) if id == 2 then return {GetServerTime(), 1000} end end}
row.slot = 1
update()
assert(dimmed() and not glowing(2), "Protect a more valuable auction stack")
_G.AuctionDB = nil
combat = true
fire("PLAYER_REGEN_DISABLED")
assert(not dimmed())
combat = false
fire("PLAYER_REGEN_ENABLED")
flush()
assert(glowing(2))
settings.lootSpaceHints = false
addon.LootSpace.Queue()
flush()
assert(not glowing(2))
settings.lootSpaceHints = true
fire("LOOT_OPENED")
fire("LOOT_CLOSED")
flush()
assert(opened == 2 and not glowing(2) and not dimmed(), "Do not reopen bags after auto-loot closes")
_G.ERR_INV_FULL = "Full"
loot = {{id=999, count=1}}
fire("LOOT_OPENED")
fire("UI_ERROR_MESSAGE", 1, "Other")
flush()
assert(opened == 2)
fire("UI_ERROR_MESSAGE", 1, "Full")
flush()
assert(opened == 3 and not glowing(2) and not dimmed(), "Open on a confirmed failure even with uncached loot")
fire("LOOT_CLOSED")
print("Verified full-bag swap suggestions, protected stacks, partial stacks, specialty bags and pooled loot row cleanup")
