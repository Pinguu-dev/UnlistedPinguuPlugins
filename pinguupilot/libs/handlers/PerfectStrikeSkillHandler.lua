local GatheringStormSkillHandler = require("handlers.GatheringStormSkillHandler")

local PerfectStrikeSkillHandler = GatheringStormSkillHandler:extend()

PerfectStrikeSkillHandler.shortName = "Perfect Strike"
PerfectStrikeSkillHandler.description = "Channels Perfect Strike and releases at the perfect point of its animation."

PerfectStrikeSkillHandler:setCanHandle(function(info)
    return info.id == "perfect_strike"
end)

PerfectStrikeSkillHandler.settings = {
    range = 30,
    perfectAnimationOffset = 0.75,
}

return PerfectStrikeSkillHandler
