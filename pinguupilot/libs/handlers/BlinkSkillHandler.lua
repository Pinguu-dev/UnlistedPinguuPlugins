local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local Travel = require("travel")
local Blink = require("blink")

local RAYCAST_DISTANCE_LIMIT = 100

local BlinkSkillHandler = SkillHandler:extend()

BlinkSkillHandler.castsBlink = true

BlinkSkillHandler.shortName = "Blink"
BlinkSkillHandler.description = "Blink for travelling towards the cursor (best landing spot along the path) and optionally offensively next to the target."

BlinkSkillHandler:setCanHandle(function(info)
    return Blink.IDS[info.id] == true
end)

BlinkSkillHandler.settings = {
    range = 50,
    rangeAuto = true,
    canFly = true,
    useTravel = true,
    minGain = 20,
    useOffensive = false,
    optimizeOffensivePlacement = true,
    notNearEnemies = false,
    notNearEnemiesRange = 0,
}

function BlinkSkillHandler:onPulse()
    if self.settings.rangeAuto then
        local r = self:getStat("blink_travel_distance")
        if r > 0 then self.settings.range = r end
    end
end

function BlinkSkillHandler:hasReservation()
    if Blink.replaces() then return true end
    local me = Poe.getLocalPlayer()
    if me and me:hasBuff("blink_reservation") then return true end
    return self:reservationRow() == nil
end

function BlinkSkillHandler:isBlocked(from, to)
    return not Poe.hasLineOfSight(from, to, self.settings.canFly)
end

function BlinkSkillHandler:directions(origin, step)
    local out = {}
    for angle = 0, 360 - step, step do
        out[#out + 1] = Poe.Loc(math.floor(origin.X + self.settings.range * math.cos(math.rad(angle)) + 0.5), math.floor(origin.Y + self.settings.range * math.sin(math.rad(angle)) + 0.5))
    end
    return out
end

function BlinkSkillHandler:needsPathfinding()
    return self.settings.useTravel
end

function BlinkSkillHandler:checkDirection(origin, direction, locations, costs)
    local blocked, hit = Poe.raycast(origin, direction, self.settings.canFly)
    local placement = (blocked and hit) or direction
    local cost = math.huge
    for i = 1, #locations do
        local start, finish = locations[i - 1] or origin, locations[i]
        local dist, optimal = Travel.pointSegment(placement, start, finish)
        if dist <= RAYCAST_DISTANCE_LIMIT or i == 1 then
            local c = costs[i] + dist + optimal:getDistanceXY(finish)
            if c < cost and Poe.hasLineOfSight(optimal, placement, false) then cost = c end
        end
    end
    return placement, cost
end

function BlinkSkillHandler:getBestLocationAlongPath(locations, costs)
    local origin = Poe.getLocalPlayer():getLocation()
    local best, cost = nil, math.huge
    for _, dir in ipairs(self:directions(origin, 10)) do
        local loc, c = self:checkDirection(origin, dir, locations, costs)
        if loc and c < cost then best, cost = loc, c end
    end
    return best, cost
end

function BlinkSkillHandler:blinkTo(location)
    self:useAt(location)
end

function BlinkSkillHandler:travel(destination, locations, costs)
    if not self.settings.useTravel or not self:baseCanUse(nil) or not self:hasReservation() then return false end
    if self.settings.notNearEnemies and Poe.getLocalPlayer():getCloseAttackableEnemyCount(self.settings.notNearEnemiesRange) > 0 then return false end
    if not locations or #locations == 0 then return false end
    local best, cost = self:getBestLocationAlongPath(locations, costs)
    if best == nil then return false end
    local first = locations[1]
    if first ~= nil and costs[1] + Poe.getLocalPlayer():getLocation():getDistanceXY(first) - cost < self.settings.minGain then return false end
    self:blinkTo(best)
    return true
end

function BlinkSkillHandler:canUse(target)
    if not self.settings.useOffensive then return false, "offensive use disabled" end
    if not target then return false, "no target" end
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if not self:hasReservation() then return false, "no reservation" end
    if not self:isInRange(target, self.settings.range, true, self.settings.canFly) then return false, "target out of range" end
    return true, nil
end

function BlinkSkillHandler:getOffensivePlacement(target)
    local origin = Poe.getLocalPlayer():getLocation()
    local targetLoc = target:getLocation()
    local best, bestDistance = nil, math.huge
    for _, dir in ipairs(self:directions(origin, 10)) do
        local d = targetLoc:getDistanceXY(dir)
        if d < bestDistance and target:hasLineOfSightTo(dir, true) and not self:isBlocked(origin, dir) and core.nav.is_reachable({ x = dir.X, y = dir.Y }) then
            best, bestDistance = dir, d
        end
    end
    return best
end

function BlinkSkillHandler:use(target, location)
    local best = self.settings.optimizeOffensivePlacement and target and self:getOffensivePlacement(target) or nil
    self:blinkTo(best or location or target:getLocation())
end

function BlinkSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, self.settings.canFly
end

function BlinkSkillHandler:getActionFlag()
    return Blink.FLAG
end

return BlinkSkillHandler
