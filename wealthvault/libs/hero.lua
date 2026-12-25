local Art = require("art")
local Skin = require("skin")
local Money = require("money")
local fit = require("fit")

local alpha = Skin.alpha
local STEEL, BRIGHT = { 142, 160, 194, 255 }, { 222, 232, 250, 255 }
local DOOR, BAND, BAND_R = 122, 14, 142
local ORBIT_X, ORBIT_Y, ORBITERS = 0.40, 112, 10
local EMBERS, RAYS, BOLTS, SPOKES = 22, 60, 12, 5
local OPEN_MS, COUNT_MS = 1500, 1400
local LEGEND = 34

local Hero = {}
local shown, from, to, since = 0, 0, 0, 0
local spin, spin_at = 0, nil

local function ease(t)
    t = math.clamp(t, 0, 1)
    return 1 - (1 - t) ^ 3
end

local function counted(total, now)
    if total ~= to then from, to, since = shown, total, now end
    shown = from + (to - from) * ease((now - since) / COUNT_MS)
    return shown
end

function Hero.reset()
    shown, from, to = 0, 0, 0
end

local function backdrop(p, w, h, cx, cy, time, light, th)
    p:rect(0, 0, w, h, { gradient = { { 22, 29, 46, 230 }, { 8, 11, 19, 230 } }, vertical = true, rounding = 14, border = alpha(STEEL, 60), border_width = 1 })
    p:circle(cx, cy, math.min(cy, w / 2) - 4, { color = alpha(th.accent, 20 + 60 * light), edge = alpha(th.accent, 0) })
    for i = 0, RAYS - 1 do
        local a = time * 0.05 + i * math.pi * 2 / RAYS
        local pulse = math.abs(math.sin(time * 1.1 + i * 0.7) * math.sin(time * 0.43 + i * 1.9))
        local r0, r1 = BAND_R + 14, BAND_R + 18 + 20 * pulse * light
        p:line(cx + math.cos(a) * r0, cy + math.sin(a) * r0, cx + math.cos(a) * r1, cy + math.sin(a) * r1, { color = alpha(i % 3 == 0 and th.accent2 or th.accent, (50 + 150 * pulse) * light), thickness = 2 })
    end
    for i = 1, EMBERS do
        local rise = (i * 0.618 + time * (0.02 + 0.03 * (i % 5) / 5)) % 1
        local x = w * (0.05 + 0.9 * (i * 0.381 % 1)) + math.sin(time * 0.7 + i) * 12
        p:circle(x, (h - LEGEND) * (1 - rise), 1 + i % 3 * 0.7, { color = alpha(i % 2 == 0 and th.accent2 or BRIGHT, 130 * math.sin(rise * math.pi) * (0.3 + 0.7 * light)) })
    end
    for _, x in ipairs({ 14, w - 14 }) do
        local way = x < cx and 1 or -1
        p:line(x, 14, x + 34 * way, 14, { color = alpha(STEEL, 130), thickness = 1.5 })
        p:line(x, 14, x, 48, { color = alpha(STEEL, 130), thickness = 1.5 })
        p:circle(x, 14, 3, { color = STEEL })
    end
end

local function band(p, cx, cy, groups, picked, light)
    local mx, my = p:mouse()
    local over = nil
    if mx then
        local dx, dy = mx - cx, my - cy
        local d = math.sqrt(dx * dx + dy * dy)
        if d > BAND_R - BAND and d < BAND_R + BAND then over = (math.atan2(dy, dx) + math.pi / 2) % (math.pi * 2) / (math.pi * 2) end
    end
    p:circle(cx, cy, BAND_R, { border = alpha(STEEL, 45), border_width = BAND })
    local at, hit = 0, nil
    local gap = #groups > 1 and 0.012 or 0
    for _, g in ipairs(groups) do
        local a0, a1 = at * light, (at + g.share) * light
        if over and over >= at and over < at + g.share then hit = g end
        local strong = picked == g.key or hit == g
        if a1 - a0 > gap then
            local s0, s1 = (a0 + gap / 2) * math.pi * 2 - math.pi / 2, (a1 - gap / 2) * math.pi * 2 - math.pi / 2
            if strong then p:arc(cx, cy, BAND_R, s0, s1, { thickness = BAND + 12, color = alpha(g.color, 70) }) end
            p:arc(cx, cy, BAND_R, s0, s1, { thickness = strong and BAND + 4 or BAND, color = alpha(g.color, picked and not strong and 90 or 255) })
        end
        at += g.share
    end
    return hit
