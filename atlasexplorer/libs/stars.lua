local World = require("world")
local Words = require("words")
local Finds = require("finds")
local Surface = require("surface")
local Pen = require("pen")

local alpha, mix = Pen.alpha, Pen.mix

local Stars = { x = 0, y = 0, z = 8, up = 1, hover = nil }

local TONE = {
    Grass = { 128, 206, 112 }, Forest = { 62, 176, 118 }, Water = { 74, 160, 236 }, Ocean = { 60, 112, 226 }, Desert = { 236, 184, 98 }, Mountain = { 160, 174, 204 },
    Swamp = { 146, 168, 84 }, ["Breach Stronghold"] = { 178, 104, 240 }, ["Vaal City"] = { 240, 96, 84 }, ["Faridun City"] = { 244, 142, 72 }, ["Ezomyte City"] = { 104, 214, 206 },
}
local PLAIN = { 142, 160, 194 }
local STEEL, BRIGHT = { 142, 160, 194, 255 }, { 236, 242, 252, 255 }
local NEAR, FAR = 64, 3
local LONG, CELL, LAND = 60, 9, 26
local EASE = 0.0065
local NONE = { 0, 0 }
local ROUND, rim = 64, {}
for q = 1, ROUND do rim[q] = { 0, 0 } end

local goal = { x = 0, y = 0, z = 8 }
local built, trails, mist, lands = -1, {}, {}, {}
local dust, sx, sy = nil, {}, {}
local held, last_ms, seen_w, seen_h = nil, 0, 0, 0

function Stars.tone(i)
    return TONE[World.biome[i]] or PLAIN
end

