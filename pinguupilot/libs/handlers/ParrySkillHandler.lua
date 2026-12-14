local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local RakeSkillHandler = require("handlers.RakeSkillHandler")

local ParrySkillHandler = SkillHandler:extend()

ParrySkillHandler.shortName = "Parry"
ParrySkillHandler.description = "Uses Parry, optionally only to animation-cancel Rake."

ParrySkillHandler:setCanHandle(function(info)
    return info.id == "parry"
end)

ParrySkillHandler.settings = {
    animationCancelRake = true,
}

function ParrySkillHandler:isUsingRake()
    local me = Poe.getLocalPlayer()
    if not me or me:getCurrentActionName() ~= "rake" then return false end
    local now = Poe.now()
    return now >= RakeSkillHandler.AnimationCancelWindowStart and now <= RakeSkillHandler.AnimationCancelWindowEnd
end

function ParrySkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.animationCancelRake and not self:isUsingRake() then return false, "not using rake" end
    return true, nil
end

function ParrySkillHandler:use(target, location)
    if self:startAction(target, location) then
        self:stopAction()
        self:onUse()
    end
end

function ParrySkillHandler:isChannelingSkill()
    return false
end

return ParrySkillHandler
