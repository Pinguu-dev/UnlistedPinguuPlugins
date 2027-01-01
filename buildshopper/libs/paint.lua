local Art = require("art")
local Skin = require("skin")

local alpha, mood = Skin.alpha, Skin.mood

local Paint = {}
local dark = {}

function Paint.rarity(rarity)
    return Skin.RARITY[rarity] or Skin.RARITY.normal
end

function Paint.deep(color)
    local d = dark[color]
    if not d then
        d = mood(color, Skin.NIGHT, 0.75)
        dark[color] = d
    end
    return d
end

function Paint.picture(p, visual_id, base_id, x, y, w, h, tint)
    local path = Art.item(visual_id) or base_id and Art.base(base_id)
    if path then p:image(x, y, path, { width = w, height = h, tint = tint }) else p:icon(x + w / 2 - 12, y + h / 2 - 12, "gem", { size = 24, color = alpha(Skin.MUTED, 120) }) end
end

function Paint.inside(row, w, h)
    local iw, ih = math.max(1, tonumber(row.w) or 1), math.max(1, tonumber(row.h) or 1)
    local k = math.min(w / iw, h / ih)
    return iw * k, ih * k
end

function Paint.button(p, x, y, w, h, label, color, active, icon)
    local over, clicked = p:hit(x, y, w, h)
    over = over and active
    if over then p:glow(x, y, w, h, { color = alpha(color, 110), size = 14, rounding = 10 }) end
    p:rect(x, y, w, h, { gradient = { alpha(color, not active and 25 or over and 150 or 95), alpha(color, not active and 15 or over and 90 or 45) }, vertical = true, rounding = 10, border = alpha(color, active and 220 or 60), border_width = 1.5 })
    local size = h > 44 and 18 or 14
    local tw = p:measure(label, { size = size, font = "semibold" })
    local start = x + (w - tw - size - 8) / 2
    local tone = active and Skin.WHITE or Skin.MUTED
    p:icon(start, y + (h - size) / 2, icon, { size = size, color = tone })
    p:text(start + size + 8, y + h / 2 - size * 0.62, label, { size = size, font = "semibold", color = tone })
    return clicked and active
end

function Paint.pill(p, right, y, text, color)
    local w = p:measure(text, { size = 12, font = "semibold" }) + 20
    p:rect(right - w, y, w, 22, { color = alpha(color, 45), rounding = 11, border = alpha(color, 200), border_width = 1 })
    p:text(right - w / 2, y + 3, text, { size = 12, font = "semibold", align = "center", color = color })
end

function Paint.plate(p, x, y, w, h, tone, strength)
    p:rect(x, y, w, h, { gradient = { alpha(Skin.DARK, 235), alpha(Skin.NIGHT, 245) }, vertical = true, rounding = 16, border = alpha(tone, strength), border_width = 1.2 })
end

function Paint.number(v)
    v = math.abs(v)
    return v % 1 < 0.05 and string.format("%.0f", v) or string.format("%.1f", v)
end

return Paint