local function weave()
    local used, order = {}, {}
    local function class(a, b)
        if World.status[a] == World.DONE and World.status[b] == World.DONE then return "done" end
        return World.biome[World.status[a] == World.DONE and b or a] or "plain"
    end
    local function step(i, want)
        for _, j in ipairs(World.links[i]) do
            local id = i < j and i * 100000 + j or j * 100000 + i
            if not used[id] then
                local c = class(i, j)
                if not want or c == want then
                    used[id] = true
                    return j, c
                end
            end
        end
    end
    local left = {}
    for i = 1, World.n do
        local by = {}
        for _, j in ipairs(World.links[i]) do
            local c = class(i, j)
            by[c] = (by[c] or 0) + 1
        end
        for _, n in pairs(by) do
            if n % 2 == 1 then left[i] = true end
        end
    end
    trails = {}
    local function draw_from(i, once)
        while true do
            local j, c = step(i)
            if not j then break end
            local ids = { i, j }
            while #ids < LONG do
                local k = step(ids[#ids], c)
                if not k then break end
                ids[#ids + 1] = k
            end
            local t = { ids = ids, class = c, points = {}, x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge }
            for k, n in ipairs(ids) do
                t.points[k] = { 0, 0 }
                t.x0, t.x1 = math.min(t.x0, World.x[n]), math.max(t.x1, World.x[n])
                t.y0, t.y1 = math.min(t.y0, World.y[n]), math.max(t.y1, World.y[n])
            end
            trails[#trails + 1] = t
            if once then break end
        end
    end
    for i in pairs(left) do draw_from(i, true) end
    for i = 1, World.n do draw_from(i, false) end
end

local function paint_mist()
    local cells = {}
    for i = 1, World.n do
        local b = World.biome[i]
        if b then
            local cx, cy = World.x[i] // CELL, World.y[i] // CELL
            local id = cx * 1000 + cy
            local c = cells[id] or { x = 0, y = 0, n = 0, by = {} }
            cells[id] = c
            c.x += World.x[i]
            c.y += World.y[i]
            c.n += 1
            c.by[b] = (c.by[b] or 0) + 1
        end
    end
    mist = {}
    for _, c in pairs(cells) do
        local best = nil
        for b, n in pairs(c.by) do
            if not best or n > c.by[best] then best = b end
        end
        local t = TONE[best] or PLAIN
        mist[#mist + 1] = { x = c.x / c.n, y = c.y / c.n, color = { t[1], t[2], t[3], math.min(27, 7 + c.n * 2.6) }, edge = { t[1], t[2], t[3], 0 } }
    end
end

local function name_lands()
    local seen = {}
    lands = {}
    for i = 1, World.n do
        local b = World.biome[i]
        if b and not seen[i] then
            local stack, group, x, y = { i }, {}, 0, 0
            seen[i] = true
            while #stack > 0 do
                local k = table.remove(stack)
                group[#group + 1] = k
                x += World.x[k]
                y += World.y[k]
                for _, j in ipairs(World.links[k]) do
                    if not seen[j] and World.biome[j] == b then
                        seen[j] = true
                        stack[#stack + 1] = j
                    end
                end
            end
            if #group >= LAND then
                x /= #group
                y /= #group
                local best, d = i, math.huge
                for _, k in ipairs(group) do
                    local e = (World.x[k] - x) ^ 2 + (World.y[k] - y) ^ 2
                    if e < d then best, d = k, e end
                end
                lands[#lands + 1] = { x = World.x[best], y = World.y[best], name = b:upper(), n = #group, tone = TONE[b] or PLAIN }
            end
        end
    end
    table.sort(lands, function(a, b) return a.n > b.n end)
end

local function build()
    if built == World.version then return end
    built = World.version
    weave()
    paint_mist()
    name_lands()
end

function Stars.fly(x, y, z)
    goal.x, goal.y, goal.z = x, y, math.clamp(z or goal.z, FAR, NEAR)
end

function Stars.place(x, y, z)
    Stars.fly(x, y, z)
    Stars.x, Stars.y, Stars.z = goal.x, goal.y, goal.z
end

function Stars.fit(ids, w, h)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, i in ipairs(ids) do
        x0, x1, y0, y1 = math.min(x0, World.x[i]), math.max(x1, World.x[i]), math.min(y0, World.y[i]), math.max(y1, World.y[i])
    end
    if x0 > x1 then return end
    Stars.fly((x0 + x1) / 2, (y0 + y1) / 2, math.min(w * 0.5 / math.max(6, x1 - x0), h * 0.62 / math.max(6, y1 - y0), 30))
end

function Stars.all(w, h)
    local ids = {}
    for i = 1, World.n do ids[i] = i end
    Stars.fit(ids, w * 1.5, h * 1.35)
end

function Stars.zoom(factor, mx, my)
    local z = math.clamp(goal.z * factor, FAR, NEAR)
    if mx then
        local dx, dy = mx - seen_w / 2, (my - seen_h / 2) * Stars.up
        goal.x += dx / goal.z - dx / z
        goal.y += dy / goal.z - dy / z
    end
    goal.z = z
end

function Stars.input(free)
    if Surface.down then
        if not held then held = { x = Surface.mx, y = Surface.my, gx = goal.x, gy = goal.y, free = free, moved = false } end
        local dx, dy = Surface.mx - held.x, Surface.my - held.y
        if held.free and (held.moved or dx * dx + dy * dy > 36) then
            held.moved = true
            goal.x, goal.y = held.gx - dx / Stars.z, held.gy - dy / Stars.z * Stars.up
            Stars.x, Stars.y = goal.x, goal.y
        end
    elseif held then
        if held.moved then Surface.eat() end
        held = nil
    end
    if free and Surface.wheel ~= 0 then Stars.zoom(1.22 ^ Surface.wheel, Surface.mx, Surface.my) end
end

local function sky(p, w, h, k, still)
    p:rect(0, 0, w, h, { gradient = { { 8, 13, 28, 252 }, { 3, 5, 12, 254 } }, vertical = true })
    if not dust then
        local function noise(n) return math.abs(math.sin(n * 12.9898) * 43758.5453) % 1 end
        dust = {}
        for i = 1, 150 do dust[i] = { noise(i), noise(i + 0.31), 0.6 + noise(i + 0.57) * 1.3, noise(i + 0.73) * 6.28, 0.05 + noise(i + 0.91) * 0.17 } end
    end
    local t = still and 0 or p:time()
    for _, d in ipairs(dust) do
        local x, y = (d[1] * w - Stars.x * Stars.z * d[5]) % w, (d[2] * h - Stars.y * Stars.z * d[5] * Stars.up) % h
        p:rect(x, y, d[3] * k, d[3] * k, { color = { 200, 216, 255, math.floor(70 + 50 * math.sin(t * 0.9 + d[4])) } })
    end
end

local function ring(p, x, y, r, color, thickness)
    for q, pt in ipairs(rim) do
        local a = q * 2 * math.pi / ROUND
        pt[1], pt[2] = x + math.cos(a) * r, y + math.sin(a) * r
    end
    p:polyline(rim, { thickness = thickness, color = color, closed = true })
end

local function line_of(path)
    local out = {}
    for k, i in ipairs(path) do out[k] = { sx[i], sy[i] } end
    return out
end

local function trace(p, plan, color, k, still, strong)
    if not plan then return end
    local t = still and 0 or p:time()
    for _, leg in ipairs(plan.legs) do
        local pts = line_of(leg.path)
        if #pts > 1 then
            p:polyline(pts, { thickness = 9 * k, color = alpha(color, strong and 60 or 36) })
            p:polyline(pts, { thickness = 2.6 * k, color = alpha(color, strong and 245 or 190) })
            local n = #pts - 1
            for d = 0, math.min(5, n) - 1 do
                local at = (t * 1.6 + d * n / math.min(5, n)) % n
                local a, f = pts[math.floor(at) + 1], at % 1
                local b = pts[math.floor(at) + 2]
                p:circle(a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, 3.4 * k, { color = { 255, 255, 255, 235 } })
            end
        end
    end
end

function Stars.draw(p, k, now, o)
    local w, h = p:size()
    local th = core.ui.theme()
    local still = th.reduce_motion == true
    build()
    seen_w, seen_h = w, h
    local t = math.min(now - last_ms, 60)
    last_ms = now
    local f = still and 1 or 1 - math.exp(-t * EASE * 1.6)
    Stars.x += (goal.x - Stars.x) * f
    Stars.y += (goal.y - Stars.y) * f
    Stars.z += (goal.z - Stars.z) * f
    local z, up = Stars.z, Stars.up
    local ox, oy = w / 2 - Stars.x * z, h / 2 - Stars.y * z * up
    local wx, wy = World.x, World.y
    for i = 1, World.n do
        sx[i], sy[i] = ox + wx[i] * z, oy + wy[i] * z * up
    end
    sky(p, w, h, k, still)

    local r = CELL * 1.4 * z
    for _, m in ipairs(mist) do
        local x, y = ox + m.x * z, oy + m.y * z * up
        if x > -r and x < w + r and y > -r and y < h + r then p:circle(x, y, r, { color = m.color, edge = m.edge }) end
    end

    local pad = 20
    local gx0, gx1 = Stars.x - (w / 2 + pad) / z, Stars.x + (w / 2 + pad) / z
    local gy0, gy1 = Stars.y - (h / 2 + pad) / z, Stars.y + (h / 2 + pad) / z
    local bold = math.clamp((z - FAR) / 14, 0, 1)
    local styles = {}
    for _, tr in ipairs(trails) do
        if tr.x1 >= gx0 and tr.x0 <= gx1 and tr.y1 >= gy0 and tr.y0 <= gy1 then
            local s = styles[tr.class]
            if not s then
                local c = tr.class == "done" and th.accent or TONE[tr.class] or PLAIN
                s = { thickness = (tr.class == "done" and 1.5 or 1) * k, color = alpha(c, (tr.class == "done" and 120 or 70) + bold * 50) }
                styles[tr.class] = s
            end
            local pts = tr.points
            for q, i in ipairs(tr.ids) do
                local pt = pts[q]
                pt[1], pt[2] = sx[i], sy[i]
            end
            p:polyline(pts, s)
        end
    end

    if z < 17 then
        local fade = math.clamp((17 - z) / 5, 0, 1)
        for q, l in ipairs(lands) do
            if q > 26 then break end
            local x, y = ox + l.x * z, oy + l.y * z * up
            if x > 0 and x < w and y > 0 and y < h then
                local size = math.clamp(11 + math.sqrt(l.n) * 0.75, 13, 27) * k
                p:text(x, y - size / 2, l.name, { size = size, font = "bold", align = "center", color = alpha(mix(l.tone, BRIGHT, 0.45), 150 * fade), outline = { 4, 7, 15, math.floor(150 * fade) } })
            end
        end
    end

    trace(p, o.preview, th.accent, k, still, false)
    trace(p, o.track, o.gold, k, still, true)

    local mx, my = Surface.mx, Surface.my
    local reach = math.max(12 * k, z * 0.6)
    local near, best = nil, reach * reach
    local match, group = Finds.match, Finds.BY[o.group]
    local tint = group and group.color or th.accent
    local any = next(match) ~= nil
    local calm = any and 0.55 or 1
    local size = math.clamp(z * 0.24, 1.4 * k, 9 * k)
    local pic = math.clamp(z * 1.5, 15, 40) * k
    local hold = math.max(pic * 0.66, 13 * k)
    local ready = math.max(size * 1.4, 3.2 * k)
    local marks = {}
    for i = 1, World.n do
        local x, y = sx[i], sy[i]
        if x > -40 and x < w + 40 and y > -40 and y < h + 40 then
            local s = World.status[i]
            local d = (x - mx) * (x - mx) + (y - my) * (y - my)
            if o.free and d < best and (z >= 10 or match[i] or s == 1) then near, best = i, d end
            if match[i] then
                marks[#marks + 1] = i
            elseif s == 1 then
                if z >= 7 then p:circle(x, y, ready * 3, { color = alpha(th.success, 150), edge = alpha(th.success, 0) }) end
                p:circle(x, y, ready, { color = alpha(mix(th.success, BRIGHT, 0.25), 255), border = { 6, 10, 20, 220 }, border_width = 1 })
                if z >= 11 then p:circle(x, y, ready * 1.6, { border = alpha(th.success, 230), border_width = 1.8 * k }) end
            elseif z >= 11 then
                if s == World.DONE then
                    p:circle(x, y, size * 0.7, { color = alpha(mix(th.accent, STEEL, 0.55), 150 * calm) })
                elseif s == World.LOCKED then
                    p:circle(x, y, size * 0.75, { border = alpha(STEEL, 130 * calm), border_width = 1 })
                elseif s == 3 then
                    p:circle(x, y, size, { color = alpha(th.error, 230 * calm) })
                else
                    local c = Stars.tone(i)
                    p:circle(x, y, size * 0.85, { color = { c[1], c[2], c[3], math.floor(215 * calm) } })
                end
            end
        end
    end
    local taken = {}
    local function clear(x, y, wide, tall)
        for _, q in ipairs(taken) do
            if math.abs(q[1] - x) < (q[3] + wide) / 2 and math.abs(q[2] - y) < tall then return false end
        end
        taken[#taken + 1] = { x, y, wide }
        return true
    end
    local function label(i, x, y, big, color, font)
        local text = World.name[i]
        if clear(x, y, #text * big * 0.56, big * 1.15) then p:text(x, y, text, { size = big, font = font, align = "center", color = color, outline = { 4, 7, 15, 190 } }) end
    end
    if z >= 30 and any == false then
        for i = 1, World.n do
            local x, y = sx[i], sy[i]
            if not match[i] and x > 0 and x < w and y > 0 and y < h then
                label(i, x, y + (i == o.selected and hold or World.status[i] == 1 and ready * 1.6 or size) + 3 * k, 12 * k, alpha(World.status[i] == World.DONE and STEEL or BRIGHT, 200))
            end
        end
    end
    local pulse = still and 0.5 or (p:time() * 0.8) % 1
    local art = group and group.image
    local shift = group and group.shift or NONE
    for _, i in ipairs(marks) do
        local x, y = sx[i], sy[i]
        local dim = World.status[i] == World.DONE and 0.4 or 1
        p:circle(x, y, pic * 0.95, { color = alpha(tint, 115 * dim), edge = alpha(tint, 0) })
        if art and #marks <= 260 then
            p:image(x + (shift[1] - 0.5) * pic, y + (shift[2] - 0.5) * pic, group.id == "league" and Finds.badge(i) or art, { width = pic, height = pic, tint = { 255, 255, 255, math.floor(255 * dim) } })
        else
            p:circle(x, y, math.max(3 * k, size * 1.1), { color = alpha(tint, 255 * dim), border = { 6, 10, 20, 200 }, border_width = 1 })
        end
        local open = World.status[i] == 1
        if open then ring(p, x, y, pic * 0.56, alpha(th.success, 255), 2.4 * k) end
        if z >= 15 then
            label(i, x, y + (i == o.selected and hold + 4 * k or open and pic * 0.56 + 4 * k or pic * 0.55), 12.5 * k, alpha(BRIGHT, 235 * dim), "semibold")
        end
    end
    if o.track then
        for i, n in pairs(o.track.stop) do
            p:circle(sx[i], sy[i], (13 + 16 * pulse) * k, { border = alpha(o.gold, 220 * (1 - pulse)), border_width = 2 * k })
            if #o.track.legs > 1 then
                p:circle(sx[i] + 13 * k, sy[i] - 13 * k, 9 * k, { color = o.gold })
                p:text(sx[i] + 13 * k, sy[i] - 20 * k, tostring(n), { size = 11.5 * k, font = "bold", align = "center", color = { 8, 12, 21, 255 } })
            end
        end
    end
    if o.me then
        local x, y = ox + o.me.x * z, oy + o.me.y * z * up
        p:circle(x, y, (9 + 20 * pulse) * k, { border = alpha(BRIGHT, 200 * (1 - pulse)), border_width = 2 * k })
        p:circle(x, y, 6 * k, { color = BRIGHT, border = th.accent, border_width = 3 * k })
        p:text(x, y - 27 * k, "You", { size = 13 * k, font = "bold", align = "center", color = BRIGHT, outline = { 4, 7, 15, 210 } })
    end
    if o.selected then
        local x, y = sx[o.selected], sy[o.selected]
        ring(p, x, y, hold, { 255, 255, 255, 245 }, 2.2 * k)
    end
    p:rect(0, 0, w, 190 * k, { gradient = { { 3, 5, 12, 235 }, { 3, 5, 12, 0 } }, vertical = true })
    p:rect(0, h - 120 * k, w, 120 * k, { gradient = { { 3, 5, 12, 0 }, { 3, 5, 12, 190 } }, vertical = true })
    Stars.hover = near
    if near then p:circle(sx[near], sy[near], math.max(size * 1.7, 9 * k), { border = alpha(BRIGHT, 220), border_width = 1.6 * k }) end
    return near and sx[near], near and sy[near]
end

return Stars
