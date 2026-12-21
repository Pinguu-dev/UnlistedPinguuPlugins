local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local GAS_CLOUD_AO = "Metadata/Effects/Spells/crossbow_toxic_grenade/toxic_cloud.ao"

local GasArrowSkillHandler = SkillHandler:extend()

GasArrowSkillHandler.shortName = "Gas Arrow"
GasArrowSkillHandler.description = "Shoots Gas Arrow at targets that do not stand in a gas cloud yet."

GasArrowSkillHandler.settings = {
    range = 60,
    canFly = true,
    checkTargetGasCloud = true,
    radius = 20,
    radiusAuto = false,
}

function GasArrowSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.radius = r end
    end
end

function GasArrowSkillHandler:hasGasCloud(location)
    for _, cloud in ipairs(Poe.getActorsByAnimatedMetaPath(GAS_CLOUD_AO)) do
        if cloud:isCurrentlyLiveObject() and cloud:getLocation():getDistanceXY(location) <= self.settings.radius then return true end
    end
    return self:castPendingNear(location, self.settings.radius)
end

function GasArrowSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self.settings.checkTargetGasCloud and self:hasGasCloud(target:getLocation()) then return false, "target already has gas cloud" end
    return true, nil
end

function GasArrowSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly == true
end

function GasArrowSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    if self:hasGasCloud(location) then return false end
    self:use(nil, location)
    return true
end

return GasArrowSkillHandler
