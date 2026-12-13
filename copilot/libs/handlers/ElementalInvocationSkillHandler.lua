local SkillHandler = require("handler")

local ElementalInvocationSkillHandler = SkillHandler:extend()

ElementalInvocationSkillHandler.shortName = "Elemental Invocation"
ElementalInvocationSkillHandler.description = "Unleashes the stored invocation once enough uses are ready (instant, on the target)."

ElementalInvocationSkillHandler:setCanHandle(function(info)
    return info.id == "elemental_invocation"
end)

ElementalInvocationSkillHandler.settings = {
    requireTarget = true,
    range = 60,
    canFly = true,
    castOnTarget = true,
    minInvocationUses = 1,
}

function ElementalInvocationSkillHandler:canUse(target)
    if self.settings.requireTarget then
        if target == nil then return false, "no target" end
        if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:getInvocationUses() < math.max(1, self.settings.minInvocationUses) then return false, "not enough invocation uses" end
    return true, nil
end

function ElementalInvocationSkillHandler:getCurrentMaxSkillDistance()
    if self.settings.requireTarget then return self.settings.range or 0, self.settings.canFly == true end
    return 0, false
end

function ElementalInvocationSkillHandler:use(target, location)
    local tgt = self.settings.castOnTarget and target or nil
    if self.runner.cast(self, tgt or "self", nil, { instant = true }) then self:onUse() end
end

return ElementalInvocationSkillHandler
