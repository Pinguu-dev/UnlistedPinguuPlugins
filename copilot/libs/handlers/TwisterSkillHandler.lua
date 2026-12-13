local SkillHandler = require("handler")
local WhirlingSlashSkillHandler = require("handlers.WhirlingSlashSkillHandler")

local TwisterSkillHandler = SkillHandler:extend()

TwisterSkillHandler.shortName = "Twister"
TwisterSkillHandler.description = "Fires Twister, optionally waiting for enough Whirling Slash whirlwind stages."

TwisterSkillHandler:setCanHandle(function(info)
    return info.id == "twister"
end)

TwisterSkillHandler.settings = {
    range = 80,
    canFly = true,
    castOnTarget = true,
    requireWhirlwind = true,
    requiredWhirlwindStages = WhirlingSlashSkillHandler.GetMaximumWhirlwindStages(),
}

function TwisterSkillHandler:setup()
    self.settings.requiredWhirlwindStages = math.max(1, math.min(self.settings.requiredWhirlwindStages, WhirlingSlashSkillHandler.GetMaximumWhirlwindStages()))
end

function TwisterSkillHandler:whirlwindOk()
    if not self.settings.requireWhirlwind then return true, nil end
    if not WhirlingSlashSkillHandler.HasWhirlingSlashSkill() then return false, "no whirling slash" end
    local stages = WhirlingSlashSkillHandler.GetAvailableStages()
    if stages < self.settings.requiredWhirlwindStages then
        if stages <= 0 then return false, "no whirlwind" end
        return false, "not enough whirlwind stages"
    end
    return true, nil
end

function TwisterSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return self:whirlwindOk()
end

function TwisterSkillHandler:use(target, location)
    if not self.settings.castOnTarget then return self:super():use(nil, nil) end
    return self:super():use(target, location)
end

function TwisterSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly ~= false
end

function TwisterSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, self.settings.canFly) then return false end
    if not self:whirlwindOk() then return false end
    self:use(nil, location)
    return true
end

return TwisterSkillHandler
