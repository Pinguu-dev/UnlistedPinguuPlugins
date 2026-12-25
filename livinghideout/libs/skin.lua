local Skin = {}

function Skin.alpha(c, a)
    return { c[1], c[2], c[3], math.floor(math.clamp(a, 0, 255)) }
end

local alpha = Skin.alpha

function Skin.tile(p, x, y, w, h, on, over, rounding)
    local th = core.ui.theme()
    if on then p:glow(x, y, w, h, { color = alpha(th.accent, 45), size = 10, rounding = rounding }) end
    p:rect(x, y, w, h, { color = alpha(th.raised, over and 255 or 150), rounding = rounding, border = not on and alpha(th.muted, over and 140 or 50) or nil, border_width = 1 })
    if on then p:rect(x, y, w, h, { gradient = { alpha(th.accent, 40), alpha(th.accent2, 10) }, vertical = true, rounding = rounding, border = th.accent, border_width = 1.5 }) end
end

return Skin
