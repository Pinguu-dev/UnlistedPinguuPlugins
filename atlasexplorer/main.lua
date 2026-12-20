local PANEL = "Atlas Explorer"
local imgui = core.imgui

local cfg = {
    show = core.ui.checkbox({ id = "show", label = "Show the Atlas Explorer window", panel = PANEL, default = true }),
    only_atlas = core.ui.checkbox({ id = "only_atlas", label = "Only while the Atlas is open", panel = PANEL, default = true }),
    auto_load = core.ui.checkbox({ id = "auto_load", label = "Load Atlas tiles while the Atlas is open", panel = PANEL, default = true,
        tooltip = "Asks the game for more Atlas blocks so more nodes get indexed" }),
    attempted_cost = core.ui.slider_int({ id = "attempted_cost", label = "Jump cost of an attempted map", panel = PANEL, default = 2, min = 1, max = 10 }),
    max_rows = core.ui.slider_int({ id = "max_rows", label = "Rows shown at most", panel = PANEL, default = 300, min = 50, max = 2000 }),
}

local SORTS = { "Cost", "Value", "Name", "Status", "Favorites" }
local STATUS_ORDER = { ["Available"] = 1, ["In progress"] = 2, ["Failed"] = 3, ["Attempted"] = 4, ["Unattempted"] = 5, ["Locked"] = 6, ["Completed"] = 7 }

local cache = { rows = {}, count = 0, loaded = false, dirty = false, saved_at = -math.huge, changed_at = 0 }
local fav = {}
local ui = { query = "", sort = 1, desc = false, only_reward = false, hide_completed = true, selected = nil, results = {}, sig = nil, total = 0 }
local timers = { index = -math.huge, load = -math.huge, open_at = -math.huge, open = false }
local price_cache = {}
local points_by_row = nil

local function now() return core.get_update_time() end

local function load_cache()
    if cache.loaded then return end
    cache.loaded = true
    local saved = core.storage.get("cache")
    if type(saved) == "table" then
        for k, r in pairs(saved) do
            if type(r) == "table" then
                cache.rows[k] = r
                cache.count = cache.count + 1
            end
        end
    end
    local f = core.storage.get("fav")
    if type(f) == "table" then fav = f end
    cache.changed_at = now()
end

local function save_cache(force)
    if not cache.dirty then return end
    if not force and now() - cache.saved_at < 30000 then return end
    cache.saved_at = now()
    cache.dirty = false
    pcall(core.storage.set, "cache", cache.rows)
end

local function points_rows()
    if points_by_row then return points_by_row end
    points_by_row = {}
    for _, r in ipairs(core.endgame.get_static_nodes() or {}) do
        if r.atlas_row and (r.points or 0) > 0 then points_by_row[r.atlas_row] = r.points end
    end
    return points_by_row
end

local function status_of(st)
    st = st or {}
    if st.in_progress then return "In progress" end
    if st.completed then return "Completed" end
    if st.failed then return "Failed" end
    if st.traversable then return "Available" end
    if st.attempted then return "Attempted" end
    if st.unlock_met == false then return "Locked" end
    return "Unattempted"
end

local function key_of(x, y)
    return tostring(math.floor(x)) .. "," .. tostring(math.floor(y))
end

