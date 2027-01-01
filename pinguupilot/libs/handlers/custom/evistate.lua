local Poe = require("poe")

local State = {}

State.rows = function() return {} end
State.CANCEL_GRACE_MS = 100

local UNSPENT_RELEASE_GRACE_MS = 600
local ENGAGE_GRACE_MS, ENGAGE_MAX_WAIT_MS = 150, 750
local ICE_PATH = "Metadata/Effects/Spells/monsters_effects/monster_mods/ice/explode_on_death/ao/ice_beacons.ao"
local FLAIL_PATH = "Metadata/Effects/Spells/monsters_effects/League_Delirium/Demons/LightningElectricFlail/electrical_hit.ao"

local last, was_paused = nil, false
local spent, resumed = 0, 0

function State.combatTime(at)
    local now = at or Poe.now()
    if now ~= last then
        local input = core.input.get_state()
        local paused = input ~= nil and input.game_paused == true
        if not paused then
            if was_paused then
                resumed += 1
            elseif last then
                spent += math.max(0, now - last)
            end
        end
        last, was_paused = now, paused
    end
    return spent, was_paused, resumed
end

function State.find(name)
    for _, row in ipairs(State.rows()) do
        if row.shortName == name and row.item.enabled ~= false then return row end
    end
    return nil
end

function State.area()
    return Poe.cached("evistate:area", function()
        local area = core.object_manager.get_current_area()
        return area and (area:get_instance_id() or area:get_id())
    end)
end

function State.areaReady()
    return core.get_stage() == core.stage.IN_GAME and core.is_loading() ~= true and State.area() ~= nil
end

function State.animation(actor)
    if not actor then return nil end
    local ok, a = pcall(actor.e.get_animation, actor.e)
    return ok and type(a) == "table" and a or nil
end

function State.actorId(actor)
    if actor and actor:isCurrentlyLiveObject() then return actor:getActorId() end
    return nil
end

function State.canTarget(actor)
    if not State.actorId(actor) then return false, "no live target" end
    if not actor:isHostile() or actor.e:is_targetable() ~= true then return false, "invalid attack target" end
    if actor.e:cannot_be_damaged() == true then return false, "target immune" end
    return true
end

function State.readFrenzy(player)
    if not player then return nil end
    return math.max(player:getBuffCharges("frenzy_charge"), player:getFrenzyCharges())
end

function State.charges()
    return State.readFrenzy(Poe.getLocalPlayer()) or 0
end

function State.need(evis, engage)
    local minimum = math.max(1, evis and evis:getStat("active_skill_requires_X_frenzy_charges") or 0)
    local configured = (evis or engage).settings.minFrenzy or 1
    if evis and engage and engage.settings.partialFrenzy == true and engage.settings.detectDry ~= false and (engage._partialUntil or 0) > State.combatTime() then
        configured = engage.settings.partialMinimum or 1
    end
    return math.max(minimum, math.min(10, math.floor(configured)))
end

function State.resourceRisk(pool, life, shield, loss, stationary)
    if pool < 45 and shield and shield <= 10 and loss >= 15 then return "shield_collapse" end
    if pool < 45 and life < 65 and (pool < 28 or loss >= 6) then return "low_life" end
    if stationary then return "stationary_loss" end
    return nil
end

function State.flailWindow(pool, loss, shield, animation)
    return pool < 75 and loss >= 20 and shield ~= nil and shield <= 60 and type(animation) == "string" and animation:match("^flinch_heavy_") ~= nil
end

