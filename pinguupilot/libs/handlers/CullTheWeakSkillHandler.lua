local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local CULL_THRESHOLDS = {
    [ERarity.White] = 30,
    [ERarity.Magic] = 20,
    [ERarity.Rare] = 10,
    [ERarity.Unique] = 5,
}

local CullTheWeakSkillHandler = SkillHandler:extend()

CullTheWeakSkillHandler.shortName = "Cull the Weak"
CullTheWeakSkillHandler.description = "Lunges at enemies low enough to be culled, picking the best cullable enemy in range."

CullTheWeakSkillHandler:setCanHandle(function(info)
    return info.id == "frenzied_lunge"
end)

CullTheWeakSkillHandler.settings = {
    range = 65,
    canFly = false,
    castOnTarget = true,
    onlyCull = true,
    improvedTargeting = true,
}

function CullTheWeakSkillHandler:isCullable(target)
    return (CULL_THRESHOLDS[target:getRarity()] or 0) >= target:getHpPercentage()
end

function CullTheWeakSkillHandler:getImprovedTarget(target)
    if target ~= nil and self:isCullable(target) and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        return target
    end
    return Poe.cached("cull:" .. tostring(self.skillId), function()
        local best, bestDistance = nil, math.huge
        for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
            if mob:getHpPercentage() > 0 and self:isCullable(mob) and self:isInRange(mob, self.settings.range, true, self.settings.canFly) then
                local d = mob:getDistanceToPlayer()
                if d < bestDistance then best, bestDistance = mob, d end
            end
        end
        if best == nil and not self.settings.onlyCull then return target end
        return best
    end)
end

function CullTheWeakSkillHandler:canUse(target)
    if self.settings.improvedTargeting then target = self:getImprovedTarget(target) end
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self.settings.onlyCull and not self:isCullable(target) then return false, "target not cullable" end
    return true, nil
end

function CullTheWeakSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

function CullTheWeakSkillHandler:use(target, location)
    if self.settings.improvedTargeting then target = self:getImprovedTarget(target) end
    self:super():use(target, location)
end

function CullTheWeakSkillHandler:shouldPreventMovement(target)
    if self:super():shouldPreventMovement(target) then
        return target ~= nil and self:isInRange(target, self.settings.range, true, self.settings.canFly)
    end
    return false
end

return CullTheWeakSkillHandler
