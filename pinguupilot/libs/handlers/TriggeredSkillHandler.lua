local SkillHandler = require("handler")

local TriggeredSkillHandler = SkillHandler:extend()

TriggeredSkillHandler.shortName = "Triggered"
TriggeredSkillHandler.description = "Triggered skills cannot be used. This handler does nothing."

TriggeredSkillHandler:setCanHandle(function(info)
    return info.stat("skill_is_triggered") ~= 0
end)

function TriggeredSkillHandler:canUse(target)
    return false, "triggered skills cannot be used"
end

function TriggeredSkillHandler:use(target, location)
end

return TriggeredSkillHandler
