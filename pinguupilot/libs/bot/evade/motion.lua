local Move = require("bot.move")

local M = { speed = 40, lag = 0.1, roll_dist = 47, roll_time = 0.95, vx = 0, vy = 0, locked = 0, stunned = false, rolling = false, body = 2 }

local CELL = 250 / 23
local BASE = 37
local KEEP = 12
local LOOK_MS = 160
local MAX_SPEED = 95
local STAT_MS = 1000
local ROLL_FREE = 0.8
local STUN_S = 0.35
local CAST_MAX = 1.4
local HOLDS = { frozen = true, pinned = true }

local trail = {}
local stat = { at = -math.huge }
local roll = nil
local order = nil
local BUFF_MS = 100
local held = { at = -math.huge, till = 0 }

local function call(o, name, ...)
    local f = o and o[name]
    if not f then return nil end
    local ok, a = pcall(f, o, ...)
    return ok and a or nil
end

local function place(ctx)
    local g = call(ctx.me, "get_ground_position")
    if type(g) == "table" and g.x and math.abs(g.x / CELL - ctx.pos.x) < 4 and math.abs(g.y / CELL - ctx.pos.y) < 4 then return g.x / CELL, g.y / CELL, 25 end
    return ctx.pos.x, ctx.pos.y, 60
end

local function read_stats(ctx)
    if ctx.now - stat.at < STAT_MS then return end
    stat.at = ctx.now
    local v = call(ctx.me, "get_stat", "movement_velocity_+permyriad")
    stat.speed = type(v) == "number" and v > -9000 and v < 30000 and BASE * (1 + v / 10000) or nil
    if stat.speed then
        if not M.measured then
            M.speed = math.clamp(stat.speed, 20, 85)
        elseif M.stat_then and math.abs(stat.speed / M.stat_then - 1) > 0.03 then
            M.speed = math.clamp(M.speed * stat.speed / M.stat_then, 12, 90)
        end
        M.stat_then = stat.speed
    end
    local size = call(ctx.me, "get_object_size")
    if type(size) == "table" then M.body = math.clamp(tonumber(size.footprint or size.size) or 2, 1, 5) end
    local g = core.movement.get_sprint_guard and core.movement.get_sprint_guard()
    if not M.roll_seen then
        local m = math.clamp(M.speed / BASE, 0.5, 2.5)
        M.roll_dist = math.clamp(type(g) == "table" and tonumber(g.roll_distance) or 46 * math.sqrt(m), 25, 75)
        M.roll_time = math.clamp(1 / math.sqrt(m), 0.55, 1.2)
    end
end

local function straight(from, x, y)
    local walked, px, py = 0, from.x, from.y
    for i = 1, #trail do
        local p = trail[i]
        if p.at > from.at then
            walked += math.sqrt((p.x - px) ^ 2 + (p.y - py) ^ 2)
            px, py = p.x, p.y
        end
    end
    local chord = math.sqrt((x - from.x) ^ 2 + (y - from.y) ^ 2)
    return chord, walked > 0 and chord / walked or 1
end

local function watch_roll(ctx, x, y)
    local ok, dr = pcall(core.movement.get_dodge_roll)
    local active = ok and type(dr) == "table" and dr.active == true
    if active and not roll then
        roll = { at = ctx.now, x = x, y = y }
        if order and order.kind == "roll" and ctx.now - order.at < 400 then
            M.lag = math.clamp(M.lag * 0.8 + (ctx.now - order.at) / 1000 * 0.2, 0.05, 0.25)
        end
        order = nil
    elseif not active and roll then
        local d, t = math.sqrt((x - roll.x) ^ 2 + (y - roll.y) ^ 2), (ctx.now - roll.at) / 1000
        if d > 25 and d < 80 and t > 0.4 and t < 1.4 then
            M.roll_dist = M.roll_seen and M.roll_dist * 0.7 + d * 0.3 or d
            M.roll_time = M.roll_seen and M.roll_time * 0.7 + t * 0.3 or t
            M.roll_seen = true
        end
        roll = nil
    end
    M.rolling = active
    M.roll_ready = ok and type(dr) == "table" and dr.ready == true
    M.roll_left = active and math.max(0, M.roll_time * ROLL_FREE - (ctx.now - roll.at) / 1000) or 0
end

