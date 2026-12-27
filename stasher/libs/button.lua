local Engine = require("engine")

local Button = {}

local COLS, ROWS = 12, 5
local WIDTH, HEIGHT, GAP = 3.9, 0.5, 0.27
local NOTE_MS = 5000
local SHINE_S = 2.6
local GOLD = { 201, 164, 92, 255 }
local BRIGHT = { 255, 226, 158, 255 }
local DIM = { 122, 108, 82, 255 }
local TOP, BOTTOM = { 46, 36, 24, 245 }, { 14, 11, 9, 245 }
local HOT_TOP, HOT_BOTTOM = { 92, 66, 30, 250 }, { 34, 24, 13, 250 }
local STOP = { 214, 92, 72, 255 }
local GOOD = { 150, 205, 120, 255 }
local WINDOW = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_bring_to_front_on_focus = true, no_nav = true,
}

local place = nil
local hovered, held = false, false

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function has_stash()
    if Engine.open or Engine.job then return true end
    local area = core.object_manager.get_current_area()
    return area ~= nil and (area:is_town() == true or area:is_hideout() == true)
end

local on_open = nil
local tool_hot = false

function Button.setup(open)
    on_open = open
end

function Button.update(enabled)
    place = nil
    if not enabled then return end
    local first = core.inventory.get_cell_rect("main", 0, 0)
    if not first or not has_stash() then return end
    local last = core.inventory.get_cell_rect("main", COLS - 1, ROWS - 1)
    if not last then return end
    local cell = (last.x + last.w - first.x) / COLS
    local w, h = math.floor(cell * WIDTH), math.floor(cell * HEIGHT)
    place = {
        x = math.floor((first.x + last.x + last.w - w) / 2), y = math.floor(last.y + last.h + cell * GAP), w = w, h = h,
    }
end

function Button.hide()
    place = nil
end

local function diamond(p, x, y, r, color, fill)
    p:polyline({ { x, y - r }, { x + r, y }, { x, y + r }, { x - r, y } }, { color = color, thickness = 1, closed = true, fill = fill })
end

local function current_note()
    local note = Engine.note
    if note and core.get_update_time() - note.at < NOTE_MS then return note end
    return nil
end

local function face()
    local job = Engine.job
    if job then
        local count = job.total > 0 and "  " .. job.done .. " / " .. job.total or ""
        if hovered then return "STOP" .. count, "x", STOP, true end
        return (job.kind == "sort" and "TIDYING" or job.total > 0 and "STASHING" or "OPENING STASH") .. count, "package", BRIGHT, true
    end
    local note = current_note()
    if note and note.kind == "success" then return "DONE", "check", GOOD, true end
    local n = Engine.to_stash()
    if n == 0 and #Engine.missing > 0 then return "NO TAB SET", "package", DIM, false end
    if n == 0 then return "NOTHING TO STASH", "package", DIM, false end
    return "STASH INVENTORY  " .. n, "package", hovered and BRIGHT or GOLD, true
end

local function draw_note(p, r)
    local note = current_note()
    if not note or note.kind == "success" or Engine.job then return end
    local size = math.max(11, r.h * 0.36)
    local w, h = p:measure(note.text, { size = size })
    local x, y = r.x + (r.w - w) / 2, r.y + r.h + 8
    p:rect(x - 10, y - 5, w + 20, h + 10, { color = { 12, 10, 8, 240 }, rounding = 3, border = alpha(note.kind == "error" and STOP or GOLD, 150), border_width = 1 })
    p:text(x, y, note.text, { size = size, color = BRIGHT })
end

