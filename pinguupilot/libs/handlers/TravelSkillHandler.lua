local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")
local Blink = require("blink")
local BlinkSkillHandler = require("handlers.BlinkSkillHandler")

local RAYCAST_DISTANCE_LIMIT = 100

local TravelSkillHandler = SkillHandler:extend()

TravelSkillHandler.castsBlink = true

TravelSkillHandler.shortName = "Travel"
TravelSkillHandler.description = "Movement skill towards the cursor while the travel key is held. With pathfinding it picks the landing spot that saves the most walking."

TravelSkillHandler:setCanHandle(function(info)
    return false
end)

TravelSkillHandler.settings = {
    usePathfinding = true,
    onPathOnly = false,
    maxRange = 70,
    minRange = 30,
    minGain = 10,
    canBeShorter = true,
    notNearEnemies = false,
    notNearEnemiesRange = 0,
    canFly = false,
}

function TravelSkillHandler:canUse(target)
    return false, "travel handler is only used while travelling"
end

function TravelSkillHandler:use(target, location)
end

function TravelSkillHandler:needsPathfinding()
    return true
end

function TravelSkillHandler:isObstructed(destination)
    local pLoc = Poe.getLocalPlayer():getLocation()
    return not Poe.hasLineOfSight(pLoc, destination, self.settings.canFly)
end

function TravelSkillHandler:getTravelPosition(destination)
    local pLoc = Poe.getLocalPlayer():getLocation()
    local distance = pLoc:getDistanceXY(destination)
    local travelDistance
    if self.settings.canBeShorter and distance > self.settings.minRange then
        travelDistance = math.min(distance, self.settings.maxRange)
    elseif distance >= self.settings.maxRange then
        travelDistance = self.settings.maxRange
    else
        return nil
    end
    local loc = pLoc:towards(destination, travelDistance)
    return Poe.Loc(math.floor(loc.X), math.floor(loc.Y))
end

function TravelSkillHandler:checkDirection(origin, direction, locations, costs, minRange)
    local blocked, hit = Poe.raycast(origin, direction, self.settings.canFly)
    local loc = (blocked and hit) or direction
    if not self.settings.canFly and self:isObstructed(loc) then return nil, math.huge end
    local best, cost = nil, math.huge
    for i, l in ipairs(locations) do
        local dist, optimal
        if not self.settings.canBeShorter then
            dist, optimal = loc:getDistanceXY(l), loc
        else
            dist, optimal = Travel.pointSegment(l, origin, loc)
            if origin:getDistanceXY(optimal) < minRange then
                optimal = origin:towards(optimal, minRange)
                dist = optimal:getDistanceXY(l)
            end
        end
        if dist <= RAYCAST_DISTANCE_LIMIT or i == 1 then
            local c = costs[i] + dist
            if c < cost and Poe.hasLineOfSight(optimal, l, false) then best, cost = optimal, c end
        end
    end
    return best, cost
end

function TravelSkillHandler:nearEnemies()
    if not self.settings.notNearEnemies then return false end
    for _, mob in ipairs(Poe.getPotentialCombatTargets(self.settings.notNearEnemiesRange + 5)) do
        if mob:getDistanceToPlayer() < self.settings.notNearEnemiesRange then return true end
    end
    return false
end

function TravelSkillHandler:getBestLocationAlongPath(locations, costs)
    if not self:baseCanUse(nil) or self:nearEnemies() then return nil, math.huge end
    local me = Poe.getLocalPlayer()
    local origin = me:getLocation()
    local maxRange = self.settings.maxRange
    local minRange = self.settings.canBeShorter and self.settings.minRange or maxRange - 10
    local destination = locations[#locations]
    if destination == nil then return nil, math.huge end
    local distance = origin:getDistanceXY(destination)
    if distance >= minRange and distance <= maxRange and me:hasLineOfSightTo(destination, self.settings.canFly)
        and (self.settings.canFly or not self:isObstructed(destination)) then
        return destination, 0
    end
    local best, cost = nil, math.huge
    for angle = 0, 350, 10 do
        local dir = Poe.Loc(math.floor(origin.X + maxRange * math.cos(math.rad(angle)) + 0.5), math.floor(origin.Y + maxRange * math.sin(math.rad(angle)) + 0.5))
        local loc, c = self:checkDirection(origin, dir, locations, costs, minRange)
        if loc and c < cost then best, cost = loc, c end
    end
    return best, cost
end

function TravelSkillHandler:travelReady()
    return self:baseCanUse(nil) and not self:nearEnemies()
end

function TravelSkillHandler:travelBlink(destination, locations, costs)
    self.blink = self.blink or BlinkSkillHandler:new(setmetatable({ settings = {} }, { __index = self.item, __newindex = self.item }), self.runner)
    self.blink.skillId = self.skillId
    self.blink:onPulse()
    return self.blink:travel(destination, locations, costs)
end

function TravelSkillHandler:getActionFlag()
    if Blink.IDS[self.item.id] then return Blink.FLAG end
    return self:super():getActionFlag()
end

function TravelSkillHandler:travel(destination, locations, costs)
    if not self:travelReady() then return false end
    if Blink.IDS[self.item.id] then return self:travelBlink(destination, locations, costs) end
    local me = Poe.getLocalPlayer()
    local pLoc = me:getLocation()
    if self.settings.usePathfinding and locations and #locations > 0 then
        if self.settings.onPathOnly then
            for i = #locations, 1, -1 do
                local wp = locations[i]
                if self:isInRange(wp, self.settings.maxRange, true, self.settings.canFly) and wp:getDistanceXY(pLoc) >= self.settings.minRange then
                    self:useAt(wp)
                    return true
                end
            end
            return false
        end
        local best, cost = self:getBestLocationAlongPath(locations, costs)
        if best == nil then return false end
        local first = locations[1]
        if first ~= nil and costs[1] + pLoc:getDistanceXY(first) - cost < self.settings.minGain then return false end
        self:useAt(best)
        return true
    end
    local dest = self:getTravelPosition(destination)
    if dest == nil or self:isObstructed(dest) then return false end
    self:useAt(dest)
    return true
end

return TravelSkillHandler
