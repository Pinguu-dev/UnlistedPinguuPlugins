local P = require("bot.evade.planner")

local V = {}

local CELL = 250 / 23
local STALE_MS = 250
local MAX_AREAS, MAX_SHOTS, MAX_TIMES = 32, 40, 8
local FLIGHT_S = 0.6
local LONG_S = 4
local FORGET_MS = 3000
local COMPASS_MS, COMPASS_CELLS, COMPASS_WALK = 100, 7, 18
local MOVE_MS = 350
local CLOCK_S = 1.5
local BAND = 4

local RED, ORANGE, YELLOW = { 255, 62, 62, 255 }, { 255, 138, 40, 255 }, { 255, 214, 84, 255 }
local POOL, UNKNOWN, WAVE = { 176, 96, 255, 255 }, { 190, 196, 210, 255 }, { 255, 92, 170, 255 }
local SAFE, ROLL, KEEP = { 72, 226, 128, 255 }, { 72, 188, 255, 255 }, { 170, 236, 120, 255 }
local MANA = { 60, 130, 255, 255 }
local INK = { 255, 255, 255, 255 }

local STATUS = {
    ["evading"] = { "DODGING", SAFE },
    ["dodging"] = { "ROLLING", ROLL },
    ["keeping the distance"] = { "KEEPING AWAY", KEEP },
    ["waiting for the attack to end"] = { "WAITING", YELLOW },
    ["attacking until the hit"] = { "LAST ATTACK", ORANGE },
}

local born = {}
local compass = { at = -math.huge, dots = {} }

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function heat(t)
    return t <= 0.35 and RED or t <= 0.9 and ORANGE or YELLOW
end

local AREA = {
    circle = function(s) return { shape = "circle", x = s.x, y = s.y, radius = s.radius } end,
    ring = function(s) return { shape = "ring", x = s.x, y = s.y, radius = s.outer, inner_radius = s.inner } end,
    polygon = function(s) return { shape = "polygon", x = s.points[1].x, y = s.points[1].y, points = s.points } end,
    sector = function(s, turn)
        if s.half >= math.pi - 0.05 then return { shape = (s.inner or 0) > 1 and "ring" or "circle", x = s.x, y = s.y, radius = s.outer, inner_radius = (s.inner or 0) > 1 and s.inner or nil } end
        local a = s.mid + turn
        return { shape = "sector", x = s.x, y = s.y, radius = s.outer, inner_radius = s.inner, arc = math.deg(s.half * 2), dir = { x = math.cos(a), y = math.sin(a) } }
    end,
}

local function strip(s, turn, shape, half)
    local dx, dy = s.to.x - s.from.x, s.to.y - s.from.y
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.5 then return nil end
    local a = math.atan2(dy, dx) + turn
    local out = { shape = shape, x = s.from.x, y = s.from.y, dir = { x = math.cos(a), y = math.sin(a) }, length = length }
    out[shape == "capsule" and "radius" or "half_width"] = half
    return out
end

function AREA.box(s, turn) return strip(s, turn, "rectangle", s.width / 2) end
function AREA.pill(s, turn) return strip(s, turn, "capsule", s.radius) end

function AREA.cone(s, turn)
    local dx, dy = s.to.x - s.x, s.to.y - s.y
    return AREA.sector({ x = s.x, y = s.y, outer = math.sqrt(dx * dx + dy * dy), mid = math.atan2(dy, dx), half = math.rad(s.angle) / 2 }, turn)
end

local function middle(s)
    if s.kind == "polygon" then
        local x, y = 0, 0
        for _, p in ipairs(s.points) do x, y = x + p.x, y + p.y end
        return x / #s.points, y / #s.points
    end
    if s.from then return (s.from.x + s.to.x) / 2, (s.from.y + s.to.y) / 2 end
    if s.kind == "sector" and s.half < math.pi - 0.05 then
        local r = ((s.inner or 0) + s.outer) / 2
        return s.x + math.cos(s.mid) * r, s.y + math.sin(s.mid) * r
    end
    return s.x, s.y
end

local function progress(h, left, now)
    local s = h.shape
    local key = h.id and tostring(h.id) or string.format("%s:%.0f:%.0f", tostring(h.key), middle(s))
    local b = born[key]
    if not b or left > b.left + 0.3 then
        b = { total = math.max(left, 0.05) }
        born[key] = b
    end
    b.left, b.seen = left, now
    return math.clamp(1 - left / b.total, 0, 1)
end

local function forget(now)
    for key, b in pairs(born) do
        if now - b.seen > FORGET_MS then born[key] = nil end
    end
end

