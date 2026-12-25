local Stations = require("stations")
local Trip = require("trip")
local Skin = require("skin")
local fit = require("fit")

local alpha = Skin.alpha
local STEEL, BRIGHT = { 142, 160, 194, 255 }, { 226, 236, 252, 255 }
local PANEL_W, PANEL_H = 216, 74
local BASE_R, UNIT = 62, 100
local SCALE_MIN, SCALE_MAX = 0.8, 1.25
local BORN_MS, STAGGER_MS = 900, 260
local PATH_MS, PATH_STEP, PATH_SHIFT = 400, 4, 2
local MARGIN = 14
local SLOW_MS, FAST_MS, SAMPLE = 1.3, 0.45, 60
local WINDOW = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_bring_to_front_on_focus = true, no_nav = true,
}

local Holo = { detail = 3 }
local lane, lane_at, lane_to, lane_from = nil, -math.huge, nil, nil
local spent, frames = 0, 0
local hovered = nil

local function ease(t)
    t = math.clamp(t, 0, 1)
    return 1 - (1 - t) ^ 3
end

local function find_lane(now, me, goal)
    if not goal then
        lane, lane_to = nil, nil
        return
    end
    if lane_to ~= goal.key then lane, lane_at, lane_to = nil, -math.huge, goal.key end
    if now - lane_at < PATH_MS then return end
    if lane and lane_from and math.abs(lane_from.x - me.x) + math.abs(lane_from.y - me.y) < PATH_SHIFT then return end
    lane_at, lane_from = now, { x = me.x, y = me.y }
    local ok, path = pcall(core.nav.find_path, me, goal.cell)
    if not ok or type(path) ~= "table" then
        local near = nil
        ok, near = pcall(core.nav.find_walkable_cell, goal.cell.x, goal.cell.y, 14, { reachable = true })
        if ok and near then ok, path = pcall(core.nav.find_path, me, near) end
    end
    lane = nil
    if ok and type(path) == "table" and #path > 1 then
        lane = {}
        for i = 1, #path, PATH_STEP do lane[#lane + 1] = path[i] end
        lane[#lane + 1] = path[#path]
    end
end

function Holo.tick(now, show_lane)
    local ok, player = pcall(core.object_manager.get_local_player)
    local me = ok and player and player:get_position()
    if not me then return end
    local goal = Trip.going and Stations.of[Trip.going.key] or show_lane and Stations.next_task() or nil
    find_lane(now, me, goal and goal.cell and goal or nil)
end

local function base(wp, s, time, power, light, th)
    local at, on = s.at, power > 0.5
    local color = on and th.accent or STEEL
    wp:disc(at.x, at.y, BASE_R * 1.7, { color = alpha(color, (on and 60 or 26) * light), edge = alpha(color, 0) })
    wp:ring(at.x, at.y, BASE_R * light, { width = 4, glow = on and 12 or 5, color = alpha(color, (on and 235 or 120) * light) })
    if Holo.detail >= 2 then
        wp:ring(at.x, at.y, BASE_R * 1.28 * light, { width = 3, color = alpha(on and th.accent2 or color, 170 * light), fraction = 0.22, angle = time * 0.9 })
        wp:ring(at.x, at.y, BASE_R * 1.28 * light, { width = 3, color = alpha(on and th.accent2 or color, 170 * light), fraction = 0.22, angle = time * 0.9 + math.pi })
    end
    if on and Holo.detail >= 2 then
        local wave = time * 0.45 % 1
        wp:ring(at.x, at.y, BASE_R * (1 + 1.1 * wave), { width = 3, color = alpha(color, 150 * (1 - wave) * light) })
    end
end

local function layout(wp, w, h)
    local out = {}
    for _, s in ipairs(Stations.list) do
        if s.at and s.on ~= false then
            local gx, gy, seen = wp:project(s.at.x, s.at.y, s.at.z)
            local tx, ty = wp:project(s.at.x, s.at.y, s.at.z - s.lift)
            local ux = wp:project(s.at.x + UNIT * 0.7, s.at.y - UNIT * 0.7, s.at.z)
            if gx and tx and ux and (seen or tx > 0 and tx < w and ty > 0 and ty < h) then
                local scale = math.clamp(math.abs(ux - gx) / (78 * h / 1080), SCALE_MIN, SCALE_MAX) * math.max(1, h / 1080)
                local pw, ph = PANEL_W * scale, PANEL_H * scale
                out[#out + 1] = {
                    s = s, scale = scale, gx = gx, gy = gy, w = pw, h = ph,
                    x = math.clamp(tx - pw / 2, MARGIN, w - pw - MARGIN), y = math.clamp(ty - ph, MARGIN, h - ph - MARGIN),
                    span = math.abs(ux - gx) * BASE_R / UNIT,
                }
            end
        end
    end
    table.sort(out, function(a, b) return a.y > b.y end)
    for i = 2, #out do
        for j = 1, i - 1 do
            local a, b = out[i], out[j]
            if a.x < b.x + b.w + 8 and b.x < a.x + a.w + 8 and a.y < b.y + b.h + 8 and b.y < a.y + a.h + 8 then a.y = math.max(MARGIN, b.y - a.h - 10) end
        end
    end
    return out
end

local function cone(p, c, color, light, time)
    local x0, x1, y = c.x + 18 * c.scale, c.x + c.w - 18 * c.scale, c.y + c.h
    p:polyline({ { c.gx - c.span, c.gy }, { x0, y }, { x1, y }, { c.gx + c.span, c.gy } }, { fill = alpha(color, 20 * light), color = { 0, 0, 0, 0 }, thickness = 1, closed = true })
    p:line(c.gx - c.span, c.gy, x0, y, { color = alpha(color, 90 * light), thickness = 1 })
    p:line(c.gx + c.span, c.gy, x1, y, { color = alpha(color, 90 * light), thickness = 1 })
    if Holo.detail >= 3 then
        for i = 0, 2 do
            local t = (time * 0.35 + i / 3) % 1
            local fade = math.sin(t * math.pi) * light
            local yy = c.gy + (y - c.gy) * t
            p:line(c.gx - c.span + (x0 - c.gx + c.span) * t, yy, c.gx + c.span + (x1 - c.gx - c.span) * t, yy, { color = alpha(color, 110 * fade), thickness = 1.5 })
        end
    end
end

local function panel(p, c, light, time, hot, going, th)
    local s, k = c.s, c.scale
    local task = s.task ~= nil
    local color = (task or going or hot) and th.accent or STEEL
    local x, w = c.x + c.w / 2 * (1 - light), c.w * light
    local y, h = c.y, c.h
    if task or hot or going then p:glow(x, y, w, h, { color = alpha(color, (hot and 150 or 95) * light), size = 14, rounding = 12 * k }) end
    p:glass(x, y, w, h, { rounding = 12 * k, ink = 0.62 })
    p:rect(x, y, w, h, { gradient = { alpha(color, hot and 70 or 34), alpha(color, 6) }, vertical = true, rounding = 12 * k, border = alpha(color, (task or hot) and 240 or 120), border_width = hot and 2 or 1.2 })
    if light < 0.98 then return end
    if Holo.detail >= 2 then
        local scan = y + h * (time * 0.4 % 1)
        p:line(x + 6 * k, scan, x + w - 6 * k, scan, { color = alpha(BRIGHT, 34), thickness = 1.5 })
    end
    for _, side in ipairs({ x, x + w }) do
        local way = side == x and 1 or -1
        p:line(side, y + 14 * k, side, y + 26 * k, { color = alpha(BRIGHT, 200), thickness = 2.5 })
        p:line(side, y + h - 14 * k, side + 5 * k * way, y + h - 14 * k, { color = alpha(color, 160), thickness = 1.5 })
    end
    local ix, iy, ir = x + 34 * k, y + h / 2, 19 * k
    p:circle(ix, iy, ir, { color = { 8, 12, 20, 210 }, border = alpha(color, 220), border_width = 1.5 })
    if task or going then
        local a = time * (going and 4 or 1.4)
        p:arc(ix, iy, ir + 5 * k, a, a + 1.9, { thickness = 2, color = th.accent2 })
        p:arc(ix, iy, ir + 5 * k, a + math.pi, a + math.pi + 1.9, { thickness = 2, color = th.accent2 })
    end
    p:icon(ix - 10 * k, iy - 10 * k, s.icon, { size = 20 * k, color = color == STEEL and BRIGHT or color })
    local tx, room = x + 64 * k, w - 74 * k
    local value = { size = 21 * k, font = "bold" }
    p:text(tx, y + 8 * k, s.label, { size = 11 * k, font = "semibold", color = alpha(BRIGHT, 170) })
    p:text(tx, y + 21 * k, fit(p, s.value or "", room, value), { size = 21 * k, font = "bold", color = { 255, 255, 255, 255 }, shadow = true })
    local below = going and "On my way, click to stop" or hot and "Click to go there" or s.text or ""
    p:text(tx, y + 49 * k, fit(p, below, room, { size = 12 * k }), { size = 12 * k, color = (going or task) and th.accent or s.good and th.success or alpha(BRIGHT, 190), shadow = true })
end

local function button(c)
    local ui = core.imgui
    ui.set_next_window_pos(c.x, c.y, "always")
    ui.set_next_window_size(c.w, c.h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local clicked, over = false, false
    if ui.begin_window("##holo_" .. c.s.key, WINDOW) then
        clicked = ui.invisible_button("go", c.w, c.h)
        over = ui.is_item_hovered()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return clicked, over
end

local function status(p, wp, player, w, h, time, th)
    local ground = player:get_ground_position() or player:get_world_position()
    if not ground then return end
    local task = Stations.next_task()
    local going = Trip.going and Stations.of[Trip.going.key]
    local color = (task or going) and th.accent or STEEL
    wp:ring(ground.x, ground.y, 44, { width = 3, glow = 7, color = alpha(color, 190) })
    if Holo.detail >= 2 then wp:ring(ground.x, ground.y, 56, { width = 3, color = alpha(th.accent2, 200), fraction = 0.3, angle = -time * 1.2 }) end
    local x, y = wp:project(ground.x, ground.y, ground.z)
    if not x then return end
    local text = Trip.message(core.get_update_time()) or going and "Going to " .. going.label or task and "Next: " .. task.task or nil
    if not text then return end
    local size = 14 * math.max(1, h / 1080)
    local tw = p:measure(text, { size = size, font = "semibold" }) + 30
    local px, py = math.clamp(x - tw / 2, MARGIN, w - tw - MARGIN), y + 46 * h / 1080
    p:glass(px, py, tw, size + 16, { rounding = (size + 16) / 2, ink = 0.6 })
    p:rect(px, py, tw, size + 16, { color = alpha(color, 26), rounding = (size + 16) / 2, border = alpha(color, 170), border_width = 1 })
    p:text(px + tw / 2, py + 7, text, { size = size, font = "semibold", align = "center", color = { 255, 255, 255, 255 }, shadow = true })
end

local function measure(start)
    spent += (os.clock() - start) * 1000
    frames += 1
    if frames < SAMPLE then return end
    local mean = spent / frames
    spent, frames = 0, 0
    if mean > SLOW_MS then Holo.detail = math.max(1, Holo.detail - 1) elseif mean < FAST_MS and Holo.detail < 3 then Holo.detail += 1 end
end

function Holo.draw(clickable)
    local start = os.clock()
    local wp = core.render.world()
    local player = core.object_manager.get_local_player()
    if not wp or not player then return end
    local p = core.render.painter()
    local w, h = p:size()
    local th = core.ui.theme()
    local now = core.get_update_time()
    local time = th.reduce_motion and 0 or now / 1000
    if lane then
        wp:path(lane, { grid = true, width = 9, glow = 12, gradient = { alpha(th.accent, 210), alpha(th.accent2, 210) }, flow = 260, fade_ends = 40 })
    end
    local cards = layout(wp, w, h)
    for i, c in ipairs(cards) do
        c.light = th.reduce_motion and 1 or ease((now - c.s.born - i * STAGGER_MS) / BORN_MS)
        c.going = Trip.going ~= nil and Trip.going.key == c.s.key
        if c.light > 0 then base(wp, c.s, time, (c.s.task or c.going) and 1 or 0, c.light, th) end
    end
    status(p, wp, player, w, h, time, th)
    local over = nil
    for i = #cards, 1, -1 do
        local c = cards[i]
        if c.light > 0 then
            local hot = hovered == c.s.key
            cone(p, c, (c.s.task or hot or c.going) and th.accent or STEEL, c.light, time)
            panel(p, c, c.light, time, hot, c.going, th)
            if clickable and c.light >= 0.98 then
                local clicked, on = button(c)
                if on then over = c.s.key end
                if clicked then Trip.start(c.s.key) end
            end
        end
    end
    hovered = over
    measure(start)
end

return Holo