end

local function door(p, cx, cy, time, light, busy, th)
    p:circle(cx, cy, DOOR, { color = { 12, 16, 27, 255 }, border = alpha(STEEL, 170), border_width = 3 })
    p:circle(cx, cy, DOOR - 6, { color = alpha(th.accent, 70 * light), edge = alpha(th.accent, 6) })
    local turn = busy and time * 1.6 or light * 1.2 + time * 0.05
    for i = 0, BOLTS - 1 do
        local a = turn * 0.4 + i * math.pi * 2 / BOLTS
        local r = DOOR - 13 + 5 * light
        p:circle(cx + math.cos(a) * r, cy + math.sin(a) * r, 4.5, { color = { 44, 54, 78, 255 }, border = alpha(STEEL, 200), border_width = 1 })
    end
    p:circle(cx, cy, DOOR - 26, { border = alpha(STEEL, 60), border_width = 1 })
    if light >= 1 then return end
    local f = 1 - light
    local reach = (DOOR - 34) * (0.55 + 0.45 * f)
    for i = 0, SPOKES - 1 do
        local a = turn + light * 5 + i * math.pi * 2 / SPOKES
        local x, y = cx + math.cos(a) * reach, cy + math.sin(a) * reach
        p:line(cx, cy, x, y, { color = alpha(STEEL, 255 * f), thickness = 8 })
        p:circle(x, y, 11, { color = alpha({ 58, 70, 98 }, 255 * f), border = alpha(BRIGHT, 220 * f), border_width = 2 })
    end
    p:circle(cx, cy, 30, { color = alpha({ 40, 50, 72 }, 255 * f), border = alpha(BRIGHT, 220 * f), border_width = 3 })
    p:circle(cx, cy, 12, { color = alpha(th.accent, 255 * f) })
end

