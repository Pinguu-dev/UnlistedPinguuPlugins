local GRIDS = {
    { inv = "main", kind = "main", panel = "inventory" },
    { inv = "stash", kind = "stash", panel = "stash" },
    { inv = "vendor", kind = "vendor", panel = "purchase" },
}

local cfg = {
    price_enabled = true,
    price_main = true,
    price_stash = true,
    price_vendor = true,
    price_ground = true,
    show_total = true,
    rename_labels = true,
    rename_min = 0,
    rename_format = 1,
    mid_div = 1.0,
    max_div = 5.0,
    compare_enabled = true,
    compare_markers = true,
    compare_box = true,
    compare_market = true,
    min_gain = 3,
    text_size = 14,
    w_dps = 1.0,
    w_ehp = 0.7,
    w_life = 0.0,
    w_res = 0.3,
}

local COLOR_CHEAP = { 150, 50, 50, 255 }
local COLOR_MID = { 190, 160, 60, 255 }
local COLOR_RICH = { 120, 220, 130, 255 }
local INK = { 31, 20, 12, 220 }

local price_cache = {}
local price_revision = nil
local eval_cache = {}
local eval_pending = {}
local build_note = nil
local stats = { priced = 0, evaluated = 0, upgrades = 0 }

local function save()
    core.storage.set("config", cfg)
end

local function load()
    local data = core.storage.get("config")
    if type(data) ~= "table" then return end
    for k, v in pairs(cfg) do
        local value = data[k]
        if type(value) == type(v) then cfg[k] = value end
    end
end

local function item_key(item)
    if type(item) ~= "table" then return nil end
    return table.concat({ item.id or "?", item.name or "?", item.unique_name or "", item.stack or 1 }, "|")
end

local function eval_key(item)
    if type(item) ~= "table" then return nil end
    if item.address then return tostring(item.address) end
    return table.concat({ item.id or "?", item.name or "?", item.item_id or 0, item.ilvl or 0 }, "|")
end

local function lerp_color(a, b, t)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    return {
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
        a[3] + (b[3] - a[3]) * t,
        a[4] + (b[4] - a[4]) * t,
    }
end

local function color_for_divine(div)
    if div <= cfg.mid_div then
        return lerp_color(COLOR_CHEAP, COLOR_MID, div / math.max(cfg.mid_div, 0.0001))
    end
    if div <= cfg.max_div then
        local span = math.max(cfg.max_div - cfg.mid_div, 0.0001)
        return lerp_color(COLOR_MID, COLOR_RICH, (div - cfg.mid_div) / span)
    end
    return COLOR_RICH
end

local function format_price(chaos, divine)
    if divine and divine >= 1 then
        return string.format("%.2f div", divine)
    end
    if chaos >= 10 then
        return string.format("%.0fc", chaos)
    end
    return string.format("%.1fc", chaos)
end

local budget = 0

local function price_of(item)
    local key = item_key(item)
    if not key then return nil end

    local revision = core.economy.get_price_revision()
    if revision ~= price_revision then
        price_cache = {}
        price_revision = revision
    end

    local hit = price_cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end

    if budget <= 0 then return nil end
    budget = budget - 1

    local p = core.economy.get_price(item)
    if not p or not p.total or p.total <= 0 then
        price_cache[key] = false
        return nil
    end

    local divine_rate = (p.divine and p.divine > 0 and p.chaos and p.chaos > 0) and (p.chaos / p.divine) or nil
    local total_divine = divine_rate and (p.total / divine_rate) or nil
    local entry = {
        chaos = p.total,
        divine = total_divine,
        rate = divine_rate,
        text = format_price(p.total, total_divine),
        color = color_for_divine(total_divine or 0),
    }
    price_cache[key] = entry
    return entry
end

local known_icons = nil

local function icon(name)
    if known_icons == nil then
        known_icons = {}
        local list = core.ui.icons()
        if type(list) == "table" then
            for _, n in ipairs(list) do known_icons[n] = true end
        end
    end
    if known_icons[name] then return name end
    return nil
end

local function weights()
    return { dps = cfg.w_dps, ehp = cfg.w_ehp, life = cfg.w_life, res = cfg.w_res }
