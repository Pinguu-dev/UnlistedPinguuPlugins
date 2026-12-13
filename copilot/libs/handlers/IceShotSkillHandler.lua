local SkillHandler = require("handler")

local IceShotSkillHandler = SkillHandler:extend()

IceShotSkillHandler.shortName = "Ice Shot"
IceShotSkillHandler.description = "Shoots Ice Shot at the target while it is in range."

IceShotSkillHandler.settings = {
    range = 80,
    canFly = true,
}

function IceShotSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function IceShotSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly == true
end

function IceShotSkillHandler:shouldPreventMovement(target)
    if self:super():shouldPreventMovement(target) then
        return target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly)
    end
    return false
end

return IceShotSkillHandler
