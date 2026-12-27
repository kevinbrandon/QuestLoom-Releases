local addon = {}
assert(loadfile("QuestieLocations.lua"))("QuestLoom", addon)
assert(loadfile("MonsterIcons.lua"))("QuestLoom", addon)
local icons = addon.MonsterIcons
local target, timers, created, reads = nil, {}, 0, 0
local displays = {[81] = 1250, [82] = 1340}
local function texture()
    return {SetTexture = function(self, path) self.image = path end}
end
function UnitGUID(unit)
    assert(unit == "target")
    return target
end
function SetPortraitTexture(icon, unit)
    assert(unit == "target")
    icon.image = target
end
function _G.SetPortraitTextureFromCreatureDisplayID(icon, display)
    icon.image = display
end
function CreateFrame(kind)
    assert(kind == "PlayerModel")
    created = created + 1
    return {
        Hide = function(self) self.hidden = true end,
        ClearModel = function(self) self.id = nil end,
        SetCreature = function(self, id)
            assert(self.hidden and not self.id)
            reads = reads + 1
            self.id = id
        end,
        GetDisplayInfo = function(self) return displays[self.id] end,
    }
end
C_Timer = {After = function(_, fn) timers[#timers + 1] = fn end}

local first, second = texture(), texture()
icons.SetStyle("sword")
icons.Bind(first, 81)
assert(first.image == icons.sword and created == 0)
icons.SetStyle("portrait")
icons.Bind(second, 81)
assert(first.image == 1250 and second.image == 1250 and reads == 1)
target = "Creature-0-1-2-3-81-ABC"
icons.TargetChanged()
assert(first.image == target and second.image == target)
target = "Creature-0-1-2-3-82-DEF"
icons.TargetChanged()
assert(first.image == 1250 and second.image == 1250)
target = nil
icons.Bind(first, 83)
icons.Bind(second, 83)
assert(first.image == icons.sword and second.image == icons.sword and #timers == 1)
icons.Bind(second, 82)
displays[83] = 1450
table.remove(timers, 1)()
assert(first.image == 1450 and second.image == 1340 and created == 1)
icons.Bind(first, 84)
icons.Bind(first, nil)
first:SetTexture("bag")
displays[84] = 1550
table.remove(timers, 1)()
icons.SetStyle("sword")
assert(first.image == "bag" and second.image == icons.sword)
icons.SetStyle("portrait")
assert(first.image == "bag" and second.image == 1340)
_G.SetPortraitTextureFromCreatureDisplayID = nil
icons.Bind(second, 85)
assert(second.image == icons.sword)
print("Verified static monster portraits, exact target matches, delayed displays, pooled icons and sword fallback")
