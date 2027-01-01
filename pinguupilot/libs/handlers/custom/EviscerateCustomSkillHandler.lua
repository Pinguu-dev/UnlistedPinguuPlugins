local SkillHandler = require("handler")
local Poe = SkillHandler.Poe
local ERarity = SkillHandler.ERarity
local S = require("handlers.custom.shared")
local State = require("handlers.custom.evistate")
local Recovery = require("recovery")

local GRACE_MS = State.CANCEL_GRACE_MS
local CONFIRM_MS, MAX_STOPS, GAP_MS = 250, 2, 500
local MIN_HIT, ZONE_CAP, DEFAULT_ZONE, ZONE_KEEP_MS = 400, 120, 60, 1000
local SAMPLE_MS, HISTORY_MS, SHIELD_WINDOW_MS = 100, 1200, 2100
local RECHECK_MS, NO_TARGET_MS, ACTIVE_MS = 250, 1200, 400
local LINK_KEEP_MS, LINK_NEAR, LOS_KEEP_MS = 2000, 2, 200

local PACK, ENGAGE, LIFE, BALANCED = "Pack center", "Prefer Engage", "Prefer more life", "Balanced"
local GUARDED_STEPS = { ice_beacon = true, flail_burst = true, shield_collapse = true, low_life = true }

local H = SkillHandler:extend()

H.shortName = "[S] Eviscerate"
H.description = "Spends Frenzy Charges to teleport through the enemies in the strike zone. One Eviscerate at a time: it aims at the middle of the pack, waits until the charges are spent and lets go as soon as the strikes stop. Works best with [S] Engage in the same rotation."
H.manualOnly = true
H.holdsInput = true

H:setCanHandle(function(info)
    return info.id == "eviscerate"
end)

H.settings = {
    range = DEFAULT_ZONE,
    rangeAuto = true,
    cancelEmpty = true,
    survival = true,
    stallTarget = true,
    comboTarget = PACK,
    minFrenzy = 1,
    minRarity = ERarity.White,
    sandblastCombo = true,
    sandblastMinRarity = ERarity.Rare,
    engageEndHandoff = true,
}

H.settingLabels = {
    range = "Strike range",
    rangeAuto = "Range from the skill",
    cancelEmpty = "Cancel stalls and the ending",
    survival = "Survival: step to safety (map bot)",
    stallTarget = "Find a target when nothing happens",
    comboTarget = "Target after Engage",
    minFrenzy = "Min Frenzy Charges",
    minRarity = "Min rarity",
    sandblastCombo = "Other rarity while Sandblast is up",
    sandblastMinRarity = "Min rarity with Sandblast",
    engageEndHandoff = "Engage may cut the ending",
}

H.settingOptions = { comboTarget = { PACK, ENGAGE, LIFE, BALANCED } }

local function bot()
    local ok, b = pcall(require, "bot.init")
    return ok and type(b) == "table" and b or nil
end

local function piloted()
    local b = bot()
    return b ~= nil and b.running == true and b.phase == "map"
end

local function allowed(row)
    if not row then return true end
    local ok, immune = pcall(require, "bot.immune")
    if ok and type(immune) == "table" and immune.skip and immune.skip(row) then return false end
    local b = bot()
    return not (b and b.filter) or b.filter(row) ~= false
end

local function frenzy()
    return Poe.cached("evis:frenzy", function() return State.readFrenzy(Poe.getLocalPlayer()) end)
end

local function ready_area()
    return Poe.cached("evis:area", State.areaReady) == true
end

local function copy(loc)
    return Poe.Loc(loc.X, loc.Y)
end

local function action()
    return Poe.cached("evis:action", function()
        local me = Poe.getLocalPlayer()
        if not me then return nil end
        local ok, a = pcall(me.e.get_action_state, me.e)
        if not ok or type(a) ~= "table" then return nil end
        local sk = a.skill
        local name = sk and (sk.active_skill_id or sk.granted_effect or sk.display_name) or a.action
        name = name and tostring(name):lower() or ""
        local tail = a.busy == true and Recovery.over(me.e, name)
        return {
            name = name, seq = a.sequence, tail = tail, moving = a.moving == true,
            busy = a.busy ~= false and name ~= "" and not tail, move = name:find("move", 1, true) ~= nil,
        }
    end)
end

local function walking(a)
    return a ~= nil and (a.busy and a.move or not a.busy and not a.tail and a.moving)
end

local function owns(row, a)
    return a ~= nil and (a.name == "killzone" or a.name:find(tostring(row.item.id):lower(), 1, true) ~= nil)
end

local function in_tail(row)
    local a = action()
    return a ~= nil and a.tail and owns(row, a)
end

local function attached(row)
    local a = action()
    return a ~= nil and (a.busy or a.tail) and owns(row, a)
end

local function destination()
    return Poe.cached("evis:dest", function()
        local me = Poe.getLocalPlayer()
        if not me then return nil end
        local d = me.e:get_destination()
        return d and d.x and Poe.Loc(d.x, d.y) or nil
    end)
end

local function animation_name()
    local a = State.animation(Poe.getLocalPlayer())
    return a and a.name
end

function H:driven()
    return Poe.now() - (self._activeAt or -math.huge) <= ACTIVE_MS
end

local function key_up(row)
    pcall(core.combat.release_skill, row.skillId, { queued = true })
end

local function release_input(c, row, elapsed, reason)
    if c.release then return end
    key_up(row)
    c.release, c.releaseReason = elapsed, reason
end

local function end_guard(row, c, elapsed, reason)
    release_input(c, row, elapsed, reason)
    c.guardEnd = elapsed
end

local function stop(row, c, now)
    local last = c.stop
    if last and (last.n >= MAX_STOPS or now - last.at < CONFIRM_MS) then return end
    c.stop = { at = now, n = last and last.n + 1 or 1 }
    pcall(core.combat.stop_action, { skill = row.skillId, queued = true })
end

