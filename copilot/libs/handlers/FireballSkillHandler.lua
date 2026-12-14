local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local FROST_WALL_PATH = "Metadata/MiscellaneousObjects/FrostWall/FrostWall"

local FireballSkillHandler = SkillHandler:extend()

FireballSkillHandler.shortName = "Fireball"
FireballSkillHandler.description = "Fireball with clear-optimised targeting; can aim at Frost Walls near the target."

FireballSkillHandler:setCanHandle(function(info)
    return info.id == "greater_fireball"
end)

FireballSkillHandler.settings = {
    range = 80,
    explosionRadius = 17,
    targetMode = "OptimalClear",
    targetFrostWall = false,
    frostWallExplosionRadius = 30,
}
FireballSkillHandler.settingOptions = {
    targetMode = { "OptimalClear", "Target" },
}

function FireballSkillHandler:countExplosionHits(center, radius)
    local hits = 0
    for _, m in ipairs(Poe.getPotentialCombatTargets(self.settings.range + radius)) do
        if center:getDistanceXY(m:getLocation()) <= radius then hits = hits + 1 end
    end
    return hits
end

function FireballSkillHandler:findFrostWallTarget(target, location)
    local walls = Poe.getActorsByMetaPath(FROST_WALL_PATH)
    if #walls == 0 then return nil, nil end
    local targetLoc = location or (target and target:getLocation())
    if not targetLoc then return nil, nil end
    if self.settings.targetMode == "Target" then
        local bestWall, bestDist, hits = nil, self.settings.frostWallExplosionRadius, nil
        for _, wall in ipairs(walls) do
            local wallLoc = wall:getLocation()
            if self:isInRange(wallLoc, self.settings.range, true, false) then
                local d = wallLoc:getDistanceXY(targetLoc)
                if d <= bestDist then
                    hits = self:countExplosionHits(wallLoc, self.settings.frostWallExplosionRadius)
                    bestWall, bestDist = wallLoc, d
                end
            end
        end
        return bestWall, hits
    end
    local bestWall, bestHits = nil, 0
    for _, wall in ipairs(walls) do
        local wallLoc = wall:getLocation()
        if self:isInRange(wallLoc, self.settings.range, true, false) then
            local hits = self:countExplosionHits(wallLoc, self.settings.frostWallExplosionRadius)
            if hits > bestHits then bestWall, bestHits = wallLoc, hits end
        end
    end
    return bestWall, bestHits
end

function FireballSkillHandler:getOptimalTarget(target, location)
    if self.settings.targetMode == "Target" then
        if self.settings.targetFrostWall then
            local wallLoc = self:findFrostWallTarget(target, location)
            if wallLoc then return nil, wallLoc end
        end
        if target and self:isInRange(target, self.settings.range, true, true) then return target, nil end
        return nil, nil
    end
    local best, bestLoc, bestHits = nil, nil, 0
    for _, m in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
        if self:isInRange(m, self.settings.range, true, true) then
            local hits = self:countExplosionHits(m:getLocation(), self.settings.explosionRadius)
            if hits > bestHits then best, bestLoc, bestHits = m, nil, hits end
        end
    end
    if self.settings.targetFrostWall then
        local wallLoc, wallHits = self:findFrostWallTarget(target, location)
        if wallLoc and (wallHits or 0) > bestHits then best, bestLoc = nil, wallLoc end
    end
    return best, bestLoc
end

function FireballSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local t, l = self:getOptimalTarget(target, nil)
    if t == nil and l == nil then return false, "no target" end
    return true, nil
end

function FireballSkillHandler:use(target, location)
    local t, l = self:getOptimalTarget(target, location)
    self:super():use(t, l)
end

function FireballSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return FireballSkillHandler