local function draw_area(wp, h, age, now, times)
    local make = AREA[h.shape.kind]
    local a = make and make(h.shape, h.spin and h.spin * age or 0)
    if not a then return end
    if h.kind == "ground" then
        wp:area(a, { material = "light", color = alpha(POOL, 34), edge = alpha(POOL, 190), edge_width = 1.5 })
        return
    end
    if h.kind == "siphon" then
        wp:area(a, { material = "light", color = alpha(MANA, 60), edge = alpha(MANA, 240), edge_width = 2.5 })
        return
    end
    if h.guess or h.test == "zone" and h.t1 > LONG_S then
        local color = h.guess and UNKNOWN or ORANGE
        wp:area(a, { material = "light", color = alpha(color, 38), edge = alpha(color, 220), edge_width = 2, dash = true })
        return
    end
    local left = math.max(0, (h.t or h.moment or math.max(0, h.t0 or 0)) - age)
    local color = heat(left)
    wp:area(a, { material = "light", color = alpha(color, 40), done = alpha(color, 105), progress = progress(h, left, now), edge = alpha(color, 240), edge_width = h.boss and 3 or 2 })
    if left > 0.02 and #times < MAX_TIMES then
        local x, y = middle(h.shape)
        times[#times + 1] = { x = x, y = y, text = string.format("%.1f", left), boss = h.boss }
    end
end

local function draw_wave(wp, h, age)
    local span = h.t1 - h.t0
    local part = span > 0 and (age - h.t0) / span or 1
    if part >= 1 then return end
    local edge = { shape = "circle", x = h.x, y = h.y, radius = h.r1 }
    if h.shape and AREA[h.shape.kind] then edge = AREA[h.shape.kind](h.shape, 0) or edge end
    wp:area(edge, { material = "light", color = alpha(WAVE, 22), edge = alpha(WAVE, 150), edge_width = 1.5 })
    if part > 0 then
        local r = h.r0 + (h.r1 - h.r0) * part
        if r > 1 then wp:ring(h.x * CELL, h.y * CELL, r * CELL, { material = "light", width = BAND * CELL * 0.5, glow = 8, color = alpha(WAVE, 200) }) end
    end
end

local function draw_shot(wp, h, age, me)
    local left = h.t1 - age
    if left <= 0 then return end
    local x, y = h.x + h.vx * age, h.y + h.vy * age
    local ahead = math.min(left, FLIGHT_S)
    local vv = h.vx * h.vx + h.vy * h.vy
    local t = vv > 0 and math.clamp(((me.x - x) * h.vx + (me.y - y) * h.vy) / vv, 0, left) or 0
    local gap = math.sqrt((x + h.vx * t - me.x) ^ 2 + (y + h.vy * t - me.y) ^ 2)
    local hits = gap < h.radius + 3
    local color = hits and heat(t) or YELLOW
    wp:line(x * CELL, y * CELL, (x + h.vx * ahead) * CELL, (y + h.vy * ahead) * CELL, { material = "light", width = hits and 7 or 4, glow = hits and 8 or 3, color = alpha(color, hits and 230 or 90) })
    wp:ring(x * CELL, y * CELL, math.max(h.radius, 1) * CELL, { material = "light", width = 4, glow = 5, color = alpha(color, hits and 255 or 130) })
end

function V.dangers(wp, view, now)
    local age = (now - view.at) / 1000
    local me = view.w
    local areas, shots, times = 0, 0, {}
    for _, h in ipairs(view.threats) do
        if h.test == "shot" then
            if shots < MAX_SHOTS then
                shots += 1
                draw_shot(wp, h, age, me)
            end
        elseif areas < MAX_AREAS then
            areas += 1
            if h.test == "wave" then draw_wave(wp, h, age) elseif h.shape and not h.part then draw_area(wp, h, age, now, times) end
        end
    end
    for _, t in ipairs(times) do
        wp:text(t.x * CELL, t.y * CELL, t.text, { size = t.boss and 26 or 19, font = "bold", color = INK, outline = { 0, 0, 0, 255 } })
    end
    forget(now)
end

local function measure(view, now)
    compass.at, compass.dots = now, {}
    local w = view.w
    for i, d in ipairs(P.dirs) do
        local reach = w.reach(i)
        if reach >= 4 then
            compass.dots[#compass.dots + 1] = { x = d.x, y = d.y, risk = P.cost(view.threats, P.walk(w, d.x, d.y, math.min(reach, COMPASS_WALK)), w.body, 1) }
        end
    end
end

function V.compass(wp, view, now, x, y)
    if #view.threats == 0 then return end
    if now - compass.at > COMPASS_MS or now < compass.at then measure(view, now) end
    for _, d in ipairs(compass.dots) do
        local color = d.risk <= view.tol and SAFE or d.risk < 0.35 and ORANGE or RED
        wp:ring(x + d.x * COMPASS_CELLS * CELL, y + d.y * COMPASS_CELLS * CELL, 4, { material = "light", width = 6, glow = 4, color = color })
    end
end

function V.move(wp, engine, now, x, y)
    local m = engine.move
    if m and now - m.at < MOVE_MS then
        local color = m.kind == "roll" and ROLL or engine.status == "keeping the distance" and KEEP or SAFE
        local tx, ty = m.x * CELL, m.y * CELL
        wp:line(x, y, tx, ty, { material = "light", width = m.kind == "roll" and 11 or 8, glow = 10, color = color })
        wp:ring(tx, ty, 34, { material = "light", width = 6, glow = 10, color = color })
    end
    local due = engine.due
    if due and due.t then
        local left = math.max(0, due.t - (now - engine.view.at) / 1000)
        if left < CLOCK_S then wp:ring(x, y, 46, { material = "light", width = 6, glow = 6, fraction = math.max(0.03, left / CLOCK_S), color = heat(left) }) end
    end
    local s = STATUS[engine.status or ""]
    if s then wp:text(x, y, s[1], { size = 15, font = "bold", color = s[2], outline = { 0, 0, 0, 220 }, lift = 210 }) end
end

function V.draw(engine, cfg, now, x, y)
    local view = engine.view
    if not view or now - view.at > STALE_MS or not (cfg.dangers or cfg.dodge or cfg.compass) then return end
    if #view.threats == 0 and not engine.status then return end
    local wp = core.render.world()
    if not wp then return end
    if cfg.dangers then V.dangers(wp, view, now) end
    if cfg.compass then V.compass(wp, view, now, x, y) end
    if cfg.dodge then V.move(wp, engine, now, x, y) end
end

function V.reset()
    born, compass = {}, { at = -math.huge, dots = {} }
end

return V