end

local build_broken = nil

local function build_usable()
    if build_broken then return false end
    local s, why = core.build.status()
    if s then return true end
    if why and (why:match("^sidecar_failed") or why:match("^pob_missing") or why:match("^sidecar_missing")) then
        build_broken = why
        build_note = why
        return false
    end
    return false
end

local function evaluate(item)
    local key = eval_key(item)
    if not key then return nil end

    local hit = eval_cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end

    if not build_usable() then return nil end
    if budget <= 0 then return nil end
    budget = budget - 1

    local r, why = core.build.evaluate(item, {
        weights = weights(),
        min_gain_pct = cfg.min_gain,
    })
    if not r then
        if why == "pending" then
            eval_pending[key] = true
        else
            eval_cache[key] = false
            if why then build_note = why end
        end
        return nil
    end

    eval_pending[key] = nil
    eval_cache[key] = r
    return r
end

local function score_glyph(r)
    if r.upgrade then return "+", { 90, 220, 110, 255 } end
    if (r.score or 0) > 0 then return "~", { 200, 190, 90, 255 } end
    return "-", { 200, 90, 90, 255 }
end

local function grid_wanted(kind)
    if kind == "main" then return cfg.price_main end
    if kind == "stash" then return cfg.price_stash end
    if kind == "vendor" then return cfg.price_vendor end
    return false
end

local function draw_tag(p, cell, text, color, size)
    local tw, th = p:measure(text, { size = size })
    local bw = tw + 8
    local bh = th + 4
    local x = cell.x + (cell.w - bw) * 0.5
    local y = cell.y + cell.h - bh - 2
    p:rect(x, y, bw, bh, {
        color = INK,
        rounding = 3,
        border = { color[1], color[2], color[3], 140 },
        border_width = 1,
    })
    p:text(x + bw * 0.5, y + 2, text, { size = size, color = color, align = "center" })
end

local function draw_marker(p, cell, glyph, color)
    p:text(cell.x + cell.w - 7, cell.y + 1, glyph, {
        size = cfg.text_size + 6,
        color = color,
        align = "center",
        outline = { 0, 0, 0, 200 },
    })
end

