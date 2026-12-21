local TotemSkillHandler = require("handlers.TotemSkillHandler")

local AncestralWarriorTotemSkillHandler = TotemSkillHandler:extend()

AncestralWarriorTotemSkillHandler.shortName = "Ancestral Warrior Totem"
AncestralWarriorTotemSkillHandler.description = "Places Ancestral Warrior Totems near the target until enough of them cover it."
AncestralWarriorTotemSkillHandler.totemPath = "Metadata/Monsters/Totems/ancestor_totem/AncestorFour.ao"

AncestralWarriorTotemSkillHandler:setCanHandle(function(info)
    return info.id == "summon_meta_totem_slams"
end)

AncestralWarriorTotemSkillHandler.settings = {
    range = 60,
    radius = 60,
    radiusAuto = true,
    count = 1,
}

return AncestralWarriorTotemSkillHandler
