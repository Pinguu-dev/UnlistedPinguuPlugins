local W = require("bot.widgets")
local Parts = require("bot.parts")

local O = {}

local kit = require("kit")

local PICTURE_H = 210
local STOP_MAX = 30
local STOP_MIN_R, STOP_MAX_R = 14, 76
local DOT_GAP = 14
local TO_ENEMY = 1

local function faded(c, a)
    return { c[1], c[2], c[3], a }
end

local function label(p, x, y, text, color)
    p:text(x, y, text, { size = 12, color = color, align = "center" })
end

local function dotted(p, x0, y0, x1, y1, color)
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    for i = 1, math.floor(length / DOT_GAP) do
        local t = i * DOT_GAP / length
        p:circle(x0 + dx * t, y0 + dy * t, 2, { color = color })
    end
end

local function hops(p, x0, y0, x1, y1, count, color)
    for i = 1, count do
        local a, b = (i - 1) / count, i / count
        local points = {}
        for step = 0, 10 do
            local t = a + (b - a) * step / 10
            points[#points + 1] = { x0 + (x1 - x0) * t, y0 + (y1 - y0) * t - math.sin(step / 10 * math.pi) * 22 }
        end
        p:polyline(points, { thickness = 2, color = color })
    end
end

local function draw_cursor(p, x, y, color)
    p:polyline({ { x, y }, { x, y + 18 }, { x + 4.5, y + 14 }, { x + 8, y + 21 }, { x + 11, y + 19.5 }, { x + 7.5, y + 12.5 }, { x + 13, y + 12 } },
        { thickness = 1, color = color, closed = true, fill = color, concave = true })
end

local function draw_picture(p, theme, s, walking)
    local w, h = p:size()
    local key = s.orb_key:get() ~= 0
    local roll = s.orb_roll:get() == true
    local to_enemy = roll and s.orb_roll_to:get() == TO_ENEMY
    local stop = s.orb_stop:get()
    local strength = key and 255 or 90
    p:rect(0, 0, w, h, { color = { 0, 0, 0, 60 }, rounding = 10, border = faded(walking and theme.success or theme.muted, walking and 200 or 45), border_width = 1 })

    local mx, my = 52, h * 0.6
    local cx, cy = w - 100, h * 0.5
    local radius = stop > 0 and STOP_MIN_R + (STOP_MAX_R - STOP_MIN_R) * stop / STOP_MAX or 0
    local dx, dy = cx - mx, cy - my
    local length = math.sqrt(dx * dx + dy * dy)
    local reach = math.max(0, length - math.max(radius, 10))
    local ex, ey = mx + dx * reach / length, my + dy * reach / length
    local path = faded(theme.accent, strength)

    if radius > 0 then
        p:circle(cx, cy, radius, { color = faded(theme.accent, 28), border = faded(theme.accent, 120), border_width = 1 })
    end
    if roll and not to_enemy then
        hops(p, mx + 14, my, ex, ey, 3, path)
    else
        dotted(p, mx + 10, my, ex, ey, path)
    end
    if to_enemy then
        local tx, ty = mx + (cx - mx) * 0.45, 40
        hops(p, mx + 8, my - 10, tx - 12, ty + 12, 2, faded(theme.warning, strength))
        p:circle(tx, ty, 8, { color = faded(theme.error, strength) })
        p:text(tx + 16, ty - 8, "Enemy", { size = 12, color = theme.text2 })
    end

    p:circle(mx, my, 10, { color = faded(theme.success, strength) })
    label(p, mx, my + 16, "You", theme.text2)
    draw_cursor(p, cx, cy, theme.text)
    label(p, cx, h - 24, "Your mouse", theme.text2)
end

local function summary(s, walking, combat_on)
    if s.orb_key:get() == 0 then return "Hold a key and your character walks to the mouse." end
    if walking then return combat_on and "Walking and fighting" or "Walking" end
    local text = "Hold " .. W.key_name(s.orb_key:get()) .. " and your character walks to the mouse."
    return text .. (combat_on and " Your rotation keeps casting." or " Turn Combat on to cast while you walk.")
end

local function key_link(theme, s)
    local key = s.orb_key:get()
    local missing = key == 0
    Parts.link(missing and "Pick a key first" or "Hold " .. W.key_name(key) .. " to walk", missing and "The Orbwalker does nothing without a key" or "Change it on Keys and screen",
        "controls", nil, { icon = "keyboard", color = missing and theme.warning or nil })
end

function O.draw(theme, ctx)
    local s, walking, combat_on = ctx.s, ctx.walking == true, ctx.combat_on == true
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("How it works", function()
                kit.canvas(nil, PICTURE_H, function(p) draw_picture(p, theme, s, walking) end)
                kit.text(summary(s, walking, combat_on), { muted = not walking })
            end)
            return
        end
        kit.card("How do you walk?", function()
            key_link(theme, s)
            kit.space(4)
            local changed, stop = kit.slider("Stop before the mouse", s.orb_stop:get(), 0, STOP_MAX, { default = s.orb_stop:default() })
            if changed then s.orb_stop:set(math.floor(stop + 0.5)) end
            W.setting_toggle(s.orb_shroud, "Travel with Shroud", ctx.has_shroud and not ctx.has_shroud() and "This character does not have Shroud" or "Dashes whenever Shroud is ready, walks in between")
            kit.reveal("orb_shroud_to", s.orb_shroud:get() == true, function()
                kit.field("Dash towards", function()
                    local ch, i = kit.segmented("orb_shroud_to", { "My mouse", "Nearest enemy" }, s.orb_shroud_to:get() + 1)
                    if ch then s.orb_shroud_to:set(i - 1) end
                end, { detail = s.orb_shroud_to:get() == 1 and "To the mouse when no enemy is around" or nil })
            end)
            W.setting_toggle(s.orb_roll, "Keep dodge rolling", "Rolls whenever a roll is ready")
            kit.reveal("orb_roll_to", s.orb_roll:get() == true, function()
                kit.field("Roll towards", function()
                    local ch, i = kit.segmented("orb_roll_to", { "My mouse", "Nearest enemy" }, s.orb_roll_to:get() + 1)
                    if ch then s.orb_roll_to:set(i - 1) end
                end)
            end)
        end)
    end)
end

return O