local function diff_lines(r)
    local lines = { { text = r.slot or "?", color = { 235, 235, 235, 255 } } }

    local function add(label, value, suffix)
        if not value or math.abs(value) < 0.01 then return end
        local color = value > 0 and { 90, 220, 110, 255 } or { 220, 100, 100, 255 }
        lines[#lines + 1] = { text = string.format("%s %+.1f%s", label, value, suffix or ""), color = color }
    end

    add("DPS", r.dps_pct, "%")
    add("EHP", r.ehp_pct, "%")
    add("Life", r.life_pct, "%")
    if r.es_delta and math.abs(r.es_delta) >= 1 then add("ES", r.es_delta) end
    if r.res_points and math.abs(r.res_points) >= 1 then add("Res points", r.res_points) end
    add("Score", r.score)
    if r.requirements_ok == false then
        lines[#lines + 1] = { text = "requirements not met", color = { 220, 140, 80, 255 } }
    end
    return lines
end

local function draw_hover_box(p, r)
    local mouse = core.input.get_mouse_position()
    if not mouse then return end
    local mx, my = mouse.x, mouse.y

    local size = cfg.text_size + 2
    local lines = diff_lines(r)
    local pad = 6
    local line_h = size + 3
    local maxw = 0
    for _, l in ipairs(lines) do
        local w = p:measure(l.text, { size = size })
        if w > maxw then maxw = w end
    end

    local bw = maxw + pad * 2
    local bh = #lines * line_h + pad * 2
    local sw, sh = core.render.screen_size()
    local x = mx + 28
    local y = my
    if sw and x + bw > sw then x = mx - bw - 12 end
    if sh and y + bh > sh then y = sh - bh - 4 end

    p:rect(x, y, bw, bh, { color = INK, rounding = 4, border = { 120, 110, 95, 180 }, border_width = 1 })
    local ty = y + pad
    for _, l in ipairs(lines) do
        p:text(x + pad, ty, l.text, { size = size, color = l.color })
        ty = ty + line_h
    end
end

local function draw_grid(p, grid)
    local show_price = cfg.price_enabled and grid_wanted(grid.kind)
    local show_compare = cfg.compare_enabled and cfg.compare_markers
    if not show_price and not show_compare then return end

    local items = core.inventory.get_items(grid.inv)
    if type(items) ~= "table" then return end

    local total_chaos = 0
    local divine_rate = nil

    for _, item in ipairs(items) do
        local rect = core.inventory.get_cell_rect(grid.inv, item.x, item.y)
        if rect then
            local cell = {
                x = rect.x,
                y = rect.y,
                w = (item.w or 1) * rect.w,
                h = (item.h or 1) * rect.h,
            }

            if show_price then
                local price = price_of(item)
                if price then
                    total_chaos = total_chaos + price.chaos
                    if price.rate then divine_rate = price.rate end
                    draw_tag(p, cell, price.text, price.color, cfg.text_size)
                end
            end

            if show_compare then
                local r = evaluate(item)
                if r then
                    local glyph, color = score_glyph(r)
                    draw_marker(p, cell, glyph, color)
                end
            end
        end
    end

    if show_price and cfg.show_total and total_chaos > 0 then
        local anchor = core.inventory.get_cell_rect(grid.inv, 0, 0)
        if anchor then
            local divine = divine_rate and (total_chaos / divine_rate) or nil
            p:text(anchor.x, anchor.y - cfg.text_size - 8, "Value: " .. format_price(total_chaos, divine), {
                size = cfg.text_size + 2,
                color = color_for_divine(divine or 0),
                outline = { 0, 0, 0, 200 },
            })
        end
    end
end

local ground = { by_id = {}, revision = nil }

local function collect_ground()
    if not (cfg.price_enabled and cfg.price_ground) then
        ground.by_id = {}
        return
    end
    local rev = core.economy.get_price_revision()
    if rev ~= ground.revision then
        ground.revision = rev
        ground.by_id = {}
    end
    local area = core.object_manager.get_current_area()
    local list = area and area:get_items()
    if type(list) ~= "table" then return end
    local seen = {}
    for _, e in ipairs(list) do
        local id = e:get_id()
        if id then
            seen[id] = true
            if ground.by_id[id] == nil then
                local entry = false
                local item = e:get_item()
                if item then
                    budget = budget + 1
                    local price = price_of(item)
                    local w = e:get_world_position()
                    if price and w then
                        entry = { x = w.x, y = w.y, z = w.z, text = price.text, color = price.color }
                    end
                end
                ground.by_id[id] = entry
            end
        end
    end
    for id in pairs(ground.by_id) do
        if not seen[id] then ground.by_id[id] = nil end
    end
end

local function draw_ground(p)
    if not (cfg.price_enabled and cfg.price_ground) then return end
    local size = cfg.text_size
    for _, g in pairs(ground.by_id) do
        if g then
            local sx, sy, on_screen = core.render.world_to_screen(g.x, g.y, g.z)
            if on_screen then
                local tw, th = p:measure(g.text, { size = size, font = "semibold" })
                local w, h = tw + 12, th + 4
                local x, y = sx - w * 0.5, sy + 10
                p:rect(x, y, w, h, {
                    color = INK,
                    rounding = h * 0.5,
                    border = { g.color[1], g.color[2], g.color[3], 180 },
                    border_width = 1,
                })
                p:text(sx, y + 2, g.text, { size = size, font = "semibold", color = g.color, align = "center" })
            end
        end
    end
end

function on_render()
    local p = core.render.painter()
    if not p then return end

    budget = 12

    for _, grid in ipairs(GRIDS) do
        if core.game_ui.is_open(grid.panel) then
            draw_grid(p, grid)
        end
    end

    draw_ground(p)

    if cfg.compare_enabled and cfg.compare_box then
        local h = core.game_ui.get_hovered()
        if h and h.item then
            local allowed = h.source ~= "market" or cfg.compare_market
            if allowed then
                budget = budget + 1
                local r = evaluate(h.item)
                if r then draw_hover_box(p, r) end
            end
        end
    end
end

local LABEL_FORMATS = { "Name · price", "[price] Name" }
local RENAME_PER_TICK = 8

local LABEL_TRIES = 30

local labels = { queue = {}, queued = {}, owned = {}, original = {}, tries = {}, revision = nil, scanned = false, note = nil }

local function label_text(name, price)
    if cfg.rename_format == 2 then return "[" .. price.text .. "] " .. name end
    return name .. " · " .. price.text
end

local function restore_labels()
    local area = core.object_manager.get_current_area()
    local list = area and area:get_items()
    if type(list) == "table" then
        for _, e in ipairs(list) do
            local id = e:get_id()
            if id and labels.owned[id] then core.game_ui.set_ground_label_text(e, nil, { queued = true }) end
        end
    end
    labels.owned, labels.original = {}, {}
end

local function queue_label(id)
    if id and not labels.queued[id] then
        labels.queued[id] = true
        labels.queue[#labels.queue + 1] = id
    end
end

local function rescan_labels()
    labels.scanned = true
    local area = core.object_manager.get_current_area()
    local items = area and area:get_items()
    if type(items) ~= "table" then return end
    for _, e in ipairs(items) do queue_label(e:get_id()) end
end

local function rename_one(id, e)
    local item = e and e:get_item()
    if not item then return end
    budget = budget + 1
    local price = price_of(item)
    if not price or price.chaos < cfg.rename_min then
        if labels.owned[id] then
            core.game_ui.set_ground_label_text(e, nil, { queued = true })
            labels.owned[id] = nil
        end
        return
    end
    local name = labels.original[id]
    if not name then
        name = core.game_ui.get_ground_label_text(e)
        if type(name) ~= "string" or name == "" then
            name = item.unique_name or item.name
        end
        if type(name) ~= "string" or name == "" then return "retry" end
        labels.original[id] = name
    end
    local text = label_text(name, price)
    if labels.owned[id] == text then return end
    local ok, why = core.game_ui.set_ground_label_text(e, text, { queued = true })
    if ok then
        labels.owned[id] = text
    elseif type(why) == "string" and why:find("no ground label", 1, true) then
        labels.original[id] = nil
        return "retry"
    elseif why ~= "owned_by_another_script" then
        labels.note = tostring(why)
    end
end

local function process_labels()
    if not (cfg.price_enabled and cfg.rename_labels) then return end
    local rev = core.economy.get_price_revision()
    if rev ~= labels.revision then
        labels.revision = rev
        labels.scanned = false
    end
    if not labels.scanned then rescan_labels() end
    if #labels.queue == 0 then return end
    local area = core.object_manager.get_current_area()
    local list = area and area:get_items()
    if type(list) ~= "table" then return end
    local by_id = {}
    for _, e in ipairs(list) do
        local id = e:get_id()
        if id then by_id[id] = e end
    end
    local n = 0
    local later = {}
    while n < RENAME_PER_TICK and #labels.queue > 0 do
        local id = table.remove(labels.queue, 1)
        labels.queued[id] = nil
        n = n + 1
        if by_id[id] and rename_one(id, by_id[id]) == "retry" then
            local t = (labels.tries[id] or 0) + 1
            labels.tries[id] = t
            if t < LABEL_TRIES then later[#later + 1] = id end
        end
    end
    for _, id in ipairs(later) do queue_label(id) end
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    process_labels()
    collect_ground()

    for key in pairs(eval_pending) do
        eval_pending[key] = nil
    end

    local counts = { priced = 0, evaluated = 0, upgrades = 0 }
    for _, entry in pairs(price_cache) do
        if entry ~= false then counts.priced = counts.priced + 1 end
    end
    for _, r in pairs(eval_cache) do
        if r ~= false then
            counts.evaluated = counts.evaluated + 1
            if r.upgrade then counts.upgrades = counts.upgrades + 1 end
        end
    end
    stats = counts
end

function on_area_change()
    eval_cache = {}
    eval_pending = {}
    ground = { by_id = {}, revision = ground.revision }
    labels = { queue = {}, queued = {}, owned = {}, original = {}, tries = {}, revision = labels.revision, scanned = false, note = nil }
end

function on_entity_added(e)
    if cfg.price_enabled and cfg.rename_labels and e and e:get_kind() == "item" then
        queue_label(e:get_id())
    end
end

function on_inventory_changed()
    eval_cache = {}
end

function on_stash_changed()
    eval_cache = {}
end

function on_workspace()
    local kit = core.ui.kit
    local econ = core.economy.get_status()
    local build, build_why = core.build.status()

    kit.heading("Item Buddy", {
        subtitle = "Price tags and a Path of Building upgrade check over the game",
        icon = icon("coins"),
    })

    kit.grid(4, function(i)
        if i == 1 then
            kit.stat("League", (econ and econ.league) or "unknown")
        elseif i == 2 then
            kit.stat("Prices", (econ and econ.prices) or 0, {
                unit = (econ and econ.divine_chaos) and string.format("%.0f c per div", econ.divine_chaos) or nil,
            })
        elseif i == 3 then
            kit.stat("Path of Building", build_broken and "failed" or (build and build.state) or "off")
        else
            kit.stat("Upgrades", stats.upgrades, { unit = stats.evaluated .. " items checked" })
        end
    end, { min = 200 })

    if not econ or not econ.started then
        kit.space(8)
        kit.callout("warning", "The price service has not fetched yet, so tags stay empty for a moment.")
    elseif build_broken then
        kit.space(8)
        local short = tostring(build_broken):gsub("%s+", " ")
        if #short > 160 then short = short:sub(1, 157) .. "..." end
        kit.callout("error",
            "The upgrade check stays off; price tags are not affected. " .. short,
            { title = "Path of Building unavailable" })
    elseif not build then
        kit.space(8)
        kit.callout("info", "Path of Building: " .. tostring(build_why))
    elseif build_note then
        kit.space(8)
        kit.callout("warning", "Last evaluation problem: " .. tostring(build_note))
    end

    kit.space(8)

    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Price tags", function()
                kit.field("Show price tags", function()
                    local ch, v = kit.toggle("price", cfg.price_enabled)
                    if ch then
                        cfg.price_enabled = v
                        save()
                    end
                end)
                kit.reveal("pricewhere", cfg.price_enabled, function()
                    kit.field("Inventory", function()
                        local ch, v = kit.toggle("pmain", cfg.price_main)
                        if ch then
                            cfg.price_main = v
                            save()
                        end
                    end)
                    kit.field("Stash", function()
                        local ch, v = kit.toggle("pstash", cfg.price_stash)
                        if ch then
                            cfg.price_stash = v
                            save()
                        end
                    end)
                    kit.field("Vendor", function()
                        local ch, v = kit.toggle("pvendor", cfg.price_vendor)
                        if ch then
                            cfg.price_vendor = v
                            save()
                        end
                    end)
                    kit.field("Ground items", function()
                        local ch, v = kit.toggle("pground", cfg.price_ground)
                        if ch then
                            cfg.price_ground = v
                            save()
                        end
                    end, { detail = "Beside the item's name label" })
                    kit.field("Price in the ground label", function()
                        local ch, v = kit.toggle("rename", cfg.rename_labels)
                        if ch then
                            cfg.rename_labels = v
                            if not v then restore_labels() else labels.scanned = false end
                            save()
                        end
                    end, { detail = "Writes the price into the item's own name on the ground" })
                    kit.reveal("renameopts", cfg.rename_labels, function()
                        kit.field("Format", function()
                            local ch, i = kit.segmented("renamefmt", LABEL_FORMATS, cfg.rename_format)
                            if ch then
                                cfg.rename_format = i
                                labels.owned = {}
                                labels.scanned = false
                                save()
                            end
                        end)
                        kit.field("Only from", function()
                            local ch, v = kit.number("renamemin", cfg.rename_min, { min = 0, max = 10000, unit = "c" })
                            if ch then
                                cfg.rename_min = v
                                labels.scanned = false
                                save()
                            end
                        end, { detail = "0 = every priced item", changed = cfg.rename_min ~= 0 })
                        if labels.note then
                            kit.text("Last refusal: " .. labels.note, { muted = true })
                        end
                    end)
                    kit.field("Grid total", function()
                        local ch, v = kit.toggle("ptotal", cfg.show_total)
                        if ch then
                            cfg.show_total = v
                            save()
                        end
                    end)
                end)
            end)

            kit.card("Look", function()
                kit.text("A tag runs from red through yellow to green between these two values.", { muted = true })
                kit.field("Yellow at", function()
                    local ch, v = kit.number("mid", cfg.mid_div, { min = 0.1, max = 50, unit = "div" })
                    if ch then
                        cfg.mid_div = v
                        price_cache = {}
                        save()
                    end
                end, { changed = cfg.mid_div ~= 1.0 })
                kit.field("Green at", function()
                    local ch, v = kit.number("max", cfg.max_div, { min = 0.2, max = 200, unit = "div" })
                    if ch then
                        cfg.max_div = v
                        price_cache = {}
                        save()
                    end
                end, { changed = cfg.max_div ~= 5.0 })
                kit.field("Text size", function()
                    local ch, v = kit.number("size", cfg.text_size, { min = 8, max = 28, unit = "px" })
                    if ch then
                        cfg.text_size = v
                        save()
                    end
                end, { changed = cfg.text_size ~= 14 })
            end)
        else
            kit.card("Upgrade check", function()
                kit.field("Compare against my gear", function()
                    local ch, v = kit.toggle("cmp", cfg.compare_enabled)
                    if ch then
                        cfg.compare_enabled = v
                        save()
                    end
                end, { detail = "Path of Building scores each item in its best slot" })
                kit.reveal("cmpwhere", cfg.compare_enabled, function()
                    kit.field("Corner markers", function()
                        local ch, v = kit.toggle("cmark", cfg.compare_markers)
                        if ch then
                            cfg.compare_markers = v
                            save()
                        end
                    end)
                    kit.field("Hover box", function()
                        local ch, v = kit.toggle("cbox", cfg.compare_box)
                        if ch then
                            cfg.compare_box = v
                            save()
                        end
                    end)
                    kit.field("Market listings", function()
                        local ch, v = kit.toggle("cmarket", cfg.compare_market)
                        if ch then
                            cfg.compare_market = v
                            save()
                        end
                    end, { detail = "Hover a listing in the market window" })
                    kit.field("Upgrade from", function()
                        local ch, v = kit.number("gain", cfg.min_gain, { min = 0, max = 100, unit = "%" })
                        if ch then
                            cfg.min_gain = v
                            eval_cache = {}
                            save()
                        end
                    end, { changed = cfg.min_gain ~= 3 })
                end)
            end)

            kit.card("Score weights", function()
                kit.text("Score = dps% x w + ehp% x w + life% x w + resistance points x w.", { muted = true })
                kit.field("DPS", function()
                    local ch, v = kit.number("wdps", cfg.w_dps, { min = 0, max = 5 })
                    if ch then
                        cfg.w_dps = v
                        eval_cache = {}
                        save()
                    end
                end, { changed = cfg.w_dps ~= 1.0 })
                kit.field("EHP", function()
                    local ch, v = kit.number("wehp", cfg.w_ehp, { min = 0, max = 5 })
                    if ch then
                        cfg.w_ehp = v
                        eval_cache = {}
                        save()
                    end
                end, { changed = cfg.w_ehp ~= 0.7 })
                kit.field("Life", function()
                    local ch, v = kit.number("wlife", cfg.w_life, { min = 0, max = 5 })
                    if ch then
                        cfg.w_life = v
                        eval_cache = {}
                        save()
                    end
                end, { changed = cfg.w_life ~= 0.0 })
                kit.field("Resistances", function()
                    local ch, v = kit.number("wres", cfg.w_res, { min = 0, max = 5 })
                    if ch then
                        cfg.w_res = v
                        eval_cache = {}
                        save()
                    end
                end, { changed = cfg.w_res ~= 0.3 })
            end)
        end
    end)
end

function on_unload()
    restore_labels()
    save()
end

load()
