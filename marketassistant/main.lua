local SORTS = {
    { key = "price", label = "Price" },
    { key = "indexed", label = "Recently listed" },
    { key = "statgroup.0", label = "Weighted sum" },
    { key = "dps", label = "DPS" },
    { key = "pdps", label = "Physical DPS" },
    { key = "edps", label = "Elemental DPS" },
    { key = "ar", label = "Armour" },
    { key = "ev", label = "Evasion" },
    { key = "es", label = "Energy shield" },
    { key = "quality", label = "Quality" },
    { key = "ilvl", label = "Item level" },
    { key = "aps", label = "Attacks per second" },
    { key = "crit", label = "Critical chance" },
    { key = "res_total", label = "Total resistances" },
    { key = "fee", label = "Fee" },
}

local DIRS = { { key = "asc", label = "Ascending", arrow = "↑" }, { key = "desc", label = "Descending", arrow = "↓" } }

local state = {
    folders = {},
    next_id = 1,
    selected = nil,
    sort = 1,
    dir = 1,
    overlay = true,
    pos = nil,
    collapsed = false,
    url = "",
    new_folder = "",
    open_key = nil,
    rename_buf = "",
    status = nil,
    status_kind = "info",
    status_at = 0,
    busy = false,
    running = nil,
    was_searching = false,
    undo = nil,
}

local ui = {
    scroll = 0,
    fscroll = 0,
    filter = "",
    hover = nil,
    fhover = nil,
    drag = nil,
    ctx = nil,
    fctx = nil,
    rename = nil,
    rename_buf = "",
    newfolder_buf = "",
    focus = false,
    fits = {},
    fit_count = 0,
}

local function now()
    return core.get_update_time() or 0
end

local function say(kind, text)
    state.status_kind = kind
    state.status = text
    state.status_at = now()
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function new_id()
    local id = state.next_id
    state.next_id = id + 1
    return id
end

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

local function save()
    local out = {
        next_id = state.next_id,
        folders = {},
        sort = state.sort,
        dir = state.dir,
        overlay = state.overlay,
        pos = state.pos,
        collapsed = state.collapsed,
        selected = state.selected,
    }
    for i, f in ipairs(state.folders) do
        local items = {}
        for j, it in ipairs(f.items) do
            items[j] = {
                id = it.id,
                name = it.name,
                query = it.query,
                sort = it.sort,
                dir = it.dir,
                runs = it.runs,
                last_at = it.last_at,
                last_matched = it.last_matched,
            }
        end
        out.folders[i] = { id = f.id, name = f.name, items = items }
    end
    core.storage.set("bookmarks", out)
end

