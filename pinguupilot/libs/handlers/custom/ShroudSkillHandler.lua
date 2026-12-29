local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")

local DASH_MS = 650

local H = SkillHandler:extend()

H.shortName = "[S] Shroud"
H.description = "Combat dodge: dashes away when enemies get inside Dodge trigger or you stand in high danger (cones, close hits). Also dashes along the travel path."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "shroud"
end)

H.settings = {
    range = 45,
    rangeAuto = true,
    useTravel = true,
    dodgeEnabled = true,
    dodgeTriggerRange = 10,
    dodgeMinGain = 5,
    positionEnemyCheckRadius = 35,
}

H.settingLabels = { dodgeEnabled = "Dodge", dodgeTriggerRange = "Dodge trigger", dodgeMinGain = "Dodge min gain", positionEnemyCheckRadius = "Landing must be clear within" }

function H:onPulse()
    if self.settings.rangeAuto then
        local d = self:getStat("shadow_smoke_bomb_travel_distance")
        if d > 0 then self.settings.range = d end
    end
end

function H:inDanger()
    local me = Poe.getLocalPlayer()
    if not me then return false end
    return S.coneAt() ~= false or S.highDanger(me:getLocation())
end

function H:packAt(spot, radius)
    local n = 0
    for _, a in ipairs(S.targets(120)) do
        if a:isAlive() and a:getLocation():getDistanceXY(spot) <= radius then n += 1 end
    end
    return n
end

function H:stepAway(origin, ux, uy, needClear)
    local clear = self.settings.positionEnemyCheckRadius or 35
    local step = self.settings.range or 0
    while step >= 8 do
        local x, y = origin.X + ux * step, origin.Y + uy * step
        if S.walkable(math.floor(x), math.floor(y)) and Poe.hasLineOfSight(origin, Poe.Loc(x, y), false) then
            local spot = Poe.Loc(x, y)
            if not needClear or self:packAt(spot, clear) == 0 then return spot, origin:getDistanceXY(spot) end
        end
        step -= 8
    end
    return nil, 0
end

function H:findDodgeSpot(nearFloor)
    local me = Poe.getLocalPlayer()
    if not me or (self.settings.range or 0) < 5 then return nil, 0 end
    local origin = me:getLocation()
    local near = math.max((self.settings.dodgeTriggerRange or 25) + 10, nearFloor or 0)
    local sx, sy, n = 0, 0, 0
    for _, a in ipairs(S.targets(near + 20)) do
        if a:isAlive() then
            local l = a:getLocation()
            local dx, dy = origin.X - l.X, origin.Y - l.Y
            local d = math.sqrt(dx * dx + dy * dy)
            if d > 0.5 and d <= near then
                sx += dx / d
                sy += dy / d
                n += 1
            end
        end
    end
    if n == 0 then return nil, 0 end
    local len = math.sqrt(sx * sx + sy * sy)
    if len < 0.05 then return nil, 0 end
    return self:stepAway(origin, sx / len, sy / len, true)
end

function H:spotAwayFromDanger()
    local me = Poe.getLocalPlayer()
    if not me then return nil end
    local origin = me:getLocation()
    local from = nil
    local cone = S.coneAt()
    if cone then from = cone.at end
    if not from then
        local d = S.danger(origin)
        for _, src in ipairs((d and d.sources) or {}) do
            if src.high and src.entity then
                local p = src.entity:get_position()
                if p then
                    from = Poe.Loc(p.x, p.y)
                    break
                end
            end
        end
    end
    if not from then
        local safe = core.nav.find_safe_cell({ x = origin.X, y = origin.Y }, { max_distance = self.settings.range })
        if safe and safe.safe then return Poe.Loc(safe.x, safe.y) end
        return nil
    end
    local dx, dy = origin.X - from.X, origin.Y - from.Y
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then dx, dy, len = 1, 0, 1 end
    return (self:stepAway(origin, dx / len, dy / len, false))
end

function H:wantsDodge()
    if not self.settings.dodgeEnabled then return false end
    if self.travelTick and Poe.now() - self.travelTick < 800 then return false end
    local me = Poe.getLocalPlayer()
    return me ~= nil and me:getCloseAttackableEnemyCount(self.settings.dodgeTriggerRange) > 0
end