local function vitals(me)
    local v = me.vitals.life
    if not v or not v.current then return nil end
    local hp, es, shield = v.current, me:getEs(), me:getMaxEs()
    local usable = (v.max or 0) - (v.reserved or 0)
    if usable <= 0 then return nil end
    return math.min(100, 100 * (hp + es) / (usable + shield)), 100 * hp / usable, shield > 0 and 100 * es / shield or nil
end

local function policy_for(row, now, version)
    local area, p = State.area(), row._policy
    if not p or p.area ~= area or p.version ~= version then
        p = { area = area, version = version, samples = {}, lastAttack = now, excluded = {} }
        row._policy = p
    end
    return p
end

function H:escaping()
    local p = self._policy
    if not p or not p.step or not p.step.sent or self.item.enabled == false or self.settings.survival == false or not piloted() then return false end
    local now, paused, version = State.combatTime()
    return not paused and p.version == version and p.area == State.area() and now < p.step.untilAt
end

function H:deferBanner()
    if self:escaping() then return true end
    local me = self.settings.survival ~= false and Poe.getLocalPlayer()
    if not me then return false end
    local pool, life = vitals(me)
    return pool ~= nil and math.min(pool, life) < 70
end

local function observe_policy(row, me, now, version)
    local p = policy_for(row, now, version)
    if row.settings.survival == false then p.step = nil end
    if row._chain then p.lastAttack, p.noTargetAt, p.stall = now, nil, nil end
    local loc = me:getLocation()
    local pool, life, shield = vitals(me)
    if not pool then
        p.risk, p.step = nil, nil
        return p
    end
    local history = p.samples
    local last = history[#history]
    if last and now - last.at >= GAP_MS then
        history, last = {}, nil
        p.samples, p.noTargetAt, p.stall, p.step = history, nil, nil, nil
    end
    while history[1] and now - history[1].at > SHIELD_WINDOW_MS do table.remove(history, 1) end
    if not last or now - last.at >= SAMPLE_MS then
        history[#history + 1] = { at = now, pool = pool, loc = copy(row._chain and row._chain.origin or loc) }
    end
    local peak, oldest = pool, history[1]
    for _, old in ipairs(history) do
        peak = math.max(peak, old.pool)
        if now - old.at >= HISTORY_MS then oldest = old end
    end
    p.motionSample = oldest
    local loss = peak - pool
    local still = oldest ~= nil and now - oldest.at >= HISTORY_MS and loc:getDistanceXY(oldest.loc) <= 10
    p.stalled = still and now - p.lastAttack >= 800 and oldest.pool - pool >= 6
    local reason = nil
    p.flail = nil
    if row.settings.survival ~= false then
        reason = State.resourceRisk(pool, life, shield, loss, p.stalled)
        if not row._chain and not p.step and now >= (p.recheckAt or 0) and pool < 75 and loss >= 20 and State.flailWindow(pool, loss, shield, animation_name()) then
            p.flail = State.flailCluster(loc)
            if p.flail then reason = "flail_burst" end
        end
    end
    p.risk, p.pool, p.loss = reason, pool, loss
    local step = p.step
    if step and not step.sent and not reason then
        p.step = nil
    elseif step and step.sent then
        local progress = step.from:getDistanceXY(step.to) - loc:getDistanceXY(step.to)
        local stalled = now - step.sent >= 150 and progress < 2
        if progress >= 10 or now >= step.untilAt or stalled or step.reason ~= "ice_beacon" and pool >= 52 and loss < 6 then p.step = nil end
    elseif step and now >= step.untilAt then
        p.step = nil
    end
    return p
end

local links = { at = -math.huge, list = {} }

local function on_link(x, y)
    local now = Poe.now()
    if now - links.at > LINK_KEEP_MS or links.area ~= State.area() then
        links.at, links.area, links.list = now, State.area(), core.nav.get_links() or {}
    end
    for _, l in ipairs(links.list) do
        for _, c in ipairs({ l.from, l.to }) do
            if math.abs(c.x - x) <= LINK_NEAR and math.abs(c.y - y) <= LINK_NEAR then return true end
        end
    end
    return false
end

local function in_danger(loc)
    local d = S.danger(loc)
    if not d then return nil end
    return d.in_danger == true or d.high == true
end

local function high_danger(loc)
    local d = S.danger(loc)
    if not d then return nil end
    return d.high == true
end

local function free_for_step(row, p)
    if row._chain then return false end
    local a = action()
    if not p and a and (a.busy or a.moving) then return false end
    if a and a.busy and not a.move then return false end
    if walking(a) then
        local from = Poe.getLocalPlayer():getLocation()
        if not State.stalledWalk(p.risk, p.stalled, animation_name(), from, destination()) then return false end
        if in_danger(from) ~= false then return false end
        local shroud = State.find("[S] Shroud")
        if shroud and shroud:dashPending() then return false end
    end
    local engage = State.find("[S] Engage")
    if engage and engage._attempt then return false end
    local cry = State.find("[S] Infernal Cry")
    if cry and cry:isCasting() then return false end
    local banner = State.find("[S] War Banner")
    if banner and (banner.lastUseTick or 0) > 0 then
        local age = Poe.now() - banner.lastUseTick
        if age < 1000 and age < math.max(GRACE_MS, banner:calculateAnimationDuration()) then return false end
    end
    return true
end

local function safe_step(from, to)
    if not to then return false end
    local d = from:getDistanceXY(to)
    if d < 10 or d > 36 or on_link(to.X, to.Y) or in_danger(to) ~= false or not Poe.hasLineOfSight(from, to, false) then return false end
    for i = 1, 3 do
        local x, y = math.floor(from.X + (to.X - from.X) * i / 4), math.floor(from.Y + (to.Y - from.Y) * i / 4)
        if on_link(x, y) or high_danger(Poe.Loc(x, y)) ~= false then return false end
    end
    return core.nav.is_reachable({ x = to.X, y = to.Y }, 0) == true
end

local function walkable(x, y)
    local c = core.nav.find_walkable_cell(x, y, 4, { reachable = true })
    return c and Poe.Loc(c.x, c.y) or nil
end

local function escape_point(p, from)
    local enemies, threat = {}, 0
    if p.flail then
        if high_danger(from) ~= false then return nil end
        for _, hit in ipairs(p.flail) do enemies[#enemies + 1] = { loc = Poe.Loc(hit.X, hit.Y), weight = 4 } end
    end
    for _, enemy in ipairs(S.targets(120)) do
        if enemy:getDistanceToPlayer() <= 45 then
            local rarity = enemy:getRarity()
            local weight = rarity >= ERarity.Unique and 10 or rarity >= ERarity.Rare and 4 or 1
            threat += weight
            enemies[#enemies + 1] = { loc = enemy:getLocation(), weight = weight }
        end
    end
    if not p.flail and p.risk ~= "stationary_loss" and (threat == 0 or p.pool >= 28 and threat < 10) and in_danger(from) ~= true then return nil end
    local function exposure(at)
        local sum = 0
        for _, enemy in ipairs(enemies) do sum += enemy.weight / math.max(2, at:getDistanceXY(enemy.loc)) end
        return sum
    end
    local beacons = State.iceBeacons()
    local best, score = nil, #enemies > 0 and exposure(from) or math.huge
    local function consider(point)
        if not point then return end
        local risk = exposure(point)
        if risk >= score or not safe_step(from, point) or State.iceRoute(from, point, beacons) then return end
        for _, hit in ipairs(p.flail or {}) do
            if (hit.X - point.X) ^ 2 + (hit.Y - point.Y) ^ 2 < 400 then return end
        end
        best, score = point, risk
    end
    local safe = core.nav.find_safe_cell({ x = from.X, y = from.Y }, { max_distance = 36 })
    if safe and safe.safe then consider(Poe.Loc(safe.x, safe.y)) end
    for i = 0, 7 do
        local a = i * math.pi / 4
        consider(walkable(math.floor(from.X + 26 * math.cos(a)), math.floor(from.Y + 26 * math.sin(a))))
    end
    return best
end

local function plan_step(row, p, me, now)
    if p.step or not p.risk or now < (p.recheckAt or 0) or not free_for_step(row, p) then return end
    p.recheckAt = now + RECHECK_MS
    local from = me:getLocation()
    local point = escape_point(p, from)
    if point then p.step = { from = copy(from), to = copy(point), reason = p.risk, untilAt = now + 120 } end
end

local function walk(to)
    local ok, sent = pcall(function() return require("bot.move").urgent({ now = core.get_update_time() }, { x = to.X, y = to.Y }) end)
    return ok and sent == true
end

local function take_step(row, me, now)
    local p = row._policy
    if not p or not p.step or p.step.sent or not piloted() or row.settings.survival == false or row.item.enabled == false then return end
    local _, paused, version = State.combatTime()
    if paused or p.version ~= version or p.area ~= State.area() or now >= p.step.untilAt then return end
    local step, from = p.step, me:getLocation()
    if not p.risk or not free_for_step(row, p) or from:getDistanceXY(step.from) >= 3 or not safe_step(from, step.to) or State.iceRoute(from, step.to, State.iceBeacons()) or not walk(step.to) then
        p.step = nil
        return
    end
    step.sent, step.untilAt, p.recheckAt = now, now + 450, now + SHIELD_WINDOW_MS
end

function H:tryEscape()
    if self:escaping() then return true end
    if not self._policy or not self._policy.step or not ready_area() then return false end
    local me = Poe.getLocalPlayer()
    if me then take_step(self, me, (State.combatTime())) end
    return self:escaping()
end

local function avoid_ice(row, p, me, now, dispatch)
    if not piloted() or row.settings.survival == false or p.step or now < (p.iceRetry or 0) or not dispatch and now < (p.iceCheck or 0) then return false end
    local c = row._chain
    if c and (not c.slotFirst or c.spent or c.stop or c.interrupt or c.recovery or (frenzy() or 0) < c.frenzy) then return false end
    if not walking(action()) then return false end
    p.iceCheck = now + 75
    local name = animation_name()
    if type(name) ~= "string" or not name:match("^run") then return false end
    local dest = destination()
    local beacons = dest and State.iceBeacons()
    if not beacons then return false end
    local from = me:getLocation()
    if not State.iceRoute(from, dest, beacons) or high_danger(from) ~= false then return false end
    local engage = State.find("[S] Engage")
    if engage and engage._attempt then return false end
    local point = State.iceDetour(from, dest, beacons, function(x, y)
        local cell = walkable(x, y)
        return safe_step(from, cell) and cell or nil
    end)
    p.iceRetry = now + 180
    if not point or not walk(point) then return false end
    p.step = { from = copy(from), to = copy(point), reason = "ice_beacon", sent = now, untilAt = now + 350 }
    return true
end

function H:noteTarget(target)
    local p = self._policy
    if not p then return end
    local now, paused = State.combatTime()
    if paused then return end
    if target then
        p.noTargetAt, p.stall, p.requestAt = nil, nil, nil
    else
        if not p.noTargetAt or not p.requestAt or now - p.requestAt > ACTIVE_MS then p.noTargetAt, p.stall = now, nil end
        p.requestAt = now
    end
end

function H:rarityRule()
    if self.settings.sandblastCombo ~= false then
        local disk = State.find("[S] Sandblast")
        if disk and (disk:isAssociatedBuffActive() or S.playerBuff("sand_vortex")) then return self.settings.sandblastMinRarity or ERarity.Rare end
    end
    return self.settings.minRarity or ERarity.White
end

function H:minRarity()
    return Poe.cached("evis:rarity", function() return self:rarityRule() end)
end

function H:stallVictim()
    local p = self._policy
    if not p or not p.stall or not p.requestAt or self.settings.stallTarget == false or not self:driven() or self:escaping() then return nil end
    local now, paused, version = State.combatTime()
    if paused or p.version ~= version or p.area ~= State.area() or now - p.requestAt > ACTIVE_MS or now - p.stall.scanned > ACTIVE_MS then return nil end
    if not free_for_step(self) then return nil end
    for _, actor in ipairs(S.targets(120)) do
        if actor:getActorId() == p.stall.id then
            if State.canTarget(actor) and actor:getRarity() >= self:minRarity() and not S.highDanger(actor:getLocation()) then return actor end
            return nil
        end
    end
    return nil
end

local function life_of(e)
    local hp = e:get_health()
    return hp and hp + (e:get_energy_shield() or 0) or nil
end

local function check_stall(row, p, me, now)
    if row.settings.stallTarget == false or not p.noTargetAt or not p.requestAt or now - p.requestAt > ACTIVE_MS or now - math.max(p.noTargetAt, p.lastAttack) < NO_TARGET_MS or p.step then
        p.stall = nil
        return
    end
    if now < (p.scanAt or 0) then return end
    p.scanAt = now + RECHECK_MS
    local from, first = me:getLocation(), p.motionSample
    if not first or now - first.at < HISTORY_MS or from:getDistanceXY(first.loc) > 12 or not free_for_step(row) then
        p.stall = nil
        return
    end
    for id, deadline in pairs(p.excluded) do
        if deadline <= now then p.excluded[id] = nil end
    end
    local engage = State.find("[S] Engage")
    local ready = (frenzy() or 0) >= State.need(row, engage)
    local radius = ready and row:baseZone() or engage and engage:baseRange()
    local best, distance = nil, nil
    for _, actor in ipairs(radius and S.targets(120) or {}) do
        local d = actor:getDistanceToPlayer()
        if d <= radius and (not distance or d < distance) and not p.excluded[actor.id] and actor:getRarity() >= row:minRarity() and allowed(actor.row) and State.canTarget(actor) then
            local loc = actor:getLocation()
            if not S.highDanger(loc) and Poe.hasLineOfSight(from, loc, ready) then best, distance = actor, d end
        end
    end
    local life = best and life_of(best.e)
    if not life then
        p.stall = nil
        return
    end
    local st = p.stall
    if not st or st.id ~= best.id then
        st = { id = best.id, distance = distance, life = life, progress = now }
        p.stall = st
    elseif life < st.life * 0.995 or distance <= st.distance - 5 then
        st.distance, st.life, st.progress = distance, life, now
    elseif now - st.progress >= 8000 then
        p.excluded[best.id], p.stall = now + 30000, nil
        return
    end
    st.scanned = now
end

local function scan_enemies()
    local scan = { actors = {}, ids = {} }
    for _, actor in ipairs(S.targets(120)) do
        local id = actor.id
        if id and not scan.actors[id] then
            local hp = actor.row and actor.row.health_percent
            local alive = hp == nil or hp > 0
            scan.actors[id] = { actor = actor, id = id, alive = alive, attackable = alive }
            scan.ids[#scan.ids + 1] = id
        end
    end
    return scan
end

local function tracked(scan, id)
    local entry = scan.actors[id]
    if entry == nil then
        local e = core.object_manager.get_entity(id)
        local actor = e and e:is_valid() and Poe.wrap(e)
        entry = false
        if actor then
            local alive = actor:isAlive()
            entry = { actor = actor, id = id, alive = alive, attackable = alive and actor:isAttackable() }
        end
        scan.actors[id] = entry
    end
    return entry
end

local function entry_life(entry)
    if entry.life == nil then entry.life = life_of(entry.actor.e) end
    return entry.life
end

local function geometry(entry, origin)
    if not entry.distance then
        entry.location = entry.actor:getLocation()
        entry.distance = origin:getDistanceXY(entry.location)
    end
    return entry.distance
end

local function footprint(entry)
    if not entry.footprint then entry.footprint = entry.actor:getObjectSize() end
    return entry.footprint
end

local function visible(entry, origin, c)
    if entry.visible == nil then
        local known = c and c.los[entry.id]
        if known and Poe.now() - known.at < LOS_KEEP_MS then
            entry.visible = known.value
        else
            local x, y = Poe.edge(origin.X, origin.Y, entry.location.X, entry.location.Y, footprint(entry))
            entry.visible = Poe.hasLineOfSight(origin, Poe.Loc(x, y), true)
            if c then c.los[entry.id] = { at = Poe.now(), value = entry.visible } end
        end
    end
    return entry.visible
end

local function in_zone(entry, origin, zone, c, sight)
    local d = geometry(entry, origin)
    if d > zone and d > zone + footprint(entry) then return false end
    return not sight or visible(entry, origin, c)
end

function H:baseZone()
    if self.settings.rangeAuto ~= false then
        local z = self._zone
        if not z or z.key ~= self.skillId or Poe.now() - z.at > ZONE_KEEP_MS then
            z = { key = self.skillId, at = Poe.now(), value = self:getStat("eviscerate_base_zone_radius") }
            self._zone = z
        end
        if z.value > 0 then return z.value end
    end
    local range = self.settings.range
    return type(range) == "number" and range > 0 and range or DEFAULT_ZONE
end

local function live_zone(c)
    return math.max(c.radius, math.min(ZONE_CAP, c.radius * (1 + 0.1 * math.min(10, c.kills))))
end

local function occupied(row, c, scan)
    local zone, minimum = live_zone(c), row:minRarity()
    local function counts(entry)
        return entry.attackable and entry.actor:getRarity() >= minimum and in_zone(entry, c.origin, zone, c, true)
    end
    for _, id in ipairs(scan.ids) do
        local entry = scan.actors[id]
        if entry.attackable then c.seen[id] = true end
        if counts(entry) then return true end
    end
    for id in pairs(c.seen) do
        local entry = tracked(scan, id)
        if not entry or not entry.alive then
            c.seen[id] = nil
        elseif counts(entry) then
            return true
        end
    end
    return false
end

local function watch_enemies(c, scan, zone)
    local added = 0
    for _, id in ipairs(scan.ids) do
        local entry = scan.actors[id]
        if entry.attackable and not c.hp[id] and in_zone(entry, c.origin, zone, c, true) then
            local life = entry_life(entry)
            if life then
                c.hp[id], c.rarity[id] = life, entry.actor:getRarity()
                added += 1
            end
        end
    end
    return added
end

local function sample_damage(c, scan, elapsed)
    local zone, watch, hit = live_zone(c), 0, false
    for id, before in pairs(c.hp) do
        local entry = tracked(scan, id)
        if not entry or entry.alive and not in_zone(entry, c.origin, zone, c, false) then
            c.hp[id], c.rarity[id] = nil, nil
        else
            local dead = not entry.alive
            local life = dead and 0 or entry_life(entry)
            local drop = life and before - life
            if c.confirmed and before > 0 and drop and (dead or drop >= MIN_HIT) then
                hit = true
                if dead then
                    c.kills += 1
                    c.strikes += c.bonus[c.rarity[id]] or 0
                end
            end
            if entry.attackable then
                c.hp[id] = life or before
                watch += 1
            else
                c.hp[id], c.rarity[id] = nil, nil
            end
        end
    end
    c.watch = watch + watch_enemies(c, scan, live_zone(c))
    if not hit then return end
    if c.spent then c.spentHits += 1 end
    local previous = math.max(c.lastHit or 0, c.spent or elapsed, c.resumeAt or 0)
    if elapsed > previous then c.longestHitGap = math.max(c.longestHitGap or 0, elapsed - previous) end
    c.lastHit = elapsed
end

function H:chainHeld()
    return self._chain ~= nil
end

function H:chainCurrent()
    local a = action()
    if not a or not owns(self, a) then return false end
    if a.tail then return self.settings.cancelEmpty == false end
    return a.busy
end

local function competing(row)
    local c = row._chain
    if not c then
        local block = State.attackBlock()
        if block then return block end
    end
    local a = action()
    if not a then return nil end
    if a.busy and not a.move and not owns(row, a) then
        if not c and a.name:find("dodge", 1, true) then return "dodge_roll_active" end
        local engage = State.find("[S] Engage")
        if engage and State.engageActive(engage) then return "engage_active" end
        if not c then
            local shroud = State.find("[S] Shroud")
            if shroud and shroud:isCurrentAction() then return "shroud_active" end
            if a.name:find("interact", 1, true) then return "interaction_active" end
        end
    end
    if walking(a) then
        if c and not c.pendingMove or piloted() and high_danger(Poe.getLocalPlayer():getLocation()) then return "movement_active" end
        return nil, true
    end
    return nil
end

function H:finishChain(reason)
    local c = self._chain
    if not c then return end
    local now = State.combatTime()
    if reason ~= "area" then release_input(c, self, now - c.start, reason) end
    self._retryTarget = nil
    if reason == "no_spend" and c.execute and c.targetState == "live" and c.packTarget then
        self._retryTarget = { id = c.target, area = c.area, untilTick = now + c.duration }
    end
    local p = self._policy
    if p then p.lastAttack, p.stall, p.noTargetAt = now, nil, nil end
    self._chain = nil
    self._lastResult = reason
    self.nextActionInitiatedByThis = false
end

local function read_start(row, c, elapsed, current)
    local a = action()
    if (current or attached(row)) and a.seq ~= c.seq then
        c.seq = a.seq
        c.usesDelta += 1
        c.sequenceAt, c.counterLast = elapsed, elapsed
    end
    if current then
        c.slotFirst, c.slotLast, c.absentSince = c.slotFirst or elapsed, elapsed, nil
    elseif not c.confirmed and not c.execute and not c.guardEnd then
        local reason, moving = competing(row)
        c.pendingMove = c.pendingMove and moving == true
        if reason then c.competingLast = elapsed end
    end
    c.counterUnchanged = c.usesDelta == 0
    if c.spent then return end
    local consumed = S.rawPlayerStat("number_of_frenzy_charges_consumed_in_past_8_seconds")
    if consumed and c.consumedLast and consumed > c.consumedLast then c.consumedRise = elapsed end
    c.consumedLast = consumed or c.consumedLast
    c.lastFrenzy = frenzy()
    if c.lastFrenzy and c.lastFrenzy < c.frenzy or in_tail(row) and (c.consumedRise or c.lastHit) then c.spent = elapsed end
    if not c.confirmed and (current or c.execute or c.spent) then c.confirmed = elapsed end
end

local function read_victim(c, scan, elapsed)
    if c.spent then return end
    local entry = tracked(scan, c.target)
    local status = not entry and "missing" or not entry.alive and "dead" or not entry.attackable and "untargetable" or "live"
    c.deadSince = status == "dead" and (c.deadSince or elapsed) or nil
    if status == "live" then
        if not State.canTarget(entry.actor) then
            status = "untargetable"
        elseif geometry(entry, c.origin) > c.radius + footprint(entry) then
            status = "outside"
        end
    end
    c.targetState = status
end

local function await_spend(row, c, elapsed, current)
    if not c.confirmed and c.execCount == 0 and not row.nextActionInitiatedByThis then return row:finishChain("dropped") end
    c.deadIdle = State.deadIdle(c, elapsed)
    local phase, _, stuck, release, guard, finish = State.unspentDecision(c, elapsed, current)
    c.quiet, c.stuckPress, c.state = nil, stuck, phase
    if release then release_input(c, row, elapsed, release) end
    if guard then end_guard(row, c, elapsed, guard) end
    if finish then row:finishChain(finish) end
end

local function recovery_window(c, elapsed, idle)
    if c.emptySince then return "empty", math.ceil(2 * c.interval) end
    local window = 2 * c.duration
    if c.spentHits >= c.baseStrikes then
        local remaining = math.max(0, c.budget - (elapsed - idle))
        window = math.min(window, remaining + c.duration + 2 * c.interval)
    end
    return "stall", math.ceil(math.max(window, 2 * (c.longestHitGap or 0)))
end

local function watch_recovery(row, c, now, elapsed, idle, current)
    c.stuckPress = nil
    if not current then
        c.state, c.quiet = "finishing", nil
        if elapsed - math.max(c.spent, c.absentSince) >= GRACE_MS then row:finishChain(c.recovery and "recovered" or c.stop and "stopped" or "action_end") end
        return
    end
    c.state = "active"
    if not c.guardEnd or c.recovery or row.settings.cancelEmpty == false then
        c.quiet = nil
        return
    end
    local method, limit = recovery_window(c, elapsed, idle)
    if method ~= c.quietMethod then c.quiet = nil end
    c.quietMethod = method
    if idle < limit or c.emptySince and elapsed - c.emptySince < limit then
        c.quiet = nil
        return
    end
    c.state, c.quiet, c.quietObserved = "finishing", c.quiet or now, now
end

local function advance_chain(row, c, me, now, version)
    if row.item.enabled == false then return row:finishChain("disabled") end
    local elapsed = now - c.start
    local gap = elapsed - (c.lastSampleAt or 0) >= GAP_MS
    c.lastSampleAt = elapsed
    if c.resumeVersion ~= version or gap then
        c.resumeVersion, c.resumeAt, c.probeAt = version, elapsed, nil
        c.quiet, c.absentSince, c.emptySince = nil, nil, nil
    end
    local current = row:chainCurrent()
    read_start(row, c, elapsed, current)
    local charges = frenzy()
    if charges == 0 then
        c.drain = c.drain or elapsed
    elseif charges and c.drain then
        c.recovery = c.recovery or elapsed
    end
    local loc = me:getLocation()
    if c.pos:getDistanceXY(loc) >= 2 then
        if attached(row) and not c.stop then c.lastHop = elapsed end
        c.pos = copy(loc)
    end
    local scan = scan_enemies()
    read_victim(c, scan, elapsed)
    sample_damage(c, scan, elapsed)
    if not current and not c.absentSince then c.absentSince = elapsed end
    if c.spent and c.watch == 0 and not occupied(row, c, scan) then
        c.emptySince = c.emptySince or elapsed
    else
        c.emptySince = nil
    end
    local last = math.max(c.lastHit or 0, c.lastHop or 0, c.spent or c.confirmed or 0, c.resumeAt or 0)
    c.budget = math.ceil(math.max(c.duration, c.drain or 0) + c.strikes * c.interval)
    if not c.spent then return await_spend(row, c, elapsed, current) end
    return watch_recovery(row, c, now, elapsed, elapsed - last, current)
end

function H:engageWindow(c, engage)
    if self.settings.engageEndHandoff == false or not c or self._chain ~= c or self.item.enabled == false or not self:driven() then return false end
    if not c.spent or not c.release or not c.guardEnd or c.recovery or c.stop or c.interrupt or c.area ~= State.area() or not ready_area() then return false end
    local _, paused, version = State.combatTime()
    if paused or version ~= c.resumeVersion or not engage or State.find("[S] Engage") ~= engage or self:escaping() then return false end
    if self.settings.survival ~= false and self._policy and self._policy.risk then return false end
    if not in_tail(self) then return false end
    local charges = frenzy()
    return charges ~= nil and charges < State.need(self, engage)
end

function H:endOwner(engage)
    local c = self._chain
    if c and c.handoffAt == Poe.now() and self:engageWindow(c, engage) then return c end
    return nil
end

local function offer_engage(row, c, now)
    if c.stop or c.interrupt or c.recovery or not in_tail(row) or c.probeAt and now < c.probeAt then return end
    c.probeAt = now + math.ceil(c.interval)
    if c.lastHop and c.lastHop == c.lastSampleAt then return end
    if row:engageWindow(c, State.find("[S] Engage")) then c.handoffAt = Poe.now() end
end

local function settle_chain(row)
    local c = row._chain
    local now, paused, version = State.combatTime()
    if paused or c.resumeVersion ~= version or c.area ~= State.area() or not ready_area() or row.item.enabled == false or not attached(row) then return end
    local elapsed = now - c.start
    if c.stuckPress and not c.spent and not c.release then
        release_input(c, row, elapsed, c.stuckPress)
        c.stuckAt = elapsed
        return
    end
    if c.stuckAt and not c.spent and row:chainCurrent() and elapsed - c.stuckAt >= CONFIRM_MS then return stop(row, c, now) end
    if c.confirmed and c.spent and not c.guardEnd then end_guard(row, c, elapsed, "frenzy_spent") end
    if not c.spent or not c.guardEnd or c.recovery then return end
    offer_engage(row, c, now)
    if c.interrupt then
        local engage = State.find("[S] Engage")
        if elapsed - c.interrupt.at < CONFIRM_MS or engage and State.engageActive(engage) then return end
    end
    if row.settings.cancelEmpty == false or not c.quiet or c.quietObserved - c.quiet < GRACE_MS then return end
    stop(row, c, now)
end

function H:onPulse()
    State.protect(self)
    if not ready_area() then
        self._policy = nil
        return
    end
    local now, paused, version = State.combatTime()
    local area = State.area()
    if area ~= self._area then
        if self._area ~= nil then
            self._policy, self._retryTarget = nil, nil
            self:finishChain("area")
        end
        self._area = area
    end
    if paused then return end
    local me = Poe.getLocalPlayer()
    if not me or not me:isAlive() then
        self._policy = nil
        self:finishChain("unavailable")
        return
    end
    if self.settings.rangeAuto ~= false then self.settings.range = self:baseZone() end
    self._debugFrenzy = frenzy()
    local p = nil
    if self.item.enabled ~= false and (self:driven() or piloted()) then
        p = observe_policy(self, me, now, version)
        avoid_ice(self, p, me, now, false)
    else
        self._policy = nil
    end
    if self._chain then return advance_chain(self, self._chain, me, now, version) end
    if not p then return end
    if piloted() then
        plan_step(self, p, me, now)
        if p.step and not p.step.sent and (p.flail or p.risk == "shield_collapse" or p.risk == "low_life") then take_step(self, me, now) end
    end
    check_stall(self, p, me, now)
end

function H:getCurrentMaxSkillDistance()
    if self.item.enabled == false or self._chain or not ready_area() or State.attackBlock() then return 0 end
    if not self:getSkillObject() or not self.runner.ready(self) or not self:checkCost() then return 0 end
    if (frenzy() or 0) < State.need(self, State.find("[S] Engage")) then return 0 end
    return self:baseZone(), true
end

function H:meleeReach()
    return self:baseZone()
end

local function usable(row, entry, origin, radius)
    local valid, issue = State.canTarget(entry.actor)
    if not valid then return false, issue end
    if entry.actor:getRarity() < row:minRarity() then return false, "target rarity too low" end
    if not allowed(entry.actor.row) then return false, "target is skipped" end
    if not in_zone(entry, origin, radius, nil, false) then return false, "target outside strike zone" end
    if not visible(entry, origin) then return false, "no line of sight" end
    if S.highDanger(entry.location) then return false, "dangerous landing" end
    return true
end

local function combo_choice(row, scan, best, radius, score)
    local mode = row.settings.comboTarget
    if mode ~= ENGAGE and mode ~= LIFE and mode ~= BALANCED or not scan.source or radius <= 0 then return best end
    local limit = (math.sqrt(score) + radius / 3) ^ 2
    local function comparable(entry)
        return entry and entry.centerScore and entry.centerScore <= limit and entry.actor:getRarity() < ERarity.Rare and (entry_life(entry) or 0) > 0
    end
    if not comparable(best) then return best end
    local stab = scan.actors[scan.source.target]
    local base = comparable(stab) and stab or best
    if mode == ENGAGE then return base end
    local health = base
    for _, id in ipairs(scan.ids) do
        local entry = scan.actors[id]
        if comparable(entry) and math.abs(entry.distance - base.distance) <= radius / 3
            and (entry.life > health.life or health ~= base and entry.life == health.life and entry.centerScore < health.centerScore) then
            health = entry
        end
    end
    if mode == LIFE then return health end
    local cost = (1 + math.max(0, health.distance - base.distance) / radius) * (1 + math.max(0, math.sqrt(health.centerScore) - math.sqrt(base.centerScore)) / radius)
    return health.life / base.life - cost > 1e-12 and health or base
end

local function pick_strike(row, scan, preferred, origin, radius, fallback)
    local preferredId = preferred.id
    if not scan.actors[preferredId] then
        if fallback then return nil, "stall target left combat" end
        local entry = { actor = preferred, id = preferredId, alive = true, attackable = true }
        scan.actors[preferredId] = entry
        scan.ids[#scan.ids + 1] = preferredId
    end
    local count, x, y, priority, why = 0, 0, 0, nil, nil
    for _, id in ipairs(scan.ids) do
        local entry = scan.actors[id]
        if entry.attackable and (not fallback or id == preferredId) and in_zone(entry, origin, radius, nil, false) then
            local ok, reason = usable(row, entry, origin, radius)
            if ok then
                entry.ok = true
                count += 1
                x, y = x + entry.location.X, y + entry.location.Y
                if id == preferredId and entry.actor:getRarity() >= ERarity.Rare then priority = entry end
            elseif id == preferredId then
                why = reason
            end
        end
    end
    if count == 0 then return nil, why or "no valid target" end
    scan.coverage, scan.policy = count, fallback and "stall" or priority and "priority" or "pack"
    if priority then return priority end
    local retry = row._retryTarget
    if count > 1 and not fallback and retry and retry.area == State.area() and State.combatTime() < retry.untilTick and scan.actors[retry.id] and scan.actors[retry.id].ok then
        scan.avoid = retry.id
    end
    local best, score = nil, math.huge
    x, y = x / count, y / count
    for _, id in ipairs(scan.ids) do
        local entry = scan.actors[id]
        if entry.ok and id ~= scan.avoid then
            local value = (entry.location.X - x) ^ 2 + (entry.location.Y - y) ^ 2
            entry.centerScore = value
            if value < score or value == score and id == preferredId then best, score = entry, value end
        end
    end
    if count <= 1 or fallback then return best end
    local source = scan.source
    local stabbed = source and scan.actors[source.target]
    if stabbed and stabbed.centerScore and source.target ~= preferredId and best.distance > radius / 2 and stabbed ~= best then
        local most, near = (math.sqrt(score) + radius / 6) ^ 2, nil
        for _, id in ipairs(scan.ids) do
            local entry = scan.actors[id]
            if entry.centerScore and entry.centerScore <= most and entry.distance <= radius / 2
                and (not near or entry == stabbed or near ~= stabbed and entry.centerScore < near.centerScore) then
                near = entry
            end
        end
        best = near or best
    end
    if not scan.avoid then best = combo_choice(row, scan, best, radius, score) end
    return best
end

local function eligible(row, target)
    local _, paused = State.combatTime()
    if paused or row.item.enabled == false or not ready_area() then return nil, "inactive" end
    if row:chainHeld() or row:chainCurrent() then return nil, "chain running" end
    if row:escaping() then return nil, "survival move" end
    local me = Poe.getLocalPlayer()
    if not me then return nil, "no live player" end
    if target and not State.actorId(target) then return nil, "invalid target" end
    local why, moving = competing(row)
    if why then return nil, why end
    local engage = State.find("[S] Engage")
    local charges, need = frenzy(), State.need(row, engage)
    row._debugNeed = need
    if not charges or charges < need then return nil, "need " .. need .. " Frenzy Charges" end
    local source, age = State.followUp(engage, charges)
    if source and source.recheckAt and age < source.recheckAt then return nil, "rechecking pack" end
    local enemy = target
    if not enemy and source and free_for_step(row) then
        for _, actor in ipairs(S.targets(120)) do
            if actor.id == source.target and State.canTarget(actor) then
                enemy = actor
                break
            end
        end
    end
    enemy = enemy or row:stallVictim()
    if not enemy then
        if source then source.targetGap = true end
        return nil, "no target"
    end
    local ok, reason = row:baseCanUse(enemy)
    if not ok then return nil, reason end
    return { me = me, enemy = enemy, radius = row:baseZone(), frenzy = charges, fallback = target == nil, engage = engage, source = source, age = age, moving = moving == true }
end

function H:canUse(target)
    self._activeAt = Poe.now()
    self:noteTarget(target)
    local ready, reason = eligible(self, target)
    if not ready then return false, reason end
    local origin = ready.me:getLocation()
    local ok, why = usable(self, { actor = ready.enemy, id = ready.enemy.id }, origin, ready.radius)
    if ok then return true, nil end
    if not ready.fallback then
        for _, actor in ipairs(S.targets(120)) do
            if actor.id ~= ready.enemy.id and usable(self, { actor = actor, id = actor.id }, origin, ready.radius) then return true, nil end
        end
    end
    return false, why
end

local function new_chain(row, ready, duration, origin)
    local a = action()
    local count, speed = row:getStat("eviscerate_number_of_flickers_per_frenzy_charges_consumed"), row:getStat("eviscerate_attack_speed_+%_final_while_flickering")
    local rare = row:getStat("eviscerate_additional_flickers_from_rare_and_unique_kills")
    local strikes = math.floor(ready.frenzy * (count > 0 and count or 3))
    return {
        state = "pending", aim = "actor", area = State.area(), origin = copy(origin), pos = copy(origin), radius = ready.radius,
        frenzy = ready.frenzy, lastFrenzy = ready.frenzy, seq = a and a.seq, usesDelta = 0, execCount = 0,
        duration = duration, interval = duration / (1 + (speed > 0 and speed or 480) / 100),
        baseStrikes = strikes, strikes = strikes, spentHits = 0, kills = 0, watch = 0,
        bonus = {
            [ERarity.White] = row:getStat("eviscerate_additional_flickers_from_normal_kills"),
            [ERarity.Magic] = row:getStat("eviscerate_additional_flickers_from_magic_kills"),
            [ERarity.Rare] = rare, [ERarity.Unique] = rare,
        },
        consumedLast = S.rawPlayerStat("number_of_frenzy_charges_consumed_in_past_8_seconds"),
        hp = {}, rarity = {}, seen = {}, los = {},
    }
end

function H:use(target)
    if not ready_area() or self:tryEscape() then return end
    local ready = eligible(self, target)
    if not ready then return end
    local duration = self:getStat("attack_duration_ms")
    if duration <= 0 then duration = self:calculateAnimationDuration() end
    if duration <= 0 then return end
    local origin = ready.me:getLocation()
    local scan = scan_enemies()
    scan.source = ready.source
    local selected = pick_strike(self, scan, ready.enemy, origin, ready.radius, ready.fallback)
    if not selected then return end
    local now, _, version = State.combatTime()
    if ready.moving and avoid_ice(self, policy_for(self, now, version), ready.me, now, true) then return end
    local source, rarity = ready.source, selected.actor:getRarity()
    if source and scan.policy == "pack" and not scan.avoid and not source.recheckAt
        and State.recheckPack(source.targetGap, ready.age, duration, ready.moving, source.target, target and target.id, selected.id, rarity) then
        source.recheckAt = ready.age + GRACE_MS
        return
    end
    local c = new_chain(self, ready, duration, origin)
    watch_enemies(c, scan, c.radius)
    c.pendingMove, c.target = ready.moving, selected.id
    c.packTarget = scan.policy == "pack" and rarity < ERarity.Rare
    c.id, c.start, c.resumeVersion = Poe.now(), now, version
    local before = self.lastUseTick
    self:super():use(selected.actor, nil)
    if self.lastUseTick == before then return end
    self._chain = c
    self._retryTarget = nil
    if ready.engage then ready.engage._frenzySource = nil end
end

function H:getActionFlag()
    return SkillHandler.ActionFlags.Unknown0400
end

function H:onSkillExecute()
    SkillHandler.onSkillExecute(self)
    local c = self._chain
    if not c then return end
    c.stuckPress = nil
    c.execCount += 1
    c.lastExec = State.combatTime() - c.start
    c.execute = c.execute or c.lastExec
end

local function guards_step(row)
    local step = row._policy and row._policy.step
    if not step or not GUARDED_STEPS[step.reason] or not row:escaping() then return false end
    local me, a = Poe.getLocalPlayer(), action()
    if not me or a and a.busy and not a.move then return false end
    if high_danger(me:getLocation()) ~= false or in_danger(step.to) ~= false then return false end
    local shroud = State.find("[S] Shroud")
    return not (shroud and shroud:dashPending())
end

function H:shouldPreventMovement(target)
    if guards_step(self) then return true end
    local c = self._chain
    if c then
        if in_tail(self) and not c.interrupt and self.settings.cancelEmpty ~= false then return false end
        return c.spent ~= nil or c.guardEnd == nil or self:chainCurrent()
    end
    return SkillHandler.shouldPreventMovement(self, target)
end

function H:updateTarget(target)
    self._activeAt = Poe.now()
    if not ready_area() then return end
    if self._chain then return settle_chain(self) end
    if target and not State.actorId(target) then return end
    if self.item.enabled ~= false then
        self:noteTarget(target)
        self:tryEscape()
    end
end

function H:stopAttacking()
    local c = self._chain
    if c and not c.confirmed then self:finishChain("stopped") end
end

function H:debugText()
    local c, p = self._chain, self._policy
    local text = ("%s, Frenzy %s/%s"):format(c and c.state or "idle", tostring(self._debugFrenzy or "?"), tostring(self._debugNeed or "?"))
    if self._lastResult then text = text .. ", last: " .. self._lastResult end
    if p and p.risk then text = text .. ", danger: " .. p.risk end
    return text
end

return H
