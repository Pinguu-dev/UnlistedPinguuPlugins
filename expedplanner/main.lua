local PANEL = "Expedition Planner"

local s = {
    show = core.ui.checkbox({ id = "show", label = "Draw the plan in the world", panel = PANEL, default = true }),
    show_targets = core.ui.checkbox({ id = "show_targets", label = "Mark every target with a circle", panel = PANEL, default = true }),
    show_labels = core.ui.checkbox({ id = "show_labels", label = "Show the rank labels over the top targets", panel = PANEL, default = true }),
    chain = core.ui.slider_int({ id = "chain_override", label = "Placement range override (cells, 0 = from the map)", panel = PANEL, default = 0, min = 0, max = 200,
        tooltip = "0 reads the range from the map: 90 cells (108 in special areas) scaled by the map's placement distance modifier" }),
    spacing = core.ui.slider_int({ id = "spacing", label = "Min spacing between explosives (cells)", panel = PANEL, default = 21, min = 10, max = 60 }),
    w_currency = core.ui.slider_int({ id = "w_currency", label = "Value of a currency chest/flag (chaos)", panel = PANEL, default = 40, min = 0, max = 500 }),
    detour = core.ui.slider_int({ id = "detour", label = "Pick up small value on the way (percent bonus)", panel = PANEL, default = 30, min = 0, max = 100,
        tooltip = "Extra weight for targets the blast covers right next to the bomb chain, so cheap currency on the way is taken along" }),
    w_chest = core.ui.slider_int({ id = "w_chest", label = "Value of a marked chest (chaos)", panel = PANEL, default = 20, min = 0, max = 500 }),
    w_rare = core.ui.slider_int({ id = "w_rare", label = "Value of a rare monster (chaos)", panel = PANEL, default = 15, min = 0, max = 500 }),
    w_remnant = core.ui.slider_int({ id = "w_remnant", label = "Value of a remnant per mod (chaos)", panel = PANEL, default = 8, min = 0, max = 500 }),
    w_rune = core.ui.slider_int({ id = "w_rune", label = "Rune remnant without a known price (chaos)", panel = PANEL, default = 30, min = 0, max = 500 }),
}

local state = { targets = {}, plan = {}, recipes = {}, at = -math.huge, info = nil, radius = 30, start = nil, total = 0, covered = 0 }
local memory = { area = nil, targets = {}, recipes = {}, sig = nil }

local function reset_memory(area_id)
    memory = { area = area_id, targets = {}, recipes = {}, sig = nil }
end
local price_cache = {}
local recipe_cache = {}
local scale = nil

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function price_of(id)
    if price_cache[id] ~= nil then return price_cache[id] end
    local ok, p = pcall(core.economy.get_price, id)
    local v = ok and type(p) == "table" and (p.chaos or 0) or 0
    price_cache[id] = v
    return v
end

