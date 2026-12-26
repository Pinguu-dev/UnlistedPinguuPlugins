local Hunt = require("hunt")
local Route = require("route")
local Skin = require("skin")
local Card = require("card")

local alpha = Skin.alpha
local INK, BRIGHT = Card.INK, Card.BRIGHT
local diamond, plate, press = Card.diamond, Card.draw, Card.press
local PROBE = 1000
local SIDE = 0.617
local LOOK_MS = 150
local CLOSE = 30
local ALT = 0x12
local LEFT = { "stash", "guild_stash", "character", "social", "purchase", "sell", "merchant_shop", "challenges" }
local RIGHT = { "inventory", "skill_panel" }
local WHOLE = { "world_map", "atlas", "atlas_tree", "passive_tree", "endgame_atlas", "npc_dialog" }
local Chart = { large = false }
local covered = { left = false, right = false, whole = false }
local looked_at = -math.huge
local hovered = nil

local function any(names)
    for _, name in ipairs(names) do
        if core.game_ui.is_open(name) == true then return true end
    end
    return false
end

function Chart.tick(now)
    if Hunt.count == 0 or now - looked_at < LOOK_MS then return end
    looked_at = now
    covered.left, covered.right, covered.whole = any(LEFT), any(RIGHT), any(WHOLE)
end

function Chart.blocked()
    return covered.left or covered.whole
end

function Chart.reset()
    hovered = nil
end

local function plane(view, at)
    local x, y = view:project(at.x, at.y, at.z)
    local xx, xy = view:project(at.x + PROBE, at.y, at.z)
    local yx, yy = view:project(at.x, at.y + PROBE, at.z)
    local zx, zy = view:project(at.x, at.y, at.z + PROBE)
    if not (x and xx and yx and zx) then return nil end
    return function(wx, wy, wz)
        local dx, dy, dz = (wx - at.x) / PROBE, (wy - at.y) / PROBE, (wz - at.z) / PROBE
        return x + dx * (xx - x) + dy * (yx - x) + dz * (zx - x), y + dx * (xy - y) + dy * (yy - y) + dz * (zy - y)
    end
end

local function window(clip, w, h)
    local x0, y0, x1, y1 = clip.x, clip.y, clip.x + clip.w, clip.y + clip.h
    if covered.left then x0 = math.max(x0, h * SIDE) end
    if covered.right then x1 = math.min(x1, w - h * SIDE) end
    return { x0 = x0 + 2, y0 = y0 + 2, x1 = x1 - 2, y1 = y1 - 2 }
end

local function cut(ax, ay, bx, by, r)
    if ax >= r.x0 and ax <= r.x1 and ay >= r.y0 and ay <= r.y1 and bx >= r.x0 and bx <= r.x1 and by >= r.y0 and by <= r.y1 then return ax, ay, bx, by, false end
    local dx, dy, from, to = bx - ax, by - ay, 0, 1
    for side = 1, 4 do
        local p = side == 1 and -dx or side == 2 and dx or side == 3 and -dy or dy
        local q = side == 1 and ax - r.x0 or side == 2 and r.x1 - ax or side == 3 and ay - r.y0 or r.y1 - ay
        if p == 0 then
            if q < 0 then return nil end
        elseif p < 0 then
            from = math.max(from, q / p)
        else
            to = math.min(to, q / p)
        end
    end
    if from > to then return nil end
    return ax + dx * from, ay + dy * from, ax + dx * to, ay + dy * to, to < 1
end

