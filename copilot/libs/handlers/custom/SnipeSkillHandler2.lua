local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity

local ACTION_SPEED_SOURCES = {
    { name = "action_speed_-%", kind = "reduction" },
    { name = "action_speed_+%_final_from_chill", kind = "signed" },
    { name = "action_speed_+%_final_from_temporal_chains", kind = "signed" },
}

local SnipeSkillHandler2 = SkillHandler:extend()

SnipeSkillHandler2.shortName = "Snipe (Perfect Timing v2)"
SnipeSkillHandler2.description = "Releases Snipe on the real perfect window: attack_duration_ms * channel_end_% - perfect window - release lead. Tracks attack speed and slows automatically. Release lead compensates latency."

SnipeSkillHandler2:setCanHandle(function(info)
    return info.id == "channelled_snipe"
end)

SnipeSkillHandler2.settings = {
    range = 80,
    releaseLeadMs = 120,
    fallbackOffset = 1.05,
    lockTargetWhileChanneling = true,
    compensateActionSpeed = true,
    overrideTargeting = false,
    cancelLostTarget = false,
    requireFreeze = false,
    minRarity = ERarity.White,
}

function SnipeSkillHandler2:setup()
    self.handleNextExecute = false
    self.handleThisExecute = false
    self.lockedTarget = nil
    self.lastTarget = nil
    self.lastTargetTick = -1
end

function SnipeSkillHandler2:onUse()
    self.handleNextExecute = true
    self:super():onUse()
end

function SnipeSkillHandler2:onSkillExecute()
    self.handleThisExecute = self.handleNextExecute
    self.handleNextExecute = false
    self:super():onSkillExecute()
end

function SnipeSkillHandler2:matches(mob)
    return mob:getRarity() >= self.settings.minRarity and (not self.settings.requireFreeze or mob:hasBuff("frozen"))
end

function SnipeSkillHandler2:adjustTarget(target)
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

function SnipeSkillHandler2:canUse(target)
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

function SnipeSkillHandler2:use(target, location)
    if self:isCurrentAction() then return end
    target = self:adjustTarget(target)
    self.lockedTarget = target
    self:super():use(target, location)
end

function SnipeSkillHandler2:getLockedTarget()
    local locked = self.lockedTarget
    if locked == nil or not locked:isAlive() or not locked:isTargetable() then return nil end
    return locked
end

function SnipeSkillHandler2:isChannelingSkill()
    return true
end

function SnipeSkillHandler2:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

function SnipeSkillHandler2:getActionSpeedMult()
    local speed = 1.0
    for _, src in ipairs(ACTION_SPEED_SOURCES) do
        local v = self:getPlayerStat(src.name)
        local factor
        if src.kind == "reduction" then
            factor = 1 - math.max(0, math.min(90, v)) / 100
        else
            factor = 1 + v / 100
        end
        speed = speed * math.max(0.1, factor)
    end
    return 1 / math.max(0.1, speed)
end

function SnipeSkillHandler2:getPerfectReleaseTarget()
    local attackTime = self:getStat("attack_duration_ms")
    local endPct = self:getStat("channel_end_duration_as_%_of_attack_time")
    local windowMs = self:getStat("virtual_perfect_strike_timing_window_ms")
    local mult = self.settings.compensateActionSpeed and self:getActionSpeedMult() or 1
    local channelEnd = attackTime * (endPct > 0 and endPct / 100 or self.settings.fallbackOffset) * mult
    windowMs = windowMs * mult
    return channelEnd - windowMs - self.settings.releaseLeadMs, channelEnd, windowMs, attackTime
end

function SnipeSkillHandler2:updateTarget(target)
    if not self.handleThisExecute or not self:isCurrentAction() then return end
    if self.settings.lockTargetWhileChanneling then
        target = self:getLockedTarget() or self:adjustTarget(target)
    else
        target = self:adjustTarget(target)
    end
    if target == nil then
        if self.settings.cancelLostTarget then
            self:stopAction()
            self.handleThisExecute = false
            self.lockedTarget = nil
        end
        return
    end
    if self:getChannelDurationMs() > self:getPerfectReleaseTarget() then
        self:releaseSkill()
        self.handleThisExecute = false
        self.lockedTarget = nil
        return
    end
    self:updateActionLocation(target, nil)
end

function SnipeSkillHandler2:shouldPreventMovement(target)
    return self:isCurrentAction() or (Poe.now() - self.lastUseTick) < 100
end

function SnipeSkillHandler2:debugText()
    local t, channelEnd, windowMs, attackTime = self:getPerfectReleaseTarget()
    return ("attack %.0f ms | channel end %.0f ms | window %.0f ms | release at %.0f ms | now %.0f ms"):format(attackTime, channelEnd, windowMs, t, self:isCurrentAction() and self:getChannelDurationMs() or 0)
end

return SnipeSkillHandler2
