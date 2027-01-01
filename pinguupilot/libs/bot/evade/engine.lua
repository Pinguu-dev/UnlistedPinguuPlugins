local Move = require("bot.move")
local P = require("bot.evade.planner")
local Motion = require("bot.evade.motion")
local Dangers = require("bot.evade.dangers")
local okR, Patterns = pcall(require, "bot.evade.runner")

local E = { status = nil, free = math.huge, motion = Motion, dangers = Dangers, patterns = okR and Patterns or nil }

if not okR then core.log_warning("Bot: evade patterns unavailable: " .. tostring(Patterns)) end

if E.patterns and core.register_callback then
    pcall(core.register_callback, "on_entity_added", function(e) pcall(Patterns.added, e) end)
    pcall(core.register_callback, "on_entity_removed", function(id) pcall(Patterns.removed, id) end)
end

local OWNER = "bot_dangers"
local PUBLISH_MS = 66
local PUBLISH_S = 0.8
local PUBLISH_TTL = 0.3
local REACH = 48
local MOVE_MS = 120
local ROLL_GAP_MS = 90
local RESEND_MS = 150
local RESEND_CELLS = 2
local STALL_MS = 20
local ON_PATH = 8
local HOLD_MAX_MS, HOLD_REST_MS = 6000, 800
local FINISH_S = 0.7
local KEEP_COST = 0.06
local IMMINENT_S = 0.25
local AHEAD = 60
local TOL, TOL_MIN, TOL_WAIT, TOL_WAIT_MAX = 0.08, 0.025, 0.12, 0.6
local TOL_SETUP = 0.3
local ROLL_WORTH, ROLL_WORTH_LOW = 0.1, 0.04
local BLINK_JUMP, BLINK_WORTH = 0.35, 0.16
local MIN_SLACK = 0.12
local LOW_LIFE = 0.5
local SHORT = 0.05
local EXPLOSION_R, EXPLOSION_MS, EXPLOSION_WEIGHT = 14, 1300, 0.45
local VOLATILE_R, VOLATILE_NEAR, VOLATILE_WEIGHT = 9, 22, 0.4
local KEEP_PART, STEP_MS, STRIKE_MS = 0.75, 380, 450
local HURT_SHARE, HURT_MS, HURT_HOLD_MS, WEAK = 0.05, 2000, 6000, 0.6
local step = { rest = -math.huge }
local hurt, hurt_until = {}, -math.huge
local aim_since = nil
local pushed = { rest = -math.huge }
local PUSH_MS, PUSH_CELLS, PUSH_REST_MS = 700, 2, 800
local ROLL_START_MS = 300
local POOL_HOLD_MS = 1000
local MANA_HIT = 0.12
local AIM_REACT, AIM_PATIENCE_MS = 0.05, 700
local PASS_MAX_S = 4
local GUARD_MAX_MS = 15000
local POOL_COST, POOL_MAX_MS, POOL_REST_MS = 0.15, 1200, 2000
local guard = { rest = -math.huge, since = nil, seen = -math.huge, pool_rest = -math.huge, pool_seen = -math.huge }
local LOST_SHARE = 0.01
local BLAME_MS = 300
local RARITY = { normal = "white", white = "white", magic = "magic", rare = "rare", unique = "unique" }

local sent = { at = -math.huge }
local hold = { rest = -math.huge }
local blasts, tags = {}, {}
local expected = {}
local published, published_at = false, -math.huge
local acted_at, waiting_since = -math.huge, nil
local until_at, roll_at, refused_at = -math.huge, -math.huge, -math.huge
local last_dir = nil
local told = {}
local life, body_life, mana, ward = nil, nil, nil, nil
local planned = nil
E.stats = { hits = 0, dodges = 0, rolls = 0 }

local function once(key, text)
    if told[key] then return end
    told[key] = true
    core.log(text)
end

