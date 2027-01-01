local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")

local RakeSkillHandler = SkillHandler:extend()

RakeSkillHandler.shortName = "Rake"
RakeSkillHandler.description = "Uses Rake as an attack and/or as a travel skill towards the cursor. Opens an animation-cancel window for Parry."

RakeSkillHandler:setCanHandle(function(info)
    return info.id == "rake"
end)

RakeSkillHandler.settings = {
    range = 50,
    canFly = false,
    useAsAttack = true,
    useAsTravelSkill = false,
    stuckTimer = 300,
    animationCancelFraction = 0.30,
}

RakeSkillHandler.AnimationCancelWindowStart = 0
RakeSkillHandler.AnimationCancelWindowEnd = 0

function RakeSkillHandler:setup()
    self.lastUseType = "attack"
    self.lastLocation = Poe.Loc(0, 0)
    self.lastLocationChange = 0
end

function RakeSkillHandler:onPulse()
    local me = Poe.getLocalPlayer()
    if not me then return end
    local loc = me:getLocation()
    if loc:getDistanceXY(self.lastLocation) > 5 then
        self.lastLocation = loc
        self.lastLocationChange = Poe.now()
    end
end

function RakeSkillHandler:canUse(target)
    if not self.settings.useAsAttack then return false, "not using as attack" end
    if target == nil then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function RakeSkillHandler:use(target, location)
    self.lastUseType = "attack"
    return self:super():use(target, location)
end

function RakeSkillHandler:onSkillExecute()
    self:super():onSkillExecute()
    local animation = self:calculateAnimationDuration()
    local now = Poe.now()
    RakeSkillHandler.AnimationCancelWindowStart = math.max(RakeSkillHandler.AnimationCancelWindowStart, now + self.settings.animationCancelFraction * animation)
    RakeSkillHandler.AnimationCancelWindowEnd = math.max(RakeSkillHandler.AnimationCancelWindowEnd, now + animation)
end

function RakeSkillHandler:updateTarget(target)
    if self.settings.useAsTravelSkill or not self.settings.useAsAttack then return end
    if target and self:isInRange(target, self.settings.range, true, self.settings.canFly) then
        self:super():updateTarget(target)
    else
        self:super():updateTarget(nil)
    end
end

function RakeSkillHandler:shouldPreventMovement(target)
    if self.settings.useAsTravelSkill then return false end
    if target == nil or not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false end
    return self:super():shouldPreventMovement(target)
end

function RakeSkillHandler:needsPathfinding()
    return self.settings.useAsTravelSkill
end

function RakeSkillHandler:travel(destination, locations, costs)
    if not self.settings.useAsTravelSkill then return false end
    local now = Poe.now()
    if now - self.lastLocationChange > self.settings.stuckTimer and self.lastExecuteTick > self.lastLocationChange then return false end
    local nextLoc = Travel.getNextLocation(destination, locations, false)
    if not nextLoc then return false end
    local pLoc = Poe.getLocalPlayer():getLocation()
    if pLoc:getDistanceXY(nextLoc) > 50 then nextLoc = pLoc:towards(nextLoc, 50) end
    if self:isCurrentAction() then
        self:updateActionLocation(nil, nextLoc)
        return true
    end
    if self:baseCanUse(nil) then
        if not self:startAction(nil, nextLoc) then return false end
        self:onUse()
        self.lastUseType = "travel"
        return true
    end
    return false
end

function RakeSkillHandler:stopAttacking()
    if self.lastUseType == "attack" and self.thisActionInitiatedByThis then self:super():stopAttacking() end
end

function RakeSkillHandler:stopTravel()
    if self.settings.useAsTravelSkill and self:isCurrentAction() and self.lastUseType == "travel" and self.thisActionInitiatedByThis then
        self:stopAction()
    end
end

function RakeSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

function RakeSkillHandler:getActionFlag()
    return 0x0400
end

return RakeSkillHandler
