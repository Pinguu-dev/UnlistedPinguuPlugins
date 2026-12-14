local SkillHandler = require("handler")
local Poe = SkillHandler.Poe

local PROJECTILE_TRAVEL_RANGE = 150
local TORNADO_AO_PART = "tornado_shot"
local FALLBACK_DURATION_MS = 4000

local TornadoShotSkillHandler = SkillHandler:extend()

TornadoShotSkillHandler.shortName = "Tornado Shot"
TornadoShotSkillHandler.description = "Places a Tornado Shot only if there is not already one in range of the target."

TornadoShotSkillHandler:setCanHandle(function(info)
    return info.id == "tornado_shot"
end)

TornadoShotSkillHandler.settings = {
    range = 80,
    useLimit = true,
    limit = 1,
    segmentCheck = true,
    segmentRadius = 10,
    targetDistance = 60,
}

function TornadoShotSkillHandler:getTornadoShotCount(target)
    local pLoc = Poe.getLocalPlayer():getLocation()
    local extended = pLoc:towards(target, PROJECTILE_TRAVEL_RANGE)
    local blocked, hit = Poe.raycast(pLoc, extended, true)
    if blocked and hit then extended = hit end
    local count, seen = 0, 0
    for _, tornado in ipairs(Poe.getActorsByAnimatedContains(TORNADO_AO_PART)) do
        seen = seen + 1
        local loc = tornado:getLocation()
        if loc:getDistanceXY(target) <= self.settings.targetDistance then
            if not self.settings.segmentCheck or Poe.distanceToSegment(loc, pLoc, extended) <= self.settings.segmentRadius then
                count = count + 1
            end
        end
    end
    self.lastSeenTornados = seen
    if count == 0 and self:castPendingNear(target, self.settings.targetDistance) then return 1 end
    if seen == 0 and self.lastCastLoc and self.lastExecuteTick > 0 then
        local duration = self:getStat("skill_effect_duration")
        if duration <= 0 then duration = self:getStat("base_skill_effect_duration") end
        if duration <= 0 then duration = FALLBACK_DURATION_MS end
        if Poe.now() - self.lastExecuteTick < duration and self.lastCastLoc:getDistanceXY(target) <= self.settings.targetDistance then
            count = count + 1
        end
    end
    return count
end

function TornadoShotSkillHandler:debugText()
    return ("tornados seen in the world: %s"):format(tostring(self.lastSeenTornados or "-"))
end

function TornadoShotSkillHandler:canUse(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    if target == nil then return false, "no target" end
    if self.settings.useLimit and self:getTornadoShotCount(target:getLocation()) >= self.settings.limit then return false, "limit reached" end
    return true, nil
end

function TornadoShotSkillHandler:prefire(location)
    if not self:baseCanUse(nil) then return false end
    if not self:isInRange(location, self.settings.range, true, true) then return false end
    if self.settings.useLimit and self:getTornadoShotCount(location) >= self.settings.limit then return false end
    self:use(nil, location)
    return true
end

function TornadoShotSkillHandler:getCurrentMaxSkillDistance()
    return self.settings.range or 0, true
end

return TornadoShotSkillHandler
