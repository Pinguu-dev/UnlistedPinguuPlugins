local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local PAIN_OFFERING_SPIKE_AO = "Metadata/Monsters/OfferingSpike/PainOfferingSpike.ao"

local PainOfferingSkillHandler = SkillHandler:extend()

PainOfferingSkillHandler.shortName = "Pain Offering"
PainOfferingSkillHandler.description = "Offers a skeleton minion when no Pain Offering spike is up (optionally only around the target)."

PainOfferingSkillHandler:setCanHandle(function(info)
    return info.id == "pain_offering"
end)

PainOfferingSkillHandler.settings = {
    range = 80,
    aroundTarget = false,
    radius = 60,
    radiusAuto = true,
}

function PainOfferingSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.radius = r end
    end
end

function PainOfferingSkillHandler.isSkeleton(minion)
    local row = minion.deployed or {}
    local kind = tostring(row.minion_type or row.skill or ""):lower()
    if kind:find("skeleton", 1, true) then return true end
    return minion:getStatValue("base_skill_creates_skeleton_minions") ~= 0 or minion:getMetaPath():lower():find("skeleton", 1, true) ~= nil
end

function PainOfferingSkillHandler:hasActiveSpike(targetLocation)
    local me = Poe.getLocalPlayer()
    for _, actor in ipairs(me and me:getDeployedObjects() or {}) do
        if actor:getAnimatedMetaPath() == PAIN_OFFERING_SPIKE_AO then
            if not self.settings.aroundTarget then return true end
            if actor:getLocation():getDistanceXY(targetLocation) <= self.settings.radius and actor:hasLineOfSightTo(targetLocation, true) then return true end
        end
    end
    return false
end

function PainOfferingSkillHandler:isValidMinion(minion, targetLocation)
    if not PainOfferingSkillHandler.isSkeleton(minion) then return false end
    if not self:isInRange(minion, self.settings.range, true, true) then return false end
    if self.settings.aroundTarget then
        if minion:getLocation():getDistanceXY(targetLocation) > self.settings.radius then return false end
        if not minion:hasLineOfSightTo(targetLocation, true) then return false end
    end
    return true
end

function PainOfferingSkillHandler:getTargetableMinion(targetLocation)
    local me = Poe.getLocalPlayer()
    for _, minion in ipairs(me and me:getDeployedObjects() or {}) do
        if self:isValidMinion(minion, targetLocation) then return minion end
    end
    return nil
end

function PainOfferingSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local loc = target:getLocation()
    if self:hasActiveSpike(loc) then return false, "spike already active" end
    if self:getTargetableMinion(loc) == nil then return false, "no targetable minion" end
    return true, nil
end

function PainOfferingSkillHandler:use(target, location)
    local base = location or (target and target:getLocation()) or Poe.getLocalPlayer():getLocation()
    local minion = self:getTargetableMinion(base)
    if minion then self:super():use(nil, minion:getLocation()) end
end

return PainOfferingSkillHandler