local function flags_of(n)
    local st = n.state or {}
    local out = {}
    if st.corrupted then out[#out + 1] = "Corrupted" end
    if st.nexus then out[#out + 1] = "Nexus" end
    if st.cleansed then out[#out + 1] = "Cleansed" end
    if st.citadel then out[#out + 1] = "Citadel" end
    if st.unique then out[#out + 1] = "Unique" end
    if st.tower then out[#out + 1] = "Tower" end
    if st.simulacrum then out[#out + 1] = "Simulacrum" end
    if st.powerful_boss then out[#out + 1] = "Boss" end
    return out
end

local function index_nodes()
    local nodes = core.endgame.get_nodes()
    if type(nodes) ~= "table" then return end
    local pts = points_rows()
    local id_key = {}
    for _, n in ipairs(nodes) do
        if n.id and n.x and n.y then id_key[n.id] = key_of(n.x, n.y) end
    end
    local changed = false
    for _, n in ipairs(nodes) do
        local k = id_key[n.id]
        if k then
            local links = {}
            for _, c in ipairs(n.connections or {}) do
                if id_key[c] then links[#links + 1] = id_key[c] end
            end
            local content = {}
            for _, c in ipairs(n.content or {}) do content[#content + 1] = tostring(c) end
            for _, f in ipairs(flags_of(n)) do content[#content + 1] = f end
            local sh = n.submitted_hideout or {}
            local row = {
                k = k, x = n.x, y = n.y,
                n = tostring(n.area_name or n.area or "Unknown"),
                s = status_of(n.state),
                at = n.state and n.state.attempted and true or nil,
                c = content,
                r = sh.reward_text and tostring(sh.reward_text) or nil,
                o = sh.owner and tostring(sh.owner) or nil,
                b = n.biome and tostring(n.biome) or nil,
                t = n.map_type and tostring(n.map_type) or nil,
                p = n.atlas_row and pts[n.atlas_row] or nil,
                l = links,
            }
            local old = cache.rows[k]
            if not old then cache.count = cache.count + 1 end
            if not old or old.s ~= row.s or old.r ~= row.r or old.o ~= row.o or #(old.l or {}) ~= #links then changed = true end
            cache.rows[k] = row
        end
    end
    if changed then
        cache.dirty = true
        cache.changed_at = now()
    end
end

local function price_of(name)
    local t = now()
    local c = price_cache[name]
    if c and (c.v > 0 or t - c.at < 15000) then return c.v end
    local ok, p = pcall(core.economy.get_price, name)
    local v = ok and type(p) == "table" and tonumber(p.chaos) or 0
    price_cache[name] = { v = v, at = t }
    return v
end

local function reward_value(text)
    if not text or text == "" then return 0 end
    local qty, name = text:match("^%s*(%d+)%s*x%s+(.+)$")
    qty = tonumber(qty) or 1
    name = name or text
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    return price_of(name) * qty
end

local function compute_costs()
    local extra = cfg.attempted_cost:get()
    local dist, open, done = {}, {}, {}
    local function cost(r) return r.at and extra or 1 end
    for k, r in pairs(cache.rows) do
        if r.s == "Available" or r.s == "Failed" or r.s == "In progress" then
            dist[k] = cost(r)
            open[#open + 1] = k
        end
    end
    while #open > 0 do
        local bi, bd = 1, math.huge
        for i, k in ipairs(open) do
            if dist[k] < bd then bi, bd = i, dist[k] end
        end
        local k = table.remove(open, bi)
        if not done[k] then
            done[k] = true
            local r = cache.rows[k]
            if r and r.s ~= "Completed" and r.s ~= "Locked" then
                for _, nk in ipairs(r.l or {}) do
                    local m = cache.rows[nk]
                    if m and not done[nk] and m.s ~= "Completed" then
                        local nd = dist[k] + cost(m)
                        if nd < (dist[nk] or math.huge) then
                            dist[nk] = nd
                            open[#open + 1] = nk
                        end
                    end
                end
            end
        end
    end
    return dist
end

local function rebuild()
    local q = ui.query:lower()
    local dist = compute_costs()
    local out = {}
    for k, r in pairs(cache.rows) do
        local hay = (r.n .. " " .. (r.o or "") .. " " .. (r.r or "") .. " " .. table.concat(r.c or {}, " ") .. " " .. (r.b or "") .. " " .. (r.t or "") .. " " .. r.s):lower()
        local ok = q == "" or hay:find(q, 1, true) ~= nil
        if ok and ui.only_reward and not r.r then ok = false end
        if ok and ui.hide_completed and r.s == "Completed" and q == "" then ok = false end
        if ok then
            out[#out + 1] = { row = r, cost = dist[k], value = reward_value(r.r), fav = fav[k] == true }
        end
    end
    local mode = SORTS[ui.sort]
    local function cmp(a, b)
        if mode == "Name" then
            if a.row.n ~= b.row.n then return a.row.n < b.row.n end
        elseif mode == "Value" then
            if a.value ~= b.value then return a.value > b.value end
        elseif mode == "Status" then
            local sa, sb = STATUS_ORDER[a.row.s] or 9, STATUS_ORDER[b.row.s] or 9
            if sa ~= sb then return sa < sb end
        elseif mode == "Favorites" then
            if a.fav ~= b.fav then return a.fav end
        end
        local ca, cb = a.cost or math.huge, b.cost or math.huge
        if ca ~= cb then return ca < cb end
        return a.row.k < b.row.k
    end
    table.sort(out, function(a, b)
        if ui.desc then return cmp(b, a) end
        return cmp(a, b)
    end)
    ui.results = out
    ui.total = cache.count
end

local function results_sig()
    return table.concat({ ui.query, tostring(ui.sort), tostring(ui.desc), tostring(ui.only_reward), tostring(ui.hide_completed),
        tostring(cache.changed_at), tostring(cfg.attempted_cost:get()) }, "|")
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    load_cache()
    local t = now()
    if t - timers.open_at > 500 then
        timers.open_at = t
        local ok, o = pcall(core.endgame.is_open)
        timers.open = ok and o == true
    end
    if timers.open then
        if t - timers.index > 2000 then
            timers.index = t
            local ok, err = pcall(index_nodes)
            if not ok then core.log_warning("Atlas Explorer: " .. tostring(err)) end
        end
        if cfg.auto_load:get() and t - timers.load > 600 then
            timers.load = t
            pcall(core.endgame.load_tiles)
        end
    end
    save_cache(false)
end

local function jump(row)
    ui.selected = row.k
    local ok, res = pcall(core.endgame.center_camera, { x = row.x, y = row.y })
    if not ok or not res then
        ui.note = "Open the Atlas to jump to a node"
    else
        ui.note = nil
    end
end

local function content_text(r)
    local list = r.c or {}
    local out = {}
    for i = 1, math.min(#list, 3) do out[#out + 1] = list[i] end
    if #list > 3 then out[#out + 1] = "+" .. (#list - 3) end
    return table.concat(out, ", ")
end

function on_render()
    if core.get_stage() ~= core.stage.IN_GAME or not cfg.show:get() then return end
    if cfg.only_atlas:get() and not timers.open then return end
    local sig = results_sig()
    if sig ~= ui.sig then
        ui.sig = sig
        rebuild()
    end
    imgui.set_next_window_size(980, 600, "first_use")
    local visible = imgui.begin_window("Atlas Explorer##atlasexplorer", {})
    if visible then
        imgui.text_colored({ 110, 170, 255, 255 }, string.format("%d results  /  %d indexed", #ui.results, ui.total))
        if ui.note then
            imgui.same_line()
            imgui.text_colored({ 255, 180, 90, 255 }, ui.note)
        end
        local ch, q = imgui.input_text("##query", ui.query, { hint = "Map, player, reward, content or biome..." })
        if ch then ui.query = q end
        imgui.same_line()
        if imgui.button("Clear") then ui.query = "" end
        imgui.same_line()
        if imgui.button("Refresh") then
            timers.index = -math.huge
            cache.changed_at = now()
        end
        imgui.same_line()
        local cs, si = imgui.combo("Sort##sort", ui.sort, SORTS)
        if cs then ui.sort = si end
        imgui.same_line()
        local cd, dv = imgui.checkbox("Descending", ui.desc)
        if cd then ui.desc = dv end
        local cr, rv = imgui.checkbox("Only player hideouts with a reward", ui.only_reward)
        if cr then ui.only_reward = rv end
        imgui.same_line()
        local cc, hv = imgui.checkbox("Hide completed", ui.hide_completed)
        if cc then ui.hide_completed = hv end
        if imgui.begin_table("atlas_rows", 7, { borders = true, row_bg = true, resizable = true, scroll_y = true, h = -1 }) then
            imgui.table_setup_column("Map", { width_stretch = true })
            imgui.table_setup_column("Status", { width = 90 })
            imgui.table_setup_column("Cost", { width = 45 })
            imgui.table_setup_column("Content", { width_stretch = true })
            imgui.table_setup_column("Reward / player", { width_stretch = true })
            imgui.table_setup_column("Value", { width = 70 })
            imgui.table_setup_column("", { width = 60 })
            imgui.table_headers_row()
            local limit = math.min(#ui.results, cfg.max_rows:get())
            for i = 1, limit do
                local e = ui.results[i]
                local r = e.row
                imgui.table_next_row()
                imgui.table_next_column()
                local clicked = imgui.selectable((e.fav and "* " or "") .. r.n .. "##row" .. r.k, ui.selected == r.k, { allow_double_click = true })
                if clicked then
                    ui.selected = r.k
                    if imgui.is_mouse_double_clicked(0) then jump(r) end
                end
                if imgui.is_item_hovered() then
                    imgui.set_tooltip(string.format("%s\nBiome: %s\nType: %s\nAt %d, %d%s", r.n, r.b or "-", r.t or "-", r.x, r.y, r.p and ("\nAtlas points: " .. r.p) or ""))
                end
                imgui.table_next_column()
                imgui.text(r.s)
                imgui.table_next_column()
                imgui.text(e.cost and string.format("%g", e.cost) or "-")
                imgui.table_next_column()
                imgui.text(content_text(r))
                imgui.table_next_column()
                local ctx = r.r or ""
                if r.o and r.o ~= "" then ctx = (ctx ~= "" and (ctx .. "  -  ") or "") .. r.o end
                if ctx == "" and r.p then ctx = r.p .. " atlas points" end
                imgui.text(ctx)
                imgui.table_next_column()
                imgui.text(e.value > 0 and string.format("%.0fc", e.value) or "")
                imgui.table_next_column()
                if imgui.button((e.fav and "-" or "+") .. "##fav" .. r.k) then
                    fav[r.k] = not e.fav or nil
                    pcall(core.storage.set, "fav", fav)
                    cache.changed_at = now()
                end
                if imgui.is_item_hovered() then imgui.set_tooltip(e.fav and "Remove favourite" or "Add favourite") end
                imgui.same_line()
                if imgui.button(">##jump" .. r.k) then jump(r) end
                if imgui.is_item_hovered() then imgui.set_tooltip("Move the Atlas camera to this map") end
            end
            if #ui.results > limit then
                imgui.table_next_row()
                imgui.table_next_column()
                imgui.text_colored({ 160, 160, 160, 255 }, string.format("... %d more, narrow the search", #ui.results - limit))
            end
            imgui.end_table()
        end
    end
    imgui.end_window()
end

function on_unload()
    save_cache(true)
end
