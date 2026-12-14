local SkillHandler = require("handler")
local ERarity = SkillHandler.ERarity

local ElectrocutingArrowSkillHandler = SkillHandler:extend()

ElectrocutingArrowSkillHandler.shortName = "Electrocuting Arrow"
ElectrocutingArrowSkillHandler.description = "Casts on eligible targets, skipping ones that already carry its debuff."

ElectrocutingArrowSkillHandler:setCanHandle(function(info)
    return info.id == "electrocuting_arrow"
end)

ElectrocutingArrowSkillHandler.settings = {
    range = 80,
    canFly = true,
    minRarity = ERarity.Rare,
}

function ElectrocutingArrowSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target:hasBuff("electrocuting_arrow_debuff") then return false, "target already debuffed" end
    if target:getRarity() < self.settings.minRarity then return false, "target rarity too low" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function ElectrocutingArrowSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly or false
end

return ElectrocutingArrowSkillHandler
