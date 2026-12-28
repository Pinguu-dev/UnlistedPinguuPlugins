local Bot = require("bot.init")
local Marks = require("bot.marks")
local Store = require("bot.store")
local D = require("draw")

local P = { on = false, brush = Marks.RUN }

local faded = D.faded

local INK = { 10, 14, 22, 255 }
local OPEN_MS, VERIFY_MS = 200, 150
local POINT = 16
local REACH = 28
local PANE = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_nav = true,
}
local BRUSHES = {
    { kind = Marks.RUN, label = "Run", icon = "play", hint = "The bot goes there first, in the order you click." },
    { kind = Marks.PREFER, label = "Prefer", icon = "star", hint = "The bot takes it when it is close." },
    { kind = Marks.SKIP, label = "Never", icon = "x", hint = "The bot never runs it and never walks through it." },
}
local LOOK = {}
for _, b in ipairs(BRUSHES) do LOOK[b.kind] = b end

local open, open_at = false, -math.huge
local verify_at, verify_i = -math.huge, 0
local other = {}
local index, index_of = {}, nil
local info = { key = nil, node = nil }
local drag = nil

local function number(x, y)
    return (x + 32768) * 65536 + y + 32768
end

local function color_of(kind, theme)
    return kind == Marks.RUN and theme.accent or kind == Marks.PREFER and theme.warning or theme.error
end

local function node_at(x, y)
    for _, n in ipairs(core.endgame.get_nodes({ near = { x = x, y = y }, radius = 1 }) or {}) do
        if n.x == x and n.y == y then return n end
    end
    return nil
end

local function verify(now)
    if now - verify_at < VERIFY_MS then return end
    verify_at = now
    local all = Marks.list()
    if #all == 0 then return end
    verify_i = verify_i % #all + 1
    local m = all[verify_i]
    local n = node_at(m.x, m.y)
    if not n then return end
    if Marks.finished(m, n) then
        Marks.remove(verify_i)
        return
    end
    local key = Marks.key(m.x, m.y)
    local elsewhere = not Marks.same(m, n) or nil
    if other[key] ~= elsewhere then
        other[key] = elsewhere
        index_of = nil
    end
end

local function rebuild()
    if index_of == Marks.revision then return end
    index_of = Marks.revision
    table.clear(index)
    local place = 0
    for _, m in ipairs(Marks.list()) do
        if m.kind == Marks.RUN then place += 1 end
        if not other[Marks.key(m.x, m.y)] then
            index[number(m.x, m.y)] = { kind = m.kind, place = m.kind == Marks.RUN and place or nil }
        end
    end
end