local function runs(at, me, area)
    local out, run = {}, nil
    local px, py = at(me.x, me.y, me.z)
    local leg = Route.points[Route.at].leg
    for _, p in ipairs(Route.line) do
        if p.i <= Route.at then continue end
        local x, y = at(p.wx, p.wy, p.wz)
        if p.leg ~= leg then
            leg, run = p.leg, nil
        else
            local ax, ay, bx, by, leaves = cut(px, py, x, y, area)
            if ax then
                if not run then
                    run = { { ax, ay } }
                    out[#out + 1] = run
                end
                run[#run + 1] = { bx, by }
                if leaves then run = nil end
            else
                run = nil
            end
        end
        px, py = x, y
    end
    return out
end

local function sparks(p, line, time, k)
    local every, next_at, walked = 90 * k, time * 60 * k % (90 * k), 0
    for i = 2, #line do
        local a, b = line[i - 1], line[i]
        local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        while next_at <= walked + len and len > 0 do
            local t = (next_at - walked) / len
            p:circle(a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, 2.4 * k, { color = BRIGHT })
            next_at += every
        end
        walked += len
    end
end

local function way(p, at, me, area, k, time, color)
    if #Route.points < 2 then return end
    local lines = runs(at, me, area)
    for _, line in ipairs(lines) do p:polyline(line, { color = alpha(INK, 190), thickness = 6 * k }) end
    for _, line in ipairs(lines) do p:polyline(line, { color = color, thickness = 2.8 * k }) end
    for _, line in ipairs(lines) do sparks(p, line, time, k) end
end

local function dot(p, m, k, beat)
    local light = m.rec.live and 1 or 0.5
    if m.aim then p:circle(m.x, m.y, m.r + (2 + 4 * beat) * k, { border = alpha(m.color, 220 * (1 - beat)), border_width = 1.2 * k }) end
    diamond(p, m.x, m.y, m.r + 0.8 * k, { color = alpha(INK, 220 * light), thickness = 1, closed = true, fill = alpha(m.color, 255 * light) })
end

local function marker(p, m, k, beat, th)
    if m.small then return dot(p, m, k, beat) end
    local rec, x, y, r = m.rec, m.x, m.y, m.r
    local light = rec.live and 1 or 0.55
    if m.aim then
        p:circle(x, y, r * (1.3 + beat * 1.1), { border = alpha(m.color, 230 * (1 - beat)), border_width = 2 * k })
    elseif m.hot then
        p:circle(x, y, r * 1.5, { color = alpha(m.color, 60) })
    end
    diamond(p, x, y, r + 2 * k, { color = alpha(INK, 200 * light), thickness = 1, closed = true, fill = alpha(INK, 235 * light) })
    diamond(p, x, y, r, { color = alpha(m.color, 255 * light), thickness = 1.8 * k, closed = true, fill = alpha(m.color, m.aim and 235 or rec.live and 80 or 0) })
    if r >= 9 * k then
        local size = r * 1.05
        p:icon(x - size / 2, y - size / 2, "skull", { size = size, color = m.aim and INK or alpha(m.color, 255 * light) })
    end
    if m.danger then p:circle(x + r * 0.75, y - r * 0.75, 3.4 * k, { color = alpha(th.error, 255 * light), border = INK, border_width = 1 }) end
end

local function spot(m, side, gap)
    local b = m.box
    if side == 1 then return m.x + m.r + gap, m.y - 14 end
    if side == 2 then return m.x - m.r - gap - b.w, m.y - 14 end
    if side == 3 then return m.x - b.w / 2, m.y + m.r + gap end
    return m.x - b.w / 2, m.y - m.r - gap - b.h
end

local function free(x, y, b, taken, screen)
    if x < screen.x0 or y < screen.y0 or x + b.w > screen.x1 or y + b.h > screen.y1 then return false end
    for _, t in ipairs(taken) do
        if x < t[3] and x + b.w > t[1] and y < t[4] and y + b.h > t[2] then return false end
    end
    return true
end

local function seat(m, taken, screen, k)
    local gap = 6 * k
    local first = m.rec.side or 1
    for i = 0, 4 do
        local side = i == 0 and first or i
        if i == 0 or side ~= first then
            local x, y = spot(m, side, gap)
            if free(x, y, m.box, taken, screen) then
                m.rec.side, m.px, m.py = side, x, y
                return true
            end
        end
    end
    if not (m.aim or m.hot) then return false end
    local x, y = spot(m, m.x > (screen.x0 + screen.x1) / 2 and 2 or 1, gap)
    m.px, m.py = math.clamp(x, screen.x0, math.max(screen.x0, screen.x1 - m.box.w)), math.clamp(y, screen.y0, math.max(screen.y0, screen.y1 - m.box.h))
    return true
end

local function clicks(list, cfg)
    local over = nil
    if not cfg.alt or core.input.is_key_down(ALT) then
        for _, m in ipairs(list) do
            if m.rec.far >= CLOSE or m.aim then
                local r = m.r + 3
                local hit, on = press(m.rec.id, "m", m.x - r, m.y - r, r * 2, r * 2)
                if m.px then
                    local hit2, on2 = press(m.rec.id, "p", m.px, m.py, m.box.w, m.box.h)
                    hit, on = hit or hit2, on or on2
                end
                if on then over = m.rec.id end
                if hit then Hunt.choose(m.rec.id) end
            end
        end
    end
    hovered = over
end

local function collect(at, area, large, k)
    local list = {}
    for _, rec in ipairs(Hunt.order) do
        local x, y = at(rec.wx, rec.wy, rec.wz)
        local aim, hot = Hunt.target == rec.id, hovered == rec.id
        local r = (large and 11 or 3) * k * ((aim or hot) and 1.2 or 1)
        local inside = x >= area.x0 + r and x <= area.x1 - r and y >= area.y0 + r and y <= area.y1 - r
        if aim and not inside then
            local rim = r + 4
            x, y = math.clamp(x, area.x0 + rim, area.x1 - rim), math.clamp(y, area.y0 + rim, area.y1 - rim)
            inside = true
        end
        if inside then
            local danger = false
            for _, m in ipairs(rec.mods) do danger = danger or m.danger end
            list[#list + 1] = { rec = rec, x = x, y = y, r = r, aim = aim, hot = hot, small = not large, danger = danger, color = Card.color(rec) }
        end
    end
    return list
end

local function plates(p, list, area, large, cfg, k, now)
    local w, h = p:size()
    local screen = large and area or { x0 = 4, y0 = 4, x1 = w - 4, y1 = h - 4 }
    local taken, first, rest = {}, {}, {}
    for _, m in ipairs(list) do
        taken[#taken + 1] = { m.x - m.r, m.y - m.r, m.x + m.r, m.y + m.r }
        if m.hot or m.aim and large then
            first[#first + 1] = m
        elseif large and cfg.details then
            rest[#rest + 1] = m
        end
    end
    for _, group in ipairs({ first, rest }) do
        for _, m in ipairs(group) do
            m.box = Card.measure(p, m.rec, k, now)
            if seat(m, taken, screen, k) then taken[#taken + 1] = { m.px, m.py, m.px + m.box.w, m.py + m.box.h } end
        end
    end
end

function Chart.draw(cfg)
    Chart.large = false
    if Hunt.count == 0 or covered.whole then
        hovered = nil
        return
    end
    local view = core.map.get_view("auto")
    local player = view and core.object_manager.get_local_player()
    local me = player and player:get_ground_position()
    local at = me and plane(view, me)
    if not at then
        hovered = nil
        return
    end
    local p, state, th = core.render.painter(), view:get_state(), core.ui.theme()
    local w, h = p:size()
    local area = window(state.clip, w, h)
    if area.x1 - area.x0 < 30 or area.y1 - area.y0 < 30 then return end
    local large = state.kind == "large"
    Chart.large = large
    local k = math.clamp(h / 1080, 0.75, 2)
    local now = core.get_update_time()
    local time = th.reduce_motion and 0 or now / 1000
    local list = collect(at, area, large, k)
    plates(p, list, area, large, cfg, k, now)
    local aim = Hunt.aim()
    if aim then way(p, at, me, area, large and k or k * 0.5, time, Card.color(aim)) end
    for i = #list, 1, -1 do
        if not (list[i].aim or list[i].hot) then marker(p, list[i], k, 0, th) end
    end
    for _, m in ipairs(list) do
        if m.px and not (m.aim or m.hot) then plate(p, m, k, th) end
    end
    for _, m in ipairs(list) do
        if m.aim or m.hot then
            marker(p, m, k, time * 0.9 % 1, th)
            if m.px then plate(p, m, k, th) end
        end
    end
    clicks(list, cfg)
end

return Chart
