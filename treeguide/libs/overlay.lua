local Graph = require("graph")
local Guide = require("guide")
local Skin = require("skin")

local alpha = Skin.alpha

local Overlay = { open_at = -math.huge }

local CLEAR = { 0, 0, 0, 0 }
local OUTLINE = { 0, 0, 0, 200 }
local STRENGTH = { 0.55, 0.8, 1 }
local WISH = { strength = { "STR", { 255, 112, 96, 255 } }, dexterity = { "DEX", { 112, 226, 128, 255 } }, intelligence = { "INT", { 120, 164, 255, 255 } } }
local PILL_W, PILL_H = 190, 34
local DRAG = 4
local SMALL = 5
local PANE = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_nav = true,
}

local at = {}
local drag = nil
local ids_for, ids = nil, {}
local ANCHOR = { 3251 }

Overlay.WISH = WISH

function Overlay.toggle()
    local s = Guide.store()
    s.on = not s.on
    Guide.save()
end

local function pane(x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local press, over, active = false, false, false
    if ui.begin_window("##treeguide_switch", PANE) then
        press = ui.invisible_button("area", w, h)
        over, active = ui.is_item_hovered(), ui.is_item_active()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return press, over, active
end

local function switch(p, area, R)
    local s = Guide.store()
    local k = math.clamp(area.h / 1080, 1, 2)
    local w, h = PILL_W * k, PILL_H * k
    local x = area.x + math.clamp(s.x or 0.012, 0, 1) * math.max(0, area.w - w)
    local y = area.y + math.clamp(s.y or 0.5, 0, 1) * math.max(0, area.h - h)
    local press, over, active = pane(x, y, w, h)
    local mx, my = core.imgui.get_mouse_pos()
    if active and mx then
        drag = drag or { mx, my, x, y, false }
        if math.abs(mx - drag[1]) + math.abs(my - drag[2]) > DRAG then drag[5] = true end
        if drag[5] then
            s.x = math.clamp((drag[3] + mx - drag[1] - area.x) / math.max(1, area.w - w), 0, 1)
            s.y = math.clamp((drag[4] + my - drag[2] - area.y) / math.max(1, area.h - h), 0, 1)
        end
    elseif drag then
        if drag[5] then Guide.save() elseif press then Overlay.toggle() end
        drag = nil
    elseif press then
        Overlay.toggle()
    end
    local on = s.on
    p:rect(x, y, w, h, { color = alpha(Skin.NIGHT, over and 245 or 215), rounding = h / 2, border = alpha(on and Skin.MAIN or Skin.EDGE, over and 255 or 150), border_width = 1.2 })
    p:rect(x + 8 * k, y + 9 * k, 30 * k, 16 * k, { color = on and alpha(Skin.MAIN, 220) or alpha(Skin.PLATE, 255), rounding = 8 * k })
    p:circle(x + (on and 30 or 16) * k, y + 17 * k, 6 * k, { color = Skin.WHITE })
    local text, tone = "Guide off", Skin.MUTED
    if on and R then
        if not R.class_ok then text, tone = "Wrong class", Skin.BAD
        elseif #R.steps == 0 and #R.wrong == 0 and #R.fixes == 0 then text, tone = "Tree is right", Skin.GOOD
        else text, tone = #R.steps .. " to take, " .. #R.wrong .. " back", Skin.TEXT end
    elseif on then text, tone = "Comparing", Skin.MUTED end
    p:text(x + 46 * k, y + 9 * k, text, { size = 13 * k, font = "semibold", color = tone })
end

local function line(p, edge, thickness, color)
    local a, b = at[edge.a], at[edge.b]
    if not a or not b or a.left and b.left or a.right and b.right or a.above and b.above or a.below and b.below or a.hidden or b.hidden then return end
    local bend = Graph.bend(edge)
    if not bend then return p:line(a.x, a.y, b.x, b.y, { thickness = thickness, color = color }) end
    local dx, dy = b.x - a.x, b.y - a.y
    local pts = edge.pts
    if not pts then
        pts = {}
        for i = 1, #bend // 2 + 2 do pts[i] = { 0, 0 } end
        edge.pts = pts
    end
    pts[1][1], pts[1][2] = a.x, a.y
    for i = 1, #bend // 2 do
        local u, v = bend[i * 2 - 1], bend[i * 2]
        local q = pts[i + 1]
        q[1], q[2] = a.x + dx * u - dy * v, a.y + dy * u + dx * v
    end
    pts[#pts][1], pts[#pts][2] = b.x, b.y
    p:polyline(pts, { thickness = thickness, color = color })
end

local function label(p, n, text, tone)
    if n.r < SMALL then return end
    local size = math.clamp(n.r * 0.8, 13, 19)
    p:text(n.x + n.r * 0.8, n.y - n.r - size * 0.75, text, { size = size, font = "bold", color = tone, outline = OUTLINE })
end

local function pointer(p, area, n, text)
    local cx, cy = area.x + area.w / 2, area.y + area.h / 2
    local dx, dy = n.x - cx, n.y - cy
    local k = math.min((area.w / 2 - 60) / math.max(1, math.abs(dx)), (area.h / 2 - 90) / math.max(1, math.abs(dy)))
    if k >= 1 then return end
    local far = math.sqrt(dx * dx + dy * dy)
    local ux, uy = dx / far, dy / far
    local x, y = cx + dx * k, cy + dy * k
    p:polyline({ { x + ux * 16, y + uy * 16 }, { x - ux * 6 - uy * 10, y - uy * 6 + ux * 10 }, { x - ux * 6 + uy * 10, y - uy * 6 - ux * 10 } }, { closed = true, fill = alpha(Skin.MAIN, 220), color = Skin.LIGHT, thickness = 1 })
    p:text(x - ux * 22, y - uy * 22 - 8, text, { size = 14, font = "semibold", align = ux > 0.4 and "right" or ux < -0.4 and "left" or "center", color = Skin.WHITE, outline = OUTLINE })
end

local function marks(p, area, view, R, now)
    local s = Guide.store()
    local power = STRENGTH[s.strength or 1] or STRENGTH[1]
    local whole = s.whole ~= false
    table.clear(at)
    for _, n in ipairs(view.nodes) do
        local base = Graph.base(n.id)
        local x, y, r = n.x + n.w / 2, n.y + n.h / 2, math.max(3, math.max(n.w, n.h) / 2)
        local left, right, above, below = x + r < area.x, x - r > area.x + area.w, y + r < area.y, y - r > area.y + area.h
        local hidden = Graph.node[base] ~= nil and Graph.node[base].asc ~= nil and n.visible == false
        at[base] = { x = x, y = y, r = r, left = left, right = right, above = above, below = below, hidden = hidden, on = not (left or right or above or below or hidden) }
    end
    local still = core.ui.theme().reduce_motion
    local beat = still and 0.5 or 0.5 + 0.5 * math.sin(now / 420)
    for _, l in ipairs(R.lines) do
        local soon = l.place <= R.bright
        if soon or whole then
            local n = at[l.edge.a] or at[l.edge.b]
            local wide = n and math.clamp(n.r * 0.28, 2, 6) or 2
            line(p, l.edge, soon and wide or wide * 0.7, alpha(soon and Skin.MAIN or Skin.SECOND, (soon and 230 or 130) * power))
        end
    end
    local spec = Guide.spec()
    for i, id in ipairs(R.steps) do
        local n = at[id]
        local soon = i <= R.bright
        if n and n.on and (soon or whole) then
            local first = i == 1
            if first then p:circle(n.x, n.y, n.r + 5 + 4 * beat, { color = alpha(Skin.MAIN, 30 + 50 * beat), edge = alpha(Skin.MAIN, 0), border = alpha(Skin.LIGHT, 120 * power + 60 * beat), border_width = 1.5 }) end
            p:circle(n.x, n.y, n.r + 2, { color = CLEAR, border = alpha(soon and Skin.LIGHT or Skin.SECOND, (soon and 255 or 170) * power), border_width = soon and 2.5 or 1.5 })
            if soon then
                local tag, wish = R.goal[id], spec.attr[id]
                local text = tostring(i) .. (tag and tag > 0 and " · " .. Guide.roman(tag) or "") .. (wish and " " .. WISH[wish][1] or "")
                label(p, n, text, wish and WISH[wish][2] or Skin.WHITE)
            end
        end
    end
    for _, id in ipairs(R.wrong) do
        local n = at[id]
        if n and n.on then
            local free = R.status[id] == "now"
            local tone = alpha(Skin.BAD, (free and 255 or 130) * power)
            p:circle(n.x, n.y, n.r + 2, { color = CLEAR, border = tone, border_width = free and 2.5 or 1.5 })
            if free and n.r >= SMALL then
                local k = math.clamp(n.r * 0.3, 3, 7)
                local x, y = n.x + n.r * 0.75 + k, n.y - n.r * 0.75 - k
                p:line(x - k, y - k, x + k, y + k, { thickness = 2.5, color = tone })
                p:line(x - k, y + k, x + k, y - k, { thickness = 2.5, color = tone })
            end
        end
    end
    for _, f in ipairs(R.fixes) do
        local n = at[f.id]
        if n and n.on then
            p:circle(n.x, n.y, n.r + 2, { color = CLEAR, border = alpha(Skin.WARNING, 255 * power), border_width = 2 })
            if f.kind == "attribute" then label(p, n, WISH[f.want][1], WISH[f.want][2])
            elseif f.kind == "set" then label(p, n, f.tag == 0 and "ALL" or Guide.roman(f.tag), Skin.WARNING) end
        end
    end
    local target = Guide.focus and Guide.focus.id or R.steps[1]
    local n = target and at[target]
    if Guide.focus then
        for _, id in ipairs(Guide.focus.ids) do
            local m = at[id]
            if m and m.on then p:circle(m.x, m.y, m.r + 8 + 5 * beat, { color = CLEAR, border = alpha(Skin.WHITE, 110 + 120 * beat), border_width = 2 }) end
        end
    end
    if n then pointer(p, area, n, Graph.name(target, Guide.mine and Guide.mine.class)) end
end

function Overlay.draw(now)
    if not Guide.build then return end
    local R = Guide.result
    local s = Guide.store()
    local show = s.on and R ~= nil and R.class_ok
    if show and ids_for ~= R then ids_for, ids = R, R.ids end
    local view = core.passives.get_tree_view({ ids = show and ids or ANCHOR })
    if not view or not view.open then return end
    Overlay.open_at = now
    Skin.theme()
    local area = view.rect
    if not area or area.w < 200 or area.h < 150 then return end
    local p = core.render.painter()
    if show then
        core.render.set_clip(area)
        marks(p, area, view, R, now)
        core.render.set_clip()
    end
    switch(p, area, R)
end

return Overlay
