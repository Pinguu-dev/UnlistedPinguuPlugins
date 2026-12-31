local Skin = {
    MAIN = { 182, 120, 236, 255 }, SECOND = { 96, 118, 246, 255 }, LIGHT = { 232, 214, 252, 255 }, BLOOD = { 255, 38, 78, 255 }, FLESH = { 255, 150, 168, 255 }, WINE = { 46, 8, 22, 255 },
    NIGHT = { 7, 8, 15, 255 }, DARK = { 18, 20, 34, 255 }, PLATE = { 38, 42, 66, 255 }, EDGE = { 112, 118, 164, 255 }, CYAN = { 70, 226, 255, 255 }, WHITE = { 255, 255, 255, 255 },
    TEXT = { 241, 243, 252, 255 }, MUTED = { 146, 152, 182, 255 }, GOOD = { 90, 232, 160, 255 }, BAD = { 255, 92, 112, 255 }, WARNING = { 255, 190, 84, 255 }, INK = { 12, 12, 22, 255 },
    RARITY = { normal = { 205, 205, 205, 255 }, magic = { 136, 150, 255, 255 }, rare = { 255, 226, 110, 255 }, unique = { 214, 128, 66, 255 } },
    ORB = {
        wisdom = { 210, 190, 150, 255 }, transmute = { 120, 160, 255, 255 }, aug = { 80, 210, 255, 255 }, alch = { 255, 214, 84, 255 }, regal = { 130, 190, 255, 255 },
        exalt = { 255, 236, 176, 255 }, chaos = { 255, 138, 60, 255 }, vaal = { 255, 38, 78, 255 },
    },
}

local STEPS = 12
local shades, moods = {}, {}
local synced = nil

function Skin.alpha(color, a)
    local key = math.floor(math.clamp(a, 0, 255) / 5 + 0.5)
    local list = shades[color]
    if not list then
        list = {}
        shades[color] = list
    end
    local shade = list[key]
    if not shade then
        shade = { color[1], color[2], color[3], key * 5 }
        list[key] = shade
    end
    return shade
end

function Skin.mood(from, to, t)
    local n = math.floor(math.clamp(t, 0, 1) * STEPS + 0.5)
    if n == 0 then return from end
    if n == STEPS then return to end
    local ways = moods[from]
    if not ways then
        ways = {}
        moods[from] = ways
    end
    local list = ways[to]
    if not list then
        list = {}
        ways[to] = list
    end
    local mix = list[n]
    if not mix then
        mix = {}
        for i = 1, 3 do mix[i] = math.floor(from[i] + (to[i] - from[i]) * n / STEPS) end
        mix[4] = 255
        list[n] = mix
    end
    return mix
end

local theme = {
    accent = Skin.MAIN, accent2 = Skin.SECOND, text = Skin.TEXT, text2 = { 200, 205, 228, 255 }, muted = Skin.MUTED, success = Skin.GOOD, error = Skin.BAD,
    warning = Skin.WARNING, ink = Skin.INK, raised = Skin.PLATE,
}

function Skin.theme()
    local th = core.ui.theme()
    local a, b = th.accent, th.accent2
    local key = a[1] * 65536 + a[2] * 256 + a[3] + (b[1] * 65536 + b[2] * 256 + b[3]) / 16777216
    if key ~= synced then
        synced, shades, moods = key, {}, {}
        for i = 1, 3 do
            Skin.MAIN[i], Skin.SECOND[i] = a[i], b[i]
            Skin.LIGHT[i] = math.floor(a[i] + (255 - a[i]) * 0.68)
        end
    end
    theme.reduce_motion = th.reduce_motion
    return theme
end

local alpha = Skin.alpha

function Skin.tile(p, x, y, w, h, on, over, rounding)
    if on then p:glow(x, y, w, h, { color = alpha(Skin.MAIN, 90), size = 14, rounding = rounding }) end
    p:rect(x, y, w, h, {
        gradient = on and { alpha(Skin.MAIN, 90), alpha(Skin.SECOND, 60) } or { alpha(Skin.PLATE, over and 240 or 140), alpha(Skin.DARK, over and 240 or 170) },
        rounding = rounding, border = on and Skin.MAIN or alpha(over and Skin.MAIN or Skin.EDGE, over and 200 or 60), border_width = on and 1.5 or 1,
    })
end

return Skin
