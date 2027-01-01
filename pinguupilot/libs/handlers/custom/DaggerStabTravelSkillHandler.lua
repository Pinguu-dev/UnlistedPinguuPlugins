local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")

local STAB, DUAL_STAB = "player_melee_dagger", "player_melee_dagger_dagger"
local STEER_MS, DEMAND_MS, RETRY_MS, SWAP_MS, LINKS_MS = 30, 350, 750, 1800, 1000
local REACH, REFRESH_AT, ARRIVED, STAB_REACH = 40, 18, 5, 7
local HOLD_REACH, HOLD_END = 21, 15
local LEAST_TIMEOUT_MS = 700
local MOVE_FLAG = 0x0400
local WALK_ENDED = { arrived = true, cancelled = true, failed = true, releasing = true }

local owner = nil
local links = { at = -math.huge, list = {} }

local H = SkillHandler:extend()

H.shortName = "[S] Dagger Travel"
H.description = "Travels with moving Dagger Stabs instead of walking, with a single dagger on weapon set 1. Travel only, it does not attack."
H.manualOnly = true

H:setCanHandle(function(info)
    return info.id == STAB
end)

H.settings = {
    holdStab = true,
    minTravel = 12,
    combatRange = 35,
}

H.settingLabels = { holdStab = "Hold Stab (off: walk between single Stabs)", minTravel = "Min travel distance (Hold Stab needs at least 15)", combatRange = "Stop near a combat target within (0 = never)" }

function H:setup()
    self.reason = "idle"
end

local function rounded(x, y)
    return Poe.Loc(math.floor(x + 0.5), math.floor(y + 0.5))
end

local function along(origin, point, reach)
    local distance = origin:getDistanceXY(point)
    local scale = distance > 0 and math.min(1, reach / distance) or 1
    return rounded(origin.X + (point.X - origin.X) * scale, origin.Y + (point.Y - origin.Y) * scale)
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

local function in_town()
    return Poe.cached("sh_town", function()
        local area = core.object_manager.get_current_area()
        return area ~= nil and area:is_town() == true
    end) == true
end

local function offmesh(point)
    local now = Poe.now()
    if now - links.at >= LINKS_MS or now < links.at then
        links.at, links.list = now, core.nav.get_links() or {}
    end
    for _, link in ipairs(links.list) do
        if math.abs(link.from.x - point.X) <= 1 and math.abs(link.from.y - point.Y) <= 1 then return true end
        if not link.one_way and math.abs(link.to.x - point.X) <= 1 and math.abs(link.to.y - point.Y) <= 1 then return true end
    end
    return false
end

local function reachable(loc)
    local ok = core.nav.is_reachable(loc:grid(), 0)
    if ok == nil then return S.walkable(loc.X, loc.Y) end
    return ok
end

