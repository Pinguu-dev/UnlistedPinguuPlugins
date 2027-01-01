local SkillHandler = require("handler")
local TravelSkillHandler = require("handlers.TravelSkillHandler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local ERarity = SkillHandler.ERarity
local JUMP_FLAG = 0x0400
local GRID_TO_WORLD = Poe.CELL
local MIN_USE_TIME_STAT, DEFAULT_MIN_USE_TIME_MS = "skill_minimum_use_time_ms", 650
local MAX_TRAVEL_STAT, BASE_TRAVEL_STAT = "skill_maximum_travel_distance", "active_skill_base_travel_distance"
local AGILITY_GRANT_STAT = "grant_agility_for_X_units_travelled_on_landing"
local MAX_AIR_MS, FAILED_LEAP_MS, STALE_LOCK_MS = 3200, 2000, 1400
local LAND_SLACK, LAND_SETTLE_MS, ACTION_END_HOLD_MS, SHORT_LAND_SETTLE_MS = 8, 180, 400, 700
local DODGE_HOLD_MS, DODGE_WAIT_MS, DODGE_LATE_MS = 450, 400, 1000
local PREFIRE_ENGAGED_MS = 8000
local TRAVEL_GAP_MS, UNSTUCK_SAMPLES = 1000, 12
local REFUSED_RETRY_MS, SWAP_MS, SAMPLE_MS, LINKS_MS = 250, 1800, 100, 1000

local links = { at = -math.huge, list = {} }

local H = TravelSkillHandler:extend()

H.shortName = "[S] Leap Slam"
H.description = "Leaps along the travel path instead of walking, and onto a target when 'Use as attack' is on. Can also leap away from a pack on low life and free a stuck character."
H.manualOnly = true
H.castsBlink = false

H:setCanHandle(function(info)
    return info.id == "leap_slam"
end)

H.settings = {
    maxRange = 65,
    rangeAuto = false,
    canFly = true,
    requireWeaponSet = false,
    usePathfinding = true,
    onPathOnly = false,
    canBeShorter = true,
    minRange = 35,
    minGain = 35,
    unstuckSeconds = 3,
    notNearEnemies = false,
    notNearEnemiesRange = 0,
    respectAgility = false,
    dodgeAfterTravel = false,
    useAsAttack = true,
    attackMinRarity = ERarity.White,
    useAsDodge = false,
    hpThreshold = 50,
    dodgeSafeRadius = 22,
    dodgeEnemyRange = 25,
    prefireMinRange = 20,
    prefireAttackRadius = 25,
}

H.settingLabels = {
    maxRange = "Max jump",
    rangeAuto = "Max jump from the gem (if it has a travel distance)",
    canFly = "Can fly over low obstacles",
    requireWeaponSet = "Only on the skill's weapon set (no swap)",
    usePathfinding = "Use pathfinding",
    onPathOnly = "On path only",
    canBeShorter = "Can be shorter",
    minRange = "Min jump",
    minGain = "Min gain over walking",
    unstuckSeconds = "Unstuck delay in seconds (0 = off)",
    notNearEnemies = "Don't travel near enemies",
    notNearEnemiesRange = "Enemy range for that",
    respectAgility = "Wait for the Agility sprint to end",
    dodgeAfterTravel = "Dodge roll after a travel leap",
    useAsAttack = "Use as attack",
    attackMinRarity = "Attack: min rarity",
    useAsDodge = "Leap away on low life",
    hpThreshold = "Leap away: life % at or below",
    dodgeSafeRadius = "Safe radius around the landing",
    dodgeEnemyRange = "Leap away: extra enemy scan range",
    prefireMinRange = "Prefire: min range",
    prefireAttackRadius = "Prefire: aim at an enemy this close to the point",
}

function H:setup()
    self:clearJump()
    self.jumpKind = "none"
    self.nextTryAt, self.sampleAt, self.dodgeHoldUntil = 0, 0, 0
end

function H:clearJump()
    self.jumpStart, self.jumpUntil, self.jumpWant = 0, 0, 0
    self.sawAction, self.sawActionId, self.actionEndAt = false, false, 0
end

local function rounded(x, y)
    return Poe.Loc(math.floor(x + 0.5), math.floor(y + 0.5))
end

local function slot_name(slot)
    if type(slot) ~= "table" then return nil end
    local skill = slot.skill
    local name = type(skill) == "table" and (skill.active_skill_id or skill.granted_effect or skill.display_name) or slot.action
    return name and tostring(name):lower() or nil
end

local function is_move(name)
    return name ~= nil and name:find("^move") ~= nil
end

local function busy_with()
    return Poe.cached("sh_leap:busy", function()
        local player = Poe.getLocalPlayer()
        local state = player and S.actionState(player.e)
        if not state then return nil end
        local first = slot_name(state.current) or state.busy ~= false and slot_name(state) or nil
        local second = slot_name(state.pathing)
        if first and not is_move(first) then return first end
        if second and not is_move(second) then return second end
        return nil
    end)
end

local function dodging()
    local name = busy_with()
    return name ~= nil and name:find("dodge", 1, true) ~= nil
end

local function in_town()
    return Poe.cached("sh_town", function()
        local area = core.object_manager.get_current_area()
        return area ~= nil and area:is_town() == true
    end) == true
end

local function offmesh(loc)
    local now = Poe.now()
    if now - links.at >= LINKS_MS or now < links.at then
        links.at, links.list = now, core.nav.get_links() or {}
    end
    for _, link in ipairs(links.list) do
        if math.abs(link.from.x - loc.X) <= 1 and math.abs(link.from.y - loc.Y) <= 1 then return true end
        if not link.one_way and math.abs(link.to.x - loc.X) <= 1 and math.abs(link.to.y - loc.Y) <= 1 then return true end
    end
    return false
end

local function safe_ground(loc)
    if offmesh(loc) then return false end
    local cell = core.nav.find_walkable_cell(loc.X, loc.Y, 1)
    if not cell or cell.x ~= loc.X or cell.y ~= loc.Y then return false end
    local danger = S.danger(loc)
    return danger ~= nil and danger.in_danger ~= true and danger.high ~= true
end

local function stop_walk()
    local move = Poe.findSkill("move")
    local key = move and (move.skill_key or move.instance_id)
    if key then
        core.combat.release_skill(key, { queued = true })
    else
        core.combat.stop_action({ skill = "Move", queued = true })
    end
end

function H:result(ok, reason)
    self.reason = reason
    return ok, reason
end

function H:hasAgility()
    local player = Poe.getLocalPlayer()
    if not player then return false end
    for _, buff in ipairs(player:getBuffs()) do
        if tostring(buff:getKey()):lower():find("agility", 1, true) then
            return self:getPlayerStat(AGILITY_GRANT_STAT) > 0 or self:getStat(AGILITY_GRANT_STAT) > 0
        end
    end
    return false
end

function H:weaponSetOk()
    local want, active = self.item.set, Poe.activeWeaponSet()
    return self.settings.requireWeaponSet ~= true or want == nil or active == nil or want == active
end

function H:refreshRange()
    if self.settings.rangeAuto ~= true then return end
    local stat = self:getStat(MAX_TRAVEL_STAT)
    if stat <= 0 then stat = self:getStat(BASE_TRAVEL_STAT) end
    if stat <= 0 then return end
    self.settings.maxRange = stat < 20 and math.floor(stat * GRID_TO_WORLD + 0.5) or math.floor(stat)
end

function H:retryMs()
    local least = self:getStat(MIN_USE_TIME_STAT)
    if least <= 0 then least = DEFAULT_MIN_USE_TIME_MS end
    return math.max(least, self:calculateAnimationDuration())
end

function H:jumpMs(distance)
    local swing = self:calculateAnimationDuration()
    if swing < 50 then swing = DEFAULT_MIN_USE_TIME_MS end
    local reach = self.settings.maxRange
    local share = reach > 0 and math.clamp(distance / reach, 0, 1) or 0
    return math.max(DEFAULT_MIN_USE_TIME_MS, swing + 500 * share) + 150
end

function H:moved()
    local player = Poe.getLocalPlayer()
    if not player or not self.jumpFrom then return 0, nil end
    local loc = player:getLocation()
    return self.jumpFrom:getDistanceXY(loc), loc
end

function H:inAir()
    if self:isCurrentAction() then
        self.sawAction, self.sawActionId, self.actionEndAt = true, true, 0
        return true
    end
    if self.jumpStart <= 0 then return false end
    local now = Poe.now()
    local moved, loc = self:moved()
    if loc then
        if moved >= 4 then self.sawAction = true end
        if not self.lastLoc or self.lastLoc:getDistanceXY(loc) >= 1.5 then self.lastLoc, self.lastMoveAt = loc, now end
    end
    if self.jumpWant > 0 and moved + LAND_SLACK >= self.jumpWant then return false end
    if self.jumpUntil > now then return true end
    if self.jumpWant <= 0 or now > self.jumpStart + MAX_AIR_MS then return false end
    if moved < 4 and now > self.jumpStart + FAILED_LEAP_MS then return false end
    if moved >= 4 and now > self.lastMoveAt + LAND_SETTLE_MS then return false end
    if self.sawActionId then
        if self.actionEndAt <= 0 then self.actionEndAt = now end
        if now > self.actionEndAt + ACTION_END_HOLD_MS then return false end
    end
    return true
end

function H:siblingBusy()
    for _, row in ipairs(State.rows()) do
        if row ~= self and row.shortName == self.shortName and row.item.id == self.item.id and row:inAir() then return true end
    end
    return false
end

function H:jumping()
    return self:inAir() or self:siblingBusy()
end

function H:clearStaleLock()
    local now = Poe.now()
    if self.jumpUntil <= now or self.sawAction or self:isCurrentAction() then return end
    if self:moved() >= 4 then
        self.sawAction = true
        return
    end
    if now > self.jumpStart + math.max(self:retryMs(), STALE_LOCK_MS) then self.jumpUntil = 0 end
end

function H:canLand(spot)
    local ok = core.nav.is_reachable(spot:grid(), 0)
    if ok == nil then ok = S.walkable(spot.X, spot.Y) end
    return ok == true and not self:isObstructed(spot)
end

function H:swapping()
    local want = self.item.set
    if want == nil or Poe.activeWeaponSet() == want then
        self.swapAt = nil
        return false
    end
    local now = Poe.now()
    self.swapAt = self.swapAt or now
    if now - self.swapAt < SWAP_MS then return true end
    self.swapAt, self.nextTryAt = nil, now + TRAVEL_GAP_MS
    return false
end

function H:startBlock()
    local now = Poe.now()
    if self:jumping() then return "jumping" end
    if self.dodgeHoldUntil > now then return "dodge hold" end
    if busy_with() then return "busy action" end
    if not self:weaponSetOk() then return "wrong weapon set" end
    local player = Poe.getLocalPlayer()
    if not player or not player:isAlive() then return "dead" end
    if now < self.nextTryAt then return "retry wait" end
    return nil
end

function H:startJump(spot, kind)
    local block = self:startBlock()
    if block then return self:result(false, block) end
    spot = rounded(spot.X, spot.Y)
    if not self:canLand(spot) then return self:result(false, "landing not walkable") end
    local ok, why = self:baseCanUse(nil)
    if not ok then return self:result(false, why) end
    if not self.runner.may(self) then return self:result(false, "no time before the next hit") end
    local now, origin = Poe.now(), Poe.getLocalPlayer():getLocation()
    if not self.swapAt then stop_walk() end
    if not self:startAction(nil, spot) then
        if self:swapping() then return self:result(true, "swapping weapon set") end
        self.nextTryAt = math.max(self.nextTryAt, now + REFUSED_RETRY_MS)
        return self:result(false, "cast refused")
    end
    self.swapAt = nil
    self:onUse()
    self:clearJump()
    self.jumpStart, self.jumpFrom, self.jumpTo, self.jumpKind = now, origin, spot, kind
    self.lastLoc, self.lastMoveAt = origin, now
    self.jumpWant = origin:getDistanceXY(spot)
    self.jumpUntil = now + self:jumpMs(self.jumpWant)
    self.nextTryAt = now + self:retryMs()
    self.jumpMoved, self.landedAt, self.dodgeDone, self.dodgeQueued, self.dodgeTried = nil, nil, false, false, false
    self.dodgeAim, self.dodgeTicket, self.dodgeWaitAt, self.travelIdle = nil, nil, nil, nil
    self.dodgePath, self.dodgeDest = nil, nil
    if kind == "travel" and self.travelPath then
        self.dodgePath, self.dodgeDest = table.clone(self.travelPath), self.travelDest
    end
    return self:result(true, kind)
end

function H:dodgeOwed()
    if self.settings.dodgeAfterTravel ~= true or self.jumpKind ~= "travel" or self.dodgeDone then return false end
    return not self.landedAt or Poe.now() - self.landedAt < DODGE_LATE_MS
end

function H:aimDodge(land)
    self.dodgeAim = nil
    if not land or not self.dodgePath then return nil end
    local left = self.dodgeDest and land:getDistanceXY(self.dodgeDest)
    for _, point in ipairs(self.dodgePath) do
        if land:getDistanceXY(point) >= 4 and (not left or point:getDistanceXY(self.dodgeDest) < left - 1) then
            self.dodgeAim = point
            return point
        end
    end
    return nil
end

function H:roll(loc)
    local row = Poe.findSkill("dodge_roll")
    local key = row and (row.skill_key or row.instance_id)
    local world = key and core.nav.grid_to_world(loc.X, loc.Y)
    local ctx = world and core.combat.get_context({ unattended = true })
    if not ctx then return nil end
    local sent = core.combat.use_skill(key, world, ctx, { flags = JUMP_FLAG })
    if not sent then return nil end
    core.combat.release_skill(key, { queued = true })
    return sent
end

function H:pollDodge()
    if not self.dodgeTicket then return end
    local receipt, why = core.combat.poll_action(self.dodgeTicket)
    if not receipt and why == "pending" then return end
    self.dodgeTicket = nil
    if not receipt then self.dodgeQueued = false end
end

function H:queueTravelDodge()
    if not self:dodgeOwed() or self.dodgeQueued or self.dodgeTried or not self:inAir() then return end
    local aim = self:aimDodge(self.jumpTo)
    if not aim then return end
    self.dodgeTried = true
    local sent = self:roll(aim)
    if sent then self.dodgeQueued, self.dodgeTicket = true, sent.ticket end
end

function H:fireTravelDodge()
    if not self:dodgeOwed() then return false end
    if dodging() then
        self.dodgeDone = true
        return true
    end
    if self.dodgeQueued or self:inAir() or self:moved() < 8 then return false end
    local aim = self:aimDodge(Poe.getLocalPlayer():getLocation())
    self.dodgeDone = true
    if not aim or not self:roll(aim) then return false end
    self.dodgeHoldUntil = Poe.now() + DODGE_HOLD_MS
    self.reason = "dodge after travel"
    return true
end

function H:waitsForDodge()
    if not self:dodgeOwed() or (self.jumpMoved or 0) < 8 then return false end
    local now = Poe.now()
    self.dodgeWaitAt = self.dodgeWaitAt or now
    if self:aimDodge(Poe.getLocalPlayer():getLocation()) and now <= self.dodgeWaitAt + DODGE_WAIT_MS then return true end
    self.dodgeDone = true
    return false
end

function H:observeTravel(requested)
    local idle = self.travelIdle
    if not idle and not requested then return false end
    local seconds = tonumber(self.settings.unstuckSeconds) or 0
    if self.item.enabled == false or seconds <= 0 then
        self.travelIdle = nil
        return false
    end
    local now, paused, version = State.combatTime()
    local player = not paused and State.areaReady() and Poe.getLocalPlayer() or nil
    local actor = State.actorId(player)
    if not actor or busy_with() then
        self.travelIdle = nil
        return false
    end
    local origin, area = player:getLocation(), State.area()
    if idle and (idle.area ~= area or idle.actor ~= actor or idle.version ~= version or now - idle.last > TRAVEL_GAP_MS or idle.from:getDistanceXY(origin) >= 2) then
        self.travelIdle, idle = nil, nil
    end
    if not requested then return false end
    if not idle then
        idle = { from = origin, since = now, area = area, actor = actor, version = version, retryAt = 0 }
        self.travelIdle = idle
    end
    idle.last = now
    return now - idle.since >= seconds * 1000 and not in_town() and not Poe.isHideout()
end

function H:onPulse()
    self:observeTravel(false)
    self:refreshRange()
    self:pollDodge()
    if self.jumpWant <= 0 or self:inAir() then return end
    local moved, wanted = self:moved(), self.jumpWant
    self:clearJump()
    self.jumpMoved, self.landedAt = moved, Poe.now()
    if moved + 4 < wanted then
        self.reason = ("short %.0f/%.0f"):format(moved, wanted)
        self.nextTryAt = math.max(self.nextTryAt, Poe.now() + SHORT_LAND_SETTLE_MS)
    else
        self.reason = "landed"
    end
end

function H:onSkillExecute()
    self:super():onSkillExecute()
    self.travelIdle = nil
    self.sawAction, self.sawActionId = true, true
end

function H:shouldPreventMovement(target)
    return self:inAir()
end

function H:getActionFlag()
    return JUMP_FLAG
end

function H:getCurrentMaxSkillDistance()
    if self.settings.useAsAttack ~= true then return 0, self.settings.canFly end
    return self.settings.maxRange or 0, self.settings.canFly
end

function H:travelReachedDestination(destination)
    if self:jumping() then return false end
    local player = Poe.getLocalPlayer()
    return not player or not destination or player:getLocation():getDistanceXY(destination) < 10
end

function H:stopTravel()
    self.travelIdle = nil
    self:clearStaleLock()
    if not self:inAir() then self.jumpUntil = 0 end
end

function H:unstuckSpot(origin, locations)
    local reach = math.min(40, self.settings.maxRange)
    if reach < 10 then return nil end
    local enemies = {}
    for _, mob in ipairs(Poe.getPotentialCombatTargets()) do
        if mob:isAlive() then enemies[#enemies + 1] = mob:getLocation() end
    end
    local on_path = self.settings.usePathfinding and self.settings.onPathOnly
    local rotation = math.random() * 2 * math.pi
    for i = 1, UNSTUCK_SAMPLES do
        local spot
        if on_path then
            if not locations or not locations[i] then return nil end
            spot = rounded(locations[i].X, locations[i].Y)
        else
            local angle, radius = rotation + i * 2 * math.pi / UNSTUCK_SAMPLES, reach * (0.5 + 0.5 * math.random())
            spot = rounded(origin.X + radius * math.cos(angle), origin.Y + radius * math.sin(angle))
        end
        local distance = origin:getDistanceXY(spot)
        if distance >= 10 and distance <= reach and safe_ground(spot) and self:canLand(spot) then
            local clear = true
            for _, loc in ipairs(enemies) do
                if loc:getDistanceXY(spot) < self.settings.dodgeSafeRadius then
                    clear = false
                    break
                end
            end
            if clear then return spot end
        end
    end
    return nil
end

function H:unstuck(origin, locations)
    local idle = self.travelIdle
    if idle.last < idle.retryAt then return false end
    idle.retryAt = idle.last + TRAVEL_GAP_MS
    if State.busy() or State.attackBlock() then return self:result(false, "waits for another skill") end
    if Poe.now() < self.nextTryAt or not self:baseCanUse(nil) then return self:result(false, "on cooldown") end
    local spot = self:unstuckSpot(origin, locations)
    if not spot then return self:result(false, "no safe landing") end
    return self:startJump(spot, "unstuck")
end

function H:pathSpot(origin, locations, costs)
    if not self.settings.onPathOnly then return self:getBestLocationAlongPath(locations, costs) end
    local least = self:minHop()
    for i = #locations, 1, -1 do
        local wp = locations[i]
        local distance = origin:getDistanceXY(wp)
        if distance >= least and distance <= self.settings.maxRange and self:canLand(rounded(wp.X, wp.Y)) then return wp, costs[i] end
    end
    return nil, math.huge
end

function H:minHop()
    return self.settings.canBeShorter and (self.settings.minRange or 0) or self.settings.maxRange - 10
end

function H:travelSpot(origin, destination, locations, costs)
    if not self.settings.usePathfinding then
        local spot = self:getTravelPosition(destination)
        if not spot or not self:canLand(spot) then return nil, "no landing on the line" end
        if origin:getDistanceXY(spot) < self:minHop() - 1 then return nil, "min range" end
        return spot
    end
    if #locations == 0 then return nil, "no path" end
    local now = Poe.now()
    if now < self.sampleAt then return nil, self.reason end
    self.sampleAt = now + SAMPLE_MS
    local spot, cost = self:pathSpot(origin, locations, costs)
    if not spot then return nil, "no path spot" end
    if origin:getDistanceXY(spot) < math.max(1, self:minHop() - 1) then return nil, "min range" end
    if costs[1] + origin:getDistanceXY(locations[1]) - cost < (self.settings.minGain or 0) then return nil, "min gain" end
    return spot
end

function H:travel(destination, locations, costs)
    local player = Poe.getLocalPlayer()
    if not player or not destination then return false end
    local stalled = self:observeTravel(true)
    self.travelPath, self.travelDest = locations, destination
    self:clearStaleLock()
    if self:dodgeOwed() and dodging() then self.dodgeDone = true end
    if self.dodgeHoldUntil > Poe.now() or dodging() then return true end
    if self:jumping() then
        self:queueTravelDodge()
        return true
    end
    if self:fireTravelDodge() or self:waitsForDodge() then return true end
    if in_town() then return (self:result(false, "in town")) end
    if self.settings.respectAgility and self:hasAgility() then return (self:result(false, "agility")) end
    local block = self:startBlock()
    if block and not stalled then return (self:result(false, block)) end
    if self:nearEnemies() then return (self:result(false, "near enemies")) end
    local origin = player:getLocation()
    if stalled then return (self:unstuck(origin, locations)) end
    local ok, why = self:baseCanUse(nil)
    if not ok then return (self:result(false, why)) end
    local spot, reason = self:travelSpot(origin, destination, locations or {}, costs or {})
    if not spot then return (self:result(false, reason)) end
    return (self:startJump(spot, "travel"))
end

function H:inCombat(range)
    for _, mob in ipairs(Poe.getPotentialCombatTargets()) do
        if mob:isAlive() and mob:getDistanceToPlayer() <= range then return true end
    end
    return false
end

function H:prefire(location)
    if not location then return false end
    if self:startBlock() then return false end
    if self.prefiredAt then
        if Poe.now() < self.prefiredAt + PREFIRE_ENGAGED_MS or self:inCombat(self.settings.maxRange) then return (self:result(false, "already engaged")) end
        self.prefiredAt = nil
    end
    if self:inCombat(30) then return (self:result(false, "in combat")) end
    local ok, why = self:baseCanUse(nil)
    if not ok then return (self:result(false, why)) end
    if not self:isInRange(location, self.settings.maxRange, true, self.settings.canFly) then return (self:result(false, "out of range")) end
    if not self.settings.useAsAttack and Poe.getLocalPlayer():getLocation():getDistanceXY(location) < self.settings.prefireMinRange then
        return (self:result(false, "min range"))
    end
    local started = self:use(nil, location, "prefire")
    if started then self.prefiredAt = Poe.now() end
    return started
end

function H:landingRadius()
    local radius = self:getStat("active_skill_area_of_effect_radius")
    return radius > 0 and radius or 27
end

function H:attackSpot(target)
    if not target or not target:isAlive() then return nil end
    local origin, location = Poe.getLocalPlayer():getLocation(), target:getLocation()
    local distance, reach = origin:getDistanceXY(location), self.settings.maxRange
    if distance <= reach then return location end
    if distance - reach > self:landingRadius() + target:getObjectSize() then return nil end
    local spot = origin:towards(location, reach)
    return rounded(spot.X, spot.Y)
end

function H:wantsEscape()
    return self.settings.useAsDodge == true and Poe.getLocalPlayer():getHpPercentage() <= self.settings.hpThreshold
end

function H:dodgeSpot()
    local origin = Poe.getLocalPlayer():getLocation()
    local reach, safe = self.settings.maxRange, self.settings.dodgeSafeRadius
    local enemies = {}
    for _, mob in ipairs(Poe.getPotentialCombatTargets()) do
        if mob:isAlive() and mob:getDistanceToPlayer() <= reach + self.settings.dodgeEnemyRange then enemies[#enemies + 1] = mob:getLocation() end
    end
    if #enemies == 0 then return nil end
    local best, best_score = nil, -math.huge
    for angle = 0, 345, 15 do
        local spot = Poe.Loc(math.floor(origin.X + reach * math.cos(math.rad(angle))), math.floor(origin.Y + reach * math.sin(math.rad(angle))))
        local closest, total = math.huge, 0
        for _, loc in ipairs(enemies) do
            local distance = loc:getDistanceXY(spot)
            total += distance
            closest = math.min(closest, distance)
        end
        local score = math.min(closest, safe) * 4 + total / #enemies
        if closest >= safe and score > best_score and self:canLand(spot) then best, best_score = spot, score end
    end
    return best
end

function H:canUse(target)
    local block = self:startBlock()
    if block then return self:result(false, block) end
    if self:wantsEscape() then
        local ok, why = self:baseCanUse(nil)
        if ok and self:dodgeSpot() then return self:result(true, "leaping away") end
        if not self.settings.useAsAttack then return self:result(false, why or "no dodge spot") end
    end
    if not self.settings.useAsAttack then return self:result(false, "attack disabled") end
    if target == nil then return self:result(false, "no target") end
    local ok, why = self:baseCanUse(target)
    if not ok then return self:result(false, why) end
    if target:getRarity() < self.settings.attackMinRarity then return self:result(false, "target rarity too low") end
    local spot = self:attackSpot(target)
    if not spot then return self:result(false, "target out of range") end
    if not self:canLand(spot) then return self:result(false, "landing not walkable") end
    return self:result(true, "ready")
end

function H:use(target, location, kind)
    if not kind and self:wantsEscape() then
        local escape = self:dodgeSpot()
        if escape and self:startJump(escape, "escape") then return true end
    end
    local spot = location
    if location and self.settings.useAsAttack then
        local best, best_distance = nil, math.huge
        for _, mob in ipairs(Poe.getPotentialCombatTargets()) do
            if mob:isAlive() and (kind ~= "prefire" or mob:getRarity() >= self.settings.attackMinRarity) then
                local distance = mob:getLocation():getDistanceXY(location)
                if distance < best_distance then best, best_distance = mob, distance end
            end
        end
        if best and best_distance <= self.settings.prefireAttackRadius then spot = self:attackSpot(best) or spot end
    elseif target and self.settings.useAsAttack then
        spot = self:attackSpot(target)
    end
    if not spot then return (self:result(false, "no spot")) end
    return (self:startJump(spot, kind or target and "attack" or "jump"))
end

function H:useAt(location)
    return self:use(nil, location)
end

function H:updateTarget(target)
    if self:jumping() then self:queueTravelDodge() end
end

function H:debugText()
    if self.jumpStart > 0 then return ("%s leap, %.0f of %.0f cells"):format(self.jumpKind, (self:moved()), self.jumpWant) end
    return tostring(self.reason or "idle")
end

return H
