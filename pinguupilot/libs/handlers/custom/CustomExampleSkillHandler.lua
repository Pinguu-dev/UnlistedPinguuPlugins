local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local CustomExampleSkillHandler = SkillHandler:extend()

CustomExampleSkillHandler.shortName = "Custom Example"
CustomExampleSkillHandler.description = "Example of a custom handler: casts on a target in range. Copy this file to write your own."

CustomExampleSkillHandler:setCanHandle(function(info)
    return info.id == "custom_example_skill"
end)

CustomExampleSkillHandler.settings = {
    range = 60,
    canFly = true,
}

function CustomExampleSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function CustomExampleSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, self.settings.canFly
end

return CustomExampleSkillHandler
