local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local ORB_OF_STORMS_AO = "Metadata/Effects/Spells/storm_cloud/aoe_marker.ao"

local OrbOfStormsSkillHandler = SkillHandler:extend()

OrbOfStormsSkillHandler.shortName = "Orb of Storms"
OrbOfStormsSkillHandler.description = "Keeps an Orb of Storms active on the target (or on yourself)."

OrbOfStormsSkillHandler:setCanHandle(function(info)
    return info.id == "orb_of_storms"
end)

OrbOfStormsSkillHandler.settings = {
    range = 80,
    orbRadius = 30,
    orbRadiusAuto = true,
    canFly = false,
    castOnSelf = false,
}

function OrbOfStormsSkillHandler:onPulse()
    if self.settings.orbRadiusAuto then
        local r = self:getStat("active_skill_secondary_area_of_effect_radius")
        if r > 0 then self.settings.orbRadius = r end
    end
end

function OrbOfStormsSkillHandler:findOrbOfStorms(actor)
    local loc = actor:getLocation()
    for _, orb in ipairs(Poe.getActorsByAnimatedMetaPath(ORB_OF_STORMS_AO)) do
        if orb:getLocation():getDistanceXY(loc) <= self.settings.orbRadius then return orb end
    end
    return nil
end

function OrbOfStormsSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self.settings.castOnSelf then
        if target == nil then return false, "no target" end
        if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
        if self:findOrbOfStorms(target) ~= nil then return false, "orb already active" end
        if self:castPendingNear(target:getLocation(), self.settings.orbRadius) then return false, "orb just cast" end
    else
        local me = Poe.getLocalPlayer()
        if not me then return false, "player not found" end
        if self:findOrbOfStorms(me) ~= nil then return false, "orb already active at player location" end
        if self:castPendingNear(me:getLocation(), self.settings.orbRadius) then return false, "orb just cast" end
    end
    return true, nil
end

function OrbOfStormsSkillHandler:use(target, location)
    if self.settings.castOnSelf then
        local me = Poe.getLocalPlayer()
        if me then self:super():use(nil, me:getLocation()) end
        return
    end
    self:super():use(target, location)
end

function OrbOfStormsSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

return OrbOfStormsSkillHandler
