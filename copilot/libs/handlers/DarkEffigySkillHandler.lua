local TotemSkillHandler = require("handlers.TotemSkillHandler")

local DarkEffigySkillHandler = TotemSkillHandler:extend()

DarkEffigySkillHandler.shortName = "Dark Effigy"
DarkEffigySkillHandler.description = "Places Dark Effigy totems near the target until enough of them cover it."
DarkEffigySkillHandler.totemPath = "Metadata/Monsters/Totems/DarkEffigyTotem/DarkEffigyTotem.ao"

DarkEffigySkillHandler:setCanHandle(function(info)
    return info.id == "dark_effigy"
end)

DarkEffigySkillHandler.settings = {
    range = 80,
    radius = 120,
    radiusAuto = true,
    count = 1,
}

return DarkEffigySkillHandler
