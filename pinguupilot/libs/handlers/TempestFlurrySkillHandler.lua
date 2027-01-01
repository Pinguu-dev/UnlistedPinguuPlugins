local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")

local TRAVEL_DIRECTION_DISTANCE = 25

local TempestFlurrySkillHandler = SkillHandler:extend()

TempestFlurrySkillHandler.shortName = "Tempest Flurry"
TempestFlurrySkillHandler.description = "Uses Tempest Flurry as an attack and/or as a travel skill towards the cursor."

TempestFlurrySkillHandler:setCanHandle(function(info)
    return info.id == "tempest_flurry"
end)

TempestFlurrySkillHandler.settings = {
    range = 30,
    canFly = false,
    useAsAttack = true,
    useAsTravelSkill = false,
    stuckTimer = 300,
}

function TempestFlurrySkillHandler:setup()
    self.lastUseType = "attack"
    self.lastLocation = Poe.Loc(0, 0)
    self.lastLocationChange = 0
end

function TempestFlurrySkillHandler:onPulse()
    local me = Poe.getLocalPlayer()
    if not me then return end
    local loc = me:getLocation()
    if loc:getDistanceXY(self.lastLocation) > 5 then
        self.lastLocation = loc
        self.lastLocationChange = Poe.now()
    end
end

function TempestFlurrySkillHandler:canUse(target)
    if not self.settings.useAsAttack then return false, "not using as attack" end
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function TempestFlurrySkillHandler:use(target, location)
    self.lastUseType = "attack"
    return self:super():use(target, location)
end

function TempestFlurrySkillHandler:updateTarget(target)
    if self.settings.useAsTravelSkill or not self.settings.useAsAttack then return end
    if target and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        self:super():updateTarget(target)
    else
        self:super():updateTarget(nil)
    end
end

function TempestFlurrySkillHandler:shouldPreventMovement(target)
    if self.settings.useAsTravelSkill then return false end
    if target == nil or not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false end
    return self:super():shouldPreventMovement(target)
end

function TempestFlurrySkillHandler:needsPathfinding()
    return self.settings.useAsTravelSkill
end

function TempestFlurrySkillHandler:travel(destination, locations, costs)
    if not self.settings.useAsTravelSkill then return false end
    if Poe.now() - self.lastLocationChange > self.settings.stuckTimer and self.lastExecuteTick > self.lastLocationChange then return false end
    local nextLoc = Travel.getNextLocation(destination, locations, true)
    if not nextLoc then return false end
    local pLoc = Poe.getLocalPlayer():getLocation()
    if pLoc:getDistanceXY(nextLoc) > TRAVEL_DIRECTION_DISTANCE then nextLoc = pLoc:towards(nextLoc, TRAVEL_DIRECTION_DISTANCE) end
    if self:isCurrentAction() then
        self:updateActionLocation(nil, nextLoc)
        return true
    end
    if self:baseCanUse(nil) then
        self.lastUseType = "travel"
        if not self:startAction(nil, nextLoc) then return false end
        self:onUse()
        return true
    end
    return false
end

function TempestFlurrySkillHandler:stopAttacking()
    if self.lastUseType == "attack" and self.thisActionInitiatedByThis then self:super():stopAttacking() end
end

function TempestFlurrySkillHandler:stopTravel()
    if self.settings.useAsTravelSkill and self:isCurrentAction() and self.lastUseType == "travel" and self.thisActionInitiatedByThis then
        self:stopAction()
    end
end

function TempestFlurrySkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

function TempestFlurrySkillHandler:getActionFlag()
    if self.lastUseType == "travel" then return 0x0400 end
    return self:super():getActionFlag()
end

return TempestFlurrySkillHandler
