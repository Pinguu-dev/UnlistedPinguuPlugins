local Engine = require("engine")
local Surface = require("surface")
local Pen = require("pen")

local Look = {}

local alpha = Pen.alpha
local ART_PER_FRAME = 6
local MENU_ROWS, MENU_H = 12, 30
local HAIR = { 255, 255, 255, 20 }

local art, left = {}, 0
local menu = nil

Look.HAIR = HAIR
Look.RARITY = { [0] = { 205, 208, 214, 255 }, { 143, 150, 255, 255 }, { 240, 226, 120, 255 }, { 219, 134, 78, 255 } }
Look.NAMED = { normal = 0, magic = 1, rare = 2, unique = 3 }

function Look.frame()
    left = ART_PER_FRAME
end

function Look.art(row)
    local key = row.visual_id
    if key == nil then return nil end
    if art[key] == nil then
        if left <= 0 then return nil end
        left -= 1
        local ok, v = pcall(core.data.get, "ItemVisualIdentity:" .. tostring(key))
        art[key] = ok and type(v) == "table" and v.DDSFile or false
    end
    return art[key] or nil
end

function Look.item(pen, row, x, y, w, h, over, a)
    pen:rect(x + 1, y + 1, w - 2, h - 2, { color = { 255, 255, 255, math.floor((over and 34 or 11) * a) }, rounding = 3 })
    local path = Look.art(row)
    if path then
        local k, pad = pen.k, math.min(3, w * 0.06)
        local opts = { width = (w - pad * 2) * k, height = (h - pad * 2) * k, tint = { 255, 255, 255, math.floor(255 * a) } }
        if row.class == "LifeFlask" or row.class == "ManaFlask" then opts.uv = { 0, 0, 1 / 3, 1 } end
        pen.p:image(pen.x + (x + pad) * k, pen.y + (y + pad) * k, path, opts)
    end
    if (row.stack or 1) > 1 and w >= 24 then
        pen:text(x + 4, y + 2, tostring(row.stack), math.min(11.5, w * 0.27), { 235, 238, 243, math.floor(230 * a) }, nil, "medium")
    end
end

function Look.board(pen, x, y, w, h, cell)
    pen:rect(x - 1, y - 1, w + 2, h + 2, { color = { 0, 0, 0, 95 }, rounding = 6, border = { 255, 255, 255, 26 }, border_width = 1 })
    for i = 1, math.floor(w / cell + 0.5) - 1 do pen:line(x + i * cell, y, x + i * cell, y + h, 1, { 255, 255, 255, 9 }) end
    for i = 1, math.floor(h / cell + 0.5) - 1 do pen:line(x, y + i * cell, x + w, y + i * cell, 1, { 255, 255, 255, 9 }) end
end

function Look.tip(pen, lines, mx, my, wide, tall)
    local w, h = 0, 16
    for _, l in ipairs(lines) do
        w = math.max(w, pen:width(l[1], l[3], l[4]))
        h += l[3] * 1.45
    end
    w += 24
    local x = math.clamp(mx + 16, 8, wide - w - 8)
    local y = my + 18
    if y + h > tall - 8 then y = my - h - 8 end
    pen:rect(x, y, w, h, { color = { 17, 20, 26, 252 }, rounding = 8, border = { 255, 255, 255, 34 }, border_width = 1 })
    y += 8
    for _, l in ipairs(lines) do
        pen:text(x + 12, y, l[1], l[3], l[2], nil, l[4])
        y += l[3] * 1.45
    end
end

function Look.button(pen, right, y, text, icon, kind, off)
    local th = Pen.theme
    local w = pen:width(text, 13, "semibold") + (icon and 50 or 28)
    local x, h = right - w, 34
    local over, click = pen:hit(x, y, w, h)
    over, click = over and not off, click and not off
    local color = off and alpha(th.muted, 130) or th.text
    if kind == "primary" and not off then
        pen:rect(x, y, w, h, { gradient = { th.accent, th.accent2 }, rounding = 8 })
        if over then pen:rect(x, y, w, h, { color = { 255, 255, 255, 38 }, rounding = 8 }) end
        color = { 10, 16, 13, 255 }
    elseif kind ~= "flat" or over then
        pen:rect(x, y, w, h, { color = { 255, 255, 255, over and 20 or 7 }, rounding = 8, border = { 255, 255, 255, over and 46 or off and 14 or 26 }, border_width = 1 })
    end
    if icon then pen:icon(x + 14, y + 9, icon, 16, color) end
    pen:text(x + (icon and 36 or 14), y + 9, text, 13, color, nil, "semibold")
    return click, x - 8
