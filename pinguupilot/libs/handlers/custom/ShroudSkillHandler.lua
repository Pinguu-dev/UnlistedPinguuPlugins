local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local DASH_MS, REQUEST_MS = 650, 450
local TRAVEL_PROGRESS, TRAVEL_ROUTE_CHANGE = 3, 6
local CONE_RANGE, CONE_MAX_HALF, CONE_DEFAULT_HALF = 40, 1.4, 0.35
local BOTH, DANGER_ONLY = "Danger + proximity", "Danger only"

local H = SkillHandler:extend()

H.shortName = "[S] Shroud"
H.description = "Combat dodge: dashes out of attack cones and high danger, optionally also away from enemies inside Dodge trigger. Also dashes at full range along the travel path and saves the last charge for a dodge."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == "shroud"
end)

H.settings = {
    range = 45,
    rangeAuto = true,
    useTravel = true,
    ignoreStealthForTravel = false,
    useBothForTravel = false,
    dodgeEnabled = true,
    dodgeMode = BOTH,
    dodgeTriggerRange = 10,
    dodgeMinGain = 5,
    positionEnemyCheckRadius = 35,
}

H.settingOptions = { dodgeMode = { BOTH, DANGER_ONLY } }

H.settingLabels = {
    rangeAuto = "Range from the gem",
    useTravel = "Travel",
    ignoreStealthForTravel = "Travel during stealth",
    useBothForTravel = "Travel may use the last charge",
    dodgeEnabled = "Dodge",
    dodgeMode = "Dodge mode",
    dodgeTriggerRange = "Dodge trigger",
    dodgeMinGain = "Dodge min gain",
    positionEnemyCheckRadius = "Landing must be clear within",
}

local function footprint(actor)
    return actor:getObjectSize() * Poe.CELL
end

local function cone_hit(actor, to, foot)
    local ok, pat = pcall(actor.e.get_damage_pattern, actor.e)
    if not ok or type(pat) ~= "table" or pat.shape_ordinal ~= 0 then return nil end
    local length = pat.length or 0
    if length <= 0 then return nil end
    local from, facing = actor:getWorld(), actor.e:get_facing()
    if not from or not facing then return nil end
    local dx, dy = to.x - from.x, to.y - from.y
    local rotation = facing.radians + (pat.rotation or 0)
    local fx, fy = math.sin(rotation), -math.cos(rotation)
    local forward, lateral = fx * dx + fy * dy, fx * dy - fy * dx
    if forward < -foot or forward > length + footprint(actor) + foot then return nil end
    local angle = pat.angle or 0
    if angle > math.pi * 2 then angle = math.rad(angle) end
    local half = angle > 0 and angle / 2 or CONE_DEFAULT_HALF
    if math.abs(lateral) > math.abs(forward) * math.tan(math.min(half, CONE_MAX_HALF)) + foot then return nil end
    local side = lateral >= 0 and 1 or -1
    return { actor = actor, x = -fy * side, y = fx * side }
end

local function cone()
    return Poe.cached("shroud:cone", function()
        local me = Poe.getLocalPlayer()
        local to = me and me:getWorld()
        if not to then return nil end
        local foot, best, near = footprint(me), nil, math.huge
        for _, row in ipairs(require("snapshot").threats({ range = 60, limit = 60 }) or {}) do
            if row.entity and row.distance <= CONE_RANGE and row.distance < near then
                local actor = Poe.wrap(row.entity, row)
                local hit = actor:isCurrentlyLiveObject() and cone_hit(actor, to, foot)
                if hit then best, near = hit, row.distance end
            end
        end
        return best
    end)
end

local function walkable(x, y)
    local c = core.nav.find_walkable_cell(x, y, 1)
    return c ~= nil and c.x == x and c.y == y
end

local function reachable(spot)
    return core.nav.is_reachable({ x = spot.X, y = spot.Y }, 0) == true
end

