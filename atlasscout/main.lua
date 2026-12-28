local kit = core.ui.kit

local ICONS = {}
for _, name in ipairs(core.ui.icons() or {}) do ICONS[name] = true end

local function ic(...)
    for _, name in ipairs({ ... }) do
        if ICONS[name] then return name end
    end
    return nil
end

local REFRESH_MS = 15000
local WAYSTONE_SCAN_MS = 5000
local SORTS = { "Nearest", "Highest score", "Best score per jump" }
local TABS = { "Targets", "Route", "Filters", "Scores", "Progress" }

local settings = {
    fog = core.ui.checkbox{ id = "fog", label = "Remove the Atlas fog", panel = "Overlay", default = true, tooltip = "Hides the black fog of war on the Endgame Atlas. Pins that are not revealed yet stay hidden." },
    show_hidden = core.ui.checkbox{ id = "show_hidden", label = "Show map nodes still hidden in the fog", panel = "Overlay", default = true, tooltip = "Marks the nodes the game knows but does not draw yet, with their map name and content." },
    overlay = core.ui.checkbox{ id = "overlay", label = "Show the target list over the Atlas", panel = "Overlay", default = true },
    overlay_x = core.ui.slider_int{ id = "overlay_x", label = "Position X (from the right edge)", panel = "Overlay", default = 40, min = 0, max = 2000 },
    overlay_y = core.ui.slider_int{ id = "overlay_y", label = "Position Y", panel = "Overlay", default = 160, min = 0, max = 2000 },
    overlay_rows = core.ui.slider_int{ id = "overlay_rows", label = "Targets shown", panel = "Overlay", default = 8, min = 3, max = 25 },
    labels = core.ui.checkbox{ id = "labels", label = "Write the content next to the nodes on the Atlas", panel = "Overlay", default = true },
    label_names = core.ui.checkbox{ id = "label_names", label = "Also write the map name", panel = "Overlay", default = true },
    label_all = core.ui.checkbox{ id = "label_all", label = "Label nodes without content too", panel = "Overlay", default = false },
    show_path = core.ui.checkbox{ id = "show_path", label = "Draw the way to the selected target", panel = "Route", default = true },
    show_route = core.ui.checkbox{ id = "show_route", label = "Plan a route over several targets", panel = "Route", default = true },
    route_size = core.ui.slider_int{ id = "route_size", label = "Stops in the route", panel = "Route", default = 5, min = 2, max = 12 },
    auto_pan = core.ui.checkbox{ id = "auto_pan", label = "Move the Atlas to the next target when it opens", panel = "Route", default = true },
    next_key = core.ui.keybind{ id = "next_key", label = "Next target key (moves the Atlas camera)", panel = "Hotkeys", default = 0 },
    preset_key = core.ui.keybind{ id = "preset_key", label = "Next filter preset key", panel = "Hotkeys", default = 0 },
}

local DEFAULT_PRESETS = {
    { name = "All content", filters = {} },
    { name = "Bosses", filters = { PowerfulMapBoss = true } },
    { name = "Breach", filters = { BreachCity = true } },
}

local store = core.storage.get("scout")
if type(store) ~= "table" then store = {} end
store.filters = type(store.filters) == "table" and store.filters or {}
store.presets = type(store.presets) == "table" and #store.presets > 0 and store.presets or DEFAULT_PRESETS
store.weights = type(store.weights) == "table" and store.weights or {}
store.waystones = type(store.waystones) == "table" and store.waystones or {}
store.preset = tonumber(store.preset) or 1
store.sort = tonumber(store.sort) or 1
if store.hide_done == nil then store.hide_done = true end
if store.flip == nil then store.flip = false end

local function save()
    core.storage.set("scout", store)
end

local data = { nodes = {}, by_id = {}, index = {}, adj = {}, dist = {}, parent = {}, current = nil, at = nil, content_list = {}, bounds = nil }
local ui = { selected = nil, hover = nil, check = 0, next_waystones = 0, tab = 1, show = 12, notice = nil, cycle = 0 }
local view = { zoom = 1, cx = nil, cy = nil, drag = nil }
local route = { stops = {}, legs = {}, jumps = 0, dirty = true }

local COLORS = {
    PowerfulMapBoss = { 255, 80, 80, 255 },
    Breach = { 190, 110, 255, 255 },
    Essence = { 80, 220, 210, 255 },
    Delirium = { 220, 220, 235, 255 },
    Ritual = { 255, 120, 60, 255 },
    Expedition = { 255, 170, 60, 255 },
    Strongbox = { 245, 200, 70, 255 },
    Shrine = { 90, 160, 255, 255 },
    RogueExile = { 250, 230, 110, 255 },
    Headhunter = { 255, 215, 0, 255 },
    Fortress = { 170, 200, 120, 255 },
    StoneCircle = { 150, 220, 150, 255 },
}

local DEFAULT_WEIGHTS = {
    Headhunter = 10,
    PowerfulMapBoss = 5,
    Breach = 3,
    Essence = 2,
    Delirium = 3,
    Ritual = 2,
    Expedition = 2,
    Strongbox = 1,
    Shrine = 1,
    RogueExile = 1,
}

local SHORT = { PowerfulMapBoss = "BOSS", BreachCity = "Breach" }

local function tint(c, a)
    return { c[1] or c.r or 255, c[2] or c.g or 255, c[3] or c.b or 255, a }
end

local function content_color(id)
    for key, col in pairs(COLORS) do
        if tostring(id):find(key, 1, true) then return col end
    end
    return { 120, 200, 255, 255 }
end

local function pretty(id)
    local s = tostring(id):gsub("(%l)(%u)", "%1 %2"):gsub("(%u)(%u%l)", "%1 %2")
    return s
end

local function short(id)
    if SHORT[id] then return SHORT[id] end
    local s = pretty(id)
    if #s > 16 then s = s:sub(1, 15) .. "." end
    return s
