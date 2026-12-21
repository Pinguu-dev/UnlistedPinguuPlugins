local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local STORM_LANCE_METAPATH = "Metadata/Effects/Spells/spear_overchargedspear/ground_spear"
local STORM_LANCE_PROJECTILE = "Metadata/Projectiles/OverchargedSpear"
local BEAM_EFFECT = "Metadata/Effects/BeamEffect"
local BEAM_AO = "Metadata/Effects/Spells/spear_overchargedspear/arc_beam.ao"

local StormLanceSkillHandler = SkillHandler:extend()

StormLanceSkillHandler.shortName = "Storm Lance"
StormLanceSkillHandler.description = "Throws Storm Lance while fewer than the limit of active spears are zapping enemies. Can require frenzy charges."

StormLanceSkillHandler:setCanHandle(function(info)
    return info.id == "overcharged_spear"
end)

StormLanceSkillHandler.settings = {
    range = 80,
    radius = 30,
    radiusAuto = true,
    useLimit = true,
    limit = 3,
    limitAuto = true,
    ignoreLimitWithFrenzyCharges = false,
    requireFrenzyCharges = true,
}

function StormLanceSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_secondary_area_of_effect_radius")
        if r > 0 then self.settings.radius = r end
    end
    if self.settings.limitAuto then
        local n = self:getStat("number_of_overcharged_spears_allowed")
        if n > 0 then self.settings.limit = n end
    end
end

function StormLanceSkillHandler:hasBeam(spear)
    local loc = spear:getLocation()
    for _, beam in ipairs(Poe.getActorsByMetaPath(BEAM_EFFECT)) do
        if beam:getAnimatedMetaPath() == BEAM_AO and beam:getLocation():getDistanceXY(loc) <= 10 then return true end
    end
    return false
end

function StormLanceSkillHandler:getExistingCount()
    local count = 0
    for _, spear in ipairs(Poe.getActorsByMetaPath(STORM_LANCE_METAPATH)) do
        if spear:isCurrentlyLiveObject() and spear:getCloseAttackableEnemyCount(self.settings.radius) > 0 and self:hasBeam(spear) then
            count = count + 1
        end
    end
    for _, projectile in ipairs(Poe.getActorsByMetaPath(STORM_LANCE_PROJECTILE)) do
        if projectile:isCurrentlyLiveObject() then count = count + 1 end
    end
    if self:isCurrentAction() then count = count + 1 end
    if count == 0 and self.lastCastLoc and self:castPendingNear(self.lastCastLoc, 1) then count = 1 end
    return count
end

function StormLanceSkillHandler:getFrenzyCharges()
    local me = Poe.getLocalPlayer()
    return me and me:getBuffCharges("frenzy_charge") or 0
end

function StormLanceSkillHandler:limitReached()
    if not self.settings.useLimit then return false end
    if self:getExistingCount() < self.settings.limit then return false end
    return not self.settings.ignoreLimitWithFrenzyCharges or self:getFrenzyCharges() == 0
end

function StormLanceSkillHandler:canUse(target)
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    if self:limitReached() then return false, "too many existing spears" end
    if self.settings.requireFrenzyCharges and self:getFrenzyCharges() == 0 then return false, "no frenzy charges" end
    return true, nil
end

function StormLanceSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function StormLanceSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    if self.settings.useLimit and self:getExistingCount() >= self.settings.limit then return false end
    if self.settings.requireFrenzyCharges and self:getFrenzyCharges() == 0 then return false end
    self:use(nil, location)
    return true
end

return StormLanceSkillHandler
