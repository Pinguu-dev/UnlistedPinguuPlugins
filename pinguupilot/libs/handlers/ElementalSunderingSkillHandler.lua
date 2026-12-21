local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local ElementalSunderingSkillHandler = SkillHandler:extend()

ElementalSunderingSkillHandler.shortName = "Elemental Sundering"
ElementalSunderingSkillHandler.description = "Casts once enough ailments (shock, ignite, freeze) on nearby enemies would hit others."

ElementalSunderingSkillHandler:setCanHandle(function(info)
    return info.id == "extract_elements"
end)

ElementalSunderingSkillHandler.settings = {
    radius = 50,
    radiusAuto = true,
    explosionRadius = 16,
    explosionRadiusAuto = true,
    minAilments = 5,
}

function ElementalSunderingSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.radius = r end
    end
end

function ElementalSunderingSkillHandler:getAilmentCount()
    local total = 0
    for _, actor in ipairs(Poe.getPotentialCombatTargets(self.settings.radius)) do
        local count = 0
        if actor:hasBuff("shocked") then count = count + 1 end
        if actor:hasBuff("burning") or actor:hasBuff("ignited") then count = count + 1 end
        if actor:hasBuff("frozen") then count = count + 1 end
        if count > 0 and actor:getCloseAttackableEnemyCount(self.settings.explosionRadius) > 1 then
            total = total + count
        end
    end
    return total
end

function ElementalSunderingSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.minAilments > self:getAilmentCount() then return false, "not enough ailments" end
    return true, nil
end

function ElementalSunderingSkillHandler:use(target, location)
    return self:super():use(nil, nil)
end

return ElementalSunderingSkillHandler
