local Engine = require("engine")
local Art = require("art")

local Overlay = {}

local WIDTH, PAD, HEAD, ROW, FOOT, LINE = 400, 14, 44, 46, 54, 22
local ROWS = 7
local NOTE_MS = 12000
local GOLD = { 201, 164, 92, 255 }
local BRIGHT = { 255, 226, 158, 255 }
local TEXT = { 226, 217, 199, 255 }
local MUTED = { 146, 134, 112, 255 }
local INK = { 14, 11, 9, 245 }
local GOOD = { 150, 205, 120, 255 }
local BAD = { 226, 110, 88, 255 }
local TOP, BOTTOM = { 62, 47, 28, 250 }, { 24, 18, 12, 250 }
local HOT_TOP, HOT_BOTTOM = { 116, 84, 36, 250 }, { 46, 32, 16, 250 }
local RARITY = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 214, 128, 66, 255 },
}
local WINDOW = {
    no_title_bar = true, no_resize = true, no_move = true, no_scrollbar = true, no_scroll_with_mouse = true, no_collapse = true,
    no_background = true, no_focus_on_appearing = true, no_nav = true,
}

local cfg, save = nil, nil
local first = 1
local hot = nil
local areas = {}
local dragging = nil

function Overlay.setup(config, on_change)
    cfg, save = config, on_change
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function scale()
    local _, h = core.render.screen_size()
    return math.clamp((h or 1080) / 1250, 0.7, 1.6)
end

