local kit = core.ui.kit

local PANEL = 840
local CELL = 70
local PANEL_X, PANEL_Y, REF_H = 23.4, 169.2, 1440
local PAGE_GRID = { x = 33.3, y = 33.3, cell = 64.8, cols = 12, rows = 8 }
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV", "XVI" }
local EQUIP_ROWS = 9.16
local LIST_PER_PAGE = 144
local RESYNC_MS = 5000
local SLICE_MS = 1

local RARITY = {
    normal = { 200, 200, 200, 255 }, magic = { 136, 136, 255, 255 }, rare = { 255, 255, 119, 255 }, unique = { 200, 110, 50, 255 },
}
local TAB_COLORS = {
    map = { 150, 40, 40, 255 }, currency = { 60, 60, 130, 255 }, fragment = { 90, 110, 40, 255 }, essence = { 130, 45, 110, 255 },
    unique = { 150, 80, 25, 255 }, gem = { 160, 50, 130, 255 }, delirium = { 120, 95, 30, 255 }, premium = { 90, 120, 30, 255 },
}
local EQUIP = {
    helm = { 5.01, 0, 2, 2 }, body = { 5.01, 2.24, 2, 3 }, weapon = { 1.07, 0.24, 2, 4 }, offhand = { 8.94, 0.24, 2, 4 },
    ring1 = { 3.54, 3.24, 1, 1 }, ring2 = { 7.47, 3.24, 1, 1 }, amulet = { 7.47, 2, 1, 1 }, gloves = { 2.54, 4.5, 2, 2 },
    belt = { 5.01, 5.5, 2, 1 }, boots = { 7.47, 4.5, 2, 2 },
}
local FLASKS = { [0] = { 3.04, 6.71, 1, 2 }, [1] = { 7.98, 6.71, 1, 2 }, [2] = { 4.54, 7.19, 1, 1 }, [3] = { 5.51, 7.19, 1, 1 }, [4] = { 6.48, 7.19, 1, 1 } }

local move_items = core.ui.checkbox({
    id = "click_moves", label = "Click moves items", panel = "Stash Mirror", default = true,
    tooltip = "A click on a stash item takes it out, a click on an inventory item puts it into the open tab, like Ctrl + click in game",
})
local swap_view = core.ui.checkbox({ id = "second_set", label = "Show weapon set II", panel = "Stash Mirror", default = false })

local state = { open = false, tabs = {}, view = nil, items = {}, main = {}, equip = {}, flasks = {} }
local dirty = { stash = true, main = true }
local layouts = {}
local scan = nil
local todo = nil
local note = nil
local frag_view = false
local list_page = 1
local synced_at = -math.huge
local chip_rows = {}

local snaps = {}
local snap_dirty = {}
local version = 0
local browse = nil
local loader = nil
local taking = nil
local opening = nil
local search = { text = "", rows = {}, key = nil, page = 1 }
local tier_of = {}

local function call(fn, ...)
    local ok, r, why = pcall(fn, ...)
    if not ok then return nil, tostring(r) end
    return r, why
end

local function rows_of(v)
    return type(v) == "table" and v or {}
end

