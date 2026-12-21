local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local BonestormSkillHandler = SkillHandler:extend()

BonestormSkillHandler.shortName = "Bonestorm"
BonestormSkillHandler.description = "Channels Bonestorm and releases it after the channel time (earlier when the target is close)."

BonestormSkillHandler:setCanHandle(function(info)
    return info.id == "bone_spike"
end)

BonestormSkillHandler.settings = {
    range = 60,
    canFly = true,
    closeMonsterChannelTime = 1100,
    maxChannelTime = 2000,
    closeDistance = 40,
}

function BonestormSkillHandler:setup()
    self.handleNextExecute = false
    self.handleThisExecute = false
end

function BonestormSkillHandler:isChannelingSkill()
    return true
end

function BonestormSkillHandler:onUse()
    self.handleNextExecute = true
    self:super():onUse()
end

function BonestormSkillHandler:onSkillExecute()
    self.handleThisExecute = self.handleNextExecute
    self.handleNextExecute = false
    self:super():onSkillExecute()
end

function BonestormSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    if self:isCurrentAction() then return false, "already channeling" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function BonestormSkillHandler:use(target, location)
    if not self:isCurrentAction() then self:super():use(target, location) end
end

function BonestormSkillHandler:updateTarget(target)
    if not self.handleThisExecute or not self:isCurrentAction() then return end
    local channel = self:getChannelDurationMs()
    local release = channel > self.settings.maxChannelTime
    if not release and target ~= nil then
        local dist = target:getLocation():getDistanceXY(Poe.getLocalPlayer():getLocation())
        release = dist < self.settings.closeDistance and channel > self.settings.closeMonsterChannelTime
    end
    if release or target == nil then
        self:releaseSkill()
        self.handleThisExecute = false
        return
    end
    self:updateActionLocation(target, nil)
end

function BonestormSkillHandler:shouldPreventMovement(target)
    return self:isCurrentAction()
end

function BonestormSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

return BonestormSkillHandler
