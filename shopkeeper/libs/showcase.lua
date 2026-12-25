local Art = require("art")
local Skin = require("skin")
local Coins = require("coins")
local fit = require("fit")

local alpha = Skin.alpha
local STEEL, BRIGHT = { 142, 160, 194, 255 }, { 222, 232, 250, 255 }
local CARD_W, CARD_H = 164, 212
local FIRST, NEXT, SHRINK, SIDES = 162, 112, 0.12, 4
local TILL_W, TILL_R = 250, 74
local TURN_MS, EASE = 4500, 6
local SPARKS, EMBERS = 20, 16

local Showcase = {}
local focus, target = 1, 1
local turn_at, drawn_at = 0, nil

local function mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 255 }
end

local function tone(S, it, cfg, th)
    local rec = S.record(it)
    local now = rec and Coins.worth(rec.amount, rec.code)
    if not now then return STEEL end
    local floor = rec.first * cfg.floor / 100
    local t = rec.first > floor and math.clamp((now - floor) / (rec.first - floor), 0, 1) or 1
    return t > 0.5 and mix(th.warning, th.success, (t - 0.5) * 2) or mix(th.error, th.warning, t * 2)
end

local function wrapped(d, n)
    return (d + n / 2) % n - n / 2
end

function Showcase.turn(by)
    target += by
    turn_at = core.get_update_time()
end

local function backdrop(p, w, h, cx, floor, time, color)
    p:rect(0, 0, w, h, { gradient = { { 24, 31, 48, 235 }, { 8, 11, 19, 235 } }, vertical = true, rounding = 14, border = alpha(STEEL, 60), border_width = 1 })
    p:circle(cx, floor - 100, 150, { color = alpha(color, 46), edge = alpha(color, 0) })
    for i = 1, 4 do
        local rx = 60 + i * 72
        p:line(cx - rx, floor + 10 + i * 5, cx + rx, floor + 10 + i * 5, { color = alpha(STEEL, 70 - i * 14), thickness = 1 })
    end
    for i = 1, EMBERS do
        local rise = (i * 0.618 + time * (0.02 + 0.02 * (i % 5) / 5)) % 1
        p:circle(cx + (w - TILL_W) * 0.46 * math.sin(i * 2.4 + time * 0.05), h * (1 - rise), 1 + i % 3 * 0.5, { color = alpha(BRIGHT, 80 * math.sin(rise * math.pi)) })
    end
end

local function card(p, S, it, cfg, x, floor, scale, near, th)
    local w, h = CARD_W * scale, CARD_H * scale
    local x0, y0 = x - w / 2, floor - h
    local color = tone(S, it, cfg, th)
    local fade = 0.6 + 0.4 * near
    if near > 0.5 then p:glow(x0, y0, w, h, { color = alpha(color, 90 * near), size = 16, rounding = 14 * scale }) end
    p:rect(x0, y0, w, h, { gradient = { mix({ 34, 43, 65, 255 }, color, 0.10 + 0.14 * near), { 14, 18, 30, 255 } }, vertical = true, rounding = 14 * scale, border = alpha(color, 70 + 185 * near), border_width = 1 + near })
    p:line(x0 + 14 * scale, y0 + 1.5, x0 + w - 14 * scale, y0 + 1.5, { color = alpha(BRIGHT, 120 * fade), thickness = 1 })
    local r, cy = 52 * scale, y0 + 74 * scale
    local waited = S.waiting(it)
    p:circle(x, cy, r * 1.25, { color = alpha(color, 70 * fade), edge = alpha(color, 0) })
    p:ring(x, cy, r, waited or 0, { thickness = 3.5 * scale, color = alpha(color, 255 * fade), track = alpha(STEEL, 45 * fade) })
    local path = Art.item(it.visual_id) or Art.base(it.id)
    local size = 78 * scale
    if path then p:image(x - size / 2, cy - size / 2, path, { width = size, height = size, tint = { 255, 255, 255, math.floor(255 * fade) } }) end
    local ns, ps = 13 * scale, 20 * scale
    p:text(x, y0 + 140 * scale, fit(p, it.name, w - 16, { size = ns, font = "semibold" }), { size = ns, font = "semibold", align = "center", color = alpha(th.text, 255 * fade) })
    p:text(x, y0 + 162 * scale, fit(p, Coins.text(it.amount, it.code), w - 12, { size = ps, font = "bold" }), { size = ps, font = "bold", align = "center", color = alpha(color == STEEL and th.text or color, 255 * fade) })
    if near > 0.6 then
        local rec = S.record(it)
        local text, tint = "listed by hand", th.muted
        if rec then
            local amount, code = S.lowered(rec)
            local hours = math.max(0, math.ceil(cfg.every - (core.get_utc_time().epoch - rec.at) / 3600))
            if not cfg.lower then
                text = "price stays"
            elseif not amount then
                text = "at your lowest price"
            elseif hours == 0 then
                text, tint = "can drop to " .. Coins.text(amount, code), th.warning
            else
                text = Coins.text(amount, code) .. " in " .. hours .. " h"
            end
        end
        p:text(x, y0 + 190 * scale, fit(p, text, w - 12, { size = 11 }), { size = 11, align = "center", color = alpha(tint, 255 * near) })
    end
    return x0, y0, w, h