function State.flailCluster(from)
    local hits = {}
    for _, effect in ipairs(Poe.getActorsByAnimatedMetaPath(FLAIL_PATH)) do
        local loc = effect:getLocation()
        if from:getDistanceXY(loc) <= 10 then
            hits[#hits + 1] = { X = loc.X, Y = loc.Y }
            if #hits == 3 then return hits end
        end
    end
    return nil
end

function State.stalledWalk(reason, stalled, animation, from, dest)
    if not stalled or reason ~= "shield_collapse" and reason ~= "low_life" or type(animation) ~= "string" or not from or not dest then return false end
    if not animation:match("^walk_") and not animation:match("^jog_") then return false end
    return (from.X - dest.X) ^ 2 + (from.Y - dest.Y) ^ 2 <= 100
end

function State.iceBeacons()
    local found = nil
    for _, actor in ipairs(Poe.getActorsByAnimatedMetaPath(ICE_PATH)) do
        local a = State.animation(actor)
        local loc = actor:getLocation()
        local duration = a and tonumber(a.clip_duration_s)
        local position = a and tonumber(a.position_s) and a.position_s - (tonumber(a.clip_start_s) or 0)
        if duration and position then
            found = found or {}
            found[#found + 1] = { X = loc.X, Y = loc.Y, position = position, duration = duration }
        end
    end
    return found
end

local function approaches(from, dx, dy, len2, b, dist2, radius)
    local dot = (b.X - from.X) * dx + (b.Y - from.Y) * dy
    if dot <= 0 then return false end
    local t = math.min(1, dot / len2)
    return dist2 - t * (2 * dot - t * len2) <= radius * radius
end

local function ice_margin(b, dist2)
    if not b.duration or b.duration <= 0 or not b.position or b.position > b.duration then return nil end
    if b.position >= b.duration * 0.75 then return 20 end
    if dist2 <= 24 * 24 and b.position >= b.duration * 0.70 then return 10 end
    return nil
end

function State.iceRoute(from, to, beacons)
    if not beacons or not from or not to then return nil end
    local dx, dy = to.X - from.X, to.Y - from.Y
    local len2 = dx * dx + dy * dy
    if len2 == 0 then return nil end
    for _, b in ipairs(beacons) do
        local dist2 = (b.X - from.X) ^ 2 + (b.Y - from.Y) ^ 2
        local margin = dist2 <= 32 * 32 and ice_margin(b, dist2)
        if margin and approaches(from, dx, dy, len2, b, dist2, margin) then return b end
    end
    return nil
end

function State.iceDetour(from, to, beacons, project)
    local dx, dy = to.X - from.X, to.Y - from.Y
    local length = math.sqrt(dx * dx + dy * dy)
    if length == 0 then return nil end
    local best, score = nil, nil
    for _, side in ipairs({ 1, -1, 0.707, -0.707, 0 }) do
        local back = math.sqrt(1 - side * side)
        local point = project(math.floor(from.X + 26 * (dy * side - dx * back) / length), math.floor(from.Y + 26 * (-dx * side - dy * back) / length))
        if point then
            local x, y = point.X - from.X, point.Y - from.Y
            local len2, clearance = x * x + y * y, 40 * 40
            for _, b in ipairs(beacons) do
                local d = (b.X - from.X) ^ 2 + (b.Y - from.Y) ^ 2
                local margin = ice_margin(b, d)
                if margin then
                    if len2 > 0 and approaches(from, x, y, len2, b, d, margin) then
                        clearance = 0
                        break
                    end
                    clearance = math.min(clearance, (b.X - point.X) ^ 2 + (b.Y - point.Y) ^ 2)
                end
            end
            local value = math.sqrt(clearance) - 10 * back
            if len2 >= 100 and clearance > 20 * 20 and (not score or value > score) then best, score = point, value end
        end
    end
    return best
end

function State.recheckPack(gap, age, duration, moved, stab, preferred, base, rarity)
    return gap == true and moved == true and age ~= nil and age >= 0 and duration ~= nil and duration > 0 and age <= math.min(200, duration / 2)
        and stab ~= nil and preferred ~= nil and base ~= nil and preferred ~= stab and base ~= stab and (rarity == 0 or rarity == 1)
end

function State.deadIdle(c, elapsed)
    return c.aim == "actor" and c.deadSince and c.deadSince <= c.duration and elapsed - c.deadSince >= 2 * State.CANCEL_GRACE_MS
        and c.counterUnchanged and not c.counterLast and c.usesDelta == 0 and c.frenzy and c.frenzy > 0 and c.lastFrenzy == c.frenzy
        and not c.slotFirst and not c.confirmed and not c.execute and not c.spent and not c.lastHit and not c.lastHop
        and not c.consumedRise and not c.resumeAt and not c.competingLast and not c.interrupt and not c.swap
end

function State.unspentDecision(c, elapsed, current)
    if current then
        local signal = math.max(c.confirmed or 0, c.lastExec or 0, c.sequenceAt or 0, c.resumeAt or 0, c.lastHit or 0, c.lastHop or 0, c.counterLast or 0)
        local timeout = (1 + c.baseStrikes) * c.duration + UNSPENT_RELEASE_GRACE_MS
        if c.execute and c.usesDelta >= 2 then timeout = math.max(3 * c.duration, UNSPENT_RELEASE_GRACE_MS) end
        local repeating = c.execCount >= 3 or c.execCount == 2 and elapsed - c.lastExec >= math.max(2 * c.duration, UNSPENT_RELEASE_GRACE_MS)
        local stuck = nil
        if c.confirmed and not c.release and (elapsed - signal >= timeout or repeating) then stuck = repeating and "repeat_without_spend" or "stalled_without_spend" end
        return "windup", nil, stuck
    end
    local edge = math.max(c.slotLast or 0, c.actionEnd or 0, c.lastExec or 0)
    local resume = c.resumeAt and c.resumeAt + State.CANCEL_GRACE_MS or 0
    local unlock = math.max(edge, c.absentSince) + UNSPENT_RELEASE_GRACE_MS
    local settle = math.max(edge + math.max(UNSPENT_RELEASE_GRACE_MS + State.CANCEL_GRACE_MS, 2 * c.duration), (c.counterLast or 0) + c.duration, resume)
    local release, guard, finish = nil, nil, nil
    if c.deadIdle and not c.confirmed and not c.execute and c.execCount == 0 and not c.slotLast and not c.counterLast and not c.competingLast and not c.resumeAt then
        settle = math.min(settle, c.duration + State.CANCEL_GRACE_MS)
    end
    if c.confirmed then
        settle = math.max(settle, unlock + State.CANCEL_GRACE_MS)
        if not c.release and c.execCount >= 2 then release = "repeat_cleared" end
    end
    if not c.guardEnd and elapsed >= resume then
        if c.confirmed and elapsed >= unlock then
            guard = "no_spend"
        elseif not c.confirmed and c.competingLast and elapsed - c.competingLast >= State.CANCEL_GRACE_MS then
            guard = "unconfirmed_competing_action"
        end
    end
    if elapsed >= settle then finish = c.confirmed and "no_spend" or "unconfirmed" end
    return c.confirmed and "settling" or "pending", settle, nil, release, guard, finish, c.confirmed and edge or c.competingLast
end

function State.busy()
    local evis = State.find("[S] Eviscerate")
    return evis ~= nil and (evis:chainHeld() or evis:chainCurrent()) == true
end

local ATTACKS = {
    Offensive = true, ["[S] Dagger"] = true, ["[S] Bloodstalker"] = true, ["[S] Duplicity"] = true, ["[S] Galvanic Shards"] = true, ["[S] Gas Arrow"] = true,
    ["[S] Ice Shot"] = true, ["[S] Poisonburst Arrow"] = true, ["[S] Stormblast Bolts"] = true, ["[S] Toxic Growth"] = true,
}

local function guard(row)
    local can_use, use = row.canUse, row.use
    row.canUse = function(self, ...)
        if State.busy() then return false, "Eviscerate running" end
        return can_use(self, ...)
    end
    row.use = function(self, ...)
        if State.busy() then return end
        return use(self, ...)
    end
    row._evisGuard = true
end

function State.protect(evis)
    if evis.item.enabled == false then return end
    for _, row in ipairs(State.rows()) do
        if ATTACKS[row.shortName] and not row._evisGuard then guard(row) end
    end
end

function State.engageActive(row)
    return row ~= nil and row:isCurrentAction() == true
end

function State.beginEngage(row, before, uses)
    row._frenzySource = nil
    local duration = row:calculateAnimationDuration()
    local window = ENGAGE_MAX_WAIT_MS
    if duration > 0 then window = math.min(window, duration + ENGAGE_GRACE_MS) end
    local now, paused, version = State.combatTime()
    if not paused and type(before) == "number" then row._observedFrenzy = before end
    row._attempt = { id = row.lastUseTick, start = now, before = before, uses = uses, window = window, resumeVersion = version }
end

function State.buffCast()
    local cry = State.find("[S] Infernal Cry")
    if cry and cry:isCasting() then return "cry_active", cry.skillId end
    local shock = State.find("[S] Shock and Awe")
    if shock and State.engageActive(shock) then return "shock_active", shock.skillId end
    local disk = State.find("[S] Sandblast")
    if disk and State.engageActive(disk) then return "sandblast_active", disk.skillId end
    return nil
end

function State.attackBlock()
    local shroud = State.find("[S] Shroud")
    if shroud and shroud:dashPending() then return "shroud_pending", shroud.skillId end
    return State.buffCast()
end

function State.buffReady(row)
    if row.item.enabled == false then return false, "skill is disabled" end
    if not State.areaReady() then return false, "area loading" end
    if not Poe.getLocalPlayer() then return false, "no live player" end
    local now, paused = State.combatTime()
    if paused or State.busy() then return false, "combat held" end
    local evis = State.find("[S] Eviscerate")
    if evis and evis:escaping() then return false, "survival move" end
    local engage = State.find("[S] Engage")
    if engage and State.engageActive(engage) then return false, "Engage active" end
    local block = State.attackBlock()
    if block then return false, block end
    if row._setupArea and row._setupArea == State.area() then
        local elapsed = now - row._setupAt
        local wait = row.lastExecuteTick < row.lastUseTick and 1100 or row._setupDuration
        if elapsed >= 0 and elapsed < wait then return false, "cast pending" end
    end
    if not row:getSkillObject() then return false, "no skill" end
    if not row.runner.ready(row) then return false, "awaiting readiness" end
    return true
end

function State.resetEngage(row)
    row._attempt, row._retryAt, row._dry, row._frenzySource = nil, nil, 0, nil
    row._partialUntil, row._observedFrenzy = nil, nil
end

function State.followUp(engage, charges)
    local source = engage and engage._frenzySource
    if not source or engage.item.enabled == false or engage.settings.detectDry == false then return nil end
    local now, paused, version = State.combatTime()
    if paused or version ~= source.version or source.area ~= State.area() or source.id ~= engage.lastUseTick or charges ~= source.charges or now - source.at > 500 then
        engage._frenzySource = nil
        return nil
    end
    return source, now - source.at
end

function State.observeEngage(row, charges)
    if row.item.enabled == false or row.settings.detectDry == false then
        State.resetEngage(row)
        return
    end
    if not State.areaReady() then
        row._observedFrenzy = nil
        return
    end
    local area = State.area()
    if area ~= row._engageArea or not Poe.getLocalPlayer() then
        row._engageArea = area
        State.resetEngage(row)
        return
    end
    if type(charges) ~= "number" then return end
    local now, paused, version = State.combatTime()
    if paused then return end
    local previous = row._observedFrenzy
    row._observedFrenzy = charges
    if row._retryAt and now >= row._retryAt then row._retryAt, row._dry = nil, 0 end
    if row._partialUntil and (now >= row._partialUntil or row.settings.partialFrenzy ~= true) then row._partialUntil = nil end
    local a = row._attempt
    if not a then
        if previous ~= nil and charges > previous then row._dry, row._retryAt, row._partialUntil = 0, nil, nil end
        return
    end
    if a.resumeVersion ~= version then a.resumeVersion, a.resumeAt = version, now end
    local gained = charges > a.before
    local superseded = not gained and State.busy()
    local elapsed = now - a.start
    if not gained and not superseded then
        local executed = row.lastExecuteTick or 0
        if executed >= a.id and executed ~= a.executeTick then a.executeTick, a.executedAt = executed, now end
        if State.engageActive(row) then
            a.lastActive = now
            return
        end
        local latest = math.max(a.lastActive or a.start, a.executedAt or a.start, a.resumeAt or a.start)
        if elapsed < a.window or now - latest < ENGAGE_GRACE_MS then return end
    end
    row._attempt = nil
    if gained then
        row._dry, row._retryAt, row._partialUntil = 0, nil, nil
        if a.targetId then
            row._frenzySource = { id = a.id, target = a.targetId, area = area, at = now, version = version, charges = charges, endOwner = a.endOwner }
        end
    elseif not superseded and (a.executedAt or a.lastActive) then
        row._dry = (row._dry or 0) + 1
        if row._dry >= math.max(1, row.settings.dryLimit or 3) then
            row._retryAt = now + math.max(1, row.settings.retryMs or 1500)
            if row.settings.partialFrenzy == true then row._partialUntil = now + math.max(1, row.settings.partialWindowMs or row.settings.retryMs or 1500) end
        end
    end
end

return State
