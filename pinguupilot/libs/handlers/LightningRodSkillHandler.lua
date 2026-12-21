local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local LIGHTNING_ROD_AOS = {
    "Metadata/Effects/Spells/bow_lightning_rod_rain/projectile_01.ao",
    "Metadata/Effects/Microtransactions/Spells/Ranger/Faridun/bow_lightning_rod_rain/projectile_01.ao",
}
local ORB_OF_STORMS_AO = "Metadata/Effects/Spells/storm_cloud/rig.ao"

local LightningRodSkillHandler = SkillHandler:extend()

LightningRodSkillHandler.shortName = "Lightning Rod"
LightningRodSkillHandler.description = "Like Offensive; can aim at an Orb of Storms near the target and keep at most a set number of rods on it."

LightningRodSkillHandler:setCanHandle(function(info)
    return info.id == "lightning_rod_rain"
end)

LightningRodSkillHandler.settings = {
    range = 80,
    useLimit = false,
    limit = 5,
    radius = 20,
    radiusAuto = true,
    targetOrbOfStorms = false,
    orbRadius = 31,
}

function LightningRodSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.radius = r end
    end
end

function LightningRodSkillHandler:findOrbOfStorms(target, location)
    location = location or (target and target:getLocation())
    if location == nil then return nil end
    for _, orb in ipairs(Poe.getActorsByAnimatedMetaPath(ORB_OF_STORMS_AO)) do
        local orbLoc = orb:getLocation()
        if orbLoc:getDistanceXY(location) <= self.settings.orbRadius then return orbLoc end
    end
    return nil
end

function LightningRodSkillHandler:getLightningRodCount(location, objectSize)
    local count = 0
    for _, path in ipairs(LIGHTNING_ROD_AOS) do
        for _, rod in ipairs(Poe.getActorsByAnimatedMetaPath(path)) do
            if rod:getLocation():getDistanceXY(location) <= self.settings.radius + objectSize then count = count + 1 end
        end
    end
    if count == 0 and self:castPendingNear(location, self.settings.radius + objectSize) then count = 1 end
    return count
end

function LightningRodSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if self.settings.targetOrbOfStorms and self:findOrbOfStorms(target, nil) == nil then return false, "no orb" end
    if self.settings.useLimit and self:getLightningRodCount(target:getLocation(), target:getObjectSize()) >= self.settings.limit then
        return false, "limit reached"
    end
    if not self:isInRange(target:getLocation(), self.settings.range, true, true) then return false, "target not in range" end
    return true, nil
end

function LightningRodSkillHandler:use(target, location)
    if self.settings.targetOrbOfStorms then
        local orbLoc = self:findOrbOfStorms(target, location)
        if orbLoc then self:super():use(nil, orbLoc) end
        return
    end
    self:super():use(target, location)
end

function LightningRodSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function LightningRodSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    if self.settings.targetOrbOfStorms and self:findOrbOfStorms(nil, location) == nil then return false end
    if self.settings.useLimit and self:getLightningRodCount(location, 0) >= self.settings.limit then return false end
    self:use(nil, location)
    return true
end

return LightningRodSkillHandler
