local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")

local RampageSkillHandler = SkillHandler:extend()

RampageSkillHandler.shortName = "Rampage"
RampageSkillHandler.description = "Uses Rampage as a travel skill towards the cursor (and/or as an attack) when you have enough rage."

RampageSkillHandler:setCanHandle(function(info)
    return info.id == "bear_rampage"
end)

RampageSkillHandler.settings = {
    startRage = 0,
    range = 30,
    canFly = false,
    useAsAttack = false,
    useAsTravelSkill = true,
    travelAroundMobs = true,
    travelAroundMobsRadius = 20,
    useTravelDistanceCheck = true,
    minTravelDistance = 80,
    minTravelDistanceAuto = true,
}

function RampageSkillHandler:setup()
    self.lastUseType = "attack"
end

function RampageSkillHandler:canUse(target)
    if not self.settings.useAsAttack then return false, "not using as attack" end
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    if self:getRage() < self.settings.startRage and not self:isCurrentAction() then return false, "not enough rage" end
    return true, nil
end

function RampageSkillHandler:use(target, location)
    self.lastUseType = "attack"
    return self:super():use(target, location)
end

function RampageSkillHandler:updateTarget(target)
    if self.settings.useAsTravelSkill or not self.settings.useAsAttack then return end
    if target and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        self:super():updateTarget(target)
    else
        self:super():updateTarget(nil)
    end
end

function RampageSkillHandler:shouldPreventMovement(target)
    if self.settings.useAsTravelSkill then return false end
    if target == nil or not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false end
    return self:super():shouldPreventMovement(target)
end

function RampageSkillHandler:needsPathfinding()
    return self.settings.useAsTravelSkill
end

function RampageSkillHandler:getInitialDistance()
    local duration = (2500 - self:getStat("attack_duration_ms")) / 1000
    local speed = self:getStat("bear_rampage_movement_speed") * (1 + self:getPlayerStat("movement_speed_+%") / 10000)
    return duration * speed
end

function RampageSkillHandler:enemiesAround()
    local me = Poe.getLocalPlayer()
    return me and me:getCloseAttackableEnemyCount(self.settings.travelAroundMobsRadius) or 0
end

function RampageSkillHandler:shouldStartTravel(destination)
    if self:getRage() < self.settings.startRage then return false end
    if self.settings.travelAroundMobs and self:enemiesAround() > 0 then return true end
    if self.settings.useTravelDistanceCheck then
        local min = self.settings.minTravelDistanceAuto and self:getInitialDistance() or self.settings.minTravelDistance
        if Poe.getLocalPlayer():getLocation():getDistanceXY(destination) >= min then return true end
    end
    return not self.settings.travelAroundMobs and not self.settings.useTravelDistanceCheck
end

function RampageSkillHandler:travel(destination, locations, costs)
    if not self.settings.useAsTravelSkill then return false end
    local pLoc = Poe.getLocalPlayer():getLocation()
    if self:isCurrentAction() then
        local nextLoc = Travel.getNextLocation(destination, locations, true)
        if not nextLoc then return false end
        if pLoc:getDistanceXY(nextLoc) < 20 then nextLoc = pLoc:towards(nextLoc, 20) end
        self:updateActionLocation(nil, nextLoc)
        return true
    end
    if not self:shouldStartTravel(destination) then return false end
    local nextLoc = Travel.getNextLocation(destination, locations, true)
    if not nextLoc then return false end
    if self:baseCanUse(nil) then
        self.lastUseType = "travel"
        if not self:startAction(nil, nextLoc) then return false end
        self:onUse()
        return true
    end
    return false
end

function RampageSkillHandler:stopAttacking()
    if self.lastUseType == "attack" and self.thisActionInitiatedByThis then self:super():stopAttacking() end
end

function RampageSkillHandler:stopTravel()
    if self.settings.useAsTravelSkill and self:isCurrentAction() and self.lastUseType == "travel" and self.thisActionInitiatedByThis
        and (not self.settings.travelAroundMobs or self:enemiesAround() == 0) then
        self:stopAction()
    end
end

function RampageSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

return RampageSkillHandler
