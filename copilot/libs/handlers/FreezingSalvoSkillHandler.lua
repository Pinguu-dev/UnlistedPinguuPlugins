local SkillHandler = require("handler")

local FreezingSalvoSkillHandler = SkillHandler:extend()

FreezingSalvoSkillHandler.shortName = "Freezing Salvo"
FreezingSalvoSkillHandler.description = "Fires Freezing Salvo once enough seals are stored."

FreezingSalvoSkillHandler:setCanHandle(function(info)
    return info.id == "freezing_salvo"
end)

FreezingSalvoSkillHandler.settings = {
    range = 80,
    canFly = true,
    minSeals = 10,
}

function FreezingSalvoSkillHandler:getSeals()
    for _, b in ipairs(self:getAssociatedBuffs()) do
        if b:getKey() == "skill_seals" then return b:getCharges() end
    end
    return 0
end

function FreezingSalvoSkillHandler:canUse(target)
    if self:getSeals() < self.settings.minSeals then return false, "not enough seals" end
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function FreezingSalvoSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly == true
end

return FreezingSalvoSkillHandler
