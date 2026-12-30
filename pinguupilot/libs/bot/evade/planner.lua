local P = {}

local DIRS = 24
local WALKS = { 7, 12, 18, 27, 38 }
local WAITS = { 0.1, 0.2, 0.35, 0.5, 0.7, 0.9 }
local ROLL_STEPS = { { 0.25, 0.4375, true }, { 0.52, 0.7696, true }, { 0.8, 0.96, false } }
local HORIZON = 1.8
local HIT_SLACK = 0.09
local SOFT = 1.6
local SOFT_COST = 0.06
local ZONE_STEP = 0.12
local WAVE_STEP = 0.06
local MIN_REACH = 2
local SPIN_PAD = 2
local CLEAN = 0.02

P.DIRS, P.HORIZON, P.CLEAN = DIRS, HORIZON, CLEAN

local sqrt, abs, max, min, huge = math.sqrt, math.abs, math.max, math.min, math.huge
local cos, sin, atan2, pi = math.cos, math.sin, math.atan2, math.pi

local dirs = {}
for i = 1, DIRS do
    local a = (i - 1) * 2 * pi / DIRS
    dirs[i] = { x = cos(a), y = sin(a) }
end
P.dirs = dirs

local function to_segment(x, y, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local len = dx * dx + dy * dy
    local t = len > 0 and max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / len)) or 0
    local ex, ey = x - ax - dx * t, y - ay - dy * t
    return sqrt(ex * ex + ey * ey)
end

local gap = {}

function gap.circle(s, x, y)
    local dx, dy = x - s.x, y - s.y
    return sqrt(dx * dx + dy * dy) - s.radius
end

function gap.ring(s, x, y)
    local dx, dy = x - s.x, y - s.y
    local d = sqrt(dx * dx + dy * dy)
    return max(d - s.outer, s.inner - d)
end

function gap.box(s, x, y)
    local dx, dy = s.to.x - s.from.x, s.to.y - s.from.y
    local len = sqrt(dx * dx + dy * dy)
    if len < 0.01 then return huge end
    dx, dy = dx / len, dy / len
    local px, py = x - s.from.x, y - s.from.y
    local along, side = px * dx + py * dy, abs(px * dy - py * dx)
    return max(-along, along - len, side - s.width / 2)
end

function gap.pill(s, x, y)
    return to_segment(x, y, s.from.x, s.from.y, s.to.x, s.to.y) - s.radius
end

function gap.sector(s, x, y)
    local dx, dy = x - s.x, y - s.y
    local d = sqrt(dx * dx + dy * dy)
    local round = max(d - s.outer, (s.inner or 0) - d)
    if s.half >= pi or d < 0.01 then return round end
    local off = abs((atan2(dy, dx) - s.mid + pi) % (2 * pi) - pi) - s.half
    if off <= 0 then return max(round, d * sin(max(off, -pi / 2))) end
    return max(round, off >= pi / 2 and d or d * sin(off))
end

function gap.cone(s, x, y)
    local dx, dy = s.to.x - s.x, s.to.y - s.y
    s.outer, s.mid, s.half = sqrt(dx * dx + dy * dy), atan2(dy, dx), math.rad(s.angle) / 2
    s.kind = "sector"
    return gap.sector(s, x, y)
end

function gap.polygon(s, x, y)
    local pts, inside, near = s.points, false, huge
    local j = #pts
    for i = 1, #pts do
        local a, b = pts[i], pts[j]
        if (a.y > y) ~= (b.y > y) and x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x then inside = not inside end
        near = min(near, to_segment(x, y, a.x, a.y, b.x, b.y))
        j = i
    end
    return inside and -near or near
end

local function gap_of(s, x, y)
    return gap[s.kind](s, x, y)
end
P.gap = gap_of

local function soft(d, weight)
    if d < 0 then return weight end
    if d < SOFT then return weight * SOFT_COST * (1 - d / SOFT) end
    return 0
end