local function collect_items(t, out, depth)
    if depth > 3 or type(t) ~= "table" then return end
    for _, v in pairs(t) do
        if type(v) == "string" and v:sub(1, 15) == "Metadata/Items/" then
            out[#out + 1] = v
        elseif type(v) == "table" then
            collect_items(v, out, depth + 1)
        end
    end
end

local function recipe_value(recipe)
    if not recipe then return 0, {} end
    if recipe_cache[recipe] then return recipe_cache[recipe].value, recipe_cache[recipe].items end
    local ok, row = pcall(core.data.get, "Expedition2Recipes:" .. recipe)
    local items = {}
    if ok and type(row) == "table" then collect_items(row, items, 0) end
    local v = 0
    for _, id in ipairs(items) do v = v + price_of(id) end
    recipe_cache[recipe] = { value = v, items = items }
    return v, items
end

local function pos_of(e)
    local ok, p = pcall(e.get_position, e)
    return ok and p or nil
end

local function size_of(e)
    local ok, z = pcall(e.get_object_size, e)
    if not ok or type(z) ~= "table" then return 0 end
    return math.max(0, tonumber(z.footprint) or tonumber(z.size) or 0)
end

local function gather(phase)
    local out, seen = {}, {}
    local recipes = {}
    for _, r in ipairs(phase == 1 and core.league.expedition.get_rune_remnants() or {}) do
        local p = r.entity and pos_of(r.entity)
        if p then
            local best, bv = nil, -1
            for _, t in ipairs(r.takeable or {}) do
                local v = recipe_value(t.recipe)
                recipes[#recipes + 1] = { recipe = t.recipe, value = v, unlocked = t.unlocked, discovered = t.discovered, sockets = r.sockets }
                if t.unlocked ~= false and v > bv then best, bv = t, v end
            end
            local value = (bv > 0 and bv) or s.w_rune:get()
            local id = r.entity:get_id()
            seen[id] = true
            out[#out + 1] = {
                id = id, x = p.x, y = p.y, value = value, kind = "rune", size = size_of(r.entity),
                label = "Rune remnant" .. (best and (": " .. tostring(best.recipe)) or "") .. string.format(" (%d sockets)", r.sockets or 0),
            }
        end
    end
    for _, id in pairs(memory.targets) do seen[id.id] = id.kind == "rune" or nil end
    for _, r in ipairs(phase == 2 and core.league.expedition.get_remnants() or {}) do
        local id = r.entity and r.entity:get_id()
        local p = r.entity and pos_of(r.entity)
        if id and p and not seen[id] then
            seen[id] = true
            local n = #(r.mods or {})
            local names = {}
            for _, m in ipairs(r.mods or {}) do names[#names + 1] = tostring(m.name or m.id) end
            out[#out + 1] = {
                id = id, x = p.x, y = p.y, value = math.max(1, n) * s.w_remnant:get(), kind = "remnant", size = size_of(r.entity),
                label = "Remnant " .. tostring(r.relic and r.relic.name or "") .. (n > 0 and (" [" .. table.concat(names, ", ") .. "]") or ""),
            }
        end
    end
    for _, t in pairs(memory.targets) do
        if t.kind == "remnant" then seen[t.id] = true end
    end
    for _, m in ipairs(phase == 3 and core.league.expedition.get_markers() or {}) do
        local id = m.entity and m.entity:get_id()
        local p = m.entity and pos_of(m.entity)
        if id and p and not seen[id] then
            seen[id] = true
            local kind = tostring(m.kind or ""):lower()
            local ao = tostring(m.ao_path or ""):lower()
            local mid = tostring(m.marker and m.marker.id or ""):lower()
            local hay = kind .. " " .. ao .. " " .. mid
            local currency = hay:find("currency", 1, true) or hay:find("orb", 1, true)
            local rare = not currency and (hay:find("rare", 1, true) or kind:find("monster", 1, true))
            local chest = not currency and hay:find("chest", 1, true)
            local value = (currency and s.w_currency:get()) or (chest and s.w_chest:get()) or (rare and s.w_rare:get()) or s.w_remnant:get()
            out[#out + 1] = {
                id = id, x = p.x, y = p.y, value = value, size = size_of(m.entity), kind = currency and "currency" or (chest and "chest" or (rare and "rare" or kind)),
                label = (currency and "Currency" or (chest and "Chest" or (rare and "Rare monster" or ("Marker " .. kind)))) .. (mid ~= "" and (" [" .. tostring(m.marker.id) .. "]") or ""),
            }
        end
    end
    if phase == 3 then
        local okI, icons = pcall(core.map.get_icons, { include_hidden = true })
        for _, i in ipairs(okI and icons or {}) do
            local name = tostring(i.icon or "")
            local low = name:lower()
            if i.entity_id and not seen[i.entity_id] and not memory.targets[i.entity_id]
                and (low:find("expedition", 1, true) or low:find("remnant", 1, true) or low:find("rune", 1, true)) then
                out[#out + 1] = {
                    id = "icon:" .. i.entity_id, entity_id = i.entity_id, x = i.x, y = i.y, kind = "icon",
                    value = (low:find("currency", 1, true) and s.w_currency:get()) or (low:find("chest", 1, true) and s.w_chest:get()) or s.w_remnant:get(),
                    label = "Map icon " .. name .. " (not loaded yet)",
                }
            end
        end
    end
    table.sort(out, function(a, b) return a.value > b.value end)
    table.sort(recipes, function(a, b) return a.value > b.value end)
    return out, recipes
end

local function dump_once()
    if memory.dumped then return end
    memory.dumped = true
    local L = {}
    local me = core.object_manager.get_local_player()
    local pp = me and me:get_position() or { x = 0, y = 0 }
    local function d(p) return p and string.format("%.0f", math.sqrt((p.x - pp.x) ^ 2 + (p.y - pp.y) ^ 2)) or "?" end
    local function ser(v, depth)
        if type(v) ~= "table" then return tostring(v) end
        if depth > 3 then return "{...}" end
        local parts = {}
        for k, x in pairs(v) do
            if type(x) ~= "userdata" and type(x) ~= "function" then parts[#parts + 1] = tostring(k) .. "=" .. ser(x, depth + 1) end
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    L[#L + 1] = "== state " .. ser(core.league.expedition.get_state() or {}, 0)
    for _, e in ipairs(core.league.expedition.get_excavations() or {}) do L[#L + 1] = "== excavation " .. ser(e, 0) end
    for _, m in ipairs(core.league.expedition.get_markers() or {}) do
        local p = m.entity and pos_of(m.entity)
        L[#L + 1] = "marker kind=" .. tostring(m.kind) .. " ao=" .. tostring(m.ao_path) .. " marker=" .. ser(m.marker or {}, 0) .. " dist=" .. d(p)
    end
    for _, r in ipairs(core.league.expedition.get_remnants() or {}) do
        local p = r.entity and pos_of(r.entity)
        L[#L + 1] = "remnant relic=" .. ser(r.relic or {}, 0) .. " mods=" .. ser(r.mods or {}, 0) .. " states=" .. ser(r.states or {}, 0) .. " dist=" .. d(p)
    end
    for _, r in ipairs(core.league.expedition.get_rune_remnants() or {}) do
        local p = r.entity and pos_of(r.entity)
        L[#L + 1] = "rune state=" .. tostring(r.state) .. " sockets=" .. tostring(r.sockets) .. " seed=" .. tostring(r.seed_rune) .. " takeable=" .. ser(r.takeable or {}, 0) .. " dist=" .. d(p)
    end
    local okI, icons = pcall(core.map.get_icons, { include_hidden = true })
    for _, i in ipairs(okI and icons or {}) do
        L[#L + 1] = "icon " .. tostring(i.icon) .. " src=" .. tostring(i.source) .. " id=" .. tostring(i.entity_id) .. " dist=" .. d(i)
    end
    local okW, labels = pcall(core.world_labels.get)
    for _, w in ipairs(okW and labels or {}) do L[#L + 1] = "label " .. tostring(w.text) end
    core.storage.export_file("expedition_dump.txt", table.concat(L, string.char(10)))
end

local terrain = { area = nil, at = -math.huge, t = nil }

local function walkable(x, y)
    local now = core.get_update_time()
    local area = core.object_manager.get_current_area()
    local id = area and area:get_id()
    if terrain.area ~= id or now - terrain.at > 5000 then
        terrain.area, terrain.at = id, now
        local ok, t = false, nil
        if area then ok, t = pcall(area.get_terrain, area) end
        terrain.t = ok and type(t) == "table" and t or nil
    end
    if not terrain.t then return true end
    local ok, w = pcall(terrain.t.is_walkable, math.floor(x), math.floor(y))
    return not ok or w == true
end

local function snap(c)
    if walkable(c.x, c.y) then return c end
    local w = core.nav.find_walkable_cell(c.x, c.y, 10)
    if w then return { x = w.x, y = w.y } end
    return nil
end

local function gain(c, targets, covered, radius)
    local g = 0
    local bonus = 1 + s.detour:get() / 100
    for i, t in ipairs(targets) do
        if not covered[i] then
            local d = dist(c, t)
            if d <= radius + (t.size or 0) then g = g + t.value * ((t.kind == "currency" or t.kind == "chest") and bonus or 1) end
        end
    end
    return g
end

local function candidates(cur, targets, covered, step, mids)
    local out = {}
    for i, t in ipairs(targets) do
        if not covered[i] then
            local d = dist(cur, t)
            if d <= step then
                out[#out + 1] = { x = t.x, y = t.y }
            elseif d > 0 then
                out[#out + 1] = { x = cur.x + (t.x - cur.x) / d * step, y = cur.y + (t.y - cur.y) / d * step }
            end
        end
    end
    local n = mids and #out or 0
    for i = 1, n do
        for j = i + 1, math.min(n, i + 3) do
            local m = { x = (out[i].x + out[j].x) / 2, y = (out[i].y + out[j].y) / 2 }
            if dist(cur, m) <= step then out[#out + 1] = m end
        end
    end
    return out
end

local function valid(c, cur, placed, step, spacing)
    if dist(cur, c) > step + 0.5 then return false end
    for _, p in ipairs(placed) do
        if dist(p, c) < spacing then return false end
    end
    return true
end

local function plan(targets, start, count, radius, step, spacing, existing)
    local placed, covered = {}, {}
    for _, p in ipairs(existing or {}) do placed[#placed + 1] = { x = p.x, y = p.y, old = true } end
    for i, t in ipairs(targets) do
        for _, p in ipairs(placed) do
            if dist(p, t) <= radius + (t.size or 0) then covered[i] = true end
        end
    end
    local out = {}
    local cur = start
    for _ = 1, count do
        local first = {}
        for _, raw in ipairs(candidates(cur, targets, covered, step, true)) do
            local c = snap(raw)
            if c and valid(c, cur, placed, step, spacing) then
                first[#first + 1] = { c = c, g = gain(c, targets, covered, radius) }
            end
        end
        table.sort(first, function(a, b) return a.g > b.g end)
        local best, bs, bg = nil, -1, 0
        for i = 1, math.min(#first, 12) do
            local c, g = first[i].c, first[i].g
            local cov2 = {}
            for j, t in ipairs(targets) do cov2[j] = covered[j] or dist(c, t) <= radius + (t.size or 0) end
            local nxt = 0
            for _, raw2 in ipairs(candidates(c, targets, cov2, step, false)) do
                if dist(raw2, c) >= spacing then
                    local g2 = gain(raw2, targets, cov2, radius)
                    if g2 > nxt then nxt = g2 end
                end
            end
            local sc = g + nxt * 0.6
            if sc > bs then best, bs, bg = c, sc, g end
        end
        if not best or bs <= 0 then break end
        local hits = {}
        for i, t in ipairs(targets) do
            if not covered[i] and dist(best, t) <= radius + (t.size or 0) then
                covered[i] = true
                hits[#hits + 1] = t
            end
        end
        local spot = { x = best.x, y = best.y, gain = bg, hits = hits }
        placed[#placed + 1] = spot
        out[#out + 1] = spot
        cur = best
    end
    local total = 0
    for i, t in ipairs(targets) do
        if covered[i] then total = total + t.value end
    end
    return out, total
end

local function area_numbers()
    local area = core.object_manager.get_current_area()
    local stats = {}
    local special = false
    if area then
        local okS, st = pcall(area.get_stats, area)
        stats = okS and type(st) == "table" and st or {}
        local okI, id = pcall(area.get_id, area)
        local okT, at = pcall(area.get_area_type, area)
        special = (okI and id == "G4_13") or (okT and (at == 39 or at == 28))
    end
    local place_pct = tonumber(stats["map_expedition_maximum_placement_distance_+%"]) or 0
    local radius_pct = tonumber(stats["map_expedition_explosion_radius_+%"]) or 0
    local area_pct = tonumber(stats["map_expedition_explosion_area_of_effect_+%"]) or 0
    local place = math.floor((special and 108 or 90) * (place_pct + 100) / 100)
    local area_factor = math.floor(math.sqrt(100 * math.max(0, 100 + area_pct)))
    local radius = math.min(255, math.floor(area_factor * math.max(0, (100 + radius_pct) / 100) / 100 * (special and 37 or 30)))
    return place, radius, place_pct, radius_pct, area_pct
end

local function current_site()
    local list = core.league.expedition.get_excavations() or {}
    for _, e in ipairs(list) do
        if e.current then return e end
    end
    return list[1]
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then return end
    local now = core.get_update_time()
    if now - state.at < 700 then return end
    state.at = now
    state.phase = (state.phase or 0) % 3 + 1
    local st = core.league.expedition.get_state()
    state.info = st
    if not st or not st.active then
        state.targets, state.plan, state.recipes = {}, {}, {}
        return
    end
    local place, radius, place_pct, radius_pct, area_pct = area_numbers()
    state.place_range = s.chain:get() > 0 and s.chain:get() or place
    local okR, sdk = pcall(core.league.expedition.get_radius)
    state.radius = math.max(radius, okR and type(sdk) == "table" and tonumber(sdk.radius) or 0)
    state.mods = { place = place_pct, radius = radius_pct, area = area_pct }
    local site = current_site()
    local me = core.object_manager.get_local_player()
    local start = (site and site.detonator) or (st.detonator and pos_of(st.detonator)) or (me and me:get_position())
    if site and site.last_placed then start = site.last_placed end
    state.start = start
    local area = core.object_manager.get_current_area()
    local area_id = area and area:get_id()
    if memory.area ~= area_id then reset_memory(area_id) end
    if state.phase == 3 and memory.entered and now - memory.entered > 4000 then pcall(dump_once) end
    memory.entered = memory.entered or now
    local okG, seen, recipes = pcall(gather, state.phase)
    if not okG then
        core.log_warning("Expedition Planner: " .. tostring(seen))
        return
    end
    for _, t in ipairs(seen) do
        if type(t.id) == "number" then memory.targets["icon:" .. t.id] = nil end
        local old = memory.targets[t.id]
        if old and old.x == t.x and old.y == t.y then t.w = old.w end
        t.w = t.w or core.nav.grid_to_world(t.x, t.y)
        memory.targets[t.id] = t
    end
    for _, r in ipairs(recipes) do memory.recipes[tostring(r.recipe)] = r end
    if state.phase ~= 3 and memory.sig then return end
    local targets = {}
    for _, t in pairs(memory.targets) do targets[#targets + 1] = t end
    table.sort(targets, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return tostring(a.id) < tostring(b.id)
    end)
    local all_recipes = {}
    for _, r in pairs(memory.recipes) do all_recipes[#all_recipes + 1] = r end
    table.sort(all_recipes, function(a, b) return a.value > b.value end)
    state.targets, state.recipes = targets, all_recipes
    local sum = 0
    for _, t in ipairs(targets) do sum = sum + t.value end
    state.total = sum
    local count = (site and site.left) or st.left or st.max or 0
    if not start or count <= 0 then
        state.plan, state.covered = {}, 0
        return
    end
    local existing = (site and site.deployed) or st.placed_at or {}
    local parts = { tostring(count), string.format("%.0f,%.0f", start.x, start.y), tostring(state.place_range), tostring(state.radius), tostring(#existing), tostring(s.spacing:get()) }
    for i = 1, math.min(#targets, 30) do parts[#parts + 1] = tostring(targets[i].id) .. ":" .. tostring(targets[i].value) end
    local sig = table.concat(parts, "|")
    if sig == memory.sig then return end
    memory.sig = sig
    local top = {}
    for i = 1, math.min(#targets, 30) do top[i] = targets[i] end
    local okP, result, total = pcall(plan, top, start, count, state.radius, state.place_range, s.spacing:get(), existing)
    if okP then
        for _, p in ipairs(result) do p.w = core.nav.grid_to_world(p.x, p.y) end
        state.start_w = core.nav.grid_to_world(start.x, start.y)
        state.plan, state.covered = result, total
    else
        core.log_warning("Expedition Planner: " .. tostring(result))
    end
end

local function world(c)
    return core.nav.grid_to_world(c.x, c.y)
end

local function cell_scale()
    if scale then return scale end
    local a, b = core.nav.grid_to_world(0, 0), core.nav.grid_to_world(10, 0)
    if a and b then scale = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) / 10 end
    return scale or 10.87
end

local function value_color(v, top)
    local f = top > 0 and math.min(1, v / top) or 0
    return { math.floor(80 + 175 * f), math.floor(220 - 120 * f), 90, 230 }
end

function on_render()
    if core.get_stage() ~= core.stage.IN_GAME or not s.show:get() then return end
    if not state.info or not state.info.active then return end
    local wp = core.render.world()
    local k = cell_scale()
    local top = state.targets[1] and state.targets[1].value or 1
    for i, t in ipairs(state.targets) do
        if i > 60 then break end
        local w = t.w
        if w then
            local col = value_color(t.value, top)
            if s.show_targets:get() then wp:ring(w.x, w.y, 4 * k, { width = 3, glow = 6, color = col }) end
            if i <= 12 and s.show_labels:get() then
                wp:text(w.x, w.y, string.format("#%d  %s  %.0fc", i, t.kind, t.value), { size = 14, font = "bold", color = col, outline = { 0, 0, 0, 230 }, lift = 80 })
            end
        end
    end
    if state.start and state.place_range then
        local w0 = state.start_w
        if w0 then wp:ring(w0.x, w0.y, state.place_range * k, { width = 2, glow = 4, color = { 120, 200, 255, 140 } }) end
    end
    if #state.plan == 0 or not state.start then return end
    local pts = {}
    if state.start_w then pts[#pts + 1] = state.start_w end
    for _, p in ipairs(state.plan) do
        if p.w then pts[#pts + 1] = p.w end
    end
    if #pts >= 2 then wp:path(pts, { width = 6, glow = 10, color = { 255, 190, 60, 220 }, flow = 1 }) end
    for i, p in ipairs(state.plan) do
        local w = p.w
        if w then
            wp:disc(w.x, w.y, state.radius * k, { color = { 255, 140, 40, 45 }, edge = { 255, 140, 40, 15 } })
            wp:ring(w.x, w.y, state.radius * k, { width = 3, glow = 8, color = { 255, 160, 60, 220 } })
            wp:ring(w.x, w.y, 3 * k, { width = 6, glow = 10, color = { 255, 230, 120, 255 } })
            wp:text(w.x, w.y, string.format("BOMB %d  (+%.0fc)", i, p.gain or 0), { size = 18, font = "bold", color = { 255, 230, 120, 255 }, outline = { 0, 0, 0, 240 }, lift = 40 })
        end
    end
end

function on_workspace()
    local kit = core.ui.kit
    kit.heading("Expedition Planner", { icon = "bomb" })
    local st = state.info
    if not st or not st.active then
        kit.empty("bomb", "No Expedition here", "Walk into an area with an Expedition encounter.")
        return
    end
    kit.grid(4, function(i)
        if i == 1 then kit.stat("Explosives left", tostring(st.left or "?") .. " / " .. tostring(st.max or "?"))
        elseif i == 2 then kit.stat("Blast radius / range", string.format("%d / %d cells", state.radius, state.place_range or 0))
        elseif i == 3 then kit.stat("Planned bombs", tostring(#state.plan))
        else kit.stat("Value covered", string.format("%.0fc / %.0fc", state.covered, state.total)) end
    end, { min = 160 })
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Targets by value", function()
                for i, t in ipairs(state.targets) do
                    if i > 25 then break end
                    kit.text(string.format("#%d  %.0fc   %s", i, t.value, t.label))
                end
                if #state.targets == 0 then kit.text("No targets found yet") end
            end)
        else
            kit.card("Rune recipes by value", function()
                for i, r in ipairs(state.recipes) do
                    if i > 20 then break end
                    kit.text(string.format("%.1f c   %s%s", r.value, tostring(r.recipe), r.unlocked == false and "  (locked)" or ""))
                end
                if #state.recipes == 0 then kit.text("No rune remnants in range") end
            end)
            kit.card("Placement plan", function()
                for i, p in ipairs(state.plan) do
                    local names = {}
                    for _, h in ipairs(p.hits or {}) do names[#names + 1] = h.kind end
                    kit.text(string.format("Bomb %d at %.0f,%.0f  +%.0fc  (%s)", i, p.x, p.y, p.gain or 0, table.concat(names, ", ")))
                end
                if #state.plan == 0 then kit.text("Nothing worth a bomb in reach") end
            end)
        end
    end)
end
