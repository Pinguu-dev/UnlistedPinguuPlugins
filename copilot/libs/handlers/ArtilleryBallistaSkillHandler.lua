local TotemSkillHandler = require("handlers.TotemSkillHandler")

local ArtilleryBallistaSkillHandler = TotemSkillHandler:extend()

ArtilleryBallistaSkillHandler.shortName = "Artillery Ballista"
ArtilleryBallistaSkillHandler.description = "Places Artillery Ballistas near the target until enough of them cover it."
ArtilleryBallistaSkillHandler.totemPath = "Metadata/Monsters/Totems/Ballistas/UpwardBallista.ao"

ArtilleryBallistaSkillHandler:setCanHandle(function(info)
    return info.id == "artillery_ballista_totem"
end)

ArtilleryBallistaSkillHandler.settings = {
    range = 80,
    radius = 80,
    radiusAuto = true,
    count = 1,
}

return ArtilleryBallistaSkillHandler
