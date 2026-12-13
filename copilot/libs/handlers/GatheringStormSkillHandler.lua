local SkillHandler = require("handler")

local GatheringStormSkillHandler = SkillHandler:extend()

GatheringStormSkillHandler.shortName = "Gathering Storm"
GatheringStormSkillHandler.description = "Channels Gathering Storm and releases at the perfect point of its animation."

GatheringStormSkillHandler:setCanHandle(function(info)
    return info.id == "gathering_storm"
end)

GatheringStormSkillHandler.settings = {
    range = 30,
    perfectAnimationOffset = 0.55,
}

function GatheringStormSkillHandler:setup()
    self.handleNextExecute = false
    self.handleThisExecute = false
end

function GatheringStormSkillHandler:onUse()
    self.handleNextExecute = true
    self:super():onUse()
end

function GatheringStormSkillHandler:onSkillExecute()
    self.handleThisExecute = self.handleNextExecute
    self.handleNextExecute = false
    self:super():onSkillExecute()
end

function GatheringStormSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, false) then return false, "target out of range" end
    return true, nil
end

function GatheringStormSkillHandler:use(target, location)
    if not self:isCurrentAction() then self:super():use(target, location) end
end

function GatheringStormSkillHandler:isChannelingSkill()
    return true
end

function GatheringStormSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, false
end

function GatheringStormSkillHandler:updateTarget(target)
    if not self.handleThisExecute or not self:isCurrentAction() then return end
    if target == nil then
        self:releaseSkill()
        self.handleThisExecute = false
        return
    end
    local perfect = self:getStat("attack_duration_ms") * self.settings.perfectAnimationOffset
    if self:getChannelDurationMs() > perfect then
        self:releaseSkill()
        self.handleThisExecute = false
        return
    end
    self:updateActionLocation(target, nil)
end

function GatheringStormSkillHandler:shouldPreventMovement(target)
    return self:isCurrentAction()
end

return GatheringStormSkillHandler