local function area(id, x, y, w, h, run)
    areas[#areas + 1] = { id = id, x = x, y = y, w = w, h = h, run = run }
end

local function fit(p, text, width, opts)
    if p:measure(text, opts) <= width then return text end
    local n = utf8.len(text) or 0
    while n > 1 do
        n -= 1
        local cut = text:sub(1, utf8.offset(text, n + 1) - 1) .. "…"
        if p:measure(cut, opts) <= width then return cut end
    end
    return "…"
end

local function button(p, k, id, x, y, w, h, label, run, color)
    color = color or GOLD
    local over = run ~= nil and hot == id
    local ink = run and (over and BRIGHT or color) or alpha(MUTED, 150)
    if over then p:glow(x, y, w, h, { color = alpha(color, 80), size = h * 0.35, rounding = 3 }) end
    p:rect(x, y, w, h, { gradient = over and { HOT_TOP, HOT_BOTTOM } or { TOP, BOTTOM }, vertical = true, rounding = 2, border = alpha(ink, run and 220 or 90), border_width = 1 })
    local opts = { size = 13 * k, font = "semibold" }
    label = fit(p, label, w - 10 * k, opts)
    local _, th = p:measure(label, opts)
    p:text(x + w / 2, y + (h - th) / 2, label, { size = opts.size, font = opts.font, color = ink, align = "center" })
    if run then area(id, x, y, w, h, run) end
end

local function plate(p, k, x, y, w, h)
    p:glow(x, y, w, h, { color = { 0, 0, 0, 170 }, size = 16 * k, rounding = 4 })
    p:rect(x, y, w, h, { color = INK, rounding = 3, border = alpha(GOLD, 200), border_width = 1 })
    p:rect(x + 4, y + 4, w - 8, h - 8, { rounding = 2, border = alpha(GOLD, 45), border_width = 1 })
end

local function head(p, k, x, y, w, right)
    local cy = y + HEAD * k / 2
    p:icon(x + PAD * k, cy - 9 * k, "shopping-cart", { size = 18 * k, color = GOLD })
    p:text(x + (PAD + 26) * k, cy - 10 * k, "MAPPI", { size = 16 * k, font = "bold", color = GOLD })
    p:text(x + w - PAD * k, cy - 8 * k, right, { size = 13 * k, color = MUTED, align = "right" })
    p:line(x + PAD * k, y + HEAD * k, x + w - PAD * k, y + HEAD * k, { color = alpha(GOLD, 90) })
    area("drag", x, y, w, HEAD * k)
end

local function item_row(p, k, x, y, w, l, right, right_color, below, faded)
    local h = ROW * k
    local color = alpha(RARITY[l.item.rarity] or RARITY.normal, faded and 110 or 255)
    local pic = h - 10 * k
    p:rect(x, y + 3 * k, pic, pic, { color = { 24, 20, 15, 255 }, rounding = 2, border = alpha(color, 90), border_width = 1 })
    local path = Art.path(l.item)
    if path then p:image(x + 3, y + 3 * k + 3, path, { width = pic - 6, height = pic - 6, tint = { 255, 255, 255, faded and 110 or 255 } }) end
    local left = x + pic + 10 * k
    local rw = p:measure(right, { size = 13 * k, font = "semibold" })
    p:text(x + w, y + 5 * k, right, { size = 13 * k, font = "semibold", color = right_color, align = "right" })
    local name = { size = 14 * k, font = "semibold" }
    p:text(left, y + 4 * k, fit(p, l.title, x + w - left - rw - 10 * k, name), { size = name.size, font = name.font, color = color })
    p:text(left, y + 23 * k, fit(p, below, x + w - left, { size = 12 * k }), { size = 12 * k, color = MUTED })
end

local function place_of(l)
    if not l.tab then return l.seller end
    return "Tab " .. tostring(l.tab) .. (l.x and ", cell " .. l.x + 1 .. "/" .. l.y + 1 or "") .. "  ·  " .. l.seller
end

local function draw_results(p, k, x, y, w)
    local list = Engine.listings
    first = math.clamp(first, 1, math.max(1, #list - ROWS + 1))
    local shown = math.min(ROWS, #list)
    local h = (HEAD + shown * ROW + FOOT + 12) * k
    plate(p, k, x, y, w, h)
    head(p, k, x, y, w, #list > shown and first .. " to " .. first + shown - 1 .. " of " .. #list or #list .. " results")
    local ry = y + (HEAD + 6) * k
    for i = first, first + shown - 1 do
        local l = list[i]
        local picked = Engine.in_cart(l.id)
        local id = "row" .. i
        if picked or hot == id then
            p:rect(x + 7 * k, ry, w - 14 * k, ROW * k - 2, { color = alpha(GOLD, picked and 44 or 20), rounding = 2, border = alpha(GOLD, picked and 170 or 60), border_width = 1 })
        end
        local below = picked and picked.status == "bought" and "Bought" or l.buyable and place_of(l) or "Cannot be bought"
        item_row(p, k, x + PAD * k, ry, w - 2 * PAD * k, l, l.price and l.price.text or "No price", picked and BRIGHT or TEXT, below, not l.buyable)
        if l.buyable or picked then area(id, x + 7 * k, ry, w - 14 * k, ROW * k - 2, function() Engine.toggle(l) end) end
        ry += ROW * k
    end
    local n = Engine.pending()
    local by, bh = ry + 10 * k, 32 * k
    local bw = (w - 2 * PAD * k - 16 * k) / 4
    local left = x + PAD * k
    button(p, k, "start", left, by, bw * 2, bh, n == 0 and "Pick items above" or (cfg.auto and "Auto-buy " or "Buy ") .. n .. (n == 1 and " item" or " items"), n > 0 and Engine.start or nil)
    button(p, k, "auto", left + bw * 2 + 8 * k, by, bw, bh, cfg.auto and "Auto: on" or "Auto: off", function()
        cfg.auto = not cfg.auto
        save()
    end, cfg.auto and GOOD or MUTED)
    button(p, k, "clear", left + bw * 3 + 16 * k, by, bw, bh, "Clear", #Engine.cart > 0 and Engine.clear or nil, MUTED)
    return h
end

local function check_line(p, k, x, y, ok, text)
    p:icon(x, y + 2 * k, ok and "check" or "circle-alert", { size = 14 * k, color = ok and GOOD or GOLD })
    p:text(x + 22 * k, y, text, { size = 13 * k, color = TEXT })
end

local function draw_run(p, k, x, y, w)
    local run, entry, hit = Engine.run, Engine.run.entry, Engine.match
    local lines = hit and 3 or 0
    local h = (HEAD + (entry and ROW + 6 or 0) + 30 + lines * LINE + FOOT) * k
    plate(p, k, x, y, w, h)
    head(p, k, x, y, w, run.bought .. " bought  ·  " .. Engine.pending() + (entry and 1 or 0) .. " left")
    local left, inner = x + PAD * k, w - 2 * PAD * k
    local ry = y + (HEAD + 6) * k
    if entry then
        item_row(p, k, left, ry, inner, entry, entry.price.text, BRIGHT, place_of(entry), false)
        ry += (ROW + 4) * k
    end
    if hit then
        check_line(p, k, left, ry, true, "Same item, " .. (hit.mods == 1 and "1 mod" or hit.mods .. " mods") .. " identical" .. (hit.runes > 0 and ", runes too" or ""))
        check_line(p, k, left, ry + LINE * k, true, "Price is still " .. entry.price.text)
        check_line(p, k, left, ry + 2 * LINE * k, hit.exact, hit.exact and "Exactly in the listed cell" or "Only one like it, the seller moved it")
        ry += lines * LINE * k
    end
    p:text(left, ry + 4 * k, fit(p, run.text, inner, { size = 13 * k }), { size = 13 * k, color = hit and BRIGHT or MUTED })
    ry += 30 * k
    local bh = 32 * k
    local ready = run.phase == "confirm"
    local bw = (inner - 16 * k) / 4
    if run.auto then
        button(p, k, "skip", left, ry, bw * 2 + 4 * k, bh, "Skip", entry and run.phase ~= "verify" and Engine.skip or nil, MUTED)
        button(p, k, "stop", left + bw * 2 + 12 * k, ry, bw * 2 + 4 * k, bh, "Stop", Engine.stop, BAD)
    else
        button(p, k, "buy", left, ry, bw * 2, bh, ready and "Buy for " .. entry.price.text or "Buy", ready and Engine.confirm or nil)
        button(p, k, "skip", left + bw * 2 + 8 * k, ry, bw, bh, "Skip", entry and run.phase ~= "verify" and Engine.skip or nil, MUTED)
        button(p, k, "stop", left + bw * 3 + 16 * k, ry, bw, bh, "Stop", Engine.stop, BAD)
    end
    return h
end

local function draw_note(p, k, x, y, w, note)
    local size = 13 * k
    local words, lines, line = {}, {}, ""
    for word in note.text:gmatch("%S+") do words[#words + 1] = word end
    for _, word in ipairs(words) do
        local try = line == "" and word or line .. " " .. word
        if line ~= "" and p:measure(try, { size = size }) > w - 2 * PAD * k then
            lines[#lines + 1] = line
            line = word
        else
            line = try
        end
    end
    lines[#lines + 1] = line
    local h = (#lines * 18 + 16) * k
    p:rect(x, y, w, h, { color = INK, rounding = 3, border = alpha(note.kind == "success" and GOOD or note.kind == "error" and BAD or GOLD, 170), border_width = 1 })
    for i, text in ipairs(lines) do p:text(x + PAD * k, y + (8 + (i - 1) * 18) * k, text, { size = size, color = TEXT }) end
    return h
end

local function draw_frame(p, k)
    local row = Engine.found_cell()
    if not row then return end
    local a = core.inventory.get_cell_rect("vendor", row.x, row.y)
    local b = core.inventory.get_cell_rect("vendor", row.x + (row.w or 1) - 1, row.y + (row.h or 1) - 1)
    if not a or not b then return end
    local pulse = core.ui.theme().reduce_motion and 1 or 0.65 + 0.35 * math.sin(p:time() * 4)
    local x, y, w, h = a.x, a.y, b.x + b.w - a.x, b.y + b.h - a.y
    p:glow(x, y, w, h, { color = alpha(GOLD, math.floor(170 * pulse)), size = 12 * k, rounding = 3 })
    p:rect(x - 1, y - 1, w + 2, h + 2, { rounding = 3, border = alpha(BRIGHT, math.floor(255 * pulse)), border_width = math.max(2, math.floor(2 * k)) })
end

local function interact(x, y, w, h)
    local ui = core.imgui
    ui.set_next_window_pos(x, y, "always")
    ui.set_next_window_size(w, h, "always")
    ui.push_style_var("window_padding", 0, 0)
    ui.push_style_var("window_border_size", 0)
    local clicked, over = nil, nil
    if ui.begin_window("##mappi_panel", WINDOW) then
        for _, a in ipairs(areas) do
            ui.set_cursor_screen_pos(a.x, a.y)
            local hit = ui.invisible_button(a.id, a.w, a.h)
            if ui.is_item_hovered() then over = a.id end
            if a.id == "drag" then
                if ui.is_item_active() then
                    dragging = dragging or { x = x, y = y }
                    local dx, dy = ui.get_mouse_drag_delta("left")
                    cfg.pos = { x = dragging.x + dx, y = dragging.y + dy }
                elseif dragging then
                    dragging = nil
                    save()
                end
            elseif hit then
                clicked = a.run
            end
        end
        if ui.is_window_hovered() then
            local wheel = ui.get_mouse_wheel()
            if wheel ~= 0 then first -= wheel > 0 and 1 or -1 end
        end
    end
    ui.end_window()
    ui.pop_style_var(2)
    hot = over
    if clicked then clicked() end
end

function Overlay.render()
    areas = {}
    local note = Engine.note
    local fresh = note and core.get_update_time() - note.at < NOTE_MS and note or nil
    local results = cfg.panel and Engine.market_open and not Engine.run
    if results then Engine.want_listings() end
    results = results and #Engine.listings > 0
    if not Engine.run and not results and not fresh then
        hot = nil
        return
    end
    local p = core.render.painter()
    if not p then return end
    if core.render.set_depth then core.render.set_depth("top") end
    local k = scale()
    local sw, sh = core.render.screen_size()
    local w = WIDTH * k
    local pos = cfg.pos or { x = (sw or 1920) - w - 24 * k, y = (sh or 1080) * 0.2 }
    local x = math.floor(math.clamp(pos.x, 0, math.max(0, (sw or 1920) - w)))
    local y = math.floor(math.clamp(pos.y, 0, math.max(0, (sh or 1080) - 120 * k)))
    local h = 0
    if Engine.run then
        draw_frame(p, k)
        h = draw_run(p, k, x, y, w)
    elseif results then
        h = draw_results(p, k, x, y, w)
    end
    if fresh and not Engine.run then draw_note(p, k, x, y + h + (h > 0 and 8 * k or 0), w, fresh) end
    if h > 0 then interact(x, y, w, h) end
end

return Overlay
