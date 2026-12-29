local addon = {}
for _, name in ipairs({ "GearPlanner", "GuildFlags", "GuildManifest", "GuildGearCatalog", "GuildGearCardinality",
    "GuildGearModel", "GuildGear", "GuildQuestCatalog", "GuildQuestHistory", "GuildQuestCoverage",
    "GuildServices", "GuildCrafting", "GuildProfile" }) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end
local craft = addon.GuildCrafting
do
    local skill = {cap=300}
    local alchemist = {professions={[171]=skill}}
    for spell, grayAt in pairs({[7179]=160,[3173]=185,[3177]=195,[6624]=215,[3452]=220,[11449]=245,[7259]=250}) do
        skill.recipes, skill.rank = {[spell]={learned=true}}, grayAt-1
        assert(craft.SkillMaterials(alchemist)[3820]==171)
        skill.rank = grayAt
        local useful, gray = craft.SkillMaterials(alchemist)
        assert(not useful[3820] and gray[3820])
    end
    skill.rank = 155
    skill.recipes = {[7179]={learned=true, skillUpRank=155, canSkillUp=false}}
    assert(not craft.SkillMaterials(alchemist)[3820], "Use the current client's difficulty before the fallback")
    skill.recipes[90001] = {learned=false, name="Test recipe", skillUpRank=155, canSkillUp=true,
        crafting={materials={{items={90002}}}}}
    local potential = {}
    assert(not craft.SkillMaterials(alchemist,potential)[90002] and potential[90002]=="Test recipe")
end
local record = {}
addon.CharacterStorage = {}
local bag = { key = "local bag", snapshot = { containers = { { items = { { id = 2589, count = 5 } } } } } }
local bank = { key = "local bank", snapshot = { containers = { { items = { { id = 2589, count = 2 } } } } } }
local recipe = { yieldMin = 1, yieldMax = 2, materials = { { items = { 2589 }, quantity = 2 }, { items = { 2589 }, quantity = 2 } } }
local plan = assert(craft.Plan(recipe, 2, { bag, bag, bank }, function() return 3, 1770000000 end))
assert(plan.cost == 3 and #plan.deficits == 1 and plan.deficits[1].count == 1 and plan.minimum == 2 and plan.maximum == 4)
assert(not plan.canCraft)
local shopping = {}
assert(not craft.SelectRequest(shopping, { item = 2589, quantity = 4, row = {} }))
assert(craft.SelectRequest(shopping, { item = 2589, quantity = 4, row = { identity = "fixture", name = "Guild Alt" } }))
assert(shopping.shopping["fixture:2589"].quantity == 4)
assert(craft.Status({ snapshot = nil }, 2963, 197, 1) == "Recipe unknown")
record.guildServiceHistory = { version = 1, guilds = { fixture = { rested = 23, free = 5, level = 18, map = 1421 } } }
addon.CharacterStorage.Characters = function() return { { record = record, key = "self" } } end
addon.CharacterStorage.CharacterName = function() return "Fixture Alt" end
assert(#craft.Dashboard("fixture", {}) == 1 and #craft.Dashboard("other guild", {}) == 0)
print("Verified stock accounting and dashboard scope")

do
    local index = addon.GuildManifest.latest.supplyIndex
    local now, items = 1800000000, {}
    local bagScan = { at=now, containers={{items=items}} }
    local function learned(product, material)
        return {learned=true, crafting={outputID=product, materials={{items={material},quantity=1}}}}
    end
    local aid = {rank=20,scannedAt=now,recipes={[1]=learned(1251,2589)}}
    local alchemy = {rank=25,scannedAt=now,recipes={[2]=learned(118,2447)}}
    local player = {bags=bagScan,professions={[129]=aid,[171]=alchemy}}
    local function Need(id, class)
        local needs = craft.SupplyNeeds(player, now, 15, class or 8)
        assert(#needs == addon.GuildManifest.latest.supplyCount)
        return needs:sub(index[id],index[id])
    end
    assert(Need(1251)=="2" and Need(2581)=="2" and Need(3530)=="0")
    assert(Need(118)=="2" and Need(929)=="2" and Need(1710)=="0")
    assert(Need(2455,1)=="0" and Need(2455,4)=="0" and Need(2455,8)~="0")
    assert(Need(5631,8)=="0" and Need(5631,11)~="0")
    items[1],items[2] = {id=1251,count=1},{id=118,count=1}
    assert(Need(1251)=="3" and Need(118)=="3")
    items[3],items[4] = {id=2589,count=1},{id=2447,count=1}
    assert(Need(1251)=="0" and Need(118)=="0" and Need(2581)=="1")
    items[3],items[4] = nil,nil
    player.bank = {containers={{items={{id=2581,count=1},{id=929,count=1}}}}}
    assert(Need(1251)=="0" and Need(118)=="0" and Need(858)=="0" and Need(2455)~="0")
    player.bags=nil
    assert(Need(1251)=="0" and Need(929)=="0" and Need(2455)=="0")
    player.bags=bagScan
    bagScan.at=now-86400
    assert(Need(929)=="0")
    local potential = {}
    local starter = {rank=1,cap=75,recipes={[7751]={learned=false}}}
    assert(not craft.SkillMaterials({professions={[185]=starter}},potential)[6291])
    assert(potential[6291]=="Brilliant Smallfish")
    starter.rank, potential = 75, {}
    craft.SkillMaterials({professions={[185]=starter}},potential)
    assert(not potential[6291])
    local fish = {learned=true}
    local cooking = {rank=85,cap=150,recipes={[7751]=fish}}
    player.professions[185] = cooking
    local useful,gray=craft.SkillMaterials(player)
    assert(gray[6291] and not useful[6291])
    cooking.rank=84
    assert(craft.SkillMaterials(player)[6291]==185)
    assert(loadfile("GuildWire.lua"))("QuestLoom", addon)
    assert(loadfile("GuildCapture.lua"))("QuestLoom", addon)
    local scan = {combo=1,sections={}}
    bagScan.at=now
    assert(addon.GuildCapture.Supplies(scan,player,now,15))
    local function Shared()
        return addon.GuildWire.Parse("supplies",scan.sections.supplies[1].raw)
    end
    assert(Shared().materials[6291]==185)
    assert(not addon.GuildCapture.Supplies(scan,player,now,15,true))
    items[3]={id=2459,count=1}
    assert(addon.GuildCapture.Supplies(scan,player,now,15,true))
    assert(Shared().materials[6291]==185 and Shared().needs:sub(index[2459],index[2459])=="3")
    cooking.cap=84
    assert(not craft.SkillMaterials(player)[6291])
    cooking.cap,cooking.rank=150,85
    local other=learned(9000,6291)
    cooking.recipes[9000]=other
    useful,gray=craft.SkillMaterials(player)
    assert(not useful[6291] and not gray[6291], "Unknown recipe colors cannot justify giving away a material")
    other.canSkillUp,other.skillUpRank=true,85
    useful,gray=craft.SkillMaterials(player)
    assert(useful[6291]==185 and not gray[6291], "A second useful recipe protects the ingredient")
end
