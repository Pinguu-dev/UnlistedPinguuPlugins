local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local AFTERIMAGE = "Metadata/Effects/Spells/maneuver_mechanics/AfterImage/IntFourBAfterImage"
local DEFAULT_COUNT, DEFAULT_INTERVAL_MS = 16, 250
local HISTORY_MARGIN_MS = 1000
local EPSILON = 0.001

local H = SkillHandler:extend()

H.shortName = "[S] Temporal Rift"
H.description = "Jumps back to the oldest afterimage when Life, Energy Shield or Mana is low and you stand in danger. The landing spot has to be safe and far enough away, and the rewind may not cost Life."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "temporal_rift"
end)

H.settings = {
    useAsDodge = true,
    hpThreshold = 50,
    esThreshold = 40,
    useEsThreshold = true,
    manaThreshold = 20,
    useManaThreshold = false,
    requireDanger = true,
    avoidDanger = true,
    minGain = 15,
    requireLifeGain = true,
    minLifeGain = 0,
    requireManaGain = false,
    minManaGain = 0,
}

H.settingLabels = {
    useAsDodge = "Use as a dodge",
    hpThreshold = "At or below this Life %",
    esThreshold = "At or below this Energy Shield %",
    useEsThreshold = "Also on low Energy Shield",
    manaThreshold = "At or below this Mana %",
    useManaThreshold = "Also on low Mana",
    requireDanger = "Only while standing in danger",
    avoidDanger = "Never land in danger",
    minGain = "Landing spot at least this far away",
    requireLifeGain = "Never lose Life by the rewind",
    minLifeGain = "Extra Life % the rewind must bring",
    requireManaGain = "Never lose Mana by the rewind (with low Mana on)",
    minManaGain = "Extra Mana % the rewind must bring",
}

function H:setup()
    self._samples = {}
end

function H:windowMs()
    local count, interval = self:getStat("temporal_rift_maximum_snapshots"), self:getStat("temporal_rift_snapshot_interval")
    if count <= 0 then count = DEFAULT_COUNT end
    if interval <= 0 then interval = DEFAULT_INTERVAL_MS end
    return count * interval
end

function H:onPulse()
    local me = Poe.getLocalPlayer()
    if not me then return end
    local now, samples = Poe.now(), self._samples
    samples[#samples + 1] = { at = now, hp = me:getHpPercentage(), mp = me:getMpPercentage() }
    local cutoff, old = now - self:windowMs() - HISTORY_MARGIN_MS, 0
    while samples[old + 1].at < cutoff do old += 1 end
    if old > 0 then
        local n = #samples
        table.move(samples, old + 1, n, 1)
        for i = n - old + 1, n do samples[i] = nil end
    end
end

function H:rewind()
    local samples, window = self._samples, self:windowMs()
    if #samples < 2 or Poe.now() - samples[1].at < window * 0.75 then return nil end
    local wanted = Poe.now() - window
    local best, delta = nil, math.huge
    for _, s in ipairs(samples) do
        local d = math.abs(s.at - wanted)
        if d < delta then best, delta = s, d end
    end
    return best
end

function H:getDestination()
    local oldest = nil
    for _, actor in ipairs(Poe.getActorsByMetaPath(AFTERIMAGE)) do
        if actor.e:is_valid() == true and (not oldest or actor:getActorId() < oldest:getActorId()) then oldest = actor end
    end
    return oldest and oldest:getLocation() or nil
end

function H:checkDodge()
    local me, st = Poe.getLocalPlayer(), self.settings
    if not me then return false, "no player" end
    local hp, mp = me:getHpPercentage(), me:getMpPercentage()
    local low = hp <= st.hpThreshold or st.useEsThreshold and me:getEsPercentage() <= st.esThreshold or st.useManaThreshold and mp <= st.manaThreshold
    if not low then return false, "life, energy shield and mana above the limits" end
    local here = me:getLocation()
    if st.requireDanger and not Poe.isInDanger(here) then return false, "not in danger" end
    local destination = self:getDestination()
    if not destination then return false, "no afterimage" end
    if st.avoidDanger and Poe.isInDanger(destination) then return false, "landing spot in danger" end
    if here:getDistanceXY(destination) < st.minGain then return false, "landing spot too close" end
    local past = self:rewind()
    if not past then return true, nil end
    if st.requireLifeGain and past.hp - hp < st.minLifeGain - EPSILON then return false, ("rewind would lose life (%.0f%% -> %.0f%%)"):format(hp, past.hp) end
    if st.useManaThreshold and st.requireManaGain and past.mp - mp < st.minManaGain - EPSILON then return false, ("rewind would lose mana (%.0f%% -> %.0f%%)"):format(mp, past.mp) end
    return true, nil
end

function H:canUse(target)
    if not self.settings.useAsDodge then return false, "dodge disabled" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    return self:checkDodge()
end

function H:calculateAnimationDuration()
    return math.max(1, SkillHandler.calculateAnimationDuration(self))
end

function H:use(target, location)
    local me = Poe.getLocalPlayer()
    if not me then return end
    if self.runner.cast(self, "self", nil, nil) or self.runner.cast(self, nil, me:getLocation(), nil) then self:onUse() end
end

function H:debugText()
    local past = self:rewind()
    return past and ("Rewind to %.0f%% Life, %.0f%% Mana"):format(past.hp, past.mp) or "Rewind history is filling"
end

return H
