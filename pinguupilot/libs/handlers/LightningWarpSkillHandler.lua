local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local BALL_LIGHTNING_META_PATH = "Metadata/Projectiles/BallLightningPlayer"

local LightningWarpSkillHandler = SkillHandler:extend()

LightningWarpSkillHandler.shortName = "Lightning Warp"
LightningWarpSkillHandler.description = "Warps to cullable enemies (OptimalClear: the one with most enemies around) or onto Ball Lightning projectiles."

LightningWarpSkillHandler:setCanHandle(function(info)
    return info.id == "teleport_ball"
end)

LightningWarpSkillHandler.settings = {
    range = 80,
    explosionRadius = 40,
    targetMode = "OptimalClear",
    targetLightningBall = false,
}
LightningWarpSkillHandler.settingOptions = {
    targetMode = { "OptimalClear", "Target" },
}

function LightningWarpSkillHandler:findLightningBall(target, location)
    local targetLoc = location or (target and target:getLocation())
    if not targetLoc then return nil, nil end
    local bestLoc, bestHits = nil, 0
    for _, ball in ipairs(Poe.getActorsByMetaPath(BALL_LIGHTNING_META_PATH)) do
        if self:isInRange(ball, self.settings.range, true, true) then
            local hits = ball:getCloseAttackableEnemyCount(self.settings.explosionRadius)
            if self.settings.targetMode == "Target" then return ball:getLocation(), hits end
            if hits > bestHits then bestLoc, bestHits = ball:getLocation(), hits end
        end
    end
    return bestLoc, bestHits
end

function LightningWarpSkillHandler:getOptimalTargetUncached(target, location)
    if self.settings.targetMode == "Target" then
        if target and target:isCullable() and self:isInRange(target, self.settings.range, true, true) then return target, nil end
        if self.settings.targetLightningBall then
            local ball = self:findLightningBall(target, location)
            if ball then return nil, ball end
        end
        return nil, nil
    end
    local bestTarget, bestLocation, bestHits = nil, nil, 0
    for _, monster in ipairs(Poe.getPotentialCombatTargets(self.settings.range + 10)) do
        if monster:isCullable() and self:isInRange(monster, self.settings.range, true, true) then
            local hits = monster:getCloseAttackableEnemyCount(self.settings.explosionRadius)
            if hits > bestHits then bestTarget, bestLocation, bestHits = monster, nil, hits end
        end
    end
    if self.settings.targetLightningBall then
        local ball, hits = self:findLightningBall(target, location)
        if ball and (hits or 0) > bestHits then bestTarget, bestLocation = nil, ball end
    end
    return bestTarget, bestLocation
end

function LightningWarpSkillHandler:getOptimalTarget(target, location)
    local r = Poe.cached("lightning_warp:" .. tostring(self.item.uid), function()
        local t, l = self:getOptimalTargetUncached(target, location)
        return { t = t, l = l }
    end)
    return r.t, r.l
end

function LightningWarpSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local t, l = self:getOptimalTarget(target, nil)
    if t == nil and l == nil then return false, "no target" end
    return true, nil
end

function LightningWarpSkillHandler:use(target, location)
    local t, l = self:getOptimalTarget(target, location)
    self:super():use(t, l)
end

function LightningWarpSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return LightningWarpSkillHandler
