local Surface = { mx = -1, my = -1, wheel = 0, over = false }

local PANE = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_bring_to_front_on_focus = true, no_nav = true,
}
local FIELD = table.clone(PANE)
FIELD.no_bring_to_front_on_focus = nil
local HIDDEN = { "text", "text_disabled", "frame_bg", "frame_bg_hovered", "frame_bg_active", "input_text_cursor", "text_selected_bg", "border" }
local CLEAR = { 0, 0, 0, 0 }
local HOLD_MS, EVERY_MS = 380, 60

local clicked, right, down = false, false, false
local pop, inside = nil, false
local held_since, held_x, held_y, fired = nil, 0, 0, 0

function Surface.pane(id, x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local press, over, active = false, false, false
    if ui.begin_window("##atlasexplorer_" .. id, PANE) then
        press = ui.invisible_button("area", w, h)
        over, active = ui.is_item_hovered(), ui.is_item_active()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return press, over, active
end

function Surface.field(id, x, y, w, h, size, value)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    ui.push_style_var("frame_padding", 0, (h - size) / 2)
    ui.push_style_var("frame_border_size", 0)
    for _, name in ipairs(HIDDEN) do ui.push_style_color(name, CLEAR) end
    ui.push_font_size(size)
    local text, active, over = value, false, false
    if ui.begin_window("##atlasexplorer_" .. id, FIELD) then
        ui.set_next_item_width(w)
        local changed, typed = ui.input_text("##text", value, { auto_select_all = true })
        if changed then text = typed end
        active, over = ui.is_item_active(), ui.is_item_hovered()
    end
    ui.end_window()
    ui.pop_font_size()
    ui.pop_style_color(#HIDDEN)
    ui.pop_style_var(5)
    return text, active, over
end

function Surface.covered()
    return pop ~= nil
end

function Surface.begin(x, y, w, h, now)
    local ui = core.imgui
    clicked, Surface.over, down = Surface.pane("main", x, y, w, h)
    Surface.mx, Surface.my = ui.get_mouse_pos()
    right = Surface.over and ui.is_mouse_clicked("right")
    Surface.wheel = Surface.over and (ui.get_mouse_wheel()) or 0
    if down and not held_since then
        held_since, held_x, held_y, fired = now, Surface.mx, Surface.my, now
    elseif not down then
        if clicked and held_since and fired > held_since then clicked = false end
        held_since = nil
    end
    Surface.down = down
    inside = false
end

function Surface.popup(rect)
    pop = rect
end

function Surface.layer(on)
    inside = on
end

local function within(x, y, w, h)
    return Surface.mx >= x and Surface.mx < x + w and Surface.my >= y and Surface.my < y + h
end

function Surface.hit(x, y, w, h)
    if not Surface.over and not clicked then return false, false, false end
    if not within(x, y, w, h) then return false, false, false end
    if pop and not inside then return false, false, false end
    return true, clicked, right
end

function Surface.away(x, y, w, h)
    return clicked and not within(x, y, w, h)
end

function Surface.repeats(x, y, w, h, now)
    if not held_since or now - held_since < HOLD_MS or now - fired < EVERY_MS then return false end
    if held_x < x or held_x >= x + w or held_y < y or held_y >= y + h or not within(x, y, w, h) then return false end
    fired = now
    return true
end

function Surface.scroll(x, y, w, h)
    if Surface.wheel == 0 or pop and not inside or not within(x, y, w, h) then return 0 end
    return Surface.wheel
end

function Surface.eat()
    clicked = false
end

function Surface.reset()
    clicked, right, down, pop, inside, held_since = false, false, false, nil, false, nil
    Surface.over, Surface.wheel = false, 0
end

return Surface