local function enemy_points(range)
    local out = {}
    for _, a in ipairs(S.targets(range)) do
        if a:isAlive() then out[#out + 1] = a:getLocation() end
    end
    return out
end

function H:onPulse()
    if self.travelAttempt then self:currentAttempt(Poe.getLocalPlayer()) end
    if self.settings.rangeAuto then
        local d = self:getStat("shadow_smoke_bomb_travel_distance")
        if d > 0 then self.settings.range = d end
    end
end

function H:inDanger()
    return Poe.cached("shroud:danger", function()
        local me = Poe.getLocalPlayer()
        return me ~= nil and (cone() ~= nil or S.highDanger(me:getLocation()))
    end) == true
end

function H:dashRange()
    local reach, live = self.settings.range or 0, self:getStat("shadow_smoke_bomb_travel_distance")
    return live > 0 and math.min(reach, live) or reach
end

function H:dashPending()
    if not self.castTick or not self.castArea or self.lastExecuteTick >= self.castTick then return false end
    local elapsed = Poe.now() - self.castTick
    return elapsed >= 0 and elapsed < REQUEST_MS and self.castArea == State.area()
end

function H:reservesDodge()
    if not self.settings.dodgeEnabled then return false end
    local me = Poe.getLocalPlayer()
    local found = nil
    for _, c in ipairs(me and me.e:get_cooldowns() or {}) do
        if c.skill_id == self.skillId or c.instance_id == self.skillId then
            found = c
            break
        end
        if c.active_skill_id == self.item.id then found = found or c end
    end
    return found ~= nil and (found.max_uses or 0) > 1 and found.uses_left == 1
end

function H:packAt(spot, radius)
    local n = 0
    for _, loc in ipairs(enemy_points(math.max(120, (self.settings.range or 0) + radius))) do
        if loc:getDistanceXY(spot) <= radius then n += 1 end
    end
    return n
end

function H:findDodgeSpot(nearFloor)
    local me = Poe.getLocalPlayer()
    local reach = self:dashRange()
    if not me or reach < 5 then return nil, 0 end
    local origin = me:getLocation()
    local clear = self.settings.positionEnemyCheckRadius or 35
    local near = math.max((self.settings.dodgeTriggerRange or 25) + 10, nearFloor or 0)
    local points, closest, ax, ay = {}, math.huge, 0, 0
    for _, pos in ipairs(enemy_points(reach + math.max(clear, near))) do
        local d = origin:getDistanceXY(pos)
        if d <= reach + math.max(clear, near) then
            points[#points + 1] = pos
            closest = math.min(closest, d)
            if d > 0.5 and d <= near then
                ax += (origin.X - pos.X) / d
                ay += (origin.Y - pos.Y) / d
            end
        end
    end
    local urgent = nearFloor ~= nil
    if not urgent and closest == math.huge then return nil, 0 end
    local hit = urgent and cone() or nil
    local world = hit and me:getWorld()
    local foot = hit and footprint(me)
    if hit and not world then return nil, 0 end
    local len = math.sqrt(ax * ax + ay * ay)
    if len < 0.05 then
        ax, ay = 1, 0
    else
        ax, ay = ax / len, ay / len
    end
    local best, best_score, best_gain = nil, -math.huge, 0
    local function consider(dx, dy, step)
        local sx, sy = math.modf(dx * step), (math.modf(dy * step))
        local spot, nearest = Poe.Loc(origin.X + sx, origin.Y + sy), math.huge
        for _, pos in ipairs(points) do
            local d = spot:getDistanceXY(pos)
            if d <= clear then return end
            nearest = math.min(nearest, d)
        end
        local gain = closest == math.huge and 0 or nearest - closest
        local score = gain + step * 0.25
        if score <= best_score or closest <= near and gain < (self.settings.dodgeMinGain or 5) then return end
        if not walkable(spot.X, spot.Y) then return end
        local danger = S.danger(spot)
        if not danger or danger.in_danger or danger.high then return end
        if hit and cone_hit(hit.actor, { x = world.x + sx * Poe.CELL, y = world.y + sy * Poe.CELL }, foot) then return end
        if reachable(spot) then best, best_score, best_gain = spot, score, gain end
    end
    for _, share in ipairs({ 1, 0.7, 0.45 }) do
        local step = reach * share
        if step < 8 then break end
        for i = 0, 7 do
            local c, s = math.cos(i * math.pi / 4), math.sin(i * math.pi / 4)
            consider(ax * c - ay * s, ay * c + ax * s, step)
        end
        if hit then consider(hit.x, hit.y, step) end
        if best then break end
    end
    return best, best_gain
end

function H:wantsDodge()
    if self.travelTick and Poe.now() - self.travelTick < 800 then return false end
    local me = Poe.getLocalPlayer()
    if not me then return false end
    local loc = me:getLocation()
    return (core.combat.count_enemies({ x = loc.X, y = loc.Y }, self.settings.dodgeTriggerRange, { los = true, flyable = true }) or 0) > 0
end

function H:checkDodge(urgent)
    if self:isCurrentAction() then return nil, "dashing" end
    local now = Poe.now()
    if not urgent then
        if not self:wantsDodge() then return nil, "no dodge" end
        if (self.noSpotUntil or 0) > now then return nil, "no spot" end
    end
    local ok, why = self:baseCanUse(nil)
    if not ok then return nil, why end
    if not urgent and self:reservesDodge() then return nil, "last charge kept for danger" end
    local spot, gain = self:findDodgeSpot(urgent and 40 or nil)
    if not spot then
        self.noSpotUntil = now + (urgent and 100 or 500)
        return nil, "no spot"
    end
    if not urgent and gain < (self.settings.dodgeMinGain or 0) then return nil, "gain too low" end
    return spot
end

function H:canUse(target)
    self.dodgeSpot, self.dodgeArea, self.dodgeUrgent = nil, nil, nil
    if not self.settings.dodgeEnabled then return false, "dodge off" end
    if self.item.enabled == false then return false, "skill is disabled" end
    if self:dashPending() then return false, "dash requested" end
    local now, urgent = Poe.now(), self:inDanger()
    if urgent then
        if now - (self.dangerCheck or -math.huge) < 100 then return false, "danger wait" end
        self.dangerCheck = now
    else
        if self.settings.dodgeMode == DANGER_ONLY then return false, "danger only" end
        local block = State.buffCast()
        if block then return false, block end
        if now - (self.dodgeCheck or -math.huge) < 1000 then return false, "wait" end
        self.dodgeCheck = now
    end
    local spot, why = self:checkDodge(urgent)
    if not spot then return false, why end
    self.dodgeSpot, self.dodgeArea, self.dodgeUrgent = spot, State.area(), urgent
    return true, nil
end

function H:castAt(spot)
    local previous = self.lastUseTick
    self:super():use(nil, spot)
    if self.lastUseTick == previous then return false end
    self.castTick, self.lastSpot = self.lastUseTick, spot
    return true
end

function H:request(spot)
    local area = State.area()
    if not area or self:dashPending() or self:isCurrentAction() or not self:castAt(spot) then return false end
    self.castArea = area
    return true
end

function H:use(target, location)
    local spot, area, urgent = self.dodgeSpot, self.dodgeArea, self.dodgeUrgent
    self.dodgeSpot, self.dodgeArea, self.dodgeUrgent = nil, nil, nil
    if not spot or not area or area ~= State.area() or not self.settings.dodgeEnabled or self.item.enabled == false then return end
    if self.settings.dodgeMode == DANGER_ONLY and not urgent then return end
    local me = Poe.getLocalPlayer()
    if not me or not me:isAlive() or me:getLocation():getDistanceXY(spot) > self:dashRange() then return end
    self:request(spot)
end

function H:swingToCut()
    local me = Poe.getLocalPlayer()
    local st = me and S.actionState(me.e)
    if not st or st.busy ~= true then return false end
    local sk = st.skill
    local name = tostring(sk and (sk.active_skill_id or sk.granted_effect or sk.display_name) or st.action):lower()
    for _, part in ipairs({ "move", "dodge", "blink", "shroud", "duplicity" }) do
        if name:find(part, 1, true) then return false end
    end
    if require("recovery").over(me.e, name) then return false end
    for _, row in ipairs(State.rows()) do
        if row ~= self and row.nextActionInitiatedByThis and Poe.now() - row.lastUseTick < REQUEST_MS then return false end
    end
    return true
end

function H:updateTarget(target)
    self:super():updateTarget(target)
    if self.settings.dodgeEnabled and self:inDanger() and self:swingToCut() and self:canUse(target) then self:use(target) end
end

function H:needsPathfinding()
    return self.settings.useTravel == true
end

local function path_edge(origin, destination, locations, reach)
    local previous = origin
    local has_path = locations ~= nil and #locations > 0
    for i = 1, has_path and #locations or 1 do
        local point = has_path and locations[i] or destination
        local x, y = point.X - origin.X, point.Y - origin.Y
        if x * x + y * y >= reach * reach then
            local px, py = previous.X - origin.X, previous.Y - origin.Y
            local dx, dy = x - px, y - py
            local len2, dot = dx * dx + dy * dy, px * dx + py * dy
            local t = (math.sqrt(dot * dot + len2 * (reach * reach - px * px - py * py)) - dot) / len2
            return previous.X + dx * t, previous.Y + dy * t
        end
        previous = point
    end
    return nil
end

function H:pathSpot(destination, locations)
    local me = Poe.getLocalPlayer()
    if not me or not destination then return nil, "no path landing" end
    local origin, reach = me:getLocation(), self:dashRange()
    if reach < 8 then return nil, "range" end
    local x, y = path_edge(origin, destination, locations, reach)
    if not x then return nil, "short path" end
    local candidates = {}
    for sx = math.floor(x), math.ceil(x) do
        for sy = math.floor(y), math.ceil(y) do
            local spot = Poe.Loc(sx, sy)
            local d = origin:getDistanceXY(spot)
            if d <= reach and d >= reach - 1.5 then candidates[#candidates + 1] = { spot = spot, d = d } end
        end
    end
    table.sort(candidates, function(a, b) return a.d > b.d end)
    local reason = "blocked landing"
    for _, c in ipairs(candidates) do
        local spot = c.spot
        if walkable(spot.X, spot.Y) then
            local danger = S.danger(spot)
            if not danger or danger.high then
                reason = "unsafe landing"
            elseif self:packAt(spot, self.settings.positionEnemyCheckRadius or 35) > 0 then
                reason = "occupied landing"
            elseif reachable(spot) then
                return spot, nil
            else
                reason = "unreachable landing"
            end
        end
    end
    return nil, reason
end

function H:currentAttempt(me)
    local a = self.travelAttempt
    if not a then return nil end
    if self.item.enabled == false or not self.settings.useTravel or not me or not me:isAlive() or a.area ~= State.area() or a.actor ~= State.actorId(me) then
        self.travelAttempt, self.travelTick = nil, nil
        return nil
    end
    if self.lastExecuteTick >= a.tick or me:getLocation():getDistanceXY(a.origin) >= TRAVEL_PROGRESS then
        self.travelAttempt = nil
        return nil
    end
    return a
end

local function route_changed(a, origin, destination, locations, reach)
    if a.destination:getDistanceXY(destination) >= TRAVEL_ROUTE_CHANGE then return true end
    if reach < 8 then return false end
    local x, y = path_edge(origin, destination, locations, a.reach)
    return x ~= nil and a.spot:getDistanceXY(Poe.Loc(x, y)) >= TRAVEL_ROUTE_CHANGE
end

function H:travelStep(destination, locations)
    local me = Poe.getLocalPlayer()
    local attempt = self:currentAttempt(me)
    if not self.settings.useTravel then return false, "travel off" end
    if not me or not me:isAlive() or not destination then return false, "no live player" end
    if self:inDanger() then return false, "danger: dodge first" end
    local block = State.buffCast()
    if block then return false, block end
    if not self.settings.ignoreStealthForTravel and S.realStealth(self) then return false, "stealth" end
    if self:dashPending() then return true, "dash requested" end
    local origin, reach = me:getLocation(), self:dashRange()
    if attempt then
        if attempt.retried then return false, "travel not accepted, retry used" end
        if not route_changed(attempt, origin, destination, locations, reach) then return false, "travel not accepted" end
    end
    if self.castTick and self.castArea == State.area() and Poe.now() - self.castTick < DASH_MS and (self:isCurrentAction() or self.lastExecuteTick >= self.castTick) then return true, "dashing" end
    local ok, why = self:baseCanUse(nil)
    if not ok then return false, why end
    if not self.settings.useBothForTravel and self:reservesDodge() then return false, "last charge kept for danger" end
    local spot, issue = self:pathSpot(destination, locations)
    if not spot then return false, issue end
    if not self:request(spot) then return false, "dash not sent" end
    self.travelTick = self.castTick
    self.travelAttempt = {
        tick = self.castTick, area = self.castArea, actor = State.actorId(me),
        origin = attempt and attempt.origin or origin, destination = destination, spot = spot, reach = reach, retried = attempt ~= nil,
    }
    return true, "path"
end

function H:travel(destination, locations, costs)
    local moving, why = self:travelStep(destination, locations)
    self.travelReason = why
    return moving
end

function H:getActionFlag()
    return 0x0400
end

function H:debugText()
    return ("Stealth %s | Shades %d/%d | danger %s | travel: %s"):format(S.inStealth(self) and "up" or "down", S.shades(self), S.shadeLimit(self), self:inDanger() and "yes" or "no", tostring(self.travelReason or "-"))
end

return H