local function read_tabs(all)
    local out = {}
    local bar = state.open and call(core.stash.get_tabs) or nil
    if type(bar) == "table" then
        for _, t in ipairs(bar) do
            if not t.is_folder and t.record then
                out[#out + 1] = { record = t.record, name = (t.folder and (tostring(t.folder) .. " / ") or "") .. tostring(t.name), type = t.type, shown = t.selected == true }
            end
        end
        if #out > 0 then return out end
    end
    if #state.tabs > 0 then return state.tabs end
    for _, t in ipairs(all) do
        if not t.hidden and not t.parent then out[#out + 1] = { record = t.record, name = tostring(t.name), type = t.layout } end
    end
    return out
end

local page_names = {}
local slot_lists = {}
local plain_cache = {}
local pick = nil
local asked_at = -math.huge

local function slots_of(record)
    if slot_lists[record] == nil then
        local rows = call(core.inventory.get_stash_slots)
        if type(rows) ~= "table" or #rows == 0 then return {} end
        slot_lists[record] = rows
    end
    return slot_lists[record]
end

local function first_item(t)
    return t.loaded and rows_of(call(core.stash.get_items, { record = t.record }))[1] or nil
end

local function page_label(t, fallback)
    if page_names[t.record] == nil then
        local row = first_item(t)
        if row then page_names[t.record] = tostring(row.name):gsub(" Tablet$", "") end
    end
    return page_names[t.record] or fallback
end

local function unique_page(tab, t)
    if page_names[t.record] == nil then
        local row = first_item(t)
        for _, s in ipairs(row and slots_of(tab.record) or {}) do
            if s.name == row.unique_name then page_names[t.record] = s.page end
        end
    end
    return page_names[t.record]
end

local function map_pages(tier)
    return rows_of(call(core.stash.get_map_pages, tostring(tier)))
end

local function read_pages(tab, layout, info, all, item_record, page)
    local pages, groups = {}, nil
    if tab.type == "map" then
        groups = {}
        local tier = pick and pick.tier or nil
        local m = call(core.inventory.get_map_stash)
        for _, g in ipairs(type(m) == "table" and m.groups or {}) do
            if not pick and g.selected then tier = g.tier end
            groups[#groups + 1] = { kind = "tier", tier = g.tier, label = tostring(g.label), count = g.count, on = g.tier == tier }
        end
        for _, q in ipairs(tier and map_pages(tier) or {}) do
            pages[#pages + 1] = { kind = "local", record = q.record, tier = tier, label = "Page " .. q.page, count = q.count, on = q.record == item_record }
        end
    elseif layout == "breach" then
        pages[1] = { kind = "fragments", label = "Fragments", on = frag_view }
        for _, t in ipairs(all) do
            if t.parent == tab.record and (t.count or 0) > 0 then
                pages[#pages + 1] = { kind = "record", record = t.record, label = page_label(t, "Page " .. #pages), count = t.count, on = not frag_view and t.shown == true }
            end
        end
    elseif layout == "unique" then
        for _, t in ipairs(all) do
            if t.parent == tab.record and (t.count or 0) > 0 then
                pages[#pages + 1] = { kind = "local", record = t.record, label = unique_page(tab, t) or "...", count = t.count, on = t.record == item_record }
            end
        end
    elseif info then
        for _, p in ipairs(info.pages or {}) do
            pages[#pages + 1] = { kind = "local", name = p, label = tostring(p), on = p == page }
        end
    end
    return pages, groups
end

local function request(all, tab, item_record)
    local now = core.get_update_time()
    if now - asked_at < 500 then return end
    local want = nil
    for _, t in ipairs(all) do
        if not t.loaded then
            if t.record == item_record then
                want = t.record
                break
            elseif not want and tab.type == "unique" and t.parent == tab.record and (t.count or 0) > 0 then
                want = t.record
            end
        end
    end
    if want then
        asked_at = now
        call(core.stash.load_tab, { record = want })
    end
end

local closed_view

local function read_view(all)
    local by_id = {}
    for _, t in ipairs(all) do by_id[t.record] = t end
    if not state.open then
        return closed_view(by_id)
    end
    local tab = nil
    for _, t in ipairs(state.tabs) do
        if t.shown then tab = t end
    end
    if not tab then return state.view end
    local info = call(core.inventory.get_stash_tab)
    info = type(info) == "table" and info or nil
    local s = by_id[tab.record]
    local layout = s and s.layout or info and info.layout or "grid"
    local child = nil
    for _, t in ipairs(all) do
        if t.parent == tab.record and t.shown then child = t.record end
    end
    local game_page = tostring(child) .. "|" .. tostring(info and info.page)
    if pick then
        pick.game_page = pick.game_page or game_page
        if pick.parent ~= tab.record or pick.game_page ~= game_page then pick = nil end
    end
    if layout == "breach" and not child then frag_view = true end
    local item_record = tab.record
    if child and not (layout == "breach" and frag_view) then item_record = child end
    local page = info and info.page
    local live_record, live_page = item_record, page
    if pick then
        item_record = pick.record or item_record
        page = pick.name or page
    end
    if layout ~= "breach" then request(all, tab, item_record) end
    if layout == "unique" and by_id[item_record] then page = unique_page(tab, by_id[item_record]) or page end
    local pages, groups = read_pages(tab, layout, info, all, item_record, page)
    return {
        record = tab.record, item_record = item_record, layout = layout, type = tab.type, name = tab.name, page = page,
        pages = pages, groups = groups, child = item_record ~= tab.record,
        live = item_record == live_record and (layout ~= "slots" or page == live_page),
        loaded = by_id[item_record] ~= nil and by_id[item_record].loaded == true,
    }
end

local text_cache = {}

local function mod_lines(row)
    local out = {}
    for _, m in ipairs(row.mods or {}) do
        local key = tostring(m.id) .. ":" .. table.concat(m.values or {}, ",")
        if text_cache[key] == nil then text_cache[key] = call(core.data.mod_text, m.id, m.values) or false end
        for _, line in ipairs(rows_of(text_cache[key])) do out[#out + 1] = tostring(line) end
    end
    return out
end

local function snap_label(t, by_id)
    if not t.parent then return tostring(t.name) end
    local parent = by_id[t.parent]
    local name = tostring(parent and parent.name)
    if parent and parent.layout == "map" then
        if not tier_of[t.record] then
            for tier = 1, 16 do
                for _, q in ipairs(map_pages(tier)) do
                    if q.record then tier_of[q.record] = ROMAN[tier] .. (q.page > 1 and " page " .. q.page or "") end
                end
            end
        end
        return name .. " / " .. tostring(tier_of[t.record] or "?"), tier_of[t.record]
    end
    local page = nil
    if parent and parent.layout == "unique" then
        if slot_lists[t.parent] then page = unique_page(parent, t) end
        if not page then
            local row = first_item(t)
            page = row and tostring(row.class_name or row.class)
        end
    else
        page = page_label(t, nil)
    end
    return name .. " / " .. tostring(page or "?"), page
end

local function forget_children()
    for record, snap in pairs(snaps) do
        if snap.parent then snaps[record] = nil end
    end
    page_names, plain_cache, tier_of, pick = {}, {}, {}, nil
    version = version + 1
end

local had_children = false
local stale_children = false

local function track_children(all)
    local any = false
    for _, t in ipairs(all) do
        if t.parent then any = true end
    end
    if had_children and not any then stale_children = true end
    if any and stale_children then
        stale_children = false
        forget_children()
    end
    had_children = any
end

local function update_snaps(all)
    local by_id = {}
    for _, t in ipairs(all) do by_id[t.record] = t end
    for _, t in ipairs(all) do
        local snap = snaps[t.record]
        if t.loaded and (not snap or snap_dirty[t.record] or snap.inventory ~= t.inventory_id) then
            snap_dirty[t.record] = nil
            local rows = call(core.stash.get_items, { record = t.record })
            if type(rows) ~= "table" then return end
            local label, page = snap_label(t, by_id)
            snaps[t.record] = { rows = rows, parent = t.parent, layout = t.layout, label = label, page = page, inventory = t.inventory_id, indexed = 0 }
            version = version + 1
            return
        end
    end
end

local LOAD_TRIES = 5
local LOAD_RETRY_MS = 2500
local FAMILY = { map = true, unique = true, breach = true }

local function run_loader(all)
    if not loader then return end
    if not state.open then
        loader = nil
        note = "Loading stopped: the stash was closed."
        return
    end
    local now = core.get_update_time()
    local kids, done, total, waiting, sent = {}, 0, 0, 0, false
    for _, t in ipairs(all) do
        if t.parent then kids[t.parent] = true end
    end
    for _, t in ipairs(all) do
        local wanted = not t.parent or (t.count or 0) > 0
        if wanted and not loader.skip[t.record] then
            total = total + 1
            if t.loaded then
                done = done + 1
                if not t.parent and FAMILY[t.layout] and not kids[t.record] and not loader.opened[t.record] and not sent then
                    loader.opened[t.record] = now
                    loader.back = loader.back or (state.view and state.view.record)
                    call(core.stash.show_tab, { record = t.record }, { queued = true })
                    sent = true
                elseif loader.opened[t.record] and not kids[t.record] and now - loader.opened[t.record] < LOAD_RETRY_MS then
                    waiting = waiting + 1
                end
            else
                local at = loader.asked[t.record]
                if at and now - at < LOAD_RETRY_MS then
                    waiting = waiting + 1
                elseif not sent and waiting < 4 then
                    local tries = (loader.tries[t.record] or 0) + 1
                    loader.tries[t.record], loader.asked[t.record] = tries, now
                    local ok, why = call(core.stash.load_tab, { record = t.record })
                    if (not ok and why == "not_loadable") or tries > LOAD_TRIES then
                        loader.skip[t.record] = true
                        if tries > LOAD_TRIES then loader.failed = loader.failed + 1 end
                    end
                    sent = true
                else
                    waiting = waiting + 1
                end
            end
        end
    end
    loader.done, loader.total = done, total
    if not sent and waiting == 0 then
        if loader.back then call(core.stash.show_tab, { record = loader.back }, { queued = true }) end
        note = loader.failed > 0 and (loader.failed .. " stash pages did not load.") or nil
        loader = nil
    end
end

local INDEX_PER_TICK = 60

local function index_rows()
    local left = INDEX_PER_TICK
    for _, snap in pairs(snaps) do
        while left > 0 and snap.indexed < #snap.rows do
            snap.indexed = snap.indexed + 1
            local row = snap.rows[snap.indexed]
            local parts = { tostring(row.name), tostring(row.unique_name or ""), tostring(row.class_name or row.class or ""), tostring(row.rarity or ""), snap.label }
            for _, line in ipairs(mod_lines(row)) do parts[#parts + 1] = line end
            row.find_text = table.concat(parts, " "):lower()
            left = left - 1
            if snap.indexed == #snap.rows then version = version + 1 end
        end
    end
end

local function run_search()
    local text = search.text:lower()
    local key = text .. "|" .. version
    if search.key == key then return end
    search.key = key
    local out = {}
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    if #words > 0 then
        for record, snap in pairs(snaps) do
            for _, row in ipairs(snap.rows) do
                local hit = row.find_text ~= nil
                for _, w in ipairs(words) do hit = hit and row.find_text:find(w, 1, true) ~= nil end
                if hit then out[#out + 1] = { row = row, record = record, where = snap.label } end
            end
        end
        table.sort(out, function(a, b)
            if a.row.name ~= b.row.name then return tostring(a.row.name) < tostring(b.row.name) end
            if a.record ~= b.record then return a.record < b.record end
            return (a.row.item_id or 0) < (b.row.item_id or 0)
        end)
    end
    search.rows = out
end

function closed_view(by_id)
    local record = browse or (state.view and state.view.record)
    local s = record and by_id[record]
    if not s then return nil end
    local tab = nil
    for _, t in ipairs(state.tabs) do
        if t.record == record then tab = t end
    end
    local kids = {}
    for id, snap in pairs(snaps) do
        if snap.parent == record then kids[#kids + 1] = id end
    end
    table.sort(kids)
    local item_record = record
    if pick and pick.parent == record then
        item_record = pick.record or record
    elseif #kids > 0 then
        item_record = kids[1]
    end
    local pages, page = {}, nil
    if s.layout == "breach" then pages[1] = { kind = "local", record = record, label = "Fragments", on = item_record == record } end
    for _, id in ipairs(kids) do
        pages[#pages + 1] = { kind = "local", record = id, label = tostring(snaps[id].page or id), count = #snaps[id].rows, on = id == item_record }
    end
    if s.layout == "slots" then
        local seen = {}
        for _, slot in ipairs(slot_lists[record] or {}) do
            if slot.page and not seen[slot.page] then
                seen[slot.page] = true
                page = page or (pick and pick.parent == record and pick.name) or slot.page
                pages[#pages + 1] = { kind = "local", name = slot.page, label = slot.page, on = slot.page == page }
            end
        end
    elseif snaps[item_record] then
        page = snaps[item_record].page
    end
    return {
        record = record, item_record = item_record, layout = s.layout, type = tab and tab.type, name = s.name, page = page, pages = pages,
        child = item_record ~= record, live = false, closed = true, loaded = snaps[item_record] ~= nil,
    }
end

local function uses_slots(v)
    return v.layout == "slots" or v.layout == "unique" or (v.layout == "breach" and v.item_record == v.record)
end

local function layout_key(v)
    return tostring(v.record) .. "|" .. tostring(v.item_record) .. "|" .. (v.layout == "breach" and "" or tostring(v.page))
end

local function start_scan(v)
    local key = layout_key(v)
    slot_lists[v.record] = nil
    local cells, seen = {}, {}
    local function add(x, y, name, id, shown)
        local k = x .. "," .. y
        if not seen[k] and shown ~= false then
            seen[k] = true
            cells[#cells + 1] = { x = x, y = y, name = name, id = id }
        end
    end
    if v.layout ~= "breach" then
        for _, s in ipairs(slots_of(v.record)) do
            if v.layout ~= "unique" or s.page == v.page then add(s.x, s.y, s.name, s.id, v.layout == "unique" or s.shown) end
        end
    end
    for _, row in ipairs(state.items) do add(row.x, row.y, row.name, row.id, true) end
    scan = { key = key, cells = cells, i = 1, out = {} }
end

local function run_scan(v)
    if scan and scan.key ~= layout_key(v) then scan = nil end
    if not scan then
        if layouts[layout_key(v)] or not v.loaded or not v.live then return end
        start_scan(v)
        return
    end
    local _, sh = core.render.screen_size()
    local f = (tonumber(sh) or REF_H) / REF_H
    local from = os.clock()
    while scan.i <= #scan.cells and (os.clock() - from) * 1000 < SLICE_MS do
        local c = scan.cells[scan.i]
        local r = call(core.inventory.get_cell_rect, "stash", c.x, c.y)
        if type(r) == "table" then
            scan.out[c.x .. "," .. c.y] = { x = r.x / f - PANEL_X, y = r.y / f - PANEL_Y, w = r.w / f, h = r.h / f, name = c.name, id = c.id }
        end
        scan.i = scan.i + 1
    end
    if scan.i > #scan.cells then
        if next(scan.out) then layouts[scan.key] = scan.out end
        scan = nil
    end
end

local function plain_cells(v)
    local key = layout_key(v)
    if plain_cache[key] then return plain_cache[key] end
    local cells, n = {}, 0
    for _, s in ipairs(slots_of(v.record)) do
        if s.page == nil or s.page == v.page then
            local at = s.x .. "," .. s.y
            if not cells[at] then
                if v.layout == "unique" then
                    local i = n % 24
                    cells[at] = { x = 20.6 + (i % 6) * 129.2, y = 72 + math.floor(i / 6) * 192, w = CELL, h = CELL, name = s.name, sheet = math.floor(n / 24) + 1 }
                else
                    cells[at] = { x = (n % 12) * CELL, y = math.floor(n / 12) * CELL, w = CELL, h = CELL, name = s.name, id = s.id }
                end
                n = n + 1
            end
        end
    end
    if n == 0 then return nil end
    cells.sheets = math.ceil(n / 24)
    plain_cache[key] = cells
    return cells
end

local function choose_tier(tier)
    local record = nil
    for _, q in ipairs(map_pages(tier)) do
        if not record or q.record and (q.count or 0) > 0 and record.count == 0 then record = q end
    end
    if not record then return nil, "no page in this tier" end
    pick = { parent = state.view.record, record = record.record, tier = tier }
    return true
end

local OPEN_WAIT_MS = 8000

local function release_interaction()
    if not opening or not (state.open or core.get_update_time() - opening > OPEN_WAIT_MS) then return end
    opening = nil
    for _, s in ipairs(rows_of(call(core.skill_book.get_skills))) do
        if tostring(s.id):find("Interact", 1, true) then call(core.combat.release_skill, s.skill_key or s.id, { queued = true }) end
    end
end

local TAKE_WAIT_MS = 4000

local function run_take(all)
    local t = taking
    if not t then return end
    local now = core.get_update_time()
    t.at = t.at or now
    local item = nil
    for _, row in ipairs(rows_of(call(core.stash.get_items, { record = t.record }))) do
        if row.item_id == t.row.item_id then item = row end
    end
    if t.sent then
        if item == nil or (item.stack or 1) ~= t.stack then
            taking = nil
        elseif now - t.sent > TAKE_WAIT_MS then
            note = "The game did not hand out " .. tostring(t.row.name) .. ". Open " .. t.where .. " in game and try again."
            taking = nil
        end
        return
    end
    if now - t.at > TAKE_WAIT_MS then
        note = "Could not take " .. tostring(t.row.name) .. ": its stash tab did not open."
        taking = nil
        return
    end
    local tab, parent = nil, nil
    for _, s in ipairs(all) do
        if s.record == t.record then tab = s end
    end
    for _, s in ipairs(all) do
        if tab and s.record == tab.parent then parent = s end
    end
    if not tab or not tab.loaded then return end
    if not item then
        note = tostring(t.row.name) .. " is no longer in " .. t.where .. "."
        taking = nil
        return
    end
    local hidden = parent ~= nil and parent.layout ~= "breach"
    local target = hidden and parent or tab
    if not target.shown then
        if not t.asked or now - t.asked > 700 then
            t.asked = now
            call(core.stash.show_tab, { record = target.record }, { queued = true })
        end
        return
    end
    local ok, why = call(core.stash.withdraw, item, { tab = { record = t.record }, any_tab = hidden and not tab.shown })
    if ok then
        t.sent, t.stack = now, item.stack or 1
    else
        note = "The game refused this: " .. tostring(why)
        taking = nil
    end
end

local function run_todo()
    local t = todo
    todo = nil
    if not t then return end
    local r, why
    if t.kind == "tab" and not state.open then
        browse, pick, list_page, r = t.record, nil, 1, true
    elseif t.kind == "load_all" then
        loader, r = { asked = {}, tries = {}, skip = {}, opened = {}, failed = 0, done = 0, total = 0 }, true
    elseif t.kind == "tab" then
        r, why = call(core.stash.show_tab, { record = t.record }, { queued = true })
        if type(r) == "table" and r.result == "refused" then r, why = nil, r.reason end
        frag_view, list_page, pick = false, 1, nil
    elseif t.kind == "record" then
        frag_view = false
        r, why = call(core.stash.show_tab, { record = t.record }, { queued = true })
        if type(r) == "table" and r.result == "refused" then r, why = nil, r.reason end
    elseif t.kind == "fragments" then
        frag_view, r = true, true
    elseif t.kind == "tier" and state.view then
        r, why = choose_tier(t.tier)
    elseif t.kind == "local" and state.view then
        pick = { parent = state.view.record, record = t.record, name = t.name, tier = t.tier }
        list_page, r = 1, true
    elseif t.kind == "open" then
        r, why = call(core.stash.open)
        opening = r and core.get_update_time() or nil
    elseif t.kind == "take" then
        local snap = snaps[t.record]
        taking, r = { row = t.row, record = t.record, where = snap and snap.label or "the tab" }, true
    elseif t.kind == "put" then
        r, why = call(core.stash.deposit, t.row)
    end
    note = not r and ("The game refused this: " .. tostring(why)) or nil
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    run_todo()
    local now = core.get_update_time()
    if now - synced_at > RESYNC_MS then
        synced_at = now
        dirty.stash, dirty.main = true, true
    end
    state.open = call(core.game_ui.is_open, "stash") == true
    local all = rows_of(call(core.stash.get_tab_state))
    release_interaction()
    track_children(all)
    state.tabs = read_tabs(all)
    if state.open then browse = nil end
    run_loader(all)
    run_take(all)
    update_snaps(all)
    index_rows()
    run_search()
    local old = state.view
    local v = read_view(all)
    state.view = v
    if v and (not old or old.item_record ~= v.item_record or old.page ~= v.page or old.loaded ~= v.loaded) then
        dirty.stash = true
    end
    if dirty.main then
        dirty.main = false
        state.main = rows_of(call(core.inventory.get_items, "main"))
        state.equip = rows_of(call(core.inventory.get_items, "equipment"))
        state.flasks = rows_of(call(core.inventory.get_items, "flasks"))
        for _, row in ipairs(rows_of(call(core.inventory.get_items, "charms"))) do state.flasks[#state.flasks + 1] = row end
    end
    if v and dirty.stash then
        dirty.stash = false
        local rows = state.open and v.loaded and call(core.stash.get_items, { record = v.item_record })
        state.items = type(rows) == "table" and rows or table.clone(snaps[v.item_record] and snaps[v.item_record].rows or {})
        if v.layout == "list" then
            local function level(row) return tonumber(row.gem_level) or tonumber(tostring(row.name):match("Level (%d+)")) or 0 end
            table.sort(state.items, function(a, b)
                local la, lb = level(a), level(b)
                if la ~= lb then return la > lb end
                if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
                return (a.item_id or 0) < (b.item_id or 0)
            end)
        end
        if v.layout == "breach" and uses_slots(v) then
            local known = layouts[layout_key(v)]
            for _, row in ipairs(state.items) do
                if known and not known[row.x .. "," .. row.y] then layouts[layout_key(v)] = nil end
            end
        end
        return
    end
    if v and state.open and uses_slots(v) and v.layout ~= "unique" then run_scan(v) end
end

function on_inventory_changed()
    dirty.main = true
end

function on_stash_changed(tab)
    dirty.stash = true
    if type(tab) == "table" and tab.record then snap_dirty[tab.record] = true end
end

local art_cache = {}
local art_budget = 0

local function visual_art(key)
    if key == nil then return nil end
    key = tostring(key)
    if art_cache[key] == nil then
        if art_budget <= 0 then return nil end
        art_budget = art_budget - 1
        local v = call(core.data.get, "ItemVisualIdentity:" .. key)
        art_cache[key] = type(v) == "table" and v.DDSFile or false
    end
    return art_cache[key] or nil
end

local function base_art(id)
    if not id then return nil end
    local key = "base " .. tostring(id)
    if art_cache[key] == nil then
        if art_budget <= 0 then return nil end
        art_budget = art_budget - 1
        local b = call(core.data.get, "BaseItemTypes:" .. tostring(id))
        local vis = type(b) == "table" and b.ItemVisualIdentity
        if type(vis) == "table" then vis = vis.Id or vis._row end
        local v = vis and call(core.data.get, "ItemVisualIdentity" .. (tonumber(vis) and "#" or ":") .. tostring(vis))
        art_cache[key] = type(v) == "table" and v.DDSFile or false
    end
    return art_cache[key] or nil
end

local function alpha(c, a)
    return { c[1], c[2], c[3], a }
end

local function draw_slot(p, x, y, w, h, th)
    p:rect(x, y, w, h, { color = { 8, 9, 16, 190 }, rounding = 2, border = alpha(th.muted, 60), border_width = 1 })
end

local function draw_item(p, row, x, y, w, h, tip)
    local color = RARITY[tostring(row.rarity or "normal")] or RARITY.normal
    local over, clicked = p:hit(x, y, w, h)
    p:rect(x, y, w, h, { color = over and alpha(color, 70) or { 20, 24, 60, 150 }, rounding = 2, border = alpha(color, over and 240 or 90), border_width = 1 })
    local art = visual_art(row.visual_id)
    if art and tostring(row.class or ""):find("Flask", 1, true) and not tostring(row.class):find("Utility", 1, true) then
        for _, part in ipairs({ 1, 2, 0 }) do
            p:image(x + 2, y + 2, art, { width = w - 4, height = h - 4, uv = { part / 3, 0, (part + 1) / 3, 1 } })
        end
    elseif art then
        p:image(x + 2, y + 2, art, { width = w - 4, height = h - 4 })
    end
    if row.tier then
        p:text(x + w - 3, y + h - 15, ROMAN[row.tier] or tostring(row.tier), { size = 11, font = "bold", color = { 255, 70, 60, 255 }, align = "right", shadow = true })
    end
    if (row.max_stack or 1) > 1 or (row.stack or 1) > 1 then
        p:text(x + 3, y + 1, tostring(row.stack or 1), { size = math.max(10, math.min(14, h * 0.32)), font = "semibold", color = { 255, 255, 255, 255 }, shadow = true })
    end
    if over then tip.row = row end
    return clicked
end

local function draw_tip(p, tip, th)
    local mx, my = p:mouse()
    if not mx or not (tip.row or tip.text) then return end
    local lines = {}
    if tip.row then
        local row = tip.row
        local color = RARITY[tostring(row.rarity or "normal")] or RARITY.normal
        if row.unique_name and row.unique_name ~= "" then lines[#lines + 1] = { row.unique_name, color, 15, "semibold" } end
        lines[#lines + 1] = { tostring(row.name), color, 14, "semibold" }
        local facts = {}
        if row.class_name or row.class then facts[#facts + 1] = tostring(row.class_name or row.class) end
        if (row.max_stack or 1) > 1 then facts[#facts + 1] = "Stack " .. tostring(row.stack or 1) .. "/" .. tostring(row.max_stack) end
        if (row.ilvl or 0) > 0 then facts[#facts + 1] = "Item level " .. tostring(row.ilvl) end
        if row.quality and row.quality ~= 0 then facts[#facts + 1] = "Quality " .. tostring(row.quality) .. "%" end
        lines[#lines + 1] = { table.concat(facts, "   "), th.muted, 12, "regular" }
        if row.where then lines[#lines + 1] = { "In " .. row.where, th.accent, 12, "semibold" } end
        for _, l in ipairs(mod_lines(row)) do lines[#lines + 1] = { l, { 150, 170, 255, 255 }, 12, "regular" } end
        if row.identified == false then lines[#lines + 1] = { "Unidentified", th.error, 12, "semibold" } end
        if row.corrupted then lines[#lines + 1] = { "Corrupted", th.error, 12, "semibold" } end
    else
        lines[1] = { tip.text, th.muted, 13, "semibold" }
    end
    local w, h = 0, 12
    for _, l in ipairs(lines) do
        local lw, lh = p:measure(l[1], { size = l[3], font = l[4] })
        w = math.max(w, lw)
        l.h = lh + 3
        h = h + l.h
    end
    w = w + 20
    local pw, ph = p:size()
    local x = math.max(0, math.min(mx + 16, pw - w))
    local y = my + 18
    if y + h > ph then y = math.max(0, my - h - 8) end
    p:rect(x, y, w, h, { color = { 10, 10, 14, 245 }, rounding = 6, border = alpha(th.muted, 140), border_width = 1 })
    y = y + 6
    for _, l in ipairs(lines) do
        p:text(x + 10, y, l[1], { size = l[3], font = l[4], color = l[2] })
        y = y + l.h
    end
end

local function chip_bar(id, list, size, draw_color)
    local th = core.ui.theme()
    local rows = chip_rows[id] or 1
    local line = size + 14
    kit.canvas(nil, rows * (line + 3), function(p)
        local pw = p:size()
        local x, y, used = 0, 0, 1
        for _, c in ipairs(list) do
            local label = c.label .. ((c.count or 0) > 0 and id ~= "tabs" and ("  " .. c.count) or "")
            local tw = p:measure(label, { size = size, font = "semibold" })
            local w = tw + 18
            if x > 0 and x + w > pw then
                x, y, used = 0, y + line + 3, used + 1
            end
            local over, clicked = p:hit(x, y, w, line)
            local base = draw_color and draw_color(c) or th.raised
            p:rect(x, y, w, line, {
                color = alpha(base, c.on and 255 or over and 220 or 130), rounding = 4,
                border = c.on and th.accent or alpha(th.muted, over and 160 or 70), border_width = c.on and 2 or 1,
            })
            p:text(x + 9, y + 6, label, { size = size, font = "semibold", color = (c.on or over) and th.text or (c.count == 0 and th.muted or th.text2) })
            if clicked and not c.on then todo = c end
            x = x + w + 3
        end
        chip_rows[id] = used
    end)
end

local function draw_grid(p, s, gx, gy, cell, cols, rows, items, tip, th, on_click)
    local x0, y0, w, h = gx * s, gy * s, cols * cell * s, rows * cell * s
    draw_slot(p, x0, y0, w, h, th)
    for cx = 1, cols - 1 do p:line(x0 + cx * cell * s, y0, x0 + cx * cell * s, y0 + h, { color = alpha(th.muted, 60) }) end
    for cy = 1, rows - 1 do p:line(x0, y0 + cy * cell * s, x0 + w, y0 + cy * cell * s, { color = alpha(th.muted, 60) }) end
    for _, row in ipairs(items) do
        if row.x and row.y and draw_item(p, row, (gx + row.x * cell) * s, (gy + row.y * cell) * s, (row.w or 1) * cell * s - 1, (row.h or 1) * cell * s - 1, tip) then
            on_click(row)
        end
    end
end

local function take(row)
    if move_items:get() and state.open then todo = { kind = "take", row = row, record = state.view.item_record } end
end

local function put(row)
    if not move_items:get() or not state.open then return end
    if state.view and state.view.live then
        todo = { kind = "put", row = row }
    else
        note = "This page is not the one open in game. Pick a tab first."
    end
end

local function grid_size(v)
    if v.child or v.layout == "map" then return nil end
    if v.type == "quad" then return 24 end
    for _, row in ipairs(state.items) do
        if (row.x or 0) + (row.w or 1) > 12 or (row.y or 0) + (row.h or 1) > 12 then return 24 end
    end
    return 12
end

local function stash_panel(s)
    local th = core.ui.theme()
    local v = state.view
    kit.canvas(PANEL * s, PANEL * s, function(p)
        p:rect(0, 0, PANEL * s, PANEL * s, { color = { 6, 6, 10, 200 }, rounding = 6, border = alpha(th.muted, 60), border_width = 1 })
        local tip = {}
        if not v then
            p:text(PANEL * s / 2, PANEL * s / 2 - 8, "Open your stash in game", { size = 15, color = th.muted, align = "center" })
            return
        end
        if not v.loaded then
            p:text(PANEL * s / 2, PANEL * s / 2 - 8, (v.closed and tostring(v.name) .. " was not loaded yet" or "Loading " .. tostring(v.name) .. " ..."), { size = 15, color = th.muted, align = "center" })
            return
        end
        if uses_slots(v) then
            local cells = layouts[layout_key(v)]
            if not cells and v.layout ~= "breach" and (v.layout == "unique" or not v.live) then cells = plain_cells(v) end
            if not cells then
                p:text(PANEL * s / 2, PANEL * s / 2 - 8, (v.closed or #state.items == 0 and v.layout == "breach") and "Nothing to show" or "Reading the tab layout ...", { size = 15, color = th.muted, align = "center" })
                return
            end
            local held = {}
            for _, row in ipairs(state.items) do held[row.x .. "," .. row.y] = row end
            for key, c in pairs(cells) do
                if key == "sheets" or (c.sheet and c.sheet ~= list_page) then continue end
                local x, y, w, h = c.x * s, c.y * s, c.w * s - 1, c.h * s - 1
                if v.layout == "unique" then
                    x, y, w, h = x, y - 32 * s, 112 * s, 178 * s
                end
                draw_slot(p, x, y, w, h, th)
                local row = held[key]
                if row then
                    if draw_item(p, row, x, y, w, h, tip) then take(row) end
                else
                    local art = v.layout ~= "unique" and base_art(c.id)
                    if art then p:image(x + 2, y + 2, art, { width = w - 4, height = h - 4, tint = { 255, 255, 255, 60 } }) end
                    if p:hit(x, y, w, h) and c.name then tip.text = tostring(c.name) end
                end
            end
        elseif v.layout == "list" then
            local shown = {}
            for i = (list_page - 1) * LIST_PER_PAGE + 1, math.min(#state.items, list_page * LIST_PER_PAGE) do
                local row = state.items[i]
                local n = #shown
                shown[n + 1] = setmetatable({ x = n % 12, y = math.floor(n / 12), w = 1, h = 1, source = row }, { __index = row })
            end
            draw_grid(p, s, 0, 0, CELL, 12, 12, shown, tip, th, function(row) take(row.source) end)
        else
            local n = grid_size(v)
            if n then
                draw_grid(p, s, 0, 0, PANEL / n, n, n, state.items, tip, th, take)
            else
                local g = PAGE_GRID
                draw_grid(p, s, g.x, g.y, g.cell, g.cols, g.rows, state.items, tip, th, take)
            end
        end
        draw_tip(p, tip, th)
    end)
end

local function search_panel(s)
    local th = core.ui.theme()
    kit.canvas(PANEL * s, PANEL * s, function(p)
        local tip, shown = {}, {}
        for i = (search.page - 1) * LIST_PER_PAGE + 1, math.min(#search.rows, search.page * LIST_PER_PAGE) do
            local hit = search.rows[i]
            local n = #shown
            shown[n + 1] = setmetatable({ x = n % 12, y = math.floor(n / 12), w = 1, h = 1, where = hit.where, hit = hit }, { __index = hit.row })
        end
        draw_grid(p, s, 0, 0, CELL, 12, 12, shown, tip, th, function(row)
            if move_items:get() and state.open then todo = { kind = "take", row = row.hit.row, record = row.hit.record } end
        end)
        if #shown == 0 then
            p:text(PANEL * s / 2, PANEL * s / 2 - 8, next(snaps) and "Nothing found" or "Load the stash first", { size = 15, color = th.text, align = "center" })
        end
        draw_tip(p, tip, th)
    end)
    local pages = math.ceil(#search.rows / LIST_PER_PAGE)
    search.page = math.max(1, math.min(search.page, pages))
    if pages > 1 then
        local changed, page = kit.pager("search_page", search.page, pages)
        if changed then search.page = page end
    end
end

local function toolbar()
    if loader then
        kit.button("Loading " .. loader.done .. " / " .. loader.total, { kind = "secondary" })
    elseif kit.button("Load entire stash", { kind = "primary" }) then
        if state.open then todo = { kind = "load_all" } else note = "Open your stash first, then load it." end
    end
    kit.same_line()
    local changed, text = kit.input("search", search.text, { hint = "Search every loaded stash tab: name, class, rarity, mods" })
    if changed then search.text, search.page = text, 1 end
end

local function inventory_panel(s)
    local th = core.ui.theme()
    kit.canvas(PANEL * s, (EQUIP_ROWS + 5) * CELL * s, function(p)
        local tip = {}
        local c = CELL * s
        p:rect(0, 0, PANEL * s, (EQUIP_ROWS - 0.15) * c, { color = { 6, 6, 10, 200 }, rounding = 6, border = alpha(th.muted, 60), border_width = 1 })
        for _, r in pairs(EQUIP) do draw_slot(p, r[1] * c, r[2] * c, r[3] * c, r[4] * c, th) end
        for _, r in pairs(FLASKS) do draw_slot(p, r[1] * c, r[2] * c, r[3] * c - 1, r[4] * c, th) end
        local set = swap_view:get() and "2" or "1"
        for _, row in ipairs(state.equip) do
            local name = tostring(row.slot_name)
            local r = EQUIP[name]
            if name == "weapon" .. set then r = EQUIP.weapon elseif name == "offhand" .. set then r = EQUIP.offhand end
            if r then
                local w, h = math.min(r[3], row.w or r[3]), math.min(r[4], row.h or r[4])
                draw_item(p, row, (r[1] + (r[3] - w) / 2) * c, (r[2] + (r[4] - h) / 2) * c, w * c, h * c, tip)
            end
        end
        for _, row in ipairs(state.flasks) do
            local r = FLASKS[row.x or -1]
            if r then draw_item(p, row, r[1] * c, r[2] * c, r[3] * c - 1, r[4] * c, tip) end
        end
        draw_grid(p, s, 0, EQUIP_ROWS * CELL, CELL, 12, 5, state.main, tip, th, put)
        draw_tip(p, tip, th)
    end)
end

function on_workspace()
    art_budget = 6
    local v = state.view
    if note then kit.callout("warning", note) end
    if not state.open then
        if kit.button("Open stash", { kind = "secondary" }) then todo = { kind = "open" } end
        kit.same_line()
        kit.text("The stash is closed in game: you see what was loaded last and cannot move items.", { muted = true })
    end
    toolbar()
    kit.columns({ 1, 1 }, function(i)
        local s = math.min(0.54, ((kit.width() or 560) - 4) / PANEL)
        if i == 1 and search.text ~= "" then
            kit.text(#search.rows .. " items found", { muted = true })
            search_panel(s)
        elseif i == 1 then
            local tabs = {}
            for _, t in ipairs(state.tabs) do
                tabs[#tabs + 1] = { kind = "tab", record = t.record, label = t.name, type = t.type, on = v ~= nil and v.record == t.record }
            end
            chip_bar("tabs", tabs, 13, function(c) return TAB_COLORS[tostring(c.type)] end)
            if v and state.open and v.groups and #v.groups > 0 then chip_bar("groups", v.groups, 11) end
            if v and #v.pages > 0 then chip_bar("pages", v.pages, 11) end
            stash_panel(s)
            if v and v.layout == "unique" then
                local cells = plain_cache[layout_key(v)]
                if cells and cells.sheets > 1 then
                    list_page = math.min(list_page, cells.sheets)
                    local changed, page = kit.pager("unique_page", list_page, cells.sheets)
                    if changed then list_page = page end
                end
            end
            if v and v.layout == "list" and #state.items > LIST_PER_PAGE then
                local pages = math.ceil(#state.items / LIST_PER_PAGE)
                list_page = math.min(list_page, pages)
                local changed, page = kit.pager("list_page", list_page, pages)
                if changed then list_page = page end
            end
        else
            inventory_panel(s)
        end
    end)
end