end

local function till(p, S, cx, cy, time, age, th)
    local full = S.earned > 0
    local kick = age and (1 - age) or 0
    p:circle(cx, cy, TILL_R + 34, { color = alpha(th.accent, (full and 50 or 16) + 90 * kick), edge = alpha(th.accent, 0) })
    if age then p:circle(cx, cy, TILL_R + 60 * age, { border = alpha(th.accent2, 230 * (1 - age)), border_width = 1 + 4 * (1 - age) }) end
    p:circle(cx, cy, TILL_R, { color = { 11, 15, 26, 255 }, border = alpha(full and th.accent or STEEL, full and 230 or 90), border_width = 2 })
    for i = 0, 2 do
        local a = time * (full and 0.9 or 0.2) + i * math.pi * 2 / 3
        p:arc(cx, cy, TILL_R + 9, a, a + 1.1, { thickness = 2, color = alpha(full and th.accent2 or STEEL, full and 170 or 70) })
    end
    p:text(cx, cy - 36, "Earnings", { size = 12, font = "medium", align = "center", color = th.muted })
    p:text(cx, cy - 17, full and Coins.sum(S.earned) or "0", { size = 27, font = "bold", align = "center", color = full and th.text or th.muted, shadow = true })
    p:text(cx, cy + 20, full and "to collect" or "nothing yet", { size = 12, align = "center", color = full and th.accent or th.muted })
end

function Showcase.draw(p, S, cfg)
    local w, h = p:size()
    local th = core.ui.theme()
    local now = core.get_update_time()
    local time = th.reduce_motion and 0 or p:time()
    local n = #S.shop
    local cx, floor = (w - TILL_W) / 2, h - 26
    local dt = drawn_at and math.min(0.1, (now - drawn_at) / 1000) or 0
    drawn_at = now
    local front = nil
    if n > 0 then
        focus = th.reduce_motion and target or focus + (target - focus) * math.min(1, dt * EASE)
        front = S.shop[(math.floor(focus + 0.5) - 1) % n + 1]
    end
    backdrop(p, w, h, cx, floor, time, front and tone(S, front, cfg, th) or STEEL)

    if n == 0 then
        p:circle(cx, floor - 104, 54, { border = alpha(STEEL, 90), border_width = 2 })
        p:icon(cx - 20, floor - 124, "store", { size = 40, color = alpha(STEEL, 150) })
        p:text(cx, floor - 34, "Nothing for sale yet", { size = 15, font = "semibold", align = "center", color = th.muted })
    end

    local shown = {}
    for i = 1, n do
        local d = wrapped(i - focus, n)
        if math.abs(d) <= SIDES + 0.4 then shown[#shown + 1] = { it = S.shop[i], d = d, i = i } end
    end
    table.sort(shown, function(a, b) return math.abs(a.d) > math.abs(b.d) end)
    local mx, my = p:mouse()
    local over = nil
    for _, c in ipairs(shown) do
        local a = math.abs(c.d)
        local side = c.d < 0 and -1 or 1
        local scale = 1 - SHRINK * math.min(a, SIDES)
        local x = cx + side * (FIRST * math.min(a, 1) + NEXT * math.max(0, a - 1) * (1 - 0.05 * a))
        c.x, c.y, c.w, c.h = card(p, S, c.it, cfg, x, floor - 6 * math.min(a, 1), scale, math.clamp(1 - a, 0, 1), th)
        if mx and mx >= c.x and mx <= c.x + c.w and my >= c.y and my <= c.y + c.h then over = c end
    end
    if over then
        turn_at = now
        local _, clicked = p:hit(over.x, over.y, over.w, over.h)
        if clicked then target += math.floor(over.d + (focus - target) + 0.5) end
    elseif n > 1 and time > 0 and now - turn_at > TURN_MS then
        Showcase.turn(1)
    end

    local age = S.sale_age(now)
    local tx, ty = w - TILL_W / 2 - 8, h / 2
    p:line(w - TILL_W - 8, 36, w - TILL_W - 8, h - 36, { color = alpha(STEEL, 40), thickness = 1 })
    till(p, S, tx, ty, time, age, th)
    if age and time > 0 then
        for i = 1, SPARKS do
            local t = math.clamp(age * 2.4 - i * 0.045, 0, 1)
            if t > 0 and t < 1 then
                local e = t * t * (3 - 2 * t)
                local sx, sy = cx + 60 * math.sin(i * 2.1), floor - 110 + 50 * math.cos(i * 1.7)
                local x, y = sx + (tx - sx) * e, sy + (ty - sy) * e - 70 * math.sin(t * math.pi) * (0.6 + 0.4 * math.sin(i))
                p:circle(x, y, 9, { color = alpha(th.accent2, 90), edge = alpha(th.accent2, 0) })
                p:circle(x, y, 3.2, { color = th.accent2 })
            end
        end
        p:text(tx, ty - TILL_R - 40, "+" .. Coins.sum(S.sale.chaos), { size = 20, font = "bold", align = "center", color = alpha(th.success, 255 * math.min(1, (1 - age) * 4)), shadow = true })
    end
end

return Showcase
