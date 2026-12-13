local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local BALL_LIGHTNING_META_PATH = "Metadata/Projectiles/BallLightningPlayer"
local RAYCAST_DISTANCE_LIMIT = 100
local BALL_STALE_MS = 350

local LightningWarpTravelCustomSkillHandler = SkillHandler:extend()

LightningWarpTravelCustomSkillHandler.shortName = "Lightning Warp Travel (Custom)"
LightningWarpTravelCustomSkillHandler.description = "Travels by warping onto Ball Lightning projectiles that gain distance along the path to the cursor. Without a ball it can cast Lightning Warp to build energy. Movement only."

LightningWarpTravelCustomSkillHandler:setCanHandle(function(info)
    return false
end)

LightningWarpTravelCustomSkillHandler.settings = {
    minBallDistance = 25,
    maxRange = 80,
    minGain = 15,
    minPathDistance = 50,
    spamCast = true,
    notNearEnemies = false,
    notNearEnemiesRange = 0,
}

function LightningWarpTravelCustomSkillHandler:setup()
    self.ballTracking = {}
    self.lastTravelReason = "not called yet"
end

function LightningWarpTravelCustomSkillHandler:getLiveBalls()
    local now = Poe.now()
    local pLoc = Poe.getLocalPlayer():getLocation()
    local balls, seen = {}, {}
    for _, ball in ipairs(Poe.getActorsByMetaPath(BALL_LIGHTNING_META_PATH)) do
        local id = ball:getActorId()
        local loc = ball:getLocation()
        seen[id] = true
        local track = self.ballTracking[id]
        if track == nil or loc.X ~= track.x or loc.Y ~= track.y then
            track = { x = loc.X, y = loc.Y, tick = now }
            self.ballTracking[id] = track
        end
        if now - track.tick < BALL_STALE_MS then
            balls[#balls + 1] = { actor = ball, location = loc, distance = loc:getDistanceXY(pLoc) }
        end
    end
    for id in pairs(self.ballTracking) do
        if not seen[id] then self.ballTracking[id] = nil end
    end
    return balls
end

function LightningWarpTravelCustomSkillHandler:canUse(target)
    return false, "travel-only handler"
end

function LightningWarpTravelCustomSkillHandler:use(target, location)
end

function LightningWarpTravelCustomSkillHandler:needsPathfinding()
    return true
end

function LightningWarpTravelCustomSkillHandler:getRemainingPathCost(location, destination, locations, costs)
    if #locations == 0 then return location:getDistanceXY(destination) end
    local best = math.huge
    for i, wp in ipairs(locations) do
        local dist = location:getDistanceXY(wp)
        if dist <= RAYCAST_DISTANCE_LIMIT or i == 1 then
            local cost = costs[i] + dist
            if cost < best and Poe.hasLineOfSight(location, wp, false) then best = cost end
        end
    end
    return best
end

function LightningWarpTravelCustomSkillHandler:result(ok, reason)
    self.lastTravelReason = reason
    return ok
end

function LightningWarpTravelCustomSkillHandler:travel(destination, locations, costs)
    local ok, why = self:baseCanUse(nil)
    if not ok then return self:result(false, "baseCanUse failed (" .. tostring(why) .. ")") end
    if self:isCurrentAction() then return self:result(false, "warping") end
    if self.settings.notNearEnemies and Poe.getLocalPlayer():getCloseAttackableEnemyCount(self.settings.notNearEnemiesRange) > 0 then
        return self:result(false, "enemies nearby")
    end
    locations, costs = locations or {}, costs or {}
    local pLoc = Poe.getLocalPlayer():getLocation()
    local playerCost = self:getRemainingPathCost(pLoc, destination, locations, costs)
    if playerCost < self.settings.minPathDistance then return self:result(false, "remaining path too short") end
    local balls = self:getLiveBalls()
    local bestLoc, bestGain = nil, 0
    for _, b in ipairs(balls) do
        if b.distance >= self.settings.minBallDistance and self:isInRange(b.actor, self.settings.maxRange, true, true) then
            local gain = playerCost - self:getRemainingPathCost(b.location, destination, locations, costs)
            if gain >= self.settings.minGain and gain > bestGain then bestLoc, bestGain = b.location, gain end
        end
    end
    if bestLoc ~= nil then
        self:useAt(bestLoc)
        return self:result(true, ("warped to ball (gain %d)"):format(bestGain))
    end
    if #balls > 0 then return self:result(false, "ball flying, not usable yet") end
    if not self.settings.spamCast then return self:result(false, "no ball, spam cast disabled") end
    local dir = locations[1] or destination
    local aim = pLoc
    if dir ~= nil and pLoc:getDistanceXY(dir) > 1 then aim = pLoc:towards(dir, math.min(15, pLoc:getDistanceXY(dir))) end
    self:useAt(aim)
    return self:result(true, "cast to build energy")
end

function LightningWarpTravelCustomSkillHandler:debugText()
    return self.lastTravelReason
end

return LightningWarpTravelCustomSkillHandler
