local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local SnipeSkillHandler = SkillHandler:extend()

SnipeSkillHandler.shortName = "Snipe"
SnipeSkillHandler.description = "Channels Snipe and releases it at the perfect timing. Can pick its own target (rare/unique first, optionally only frozen)."

SnipeSkillHandler:setCanHandle(function(info)
    return info.id == "snipe"
end)

SnipeSkillHandler.settings = {
    range = 80,
    perfectAnimationOffset = 1.05,
    overrideTargeting = false,
    cancelLostTarget = false,
    requireFreeze = false,
    minRarity = ERarity.White,
}

function SnipeSkillHandler:setup()
    self.handleNextExecute = false
    self.handleThisExecute = false
    self.lastTarget = nil
    self.lastTargetTick = -1
end

function SnipeSkillHandler:onUse()
    self.handleNextExecute = true
    self:super():onUse()
end

function SnipeSkillHandler:onSkillExecute()
    self.handleThisExecute = self.handleNextExecute
    self.handleNextExecute = false
    self:super():onSkillExecute()
end

function SnipeSkillHandler:matches(mob)
    return mob:getRarity() >= self.settings.minRarity and (not self.settings.requireFreeze or mob:hasBuff("frozen"))
end

function SnipeSkillHandler:adjustTarget(target)
    if not self.settings.overrideTargeting then return target end
    local now = Poe.now()
    if now == self.lastTargetTick then return self.lastTarget end
    self.lastTargetTick = now
    if target ~= nil and self:matches(target) then
        self.lastTarget = target
        return target
    end
    local last = self.lastTarget
    if last ~= nil and last:isCurrentlyLiveObject() and self:isInRange(last, self.settings.range, true, true)
        and (not self.settings.requireFreeze or last:hasBuff("frozen")) then
        return last
    end
    local best, bestRarity, bestDistance = nil, ERarity.White, math.huge
    for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
        if mob:isCurrentlyLiveObject() and self:matches(mob) and self:isInRange(mob, self.settings.range, true, true) then
            local rarity = mob:getRarity()
            local adj = rarity >= ERarity.Rare and rarity or ERarity.White
            local distance = mob:getDistanceToPlayer()
            if adj > bestRarity or (adj == bestRarity and distance < bestDistance) then
                best, bestRarity, bestDistance = mob, adj, distance
            end
        end
    end
    self.lastTarget = best
    return best
end

function SnipeSkillHandler:canUse(target)
    target = self:adjustTarget(target)
    if target == nil then return false, "no target" end
    if not self.settings.overrideTargeting then
        if target:getRarity() < self.settings.minRarity then return false, "target rarity too low" end
        if self.settings.requireFreeze and not target:hasBuff("frozen") then return false, "target not frozen" end
    end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, true) then return false, "target out of range" end
    return true, nil
end

function SnipeSkillHandler:use(target, location)
    target = self:adjustTarget(target)
    if not self:isCurrentAction() then self:super():use(target, location) end
end

function SnipeSkillHandler:isChannelingSkill()
    return true
end

function SnipeSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function SnipeSkillHandler:getPerfectTiming()
    return self:getStat("attack_duration_ms") * self.settings.perfectAnimationOffset / (1 + self:getPlayerStat("virtual_action_speed_+%") / 100)
end

function SnipeSkillHandler:updateTarget(target)
    if not self.handleThisExecute or not self:isCurrentAction() then return end
    target = self:adjustTarget(target)
    if self.settings.cancelLostTarget and target == nil then
        self:stopAction()
        return
    end
    if self:getChannelDurationMs() > self:getPerfectTiming() then
        self:releaseSkill()
        self.handleThisExecute = false
        return
    end
    if target ~= nil then self:updateActionLocation(target, nil) end
end

function SnipeSkillHandler:shouldPreventMovement(target)
    return self:isCurrentAction() or (Poe.now() - self.lastUseTick) < 100
end

return SnipeSkillHandler