local function load()
    local data = core.storage.get("bookmarks")
    if type(data) ~= "table" then
        state.folders = { { id = 1, name = "Default", items = {} } }
        state.next_id = 2
        state.selected = 1
        return
    end
    state.next_id = tonumber(data.next_id) or 1
    state.sort = tonumber(data.sort) or 1
    state.dir = tonumber(data.dir) or 1
    state.overlay = data.overlay ~= false
    state.collapsed = data.collapsed == true
    if type(data.pos) == "table" and tonumber(data.pos.x) and tonumber(data.pos.y) then
        state.pos = { x = tonumber(data.pos.x), y = tonumber(data.pos.y) }
    end
    state.folders = {}
    if type(data.folders) == "table" then
        for _, f in ipairs(data.folders) do
            if type(f) == "table" then
                local folder = {
                    id = tonumber(f.id) or new_id(),
                    name = trim(f.name) ~= "" and f.name or "Folder",
                    items = {},
                }
                if type(f.items) == "table" then
                    for _, it in ipairs(f.items) do
                        if type(it) == "table" and type(it.query) == "table" then
                            folder.items[#folder.items + 1] = {
                                id = tonumber(it.id) or new_id(),
                                name = trim(it.name) ~= "" and it.name or "Bookmark",
                                query = it.query,
                                sort = tonumber(it.sort) or 1,
                                dir = tonumber(it.dir) or 1,
                                runs = tonumber(it.runs) or 0,
                                last_at = tonumber(it.last_at),
                                last_matched = tonumber(it.last_matched),
                            }
                        end
                    end
                end
                state.folders[#state.folders + 1] = folder
            end
        end
    end
    if #state.folders == 0 then
        state.folders = { { id = new_id(), name = "Default", items = {} } }
    end
    local max = 0
    for _, f in ipairs(state.folders) do
        if f.id > max then max = f.id end
        for _, it in ipairs(f.items) do
            if it.id > max then max = it.id end
        end
    end
    if state.next_id <= max then state.next_id = max + 1 end
    state.selected = tonumber(data.selected) or state.folders[1].id
end

local function folder_by_id(id)
    for i, f in ipairs(state.folders) do
        if f.id == id then return f, i end
    end
    return nil, nil
end

local function selected_folder()
    local f = folder_by_id(state.selected)
    if f then return f end
    state.selected = state.folders[1].id
    return state.folders[1]
end

local function find_item(id)
    for _, f in ipairs(state.folders) do
        for i, it in ipairs(f.items) do
            if it.id == id then return it, f, i end
        end
    end
    return nil
end

local function add_folder(name)
    local clean = trim(name)
    local f = { id = new_id(), name = clean ~= "" and clean or ("Folder " .. (#state.folders + 1)), items = {} }
    state.folders[#state.folders + 1] = f
    state.selected = f.id
    ui.scroll = 0
    save()
    return f
end

local function remove_folder(id)
    local f, idx = folder_by_id(id)
    if not idx then return end
    table.remove(state.folders, idx)
    state.undo = { kind = "folder", folder = f, index = idx }
    if #state.folders == 0 then
        state.folders = { { id = new_id(), name = "Default", items = {} } }
    end
    if state.selected == id then state.selected = state.folders[1].id end
    save()
    say("info", "Deleted folder '" .. f.name .. "'")
end

local function remove_bookmark(id)
    local it, f, i = find_item(id)
    if not it then return end
    table.remove(f.items, i)
    state.undo = { kind = "item", item = it, folder_id = f.id, index = i }
    save()
    say("info", "Deleted '" .. it.name .. "'")
end

local function undo()
    local u = state.undo
    if not u then return end
    state.undo = nil
    if u.kind == "item" then
        local f = folder_by_id(u.folder_id) or selected_folder()
        table.insert(f.items, math.min(u.index, #f.items + 1), u.item)
        say("success", "Restored '" .. u.item.name .. "'")
    elseif u.kind == "folder" then
        table.insert(state.folders, math.min(u.index, #state.folders + 1), u.folder)
        state.selected = u.folder.id
        say("success", "Restored folder '" .. u.folder.name .. "'")
    end
    save()
end

local function duplicate(id)
    local it, f, i = find_item(id)
    if not it then return end
    local c = copy(it)
    c.id = new_id()
    c.name = it.name .. " copy"
    c.runs, c.last_at, c.last_matched = 0, nil, nil
    table.insert(f.items, i + 1, c)
    save()
end

local function move_bookmark(id, folder_id)
    local it, f, i = find_item(id)
    local target = folder_by_id(folder_id)
    if not it or not target or target == f then return end
    table.remove(f.items, i)
    target.items[#target.items + 1] = it
    save()
    say("success", "Moved '" .. it.name .. "' to " .. target.name)
end

local function opt_value(v)
    if type(v) == "table" then return v.option end
    return v
end

local function describe_query(q)
    if type(q) ~= "table" then return "Bookmark" end
    local name = opt_value(q.name) or opt_value(q.type)
    if type(name) == "string" and name ~= "" then return name end
    local f = q.filters
    local cat = f and f.type_filters and f.type_filters.filters and f.type_filters.filters.category
    cat = cat and opt_value(cat.option or cat)
    if type(cat) == "string" and cat ~= "" then
        local pretty = cat:gsub("^.*%.", ""):gsub("^%l", string.upper)
        return pretty
    end
    if type(q.stats) == "table" then
        local rows = 0
        for _, g in ipairs(q.stats) do rows = rows + #(g.filters or {}) end
        if rows > 0 then return rows .. " stat search" end
    end
    return "Bookmark"
end

local function query_summary(q)
    if type(q) ~= "table" then return "Empty search" end
    local parts = {}
    local t = opt_value(q.type)
    local n = opt_value(q.name)
    if type(n) == "string" and n ~= "" and type(t) == "string" and t ~= "" then parts[#parts + 1] = t end
    local rows = 0
    if type(q.stats) == "table" then
        for _, g in ipairs(q.stats) do rows = rows + #(g.filters or {}) end
    end
    if rows > 0 then parts[#parts + 1] = rows .. (rows == 1 and " stat" or " stats") end
    local nf = 0
    if type(q.filters) == "table" then
        for _, g in pairs(q.filters) do
            if type(g) == "table" then
                for _ in pairs(g.filters or {}) do nf = nf + 1 end
            end
        end
    end
    if nf > 0 then parts[#parts + 1] = nf .. (nf == 1 and " filter" or " filters") end
    local status = opt_value(q.status)
    if type(status) == "string" and status ~= "" then
        local s = status:gsub("securable", "instant buyout"):gsub("_", " ")
        parts[#parts + 1] = s
    end
    if #parts == 0 then return "Any item" end
    return table.concat(parts, " · ")
end

local function sort_text(item)
    local s = SORTS[item.sort or 1] or SORTS[1]
    local d = DIRS[item.dir or 1] or DIRS[1]
    return s.label .. " " .. d.arrow
end

local function ago(t)
    if not t then return nil end
    local d = os.time() - t
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

local function thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function sort_arg(sort_index, dir_index)
    local s = SORTS[sort_index or 1] or SORTS[1]
    local d = DIRS[dir_index or 1] or DIRS[1]
    return { key = s.key, dir = d.key }
end

local function market_state()
    local st = core.market.get_state()
    if type(st) ~= "table" then return nil end
    return st
end

local function matched_of(st)
    if not st then return nil end
    local m = tonumber(st.matched)
    if m then return m end
    if type(st.ids) == "table" then return #st.ids end
    return tonumber(st.ids)
end

local function apply(item)
    local st = market_state()
    if not st or not st.open then
        say("warning", "Open the market window first.")
        return
    end
    if not st.ready then
        say("warning", "The market is still loading its filter data.")
        return
    end
    if st.searching then
        say("warning", "A search is still running.")
        return
    end
    if st.tab ~= "search" then
        local ok, reason = core.market.select_tab("search")
        if not ok then
            say("error", "Cannot open the search tab: " .. tostring(reason))
            return
        end
    end
    local q = {}
    for k, v in pairs(item.query) do q[k] = v end
    q.sort = sort_arg(item.sort, item.dir)
    local ok, reason = core.market.search(q)
    if ok then
        state.running = item.id
        state.was_searching = true
        item.runs = (item.runs or 0) + 1
        item.last_at = os.time()
        save()
        say("info", "Searching " .. item.name .. "…")
    elseif reason == "rate_limited" then
        say("warning", "The market limits searches: wait a moment and try again.")
    else
        say("error", "Search refused: " .. tostring(reason))
    end
end

local function track_search(st)
    if not state.running then return end
    if st and st.searching then
        state.was_searching = true
        return
    end
    local it = find_item(state.running)
    state.running = nil
    if it and st then
        local m = matched_of(st)
        it.last_matched = m
        save()
        say("success", it.name .. ": " .. (m and thousands(m) or "?") .. " results")
    end
end

local function save_current(folder, name)
    local q, reason = core.market.get_query()
    if not q then
        if reason == "not_open" then
            say("warning", "Open the market window to save its search.")
        else
            say("error", "Cannot read the search form: " .. tostring(reason))
        end
        return
    end
    local clean = trim(name)
    local item = {
        id = new_id(),
        name = clean ~= "" and clean or describe_query(q),
        query = q,
        sort = state.sort,
        dir = state.dir,
        runs = 0,
    }
    folder.items[#folder.items + 1] = item
    save()
    say("success", "Saved '" .. item.name .. "' to " .. folder.name)
    return item
end

local function parse_trade_input(input)
    input = trim(input)
    if input == "" then return nil, nil end
    local league, id = input:match("/trade2?/search/poe2/([^/]+)/([^/?#]+)")
    if league and id then return league:gsub("%%20", " "), id end
    league, id = input:match("^([^/]+)/([%w_%-]+)$")
    if league and id then return league, id end
    if input:match("^[%w_%-]+$") then return nil, input end
    return nil, nil
end

local function league_name()
    local rows = core.market.results(1)
    if type(rows) == "table" and rows[1] and type(rows[1].league) == "string" and rows[1].league ~= "" then
        return rows[1].league
    end
    local econ = core.economy.get_status()
    if type(econ) == "table" and type(econ.league) == "string" and econ.league ~= "" then
        return econ.league
    end
    return nil
end

local function import_url(input, folder, apply_now)
    local league, id = parse_trade_input(input)
    if not id then
        say("error", "That is not a trade link. Copy a pathofexile.com/trade2 search URL.")
        return
    end
    if not league then league = league_name() end
    if not league then
        say("error", "League unknown: paste the full trade URL.")
        return
    end
    if state.busy then
        say("warning", "An import is already running.")
        return
    end
    state.busy = true
    say("info", "Importing " .. id .. "…")
    local url = ("https://www.pathofexile.com/api/trade2/search/poe2/%s/%s"):format(league:gsub(" ", "%%20"), id)
    local req = core.http.get(url, { ["User-Agent"] = "Unlisted.PoE2 MarketAssistant" }, function(r)
        state.busy = false
        if not r or r.error then
            say("error", "Import failed: " .. tostring(r and r.error or "no response"))
            return
        end
        if r.status ~= 200 then
            say("error", "Import failed: HTTP " .. tostring(r.status))
            return
        end
        local data = core.http.json_decode(r.body or "")
        local q = data and (data.query or (data.result and data.result.query))
        if type(q) ~= "table" then
            say("error", "The trade site sent no search.")
            return
        end
        local item = {
            id = new_id(),
            name = describe_query(q),
            query = q,
            sort = state.sort,
            dir = state.dir,
            runs = 0,
        }
        folder.items[#folder.items + 1] = item
        save()
        say("success", "Imported '" .. item.name .. "' into " .. folder.name)
        if apply_now then apply(item) end
    end)
    if not req then
        state.busy = false
        say("error", "The host refused the request.")
    end
end

local function paste_import()
    local text = core.imgui.get_clipboard_text()
    if type(text) ~= "string" or trim(text) == "" then
        say("warning", "The clipboard is empty: copy a trade link first.")
        return
    end
    import_url(text, selected_folder(), false)
end

local function col(c, a)
    return { c[1], c[2], c[3], a or c[4] or 255 }
end

local function mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, (a[4] or 255) + ((b[4] or 255) - (a[4] or 255)) * t }
end

local function status_color(theme, kind)
    if kind == "error" then return theme.error end
    if kind == "success" then return theme.success end
    if kind == "warning" then return theme.warning end
    return theme.info
end

local function status_icon(kind)
    if kind == "error" then return "circle-x" end
    if kind == "success" then return "circle-check" end
    if kind == "warning" then return "triangle-alert" end
    return "info"
end

local function utf8_trim(s)
    local n = #s
    repeat
        n = n - 1
    until n <= 0 or bit32.band(string.byte(s, n + 1) or 0, 0xC0) ~= 0x80
    return s:sub(1, n)
end

local function fit(p, s, maxw, size, font)
    local key = s .. "\0" .. math.floor(maxw) .. "\0" .. size .. "\0" .. (font or "")
    local hit = ui.fits[key]
    if hit then return hit end
    local out = s
    if p:measure(s, { size = size, font = font }) > maxw then
        out = s
        while #out > 0 do
            out = utf8_trim(out)
            if p:measure(out .. "…", { size = size, font = font }) <= maxw then break end
        end
        out = out .. "…"
    end
    if ui.fit_count > 600 then
        ui.fits, ui.fit_count = {}, 0
    end
    ui.fits[key] = out
    ui.fit_count = ui.fit_count + 1
    return out
end

local function visible_items(folder)
    local f = trim(ui.filter):lower()
    if f == "" then return folder.items end
    local out = {}
    for _, f2 in ipairs(state.folders) do
        for _, it in ipairs(f2.items) do
            local hay = (it.name .. " " .. query_summary(it.query)):lower()
            if hay:find(f, 1, true) then out[#out + 1] = it end
        end
    end
    return out
end

local function ui_scale()
    local _, h = core.render.screen_size()
    local k = (h or 1080) / 1250
    if k < 0.7 then k = 0.7 elseif k > 1.6 then k = 1.6 end
    return k
end

local function dock_rect(k, w, h)
    local tabs = core.market.get_tabs()
    local x0, y0, x1, th
    if type(tabs) == "table" then
        for _, t in ipairs(tabs) do
            if t.shown and t.x and t.y then
                if not x0 or t.x < x0 then x0 = t.x end
                if not y0 or t.y < y0 then y0 = t.y end
                local r = t.x + (t.w or 0)
                if not x1 or r > x1 then x1 = r end
                th = th or t.h
            end
        end
    end
    if not x0 then
        local sw, sh = core.render.screen_size()
        return math.floor((sw or 1920) * 0.02), math.floor((sh or 1080) * 0.48), w, h
    end
    local u = (th or 54) / 54
    local left = x0 - 62 * u
    local right = x1 + 62 * u
    local width = math.min(w, right - left)
    local bottom = y0 + 952 * u
    local height = state.collapsed and h or math.min(h, math.floor(400 * u))
    return math.floor(left + (right - left - width) * 0.5), math.floor(bottom - height), math.floor(width), height
end

local function draw_button(p, theme, x, y, w, h, label, icon, kind, hovered, k)
    local r = h * 0.5
    if kind == "primary" then
        if hovered then p:glow(x, y, w, h, { color = col(theme.accent, 90), size = 8 * k, rounding = r }) end
        p:rect(x, y, w, h, { gradient = { col(theme.accent), col(theme.accent2) }, rounding = r })
        if hovered then p:rect(x, y, w, h, { color = { 255, 255, 255, 30 }, rounding = r }) end
    else
        p:rect(x, y, w, h, {
            color = hovered and col(theme.raised, 255) or col(theme.raised, 200),
            rounding = r,
            border = hovered and col(theme.accent, 140) or { 255, 255, 255, 22 },
            border_width = 1,
        })
    end
    local fg = kind == "primary" and col(theme.ink) or (hovered and col(theme.text) or col(theme.text2))
    local size = 13 * k
    local iw = icon and size + 4 * k or 0
    local tw = label ~= "" and p:measure(label, { size = size, font = "semibold" }) or 0
    local cx = x + (w - iw - tw - (label ~= "" and icon and 2 * k or 0)) * 0.5
    if icon then
        p:icon(cx, y + (h - size) * 0.5, icon, { size = size, color = fg })
        cx = cx + iw + 2 * k
    end
    if label ~= "" then
        local _, th = p:measure(label, { size = size, font = "semibold" })
        p:text(cx, y + (h - th) * 0.5, label, { size = size, font = "semibold", color = fg })
    end
end

local function pill(p, x, y, text, color, k, right_align)
    local size = 11.5 * k
    local tw, th = p:measure(text, { size = size, font = "semibold" })
    local w, h = tw + 14 * k, th + 6 * k
    if right_align then x = x - w end
    p:rect(x, y, w, h, { color = col(color, 34), rounding = h * 0.5, border = col(color, 110), border_width = 1 })
    p:text(x + 7 * k, y + 3 * k, text, { size = size, font = "semibold", color = col(color) })
    return w, h
end

local L = {}

local function layout(x, y, w, h, k)
    L.k = k
    L.x, L.y, L.w, L.h = x, y, w, h
    L.pad = 14 * k
    L.head = 52 * k
    L.collapse = { x = x + w - L.pad - 30 * k, y = y + 11 * k, w = 30 * k, h = 30 * k }
    L.dock = { x = L.collapse.x - 36 * k, y = L.collapse.y, w = 30 * k, h = 30 * k }
    L.drag = { x = x, y = y, w = L.dock.x - x - 4 * k, h = L.head }
    if state.collapsed then return end
    local top = y + L.head
    L.foot = 34 * k
    L.side = { x = x + L.pad, y = top + 4 * k, w = 184 * k, h = h - L.head - L.foot - 8 * k }
    L.frow = 34 * k
    local mx = L.side.x + L.side.w + 14 * k
    local mw = x + w - L.pad - mx
    L.tool = { y = top + 4 * k, h = 36 * k }
    L.paste = { x = x + w - L.pad - 40 * k, y = L.tool.y, w = 40 * k, h = L.tool.h }
    L.save = { x = L.paste.x - 8 * k - 168 * k, y = L.tool.y, w = 168 * k, h = L.tool.h }
    L.filter = { x = mx, y = L.tool.y, w = L.save.x - 8 * k - mx, h = L.tool.h }
    L.list = { x = mx, y = L.tool.y + L.tool.h + 10 * k, w = mw }
    L.list.h = y + h - L.foot - L.list.y - 4 * k
    L.row = 50 * k
    L.rows = math.max(1, math.floor(L.list.h / L.row))
    L.footer = { x = x + L.pad, y = y + h - L.foot, w = w - L.pad * 2, h = L.foot }
    L.undo = { x = x + w - L.pad - 70 * k, y = L.footer.y + 5 * k, w = 70 * k, h = 24 * k }
end

local function draw_header(p, theme, st, k)
    local x, y, w = L.x, L.y, L.w
    local ix, iy, is = x + L.pad, y + 11 * k, 30 * k
    p:rect(ix, iy, is, is, { gradient = { col(theme.accent), col(theme.accent2) }, rounding = 9 * k })
    p:icon(ix + is * 0.5, iy + 7 * k, "store", { size = 16 * k, color = col(theme.ink), align = "center" })
    local tx = ix + is + 12 * k
    p:text(tx, y + 10 * k, "Market Assistant", { size = 16 * k, font = "bold", color = col(theme.text) })
    local label, color
    if not st or not st.ready then
        label, color = "Loading filters", theme.warning
    elseif st.searching or state.running then
        label, color = "Searching", theme.accent
    elseif st.loading then
        label, color = "Loading listings", theme.info
    else
        label, color = "Ready", theme.success
    end
    local sub_y = y + 31 * k
    local dot = 6 * k
    if label == "Searching" or label == "Loading listings" then
        local t = (now() / 1000) % 1
        p:arc(tx + dot * 0.5, sub_y + 6 * k, dot * 0.6, t * 6.283, t * 6.283 + 4.2, { thickness = 2 * k, color = col(color) })
    else
        p:circle(tx + dot * 0.5, sub_y + 6 * k, dot * 0.5, { color = col(color) })
    end
    local info = label
    local m = matched_of(st)
    if st and st.query_id and m then
        info = label .. "  ·  " .. thousands(tonumber(st.loaded) or 0) .. " of " .. thousands(m) .. " loaded"
    end
    p:text(tx + dot + 7 * k, sub_y, info, { size = 12 * k, color = col(theme.text2) })

    local function icon_btn(r, icon, hovered, tip)
        p:rect(r.x, r.y, r.w, r.h, {
            color = hovered and col(theme.raised, 255) or { 0, 0, 0, 0 },
            rounding = 8 * k,
            border = hovered and { 255, 255, 255, 30 } or { 0, 0, 0, 0 },
            border_width = 1,
        })
        p:icon(r.x + r.w * 0.5, r.y + (r.h - 15 * k) * 0.5, icon, { size = 15 * k, color = hovered and col(theme.text) or col(theme.muted), align = "center" })
    end
    icon_btn(L.collapse, state.collapsed and "chevron-down" or "chevron-up", ui.hover == "collapse")
    icon_btn(L.dock, state.pos and "pin" or "move", ui.hover == "dock")
    if not state.collapsed then
        p:line(x + L.pad, y + L.head, x + w - L.pad, y + L.head, { thickness = 1, color = { 255, 255, 255, 18 } })
    end
end

local function draw_sidebar(p, theme, k)
    local s = L.side
    p:text(s.x + 4 * k, s.y + 2 * k, "FOLDERS", { size = 10.5 * k, font = "semibold", color = col(theme.muted) })
    local y = s.y + 20 * k
    local maxy = s.y + s.h - L.frow
    local start = ui.fscroll + 1
    for i = start, #state.folders do
        if y + L.frow > maxy + 1 then break end
        local f = state.folders[i]
        local sel = f.id == state.selected and trim(ui.filter) == ""
        local hov = ui.fhover == f.id
        if sel then
            p:rect(s.x, y, s.w, L.frow - 4 * k, { gradient = { col(theme.accent, 46), col(theme.accent2, 14) }, rounding = 8 * k })
            p:rect(s.x, y + 7 * k, 3 * k, L.frow - 18 * k, { color = col(theme.accent), rounding = 2 * k })
        elseif hov then
            p:rect(s.x, y, s.w, L.frow - 4 * k, { color = { 255, 255, 255, 12 }, rounding = 8 * k })
        end
        local fg = sel and col(theme.text) or (hov and col(theme.text) or col(theme.text2))
        p:icon(s.x + 12 * k, y + (L.frow - 4 * k - 14 * k) * 0.5, "folder-open", { size = 14 * k, color = sel and col(theme.accent) or col(theme.muted) })
        local count = tostring(#f.items)
        local cw = p:measure(count, { size = 11 * k, font = "semibold" }) + 12 * k
        local name = fit(p, f.name, s.w - 44 * k - cw, 13 * k, sel and "semibold" or "medium")
        local _, th = p:measure(name, { size = 13 * k })
        p:text(s.x + 34 * k, y + (L.frow - 4 * k - th) * 0.5, name, { size = 13 * k, font = sel and "semibold" or "medium", color = fg })
        local bh = 18 * k
        p:rect(s.x + s.w - cw - 6 * k, y + (L.frow - 4 * k - bh) * 0.5, cw, bh, { color = sel and col(theme.accent, 40) or { 255, 255, 255, 14 }, rounding = bh * 0.5 })
        p:text(s.x + s.w - cw * 0.5 - 6 * k, y + (L.frow - 4 * k - bh) * 0.5 + 2.5 * k, count, { size = 11 * k, font = "semibold", color = sel and col(theme.accent) or col(theme.text2), align = "center" })
        y = y + L.frow
    end
    local ny = s.y + s.h - L.frow + 4 * k
    local hov = ui.hover == "newfolder"
    p:rect(s.x, ny, s.w, L.frow - 4 * k, {
        color = hov and { 255, 255, 255, 12 } or { 0, 0, 0, 0 },
        rounding = 8 * k,
        border = hov and col(theme.accent, 120) or { 255, 255, 255, 26 },
        border_width = 1,
    })
    local _, th = p:measure("New folder", { size = 12.5 * k })
    p:icon(s.x + 12 * k, ny + (L.frow - 4 * k - 13 * k) * 0.5, "plus", { size = 13 * k, color = hov and col(theme.accent) or col(theme.muted) })
    p:text(s.x + 32 * k, ny + (L.frow - 4 * k - th) * 0.5, "New folder", { size = 12.5 * k, font = "medium", color = hov and col(theme.text) or col(theme.text2) })
end

local function draw_toolbar(p, theme, k)
    local f = L.filter
    local focused = ui.filter_active
    p:rect(f.x, f.y, f.w, f.h, {
        color = col(theme.ink, 200),
        rounding = f.h * 0.5,
        border = focused and col(theme.accent, 170) or { 255, 255, 255, 26 },
        border_width = 1,
    })
    p:icon(f.x + 14 * k, f.y + (f.h - 14 * k) * 0.5, "search", { size = 14 * k, color = focused and col(theme.accent) or col(theme.muted) })
    draw_button(p, theme, L.save.x, L.save.y, L.save.w, L.save.h, "Save current", "plus", "primary", ui.hover == "save", k)
    draw_button(p, theme, L.paste.x, L.paste.y, L.paste.w, L.paste.h, "", state.busy and "hourglass" or "download", "secondary", ui.hover == "paste", k)
end

local function draw_list(p, theme, st, items, k)
    local l = L.list
    local n = #items
    local max_scroll = math.max(0, n - L.rows)
    if ui.scroll > max_scroll then ui.scroll = max_scroll end
    if n == 0 then
        local cy = l.y + l.h * 0.5
        local filtered = trim(ui.filter) ~= ""
        p:circle(l.x + l.w * 0.5, cy - 26 * k, 22 * k, { color = col(theme.accent, 26), border = col(theme.accent, 90), border_width = 1 })
        p:icon(l.x + l.w * 0.5, cy - 35 * k, filtered and "search" or "star", { size = 18 * k, color = col(theme.accent), align = "center" })
        p:text(l.x + l.w * 0.5, cy + 6 * k, filtered and "Nothing matches" or "No bookmarks yet", { size = 14 * k, font = "semibold", color = col(theme.text), align = "center" })
        p:text(l.x + l.w * 0.5, cy + 26 * k, filtered and "Try another word." or "Build a search on the left, then press Save current.", { size = 12 * k, color = col(theme.text2), align = "center" })
        return
    end
    local y = l.y
    for i = ui.scroll + 1, math.min(n, ui.scroll + L.rows) do
        local it = items[i]
        local hov = ui.hover == it.id
        local running = state.running == it.id
        local rh = L.row - 6 * k
        if running then
            p:glow(l.x, y, l.w, rh, { color = col(theme.accent, 70), size = 8 * k, rounding = 10 * k })
            p:rect(l.x, y, l.w, rh, { gradient = { col(theme.accent, 40), col(theme.accent2, 20) }, rounding = 10 * k, border = col(theme.accent, 160), border_width = 1 })
        elseif hov then
            p:rect(l.x, y, l.w, rh, { color = col(theme.raised, 255), rounding = 10 * k, border = col(theme.accent, 90), border_width = 1 })
        else
            p:rect(l.x, y, l.w, rh, { color = col(theme.raised, 150), rounding = 10 * k, border = { 255, 255, 255, 12 }, border_width = 1 })
        end

        local bx, bs = l.x + 10 * k, 28 * k
        local by = y + (rh - bs) * 0.5
        if running then
            local t = (now() / 1000) % 1
            p:circle(bx + bs * 0.5, by + bs * 0.5, bs * 0.5, { color = col(theme.accent, 30) })
            p:arc(bx + bs * 0.5, by + bs * 0.5, bs * 0.36, t * 6.283, t * 6.283 + 4.4, { thickness = 2.5 * k, color = col(theme.accent) })
        elseif hov then
            p:circle(bx + bs * 0.5, by + bs * 0.5, bs * 0.5, { color = col(theme.accent) })
            p:icon(bx + bs * 0.5 + 1 * k, by + (bs - 13 * k) * 0.5, "play", { size = 13 * k, color = col(theme.ink), align = "center" })
        else
            p:circle(bx + bs * 0.5, by + bs * 0.5, bs * 0.5, { color = { 255, 255, 255, 10 }, border = { 255, 255, 255, 30 }, border_width = 1 })
            p:icon(bx + bs * 0.5 + 1 * k, by + (bs - 12 * k) * 0.5, "play", { size = 12 * k, color = col(theme.text2), align = "center" })
        end

        local right = l.x + l.w - 12 * k
        local meta = sort_text(it)
        local mw = p:measure(meta, { size = 11.5 * k, font = "semibold" }) + 14 * k
        local res_text
        if it.last_matched then res_text = thousands(it.last_matched) .. " hits" end
        local rw = 0
        if res_text then
            rw = p:measure(res_text, { size = 11.5 * k, font = "semibold" }) + 14 * k
        end
        local tx = bx + bs + 12 * k
        local text_w = right - tx - mw - rw - 16 * k
        local name = fit(p, it.name, text_w, 14 * k, "semibold")
        p:text(tx, y + 7 * k, name, { size = 14 * k, font = "semibold", color = col(theme.text) })
        local detail = query_summary(it.query)
        local when = ago(it.last_at)
        if when then detail = detail .. "  ·  " .. when end
        p:text(tx, y + 25 * k, fit(p, detail, text_w, 11.5 * k), { size = 11.5 * k, color = col(theme.text2) })

        local py = y + (rh - 20 * k) * 0.5
        local pw = pill(p, right, py, meta, theme.text2, k, true)
        if res_text then
            pill(p, right - pw - 6 * k, py, res_text, theme.accent, k, true)
        end
        y = y + L.row
    end
    if n > L.rows then
        local track_h = L.rows * L.row - 6 * k
        local bar_h = math.max(18 * k, track_h * L.rows / n)
        local bar_y = l.y + (track_h - bar_h) * (ui.scroll / max_scroll)
        p:rect(l.x + l.w + 4 * k, l.y, 3 * k, track_h, { color = { 255, 255, 255, 14 }, rounding = 2 * k })
        p:rect(l.x + l.w + 4 * k, bar_y, 3 * k, bar_h, { color = col(theme.accent, 180), rounding = 2 * k })
    end
end

local function draw_footer(p, theme, k)
    local f = L.footer
    p:line(f.x, f.y, f.x + f.w, f.y, { thickness = 1, color = { 255, 255, 255, 18 } })
    local fresh = state.status and (now() - state.status_at) < 8000
    local ty = f.y + 10 * k
    if fresh then
        local c = status_color(theme, state.status_kind)
        p:icon(f.x + 2 * k, ty, status_icon(state.status_kind), { size = 13 * k, color = col(c) })
        local maxw = f.w - 24 * k - (state.undo and L.undo.w + 8 * k or 0)
        p:text(f.x + 22 * k, ty, fit(p, state.status, maxw, 12 * k, "medium"), { size = 12 * k, font = "medium", color = col(c) })
    else
        p:text(f.x + 2 * k, ty, "Click to search  ·  Right-click for options  ·  Drag the title to move", { size = 11.5 * k, color = col(theme.muted) })
    end
    if state.undo and fresh then
        local u = L.undo
        local hov = ui.hover == "undo"
        p:rect(u.x, u.y, u.w, u.h, { color = hov and col(theme.accent, 50) or col(theme.accent, 24), rounding = u.h * 0.5, border = col(theme.accent, 140), border_width = 1 })
        p:text(u.x + u.w * 0.5, u.y + 5 * k, "Undo", { size = 11.5 * k, font = "semibold", color = col(theme.accent), align = "center" })
    end
end

local function draw_panel(p, theme, st, items, k)
    local x, y, w, h = L.x, L.y, L.w, L.h
    p:glow(x, y, w, h, { color = { 0, 0, 0, 160 }, size = 18 * k, rounding = 16 * k })
    p:glass(x, y, w, h, { rounding = 16 * k, ink = 0.86 })
    p:rect(x, y, w, h, { rounding = 16 * k, border = { 255, 255, 255, 26 }, border_width = 1 })
    p:rect(x + 16 * k, y, w - 32 * k, 2 * k, { gradient = { col(theme.accent, 0), col(theme.accent, 220) }, rounding = 1 })
    p:rect(x + w * 0.5, y, w * 0.5 - 16 * k, 2 * k, { gradient = { col(theme.accent2, 220), col(theme.accent2, 0) }, rounding = 1 })
    draw_header(p, theme, st, k)
    if state.collapsed then return end
    draw_sidebar(p, theme, k)
    draw_toolbar(p, theme, k)
    draw_list(p, theme, st, items, k)
    draw_footer(p, theme, k)
end

local function hit(id, r)
    core.imgui.set_cursor_screen_pos(r.x, r.y)
    local clicked = core.imgui.invisible_button(id, math.max(1, r.w), math.max(1, r.h))
    local hovered = core.imgui.is_item_hovered()
    local right = core.imgui.is_item_clicked("right")
    return clicked, hovered, right
end

local function in_rect(mx, my, r)
    return mx >= r.x and mx <= r.x + r.w and my >= r.y and my <= r.y + r.h
end

local POPUP_COLORS = nil

local function push_theme(theme)
    POPUP_COLORS = {
        { "popup_bg", col(theme.ink, 245) },
        { "border", { 255, 255, 255, 30 } },
        { "text", col(theme.text) },
        { "text_disabled", col(theme.muted) },
        { "header", col(theme.accent, 50) },
        { "header_hovered", col(theme.accent, 70) },
        { "header_active", col(theme.accent, 100) },
        { "frame_bg", { 0, 0, 0, 0 } },
        { "frame_bg_hovered", { 0, 0, 0, 0 } },
        { "frame_bg_active", { 0, 0, 0, 0 } },
        { "button", col(theme.raised, 255) },
        { "button_hovered", col(theme.accent, 90) },
        { "button_active", col(theme.accent, 140) },
        { "separator", { 255, 255, 255, 24 } },
        { "check_mark", col(theme.accent) },
        { "input_text_cursor", col(theme.accent) },
        { "text_selected_bg", col(theme.accent, 80) },
    }
    for _, c in ipairs(POPUP_COLORS) do core.imgui.push_style_color(c[1], c[2]) end
    core.imgui.push_style_var("popup_rounding", 10)
    core.imgui.push_style_var("frame_rounding", 6)
    core.imgui.push_style_var("popup_border_size", 1)
end

local function pop_theme()
    core.imgui.pop_style_var(3)
    core.imgui.pop_style_color(#POPUP_COLORS)
end

local function begin_popup(id)
    core.imgui.push_style_var("window_padding", 12, 10)
    core.imgui.push_style_var("item_spacing", 8, 6)
    local open = core.imgui.begin_popup(id)
    if not open then core.imgui.pop_style_var(2) end
    return open
end

function end_popup()
    core.imgui.end_popup()
    core.imgui.pop_style_var(2)
end

local function item_menu(theme)
    if not begin_popup("ma_item_ctx") then return end
    local it = ui.ctx and find_item(ui.ctx)
    if not it then
        core.imgui.close_current_popup()
        end_popup()
        return
    end
    core.imgui.text_colored(col(theme.text2), it.name)
    core.imgui.separator()
    if core.imgui.menu_item("Run search") then apply(it) end
    if core.imgui.menu_item("Rename…") then
        ui.rename = { kind = "item", id = it.id }
        ui.rename_buf = it.name
        ui.focus = true
        ui.open_rename = true
    end
    if core.imgui.begin_menu("Sort by") then
        for i, s in ipairs(SORTS) do
            if core.imgui.menu_item(s.label, nil, (it.sort or 1) == i) then
                it.sort = i
                save()
            end
        end
        core.imgui.end_menu()
    end
    if core.imgui.begin_menu("Direction") then
        for i, d in ipairs(DIRS) do
            if core.imgui.menu_item(d.label .. " " .. d.arrow, nil, (it.dir or 1) == i) then
                it.dir = i
                save()
            end
        end
        core.imgui.end_menu()
    end
    if #state.folders > 1 and core.imgui.begin_menu("Move to") then
        local _, home = find_item(it.id)
        for _, f in ipairs(state.folders) do
            if core.imgui.menu_item(f.name, nil, f == home, f ~= home) then move_bookmark(it.id, f.id) end
        end
        core.imgui.end_menu()
    end
    if core.imgui.menu_item("Duplicate") then duplicate(it.id) end
    if core.imgui.menu_item("Copy search as text") then
        core.imgui.set_clipboard_text(core.http.json_encode(it.query) or "")
        say("success", "Copied the search of '" .. it.name .. "'")
    end
    core.imgui.separator()
    core.imgui.push_style_color("text", col(theme.error))
    if core.imgui.menu_item("Delete") then remove_bookmark(it.id) end
    core.imgui.pop_style_color(1)
    end_popup()
end

local function folder_menu(theme)
    if not begin_popup("ma_folder_ctx") then return end
    local f = ui.fctx and folder_by_id(ui.fctx)
    if not f then
        core.imgui.close_current_popup()
        end_popup()
        return
    end
    core.imgui.text_colored(col(theme.text2), f.name)
    core.imgui.separator()
    if core.imgui.menu_item("Rename…") then
        ui.rename = { kind = "folder", id = f.id }
        ui.rename_buf = f.name
        ui.focus = true
        ui.open_rename = true
    end
    local _, idx = folder_by_id(f.id)
    if core.imgui.menu_item("Move up", nil, false, idx > 1) then
        state.folders[idx], state.folders[idx - 1] = state.folders[idx - 1], state.folders[idx]
        save()
    end
    if core.imgui.menu_item("Move down", nil, false, idx < #state.folders) then
        state.folders[idx], state.folders[idx + 1] = state.folders[idx + 1], state.folders[idx]
        save()
    end
    core.imgui.separator()
    core.imgui.push_style_color("text", col(theme.error))
    if core.imgui.menu_item("Delete folder", nil, false, #state.folders > 1 or #f.items > 0) then remove_folder(f.id) end
    core.imgui.pop_style_color(1)
    end_popup()
end

local function text_popup(id, title, buf, hint, k)
    if not begin_popup(id) then return nil end
    core.imgui.text(title)
    core.imgui.set_next_item_width(260 * k)
    if ui.focus then
        core.imgui.set_keyboard_focus_here()
        ui.focus = false
    end
    core.imgui.push_style_color("frame_bg", { 255, 255, 255, 14 })
    local enter, v = core.imgui.input_text("##" .. id .. "_in", buf, { hint = hint, auto_select_all = true, enter_returns_true = true })
    core.imgui.pop_style_color(1)
    local ok = core.imgui.button("Save", 124 * k, 0)
    core.imgui.same_line()
    local cancel = core.imgui.button("Cancel", 128 * k, 0)
    local result = { value = v }
    if ok or enter then
        result.done = true
        core.imgui.close_current_popup()
    elseif cancel then
        result.cancel = true
        core.imgui.close_current_popup()
    end
    end_popup()
    return result
end

local function interact(theme, st, items, k)
    local hover = nil
    ui.fhover = nil
    local mx, my = core.imgui.get_mouse_pos()

    local _, dh = hit("##ma_drag", L.drag)
    if core.imgui.is_item_activated() then
        ui.drag = { mx = mx, my = my, x = L.x, y = L.y }
    end
    if ui.drag and core.imgui.is_item_active() then
        local nx = math.floor(ui.drag.x + (mx - ui.drag.mx))
        local ny = math.floor(ui.drag.y + (my - ui.drag.my))
        if math.abs(mx - ui.drag.mx) + math.abs(my - ui.drag.my) > 3 then state.pos = { x = nx, y = ny } end
    elseif ui.drag then
        ui.drag = nil
        save()
    end

    local c, ch = hit("##ma_collapse", L.collapse)
    if ch then hover = "collapse" end
    if c then
        state.collapsed = not state.collapsed
        save()
    end
    core.imgui.set_item_tooltip(state.collapsed and "Expand" or "Collapse")
    local d, dhv = hit("##ma_dock", L.dock)
    if dhv then hover = "dock" end
    if d then
        state.pos = nil
        save()
    end
    core.imgui.set_item_tooltip(state.pos and "Snap back into the market window" or "Drag the title to move")

    if not state.collapsed then
        local s = L.side
        local y = s.y + 20 * k
        local maxy = s.y + s.h - L.frow
        for i = ui.fscroll + 1, #state.folders do
            if y + L.frow > maxy + 1 then break end
            local f = state.folders[i]
            local fc, fh, fr = hit("##ma_f" .. f.id, { x = s.x, y = y, w = s.w, h = L.frow - 4 * k })
            if fh then ui.fhover = f.id end
            if fc then
                state.selected = f.id
                ui.filter = ""
                ui.scroll = 0
                save()
            end
            if fr then
                ui.fctx = f.id
                core.imgui.open_popup("ma_folder_ctx")
            end
            if core.imgui.begin_drag_drop_target() then
                local id = core.imgui.accept_drag_drop_payload("MA_ITEM")
                if id then move_bookmark(tonumber(id), f.id) end
                core.imgui.end_drag_drop_target()
            end
            y = y + L.frow
        end
        local nf, nfh = hit("##ma_newfolder", { x = s.x, y = s.y + s.h - L.frow + 4 * k, w = s.w, h = L.frow - 4 * k })
        if nfh then hover = "newfolder" end
        if nf then
            ui.newfolder_buf = ""
            ui.focus = true
            core.imgui.open_popup("ma_newfolder")
        end
        if in_rect(mx, my, s) then
            local wheel = core.imgui.get_mouse_wheel()
            if wheel and wheel ~= 0 then
                local visible = math.floor((s.h - 20 * k - L.frow) / L.frow)
                ui.fscroll = math.max(0, math.min(#state.folders - visible, ui.fscroll - (wheel > 0 and 1 or -1)))
            end
        end

        local f = L.filter
        core.imgui.set_cursor_screen_pos(f.x + 34 * k, f.y + (f.h - core.imgui.get_frame_height()) * 0.5)
        core.imgui.set_next_item_width(f.w - 46 * k)
        local _, v = core.imgui.input_text("##ma_filter", ui.filter, { hint = "Search all bookmarks…" })
        ui.filter_active = core.imgui.is_item_active()
        if v ~= ui.filter then
            ui.filter = v
            ui.scroll = 0
        end

        local sc, sh = hit("##ma_save", L.save)
        if sh then hover = "save" end
        if sc then save_current(selected_folder()) end
        core.imgui.set_item_tooltip("Save the market's search form as a bookmark in " .. selected_folder().name)

        local pc, ph = hit("##ma_paste", L.paste)
        if ph then hover = "paste" end
        if pc then paste_import() end
        core.imgui.set_item_tooltip("Import the trade link in your clipboard")

        local l = L.list
        local y2 = l.y
        for i = ui.scroll + 1, math.min(#items, ui.scroll + L.rows) do
            local it = items[i]
            local rc, rh, rr = hit("##ma_i" .. it.id, { x = l.x, y = y2, w = l.w, h = L.row - 6 * k })
            if rh then hover = it.id end
            if rc then apply(it) end
            if rr then
                ui.ctx = it.id
                core.imgui.open_popup("ma_item_ctx")
            end
            if rh then core.imgui.set_item_tooltip(query_summary(it.query) .. "\nSorted by " .. sort_text(it) .. ((it.runs or 0) > 0 and ("\nRun " .. it.runs .. " times") or "")) end
            if core.imgui.begin_drag_drop_source() then
                core.imgui.set_drag_drop_payload("MA_ITEM", tostring(it.id))
                core.imgui.text("Move '" .. it.name .. "' to a folder")
                core.imgui.end_drag_drop_source()
            end
            y2 = y2 + L.row
        end
        if in_rect(mx, my, l) then
            local wheel = core.imgui.get_mouse_wheel()
            if wheel and wheel ~= 0 then
                ui.scroll = math.max(0, math.min(math.max(0, #items - L.rows), ui.scroll - (wheel > 0 and 1 or -1)))
            end
        end

        if state.undo and state.status and (now() - state.status_at) < 8000 then
            local uc, uh = hit("##ma_undo", L.undo)
            if uh then hover = "undo" end
            if uc then undo() end
        end
    end

    item_menu(theme)
    folder_menu(theme)

    if ui.open_rename then
        core.imgui.open_popup("ma_rename")
        ui.open_rename = false
    end
    local r = text_popup("ma_rename", "Rename", ui.rename_buf, "Name", k)
    if r then
        ui.rename_buf = r.value
        if r.done and ui.rename then
            local clean = trim(ui.rename_buf)
            if clean ~= "" then
                if ui.rename.kind == "item" then
                    local it = find_item(ui.rename.id)
                    if it then it.name = clean end
                else
                    local f = folder_by_id(ui.rename.id)
                    if f then f.name = clean end
                end
                save()
            end
            ui.rename = nil
        elseif r.cancel then
            ui.rename = nil
        end
    end

    local nfr = text_popup("ma_newfolder", "New folder", ui.newfolder_buf, "Folder name", k)
    if nfr then
        ui.newfolder_buf = nfr.value
        if nfr.done then
            local f = add_folder(ui.newfolder_buf)
            say("success", "Created folder '" .. f.name .. "'")
        end
    end

    ui.hover = hover
end

local function draw_pinguu_overlay()
    if not state.overlay then return end
    local st = market_state()
    if not st or not st.open then return end
    track_search(st)

    local theme = core.ui.theme()
    local k = ui_scale()
    local W = math.floor(820 * k)
    local H = state.collapsed and math.floor(52 * k) or math.floor(392 * k)
    local x, y
    if state.pos then
        local sw, sh = core.render.screen_size()
        x = math.max(0, math.min(state.pos.x, (sw or 1920) - 120))
        y = math.max(0, math.min(state.pos.y, (sh or 1080) - 52 * k))
    else
        x, y, W, H = dock_rect(k, W, H)
    end
    layout(x, y, W, H, k)

    local items = state.collapsed and {} or visible_items(selected_folder())
    local p = core.render.painter()
    if p then draw_panel(p, theme, st, items, k) end

    core.imgui.set_next_window_pos(x, y, "always")
    core.imgui.set_next_window_size(W, H, "always")
    core.imgui.push_style_var("window_padding", 0, 0)
    core.imgui.push_style_var("window_border_size", 0)
    push_theme(theme)
    core.imgui.begin_window("##marketassistant", {
        no_title_bar = true,
        no_resize = true,
        no_move = true,
        no_scrollbar = true,
        no_scroll_with_mouse = true,
        no_collapse = true,
        no_background = true,
        no_focus_on_appearing = true,
    })
    interact(theme, st, items, k)
    core.imgui.end_window()
    core.imgui.pop_style_var(2)
    pop_theme()
end

local kit = core.ui.kit

local function sort_labels()
    local t = {}
    for i, s in ipairs(SORTS) do t[i] = s.label end
    return t
end

local function stat_row(st)
    local total = 0
    for _, f in ipairs(state.folders) do total = total + #f.items end
    local runs, last = 0, nil
    for _, f in ipairs(state.folders) do
        for _, it in ipairs(f.items) do
            runs = runs + (it.runs or 0)
            if it.last_at and (not last or it.last_at > last.last_at) then last = it end
        end
    end
    kit.grid(4, function(i)
        if i == 1 then
            local v = "Closed"
            if st and st.open then v = st.ready and "Ready" or "Loading" end
            kit.stat("Market", v, { icon = "store" })
        elseif i == 2 then
            kit.stat("Bookmarks", total, { icon = "star", unit = #state.folders .. (#state.folders == 1 and " folder" or " folders") })
        elseif i == 3 then
            local m = matched_of(st)
            kit.stat("Last search", m and thousands(m) or "-", { icon = "search", unit = m and "results" or nil })
        else
            kit.stat("Searches run", runs, { icon = "zap", unit = last and ("last: " .. last.name) or nil })
        end
    end, { min = 200 })
end

local function bookmark_body(folder, it)
    kit.field("Name", function()
        local ch, v, entered = kit.input("name" .. it.id, state.rename_buf)
        if ch then state.rename_buf = v end
        if entered or (ch and trim(v) ~= "") then
            local clean = trim(state.rename_buf)
            if clean ~= "" and clean ~= it.name then
                it.name = clean
                save()
            end
        end
    end)
    kit.field("Sort by", function()
        local ch, idx = kit.dropdown("sort" .. it.id, sort_labels(), it.sort or 1)
        if ch then
            it.sort = idx
            save()
        end
    end)
    kit.field("Direction", function()
        local ch, idx = kit.segmented("dir" .. it.id, { "Ascending ↑", "Descending ↓" }, it.dir or 1)
        if ch then
            it.dir = idx
            save()
        end
    end)
    if #state.folders > 1 then
        kit.field("Folder", function()
            local names, cur = {}, 1
            for i, f in ipairs(state.folders) do
                names[i] = f.name
                if f == folder then cur = i end
            end
            local ch, idx = kit.dropdown("move" .. it.id, names, cur)
            if ch and state.folders[idx] ~= folder then
                move_bookmark(it.id, state.folders[idx].id)
                state.selected = state.folders[idx].id
            end
        end)
    end
    kit.field("", function()
        if kit.button("Run search", { kind = "primary", icon = "play" }) then apply(it) end
        kit.same_line()
        if kit.button("Duplicate", { kind = "ghost", icon = "copy" }) then duplicate(it.id) end
    end)
end

local function bookmarks_card()
    local folder = selected_folder()
    kit.card("Bookmarks", function()
        local names, index = {}, 1
        for i, f in ipairs(state.folders) do
            names[i] = f.name .. " · " .. #f.items
            if f.id == state.selected then index = i end
        end
        local ch, pick = kit.tabs("folders", names, index)
        if ch then
            state.selected = state.folders[pick].id
            state.open_key = nil
            save()
            folder = selected_folder()
        end
        kit.space(4)
        local nch, nv, entered = kit.input("newfolder", state.new_folder, { hint = "New folder name", reserve = 300 })
        if nch then state.new_folder = nv end
        kit.same_line()
        if (kit.button("Add folder", { kind = "ghost", icon = "plus" }) or entered) and trim(state.new_folder) ~= "" then
            add_folder(state.new_folder)
            state.new_folder = ""
            folder = selected_folder()
        end
        kit.same_line()
        if kit.button("Delete " .. folder.name, { kind = "danger", icon = "trash-2" }) then
            remove_folder(folder.id)
            folder = selected_folder()
        end
        kit.space(6)
        if #folder.items == 0 then
            kit.empty("star", "No bookmarks in " .. folder.name, "Open the market, build a search and press Save current search.")
            return
        end
        local rows = {}
        for i, it in ipairs(folder.items) do
            local detail = query_summary(it.query)
            local when = ago(it.last_at)
            rows[i] = {
                key = tostring(it.id),
                title = it.name,
                icon = state.running == it.id and "hourglass" or "search",
                badge = sort_text(it),
                detail = it.last_matched and (thousands(it.last_matched) .. " results" .. (when and (" · " .. when) or "")) or detail,
                tooltip = detail,
            }
        end
        local ev = kit.sortable("bm" .. folder.id, rows, {
            open = state.open_key,
            removable = true,
            remove_icon = "trash-2",
            row_height = 36,
            body = function(i)
                local it = folder.items[i]
                if it then bookmark_body(folder, it) end
            end,
        })
        if ev then
            if ev.kind == "move" then
                local it = table.remove(folder.items, ev.from)
                table.insert(folder.items, ev.to, it)
                save()
            elseif ev.kind == "open" then
                if state.open_key == ev.key then
                    state.open_key = nil
                else
                    state.open_key = ev.key
                    local it = folder.items[ev.index]
                    state.rename_buf = it and it.name or ""
                end
            elseif ev.kind == "remove" then
                local it = folder.items[ev.index]
                if it then remove_bookmark(it.id) end
            end
        end
    end)
end

local function add_card()
    kit.card("Add a search", function()
        if kit.button("Save current search", { kind = "primary", icon = "plus" }) then
            save_current(selected_folder())
        end
        kit.space(8)
        kit.text("Or import a trade link:", { muted = true })
        local ch, v, entered = kit.input("url", state.url, { hint = "pathofexile.com/trade2/search/poe2/…" })
        if ch then state.url = v end
        if kit.button("Import", { icon = "download" }) or entered then
            import_url(state.url, selected_folder(), false)
            state.url = ""
        end
        kit.same_line()
        if kit.button("Import and run", { kind = "ghost", icon = "play" }) then
            import_url(state.url, selected_folder(), true)
            state.url = ""
        end
    end)
end

local function overlay_card()
    kit.card("In-game panel", function()
        local ch, v = kit.toggle("Show beside the market", state.overlay, { default = true })
        if ch then
            state.overlay = v
            save()
        end
        kit.field("New bookmarks sort by", function()
            local c2, idx = kit.dropdown("defsort", sort_labels(), state.sort)
            if c2 then
                state.sort = idx
                save()
            end
        end, { changed = state.sort ~= 1 })
        kit.field("Direction", function()
            local c3, idx = kit.segmented("defdir", { "Asc ↑", "Desc ↓" }, state.dir)
            if c3 then
                state.dir = idx
                save()
            end
        end, { changed = state.dir ~= 1 })
        if state.pos then
            if kit.button("Snap panel back into the market", { kind = "ghost", icon = "pin" }) then
                state.pos = nil
                save()
            end
        end
    end)
end

function on_workspace()
    local st = market_state()
    if st then track_search(st) end
    kit.heading("Market Assistant", { icon = "store" })
    stat_row(st)
    if state.status and (now() - state.status_at) < 10000 then
        kit.space(8)
        kit.callout(state.status_kind, state.status)
    end
    kit.space(8)
    kit.columns({ 3, 2 }, function(c)
        if c == 1 then
            bookmarks_card()
        else
            add_card()
            overlay_card()
        end
    end)
end

function on_unload()
    save()
end

load()

-- SDK 36: use the foreground layer for this plugin only. Restore the default
-- even if drawing returns early or raises an error, so other plugins are unaffected.
function on_render()
    local set_depth = core.render.set_depth
    if type(set_depth) ~= "function" then
        draw_pinguu_overlay()
        return
    end
    set_depth("top")
    local ok, err = pcall(draw_pinguu_overlay)
    set_depth()
    if not ok then error(err, 0) end
end