local function orbiters(list, cx, cy, w, light)
    local out = {}
    local n = math.min(ORBITERS, #list)
    for i = 1, n do
        local a = spin + (i - 1) * math.pi * 2 / n
        local depth = math.sin(a)
        local size = (44 + 16 * depth) * (i == 1 and 1.35 or i <= 3 and 1.15 or 1)
        out[i] = { item = list[i], x = cx + math.cos(a) * w * ORBIT_X * light, y = cy + depth * ORBIT_Y * light, depth = depth, size = size }
    end
    table.sort(out, function(a, b) return a.depth < b.depth end)
    return out
end

local function draw_orbiter(p, o, colors, light, hot)
    local size = o.size * (hot and 1.25 or 1)
    local color = colors[o.item.group]
    p:circle(o.x, o.y, size * 0.85, { color = alpha(color, (hot and 170 or 60 + 50 * o.depth) * light), edge = alpha(color, 0) })
    local path = Art.item(o.item.visual_id) or Art.base(o.item.id)
    if path then p:image(o.x - size / 2, o.y - size / 2, path, { width = size, height = size, tint = { 255, 255, 255, math.floor((200 + 55 * o.depth) * light) } }) end
end

function Hero.draw(p, V, picked, list)
    local w, h = p:size()
    local th = core.ui.theme()
    local now = core.get_update_time()
    local time = th.reduce_motion and 0 or p:time()
    local cx, cy = w / 2, (h - LEGEND) / 2 + 4
    local light = V.opened_at and (th.reduce_motion and 1 or ease((now - V.opened_at) / OPEN_MS)) or 0
    local colors = {}
    for _, g in ipairs(V.groups) do colors[g.key] = g.color end

    backdrop(p, w, h, cx, cy, time, light, th)

    local ring = light > 0 and orbiters(list, cx, cy, w, light) or {}
    local mx, my = p:mouse()
    local hot = nil
    if mx then
        for _, o in ipairs(ring) do
            local behind = o.depth < 0 and (o.x - cx) ^ 2 + (o.y - cy) ^ 2 < (BAND_R + 6) ^ 2
            if not behind and math.abs(mx - o.x) < o.size * 0.6 and math.abs(my - o.y) < o.size * 0.6 then hot = o end
        end
    end
    if not hot and spin_at then spin += math.min(0.1, time - spin_at) * 0.16 end
    spin_at = time
    for _, o in ipairs(ring) do
        if o.depth < 0 then draw_orbiter(p, o, colors, light, o == hot) end
    end
    local over = band(p, cx, cy, V.groups, picked, light)
    if hot then over = nil end
    door(p, cx, cy, time, light, V.busy ~= nil, th)

    if light > 0.35 then
        local fade = 255 * math.clamp((light - 0.35) / 0.4, 0, 1)
        local g = over
        for _, x in ipairs(V.groups) do
            if not g and x.key == picked then g = x end
        end
        local value = g and g.chaos or counted(V.total, now)
        local text = Money.text(value)
        local amount, unit = text:match("^(.-) (%a+)$")
        local size = #amount > 7 and 38 or #amount > 5 and 46 or 54
        p:text(cx, cy - 62, g and g.label or "Your vault", { size = 13, font = "semibold", align = "center", color = alpha(g and g.color or th.text2, fade) })
        p:text(cx, cy - 26 - (size - 38) / 2, amount, { size = size, font = "bold", align = "center", color = alpha(th.text, fade), shadow = true })
        p:text(cx, cy + 26, unit == "div" and "Divine Orbs" or unit == "ex" and "Exalted Orbs" or "Chaos Orbs", { size = 14, font = "semibold", align = "center", color = alpha(th.accent, fade) })
        local below = g and string.format("%.0f %% of your vault", g.share * 100) or unit == "div" and Money.exalted and "or " .. Money.grouped(value / Money.exalted) .. " ex" or nil
        if below then p:text(cx, cy + 48, below, { size = 12, align = "center", color = alpha(th.muted, fade) }) end
    end

    if light > 0 and light < 1 then
        p:circle(cx, cy, BAND_R + (math.min(cy, w / 2) - BAND_R - 8) * light, { border = alpha(BRIGHT, 220 * (1 - light)), border_width = 1 + 5 * (1 - light) })
    end
    for _, o in ipairs(ring) do
        if o.depth >= 0 then draw_orbiter(p, o, colors, light, o == hot) end
    end

    local pick = nil
    local cw = #V.groups > 0 and math.min(130, (w - 28) / #V.groups) or 0
    local x0 = cx - cw * #V.groups / 2
    for i, g in ipairs(V.groups) do
        local x = x0 + (i - 1) * cw
        local on, clicked = p:hit(x, h - LEGEND, cw - 4, 24)
        if clicked then pick = g.key end
        local lit = on or picked == g.key
        if lit then p:rect(x, h - LEGEND, cw - 4, 24, { color = alpha(g.color, 40), rounding = 7, border = alpha(g.color, 160), border_width = 1 }) end
        p:circle(x + 12, h - LEGEND + 12, 4, { color = g.color })
        p:text(x + 22, h - LEGEND + 5, fit(p, g.label, cw - 30, { size = 12 }), { size = 12, color = lit and th.text or th.text2 })
    end
    if over then
        local _, clicked = p:hit(cx - BAND_R - BAND, cy - BAND_R - BAND, (BAND_R + BAND) * 2, (BAND_R + BAND) * 2)
        if clicked then pick = over.key end
    end

    if hot then
        local it = hot.item
        local title = fit(p, it.name, 230, { size = 14, font = "semibold" })
        local text = "x" .. Money.grouped(it.stack) .. ",  " .. Money.text(it.chaos) .. ",  tab " .. tostring(it.tab)
        local bw = math.max(p:measure(title, { size = 14, font = "semibold" }), p:measure(text, { size = 12 })) + 24
        local bx = math.clamp(hot.x - bw / 2, 8, w - bw - 8)
        local by = hot.y - hot.size - 40
        if by < 6 then by = hot.y + hot.size * 0.8 end
        p:rect(bx, by, bw, 46, { color = { 13, 17, 28, 245 }, rounding = 8, border = alpha(colors[it.group], 200), border_width = 1 })
        p:text(bx + 12, by + 6, title, { size = 14, font = "semibold", color = th.text })
        p:text(bx + 12, by + 26, text, { size = 12, color = th.text2 })
    end
    return pick
end

return Hero