end

local function weight(id)
    local w = store.weights[id]
    if type(w) == "number" then return w end
    for key, v in pairs(DEFAULT_WEIGHTS) do
        if tostring(id):find(key, 1, true) then return v end
    end
    return 1
end

local function score(n)
    local total = 0
    for _, c in ipairs(n.content or {}) do total = total + weight(c) end
    return total
end

local function owned_tier_for(required)
    if not required or required <= 0 then return true end
    for key, count in pairs(store.waystones) do
        local t = tonumber(tostring(key):sub(2))
        if t and t >= required and count > 0 then return true end
    end
    return false
end

local function scan_waystones()
    local tiers = {}
    local function add(items)
        for _, it in ipairs(items or {}) do
            local w = core.endgame.get_waystone_info(it)
            if w and w.is_waystone and w.tier then
                local k = "t" .. tostring(w.tier)
                tiers[k] = (tiers[k] or 0) + (it.stack or 1)
            end
        end
    end
    add(core.inventory.get_items("main"))
    if core.game_ui.is_open("stash") == true then
        for _, tab in ipairs(core.stash.get_tabs() or {}) do
            if not tab.is_folder then add(core.stash.get_items(tab.index)) end
        end
        store.waystones = tiers
    else
        for k, v in pairs(store.waystones) do
            if not tiers[k] then tiers[k] = v end
        end
        store.waystones = tiers
    end
    save()
end