local function pane(id, x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local clicked, over, active = false, false, false
    if ui.begin_window("##pinguu_marks_" .. id, PANE) then
        clicked = ui.invisible_button("area", w, h)
        over, active = ui.is_item_hovered(), ui.is_item_active()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return clicked, over, active
end

local function draw_mark(p, x, y, k, mark, theme)
    local color = color_of(mark.kind, theme)
    p:circle(x, y, 32 * k, { color = faded(color, 90), edge = faded(color, 0) })
    p:circle(x, y, 20 * k, { border = color, border_width = 3 * k })
    local bx, by, r = x + 17 * k, y - 17 * k, 11 * k
    p:circle(bx, by, r, { color = color, border = INK, border_width = 1.5 * k })
    if mark.place then
        p:text(bx, by - 8 * k, tostring(mark.place), { size = 13 * k, font = "bold", align = "center", color = INK })
    else
        p:icon(bx - 7 * k, by - 7 * k, LOOK[mark.kind].icon, { size = 14 * k, color = INK })
    end
end

local function draw_points(p, w, h, k, theme, mx, my)
    if not next(index) and not mx then return nil end
    local buf, count = core.endgame.get_node_points({ packed = true })
    if type(buf) ~= "buffer" then return nil end
    local near, best = nil, (REACH * k) ^ 2
    for i = 0, count - 1 do
        local at = i * POINT
        local px, py = buffer.readf32(buf, at + 8), buffer.readf32(buf, at + 12)
        if px > -40 and py > -40 and px < w + 40 and py < h + 40 then
            local x, y = buffer.readi32(buf, at), buffer.readi32(buf, at + 4)
            local mark = index[number(x, y)]
            if mark then draw_mark(p, px, py, k, mark, theme) end
            local d = mx and (px - mx) ^ 2 + (py - my) ^ 2
            if d and d < best then near, best = { x = x, y = y, sx = px, sy = py }, d end
        end
    end
    return near
end

local function hovered_node(near)
    local key = Marks.key(near.x, near.y)
    if info.key ~= key then info.key, info.node = key, node_at(near.x, near.y) end
    return info.node
end

function P.pick(n)
    if not n then return false, "This map is not loaded yet" end
    if P.brush ~= Marks.SKIP and (n.state or {}).completed == true then return false, "This map is already done" end
    Marks.toggle(n, P.brush)
    other[Marks.key(n.x, n.y)] = nil
    return true
end

local function label_box(p, x, y, k, title, line, color, theme)
    local a, b = { size = 14 * k, font = "semibold" }, { size = 12 * k }
    local w = math.max(p:measure(title, a), p:measure(line, b)) + 22 * k
    p:rect(x - w / 2, y, w, 44 * k, { color = faded(INK, 235), rounding = 8 * k, border = color, border_width = 1 })
    p:text(x, y + 5 * k, title, { size = 14 * k, font = "semibold", color = theme.text, align = "center" })
    p:text(x, y + 24 * k, line, { size = 12 * k, color = theme.text2, align = "center" })
end

local function pick_on_atlas(p, near, k, theme)
    local n = hovered_node(near)
    local r = REACH * k
    local clicked = pane("pick", near.sx - r, near.sy - r, r * 2, r * 2)
    local look, m = LOOK[P.brush], Marks.find(near.x, near.y)
    local color = color_of(P.brush, theme)
    p:circle(near.sx, near.sy, 25 * k, { border = faded(color, 200), border_width = 2 * k })
    local done = n and P.brush ~= Marks.SKIP and (n.state or {}).completed == true
    local line = not n and "Not loaded yet" or done and "Already done" or m and m.kind == P.brush and "Click to remove it" or "Click: " .. look.label
    label_box(p, near.sx, near.sy + 34 * k, k, n and tostring(n.area_name or n.area or "Map") or "Unknown map", line, color, theme)
    if clicked then P.pick(n) end
end

local function place_bar(w, h, bw, bh)
    local at = Store.cfg().overlay
    local x = math.clamp((tonumber(at.pick_x) or 0.5) * w - bw / 2, 0, math.max(0, w - bw))
    local y = math.clamp((tonumber(at.pick_y) or 0.12) * h, 0, math.max(0, h - bh))
    return x, y
end

local function drag_bar(active, x, y, w, h, bw)
    if not active then
        if drag then Store.touch() end
        drag = nil
        return
    end
    local mx, my = core.imgui.get_mouse_pos()
    drag = drag or { dx = mx - x, dy = my - y }
    local at = Store.cfg().overlay
    at.pick_x, at.pick_y = math.clamp((mx - drag.dx + bw / 2) / w, 0, 1), math.clamp((my - drag.dy) / h, 0, 1)
end

local function chip(p, id, x, y, w, h, k, icon, text, color, on, theme)
    local clicked, over = pane(id, x, y, w, h)
    p:rect(x, y, w, h, { color = on and faded(color, 70) or over and faded(theme.muted, 60) or { 0, 0, 0, 90 }, rounding = 7 * k, border = on and color or faded(theme.muted, 90), border_width = 1 })
    p:icon(x + 9 * k, y + h / 2 - 8 * k, icon, { size = 16 * k, color = color })
    p:text(x + 30 * k, y + h / 2 - 9 * k, text, { size = 14 * k, font = "semibold", color = theme.text })
    return clicked, over
end

local function draw_bar(p, w, h, k, theme)
    local counts = Marks.counts()
    local ch, gap, grip = 32 * k, 6 * k, 18 * k
    local font = { size = 14 * k, font = "semibold" }
    local chips = {}
    if P.on then
        for i, b in ipairs(BRUSHES) do
            local n = counts[b.kind]
            chips[i] = { id = b.kind, icon = b.icon, text = b.label .. (n > 0 and "  " .. n or ""), color = color_of(b.kind, theme), on = P.brush == b.kind }
        end
        chips[#chips + 1] = { id = "done", icon = "check", text = "Done", color = theme.success }
    else
        local n = #Marks.list()
        chips[1] = { id = "start", icon = "map-pin", text = "Pick maps" .. (n > 0 and "  " .. n or ""), color = theme.accent }
    end
    local bw = grip + gap
    for _, c in ipairs(chips) do
        c.w = p:measure(c.text, font) + 42 * k
        bw += c.w + gap
    end
    local bh = ch + gap * 2 + (P.on and 22 * k or 0)
    local x, y = place_bar(w, h, bw, bh)
    p:rect(x, y, bw, bh, { color = faded(INK, 225), rounding = 10 * k, border = faded(theme.accent, P.on and 220 or 90), border_width = 1 })
    local _, over, active = pane("grip", x, y, grip, bh)
    for dot = 0, 5 do
        p:circle(x + (7 + dot % 2 * 6) * k, y + gap + ch / 2 + (dot // 2 - 1) * 6 * k, 1.6 * k, { color = faded(theme.muted, over and 255 or 140) })
    end
    local cx, inside = x + grip, over or active
    for _, c in ipairs(chips) do
        local clicked, hit = chip(p, c.id, cx, y + gap, c.w, ch, k, c.icon, c.text, c.color, c.on == true, theme)
        inside = inside or hit
        if clicked then
            if c.id == "start" then
                P.on = true
            elseif c.id == "done" then
                P.on = false
            else
                P.brush = c.id
            end
        end
        cx += c.w + gap
    end
    if P.on then p:text(x + bw / 2, y + gap + ch + 5 * k, LOOK[P.brush].hint, { size = 12 * k, color = theme.text2, align = "center" }) end
    drag_bar(active, x, y, w, h, bw)
    return inside
end

function P.render(theme)
    local now = core.get_update_time()
    if now - open_at >= OPEN_MS then open_at, open = now, core.endgame.is_open() == true end
    if not open then
        P.on, info.key = false, nil
        return
    end
    if Bot.running then P.on = false end
    verify(now)
    rebuild()
    local depth = core.render.set_depth
    if depth then depth("auto") end
    local p = core.render.painter()
    if not p then return end
    local w, h = p:size()
    local k = math.max(0.75, h / 1080)
    local mx, my = nil, nil
    if P.on then mx, my = core.imgui.get_mouse_pos() end
    local near = draw_points(p, w, h, k, theme, mx, my)
    if Bot.running then return end
    if depth then depth("top") end
    p = core.render.painter()
    local busy = draw_bar(p, w, h, k, theme)
    if P.on and near and not busy then pick_on_atlas(p, near, k, theme) end
end

return P
