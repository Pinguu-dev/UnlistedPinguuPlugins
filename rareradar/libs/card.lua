local Hunt = require("hunt")
local Route = require("route")
local Skin = require("skin")
local fit = require("fit")

local alpha = Skin.alpha
local INK, BRIGHT, SOFT = { 8, 11, 18, 255 }, { 244, 247, 255, 255 }, { 176, 186, 206, 255 }
local RARE, UNIQUE = { 255, 214, 92, 255 }, { 240, 132, 62, 255 }
local MODS, SHORT, BUFFS = 6, 4, 3
local WIDEST, SLIM = 250, 96
local PANE = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_bring_to_front_on_focus = true, no_nav = true,
}

local Card = { INK = INK, BRIGHT = BRIGHT }

function Card.color(rec)
    return rec.unique and UNIQUE or RARE
end

function Card.diamond(p, x, y, r, opts)
    p:polyline({ { x, y - r }, { x + r, y }, { x, y + r }, { x - r, y } }, opts)
end

local function distance(rec)
    if Hunt.target == rec.id then
        if Route.lost then return "no way" end
        if #Route.points > 0 then return tostring(math.floor(Route.left())) end
        return "…"
    end
    return tostring(math.floor(rec.far))
end

function Card.measure(p, rec, k, now, width)
    local title, small = { size = 13.5 * k, font = "semibold" }, { size = 12 * k }
    local limit = width or WIDEST * k
    local most = width and SHORT or MODS
    local rows, wide = {}, 0
    local function row(text, kind)
        text = fit(p, text, limit - 14 * k, small)
        rows[#rows + 1] = { text, kind }
        wide = math.max(wide, (p:measure(text, small)) + 14 * k)
    end
    for i = 1, math.min(most, #rec.mods) do row(rec.mods[i].text, rec.mods[i].danger and "danger" or "mod") end
    if #rec.mods > most then row("and " .. #rec.mods - most .. " more", "mod") end
    local shown = 0
    for _, b in ipairs(rec.buffs) do
        local left = b.ends and math.max(0, (b.ends - now) / 1000)
        if shown < BUFFS and (not left or left > 0) then
            shown += 1
            row(left and b.text .. string.format("  %.0f s", math.ceil(left)) or b.text, "buff")
        end
    end
    local far = distance(rec)
    local far_w = p:measure(far, small)
    local name = fit(p, rec.name, limit - far_w - (width and 34 or 12) * k, title)
    wide = math.max(wide, p:measure(name, title) + far_w + 14 * k, SLIM * k)
    return { name = name, far = far, far_w = far_w, rows = rows, w = width and width + 18 * k or wide + 18 * k, h = (27 + #rows * 16 + (#rows > 0 and 6 or 0)) * k, title = title, small = small, arrow = width ~= nil }
end

local function pointer(p, x, y, r, a, color)
    local c, s = math.cos(a), math.sin(a)
    local function at(u, v)
        return { x + c * u - s * v, y + s * u + c * v }
    end
    p:polyline({ at(r * 1.15, 0), at(-r * 0.85, r * 0.72), at(-r * 0.4, 0), at(-r * 0.85, -r * 0.72) }, { color = color, thickness = 1, closed = true, fill = color, concave = true })
end

function Card.draw(p, m, k, th)
    local b, x, y = m.box, m.px, m.py
    local rec = m.rec
    local light = (rec.live and 1 or 0.7) * (m.fade or 1)
    local shift = b.arrow and 20 * k or 0
    if m.aim or m.hot then p:glow(x, y, b.w, b.h, { color = alpha(m.color, m.aim and 80 or 45), size = 10 * k, rounding = 7 * k }) end
    p:rect(x, y, b.w, b.h, { gradient = { alpha({ 24, 30, 44 }, 238 * light), alpha(INK, 232 * light) }, vertical = true, rounding = 7 * k })
    if rec.life < 0.995 then p:rect(x + 7 * k, y + 24 * k, math.max(1, (b.w - 14 * k) * rec.life), 2 * k, { color = alpha(th.error, 230 * light), rounding = 1 }) end
    p:rect(x, y, b.w, b.h, { rounding = 7 * k, border = alpha(m.color, (m.aim and 255 or m.hot and 210 or 95) * light), border_width = m.aim and 1.6 * k or 1 })
    p:text(x + 9 * k, y + 5 * k, b.name, { size = b.title.size, font = "semibold", color = alpha(m.color, 255 * light) })
    if b.arrow and m.angle then pointer(p, x + b.w - 15 * k, y + 14 * k, 6.5 * k, m.angle, alpha(m.aim and m.color or BRIGHT, 255 * light)) end
    p:text(x + b.w - 9 * k - shift, y + 6.5 * k, b.far, { size = b.small.size, color = alpha(SOFT, 255 * light), align = "right" })
    for i, row in ipairs(b.rows) do
        local ry = y + (13 + i * 16) * k
        local color = row[2] == "danger" and th.error or row[2] == "buff" and th.accent or SOFT
        if row[2] == "buff" then
            Card.diamond(p, x + 12 * k, ry + 7 * k, 3.6 * k, { color = alpha(color, 255 * light), thickness = 1, closed = true, fill = alpha(color, 255 * light) })
        else
            p:circle(x + 12 * k, ry + 7 * k, 2.4 * k, { color = alpha(color, 255 * light) })
        end
        p:text(x + 20 * k, ry, row[1], { size = b.small.size, color = row[2] == "mod" and alpha(BRIGHT, 225 * light) or alpha(color, 255 * light) })
    end
end

function Card.press(id, part, x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local clicked, over = false, false
    if ui.begin_window("##rare" .. part .. id, PANE) then
        clicked = ui.invisible_button("pick", w, h)
        over = ui.is_item_hovered()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return clicked, over
end

return Card