local function dist(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local function start_of(h)
    return h.t or h.moment or math.max(0, h.t0 or 0)
end

local OUTLINE = {
    circle = function(s) return { kind = "circle", x = s.x, y = s.y, radius = s.radius + 1 } end,
    ring = function(s) return { kind = "ring", x = s.x, y = s.y, inner = math.max(0.5, s.inner - 1), outer = s.outer + 1 } end,
    box = function(s) return { kind = "box", from = s.from, to = s.to, width = s.width + 2 } end,
    pill = function(s) return { kind = "pill", from = s.from, to = s.to, radius = s.radius + 1 } end,
    polygon = function(s) return #s.points <= 256 and { kind = "polygon", points = s.points } or nil end,
    cone = function(s) return { kind = "cone", x = s.x, y = s.y, to = s.to, angle = s.angle } end,
    sector = function(s)
        local pts, steps = {}, math.max(2, math.ceil(math.deg(s.half) / 8))
        for i = -steps, steps do
            local a = s.mid + s.half * i / steps
            pts[#pts + 1] = { x = s.x + math.cos(a) * (s.outer + 1), y = s.y + math.sin(a) * (s.outer + 1) }
        end
        if (s.inner or 0) > 2 then
            for i = steps, -steps, -1 do
                local a = s.mid + s.half * i / steps
                pts[#pts + 1] = { x = s.x + math.cos(a) * (s.inner - 1), y = s.y + math.sin(a) * (s.inner - 1) }
            end
        elseif s.half < math.pi - 0.05 then
            pts[#pts + 1] = { x = s.x, y = s.y }
        end
        return { kind = "polygon", points = pts }
    end,
}

local function outline(h)
    if h.test == "shot" then
        local t = math.min(h.t1, PUBLISH_S)
        return { kind = "pill", from = { x = h.x, y = h.y }, to = { x = h.x + h.vx * t, y = h.y + h.vy * t }, radius = h.radius + 1 }
    end
    if h.test == "wave" and not h.shape then return { kind = "circle", x = h.x, y = h.y, radius = h.r1 + 1 } end
    return h.shape and OUTLINE[h.shape.kind] and OUTLINE[h.shape.kind](h.shape) or nil
end

local function publish(ctx, list)
    if ctx.now - published_at < PUBLISH_MS then return end
    published_at = ctx.now
    local out = {}
    for _, h in ipairs(list) do
        if not h.quiet and h.kind ~= "ground" and #out < 500 and start_of(h) <= PUBLISH_S then
            local s = outline(h)
            if s then
                s.high, s.ttl, s.label = not h.noroll, PUBLISH_TTL, h.kind
                out[#out + 1] = s
            end
        end
    end
    if #out == 0 and not published then return end
    local ok, done, why = pcall(core.nav.set_danger_shapes, OWNER, out)
    if not ok or not done then once("shapes", "Bot: danger shapes refused: " .. tostring(ok and why or done)) end
    published = #out > 0
end

local function monster_tags(id, e)
    local t = tags[id]
    if t == nil then
        local ok, v = pcall(e.get_hazard_tags, e)
        t = ok and type(v) == "table" and v or false
        tags[id] = t
    end
    return t
end

local function monsters(ctx, cfg, list)
    local share = E.share or 1
    local crowd = {}
    local melee = ctx.pilot.melee ~= nil and ctx.pilot.melee()
    if melee and (cfg.white or cfg.magic or cfg.rare or cfg.unique) then once("melee", "Bot: your skills hit in melee only, not keeping a distance from the monsters") end
    for _, m in ipairs(require("snapshot").threats({ range = 60, limit = 40 }) or {}) do
        if m.x and m.y and (m.health_percent == nil or m.health_percent > 0) then
            local r = m.boss and "unique" or RARITY[m.rarity or ""] or "white"
            local far = cfg[r] == true and (tonumber(cfg["distance_" .. r]) or tonumber(cfg.distance) or 25) or 0
            if far > 0 and not melee then
                crowd[#crowd + 1] = { x = m.x, y = m.y, near = far, weight = 0.1, keep = true }
            else
                crowd[#crowd + 1] = { x = m.x, y = m.y, near = 16, weight = share < LOW_LIFE and 0.05 or 0.012 }
            end
            if cfg.volatile == true and m.id and m.entity then
                local t = monster_tags(m.id, m.entity)
                if t and (t.volatile or t.uses_suicide_explode) then
                    crowd[#crowd + 1] = { x = m.x, y = m.y, near = VOLATILE_NEAR, weight = 0.2 }
                    list[#list + 1] = { test = "zone", shape = { kind = "circle", x = m.x, y = m.y, radius = VOLATILE_R }, t0 = 0, t1 = 1.3, enter = 0.1, weight = VOLATILE_WEIGHT, kind = "volatile", key = "volatile" }
                end
            end
        end
    end
    return crowd
end

local function explosions(ctx, cfg, list)
    if cfg.on_death == false then return end
    for i = #blasts, 1, -1 do
        local b = blasts[i]
        local left = (b.till - ctx.now) / 1000
        if left <= 0 then
            table.remove(blasts, i)
        else
            list[#list + 1] = { test = "zone", shape = { kind = "circle", x = b.x, y = b.y, radius = EXPLOSION_R }, t0 = 0, t1 = left, enter = 0.1, weight = EXPLOSION_WEIGHT, kind = "explosion", key = "explosion" }
        end
    end
end

function E.died(e)
    local ok, t = pcall(e.get_hazard_tags, e)
    if not ok or type(t) ~= "table" or not (t.explodes_on_death or t.volatile) then return end
    local p = e:get_position()
    if p then blasts[#blasts + 1] = { x = p.x, y = p.y, till = core.get_update_time() + EXPLOSION_MS } end
end

local function learn(ctx, list, v)
    local track = P.still({ x = Motion.x, y = Motion.y })
    for _, h in ipairs(list) do
        if h.kind ~= "ground" and not h.guess and h.key and start_of(h) <= 0.12 then
            local one = { h }
            if P.cost(one, track, Motion.body + 1) >= math.max(h.weight, h.enter or 0) * 0.9 then
                expected[h.key] = { at = ctx.now, weight = math.max(h.weight, h.enter or 0), h = h }
            end
        end
    end
    local left = v and v.left
    local solid = v and v.life + v.es
    local drained = v and v.part > 0 and mana and mana - v.mana > v.mana_max * MANA_HIT
    if left and life and not v.spent and v.full > 0 and life - left > v.full * LOST_SHARE and (solid < body_life - 1 or drained or v.part <= 0) then
        local share = (life - left) / v.full
        local best, key = nil, nil
        for k, x in pairs(expected) do
            if ctx.now - x.at <= BLAME_MS and (not best or x.weight > best.weight) then best, key = x, k end
        end
        E.stats.hits += 1
        hurt[#hurt + 1] = { at = ctx.now, share = share }
        if key then Dangers.learn(key, share) end
        if share >= 0.1 then
            core.log(string.format("Bot: hit for %d%% by %s, was %s, plan %s, stunned %s, speed %.0f, lost life %.0f mana %.0f ward %.0f", math.floor(share * 100 + 0.5), key or "something not announced",
                tostring(ctx.bot.status), planned and string.format("%s risk %.2f", planned.kind, planned.risk) or "none", tostring(Motion.stunned), Motion.speed, body_life - solid, (mana or v.mana) - v.mana, (ward or v.ward) - v.ward))
        end
    end
    life, body_life, mana, ward = left, solid, v and v.mana, v and v.ward
    for k, x in pairs(expected) do
        if ctx.now - x.at > BLAME_MS then expected[k] = nil end
    end
end

local function hurting(cfg, now)
    if cfg.hard_hits == false then return false end
    local sum = 0
    for i = #hurt, 1, -1 do
        if now - hurt[i].at > HURT_MS then table.remove(hurt, i) else sum += hurt[i].share end
    end
    if sum >= HURT_SHARE or (E.share or 1) < WEAK and sum > 0 then hurt_until = math.max(hurt_until, hurt[#hurt].at + HURT_HOLD_MS) end
    return now < hurt_until
end

local function reach_fn(w)
    local cache, tight = {}, false
    return function(i)
        local r = cache[i]
        if r then return r end
        local d = P.dirs[i]
        local from, to = { x = math.floor(w.x), y = math.floor(w.y) }, { x = math.floor(w.x + d.x * REACH), y = math.floor(w.y + d.y * REACH) }
        local ok, ray = pcall(core.nav.raycast, from, to, { layer = "walk", object_size = not tight and math.floor(Motion.body) or nil })
        if ok and type(ray) == "table" and ray.blocked and not tight and ray.hit and dist(ray.hit, from) < 1.5 then
            tight = true
            ok, ray = pcall(core.nav.raycast, from, to, { layer = "walk" })
        end
        r = 0
        if ok and type(ray) == "table" then
            if not ray.blocked then
                r = REACH
            else
                local stop = ray.last_free or ray.hit
                r = stop and math.max(0, dist(w, stop) - 1.5) or 0
            end
        end
        while r > 2 and Move.fenced({ x = w.x + d.x * r, y = w.y + d.y * r }) and not Move.fenced(w) do r -= 4 end
        cache[i] = r
        return r
    end
end

local function goal_of(ctx, cfg, ahead)
    if ahead and #ahead > 0 then
        local c = ahead[math.min(#ahead, 8)]
        return { x = c.x, y = c.y, far = 0, pull = 0.002 }
    end
    local tid = ctx.pilot.target_id()
    local e = tid and core.object_manager.get_entity(tid)
    local p = e and e:get_position()
    if not p then return nil end
    local far = ctx.pilot.reach and ctx.pilot.reach() or 0
    return { x = p.x, y = p.y, far = far > 0 and far * 0.95 or 40, pull = cfg.stay_in_range and 0.02 or 0.003, target = true, unique = e:get_rarity() == "unique", dist = dist(p, ctx.pos) }
end

local function roll_of(cfg, w, threats, goal, now)
    if cfg.dodge == false or not Motion.can_roll() or now - roll_at < 300 or now - refused_at < ROLL_GAP_MS then return nil end
    local boss = goal and goal.unique == true
    local low = cfg.dodge_high_only == false or cfg.dodge_low_near_boss == true and boss
    local track, good = P.stand(w), false
    for _, h in ipairs(threats) do
        if (not h.noroll or low) and (cfg.dodge_boss_only ~= true or h.boss) and P.cost({ h }, track, w.body) > TOL_MIN then
            good = true
            break
        end
    end
    if not good or not Move.can_roll() then return nil end
    if Move.blink_ready() then return { dist = 40, time = 0.7, jump = BLINK_JUMP, worth = BLINK_WORTH } end
    return { dist = Motion.roll_dist, time = Motion.roll_time, worth = low and ROLL_WORTH_LOW or ROLL_WORTH }
end

local function own(fn, ...)
    Move.dodging = true
    local ok, a, b = pcall(fn, ...)
    Move.dodging = false
    if not ok then error(a, 0) end
    return a, b
end

local function steer(ctx, cell, force)
    local stalled = not Motion.moving and not Motion.acting and Motion.stun_left <= 0
    if not force and sent.cell and ctx.now - sent.at < (stalled and Motion.lag * 1000 + STALL_MS or RESEND_MS) and dist(sent.cell, cell) < RESEND_CELLS then return true end
    if ctx.pilot.drop then ctx.pilot.drop() end
    local ok, why = own(Move.urgent, ctx, cell)
    if ok == false then
        sent.cell = nil
        E.refused = tostring(why)
        return false
    end
    if not sent.cell or dist(sent.cell, cell) >= RESEND_CELLS then sent.first = ctx.now end
    sent.cell, sent.at = { x = cell.x, y = cell.y }, ctx.now
    E.move = { kind = "walk", x = cell.x, y = cell.y, at = ctx.now }
    return true
end

local function halt(ctx)
    if sent.stopped and ctx.now - sent.stopped < 400 and not Motion.moving then return end
    sent.stopped, sent.cell = ctx.now, nil
    own(Move.halt, ctx)
end

local function note(ctx, threats, w)
    local t, h = P.first_hit(w, threats)
    E.due = h and { t = t, kind = h.kind, skill = h.skill, boss = h.boss == true } or nil
    return t, h
end

local function say(ctx, plan, risk, t, h)
    if ctx.now - (E.logged or -math.huge) < 2000 then return end
    E.logged = ctx.now
    core.log(string.format("Bot: danger %s%s in %.2f s, %s %.0f cells, risk %.2f instead of %.2f", h and tostring(h.kind) or "?", h and h.skill and " " .. tostring(h.skill) or "", t or 0, plan.kind, plan.dist, plan.risk, risk))
end

local function kite(ctx, w, all, goal)
    if w.locked > 0 or ctx.now < step.rest or Motion.rolling then return false end
    local fighting = goal and goal.target and goal.dist <= goal.far
    if not fighting and Move.travelling(ctx.now, ctx.pos) then return false end
    local close = false
    for _, m in ipairs(w.crowd) do
        if m.keep and dist(m, w) < m.near * (step.on and 1 or KEEP_PART) then
            close = true
            break
        end
    end
    if not close or step.on and ctx.now > step.till then
        if step.on then step = { rest = ctx.now + STRIKE_MS } end
        return false
    end
    if not step.on then step = { on = true, till = ctx.now + STEP_MS, rest = 0 } end
    w.roll = nil
    local plan = P.best(w, all, true)
    if plan.kind ~= "walk" then
        step = { rest = ctx.now + STRIKE_MS }
        return false
    end
    E.status = "keeping the distance"
    until_at, E.free = ctx.now + 50, 0
    if not sent.cell or not step.sent or dist(w, sent.cell) < 4 then
        steer(ctx, plan)
        step.sent = true
    end
    last_dir = { x = plan.dx, y = plan.dy }
    return true
end

local function held_fast(ctx, w)
    if w.locked > 0 or Motion.rolling or ctx.now - roll_at < 1000 or not pushed.x or ctx.now - pushed.seen > 300 or dist(pushed, w) > PUSH_CELLS then
        pushed = { x = w.x, y = w.y, at = ctx.now, seen = ctx.now, rest = pushed.rest }
        return false
    end
    pushed.seen = ctx.now
    if ctx.now - pushed.at < PUSH_MS then return false end
    pushed = { rest = ctx.now + PUSH_REST_MS }
    return true
end

local function escape(ctx, w, plan, risk)
    if ctx.now - roll_at < ROLL_START_MS and not Motion.rolling then
        until_at, E.free, E.status = ctx.now + MOVE_MS, 0, "dodging"
        return true
    end
    if ctx.now < pushed.rest or held_fast(ctx, w) then
        until_at, E.free = -math.huge, math.huge
        return false
    end
    until_at = ctx.now + MOVE_MS
    E.free = 0
    last_dir = plan.dx and { x = plan.dx, y = plan.dy } or last_dir
    if plan.kind == "roll" then
        if ctx.pilot.drop then ctx.pilot.drop() end
        local ok = own(Move.roll, ctx, { x = plan.x, y = plan.y }, 0, true)
        if ok then
            roll_at, sent.cell = ctx.now, nil
            E.move = { kind = "roll", x = plan.x, y = plan.y, at = ctx.now }
            Motion.ordered("roll", ctx.now)
            E.stats.rolls += 1
            E.status = "dodging"
            return true
        end
        refused_at = ctx.now
        w.roll = nil
        plan = P.best(w, w.all)
        if plan.kind ~= "walk" then
            E.status = "evading"
            return true
        end
    end
    E.stats.dodges += 1
    steer(ctx, plan)
    E.status = "evading"
    return true
end

local function passing(threats)
    local out = {}
    for _, h in ipairs(threats) do
        if h.kind ~= "ground" and not h.old and not (h.test == "zone" and h.t1 > PASS_MAX_S) then out[#out + 1] = h end
    end
    return out
end

function E.clear_way(cell)
    local v = E.view
    if not v or core.get_update_time() - v.at > 200 or #v.threats == 0 then return true end
    v.moving = v.moving or passing(v.threats)
    if #v.moving == 0 then return true end
    v.risk = v.risk or P.cost(v.moving, P.stand(v.w), v.w.body)
    return P.cost(v.moving, P.path(v.w, { cell }), v.w.body) <= math.max(v.tol, v.risk)
end

function E.tick(ctx, v)
    local cfg = ctx.cfg.evade
    E.status, E.due = nil, nil
    if not cfg.enabled then
        if published then E.clear() end
        E.free = math.huge
        return false
    end
    Motion.update(ctx)
    E.share = v and v.share or 1
    if Motion.acting or ctx.pilot.casting() then acted_at, waiting_since, aim_since = ctx.now, nil, nil end
    local list = Dangers.collect(ctx, cfg)
    if E.patterns then
        E.patterns.idle = #list == 0
        local ok, more = pcall(E.patterns.update, ctx, cfg, Dangers.covers)
        if ok then
            for _, h in ipairs(more or {}) do
                h.key = h.key or "pattern:" .. tostring(h.skill)
                list[#list + 1] = h
            end
        else
            once("patterns", "Bot: evade patterns error: " .. tostring(more))
        end
    end
    if Motion.measured and not told.measured then
        once("measured", string.format("Bot: evade measured: walking %.0f cells/s, roll %.0f cells in %.2f s, orders take %.2f s", Motion.speed, Motion.roll_dist, Motion.roll_time, Motion.lag))
    end
    explosions(ctx, cfg, list)
    local crowd = monsters(ctx, cfg, list)
    learn(ctx, list, v)
    publish(ctx, list)
    local w = Motion.world(sent.cell and ctx.now - sent.at < 1500 and sent.cell or Move.ordered)
    w.crowd, w.last = crowd, ctx.now - until_at < 250 and last_dir or nil
    w.reach = reach_fn(w)
    local all = P.near(w, list)
    local threats = {}
    local every = hurting(cfg, ctx.now)
    local crossing = ctx.now < guard.pool_rest and Move.travelling(ctx.now, ctx.pos)
    for _, h in ipairs(all) do
        if (every or not h.quiet) and not (crossing and h.kind == "ground") then threats[#threats + 1] = h end
    end
    w.all = all
    local ahead = Motion.moving and Move.travelling(ctx.now, ctx.pos) and Move.ahead(ctx.pos, AHEAD) or nil
    local first = ahead and ahead[math.min(#ahead, 3)]
    if first and (first.x - w.x) * w.vx + (first.y - w.y) * w.vy <= 0 then ahead = nil end
    if ahead and Move.ordered then
        local near = math.huge
        for i = 1, #ahead do near = math.min(near, dist(ahead[i], Move.ordered)) end
        if near > ON_PATH then ahead = { Move.ordered } end
    end
    local goal = goal_of(ctx, cfg, ahead)
    w.goal = goal
    local tol = math.max(TOL_MIN, TOL * E.share)
    if cfg.strike ~= false and goal and goal.target and #threats > 0 then
        waiting_since = waiting_since or ctx.now
        local over = (ctx.now - waiting_since) / 1000 - (tonumber(cfg.strike_every) or 2)
        if over > 0 then tol += math.min(TOL_WAIT_MAX, TOL_WAIT * (1 + over)) * E.share end
    end
    if ctx.pilot.setup ~= nil and ctx.pilot.setup() then
        tol += TOL_SETUP * E.share
    end
    E.view = { at = ctx.now, w = w, threats = threats, tol = tol }
    if not (goal and goal.target) then waiting_since = nil end
    if #threats == 0 then
        E.free, hold.since = math.huge, nil
        return not ahead and kite(ctx, w, all, goal)
    end
    local risk = P.cost(threats, P.stand(w), w.body)
    local t, h = note(ctx, threats, w)
    if sent.cell and ctx.now - sent.at < 900 and dist(w, sent.cell) > 1.5 and ctx.now < until_at + 200 then
        local on = P.cost(threats, P.path(w, { sent.cell }, (ctx.now - sent.first) / 1000), w.body)
        local soon = math.huge
        for _, x in ipairs(threats) do
            if x.kind ~= "ground" then soon = math.min(soon, start_of(x)) end
        end
        if on <= math.min(tol, P.CLEAN) and (risk > tol or soon < FINISH_S) then
            until_at = ctx.now + MOVE_MS
            E.free, E.status = 0, "evading"
            planned = { kind = "walk", risk = on, dist = dist(w, sent.cell) }
            steer(ctx, sent.cell)
            if E.move then E.move.at = ctx.now end
            return true
        end
    end
    local order = Move.ordered
    if order and risk <= tol and not Motion.rolling and dist(w, order) > 3 and not E.clear_way(order) then
        halt(ctx)
        Move.ordered = nil
        E.free = math.huge
        E.status = "waiting for the attack to end"
        return true
    end
    if ahead and #ahead > 0 then
        local path = P.cost(threats, P.path(w, ahead), w.body)
        if path <= tol then
            E.free = risk <= tol and math.huge or math.max(0, (t or 0) - 0.4)
            hold.since = nil
            return false
        end
        if risk <= tol then
            hold.since = hold.since or ctx.now
            local timed = {}
            for _, x in ipairs(threats) do
                if x.kind ~= "ground" then timed[#timed + 1] = x end
            end
            local pool = P.cost(timed, P.path(w, ahead), w.body) <= tol
            if ctx.now - hold.since > (pool and POOL_HOLD_MS or HOLD_MAX_MS) then
                if pool then guard.pool_rest = ctx.now + POOL_REST_MS end hold.rest, hold.since = ctx.now + HOLD_REST_MS, nil end
            if ctx.now >= hold.rest then
                halt(ctx)
                E.free, E.status = math.huge, "waiting for the attack to end"
                return true
            end
            E.free = math.huge
            return false
        end
    elseif risk <= tol then
        E.free = math.huge
        return not ahead and kite(ctx, w, all, goal)
    end
    w.roll = roll_of(cfg, w, threats, goal, ctx.now)
    local plan = P.best(w, all)
    planned = plan
    say(ctx, plan, risk, t, h)
    if plan.kind == "walk" and sent.cell and ctx.now - until_at < 150 and dist(w, sent.cell) > 3 then
        local on = P.cost(threats, P.path(w, { sent.cell }, (ctx.now - sent.first) / 1000), w.body)
        if on <= plan.risk + KEEP_COST and on < risk - SHORT then
            plan = { kind = "walk", x = sent.cell.x, y = sent.cell.y, risk = on, dist = dist(w, sent.cell), dx = (sent.cell.x - w.x) / dist(w, sent.cell), dy = (sent.cell.y - w.y) / dist(w, sent.cell) }
            planned = plan
        end
    end
    if plan.kind == "stay" or risk - P.cost(threats, plan.kind == "roll" and P.roll(w, plan.dx, plan.dy, plan.dist) or P.walk(w, plan.dx, plan.dy, plan.dist), w.body) < SHORT * 0.5 then
        E.free = t and t > IMMINENT_S and risk > 0.2 and 0 or math.huge
        return false
    end
    if plan.kind == "walk" and goal and goal.target and not ahead and t and t > (tonumber(cfg.react) or 1) then
        local slack = P.slack(w, all, plan)
        if slack > MIN_SLACK then
            E.free, E.status = slack - 0.05, "attacking until the hit"
            if Motion.moving then halt(ctx) end
            return true
        end
    end
    return escape(ctx, w, plan, risk)
end

local function into_pool(cell, now)
    local v = E.view
    if not v or now - v.at > 200 or now < guard.pool_rest then return false end
    if not v.pools then
        v.pools = {}
        for _, h in ipairs(v.threats) do
            if h.kind == "ground" then v.pools[#v.pools + 1] = h end
        end
        v.pool_risk = P.cost(v.pools, P.stand(v.w), v.w.body)
    end
    if #v.pools == 0 or P.cost(v.pools, P.path(v.w, { cell }), v.w.body) <= math.max(POOL_COST, v.pool_risk) then return false end
    if not guard.pool or now - guard.pool_seen > 300 then guard.pool = now end
    guard.pool_seen = now
    if now - guard.pool <= POOL_MAX_MS then return true end
    guard.pool, guard.pool_rest = nil, now + POOL_REST_MS
    return false
end

Move.guard = function(cell)
    local now = core.get_update_time()
    if into_pool(cell, now) then return false end
    if now < guard.rest or E.clear_way(cell) then return true end
    if not guard.since or now - guard.seen > 300 then guard.since = now end
    guard.seen = now
    if now - guard.since > GUARD_MAX_MS then
        guard.rest, guard.since = now + HOLD_REST_MS, nil
        return true
    end
    return false
end

function E.evading()
    return core.get_update_time() < until_at
end

function E.under_fire()
    local now = core.get_update_time()
    return waiting_since ~= nil and now - waiting_since > 400 and E.view ~= nil and now - E.view.at < 200 and #E.view.threats > 0
end

function E.may_act(ms)
    if E.evading() then return false end
    local now = core.get_update_time()
    if not E.view or now - E.view.at > 200 then return true end
    local need = math.min((tonumber(ms) or 0) / 1000, P.HORIZON)
    if Dangers.aimed and need > 0.1 and need > Dangers.aimed + AIM_REACT then
        aim_since = aim_since or now
        if now - aim_since < AIM_PATIENCE_MS then return false end
    end
    return E.free >= need and E.free > 0.05
end

function E.clear()
    if published then pcall(core.nav.set_danger_shapes, OWNER, {}) end
    published = false
    if E.patterns then pcall(E.patterns.clear) end
    Dangers.clear()
    Motion.reset()
    E.free, E.due, E.status, E.view, E.move, life = math.huge, nil, nil, nil, nil, nil
    until_at, waiting_since, last_dir = -math.huge, nil, nil
    step, hurt, hurt_until = { rest = -math.huge }, {}, -math.huge
    aim_since, pushed = nil, { rest = -math.huge }
    sent, hold, blasts, expected = { at = -math.huge }, { rest = -math.huge }, {}, {}
end

function E.on_area()
    E.clear()
    Dangers.on_area()
    tags, told = {}, {}
end

return E