local function bfs(start)
    local dist, parent = {}, {}
    if not start or not data.by_id[start] then return dist, parent end
    dist[start] = 0
    local queue, head = { start }, 1
    while head <= #queue do
        local id = queue[head]
        head = head + 1
        for _, nb in ipairs(data.adj[id] or {}) do
            if dist[nb] == nil then
                dist[nb] = dist[id] + 1
                parent[nb] = id
                queue[#queue + 1] = nb
            end
        end
    end
    return dist, parent
end

local function path_between(parent, from, to)
    local out = {}
    local id = to
    local guard = 0
    while id and guard < 1000 do
        table.insert(out, 1, id)
        if id == from then return out end
        id = parent[id]
        guard = guard + 1
    end
    return nil
end

local function refresh(now)
    local nodes = core.endgame.get_nodes()
    if not nodes then return end
    local by_id, index, adj, counts = {}, {}, {}, {}
    local minx, maxx, miny, maxy = math.huge, -math.huge, math.huge, -math.huge
    for i, n in ipairs(nodes) do
        by_id[n.id] = n
        index[n.id] = i
        adj[n.id] = adj[n.id] or {}
        for _, c in ipairs(n.connections or {}) do
            adj[n.id][#adj[n.id] + 1] = c
            adj[c] = adj[c] or {}
            adj[c][#adj[c] + 1] = n.id
        end
        for _, c in ipairs(n.content or {}) do counts[c] = (counts[c] or 0) + 1 end
        if n.x < minx then minx = n.x end
        if n.x > maxx then maxx = n.x end
        if n.y < miny then miny = n.y end
        if n.y > maxy then maxy = n.y end
    end
    local list = {}
    for id, count in pairs(counts) do list[#list + 1] = { id = id, count = count } end
    table.sort(list, function(a, b) return a.count > b.count end)
    data.nodes, data.by_id, data.index, data.adj, data.content_list = nodes, by_id, index, adj, list
    data.by_xy = {}
    for _, n in ipairs(nodes) do data.by_xy[n.x .. ":" .. n.y] = n end
    data.bounds = #nodes > 0 and { minx = minx, maxx = maxx, miny = miny, maxy = maxy } or nil
    local cur = core.endgame.get_current_node()
    data.current = cur and cur.id or data.current
    data.dist, data.parent = bfs(data.current)
    data.at = now
    route.dirty = true
end

local function any_filter()
    return next(store.filters) ~= nil
end

local function done(n)
    return n.state and n.state.pin_state == "complete"
end

local function matches(n)
    if store.hide_done and done(n) then return false end
    local content = n.content or {}
    if #content == 0 then return false end
    if not any_filter() then return true end
    for _, c in ipairs(content) do
        if store.filters[c] then return true end
    end
    return false
end

local function sort_value(n)
    local j = data.dist[n.id] or 999
    if store.sort == 2 then return -score(n) * 1000 + j end
    if store.sort == 3 then return -(score(n) / (1 + j)) * 1000 + j end
    return j * 1000 - score(n)
end

local function targets()
    local out = {}
    for _, n in ipairs(data.nodes) do
        if matches(n) and n.id ~= data.current then out[#out + 1] = n end
    end
    table.sort(out, function(a, b)
        local va, vb = sort_value(a), sort_value(b)
        if va ~= vb then return va < vb end
        return a.id < b.id
    end)
    return out
end

local function plan_route()
    route.dirty = false
    route.stops, route.legs, route.jumps = {}, {}, 0
    if not settings.show_route:get() or not data.current then return end
    local pool = {}
    for _, n in ipairs(targets()) do
        if data.dist[n.id] then pool[#pool + 1] = n end
        if #pool >= 40 then break end
    end
    local at = data.current
    local want = settings.route_size:get()
    while #route.stops < want and #pool > 0 do
        local dist, parent = bfs(at)
        local best, best_i, best_v = nil, nil, math.huge
        for i, n in ipairs(pool) do
            local d = dist[n.id]
            if d then
                local v
                if store.sort == 1 then
                    v = d
                else
                    v = d / math.max(0.5, score(n))
                end
                if v < best_v then best, best_i, best_v = n, i, v end
            end
        end
        if not best then break end
        local leg = path_between(parent, at, best.id)
        route.stops[#route.stops + 1] = best.id
        route.legs[#route.legs + 1] = leg or {}
        route.jumps = route.jumps + (dist[best.id] or 0)
        table.remove(pool, best_i)
        at = best.id
    end
end

local function node_title(n)
    return tostring(n.area_name or n.area or ("Node " .. n.id))
end

local function content_text(n)
    local parts = {}
    for _, c in ipairs(n.content or {}) do parts[#parts + 1] = pretty(c) end
    return table.concat(parts, ", ")
end

local function jumps_text(n)
    local j = data.dist[n.id]
    if j == nil then return "no path" end
    if j == 0 then return "here" end
    return j .. "j"
end

local function tier_text(n)
    local t = n.required_tier
    if not t or t <= 0 then return nil end
    return "T" .. t
end

local function show_in_atlas(n)
    if core.endgame.is_open() ~= true then
        ui.notice = "Open the Atlas first"
        return
    end
    local ok, why = core.endgame.center_camera(n.id)
    ui.notice = ok and ("Moved the Atlas to " .. node_title(n)) or ("Could not move the Atlas: " .. tostring(why))
end

local function next_target()
    local ids = {}
    if settings.show_route:get() and #route.stops > 0 then
        ids = route.stops
    else
        for _, n in ipairs(targets()) do ids[#ids + 1] = n.id end
    end
    if #ids == 0 then return end
    ui.cycle = ui.cycle % #ids + 1
    local n = data.by_id[ids[ui.cycle]]
    if n then
        ui.selected = n.id
        show_in_atlas(n)
    end
end

local function apply_preset(i)
    local preset = store.presets[i]
    if not preset then return end
    store.preset = i
    store.filters = {}
    for k, v in pairs(preset.filters or {}) do store.filters[k] = v end
    route.dirty = true
    ui.cycle = 0
    save()
end

local keys = { next = false, preset = false }
local fog = { applied = nil, at = -math.huge }

local function update_fog(now)
    local want = settings.fog:get() == true
    if want == fog.applied or now - fog.at < 2000 then return end
    fog.at = now
    local ok, why = core.endgame.set_atlas_fog_removed(want)
    if ok then
        fog.applied = want
    elseif fog.why ~= why then
        fog.why = why
        core.log_warning("Atlas Scout: fog removal refused: " .. tostring(why))
    end
end

function on_unload(reason)
    if fog.applied then pcall(core.endgame.set_atlas_fog_removed, false) end
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    update_fog(core.get_update_time())
    local now = core.get_update_time()
    local nk, pk = settings.next_key:get(), settings.preset_key:get()
    local ndown = nk ~= 0 and core.input.is_key_down(nk)
    local pdown = pk ~= 0 and core.input.is_key_down(pk)
    if ndown and not keys.next and core.endgame.is_open() == true then next_target() end
    if pdown and not keys.preset then
        apply_preset(store.preset % #store.presets + 1)
        ui.notice = "Filter preset: " .. tostring(store.presets[store.preset].name)
    end
    keys.next, keys.preset = ndown, pdown
    if now >= ui.next_waystones then
        ui.next_waystones = now + WAYSTONE_SCAN_MS
        pcall(scan_waystones)
    end
    if now < ui.check then return end
    ui.check = now + 500
    local open = core.endgame.is_open() == true
    if open and (not ui.was_open or now >= (ui.next_refresh or 0)) then
        ui.next_refresh = now + REFRESH_MS
        refresh(now)
        ui.pins_reset = true
        if not ui.was_open and settings.auto_pan:get() then
            if route.dirty then plan_route() end
            local first = route.stops[1] or (targets()[1] and targets()[1].id)
            if first and data.by_id[first] then
                ui.selected = first
                core.endgame.center_camera(first)
            end
        end
    end
    ui.was_open = open
    if route.dirty and #data.nodes > 0 then plan_route() end
end

local pins = { path = nil, checked_at = -math.huge }

local function find_pin_container()
    local function good(path)
        local el = core.game_ui.get_element(path)
        return el and (el.child_count or 0) >= 300
    end
    if good({ 24, 1, 7 }) then return { 24, 1, 7 } end
    local queue = { {} }
    local head = 1
    while head <= #queue and head < 400 do
        local path = queue[head]
        head = head + 1
        local el = core.game_ui.get_element(#path == 0 and "" or path, { children = true })
        for _, c in ipairs((el and el.children) or {}) do
            local p2 = {}
            for i, v in ipairs(path) do p2[i] = v end
            p2[#p2 + 1] = c.index
            if (c.child_count or 0) >= 300 and c.on_screen then return p2 end
            if (c.child_count or 0) > 0 and #p2 < 4 then queue[#queue + 1] = p2 end
        end
    end
    return nil
end

local function full_read(sw, sh)
    local el = core.game_ui.get_element(pins.path, { children = true })
    if not el or not el.children then
        pins.path = nil
        return
    end
    local order, visible = {}, {}
    for _, c in ipairs(el.children) do
        local r = c.rect
        if r and r.w and (r.x ~= 0 or r.y ~= 0) then
            order[#order + 1] = c.index
            local cx, cy = r.x + r.w / 2, r.y + r.h / 2
            if cx > -150 and cx < sw + 150 and cy > -150 and cy < sh + 150 then visible[#visible + 1] = #order end
        end
    end
    pins.order, pins.visible = order, visible
end

local function node_pins(sw, sh)
    local now = core.get_update_time()
    if not pins.path and now - pins.checked_at > 3000 then
        pins.checked_at = now
        pins.path = find_pin_container()
    end
    if not pins.path then return nil end
    local cx, cy = 0, 0
    if pins.order and pins.visible and pins.visible[1] then
        local ref = {}
        for k, v in ipairs(pins.path) do ref[k] = v end
        ref[#ref + 1] = pins.order[pins.visible[1]]
        local el = core.game_ui.get_element(ref)
        if el and el.rect then cx, cy = el.rect.x, el.rect.y end
    end
    local moved = pins.cam_x == nil or math.abs(cx - pins.cam_x) > 0.5 or math.abs(cy - pins.cam_y) > 0.5
    local was_moving = pins.moving
    pins.moving = moved
    pins.cam_x, pins.cam_y = cx, cy
    if ui.pins_reset then
        ui.pins_reset = false
        pins.full_at = nil
    end
    if pins.full_at == nil or (was_moving and not moved and now - pins.full_at > 400) then
        pins.full_at = now
        full_read(sw, sh)
        pins.cache = nil
    end
    if not pins.order or #pins.order ~= #data.nodes then return nil end
    if not moved and pins.cache then return pins.cache end
    local out = {}
    local base = #pins.path
    local path = {}
    for k, v in ipairs(pins.path) do path[k] = v end
    for _, i in ipairs(pins.visible or {}) do
        path[base + 1] = pins.order[i]
        local el = core.game_ui.get_element(path)
        if el and el.rect then out[i] = el.rect end
    end
    pins.cache = out
    return out
end

local function sdk_rects()
    local ok, list = pcall(core.endgame.get_node_rects, { margin = 80 })
    if not ok or type(list) ~= "table" or not data.by_xy then return nil end
    local out = {}
    for _, r in ipairs(list) do
        local n = data.by_xy[r.x .. ":" .. r.y]
        local i = n and data.index[n.id]
        if i then out[i] = { x = r.left, y = r.top, w = r.w, h = r.h } end
    end
    return out
end

local function center_of(r)
    return r.x + r.w / 2, r.y + r.h / 2
end

local function draw_chain(p, rects, chain, color, width)
    for k = 1, #chain - 1 do
        local ia, ib = data.index[chain[k]], data.index[chain[k + 1]]
        local ra, rb = ia and rects[ia], ib and rects[ib]
        if ra and rb then
            local ax, ay = center_of(ra)
            local bx, by = center_of(rb)
            p:line(ax, ay, bx, by, { thickness = width + 6, color = tint(color, 60) })
            p:line(ax, ay, bx, by, { thickness = width, color = tint(color, 230) })
        end
    end
end

local function draw_badge(p, x, y, text, color)
    local w = math.max(18, p:measure(text, { size = 11, font = "bold" }) + 10)
    p:rect(x - w / 2, y - 9, w, 18, { color = tint(color, 235), rounding = 9, border = { 0, 0, 0, 200 }, border_width = 1 })
    p:text(x, y - 7, text, { size = 11, font = "bold", color = { 15, 15, 20, 255 }, align = "center" })
end

local function draw_atlas(p, theme)
    local sw, sh = p:size()
    local rects = sdk_rects() or node_pins(sw, sh)
    if not rects then return end
    if settings.show_route:get() and #route.stops > 0 then
        for k, leg in ipairs(route.legs) do
            draw_chain(p, rects, leg, k == 1 and theme.accent or { 255, 200, 90, 255 }, k == 1 and 3 or 2)
        end
    end
    if settings.show_path:get() and ui.selected and ui.selected ~= data.current then
        local chain = path_between(data.parent, data.current, ui.selected)
        if chain then draw_chain(p, rects, chain, { 120, 230, 255, 255 }, 3) end
    end
    if settings.labels:get() then
        local names = settings.label_names:get()
        local all = settings.label_all:get()
        for i, r in pairs(rects) do
            local n = data.nodes[i]
            local cx, by = r.x + r.w / 2, r.y + r.h
            if n and cx > -50 and cx < sw + 50 and by > -20 and by < sh + 60 then
                local content = n.content or {}
                if #content > 0 or all then
                    local hit = matches(n)
                    local y = by + 2
                    if names then
                        local line = node_title(n)
                        local tt = tier_text(n)
                        if tt then line = line .. "  " .. tt end
                        local col = hit and theme.text or { 200, 200, 210, 200 }
                        if tt and not owned_tier_for(n.required_tier) then col = { 255, 110, 110, hit and 255 or 190 } end
                        p:text(cx, y, line, { size = 11, font = "semibold", color = col, align = "center", outline = { 0, 0, 0, 220 } })
                        y = y + 13
                    end
                    for _, c in ipairs(content) do
                        local col = content_color(c)
                        p:text(cx, y, short(c), { size = 10, font = "bold", color = { col[1], col[2], col[3], hit and 255 or 160 }, align = "center", outline = { 0, 0, 0, 220 } })
                        y = y + 12
                    end
                    if hit then
                        local sc = score(n)
                        local j = data.dist[n.id]
                        local top = (j and j > 0 and (j .. "j  ") or "") .. "*" .. sc
                        p:text(cx, r.y - 14, top, { size = 10, color = theme.muted, align = "center", outline = { 0, 0, 0, 220 } })
                    end
                end
            end
        end
    end
    for k, id in ipairs(route.stops) do
        local i = data.index[id]
        local r = i and rects[i]
        if r and settings.show_route:get() then
            local x, y = center_of(r)
            draw_badge(p, x + r.w / 2 + 6, y - r.h / 2 - 2, tostring(k), k == 1 and theme.accent or { 255, 200, 90, 255 })
        end
    end
    if ui.selected and data.index[ui.selected] and rects[data.index[ui.selected]] then
        local r = rects[data.index[ui.selected]]
        local x, y = center_of(r)
        p:circle(x, y, math.max(r.w, r.h) / 2 + 8, { color = { 0, 0, 0, 0 }, border = { 120, 230, 255, 255 }, border_width = 2 })
    end
end

local function remaining_for_filter()
    local total = 0
    for _, n in ipairs(data.nodes) do
        if not done(n) and #(n.content or {}) > 0 then
            if not any_filter() then
                total = total + 1
            else
                for _, c in ipairs(n.content or {}) do
                    if store.filters[c] then
                        total = total + 1
                        break
                    end
                end
            end
        end
    end
    return total
end

local function draw_overlay(p, theme)
    if not settings.overlay:get() then return end
    local list = targets()
    local sw = p:size()
    local rows = math.min(#list, settings.overlay_rows:get())
    local W, ROW = 340, 24
    local extra = (settings.show_route:get() and #route.stops > 0) and 20 or 0
    local h = 62 + extra + math.max(rows, 1) * ROW + 8
    local x = sw - W - settings.overlay_x:get()
    local y = settings.overlay_y:get()
    p:glow(x, y, W, h, { color = tint(theme.accent, 60), size = 16, rounding = 12 })
    p:glass(x, y, W, h, { rounding = 12, ink = 0.65 })
    p:rect(x, y, W, h, { color = { 0, 0, 0, 0 }, rounding = 12, border = tint(theme.accent, 90), border_width = 1 })
    p:text(x + 14, y + 10, "ATLAS SCOUT", { size = 13, font = "bold", color = theme.text, shadow = true })
    local preset = store.presets[store.preset]
    p:text(x + W - 14, y + 11, tostring(preset and preset.name or "Custom") .. "  |  " .. SORTS[store.sort], { size = 10, color = theme.accent, align = "right" })
    local cur = data.current and data.by_id[data.current]
    p:text(x + 14, y + 28, "At " .. (cur and node_title(cur) or "?") .. "   -   " .. remaining_for_filter() .. " left", { size = 10, color = theme.muted })
    local yy = y + 44
    if extra > 0 then
        p:text(x + 14, yy, "Route: " .. #route.stops .. " stops, " .. route.jumps .. " jumps", { size = 10, font = "semibold", color = { 255, 200, 90, 255 } })
        yy = yy + extra
    end
    if rows == 0 then
        p:text(x + 14, yy + 4, "Nothing matches the filters", { size = 12, color = theme.muted })
        return
    end
    for i = 1, rows do
        local n = list[i]
        local ry = yy + (i - 1) * ROW
        local col = content_color((n.content or {})[1])
        if ui.selected == n.id then p:rect(x + 6, ry - 2, W - 12, ROW - 2, { color = tint(col, 45), rounding = 6 }) end
        p:circle(x + 18, ry + 9, 5, { color = col })
        local name = node_title(n)
        if #name > 17 then name = name:sub(1, 16) .. ".." end
        p:text(x + 30, ry + 2, name, { size = 12, font = "semibold", color = theme.text, shadow = true })
        local tt = tier_text(n)
        if tt then
            p:text(x + 160, ry + 3, tt, { size = 10, font = "bold", color = owned_tier_for(n.required_tier) and { 140, 230, 150, 255 } or { 255, 110, 110, 255 }, shadow = true })
        end
        local ct = content_text(n)
        if #ct > 16 then ct = ct:sub(1, 15) .. ".." end
        p:text(x + 192, ry + 3, ct, { size = 10, color = theme.muted, shadow = true })
        p:text(x + W - 14, ry + 3, jumps_text(n) .. "  *" .. score(n), { size = 10, color = theme.muted, align = "right", shadow = true })
    end
end

local open_cache = { at = -math.huge, value = false }

local function atlas_open()
    local now = core.get_update_time()
    if now - open_cache.at > 250 then
        open_cache.at = now
        open_cache.value = core.endgame.is_open() == true
    end
    return open_cache.value
end

local function draw_hidden(p, theme)
    local pts = core.endgame.get_node_points({ include_hidden = true })
    if not pts or not data.by_xy then return end
    local sw, sh = core.render.screen_size()
    local names = settings.label_names:get()
    for _, pt in ipairs(pts) do
        if pt.hidden and pt.sx > -40 and pt.sx < sw + 40 and pt.sy > -40 and pt.sy < sh + 40 then
            local n = data.by_xy[pt.x .. ":" .. pt.y]
            local content = (n and n.content) or {}
            local hit = n and matches(n)
            local col = hit and theme.accent or { 190, 190, 200, 200 }
            p:circle(pt.sx, pt.sy, hit and 7 or 5, { color = { col[1], col[2], col[3], 170 }, border = { 0, 0, 0, 220 }, border_width = 1.5 })
            local y = pt.sy + 9
            if n and names then
                p:text(pt.sx, y, node_title(n), { size = 10, font = "semibold", color = { 220, 220, 230, hit and 255 or 170 }, align = "center", outline = { 0, 0, 0, 220 } })
                y = y + 12
            end
            for _, c in ipairs(content) do
                local cc = content_color(c)
                p:text(pt.sx, y, short(c), { size = 9, font = "bold", color = { cc[1], cc[2], cc[3], hit and 255 or 150 }, align = "center", outline = { 0, 0, 0, 220 } })
                y = y + 11
            end
        end
    end
end

local function draw_pinguu_overlay()
    if not atlas_open() or #data.nodes == 0 then return end
    local p = core.render.painter()
    local theme = core.ui.theme()
    local ok, err = pcall(draw_atlas, p, theme)
    if not ok and not ui.render_error then
        ui.render_error = tostring(err)
        core.log_warning("Atlas Scout: " .. ui.render_error)
    end
    if settings.show_hidden:get() then
        local okH, errH = pcall(draw_hidden, p, theme)
        if not okH and not ui.hidden_error then
            ui.hidden_error = tostring(errH)
            core.log_warning("Atlas Scout hidden: " .. ui.hidden_error)
        end
    end
    local ok2, err2 = pcall(draw_overlay, p, theme)
    if not ok2 and not ui.overlay_error then
        ui.overlay_error = tostring(err2)
        core.log_warning("Atlas Scout overlay: " .. ui.overlay_error)
    end
end

local function clip_segment(x1, y1, x2, y2, w, h)
    local t0, t1 = 0, 1
    local dx, dy = x2 - x1, y2 - y1
    local checks = { { -dx, x1 }, { dx, w - x1 }, { -dy, y1 }, { dy, h - y1 } }
    for _, c in ipairs(checks) do
        local pp, q = c[1], c[2]
        if pp == 0 then
            if q < 0 then return nil end
        else
            local r = q / pp
            if pp < 0 then
                if r > t1 then return nil end
                if r > t0 then t0 = r end
            else
                if r < t0 then return nil end
                if r < t1 then t1 = r end
            end
        end
    end
    return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

local function draw_map()
    local b = data.bounds
    if not b then
        kit.empty(ic("map", "info") or "info", "No Atlas data yet", "Open the Atlas in game once; the map fills in by itself")
        return
    end
    if not view.cx then
        view.cx, view.cy = (b.minx + b.maxx) / 2, (b.miny + b.maxy) / 2
    end
    if kit.button("", { kind = "ghost", icon = ic("zoom-in", "plus") }) then view.zoom = math.min(12, view.zoom * 1.5) end
    kit.same_line()
    if kit.button("", { kind = "ghost", icon = ic("zoom-out", "minus") }) then view.zoom = math.max(1, view.zoom / 1.5) end
    kit.same_line()
    if kit.button("Fit", { kind = "ghost", icon = ic("maximize", "expand") }) then
        view.zoom = 1
        view.cx, view.cy = (b.minx + b.maxx) / 2, (b.miny + b.maxy) / 2
    end
    kit.same_line()
    if kit.button("Me", { kind = "ghost", icon = ic("crosshair", "target") }) then
        local cur = data.current and data.by_id[data.current]
        if cur then
            view.cx, view.cy = cur.x, cur.y
            view.zoom = math.max(view.zoom, 3)
        end
    end
    kit.same_line()
    kit.text("Scroll to zoom, drag to move, click a node to select it", { muted = true })
    local theme = core.ui.theme()
    kit.canvas(nil, 460, function(p)
        local w, h = p:size()
        local base = math.min((w - 40) / math.max(1, b.maxx - b.minx), (h - 40) / math.max(1, b.maxy - b.miny))
        local sc = base * view.zoom
        if view.cx then
            local half_w, half_h = (w / 2) / sc, (h / 2) / sc
            view.cx = math.max(b.minx - half_w * 0.5, math.min(b.maxx + half_w * 0.5, view.cx))
            view.cy = math.max(b.miny - half_h * 0.5, math.min(b.maxy + half_h * 0.5, view.cy))
        end
        local function pos(x, y)
            local yy = store.flip and -(y - view.cy) or (y - view.cy)
            return w / 2 + (x - view.cx) * sc, h / 2 + yy * sc
        end
        p:rect(0, 0, w, h, { color = { 10, 12, 18, 220 }, rounding = 10 })
        local mx, my = p:mouse()
        local hovered, clicked = p:hit(0, 0, w, h)
        local down = core.input.is_key_down(0x01)
        local wheel = hovered and core.imgui.get_mouse_wheel() or 0
        local okr, cur_scroll = pcall(core.imgui.get_scroll_y)
        if okr then
            if wheel ~= 0 and view.last_scroll then
                pcall(core.imgui.set_scroll_y, view.last_scroll)
            else
                view.last_scroll = cur_scroll
            end
        end
        if wheel ~= 0 and mx then
            local gx = view.cx + (mx - w / 2) / sc
            local gy = view.cy + (store.flip and -(my - h / 2) or (my - h / 2)) / sc
            view.zoom = math.max(1, math.min(12, view.zoom * (1 + 0.15 * wheel)))
            sc = base * view.zoom
            view.cx = gx - (mx - w / 2) / sc
            view.cy = gy - (store.flip and -(my - h / 2) or (my - h / 2)) / sc
        end
        local function inside(x, y, m)
            m = m or 0
            return x >= m and x <= w - m and y >= m and y <= h - m
        end
        local function seg(x1, y1, x2, y2, opts)
            local a, b2, c, d = clip_segment(x1, y1, x2, y2, w, h)
            if a then p:line(a, b2, c, d, opts) end
        end
        if hovered and down and mx then
            if view.drag then
                local dx, dy = mx - view.drag.x, my - view.drag.y
                if math.abs(dx) + math.abs(dy) > 0 then
                    view.cx = view.cx - dx / sc
                    view.cy = view.cy - (store.flip and -dy or dy) / sc
                    view.dragged = (view.dragged or 0) + math.abs(dx) + math.abs(dy)
                end
            end
            view.drag = { x = mx, y = my }
        elseif not down then
            view.drag = nil
        end
        for _, n in ipairs(data.nodes) do
            local x1, y1 = pos(n.x, n.y)
            for _, c in ipairs(n.connections or {}) do
                local m = data.by_id[c]
                if c > n.id and m then
                    local x2, y2 = pos(m.x, m.y)
                    seg(x1, y1, x2, y2, { thickness = 1, color = { 255, 255, 255, 20 } })
                end
            end
        end
        local function chain(ids, color, width)
            for k = 1, #ids - 1 do
                local a, c2 = data.by_id[ids[k]], data.by_id[ids[k + 1]]
                if a and c2 then
                    local ax, ay = pos(a.x, a.y)
                    local bx, by = pos(c2.x, c2.y)
                    seg(ax, ay, bx, by, { thickness = width + 4, color = tint(color, 60) })
                    seg(ax, ay, bx, by, { thickness = width, color = tint(color, 230) })
                end
            end
        end
        if settings.show_route:get() then
            for k, leg in ipairs(route.legs) do chain(leg, k == 1 and theme.accent or { 255, 200, 90, 255 }, 2) end
        end
        if settings.show_path:get() and ui.selected and ui.selected ~= data.current then
            local c = path_between(data.parent, data.current, ui.selected)
            if c then chain(c, { 120, 230, 255, 255 }, 2) end
        end
        local best, best_d = nil, 12 * 12
        local label_zoom = view.zoom >= 2.5
        for _, n in ipairs(data.nodes) do
            local x, y = pos(n.x, n.y)
            if inside(x, y, 6) then
                local st = n.state and n.state.pin_state
                local col
                if st == "complete" then
                    col = { 90, 200, 120, 160 }
                elseif st == "available" then
                    col = { 235, 235, 245, 235 }
                elseif st == "failed" then
                    col = { 230, 80, 80, 210 }
                else
                    col = { 140, 140, 160, 120 }
                end
                local hit = matches(n)
                if hit then
                    local cc = content_color((n.content or {})[1])
                    p:circle(x, y, 5 + math.min(3, view.zoom * 0.4), { color = tint(cc, 225), border = { 0, 0, 0, 160 }, border_width = 1 })
                else
                    p:circle(x, y, 2.5 + math.min(2, view.zoom * 0.3), { color = col })
                end
                if label_zoom and (hit or view.zoom >= 4) and inside(x, y + 14, 4) then
                    p:text(x, y + 8, node_title(n), { size = 10, color = hit and theme.text or theme.muted, align = "center", outline = { 0, 0, 0, 200 } })
                    if hit then
                        p:text(x, y + 20, content_text(n), { size = 9, color = content_color((n.content or {})[1]), align = "center", outline = { 0, 0, 0, 200 } })
                    end
                end
                if mx and my then
                    local d = (mx - x) ^ 2 + (my - y) ^ 2
                    if d < best_d then best, best_d = n, d end
                end
            end
        end
        for k, id in ipairs(route.stops) do
            local n = data.by_id[id]
            if n and settings.show_route:get() then
                local x, y = pos(n.x, n.y)
                if inside(x + 10, y - 10, 12) then draw_badge(p, x + 10, y - 10, tostring(k), k == 1 and theme.accent or { 255, 200, 90, 255 }) end
            end
        end
        local cur = data.current and data.by_id[data.current]
        if cur then
            local x, y = pos(cur.x, cur.y)
            if inside(x, y, 10) then p:circle(x, y, 9, { color = { 0, 0, 0, 0 }, border = theme.accent, border_width = 2 }) end
        end
        if ui.selected and data.by_id[ui.selected] then
            local n = data.by_id[ui.selected]
            local x, y = pos(n.x, n.y)
            if inside(x, y, 13) then p:circle(x, y, 12, { color = { 0, 0, 0, 0 }, border = { 120, 230, 255, 255 }, border_width = 2 }) end
        end
        ui.hover = hovered and best or nil
        if clicked and best and (view.dragged or 0) < 6 then ui.selected = best.id end
        if not down then view.dragged = 0 end
        if ui.hover then
            local n = ui.hover
            local x, y = pos(n.x, n.y)
            local lines = { node_title(n), (n.state and n.state.pin_state or "?") .. "  |  " .. jumps_text(n) .. "  |  score " .. score(n) .. (tier_text(n) and ("  |  " .. tier_text(n)) or "") }
            local ct = content_text(n)
            if ct ~= "" then lines[#lines + 1] = ct end
            local bw = 0
            for _, l in ipairs(lines) do
                local lw = p:measure(l, { size = 12 })
                if lw > bw then bw = lw end
            end
            local bx = math.min(x + 14, w - bw - 20)
            local by = math.min(y + 14, h - #lines * 16 - 14)
            p:rect(bx, by, bw + 16, #lines * 16 + 10, { color = { 15, 17, 25, 240 }, rounding = 6, border = theme.accent, border_width = 1 })
            for i, l in ipairs(lines) do
                p:text(bx + 8, by + 5 + (i - 1) * 16, l, { size = 12, color = i == 1 and theme.text or theme.muted })
            end
        end
    end, { fill = true })
end

local function draw_selected()
    local n = ui.selected and data.by_id[ui.selected]
    if not n then
        kit.text("Click a node on the map or in a list.", { muted = true })
        return
    end
    kit.text(node_title(n) .. "   " .. (tier_text(n) or ""), {})
    kit.text(table.concat({ tostring(n.biome or "?"), tostring(n.state and n.state.pin_state or "?"), jumps_text(n), "score " .. score(n) }, "  |  "), { muted = true })
    local ct = content_text(n)
    if ct ~= "" then kit.text(ct, {}) end
    if n.required_tier and n.required_tier > 0 and not owned_tier_for(n.required_tier) then
        kit.text("No waystone of tier " .. n.required_tier .. " or higher seen in your inventory or stash.", { muted = true })
    end
    if kit.button("Show in Atlas", { kind = "primary", icon = ic("crosshair", "target", "map-pin") }) then show_in_atlas(n) end
end

local function target_rows(list, limit)
    for i = 1, math.min(#list, limit) do
        local n = list[i]
        local detail = jumps_text(n) .. "  *" .. score(n) .. (tier_text(n) and ("  " .. tier_text(n)) or "")
        local clicked = kit.item("t" .. n.id, node_title(n) .. "  -  " .. content_text(n), {
            detail = detail,
            dot = content_color((n.content or {})[1]),
            selected = ui.selected == n.id,
        })
        if clicked then
            ui.selected = n.id
            show_in_atlas(n)
        end
    end
end

local function draw_targets_tab()
    local list = targets()
    local c, v = kit.segmented("sort", SORTS, store.sort)
    if c then
        store.sort = v
        route.dirty = true
        save()
    end
    if #list == 0 then
        kit.text("Nothing matches the filters.", { muted = true })
        return
    end
    target_rows(list, ui.show)
    if #list > ui.show then
        if kit.button("Show more (" .. (#list - ui.show) .. " left)", { kind = "ghost" }) then ui.show = ui.show + 12 end
    elseif ui.show > 12 then
        if kit.button("Show less", { kind = "ghost" }) then ui.show = 12 end
    end
end

local function draw_route_tab()
    local ct, cv = kit.toggle("Plan a route", settings.show_route:get())
    if ct then
        settings.show_route:set(cv)
        route.dirty = true
    end
    local changed, value = kit.number("stops", settings.route_size:get(), { min = 2, max = 12, unit = "stops" })
    if changed then
        settings.route_size:set(value)
        route.dirty = true
    end
    if #route.stops == 0 then
        kit.text("No route: nothing matches the filters, or no path from your node.", { muted = true })
        return
    end
    kit.text(#route.stops .. " stops, " .. route.jumps .. " jumps in total", {})
    for k, id in ipairs(route.stops) do
        local node = data.by_id[id]
        if node then
            local clicked = kit.item("r" .. id, k .. ".  " .. node_title(node) .. "  -  " .. content_text(node), {
                detail = (#(route.legs[k] or {}) - 1) .. " jumps",
                dot = content_color((node.content or {})[1]),
                selected = ui.selected == id,
            })
            if clicked then
                ui.selected = id
                show_in_atlas(node)
            end
        end
    end
    if kit.button("Start route", { kind = "primary", icon = ic("play", "navigation") }) then
        ui.cycle = 0
        next_target()
    end
end

local function draw_filters_tab()
    local names = {}
    for i, pr in ipairs(store.presets) do names[i] = pr.name end
    local pc, pi = kit.dropdown("preset", names, math.min(store.preset, #names), { width = 220 })
    if pc then apply_preset(pi) end
    kit.same_line()
    if #store.presets > 1 and kit.button("", { kind = "ghost", icon = ic("trash-2", "trash", "x") }) then
        table.remove(store.presets, store.preset)
        store.preset = 1
        save()
    end
    local list_names, selected = {}, {}
    for i, c in ipairs(data.content_list) do
        list_names[i] = pretty(c.id) .. " (" .. c.count .. ")"
        selected[i] = store.filters[c.id] == true
    end
    if #list_names > 0 then
        local changed, picked = kit.multiselect("content", list_names, selected, { placeholder = "All content", max_label = 2 })
        if changed then
            store.filters = {}
            for i, on in pairs(picked) do
                if on and data.content_list[i] then store.filters[data.content_list[i].id] = true end
            end
            route.dirty = true
            save()
        end
    end
    local nc, nv = kit.input("preset_name", ui.preset_name or "", { hint = "Name for a new preset" })
    if nc then ui.preset_name = nv end
    kit.same_line()
    if kit.button("Save as preset", { icon = ic("plus") }) then
        local f = {}
        for k, v in pairs(store.filters) do f[k] = v end
        local name = (ui.preset_name and ui.preset_name ~= "") and ui.preset_name or ("Preset " .. (#store.presets + 1))
        store.presets[#store.presets + 1] = { name = name, filters = f }
        store.preset = #store.presets
        ui.preset_name = ""
        save()
    end
    local c1, v1 = kit.toggle("Hide completed maps", store.hide_done)
    if c1 then
        store.hide_done = v1
        route.dirty = true
        save()
    end
    local c2, v2 = kit.toggle("Flip the map vertically", store.flip)
    if c2 then
        store.flip = v2
        save()
    end
end

local function draw_scores_tab()
    kit.text("Points per content. The score of a node is the sum of its content.", { muted = true })
    for _, c in ipairs(data.content_list) do
        kit.field(pretty(c.id), function()
            local changed, v = kit.number("w_" .. c.id, weight(c.id), { min = 0, max = 50 })
            if changed then
                store.weights[c.id] = v
                route.dirty = true
                save()
            end
        end)
    end
    if kit.button("Reset to defaults", { kind = "ghost" }) then
        store.weights = {}
        route.dirty = true
        save()
    end
end

local function draw_progress_tab()
    local rows = {}
    for _, c in ipairs(data.content_list) do
        local left, total = 0, 0
        for _, n in ipairs(data.nodes) do
            for _, cc in ipairs(n.content or {}) do
                if cc == c.id then
                    total = total + 1
                    if not done(n) then left = left + 1 end
                end
            end
        end
        rows[#rows + 1] = { pretty(c.id), tostring(left), tostring(total - left), tostring(total) }
    end
    if #rows == 0 then
        kit.text("Open the Atlas once to count the content.", { muted = true })
        return
    end
    kit.table("progress", { "Content", "Left", "Done", "Known" }, rows, { weights = { 4, 1, 1, 1 } })
    local tiers = {}
    for k, v in pairs(store.waystones) do tiers[#tiers + 1] = { t = tonumber(tostring(k):sub(2)) or 0, n = v } end
    table.sort(tiers, function(a, b) return a.t < b.t end)
    local parts = {}
    for _, t in ipairs(tiers) do parts[#parts + 1] = "T" .. t.t .. " x" .. t.n end
    kit.text("Waystones seen: " .. (#parts > 0 and table.concat(parts, ", ") or "none yet (open your inventory or stash)"), { muted = true })
end

function on_workspace()
    local unavailable = 0
    for _, n in ipairs(data.nodes) do
        if n.state and n.state.pin_state == "unavailable" then unavailable = unavailable + 1 end
    end
    local age = data.at and string.format("%.0f s ago", (core.get_update_time() - data.at) / 1000) or "never"
    local cur = data.current and data.by_id[data.current]
    kit.text(string.format("Known nodes %d   |   not reachable yet %d   |   you are at %s   |   read %s", #data.nodes, unavailable, cur and node_title(cur) or "?", age), { muted = true })
    if ui.notice then kit.text(ui.notice, { muted = true }) end
    kit.columns({ 3, 2 }, function(col)
        if col == 1 then
            kit.card("Atlas map", draw_map)
        else
            kit.card("Selected", draw_selected)
            kit.card("Plan", function()
                local _, t = kit.tabs("tabs", TABS, ui.tab)
                ui.tab = t
                if t == 1 then
                    draw_targets_tab()
                elseif t == 2 then
                    draw_route_tab()
                elseif t == 3 then
                    draw_filters_tab()
                elseif t == 4 then
                    draw_scores_tab()
                else
                    draw_progress_tab()
                end
            end)
        end
    end)
end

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