function H:checkDodge(fromDanger)
    if self:isCurrentAction() then return nil end
    if not fromDanger and not self:wantsDodge() then return nil end
    local now = Poe.now()
    if (self.noSpotUntil or 0) > now then return nil end
    if not self:baseCanUse(nil) then return nil end
    local spot, gain = self:findDodgeSpot(fromDanger and 40 or nil)
    if not spot and fromDanger then
        spot = self:spotAwayFromDanger()
        if spot then gain = Poe.getLocalPlayer():getLocation():getDistanceXY(spot) end
    end
    if not spot then
        self.noSpotUntil = now + 500
        return nil
    end
    if not fromDanger and gain < (self.settings.dodgeMinGain or 0) then return nil end
    return spot
end

function H:canUse(target)
    if not self.settings.dodgeEnabled then return false, "dodge off" end
    local now = Poe.now()
    local fromDanger = self:inDanger()
    if fromDanger then
        if now - (self.dangerCheck or 0) < 100 then return false, "danger wait" end
        self.dangerCheck = now
    else
        if now - (self.dodgeCheck or 0) < 1000 then return false, "wait" end
        self.dodgeCheck = now
    end
    local spot = self:checkDodge(fromDanger)
    if not spot then return false, "no dodge" end
    self.dodgeSpot = spot
    return true, nil
end

-- Rotation setup is not a defensive dodge. Keep the cooldown/resource/condition
-- checks, but do not require an incoming hit or a nearby enemy.
function H:canUseSetup(target)
    local ok, why = self:baseCanUse(target)
    if not ok then return false, why end
    local me = Poe.getLocalPlayer()
    if not me then return false, "no player" end
    local origin = me:getLocation()
    local enemy = target and target:getLocation()
    local dx, dy = enemy and (enemy.X - origin.X) or 1, enemy and (enemy.Y - origin.Y) or 0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then dx, dy, len = 1, 0, 1 end
    dx, dy = dx / len, dy / len
    self.setupSpot = nil
    for _, length in ipairs({12,8,5}) do
        for _, angle in ipairs({90, -90, 135, -135, 180, 0, 45, -45}) do
            local r = math.rad(angle)
            local step = math.min(length, self.settings.range or 12)
            local spot = Poe.Loc(origin.X + (dx * math.cos(r) - dy * math.sin(r)) * step,
                origin.Y + (dx * math.sin(r) + dy * math.cos(r)) * step)
            if step>=4 and S.walkable(math.floor(spot.X), math.floor(spot.Y))
                and Poe.hasLineOfSight(origin, spot, false) and not S.highDanger(spot) then
                self.setupSpot = spot
                return true
            end
        end
    end
    return false, "no safe Shroud setup point"
end

function H:useSetup()
    local spot = self.setupSpot
    self.setupSpot = nil
    if spot then self:castAt(spot) end
end

function H:castAt(spot)
    self.castTick = Poe.now()
    self.lastSpot = spot
    self:super():use(nil, spot)
end

function H:use(target, location)
    local spot = self.dodgeSpot
    self.dodgeSpot = nil
    if spot then self:castAt(spot) end
end

function H:needsPathfinding()
    return self.settings.useTravel == true
end

function H:pathSpot(destination, locations)
    local me = Poe.getLocalPlayer()
    if not me or not destination then return nil end
    local origin = me:getLocation()
    local range = self.settings.range or 0
    local aim, aimLeft = destination, origin:getDistanceXY(destination)
    for _, loc in ipairs(locations or {}) do
        local d, left = origin:getDistanceXY(loc), loc:getDistanceXY(destination)
        if d >= 8 and d <= range and left < aimLeft then aim, aimLeft = loc, left end
    end
    local step = math.min(range, origin:getDistanceXY(aim))
    if step < 8 then return nil end
    local spot = origin:towards(aim, step)
    if spot:getDistanceXY(destination) + 8 >= origin:getDistanceXY(destination) then return nil end
    if self:packAt(spot, self.settings.positionEnemyCheckRadius or 35) > 0 then return nil end
    return spot
end

function H:travel(destination, locations, costs)
    self.travelTick = Poe.now()
    if S.realStealth(self) then return false end
    if (self.castTick or 0) > 0 and Poe.now() - self.castTick < DASH_MS then return true end
    if not self:baseCanUse(nil) then return false end
    local spot = self:pathSpot(destination, locations)
    if not spot then return false end
    self:castAt(spot)
    return true
end

function H:getActionFlag()
    return 0x0400
end

function H:debugText()
    return ("Stealth %s | Shades %d/%d | danger %s"):format(S.inStealth(self) and "up" or "down", S.shades(self), S.shadeLimit(self), self:inDanger() and "yes" or "no")
end

return H