local function watch_locks(ctx)
    local a = call(ctx.me, "get_action_state")
    M.stunned, M.acting, M.locked, M.stun_left = false, false, 0, 0
    if type(a) ~= "table" then return end
    M.stunned = a.stunned == true
    local name = tostring(a.action or ""):lower()
    M.acting = a.busy == true and a.moving ~= true and not M.stunned and not name:find("move", 1, true) and not name:find("dodge", 1, true) and not M.rolling
    if M.stunned or M.acting then
        local p = call(ctx.me, "get_action_progress")
        local left = type(p) == "table" and p.active and tonumber(p.remaining_s) or nil
        if M.stunned then
            M.stun_left = math.clamp(left or STUN_S, 0, 1.2)
        elseif left then
            M.locked = math.clamp(left, 0, CAST_MAX)
        end
    end
    if ctx.now - held.at >= BUFF_MS then
        held.at, held.till = ctx.now, 0
        local ok, buffs = pcall(ctx.me.get_buffs, ctx.me)
        for _, b in ipairs(ok and type(buffs) == "table" and buffs or {}) do
            if HOLDS[b.name] then held.till = math.max(held.till, ctx.now + (tonumber(b.time_left) or 0.5) * 1000) end
        end
    end
    if held.till > ctx.now then M.stun_left = math.max(M.stun_left, (held.till - ctx.now) / 1000) end
end

function M.ordered(kind, now)
    order = { kind = kind, at = now }
end

function M.update(ctx)
    local x, y, window = place(ctx)
    M.x, M.y = x, y
    local last = trail[#trail]
    if last and (ctx.now - last.at > 300 or math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2) > 25) then trail = {} end
    watch_roll(ctx, x, y)
    watch_locks(ctx)
    read_stats(ctx)
    trail[#trail + 1] = { at = ctx.now, x = x, y = y }
    if #trail > KEEP then table.remove(trail, 1) end
    local from = trail[1]
    for i = #trail, 1, -1 do
        from = trail[i]
        if ctx.now - from.at >= window then break end
    end
    local dt = (ctx.now - from.at) / 1000
    if dt > 0.02 then
        M.vx, M.vy = (x - from.x) / dt, (y - from.y) / dt
    else
        M.vx, M.vy = 0, 0
    end
    local v = math.sqrt(M.vx ^ 2 + M.vy ^ 2)
    if v > MAX_SPEED then
        M.vx, M.vy, v = 0, 0, 0
        trail = { { at = ctx.now, x = x, y = y } }
    end
    M.moving = v > 6
    if M.rolling or M.acting or M.stunned or Move.sprinting() then
        M.clean_since = nil
        return
    end
    M.clean_since = M.clean_since or ctx.now
    if ctx.now - M.clean_since < LOOK_MS * 2 then return end
    for i = 1, #trail do
        local p = trail[i]
        if ctx.now - p.at <= LOOK_MS + 40 then
            local chord, part = straight(p, x, y)
            local s = chord / math.max(0.05, (ctx.now - p.at) / 1000)
            if ctx.now - p.at >= LOOK_MS - 40 and part > 0.96 and s > 14 and s < MAX_SPEED then
                local steady = M.steady and math.abs(s - M.steady) < s * 0.12
                M.steady = s
                if steady then
                    M.speed = M.measured and M.speed * 0.85 + s * 0.15 or s
                    M.measured = true
                end
            end
            break
        end
    end
end

function M.world(goal)
    local lag, vx, vy = M.lag, M.vx, M.vy
    if M.rolling and M.roll_left > 0 then
        lag = math.max(lag, M.roll_left)
    elseif goal then
        local left = math.sqrt((goal.x - M.x) ^ 2 + (goal.y - M.y) ^ 2)
        local way = math.sqrt(vx * vx + vy * vy) * lag
        if way > left then vx, vy = vx * left / way, vy * left / way end
    end
    if M.stun_left > 0 or M.acting then vx, vy = 0, 0 end
    return {
        x = M.x, y = M.y, vx = vx, vy = vy, speed = M.speed * 0.94, lag = lag,
        locked = math.max(M.locked, M.stun_left), body = M.body + 1,
    }
end

function M.can_roll()
    return not M.rolling and M.stun_left <= 0
end

function M.reset()
    trail, roll, order = {}, nil, nil
    held = { at = -math.huge, till = 0 }
    M.vx, M.vy, M.locked, M.stun_left, M.rolling, M.stunned, M.acting = 0, 0, 0, 0, false, false, false
end
M.stun_left, M.roll_left = 0, 0

return M
