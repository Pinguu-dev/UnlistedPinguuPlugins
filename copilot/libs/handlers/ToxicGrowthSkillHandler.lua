local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local GAS_CLOUD_AO = "Metadata/Effects/Spells/crossbow_toxic_grenade/toxic_cloud.ao"

local ToxicGrowthSkillHandler = SkillHandler:extend()

ToxicGrowthSkillHandler.shortName = "Toxic Growth"
ToxicGrowthSkillHandler.description = "Toxic Growth with gas-cloud targeting. OptimalClear: the cloud that hits the most enemies. Target: the cloud closest to the target. Put it before Gas Arrow."

ToxicGrowthSkillHandler:setCanHandle(function(info)
    return info.id == "poisonbloom_arrow"
end)

ToxicGrowthSkillHandler.settings = {
    range = 80,
    targetMode = "OptimalClear",
    targetGasCloud = false,
    gasCloudRadius = 20,
}
ToxicGrowthSkillHandler.settingOptions = {
    targetMode = { "OptimalClear", "Target" },
}

function ToxicGrowthSkillHandler:countExplosionHits(center, radius)
    local hits = 0
    for _, monster in ipairs(Poe.getPotentialCombatTargets(self.settings.range + radius)) do
        if center:getDistanceXY(monster:getLocation()) <= radius + monster:getObjectSize() then hits = hits + 1 end
    end
    return hits
end

function ToxicGrowthSkillHandler:getOptimalTarget(target, location)
    return Poe.cached("toxic_growth:" .. tostring(self.item.uid) .. ":" .. tostring(location ~= nil), function()
        return self:getOptimalTargetUncached(target, location)
    end)
end

function ToxicGrowthSkillHandler:getOptimalTargetUncached(target, location)
    local targetLoc = location or (target and target:getLocation())
    if not self.settings.targetGasCloud then
        if targetLoc ~= nil and self:isInRange(targetLoc, self.settings.range, true, true) then return targetLoc end
        return nil
    end
    if self.settings.targetMode == "Target" then
        if targetLoc == nil then return nil end
        local best, bestDistance = nil, self.settings.gasCloudRadius + (target and target:getObjectSize() or 0)
        for _, cloud in ipairs(Poe.getActorsByAnimatedMetaPath(GAS_CLOUD_AO)) do
            local loc = cloud:getLocation()
            if self:isInRange(loc, self.settings.range, true, false) then
                local dist = loc:getDistanceXY(targetLoc)
                if dist <= bestDistance then best, bestDistance = loc, dist end
            end
        end
        return best
    end
    local best, bestHits = nil, 0
    for _, cloud in ipairs(Poe.getActorsByAnimatedMetaPath(GAS_CLOUD_AO)) do
        local loc = cloud:getLocation()
        if self:isInRange(loc, self.settings.range, true, false) then
            local hits = self:countExplosionHits(loc, self.settings.gasCloudRadius)
            if hits > bestHits then best, bestHits = loc, hits end
        end
    end
    return best
end

function ToxicGrowthSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:getOptimalTarget(target, nil) == nil then return false, "no target" end
    return true, nil
end

function ToxicGrowthSkillHandler:use(target, location)
    local loc = self:getOptimalTarget(target, location)
    if loc == nil then return end
    self:super():use(nil, loc)
end

function ToxicGrowthSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return ToxicGrowthSkillHandler
