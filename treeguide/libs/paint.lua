local Skin = require("skin")

local alpha = Skin.alpha

local Paint = {}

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

function Paint.plate(p, x, y, w, h, tone, strength)
    p:rect(x, y, w, h, { gradient = { alpha(Skin.DARK, 235), alpha(Skin.NIGHT, 245) }, vertical = true, rounding = 16, border = alpha(tone, strength), border_width = 1.2 })
end

function Paint.choice(p, x, y, w, h, options, current)
    local each = w / #options
    local picked = nil
    p:rect(x, y, w, h, { color = alpha(Skin.PLATE, 110), rounding = h / 2 })
    for i, text in ipairs(options) do
        local ox = x + (i - 1) * each
        local over, clicked = p:hit(ox, y, each, h)
        local on = i == current
        if on then p:rect(ox, y, each, h, { color = alpha(Skin.MAIN, 110), rounding = h / 2, border = alpha(Skin.MAIN, 220), border_width = 1 }) end
        p:text(ox + each / 2, y + h / 2 - 8, text, { size = 12, font = "semibold", align = "center", color = on and Skin.WHITE or over and Skin.TEXT or Skin.MUTED })
        if clicked and not on then picked = i end
    end
    return picked
end

return Paint
