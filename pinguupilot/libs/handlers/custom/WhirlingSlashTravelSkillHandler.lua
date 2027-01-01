local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")

local TRAVEL_DIRECTION_DISTANCE = 25

local WhirlingSlashTravelSkillHandler = SkillHandler:extend()

WhirlingSlashTravelSkillHandler.shortName = "Whirling Slash Travel"
WhirlingSlashTravelSkillHandler.description = "Spins with Whirling Slash towards the cursor instead of walking. Movement only, it does not attack."

WhirlingSlashTravelSkillHandler:setCanHandle(function(info)
    return false
end)

WhirlingSlashTravelSkillHandler.settings = {
    stuckTimer = 300,
}

function WhirlingSlashTravelSkillHandler:setup()
    self.lastLocation = Poe.Loc(0, 0)
    self.lastLocationChange = 0
end

function WhirlingSlashTravelSkillHandler:onPulse()
    local me = Poe.getLocalPlayer()
    if not me then return end
    local loc = me:getLocation()
    if loc:getDistanceXY(self.lastLocation) > 5 then
        self.lastLocation = loc
        self.lastLocationChange = Poe.now()
    end
end

function WhirlingSlashTravelSkillHandler:canUse(target)
    return false, "movement handler only"
end

function WhirlingSlashTravelSkillHandler:use(target, location)
end

function WhirlingSlashTravelSkillHandler:needsPathfinding()
    return true
end

function WhirlingSlashTravelSkillHandler:travel(destination, locations, costs)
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
        if not self:startAction(nil, nextLoc) then return false end
        self:onUse()
        return true
    end
    return false
end

function WhirlingSlashTravelSkillHandler:stopTravel()
    if self:isCurrentAction() and self.thisActionInitiatedByThis then self:stopAction() end
end

function WhirlingSlashTravelSkillHandler:getActionFlag()
    return 0x0400
end

return WhirlingSlashTravelSkillHandler
