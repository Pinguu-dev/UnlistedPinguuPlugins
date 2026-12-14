local CullTheWeakSkillHandler = require("handlers.CullTheWeakSkillHandler")

local KillingPalmSkillHandler = CullTheWeakSkillHandler:extend()

KillingPalmSkillHandler.shortName = "Killing Palm"
KillingPalmSkillHandler.description = "Strikes enemies low enough to be culled, picking the best cullable enemy in range."

KillingPalmSkillHandler:setCanHandle(function(info)
    return info.id == "killing_palm"
end)

KillingPalmSkillHandler.settings = {
    range = 65,
    canFly = false,
    castOnTarget = true,
    onlyCull = true,
    improvedTargeting = true,
}

return KillingPalmSkillHandler
