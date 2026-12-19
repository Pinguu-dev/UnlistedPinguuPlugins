local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")

local H = SkillHandler:extend()

H.shortName = "[S] Bloodstalker"
H.description = "Marks Prey on an enemy between Clear range and Max range. Nobody may stand inside Clear range. Skips real stealth."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "bloodstalker"
end)

H.settings = {
    range = 8,
    maxRange = 100,
    canFly = false,
}

H.settingLabels = { range = "Clear range", maxRange = "Max range" }

function H:nearestPrey()
    return Poe.cached("prey", function()
        local best, bd = nil, math.huge
        for _, a in ipairs(S.targets(150)) do
            if a:isAlive() and a:hasBuff("bloodstalker_designated") then
                local d = a:getDistanceToPlayer()
                if d < bd then best, bd = a, d end
            end
        end
        return best
    end)
end

function H:markTarget()
    local clear, maxR = self.settings.range or 0, self.settings.maxRange or 0
    if maxR <= clear then return nil end
    local best, bd = nil, math.huge
    for _, a in ipairs(S.targets(maxR + 10)) do
        if a:isAlive() then
            local d = a:getDistanceToPlayer()
            if d > clear and d <= maxR and d < bd and self:isInRange(a, maxR, true, self.settings.canFly) then best, bd = a, d end
        end
    end
    return best
end

function H:canUse(target)
    local prey = self:nearestPrey()
    if (self.markTick or 0) > 0 and Poe.now() - self.markTick < 800 and not prey then return false, "marking" end
    if S.realStealth(self) then return false, "stealth" end
    local me = Poe.getLocalPlayer()
    if me and (self.settings.range or 0) > 0 and me:getCloseAttackableEnemyCount(self.settings.range) > 0 then return false, "too close" end
    if prey and (S.playerBuff("eclipse") or prey:getDistanceToPlayer() <= (self.settings.maxRange or 0)) then return false, "prey up" end
    if not self:markTarget() then return false, "no mark" end
    local ok, why = self:baseCanUse(nil)
    if not ok then return false, why end
    return true, nil
end

function H:use(target, location)
    self.markTick = Poe.now()
    self:useOnSelf()
end

function H:getActionFlag()
    return 0x0401
end

function H:debugText()
    local prey = self:nearestPrey()
    local stealth = S.realStealth(self) and "stealth" or (S.playerBuff("eclipse") and "eclipse" or "down")
    return ("Stealth %s | Shades %d/%d | Prey %s"):format(stealth, S.shades(self), S.shadeLimit(self), prey and math.floor(prey:getDistanceToPlayer()) or "none")
end

return H
