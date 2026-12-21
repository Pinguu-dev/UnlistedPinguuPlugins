local TotemSkillHandler = require("handlers.TotemSkillHandler")

local ShockwaveTotemSkillHandler = TotemSkillHandler:extend()

ShockwaveTotemSkillHandler.shortName = "Shockwave Totem"
ShockwaveTotemSkillHandler.description = "Places Shockwave Totems near the target until enough of them cover it."
ShockwaveTotemSkillHandler.totemPath = "Metadata/Monsters/Totems/ShockwaveTotem/ShockwaveTotem.ao"

ShockwaveTotemSkillHandler:setCanHandle(function(info)
    return info.id == "totem_shockwave"
end)

ShockwaveTotemSkillHandler.settings = {
    range = 80,
    radius = 80,
    radiusAuto = true,
    count = 1,
}

return ShockwaveTotemSkillHandler
