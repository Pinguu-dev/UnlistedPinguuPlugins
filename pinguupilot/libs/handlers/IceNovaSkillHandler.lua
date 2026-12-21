local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local FROSTBOLT_PATH = "Metadata/Projectiles/GreaterFrostbolt"

local IceNovaSkillHandler = SkillHandler:extend()

IceNovaSkillHandler.shortName = "Ice Nova"
IceNovaSkillHandler.description = "AoE: casts when the target is inside the nova. FrostboltCombo: casts on a flying Frostbolt (give Ice Nova a higher priority than Frostbolt)."

IceNovaSkillHandler:setCanHandle(function(info)
    return info.id == "ice_nova"
end)

IceNovaSkillHandler.settings = {
    range = 80,
    radius = 25,
    radiusAuto = true,
    radiusAutoMinus = 0,
    skillMode = "FrostboltCombo",
    frostboltMode = "OptimalClear",
}
IceNovaSkillHandler.settingOptions = {
    skillMode = { "AoE", "FrostboltCombo" },
    frostboltMode = { "OptimalClear", "TargetOnly" },
}

function IceNovaSkillHandler:onPulse()
    if self.settings.radiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.radius = r - self.settings.radiusAutoMinus end
    end
end

function IceNovaSkillHandler:getFrostbolts()
    local me = Poe.getLocalPlayer()
    if not me then return {} end
    local pLoc = me:getLocation()
    local out = {}
    for _, bolt in ipairs(Poe.getActorsByMetaPath(FROSTBOLT_PATH)) do
        if bolt:isMoving() and bolt:getLocation():getDistanceXY(pLoc) <= self.settings.range then out[#out + 1] = bolt end
    end
    return out
end

function IceNovaSkillHandler:getTargetableFrostbolt(target, location)
    location = location or (target and target:getLocation())
    if location == nil then return nil end
    if self.settings.frostboltMode == "OptimalClear" then
        local best, bestCount = nil, 0
        for _, bolt in ipairs(self:getFrostbolts()) do
            local n = bolt:getCloseAttackableEnemyCount(self.settings.radius)
            if n > bestCount then best, bestCount = bolt, n end
        end
        return best
    end
    for _, bolt in ipairs(self:getFrostbolts()) do
        if location:getDistanceXY(bolt:getLocation()) < self.settings.radius and bolt:hasLineOfSightTo(location, false) then return bolt end
    end
    return nil
end

function IceNovaSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self.settings.skillMode == "AoE" then
        if target == nil then return false, "no target" end
        if not self:isInRange(target, self.settings.radius, true, true) then return false, "target out of range" end
    else
        if self:getTargetableFrostbolt(target) == nil then return false, "no targetable Frostbolts" end
    end
    return true, nil
end

function IceNovaSkillHandler:use(target, location)
    if self.settings.skillMode == "AoE" then return self:super():use(nil, nil) end
    if self.settings.frostboltMode == "OptimalClear" then
        local bolt = self:getTargetableFrostbolt(target)
        if bolt then self:super():use(bolt, nil) end
        return
    end
    self:super():use(target, location)
end

function IceNovaSkillHandler:getCurrentMaxSkillDistance()
    if self.settings.skillMode == "AoE" then return self.settings.radius or 0, true end
    return self.settings.range or 0, true
end

return IceNovaSkillHandler