local function waypoint(origin, destination, path, reach)
    if S.highDanger(origin) then return nil, "danger" end
    local best = nil
    for _, point in ipairs(path and #path > 0 and path or { destination }) do
        if offmesh(point) then break end
        local distance = origin:getDistanceXY(point)
        if distance >= ARRIVED then
            local aim = along(origin, point, reach)
            if not Poe.hasLineOfSight(origin, aim, false) or S.highDanger(aim) then break end
            best = aim
            if distance >= reach then break end
        end
    end
    if best and reachable(best) then return best end
    return nil, "no clear waypoint"
end

local function refresh_move(origin, previous, aim)
    if previous:getDistanceXY(aim) < 3 then return false end
    local remaining, ahead = origin:getDistanceXY(previous), origin:getDistanceXY(aim)
    if remaining <= REFRESH_AT then return true end
    local dot = (previous.X - origin.X) * (aim.X - origin.X) + (previous.Y - origin.Y) * (aim.Y - origin.Y)
    return dot < 0.94 * remaining * ahead or ahead < remaining - 3
end

local function combat_block()
    if State.busy() then return "Eviscerate" end
    local evis = State.find("[S] Eviscerate")
    if evis and evis:escaping() then return "survival move" end
    local engage = State.find("[S] Engage")
    if engage and engage._attempt then return "Engage pending" end
    return (State.attackBlock())
end

local function same_player(h, player)
    return player ~= nil and player:isAlive() and State.area() == h.area and player:getActorId() == h.actor
end

local function context_at(loc)
    local world = core.nav.grid_to_world(loc.X, loc.Y)
    if not world then return nil end
    local ctx = core.combat.get_context({ unattended = true })
    if not ctx then return nil end
    return world, ctx
end

local function walk_to(h, aim)
    local world, ctx = context_at(aim)
    if not world then return false end
    if h.walk then
        local request = core.movement.update_request(h.walk, world, ctx)
        if request and not WALK_ENDED[request.state] then return true end
        core.movement.release_request(h.walk)
        h.walk = nil
    end
    local sent = core.combat.move_to(world, ctx, { flags = MOVE_FLAG })
    if not sent or sent.state == "failed" or sent.state == "cancelled" then return false end
    h.walk, h.walked = sent.handle, true
    return true
end

local function stop_walk(handle)
    if handle then
        core.movement.release_request(handle)
        return
    end
    local move = Poe.findSkill("move")
    local key = move and (move.skill_key or move.instance_id)
    if key then
        core.combat.release_skill(key, { queued = true })
    else
        core.combat.stop_action({ skill = "Move", queued = true })
    end
end

function H:slots()
    local player = Poe.getLocalPlayer()
    local state = player and S.actionState(player.e)
    if not state then return { moving = false } end
    local top = state.busy ~= false and slot_name(state) or nil
    local out = { stab = false, other = nil, move = false, moving = state.moving == true }
    for _, name in ipairs({ slot_name(state.current) or top or "", slot_name(state.pathing) or "" }) do
        if is_move(name) then
            out.move = true
        elseif name == STAB or name == top and name ~= DUAL_STAB and self:isCurrentAction() then
            out.stab = true
        elseif name ~= "" then
            out.other = name
        end
    end
    return out
end

function H:holdsStab()
    return self.settings.holdStab == true
end

function H:startDistance()
    local least = math.clamp(tonumber(self.settings.minTravel) or 12, 5, 100)
    return self:holdsStab() and math.max(HOLD_END, least) or least
end

function H:getCurrentMaxSkillDistance()
    return 0, false
end

function H:canUse(target)
    return false, "travel only"
end

function H:use(target, location)
end

function H:isChannelingSkill()
    return self.hold ~= nil and self.hold.held
end

function H:shouldPreventMovement(target)
    return self.hold ~= nil
end

function H:getActionFlag()
    return MOVE_FLAG
end

function H:needsPathfinding()
    return self.item.enabled ~= false and self:getActiveSkillId() == STAB
end

function H:travelReachedDestination(destination)
    if self.hold then return false end
    if not destination then return true end
    local player = Poe.getLocalPlayer()
    return not player or player:getLocation():getDistanceXY(destination) < self:startDistance()
end

function H:release(reason)
    local h = self.hold
    if not h then return end
    self.hold = nil
    if owner == self then owner = nil end
    self.nextActionInitiatedByThis, self.thisActionInitiatedByThis = false, false
    self.reason, self.last = reason, h
    if h.walk then stop_walk(h.walk) end
    if not State.areaReady() or not same_player(h, Poe.getLocalPlayer()) then return end
    if h.presses > 0 then core.combat.release_skill(h.skill, { queued = true }) end
    if h.walked and not h.walk and not self:slots().other then stop_walk(nil) end
end

function H:refuse(reason)
    if self.hold then
        self:release(reason)
    else
        self.reason = reason
    end
    return false
end

function H:onSkillExecute()
    local h = self.hold
    if not h or h.presses == 0 or h.skill ~= self.skillId then
        self.nextActionInitiatedByThis, self.thisActionInitiatedByThis = false, false
        return
    end
    self.prevExecuteTick, self.lastExecuteTick = self.lastExecuteTick, Poe.now()
    self.nextActionInitiatedByThis, self.thisActionInitiatedByThis = false, true
    h.executes += 1
    h.waitUntil = 0
end

function H:pendingUse()
    return self.lastUseTick > 0 and self.lastExecuteTick < self.lastUseTick and Poe.now() - self.lastUseTick < LEAST_TIMEOUT_MS
end

function H:observe(h, player, now)
    local slots = self:slots()
    local set = Poe.activeWeaponSet()
    if slots.other or slots.stab and h.presses == 0 then return "other action" end
    if set ~= nil and set ~= 1 then return "weapon changed" end
    if not self:getSkillObject() or self:getActiveSkillId() ~= STAB then return "skill changed" end
    local block = combat_block()
    if block then return block end
    local loc = player:getLocation()
    h.ms = now - h.start
    if h.ms >= 200 then h.speed = math.floor(h.origin:getDistanceXY(loc) * 1000 / h.ms + 0.5) end
    if loc:getDistanceXY(h.progress) >= 3 then h.progress, h.progressAt = loc, now end
    if slots.stab then h.lastStab, h.seen = now, true end
    if h.held and h.seen and slots.move and not slots.stab then return "movement resumed" end
    if now - h.lastStab >= h.timeout then return "Stab missing", true end
    if now - h.progressAt >= h.timeout then return "stuck", true end
    return nil
end

function H:onPulse()
    local h = self.hold
    if not h then return end
    local now, paused, version = State.combatTime()
    local player = State.areaReady() and Poe.getLocalPlayer() or nil
    if not same_player(h, player) then return self:release("player or area changed") end
    if paused then return end
    if version ~= h.version or self.item.enabled == false or self.skillId ~= h.skill or now - h.request >= DEMAND_MS and now >= h.waitUntil then
        return self:release("travel interrupted")
    end
    local reason, retry = self:observe(h, player, now)
    if reason then
        if retry then self.retryAt = now + RETRY_MS end
        self:release(reason)
    end
end

function H:updateTarget(target)
    if not State.areaReady() then return end
    local now, paused = State.combatTime()
    if paused then return end
    local range = math.clamp(tonumber(self.settings.combatRange) or 0, 0, 120)
    if range > 0 and State.actorId(target) and target:getDistanceToPlayer() <= range then
        self.combatUntil = now + DEMAND_MS
        self:release("combat target")
    else
        self.combatUntil = nil
    end
end

function H:stopTravel()
    self:release("travel stopped")
end

function H:press(h, spot, now)
    if not self:startAction(nil, spot) then return false end
    self:onUse()
    h.presses += 1
    h.pressedAt, h.waitUntil = now, now + LEAST_TIMEOUT_MS
    return true
end

function H:steerRefused(h, why)
    local text = tostring(why)
    if text:find("^no_channel") or text:find("^unsupported") then h.again = true end
end

function H:steer(h, aim, now)
    if h.ticket then
        local receipt, why = core.combat.poll_action(h.ticket)
        if not receipt and why == "pending" then return end
        h.ticket = nil
        if receipt then
            h.aim = h.asked
            h.updates += 1
        else
            self:steerRefused(h, why)
        end
    end
    if h.aim:getDistanceXY(aim) < 1.5 then return end
    if h.again then
        if now - h.pressedAt < h.pressGap or self:pendingUse() then return end
        if self:press(h, aim, now) then h.again, h.aim = false, aim end
        return
    end
    local world, ctx = context_at(aim)
    if not world then return end
    local sent, why = core.combat.update_action(h.skill, { x = world.x, y = world.y, z = world.z }, ctx)
    if sent then
        h.asked, h.ticket = aim, sent.ticket
    else
        self:steerRefused(h, why)
    end
end

function H:walkAndStab(h, origin, aim, slots, now)
    if slots.stab then return end
    local walking = slots.move or slots.moving
    if refresh_move(origin, h.aim, aim) or not walking and now - h.moveAt >= 220 then
        if walk_to(h, aim) then h.moveAt, h.aim = now, aim end
    elseif walking and now - h.moveAt >= STEER_MS and now - h.pressedAt >= h.pressGap and not self:pendingUse() and self.runner.ready(self) then
        self:press(h, along(origin, aim, STAB_REACH), now)
    end
end

function H:swapping(now)
    local want = self.item.set
    if want == nil or Poe.activeWeaponSet() == want then
        self.swapAt = nil
        return false
    end
    self.swapAt = self.swapAt or now
    if now - self.swapAt < SWAP_MS then return true end
    self.swapAt, self.retryAt = nil, now + RETRY_MS
    return false
end

function H:begin(player, origin, aim, now, version)
    local set = Poe.activeWeaponSet()
    if self.item.set == 1 and set ~= nil and set ~= 1 then
        self:startAction(nil, aim)
        self.reason = "swapping to weapon set 1"
        return self:swapping(now)
    end
    self.swapAt = nil
    local held = self:holdsStab()
    if held and not self.runner.may(self) then return self:refuse("no time before the next hit") end
    local swing = self:calculateAnimationDuration()
    if not (swing > 0 and swing < 2000) then swing = 250 end
    local timeout = math.max(LEAST_TIMEOUT_MS, 2 * swing)
    local h = {
        skill = self.skillId, actor = player:getActorId(), area = State.area(), version = version, held = held,
        start = now, request = now, steer = now, lastStab = now, progressAt = now, moveAt = now, waitUntil = now,
        origin = origin, progress = origin, aim = aim, timeout = timeout, pressGap = math.max(60, swing * 0.7),
        presses = 0, pressedAt = -math.huge, executes = 0, updates = 0, ms = 0, again = false, seen = false,
    }
    self.hold = h
    local started
    if held then
        stop_walk(nil)
        started = self:press(h, aim, now)
    else
        started = walk_to(h, aim)
    end
    if not started then
        self.hold, self.retryAt = nil, now + RETRY_MS
        self.reason = held and "Stab refused" or "cannot walk"
        return false
    end
    owner = self
    self.reason = held and "holding Stab" or "walking with Stabs"
    return true
end

function H:travel(destination, locations, costs)
    local now, paused, version = State.combatTime()
    if paused then return self.hold ~= nil end
    if owner and owner ~= self then
        if owner.hold and now - owner.hold.request < DEMAND_MS then return false end
        owner = nil
    end
    if self.item.enabled == false or not State.areaReady() then return self:refuse("inactive") end
    if now < (self.retryAt or 0) then return false end
    if now < (self.combatUntil or 0) then return self:refuse("combat target") end
    local player = Poe.getLocalPlayer()
    if not State.actorId(player) then return self:refuse("no live player") end
    if in_town() then return self:refuse("in town") end
    local h = self.hold
    local held = self:holdsStab()
    if h and (h.held ~= held or h.skill ~= self.skillId or not same_player(h, player) or h.version ~= version) then return self:refuse("context changed") end
    local origin = player:getLocation()
    local least = h and (held and HOLD_END or ARRIVED) or self:startDistance()
    if not destination or origin:getDistanceXY(destination) < least then return self:refuse("short hop") end
    local set = Poe.activeWeaponSet()
    if self:getActiveSkillId() ~= STAB or (self.item.set or set or 1) ~= 1 or h and set ~= nil and set ~= 1 then return self:refuse("needs a single dagger on weapon set 1") end
    local block = combat_block()
    if block then return self:refuse(block) end
    local slots = self:slots()
    if slots.other or slots.stab and (not h or h.presses == 0) then return self:refuse("other action") end
    local ok, why = self:baseCanUse(nil, h and { cost = false, cooldown = false } or nil)
    if not ok then return self:refuse(why) end
    if not h and self:pendingUse() then return self:refuse("cooldown") end
    if h and now - h.steer < STEER_MS then
        h.request = now
        return true
    end
    local aim, issue = waypoint(origin, destination, locations, held and HOLD_REACH or REACH)
    if not aim then return self:refuse(issue) end
    if held and origin:getDistanceXY(aim) < HOLD_END - 1 then return self:refuse("short waypoint") end
    if not h then return self:begin(player, origin, aim, now, version) end
    h.request, h.steer = now, now
    if held then
        self:steer(h, aim, now)
    else
        self:walkAndStab(h, origin, aim, slots, now)
    end
    return true
end

function H:debugText()
    local h = self.hold or self.last
    if not h then return tostring(self.reason) end
    return ("%s, %d presses, %d strikes, %s cells/s"):format(tostring(self.reason), h.presses, h.executes, tostring(h.speed or "-"))
end

return H