local function draw(p, r)
    local job = Engine.job
    local label, icon, color, live = face()
    local hot = hovered and live
    local x, y, w, h = r.x, r.y, r.w, r.h
    local sink = hot and held and 1 or 0
    if hot or job then p:glow(x, y, w, h, { color = alpha(job and hovered and STOP or GOLD, 90), size = h * 0.45, rounding = 3 }) end
    p:rect(x, y, w, h, { gradient = hot and { HOT_TOP, HOT_BOTTOM } or { TOP, BOTTOM }, vertical = true, rounding = 2 })
    if job and job.total > 0 then
        local fill = (w - 6) * math.min(1, job.done / job.total)
        if fill >= 1 then p:rect(x + 3, y + 3, fill, h - 6, { gradient = { { 110, 74, 24, 230 }, { 196, 146, 58, 230 } }, rounding = 1 }) end
    elseif hot and not core.ui.theme().reduce_motion then
        local band = h * 1.4
        local at = x + 3 + (w - 6 - band * 2) * ((p:time() % SHINE_S) / SHINE_S)
        p:rect(at, y + 3, band, h - 6, { gradient = { alpha(BRIGHT, 0), alpha(BRIGHT, 46) } })
        p:rect(at + band, y + 3, band, h - 6, { gradient = { alpha(BRIGHT, 46), alpha(BRIGHT, 0) } })
    end
    p:rect(x, y, w, h, { rounding = 2, border = alpha(color, live and 230 or 130), border_width = 1 })
    p:rect(x + 3, y + 3, w - 6, h - 6, { rounding = 1, border = alpha(color, hot and 120 or 55), border_width = 1 })
    local r1 = h * 0.2
    diamond(p, x, y + h / 2, r1, color, { 14, 11, 9, 255 })
    diamond(p, x + w, y + h / 2, r1, color, { 14, 11, 9, 255 })
    diamond(p, x, y + h / 2, r1 * 0.4, color, color)
    diamond(p, x + w, y + h / 2, r1 * 0.4, color, color)

    local size, pic = math.max(11, h * 0.42), h * 0.48
    local tw, th = p:measure(label, { size = size, font = "semibold" })
    local left = x + (w - tw - pic - 8) / 2
    p:icon(left, y + (h - pic) / 2 + sink, icon, { size = pic, color = color })
    p:text(left + pic + 8, y + (h - th) / 2 + sink, label, { size = size, font = "semibold", color = color, shadow = true })
    draw_note(p, r)
end

local function draw_tool(p, r, x)
    local h, tone = r.h, tool_hot and BRIGHT or GOLD
    if tool_hot then p:glow(x, r.y, h, h, { color = alpha(GOLD, 90), size = h * 0.45, rounding = 3 }) end
    p:rect(x, r.y, h, h, { gradient = tool_hot and { HOT_TOP, HOT_BOTTOM } or { TOP, BOTTOM }, vertical = true, rounding = 2 })
    p:rect(x, r.y, h, h, { rounding = 2, border = alpha(tone, 230), border_width = 1 })
    p:rect(x + 3, r.y + 3, h - 6, h - 6, { rounding = 1, border = alpha(tone, tool_hot and 120 or 55), border_width = 1 })
    p:icon(x + h * 0.27, r.y + h * 0.27, "layers", { size = h * 0.46, color = tone })
end

local function press_area(id, x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    ui.push_style_var("window_min_size", 1, 1)
    local clicked, hot, active = false, false, false
    if ui.begin_window("##stasher_" .. id, WINDOW) then
        clicked = ui.invisible_button("area", w, h)
        hot, active = ui.is_item_hovered(), ui.is_item_active()
    end
    ui.end_window()
    ui.pop_style_var(3)
    return clicked, hot, active
end

function Button.render()
    local r = place
    if not r then
        hovered, held = false, false
        return false
    end
    local p = core.render.painter()
    if not p then return false end
    draw(p, r)
    local tool_x = r.x + r.w + r.h * 0.45
    draw_tool(p, r, tool_x)
    local clicked, opened
    clicked, hovered, held = press_area("button", r.x, r.y, r.w, r.h)
    opened, tool_hot = press_area("tool", tool_x, r.y, r.h, r.h)
    if opened then on_open() end
    if clicked then Engine.start_stash() end
    return true
end

return Button
