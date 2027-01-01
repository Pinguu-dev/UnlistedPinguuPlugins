local SkillHandler = require("handler")

local OffensiveSkillHandler = SkillHandler:extend()

OffensiveSkillHandler.shortName = "Offensive"
OffensiveSkillHandler.description = "Default handler for offensive skills: casts on the target while it is in range."

OffensiveSkillHandler.settings = {
    range = 60,
    corpseRadius = 20,
    corpseRange = 60,
    canFly = true,
    castOnTarget = true,
    trueReach = true,
}

OffensiveSkillHandler.settingLabels = { trueReach = "Melee: not from further away than it hits" }

function OffensiveSkillHandler:castRange()
    local melee = self.settings.trueReach ~= false and self:meleeReach()
    return melee and math.min(self.settings.range, melee) or self.settings.range
end

function OffensiveSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self:castRange(), true, self.settings.canFly) then
        return false, "target out of range"
    end
    return true, nil
end

function OffensiveSkillHandler:getCurrentMaxSkillDistance()
    return self:castRange() or 0, self.settings.canFly == true
end

function OffensiveSkillHandler:use(target, location)
    if not self.settings.castOnTarget then
        return self:super():use(nil, nil)
    end
    return self:super():use(target, location)
end

function OffensiveSkillHandler:getTargetableCorpsePlayerRange()
    return self.settings.range + self.settings.corpseRadius
end

function OffensiveSkillHandler:getTargetableCorpseTargetRadius()
    return self.settings.corpseRadius
end

function OffensiveSkillHandler:shouldPreventMovement(target)
    if self:super():shouldPreventMovement(target) then
        return target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly)
    end
    return false
end

return OffensiveSkillHandler