end

function Look.tool(pen, x, y, icon, off)
    local th = Pen.theme
    local over, click = pen:hit(x, y, 26, 26)
    over = over and not off
    if over then pen:rect(x, y, 26, 26, { color = { 255, 255, 255, 18 }, rounding = 6 }) end
    pen:icon(x + 6, y + 6, icon, 14, off and alpha(th.muted, 70) or over and th.text or th.muted)
    return click and not off
end

function Look.toggle(pen, right, y, on)
    local th = Pen.theme
    local x = right - 38
    local _, click = pen:hit(x - 4, y - 4, 46, 30)
    if on then
        pen:rect(x, y, 38, 22, { gradient = { th.accent, th.accent2 }, rounding = 11 })
    else
        pen:rect(x, y, 38, 22, { color = { 255, 255, 255, 26 }, rounding = 11 })
    end
    pen:circle(on and x + 27 or x + 11, y + 11, 8, { color = on and { 255, 255, 255, 255 } or { 170, 176, 188, 255 } })
    return click
end

function Look.hair(pen, x, y, w)
    pen:line(x, y, x + w, y, 1, HAIR)
end

function Look.row(pen, x, y, w, h, label)
    pen:text(x + 2, y + h / 2 - 8, label, 13, Pen.theme.text, nil, "medium")
    Look.hair(pen, x, y + h, w)
end

function Look.heading(pen, text)
    pen:text(28, 82, text, 22, Pen.theme.text, nil, "semibold")
end

function Look.section(pen, x, y, w, text, detail)
    pen:text(x + 2, y, text, 15, Pen.theme.text, nil, "semibold")
    if detail then pen:text(x + w - 2, y + 2, detail, 12, Pen.theme.muted, "right") end
end

function Look.tab(pen, x, y, text, on)
    local th = Pen.theme
    local w = pen:width(text, 13, "medium")
    local over, click = pen:hit(x - 8, y - 6, w + 16, 32)
    pen:text(x, y, text, 13, on and th.text or over and th.text2 or th.muted, nil, "medium")
    if on then pen:rect(x, y + 23, w, 2, { gradient = { th.accent, th.accent2 }, rounding = 1 }) end
    return click, w
end

function Look.select(pen, id, right, y, w, text, entries, pick, multi, flat)
    local th = Pen.theme
    local x, h = right - w, 30
    local over, click = pen:hit(x, y, w, h)
    local open = menu ~= nil and menu.id == id
    if not flat or over or open then pen:rect(x, y, w, h, { color = { 255, 255, 255, (over or open) and 18 or 7 }, rounding = 7, border = { 255, 255, 255, (over or open) and 48 or 24 }, border_width = 1 }) end
    pen:text(flat and x + w - 34 or x + 12, y + 7, pen:fit(text, w - 40, 13), 13, flat == "none" and th.muted or th.text, flat and "right" or nil)
    pen:icon(x + w - 24, y + 8, "chevron-down", 14, th.muted)
    if click then
        menu = { id = id, at = 0, fresh = true }
        open = true
        Surface.popup(true)
    end
    if open then
        menu.x, menu.y, menu.w, menu.h = x, y, w, h
        menu.pen, menu.entries, menu.pick, menu.multi = pen, entries, pick, multi
        menu.live = true
    end
end

function Look.close_menu()
    menu = nil
    Surface.popup(nil)
end