local function at(track, t)
    local seg = track[#track]
    for i = 1, #track do
        if t < track[i].till then
            seg = track[i]
            break
        end
    end
    local dt = t - seg.at
    return seg.x + seg.vx * dt, seg.y + seg.vy * dt, seg.dodge
end
P.at = at

local test = {}

function test.hit(h, track, body)
    local slack = h.slack or HIT_SLACK
    if h.immune then
        local _, _, dodge = at(track, h.t)
        if dodge then return 0 end
    end
    local worst = huge
    for k = -1, 1 do
        local t = h.t + k * slack
        if t >= 0 or k == 1 then
            local x, y = at(track, max(0, t))
            local d = gap_of(h.shape, x, y) - body
            if d < worst then worst = d end
        end
    end
    return soft(worst, h.weight)
end

function test.shot(h, track, body)
    local reach, near = h.radius + body, huge
    for i = 1, #track do
        local seg = track[i]
        local t0, t1 = max(seg.at, h.t0 or 0), min(seg.till, h.t1)
        if t1 > t0 and not (seg.dodge and h.immune) then
            local x = seg.x + seg.vx * (t0 - seg.at) - h.x - h.vx * t0
            local y = seg.y + seg.vy * (t0 - seg.at) - h.y - h.vy * t0
            local vx, vy = seg.vx - h.vx, seg.vy - h.vy
            local vv = vx * vx + vy * vy
            local t = vv > 0 and max(0, min(t1 - t0, -(x * vx + y * vy) / vv)) or 0
            local dx, dy = x + vx * t, y + vy * t
            local d = sqrt(dx * dx + dy * dy)
            if h.turn then
                local late = t0 + t
                d -= min(20, h.turn * late * late * 0.5)
            end
            near = min(near, d)
        end
    end
    return soft(near - reach, h.weight)
end

function test.zone(h, track, body)
    local from, till = max(0, h.t0), min(h.t1, HORIZON)
    if till <= from then return 0 end
    local steps = math.ceil((till - from) / ZONE_STEP)
    local step, inside, near = (till - from) / steps, 0, huge
    for i = 0, steps - 1 do
        local t = from + (i + 0.5) * step
        local x, y = at(track, t)
        if h.spin then
            local c, s = cos(-h.spin * t), sin(-h.spin * t)
            local rx, ry = x - h.px, y - h.py
            x, y = h.px + rx * c - ry * s, h.py + rx * s + ry * c
        end
        local d = gap_of(h.shape, x, y) - body
        if h.spin then d -= SPIN_PAD end
        if d < 0 then inside += step end
        if d < near then near = d end
    end
    if inside > 0 then return (h.enter or 0) + h.weight * inside end
    return soft(near, h.weight * 0.3)
end

function test.wave(h, track, body)
    local from, till = max(0, h.t0), min(h.t1, HORIZON)
    local span = h.t1 - h.t0
    if till <= from or span <= 0 then return 0 end
    local near = huge
    for t = from, till, WAVE_STEP do
        local x, y = at(track, t)
        local dx, dy = x - h.x, y - h.y
        local d = abs(sqrt(dx * dx + dy * dy) - h.r0 - (h.r1 - h.r0) * (t - h.t0) / span) - h.band
        if h.shape then d = max(d, gap_of(h.shape, x, y)) end
        near = min(near, d - body)
    end
    return soft(near, h.weight)
end

function P.cost(threats, track, body, limit)
    local sum = 0
    for i = 1, #threats do
        local h = threats[i]
        sum += test[h.test](h, track, h.body or body)
        if limit and sum > limit then return sum end
    end
    return sum
end

function P.near(w, threats)
    local out = {}
    for i = 1, #threats do
        local h = threats[i]
        local keep = true
        if h.test == "shot" then
            local t = min(h.t1, HORIZON)
            keep = to_segment(w.x, w.y, h.x, h.y, h.x + h.vx * t, h.y + h.vy * t) < w.speed * t + 14
        elseif h.shape and h.test ~= "wave" then
            local t = min(HORIZON, h.t or h.t1 or HORIZON)
            keep = gap_of(h.shape, w.x, w.y) < w.speed * t + 14
        end
        if keep then out[#out + 1] = h end
    end
    return out
end

local function piece(track, x, y, vx, vy, t0, t1, dodge)
    if t1 <= t0 then return x, y end
    track[#track + 1] = { x = x, y = y, vx = vx, vy = vy, at = t0, till = t1, dodge = dodge }
    return x + vx * (t1 - t0), y + vy * (t1 - t0)
end

function P.stand(w)
    local track = {}
    local lag = w.locked or 0
    local x, y = piece(track, w.x, w.y, 0, 0, 0, lag)
    x, y = piece(track, x, y, w.vx or 0, w.vy or 0, lag, lag + w.lag)
    piece(track, x, y, 0, 0, lag + w.lag, huge)
    return track
end

function P.still(w)
    return { { x = w.x, y = w.y, vx = 0, vy = 0, at = 0, till = huge } }
end

function P.walk(w, dx, dy, dist, wait)
    local track = {}
    local t = w.locked or 0
    local x, y = w.x, w.y
    if t > 0 then x, y = piece(track, x, y, 0, 0, 0, t) end
    if wait and wait > 0 then
        x, y = piece(track, x, y, 0, 0, t, t + wait + w.lag)
        t += wait + w.lag
    else
        x, y = piece(track, x, y, w.vx or 0, w.vy or 0, t, t + w.lag)
        t += w.lag
    end
    local walk = dist / w.speed
    x, y = piece(track, x, y, dx * w.speed, dy * w.speed, t, t + walk)
    piece(track, x, y, 0, 0, t + walk, huge)
    return track
end

function P.roll(w, dx, dy, dist)
    local r = w.roll
    local track = {}
    local x, y = piece(track, w.x, w.y, w.locked > 0 and 0 or w.vx, w.locked > 0 and 0 or w.vy, 0, w.lag)
    local t = w.lag
    if r.jump then
        piece(track, x, y, 0, 0, t, t + r.jump)
        x, y = x + dx * dist, y + dy * dist
        piece(track, x, y, 0, 0, t + r.jump, huge)
        return track
    end
    local p0, d0 = 0, 0
    for _, s in ipairs(ROLL_STEPS) do
        local span = (s[1] - p0) * r.time
        local v = (s[2] - d0) * dist / span
        x, y = piece(track, x, y, dx * v, dy * v, t, t + span, s[3])
        t += span
        p0, d0 = s[1], s[2]
    end
    piece(track, x, y, 0, 0, t, huge)
    return track
end

function P.path(w, cells, since)
    local track = {}
    local x, y = w.x, w.y
    local t = w.locked or 0
    local lag = since and max(0, w.lag - since) or w.lag
    if t > 0 then piece(track, x, y, 0, 0, 0, t) end
    x, y = piece(track, x, y, w.vx or 0, w.vy or 0, t, t + lag)
    t += lag
    for _, c in ipairs(cells) do
        local dx, dy = c.x - x, c.y - y
        local d = sqrt(dx * dx + dy * dy)
        if d > 0.5 then
            local need = d / w.speed
            piece(track, x, y, dx / need, dy / need, t, t + need)
            x, y, t = c.x, c.y, t + need
            if t > HORIZON then break end
        end
    end
    piece(track, x, y, 0, 0, t, huge)
    return track
end

local function leaning(w, x, y, dx, dy, dist)
    local c = 0
    local g = w.goal
    if g then
        local d = sqrt((g.x - x) ^ 2 + (g.y - y) ^ 2)
        if g.near then c += max(0, g.near - d) * 0.004 end
        c += max(0, d - (g.far or 0)) * (g.pull or 0.003)
    end
    if w.crowd then
        for _, m in ipairs(w.crowd) do
            local d = sqrt((m.x - x) ^ 2 + (m.y - y) ^ 2)
            if d < m.near then c += m.weight * (1 - d / m.near) end
        end
    end
    local last = w.last
    if last then c += (1 - (last.x * dx + last.y * dy)) * 0.012 end
    return c + dist * 0.0012
end

function P.best(w, threats, always)
    local body = w.body
    local stay_cost = P.cost(threats, P.stand(w), body)
    local best = { kind = "stay", cost = stay_cost + leaning(w, w.x, w.y, 0, 0, 0), risk = stay_cost, x = w.x, y = w.y, dist = 0 }
    if stay_cost <= CLEAN and not always then return best, stay_cost end
    for i = 1, DIRS do
        local d = dirs[i]
        local reach = w.reach(i)
        if reach >= MIN_REACH then
            local done = false
            for _, want in ipairs(WALKS) do
                local dist = want
                if dist >= reach then dist, done = reach, true end
                local x, y = w.x + d.x * dist, w.y + d.y * dist
                local lean = leaning(w, x, y, d.x, d.y, dist)
                if lean < best.cost then
                    local risk = P.cost(threats, P.walk(w, d.x, d.y, dist), body, best.cost - lean)
                    if risk + lean < best.cost then
                        best = { kind = "walk", cost = risk + lean, risk = risk, x = x, y = y, dx = d.x, dy = d.y, dist = dist }
                    end
                end
                if done then break end
            end
        end
    end
    local r = w.roll
    if r and best.risk > r.worth then
        for i = 1, DIRS do
            local d = dirs[i]
            local reach = w.reach(i)
            if reach >= r.dist * 0.5 then
                local dist = min(r.dist, reach)
                local x, y = w.x + d.x * dist, w.y + d.y * dist
                local lean = r.worth + leaning(w, x, y, d.x, d.y, dist)
                if lean < best.cost then
                    local risk = P.cost(threats, P.roll(w, d.x, d.y, dist), body, best.cost - lean)
                    if risk + lean < best.cost then
                        best = { kind = "roll", cost = risk + lean, risk = risk, x = x, y = y, dx = d.x, dy = d.y, dist = dist }
                    end
                end
            end
        end
    end
    return best, stay_cost
end

function P.slack(w, threats, plan)
    if plan.kind == "stay" then return HORIZON end
    if plan.kind ~= "walk" then return 0 end
    local free = 0
    for _, wait in ipairs(WAITS) do
        if P.cost(threats, P.walk(w, plan.dx, plan.dy, plan.dist, wait), w.body, plan.risk + CLEAN) > plan.risk + CLEAN then break end
        free = wait
    end
    return free
end

function P.first_hit(w, threats)
    local track = P.still(w)
    local soon, kind = nil, nil
    for _, h in ipairs(threats) do
        if test[h.test](h, track, w.body) >= h.weight * 0.5 and h.weight > 0 then
            local t = h.t or h.t0 or 0
            if h.test == "shot" then
                local vv = h.vx * h.vx + h.vy * h.vy
                t = vv > 0 and max(0, ((w.x - h.x) * h.vx + (w.y - h.y) * h.vy) / vv) or 0
            end
            if not soon or t < soon then soon, kind = t, h end
        end
    end
    return soon and max(0, soon), kind
end

return P
