local GRIDS = {
    { inv = "main", kind = "main", panel = "inventory", pitch = true },
    { inv = "stash", kind = "stash", panel = "stash", pitch = false },
    { inv = "vendor", kind = "vendor", panel = "purchase", pitch = true },
    { inv = "favours", kind = "ritual", panel = "favours", pitch = false },
}

local DEFAULTS = {
    price_enabled = true,
    price_main = true,
    price_stash = true,
    price_vendor = true,
    price_ritual = true,
    price_ground = true,
    show_total = true,
    hide_below_ex = 0,
    rename_labels = true,
    rename_min_ex = 0,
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

local cfg = {}
for k, v in pairs(DEFAULTS) do cfg[k] = v end

local TIER_LOW = { 168, 160, 148, 255 }
local TIER_MID = { 226, 186, 98, 255 }
local TIER_HIGH = { 255, 136, 58, 255 }
local PLATE_TOP = { 34, 26, 20, 235 }
local PLATE_BOTTOM = { 14, 10, 8, 235 }
local SHADE = { 10, 8, 6, 230 }
local TEXT = { 236, 230, 218, 255 }
local MUTED = { 160, 150, 136, 255 }
local GOOD = { 110, 214, 124, 255 }
local SIDE = { 226, 186, 98, 255 }
local BAD = { 222, 98, 86, 255 }
local LOCKED = { 150, 140, 128, 255 }

local TICK_BUDGET = 0.003
local MEASURE_BUDGET = 0.0015
local OPENING_MS, PROBE_MS, MISS_MS = 1000, 250, 1000
local LIST_READ_MS, PAGE_MS, REST = 250, 300, 3
local SETTLED_MS = 500
local READ_MS = { main = 2000, stash = 5000, vendor = 500 }
local LABEL_FORMATS = { "Name · price", "[price] Name" }
local RENAME_PER_TICK = 8
local LABEL_TRIES = 30

local rates = { ex = nil, div = nil }
local price_cache = {}
local price_revision = nil
local eval_cache = {}
local build_note = nil
local build_broken = nil
local stats = { priced = 0, evaluated = 0, upgrades = 0 }
local view = { grids = {}, hover = nil }
local deadline = 0
local evals_left = 0
local page_tab = 1

local function has_time()
    return os.clock() < deadline
end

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

local function rgba(c, a)
    return { c[1], c[2], c[3], a or c[4] }
end

local function lerp_color(a, b, t)
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    return {
        a[1] + (b[1] - a[1]) * t,
        a[2] + (b[2] - a[2]) * t,
        a[3] + (b[3] - a[3]) * t,
        255,
    }
end

local function tier_color(div)
    div = div or 0
    if div <= cfg.mid_div then
        return lerp_color(TIER_LOW, TIER_MID, div / math.max(cfg.mid_div, 0.0001))
    end
    if div <= cfg.max_div then
        return lerp_color(TIER_MID, TIER_HIGH, (div - cfg.mid_div) / math.max(cfg.max_div - cfg.mid_div, 0.0001))
    end
    return rgba(TIER_HIGH)
end

local function refresh_rates()
    local s = core.economy.get_status()
    if type(s) ~= "table" then return end
    rates.ex = (s.exalted_chaos and s.exalted_chaos > 0) and s.exalted_chaos or nil
    rates.div = (s.divine_chaos and s.divine_chaos > 0) and s.divine_chaos or nil
end

local function money(chaos)
    local div = rates.div and chaos / rates.div or nil
    if div and div >= 1 then
        if div >= 10 then return string.format("%.0f div", div) end
        return string.format("%.1f div", div)
    end
    local ex = rates.ex and chaos / rates.ex or nil
    if ex then
        if ex >= 10 then return string.format("%.0f ex", ex) end
        if ex >= 1 then return string.format("%.1f ex", ex) end
        return string.format("%.2f ex", ex)
    end
    if chaos >= 10 then return string.format("%.0fc", chaos) end
    return string.format("%.1fc", chaos)
end

local function make_tag(chaos)
    local div = rates.div and chaos / rates.div or 0
    return {
        chaos = chaos,
        ex = rates.ex and chaos / rates.ex or nil,
        div = div,
        text = money(chaos),
        color = tier_color(div),
        hot = div >= cfg.max_div,
    }
end

local function check_revision()
    local revision = core.economy.get_price_revision()
    if revision ~= price_revision then
        price_revision = revision
        price_cache = {}
        refresh_rates()
        return true
    end
    return false
end

local function price_of(item)
    local key = item_key(item)
    if not key then return nil end
    local hit = price_cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end
    if not has_time() then return nil end
    local p = core.economy.get_price(item)
    if not p or not p.total or p.total <= 0 then
        price_cache[key] = false
        return nil
    end
    local entry = make_tag(p.total)
    price_cache[key] = entry
    return entry
end

local function tag_visible(tag)
    if not tag then return false end
    if cfg.hide_below_ex <= 0 or not tag.ex then return true end
    return tag.ex >= cfg.hide_below_ex
end

local function build_usable()
    if build_broken then return false end
    local s, why = core.build.status()
    if s then return true end
    if why and (why:match("^sidecar_failed") or why:match("^pob_missing") or why:match("^sidecar_missing")) then
        build_broken = why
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
    if evals_left <= 0 or not build_usable() then return nil, "waiting" end
    evals_left = evals_left - 1
    local r, why = core.build.evaluate(item, {
        weights = { dps = cfg.w_dps, ehp = cfg.w_ehp, life = cfg.w_life, res = cfg.w_res },
        min_gain_pct = cfg.min_gain,
    })
    if not r then
        if why == "pending" then return nil, "pending" end
        eval_cache[key] = false
        if why and not tostring(why):match("^item:") then build_note = why end
        return nil, why
    end
    eval_cache[key] = r
    return r
end

local function verdict(r)
    if r.requirements_ok == false then return "lock", LOCKED, "Can't wear" end
    if r.upgrade then return "chevron-up", GOOD, "Upgrade" end
    if (r.score or 0) > 0 then return "minus", SIDE, "Sidegrade" end
    return "chevron-down", BAD, "Downgrade"
end

local function grid_wanted(kind)
    if kind == "main" then return cfg.price_main end
    if kind == "stash" then return cfg.price_stash end
    if kind == "vendor" then return cfg.price_vendor end
    if kind == "ritual" then return cfg.price_ritual end
    return false
end

local stash_path = nil
local stash_search_at = -math.huge

local function stash_panel_rect()
    if stash_path then
        local e = core.game_ui.get_element(stash_path)
        if e and e.name == "stash_control" and e.on_screen and e.rect then return e.rect end
        stash_path = nil
    end
    local now = core.get_update_time()
    if now - stash_search_at < 2000 then return nil end
    stash_search_at = now
    local root = core.game_ui.get_element({}, { children = true })
    if not (root and root.children) then return nil end
    for _, c in ipairs(root.children) do
        if c.on_screen and c.child_count > 0 and c.rect and c.rect.w < 1400 then
            local path = { c.index, 3, 1 }
            local e = core.game_ui.get_element(path)
            if e and e.name == "stash_control" and e.on_screen and e.rect then
                stash_path = path
                return e.rect
            end
        end
    end
    return nil
end

local CARD_TABS = { unique = true }
local card = { key = nil, off = nil }

local function find_card(cell)
    if not stash_path then return nil end
    local cx, cy = cell.x + cell.w * 0.5, cell.y + cell.h * 0.5
    local limit = cell.w * cell.h * 30
    local best = nil
    local function walk(path, depth)
        local e = core.game_ui.get_element(path, { children = true })
        if not (e and e.children) then return end
        for _, c in ipairs(e.children) do
            local r = c.rect
            if c.on_screen and r and cx >= r.x and cx <= r.x + r.w and cy >= r.y and cy <= r.y + r.h then
                if r.w > cell.w * 1.5 and r.w * r.h < limit then best = r end
                if depth < 16 and c.child_count > 0 then
                    local p = { table.unpack(path) }
                    p[#p + 1] = c.index
                    walk(p, depth + 1)
                end
            end
        end
    end
    walk(stash_path, 0)
    if not best then return false end
    return { dx = best.x - cell.x, dy = best.y - cell.y, w = best.w, h = best.h }
end

local function card_offset(items)
    local tabs = core.stash.get_tabs()
    local tab = nil
    if type(tabs) == "table" then
        for _, t in ipairs(tabs) do
            if t.selected then tab = t break end
        end
    end
    if not tab or not CARD_TABS[tab.type] then
        card.key, card.off = nil, nil
        return nil
    end
    local key = tostring(tab.name) .. "|" .. tostring(tab.type)
    if card.key == key then return card.off or nil end
    for _, item in ipairs(items) do
        if item.shown ~= false then
            local cell = core.inventory.get_cell_rect("stash", item.x, item.y)
            if cell then
                card.key = key
                card.off = find_card(cell)
                return card.off or nil
            end
        end
    end
    return nil
end

local PAGED_LAYOUTS = { breach = true, map = true }
local page_path = nil

local function near_int(v)
    local n = math.floor(v + 0.5)
    return math.abs(v - n) < 0.08, n
end

local function read_page(e)
    local r = e.rect
    local kids = e.children
    if not r or not kids or #kids == 0 then return nil end
    local cw, ch = math.huge, math.huge
    for _, c in ipairs(kids) do
        if not c.rect or c.rect.w < 8 or c.rect.h < 8 then return nil end
        cw, ch = math.min(cw, c.rect.w), math.min(ch, c.rect.h)
    end
    local fits_w, cols = near_int(r.w / cw)
    local fits_h, rows = near_int(r.h / ch)
    if not fits_w or not fits_h or cols < 6 or rows < 4 then return nil end
    local cells = {}
    for i, c in ipairs(kids) do
        local fits_x, x = near_int((c.rect.x - r.x) / cw)
        local fits_y, y = near_int((c.rect.y - r.y) / ch)
        if not fits_x or not fits_y then return nil end
        cells[i] = x .. "," .. y
    end
    return { x = r.x, y = r.y, w = cw, h = ch, cells = cells }
end

local function find_page()
    if page_path then
        local e = core.game_ui.get_element(page_path, { children = true })
        local page = e and e.on_screen and read_page(e)
        if page then return page, true end
        page_path = nil
    end
    if not stash_path then return nil, false end
    local paged = false
    local function walk(path, depth)
        local e = core.game_ui.get_element(path, { children = true })
        if not (e and e.children) then return nil end
        if depth > 5 and e.name == "pages_container" then paged = true end
        local page = read_page(e)
        if page then
            page_path = path
            return page
        end
        if depth >= 14 then return nil end
        for _, c in ipairs(e.children) do
            if c.on_screen and c.child_count > 0 and c.rect and c.rect.w > 300 and c.rect.h > 200 then
                local sub = { table.unpack(path) }
                sub[#sub + 1] = c.index
                local found = walk(sub, depth + 1)
                if found then return found end
            end
        end
        return nil
    end
    local page = walk(stash_path, 0)
    return page, paged or page ~= nil
end

local function page_items(items, tab)
    if not tab or not PAGED_LAYOUTS[tab.layout] then
        page_path = nil
        return items, nil
    end
    local page, paged = find_page()
    if not page then
        if paged then return {}, nil end
        local main = nil
        for _, r in ipairs(core.stash.get_tab_state() or {}) do
            if r.shown and not r.hidden then main = r.inventory_id end
        end
        local out = {}
        for _, item in ipairs(items) do
            if item.inventory_id == main then out[#out + 1] = item end
        end
        return out, nil
    end
    local wanted, count = {}, #page.cells
    for i, key in ipairs(page.cells) do wanted[key] = i end
    local groups = {}
    for _, item in ipairs(items) do
        local id = item.inventory_id or 0
        local g = groups[id]
        if not g then
            g = { items = {}, hits = 0, order = 0 }
            groups[id] = g
        end
        g.items[#g.items + 1] = item
        local at = wanted[item.x .. "," .. item.y]
        if at then g.hits = g.hits + 1 end
        if at == #g.items then g.order = g.order + 1 end
    end
    local best = nil
    for _, g in pairs(groups) do
        if #g.items == count and g.hits == count and (not best or g.order > best.order) then best = g end
    end
    return best and best.items or {}, page
end

local FAVOUR_COLS, FAVOUR_ROWS = 12, 10
local FAVOUR_READS = 400
local favour = { path = nil, search_at = -math.huge, logged = false }

local function favour_page(e, items)
    local r = e.rect
    if not r or not e.children or r.h < 200 then return nil end
    local cw, ch = r.w / FAVOUR_COLS, r.h / FAVOUR_ROWS
    if math.abs(cw - ch) > ch * 0.03 then return nil end
    local slack = cw * 0.25
    local hits = 0
    for _, item in ipairs(items) do
        local x, y = r.x + item.x * cw, r.y + item.y * ch
        local w, h = (item.w or 1) * cw, (item.h or 1) * ch
        for _, c in ipairs(e.children) do
            local k = c.rect
            if c.on_screen and k and math.abs(k.x - x) < slack and math.abs(k.y - y) < slack
                and math.abs(k.w - w) < slack and math.abs(k.h - h) < slack then
                hits = hits + 1
                break
            end
        end
    end
    return { x = r.x, y = r.y, w = cw, h = ch }, hits
end

local function find_favour_page(items)
    if favour.path then
        local e = core.game_ui.get_element(favour.path, { children = true })
        if e and e.on_screen then
            local page, hits = favour_page(e, items)
            if page and hits > 0 then return page end
        end
        favour.path = nil
    end
    local now = core.get_update_time()
    if now - favour.search_at < 1000 then return nil end
    favour.search_at = now
    local queue, head, reads = { {} }, 1, 0
    local best, best_hits, best_path, shapes = nil, 0, nil, 0
    while queue[head] and reads < FAVOUR_READS do
        local path = queue[head]
        head = head + 1
        reads = reads + 1
        local e = core.game_ui.get_element(path, { children = true })
        if e and e.children then
            local page, hits = favour_page(e, items)
            if page then
                shapes = shapes + 1
                if hits > best_hits then best, best_hits, best_path = page, hits, path end
                if hits == #items then break end
            end
            for _, c in ipairs(e.children) do
                if c.on_screen and c.child_count > 0 and c.rect and c.rect.w >= 200 and c.rect.h >= 200 then
                    local sub = { table.unpack(path) }
                    sub[#sub + 1] = c.index
                    queue[#queue + 1] = sub
                end
            end
        end
    end
    favour.path = best_path
    if not favour.logged then
        favour.logged = true
        core.log(string.format("Item Buddy: favours grid %s, %d of %d items matched, %d grid shapes, %d elements read",
            best and table.concat(best_path, "/") or "not found", best_hits, #items, shapes, reads))
    end
    return best
end

local function favour_items()
    local f = core.league.ritual.get_favours()
    if not f then return nil end
    local items = {}
    for _, o in ipairs(f.offers) do
        if o.item and o.item.x and o.item.y then items[#items + 1] = o.item end
    end
    if #items == 0 then return nil end
    local page = find_favour_page(items)
    if not page then return nil end
    return items, page
end

local reads = {}

local pages = { at = -math.huge, key = nil, page = "" }

local function shown_tab(now)
    local parts, tab = {}, nil
    for _, s in ipairs(core.stash.get_tab_state() or {}) do
        if s.shown then
            parts[#parts + 1] = tostring(s.record) .. ":" .. tostring(s.inventory_id) .. ":" .. tostring(s.loaded)
            if not s.hidden then tab = s end
        end
    end
    local key = table.concat(parts, "|")
    if tab and tab.layout ~= "grid" and tab.layout ~= "list" then
        if pages.key ~= key or now - pages.at > PAGE_MS then
            local t = core.inventory.get_stash_tab()
            pages = { at = now, key = key, page = t and table.concat({ tostring(t.page), tostring(t.page_key), tostring(t.tier), tostring(t.label) }, "|") or "" }
        end
        key = key .. "|" .. pages.page
    end
    return tab, key
end

local function read_items(grid, key, now)
    local r = reads[grid.inv]
    if r and r.key == key and not r.dirty and now - r.at < READ_MS[grid.kind] then return r end
    if r and r.key == key and r.scrolled and now - r.at < LIST_READ_MS then return r end
    local items = core.inventory.get_items(grid.inv)
    if type(items) ~= "table" then
        reads[grid.inv] = nil
        return nil
    end
    r = { key = key, items = items, at = now, fresh = true, opened = r and r.key == key and r.opened or now, extent = r and r.key == key and r.extent or nil }
    reads[grid.inv] = r
    return r
end

local function collect_grid(grid)
    local show_price = cfg.price_enabled and grid_wanted(grid.kind)
    local show_marks = cfg.compare_enabled and cfg.compare_markers
    if not (show_price or show_marks) or not core.game_ui.is_open(grid.panel) then
        view.grids[grid.inv] = nil
        reads[grid.inv] = nil
        return
    end
    local now = core.get_update_time()
    local anchor, card, page = nil, nil, nil
    local items, tab, read
    local key = grid.inv
    if grid.kind == "ritual" then
        items, page = favour_items()
    else
        if grid.kind == "stash" then
            tab, key = shown_tab(now)
        end
        read = read_items(grid, key, now)
        items = read and read.items
    end
    if type(items) ~= "table" then
        view.grids[grid.inv] = nil
        return
    end
    if read and not read.fresh and view.grids[grid.inv] and read.built == price_revision and read.settled and now - read.opened > OPENING_MS and now - read.built_at < SETTLED_MS then return end
    if grid.kind == "stash" then
        local r = stash_panel_rect()
        if r then anchor = { x = r.x + r.w, y = r.y + r.h } end
        items, page = page_items(items, tab)
        card = card_offset(items)
    end
    local settled = true
    local rows = {}
    local total = 0
    for _, item in ipairs(items) do
        if item.shown ~= false then
            local row = { x = item.x, y = item.y, w = item.w or 1, h = item.h or 1 }
            if show_price then
                local tag = price_of(item)
                if tag then
                    total = total + tag.chaos
                    if tag_visible(tag) then row.tag = tag end
                elseif price_cache[item_key(item)] == nil then
                    settled = false
                end
            end
            if show_marks then
                local r, why = evaluate(item)
                if r then
                    local glyph, color = verdict(r)
                    row.mark = { icon = glyph, color = color }
                elseif why == "pending" or why == "waiting" and not build_broken then
                    settled = false
                end
            end
            if row.tag or row.mark then rows[#rows + 1] = row end
        end
    end
    local total_tag = (show_price and cfg.show_total and total > 0 and grid.kind ~= "ritual") and make_tag(total) or nil
    local last_row, last_col = 0, 0
    if read then read.settled, read.built, read.built_at, read.fresh = settled, price_revision, now, nil end
    if total_tag and not anchor and read and read.extent then
        last_row, last_col = read.extent[1], read.extent[2]
    elseif total_tag and not anchor then
        for y = 1, 30 do
            if not core.inventory.get_cell_rect(grid.inv, 0, y) then break end
            last_row = y
        end
        for x = 1, 30 do
            if not core.inventory.get_cell_rect(grid.inv, x, last_row) then break end
            last_col = x
        end
        if read and last_row > 0 then read.extent = { last_row, last_col } end
    end
    view.grids[grid.inv] = {
        key = key,
        plain = grid.pitch or (tab ~= nil and tab.layout == "grid"),
        list = tab ~= nil and tab.layout == "list",
        rows = rows,
        total = total_tag,
        last_row = last_row,
        last_col = last_col,
        anchor = anchor,
        card = card,
        page = page,
    }
end

local function diff_rows(r)
    local rows = {}
    local function add(label, value, fmt)
        if not value or math.abs(value) < 0.05 then return end
        rows[#rows + 1] = { label = label, value = string.format(fmt, value), color = value > 0 and GOOD or BAD }
    end
    add("DPS", r.dps_pct, "%+.1f%%")
    add("Effective HP", r.ehp_pct, "%+.1f%%")
    add("Life", r.life_pct, "%+.1f%%")
    if r.es_delta and math.abs(r.es_delta) >= 1 then add("Energy shield", r.es_delta, "%+.0f") end
    if r.res_points and math.abs(r.res_points) >= 1 then add("Resistances", r.res_points, "%+.0f") end
    return rows
end

local function collect_hover()
    view.hover = nil
    if not cfg.compare_enabled or not cfg.compare_box then return end
    local h = core.game_ui.get_hovered()
    if not (h and h.item) then return end
    if h.source == "market" and not cfg.compare_market then return end
    if h.source == "equipment" then return end
    local r, why = evaluate(h.item)
    local tag = cfg.price_enabled and price_of(h.item) or nil
    if r then
        local icon, color, word = verdict(r)
        view.hover = {
            slot = r.slot or "Item",
            icon = icon,
            color = color,
            word = word,
            score = r.score or 0,
            rows = diff_rows(r),
            tag = tag,
        }
    elseif why == "pending" or why == "waiting" then
        view.hover = { pending = true, tag = tag }
    end
end

local ground = { by_id = {} }

local function collect_ground()
    if not (cfg.price_enabled and cfg.price_ground) then
        ground.by_id = {}
        return
    end
    local area = core.object_manager.get_current_area()
    local list = area and area:get_items()
    if type(list) ~= "table" then return end
    local seen = {}
    for _, e in ipairs(list) do
        local id = e:get_id()
        if id then
            seen[id] = true
            if ground.by_id[id] == nil and has_time() then
                local entry = false
                local item = e:get_item()
                if item then
                    local tag = price_of(item)
                    local w = e:get_world_position()
                    if tag and w then
                        entry = { x = w.x, y = w.y, z = w.z, tag = tag }
                    elseif not tag and price_cache[item_key(item)] == nil then
                        entry = nil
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

local function measure(p, tag, size)
    if tag.msize ~= size then
        tag.mw, tag.mh = p:measure(tag.text, { size = size, font = "semibold" })
        tag.msize = size
    end
    return tag.mw, tag.mh
end

local function draw_plate(p, x, y, w, h, color, hot, rounding)
    if hot then p:glow(x, y, w, h, { color = rgba(color, 120), size = 7, rounding = rounding }) end
    p:rect(x, y, w, h, {
        gradient = { PLATE_TOP, PLATE_BOTTOM },
        vertical = true,
        rounding = rounding,
        border = rgba(color, hot and 230 or 140),
        border_width = 1,
    })
end

local function draw_tag(p, x, y, w, h, tag, size)
    local tw, th = measure(p, tag, size)
    if tw + 8 > w - 2 then
        size = math.max(9, math.floor(size * (w - 2) / (tw + 8)))
        tw, th = p:measure(tag.text, { size = size, font = "semibold" })
    end
    local bw, bh = tw + 8, th + 2
    local bx = x + (w - bw) * 0.5
    local by = y + h - bh - 2
    draw_plate(p, bx, by, bw, bh, tag.color, tag.hot, 3)
    p:text(bx + bw * 0.5, by + 1, tag.text, { size = size, font = "semibold", color = tag.color, align = "center" })
end

local function draw_marker(p, x, y, w, mark, size)
    local r = math.max(6, math.floor(size * 0.55 + 0.5))
    local cx, cy = x + w - r - 2, y + r + 2
    p:circle(cx, cy, r, { color = SHADE, border = rgba(mark.color, 210), border_width = 1 })
    local s = r * 1.5
    p:icon(cx, cy - s * 0.5, mark.icon, { size = s, color = mark.color, align = "center" })
end

local function draw_total(p, x, y, tag, size, right)
    local label = "Total"
    local lw = p:measure(label, { size = size, font = "medium" })
    local tw, th = measure(p, tag, size + 1)
    local icon_s = size + 1
    local pad = 8
    local w = pad + icon_s + 6 + lw + 6 + tw + pad
    local h = th + 8
    if right then x = x - w end
    local by = y + 6
    draw_plate(p, x, by, w, h, tag.color, tag.hot, 6)
    p:icon(x + pad, by + (h - icon_s) * 0.5, "coins", { size = icon_s, color = tag.color })
    p:text(x + pad + icon_s + 6, by + (h - th) * 0.5 + 1, label, { size = size, font = "medium", color = MUTED })
    p:text(x + w - pad, by + 4, tag.text, { size = size + 1, font = "semibold", color = tag.color, align = "right" })
end

local boards = {}
local measure_until, rest_until = 0, 0

local function measure_cell(inv, x, y)
    local from = os.clock()
    local r = core.inventory.get_cell_rect(inv, x, y)
    local took = os.clock() - from
    if took > MEASURE_BUDGET then rest_until = from + took * (1 + REST) end
    return r
end

local function anchor_of(grid, g, b)
    if g.list then
        local row = b.row
        local r = row and measure_cell(grid.inv, row.x, row.y)
        if not r then
            row = g.rows[1]
            r = row and measure_cell(grid.inv, row.x, row.y)
            b.row, b.cells = row, {}
        end
        return r
    end
    if grid.kind == "stash" and stash_path then
        local e = core.game_ui.get_element(stash_path)
        return e and e.on_screen and e.rect or nil
    end
    return core.inventory.get_cell_rect(grid.inv, 0, 0)
end

local function board_of(grid, g, now)
    local b = boards[grid.inv]
    if not b or b.key ~= g.key then
        b = { key = g.key, cells = {}, opened = now, probed = -math.huge }
        boards[grid.inv] = b
    end
    local wait = g.list and PROBE_MS or now - b.opened < OPENING_MS and 0 or PROBE_MS
    if now - b.probed >= wait then
        b.probed = now
        local r, old = anchor_of(grid, g, b), b.first
        if r and old and (math.abs(r.w - old.w) > 0.01 or math.abs(r.h - old.h) > 0.01) then b.cells, b.px = {}, nil end
        local read = g.list and reads[grid.inv]
        local moved = old and (not r or math.abs(r.x - old.x) > 1 or math.abs(r.y - old.y) > 1)
        if read and (moved or not r and now - read.at > MISS_MS) then read.dirty, read.scrolled = true, true end
        b.first = r
    end
    if b.first and g.plain and not b.px then
        local o = core.inventory.get_cell_rect(grid.inv, 0, 0)
        local n = o and core.inventory.get_cell_rect(grid.inv, 1, 1)
        if n and n.x > o.x and n.y > o.y then
            b.px, b.py, b.ox, b.oy, b.w, b.h = n.x - o.x, n.y - o.y, o.x - b.first.x, o.y - b.first.y, o.w, o.h
        end
    end
    return b.first and b or nil
end

local function cell_at(grid, b, x, y, now)
    local first = b.first
    if b.px then return { x = first.x + b.ox + x * b.px, y = first.y + b.oy + y * b.py, w = b.w, h = b.h } end
    local id = y * 1000 + x
    local c = b.cells[id]
    if not c or c.miss and now - c.miss > MISS_MS then
        local clock = os.clock()
        if clock >= measure_until or clock < rest_until then return nil end
        local r = measure_cell(grid.inv, x, y)
        c = r and { dx = r.x - first.x, dy = r.y - first.y, w = r.w, h = r.h } or { miss = now }
        b.cells[id] = c
    end
    if c.miss then return nil end
    return { x = first.x + c.dx, y = first.y + c.dy, w = c.w, h = c.h }
end

local function draw_grid(p, grid, g, now)
    local size = cfg.text_size
    local page = g.page
    local board = not page and board_of(grid, g, now) or nil
    if not page and not board then return end
    local r0 = page or board.px and cell_at(grid, board, 0, 0, now)
    local px, py
    if page then px, py = page.w, page.h elseif board.px then px, py = board.px, board.py end
    local right, bottom = r0 and r0.x + r0.w or -math.huge, r0 and r0.y + r0.h or -math.huge
    for _, row in ipairs(g.rows) do
        local x, y, w, h
        if px then
            x, y = r0.x + row.x * px, r0.y + row.y * py
            w, h = (row.w - 1) * px + r0.w, (row.h - 1) * py + r0.h
        else
            local rc = cell_at(grid, board, row.x, row.y, now)
            if rc and g.card then
                x, y, w, h = rc.x + g.card.dx, rc.y + g.card.dy, g.card.w, g.card.h
            elseif rc then
                x, y, w, h = rc.x, rc.y, row.w * rc.w, row.h * rc.h
            end
        end
        if x then
            if row.tag then draw_tag(p, x, y, w, h, row.tag, size) end
            if row.mark then draw_marker(p, x, y, w, row.mark, size) end
            right, bottom = math.max(right, x + w), math.max(bottom, y + h)
        end
    end
    if g.total and g.anchor then
        draw_total(p, g.anchor.x, g.anchor.y, g.total, size, true)
    elseif g.total and right > -math.huge then
        local rb = board and cell_at(grid, board, g.last_col or 0, g.last_row or 0, now)
        if rb then right, bottom = math.max(right, rb.x + rb.w), math.max(bottom, rb.y + rb.h) end
        draw_total(p, right, bottom, g.total, size, true)
    end
end

local function draw_ground(p)
    if not (cfg.price_enabled and cfg.price_ground) then return end
    local size = cfg.text_size
    local cover = view.grids.favours and core.game_ui.is_open("favours") and view.grids.favours.page
    for _, g in pairs(ground.by_id) do
        if g and tag_visible(g.tag) then
            local sx, sy, on_screen = core.render.world_to_screen(g.x, g.y, g.z)
            local covered = on_screen and cover and sx >= cover.x and sx <= cover.x + cover.w * FAVOUR_COLS
                and sy >= cover.y and sy <= cover.y + cover.h * FAVOUR_ROWS
            if on_screen and not covered then
                local tw, th = measure(p, g.tag, size)
                local w, h = tw + 14, th + 4
                local x, y = sx - w * 0.5, sy + 10
                draw_plate(p, x, y, w, h, g.tag.color, g.tag.hot, h * 0.5)
                p:text(sx, y + 2, g.tag.text, { size = size, font = "semibold", color = g.tag.color, align = "center" })
            end
        end
    end
end

local function hover_box(p, hv, x, y, size)
    local pad = 10
    local line = size + 6
    local head = size + 2
    local rows = hv.rows or {}
    local function fit(s, sz, font)
        local mw = p:measure(s, { size = sz, font = font })
        return mw
    end
    local title = hv.pending and "Checking with Path of Building" or hv.slot
    local w = fit(title, head, "semibold") + (hv.pending and 0 or fit(hv.word, size - 1, "semibold") + 26)
    for _, r in ipairs(rows) do
        w = math.max(w, fit(r.label, size, "regular") + fit(r.value, size, "mono") + 24)
    end
    if hv.tag then w = math.max(w, fit("Value", size, "regular") + fit(hv.tag.text, size, "semibold") + 24) end
    w = math.max(w + pad * 2, 180)

    local n = #rows + (hv.tag and 1 or 0) + (hv.pending and 0 or 1)
    local h = pad + head + 8 + n * line + pad - 2
    if hv.pending then h = pad + head + (hv.tag and line + 8 or 0) + pad end

    local sw, sh = p:size()
    if sw and x + w > sw then x = x - w - 40 end
    if sh and y + h > sh then y = sh - h - 4 end

    local accent = hv.pending and MUTED or hv.color
    p:glass(x, y, w, h, { rounding = 10, ink = 0.82 })
    p:rect(x, y, w, h, { rounding = 10, border = rgba(accent, 120), border_width = 1 })
    p:rect(x + 1, y + 8, 3, h - 16, { color = rgba(accent, 220), rounding = 2 })

    local ty = y + pad
    p:text(x + pad + 2, ty, title, { size = head, font = "semibold", color = TEXT })
    if not hv.pending then
        local ww = fit(hv.word, size - 1, "semibold") + 14
        local bx = x + w - pad - ww
        p:rect(bx, ty, ww, head + 2, { color = rgba(hv.color, 40), rounding = (head + 2) * 0.5, border = rgba(hv.color, 150), border_width = 1 })
        p:text(bx + ww * 0.5, ty + 2, hv.word, { size = size - 1, font = "semibold", color = hv.color, align = "center" })
    end
    ty = ty + head + 8
    p:line(x + pad, ty - 4, x + w - pad, ty - 4, { thickness = 1, color = { 255, 255, 255, 28 } })

    if hv.tag then
        p:text(x + pad + 2, ty, "Value", { size = size, color = MUTED })
        p:text(x + w - pad, ty, hv.tag.text, { size = size, font = "semibold", color = hv.tag.color, align = "right" })
        ty = ty + line
    end
    for _, r in ipairs(rows) do
        p:text(x + pad + 2, ty, r.label, { size = size, color = MUTED })
        p:text(x + w - pad, ty, r.value, { size = size, font = "mono", color = r.color, align = "right" })
        ty = ty + line
    end
    if not hv.pending then
        p:text(x + pad + 2, ty, "Score", { size = size, font = "medium", color = TEXT })
        p:text(x + w - pad, ty, string.format("%+.1f", hv.score), { size = size, font = "mono", color = hv.color, align = "right" })
    end
end

local function draw_hover(p)
    local hv = view.hover
    if not hv then return end
    local mouse = core.input.get_mouse_position()
    if not mouse then return end
    hover_box(p, hv, mouse.x + 28, mouse.y, cfg.text_size)
end

function on_render()
    local p = core.render.painter()
    if not p then return end
    local depth = core.render.set_depth
    if depth then depth("world") end
    draw_ground(p)
    if depth then depth("top") end
    local now = core.get_update_time()
    measure_until = os.clock() + MEASURE_BUDGET
    for _, grid in ipairs(GRIDS) do
        local g = view.grids[grid.inv]
        if g and core.game_ui.is_open(grid.panel) then draw_grid(p, grid, g, now) else boards[grid.inv] = nil end
    end
    draw_hover(p)
end

local labels = { queue = {}, queued = {}, owned = {}, original = {}, tries = {}, scanned = false, note = nil }

local function label_text(name, tag)
    if cfg.rename_format == 2 then return "[" .. tag.text .. "] " .. name end
    return name .. " · " .. tag.text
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
    local tag = price_of(item)
    if tag == nil and price_cache[item_key(item)] == nil then return "retry" end
    if not tag or (cfg.rename_min_ex > 0 and (tag.ex or 0) < cfg.rename_min_ex) then
        if labels.owned[id] then
            core.game_ui.set_ground_label_text(e, nil, { queued = true })
            labels.owned[id] = nil
        end
        return
    end
    local name = labels.original[id]
    if not name then
        name = core.game_ui.get_ground_label_text(e)
        if type(name) ~= "string" or name == "" then name = item.unique_name or item.name end
        if type(name) ~= "string" or name == "" then return "retry" end
        labels.original[id] = name
    end
    local text = label_text(name, tag)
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
    while n < RENAME_PER_TICK and #labels.queue > 0 and has_time() do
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

local function count_stats()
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

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    deadline = os.clock() + TICK_BUDGET
    if check_revision() then
        ground.by_id = {}
        labels.owned = {}
        labels.scanned = false
    end
    evals_left = 1
    collect_hover()
    evals_left = 1
    for _, grid in ipairs(GRIDS) do collect_grid(grid) end
    collect_ground()
    process_labels()
    count_stats()
end

function on_area_change()
    eval_cache = {}
    view = { grids = {}, hover = nil }
    ground = { by_id = {} }
    labels = { queue = {}, queued = {}, owned = {}, original = {}, tries = {}, scanned = false, note = nil }
end

function on_entity_added(e)
    if cfg.price_enabled and cfg.rename_labels and e and e:get_kind() == "item" then
        queue_label(e:get_id())
    end
end

function on_inventory_changed()
    eval_cache = {}
    for _, r in pairs(reads) do r.dirty = true end
end

function on_stash_changed()
    eval_cache = {}
    if reads.stash then reads.stash.dirty = true end
end

local kit = core.ui.kit

local function setting_toggle(label, key, after)
    local ch, v = kit.toggle(label, cfg[key], { default = DEFAULTS[key] })
    if ch then
        cfg[key] = v
        if after then after(v) end
        save()
    end
end

local function setting_number(label, key, opts, detail, after)
    kit.field(label, function()
        local ch, v = kit.number(key, cfg[key], opts)
        if ch then
            cfg[key] = v
            if after then after(v) end
            save()
        end
    end, { detail = detail, changed = cfg[key] ~= DEFAULTS[key] })
end

local function reset_evals()
    eval_cache = {}
end

local function retint()
    for _, entry in pairs(price_cache) do
        if entry then
            local t = make_tag(entry.chaos)
            entry.color, entry.hot, entry.text, entry.msize = t.color, t.hot, t.text, nil
        end
    end
end

local function preview_tag(div)
    return make_tag((rates.div or 100) * div)
end

local function draw_scale(p)
    local w, h = p:size()
    local top = 8
    local barh = 10
    local hi = math.max(cfg.max_div * 1.4, cfg.mid_div + 1)
    local function xat(div) return 12 + (w - 24) * math.min(div / hi, 1) end
    local steps = 48
    for i = 0, steps - 1 do
        local x0 = 12 + (w - 24) * i / steps
        p:rect(x0, top, (w - 24) / steps + 1, barh, { color = tier_color(hi * i / steps) })
    end
    p:rect(12, top, w - 24, barh, { rounding = 5, border = { 255, 255, 255, 30 }, border_width = 1 })
    local marks = {
        { 0, "0", "left" },
        { cfg.mid_div, string.format("%.1f div", cfg.mid_div), "center" },
        { cfg.max_div, string.format("%.1f div", cfg.max_div), "center" },
    }
    for _, m in ipairs(marks) do
        local x = xat(m[1])
        p:line(x, top + barh + 2, x, top + barh + 7, { thickness = 1, color = { 255, 255, 255, 90 } })
        p:text(x, top + barh + 9, m[2], { size = 11, color = MUTED, align = m[3] })
    end
    local samples = { cfg.mid_div * 0.05, cfg.mid_div, (cfg.mid_div + cfg.max_div) * 0.5, cfg.max_div * 1.2 }
    local cell = math.max(58, cfg.text_size * 4.4)
    local cy = top + barh + 34
    if h - cy < cell then cell = math.max(36, h - cy - 4) end
    local gap = 14
    for i, d in ipairs(samples) do
        local x = 12 + (i - 1) * (cell + gap)
        p:rect(x, cy, cell, cell, { color = { 18, 14, 11, 255 }, rounding = 4, border = { 70, 60, 48, 255 }, border_width = 1 })
        draw_tag(p, x, cy, cell, cell, preview_tag(d), cfg.text_size)
    end
end

local function draw_preview(p)
    local w = p:size()
    local size = cfg.text_size
    local cell = math.floor(math.max(46, size * 3.6))
    local x0, y0 = 12, 12
    p:rect(x0 - 4, y0 - 4, cell * 4 + 8, cell * 2 + 8, { color = { 12, 9, 7, 255 }, rounding = 6, border = { 70, 60, 48, 255 }, border_width = 1 })
    local demo = {
        { 0, 0, 1, 2, 0.4, { icon = "chevron-up", color = GOOD } },
        { 1, 0, 2, 1, 3.5, nil },
        { 1, 1, 1, 1, 0.02, { icon = "chevron-down", color = BAD } },
        { 2, 1, 1, 1, 12, { icon = "minus", color = SIDE } },
        { 3, 0, 1, 2, 0.1, nil },
    }
    for _, d in ipairs(demo) do
        local x, y = x0 + d[1] * cell, y0 + d[2] * cell
        local cw, ch = d[3] * cell - 2, d[4] * cell - 2
        p:rect(x, y, cw, ch, { color = { 24, 20, 30, 255 }, rounding = 2, border = { 60, 52, 80, 255 }, border_width = 1 })
        draw_tag(p, x, y, cw, ch, preview_tag(d[5]), size)
        if d[6] and cfg.compare_enabled and cfg.compare_markers then draw_marker(p, x, y, cw, d[6], size) end
    end
    if cfg.show_total then draw_total(p, x0 - 4, y0 + cell * 2 + 4, preview_tag(16.02), size) end
    local gx = x0 + cell * 4 + 30
    if gx + 200 < w and cfg.compare_enabled and cfg.compare_box then
        hover_box(p, {
            slot = "Gloves",
            icon = "chevron-up",
            color = GOOD,
            word = "Upgrade",
            score = 7.4,
            rows = {
                { label = "DPS", value = "+5.2%", color = GOOD },
                { label = "Effective HP", value = "+3.1%", color = GOOD },
                { label = "Resistances", value = "-4", color = BAD },
            },
            tag = preview_tag(0.4),
        }, gx, 4, size)
    end
end

local function stat_row(econ, build)
    kit.grid(4, function(i)
        if i == 1 then
            kit.stat("League", (econ and econ.league) or "unknown", { icon = "map" })
        elseif i == 2 then
            local per = (rates.div and rates.ex) and string.format("%.0f", rates.div / rates.ex) or "-"
            kit.stat("Divine Orb", per, { icon = "gem", unit = "ex" })
        elseif i == 3 then
            local state = "Off"
            if build_broken then
                state = "Failed"
            elseif build and build.state == "ready" then
                state = "Ready"
            elseif build and build.state then
                state = tostring(build.state)
            end
            kit.stat("Path of Building", state, { icon = "cpu" })
        else
            kit.stat("Upgrades", stats.upgrades, { icon = "trending-up", unit = "of " .. stats.evaluated .. " checked" })
        end
    end, { min = 200 })
end

local function notices(econ, build, build_why)
    local kind, text, title
    if not econ or not econ.started then
        kind, text = "info", "The price service is starting; tags appear once the first prices arrive."
    elseif build_broken then
        local short = tostring(build_broken):gsub("%s+", " ")
        if #short > 140 then short = short:sub(1, 137) .. "..." end
        kind, title, text = "error", "Path of Building unavailable", "Upgrade check is off; price tags still work. " .. short
    elseif not build and build_why then
        kind, text = "info", "Path of Building: " .. tostring(build_why)
    elseif build_note then
        kind, text = "warning", "Last Path of Building problem: " .. tostring(build_note)
    end
    if kind then
        kit.space(8)
        kit.callout(kind, text, title and { title = title } or nil)
    end
end

local function tab_prices()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Price tags", function()
                setting_toggle("Show price tags", "price_enabled")
                kit.reveal("pricewhere", cfg.price_enabled, function()
                    setting_toggle("Inventory", "price_main")
                    setting_toggle("Stash", "price_stash")
                    setting_toggle("Vendor", "price_vendor")
                    setting_toggle("Ritual favours", "price_ritual")
                    setting_toggle("Ground items", "price_ground")
                    setting_toggle("Total above the grid", "show_total")
                    setting_number("Hide below", "hide_below_ex", { min = 0, max = 1000, step = 0.5, decimals = 1, unit = "ex" }, "0 shows every priced item")
                end)
            end)
        else
            kit.card("Ground labels", function()
                setting_toggle("Price in the item's label", "rename_labels", function(v)
                    if v then labels.scanned = false else restore_labels() end
                end)
                kit.reveal("renameopts", cfg.rename_labels and cfg.price_enabled, function()
                    kit.field("Format", function()
                        local ch, i = kit.segmented("renamefmt", LABEL_FORMATS, cfg.rename_format)
                        if ch then
                            cfg.rename_format = i
                            labels.owned = {}
                            labels.scanned = false
                            save()
                        end
                    end)
                    setting_number("Only from", "rename_min_ex", { min = 0, max = 10000, step = 1, decimals = 1, unit = "ex" }, "0 renames every priced item", function()
                        labels.scanned = false
                    end)
                end)
                if labels.note then
                    kit.space(4)
                    kit.callout("warning", "Last refusal: " .. labels.note)
                end
            end)
        end
    end)
end

local function tab_upgrades()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Upgrade check", function()
                setting_toggle("Compare with my gear", "compare_enabled")
                kit.reveal("cmpwhere", cfg.compare_enabled, function()
                    setting_toggle("Markers on items", "compare_markers")
                    setting_toggle("Details on hover", "compare_box")
                    setting_toggle("Market listings", "compare_market")
                    setting_number("Upgrade from", "min_gain", { min = 0, max = 100, unit = "%" }, "Score that counts as upgrade", reset_evals)
                end)
            end)
        else
            kit.card("Score weights", function()
                kit.text("Score = each change in % times its weight.", { muted = true })
                kit.space(4)
                local opts = { min = 0, max = 5, step = 0.1, decimals = 1 }
                setting_number("DPS", "w_dps", opts, nil, reset_evals)
                setting_number("Effective HP", "w_ehp", opts, nil, reset_evals)
                setting_number("Life", "w_life", opts, nil, reset_evals)
                setting_number("Resistances", "w_res", opts, "Per resistance point", reset_evals)
                kit.space(4)
                if kit.button("Reset weights", { kind = "ghost", icon = "refresh-cw" }) then
                    cfg.w_dps, cfg.w_ehp, cfg.w_life, cfg.w_res = DEFAULTS.w_dps, DEFAULTS.w_ehp, DEFAULTS.w_life, DEFAULTS.w_res
                    reset_evals()
                    save()
                end
            end)
        end
    end)
end

local function tab_look()
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Colour by value", function()
                setting_number("Gold from", "mid_div", { min = 0.1, max = 50, step = 0.5, decimals = 1, unit = "div" }, nil, retint)
                setting_number("Orange from", "max_div", { min = 0.2, max = 200, step = 1, decimals = 1, unit = "div" }, "Glows from here on", retint)
                kit.space(6)
                kit.canvas(nil, 120, draw_scale, { fill = true })
            end)
        else
            kit.card("Size and preview", function()
                setting_number("Text size", "text_size", { min = 8, max = 28, unit = "px" })
                kit.space(6)
                kit.canvas(nil, math.max(150, cfg.text_size * 9), draw_preview, { fill = true })
            end)
        end
    end)
end

function on_workspace()
    local econ = core.economy.get_status()
    local build, build_why = core.build.status()
    if not rates.ex then refresh_rates() end

    kit.heading("Item Buddy", { icon = "coins" })
    stat_row(econ, build)
    notices(econ, build, build_why)
    kit.space(8)
    local ch, i = kit.tabs("ibtabs", { "Price tags", "Upgrade check", "Look" }, page_tab)
    if ch then page_tab = i end
    kit.space(6)
    if page_tab == 1 then
        tab_prices()
    elseif page_tab == 2 then
        tab_upgrades()
    else
        tab_look()
    end
end

function on_unload()
    restore_labels()
    save()
end

load()
