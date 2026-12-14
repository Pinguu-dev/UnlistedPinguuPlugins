local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local FreezingMarkSkillHandler = SkillHandler:extend()

FreezingMarkSkillHandler.shortName = "Freezing Mark"
FreezingMarkSkillHandler.description = "Keeps the Freezing Mark damage buff up and marks rare or better targets."

FreezingMarkSkillHandler:setCanHandle(function(info)
    return info.id == "freezing_mark"
end)

FreezingMarkSkillHandler.settings = {
    range = 60,
    maintainDamageBuff = true,
    alwaysMarkRarity = true,
    minRarity = ERarity.Rare,
}

function FreezingMarkSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target:hasBuff("freezing_mark") then return false, "target already marked" end
    if target:hasBuff("frozen") then return false, "target frozen" end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    if self.settings.maintainDamageBuff then
        local me = Poe.getLocalPlayer()
        if not (me and me:hasBuff("freezing_mark_damage_buff")) then return true, nil end
    end
    if self.settings.alwaysMarkRarity and target:getRarity() >= self.settings.minRarity then return true, nil end
    return false, "no marking rule matched"
end

function FreezingMarkSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return FreezingMarkSkillHandler
