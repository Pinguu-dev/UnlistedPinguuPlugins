local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")

local RAYCAST_DISTANCE_LIMIT = 100
local TARGET_IGNORE_TIME = 3000

local PalmTravelSkillHandler = SkillHandler:extend()

PalmTravelSkillHandler.shortName = "Palm Travel"
PalmTravelSkillHandler.description = "For palm skills: travels by jumping onto monsters that lie along the way to the cursor."

PalmTravelSkillHandler:setCanHandle(function(info)
    return false
end)

PalmTravelSkillHandler.settings = {
    minRange = 30,
    maxRange = 65,
    canFly = false,
}

function PalmTravelSkillHandler:setup()
    self.lastActorId = nil
    self.lastTargetTimes = {}
end

function PalmTravelSkillHandler:canUse(target)
    return false, "palm travel handler is only used while travelling"
end

function PalmTravelSkillHandler:use(target, location)
end

function PalmTravelSkillHandler:needsPathfinding()
    return true
end

function PalmTravelSkillHandler:checkDirection(origin, direction, locations, costs)
    local cost = math.huge
    for i = 1, #locations do
        local start, finish = locations[i - 1] or origin, locations[i]
        local dist, optimal = Travel.pointSegment(direction, start, finish)
        if dist < RAYCAST_DISTANCE_LIMIT then
            local c = costs[i] + dist + optimal:getDistanceXY(finish)
            if c < cost and Poe.hasLineOfSight(optimal, direction, false) then cost = c end
        end
    end
    return cost
end

function PalmTravelSkillHandler:getBestLocationAlongPath(locations, costs)
    local now = Poe.now()
    local origin = Poe.getLocalPlayer():getLocation()
    local best, bestLoc, cost = nil, nil, (costs[1] or math.huge) + origin:getDistanceXY(locations[1] or origin)
    for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.maxRange + 5)) do
        if now - (self.lastTargetTimes[mob:getActorId()] or -math.huge) > TARGET_IGNORE_TIME then
            local mobLoc = mob:getLocation()
            local distance = origin:getDistanceXY(mobLoc)
            if distance >= self.settings.minRange and distance <= self.settings.maxRange and Poe.hasLineOfSight(origin, mobLoc, self.settings.canFly) then
                local c = self:checkDirection(origin, mobLoc, locations, costs)
                if c < cost then best, bestLoc, cost = mob, mobLoc, c end
            end
        end
    end
    return best, bestLoc, cost
end

function PalmTravelSkillHandler:onSkillExecute()
    local now = Poe.now()
    if self.lastActorId ~= nil then self.lastTargetTimes[self.lastActorId] = now end
    for id, t in pairs(self.lastTargetTimes) do
        if now - t > TARGET_IGNORE_TIME then self.lastTargetTimes[id] = nil end
    end
    self:super():onSkillExecute()
end

function PalmTravelSkillHandler:travel(destination, locations, costs)
    if not self:baseCanUse(nil) or self:isCurrentAction() then return false end
    if not locations or #locations == 0 then return false end
    local best = self:getBestLocationAlongPath(locations, costs)
    if best == nil then return false end
    self.lastActorId = best:getActorId()
    self:super():use(best, nil)
    return true
end

return PalmTravelSkillHandler
