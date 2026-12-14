local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local DetonateDeadSkillHandler = SkillHandler:extend()

DetonateDeadSkillHandler.shortName = "Detonate Dead"
DetonateDeadSkillHandler.description = "Detonates the corpse that hits the most (OptimalClear), the first that hits anything (FastClear) or one near the target (Target). Uses its own targeting."

DetonateDeadSkillHandler:setCanHandle(function(info)
    return info.id == "detonate_dead"
end)

DetonateDeadSkillHandler.settings = {
    range = 80,
    corpseRadius = 25,
    corpseRadiusAuto = true,
    targetMode = "OptimalClear",
    preferCorpsesOverMinions = true,
    onlyContagionCorpses = false,
}
DetonateDeadSkillHandler.settingOptions = {
    targetMode = { "OptimalClear", "FastClear", "Target" },
}

function DetonateDeadSkillHandler:onPulse()
    if self.settings.corpseRadiusAuto then
        local r = self:getStat("active_skill_area_of_effect_radius")
        if r > 0 then self.settings.corpseRadius = r end
    end
end

function DetonateDeadSkillHandler:getCorpses()
    local out = {}
    local me = Poe.getLocalPlayer()
    if not me then return out end
    local pLoc = me:getLocation()
    for _, corpse in ipairs(Poe.getUseableCorpses(self.settings.range)) do
        if corpse:hasLineOfSightTo(pLoc, true) and (not self.settings.onlyContagionCorpses or corpse:hasBuff("contagion")) then
            out[#out + 1] = corpse
        end
    end
    return out
end

function DetonateDeadSkillHandler:isPreferredCorpse(corpse)
    if self.settings.preferCorpsesOverMinions then return corpse:isHostile() end
    return true
end

function DetonateDeadSkillHandler:pickCorpse(target, location)
    local me = Poe.getLocalPlayer()
    location = location or (target and target:getLocation()) or (me and me:getLocation())
    local radius = self.settings.corpseRadius
    local monsters = Poe.getPotentialCombatTargets(self.settings.range + radius)
    if self.settings.targetMode == "FastClear" then
        local unpreferred = nil
        for _, corpse in ipairs(self:getCorpses()) do
            for _, m in ipairs(monsters) do
                if corpse:getLocation():getDistanceXY(m:getLocation()) <= radius then
                    if self:isPreferredCorpse(corpse) then return corpse end
                    unpreferred = unpreferred or corpse
                end
            end
        end
        return unpreferred
    elseif self.settings.targetMode == "OptimalClear" then
        local best, bestDamage, bestPreferred = nil, 0, false
        for _, corpse in ipairs(self:getCorpses()) do
            local hits = 0
            for _, m in ipairs(monsters) do
                if corpse:getLocation():getDistanceXY(m:getLocation()) <= radius then hits = hits + 1 end
            end
            local damage = hits * corpse:getMaxHp()
            local preferred = self:isPreferredCorpse(corpse)
            if damage > bestDamage or (preferred and not bestPreferred and damage > 0) then
                best, bestDamage, bestPreferred = corpse, damage, preferred
            end
        end
        return best
    else
        local unpreferred = nil
        for _, corpse in ipairs(self:getCorpses()) do
            if location and location:getDistanceXY(corpse:getLocation()) <= radius then
                if self:isPreferredCorpse(corpse) then return corpse end
                unpreferred = unpreferred or corpse
            end
        end
        return unpreferred
    end
end

function DetonateDeadSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if self:pickCorpse(target, nil) == nil then return false, "no corpse worth detonating" end
    return true, nil
end

function DetonateDeadSkillHandler:use(target, location)
    local corpse = self:pickCorpse(target, location)
    if corpse then self:super():use(corpse, nil) end
end

function DetonateDeadSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return DetonateDeadSkillHandler
