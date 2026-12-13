local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local ContagionSkillHandler = SkillHandler:extend()

ContagionSkillHandler.shortName = "Contagion"
ContagionSkillHandler.description = "Applies Contagion when no enemy (AnyMob) or not the target (TargetOnly) carries it yet."

ContagionSkillHandler:setCanHandle(function(info)
    return info.id == "contagion"
end)

ContagionSkillHandler.settings = {
    range = 80,
    useMode = "AnyMob",
}
ContagionSkillHandler.settingOptions = {
    useMode = { "AnyMob", "TargetOnly" },
}

function ContagionSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if self.settings.useMode == "AnyMob" then
        for _, monster in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
            if monster:hasBuff("contagion") then return false, "monster in range already has contagion" end
        end
        local me = Poe.getLocalPlayer()
        for _, minion in ipairs(me and me:getDeployedObjects() or {}) do
            if minion:hasBuff("contagion_allied") then return false, "minion already has contagion" end
        end
    elseif target:hasBuff("contagion") then
        return false, "target already has contagion"
    end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    return true, nil
end

function ContagionSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return ContagionSkillHandler