function Look.flush(tall)
    local m = menu
    if not m then return end
    if not m.live then return Look.close_menu() end
    m.live = false
    local pen, th = m.pen, Pen.theme
    local n = math.min(MENU_ROWS, #m.entries)
    local w = m.w
    for _, e in ipairs(m.entries) do w = math.max(w, pen:width(e.label, 13) + 54) end
    local h = n * MENU_H + 12
    local x, y = m.x + m.w - w, m.y + m.h + 4
    if y + h > tall - 8 then y = math.max(8, m.y - h - 4) end
    Surface.layer(true)
    pen:rect(x, y, w, h, { color = { 20, 23, 30, 254 }, rounding = 9, border = { 255, 255, 255, 38 }, border_width = 1 })
    local more = #m.entries - n
    local wheel = pen:scroll(x, y, w, h)
    m.at = math.clamp(m.at - (wheel > 0 and 1 or wheel < 0 and -1 or 0), 0, more)
    local chosen = nil
    for i = 1, n do
        local e = m.entries[i + m.at]
        local ry = y + 6 + (i - 1) * MENU_H
        local over, click = pen:hit(x + 5, ry, w - 10, MENU_H)
        if over then pen:rect(x + 5, ry, w - 10, MENU_H, { color = { 255, 255, 255, 16 }, rounding = 6 }) end
        pen:text(x + 16, ry + 7, e.label, 13, e.on and th.accent or th.text)
        if e.on then pen:icon(x + w - 30, ry + 8, "check", 14, th.accent) end
        if click then chosen = e end
    end
    if more > 0 then
        local bar = (h - 12) * n / #m.entries
        pen:rect(x + w - 5, y + 6 + (h - 12 - bar) * m.at / more, 2, bar, { color = { 255, 255, 255, 70 }, rounding = 1 })
    end
    local k = pen.k
    local away = Surface.away(pen.x + x * k, pen.y + y * k, w * k, h * k)
    Surface.layer(false)
    if chosen then
        local pick = m.pick
        if not m.multi then Look.close_menu() end
        pick(chosen.id)
    elseif away and not m.fresh then
        Look.close_menu()
    end
    m.fresh = false
end

function Look.progress(pen)
    local job = Engine.job
    if not job then return false end
    local th = Pen.theme
    local stop, right = Look.button(pen, 1212, 80, "Stop", "x")
    if stop then Engine.stop() end
    local x = right - 340
    pen:text(x, 84, pen:fit(job.text, 260, 12.5), 12.5, th.text2)
    if job.total > 0 then pen:text(x + 332, 84, job.done .. " / " .. job.total, 12.5, th.muted, "right") end
    pen:rect(x, 107, 332, 3, { color = { 255, 255, 255, 24 }, rounding = 1.5 })
    if job.total > 0 and job.done > 0 then pen:rect(x, 107, math.max(3, 332 * math.min(1, job.done / job.total)), 3, { gradient = { th.accent, th.accent2 }, rounding = 1.5 }) end
    return true
end

function Look.field(pen, id, x, y, w, h, value, hint, icon)
    local th, k = Pen.theme, pen.k
    local inset = icon and 32 or 12
    local text, active, over = value, false, false
    if not Surface.covered() then text, active, over = Surface.field(id, pen.x + (x + inset) * k, pen.y + y * k, (w - inset - 8) * k, h * k, 13 * k, value) end
    pen:rect(x, y, w, h, { color = { 255, 255, 255, over and 12 or 7 }, rounding = 7, border = active and alpha(th.accent, 170) or { 255, 255, 255, over and 46 or 24 }, border_width = 1 })
    if icon then pen:icon(x + 11, y + h / 2 - 7, icon, 14, th.muted) end
    pen:text(x + inset, y + h / 2 - 8, pen:fit(text == "" and hint or text, w - inset - 12, 13), 13, text == "" and th.muted or th.text)
    if active and core.get_update_time() % 1000 < 500 then
        local at = x + inset + (text == "" and 0 or math.min(w - inset - 12, pen:width(text, 13) + 1))
        pen:rect(at, y + h / 2 - 7, 1, 15, { color = th.text })
    end
    return text
end

function Look.shade(pen, x, y, text, size, font)
    local th = Pen.theme
    local n = utf8.len(text) or 1
    for i = 1, n do
        local from, to = utf8.offset(text, i), utf8.offset(text, i + 1) - 1
        local at = i > 1 and pen:width(text:sub(1, from - 1), size, font) or 0
        pen:text(x + at, y, text:sub(from, to), size, Pen.mix(th.accent, th.accent2, n > 1 and (i - 1) / (n - 1) or 0), nil, font)
    end
end

return Look
