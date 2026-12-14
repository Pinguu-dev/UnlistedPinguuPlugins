local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local HexblastSkillHandler = SkillHandler:extend()

HexblastSkillHandler.shortName = "Hexblast"
HexblastSkillHandler.description = "Blasts the cursed enemy (curse at least half expired) with the most enemies around it."

HexblastSkillHandler:setCanHandle(function(info)
    return info.id == "hexblast"
end)

HexblastSkillHandler.settings = {
    range = 60,
    radius = 20,
    curseBuffs = "curse, despair, enfeeble, temporal_chains, conductivity, flammability, frostbite, vulnerability, elemental_weakness",
}

function HexblastSkillHandler:setup()
    self.cursedBestTarget = nil
end

function HexblastSkillHandler:isCurse(name)
    name = tostring(name):lower()
    for part in self.settings.curseBuffs:lower():gmatch("[^,]+") do
        local token = part:match("^%s*(.-)%s*$")
        if token ~= "" and name:find(token, 1, true) then return true end
    end
    return false
end

function HexblastSkillHandler:onPulse()
    self.cursedBestTarget = nil
    local best, bestCount = nil, 0
    for _, actor in ipairs(Poe.getPotentialCombatTargets(self.settings.range)) do
        if self:isInRange(actor, self.settings.range, true, true) then
            local valid = false
            for _, b in ipairs(actor:getBuffs()) do
                local max = b:getTimeMax()
                if self:isCurse(b:getKey()) and max > 0 and max < 1e6 and b:getTimeLeft() <= max / 2 then
                    valid = true
                    break
                end
            end
            if valid then
                local count = actor:getCloseAttackableEnemyCount(self.settings.radius)
                if count > bestCount then best, bestCount = actor, count end
            end
        end
    end
    self.cursedBestTarget = best
end

function HexblastSkillHandler:canUse(target)
    if self.cursedBestTarget == nil then return false, "no valid target nearby" end
    return self:baseCanUse(self.cursedBestTarget)
end

function HexblastSkillHandler:use(target, location)
    self:super():use(self.cursedBestTarget, nil)
end

function HexblastSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range, true
end

return HexblastSkillHandler
