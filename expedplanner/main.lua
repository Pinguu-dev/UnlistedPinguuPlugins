local PANEL = "Expedition Planner"

local s = {
    show = core.ui.checkbox({ id = "show", label = "Draw the plan in the world", panel = PANEL, default = true }),
    bombs = core.ui.slider_int({ id = "bombs_manual", label = "Explosives you have (0 = read from the game)", panel = PANEL, default = 0, min = 0, max = 40,
        tooltip = "Set the number your explosive counter shows; bombs already placed are taken off" }),
    only_valuable = core.ui.checkbox({ id = "only_valuable", label = "Only plan for runes and currency", panel = PANEL, default = true,
        tooltip = "Ignores monster flags, strongboxes and other chests when planning and drawing" }),
    show_targets = core.ui.checkbox({ id = "show_targets", label = "Mark every target with a circle", panel = PANEL, default = true }),
    show_labels = core.ui.checkbox({ id = "show_labels", label = "Show the rank labels over the top targets", panel = PANEL, default = true }),
    chain = core.ui.slider_int({ id = "chain_override", label = "Placement range override (cells, 0 = from the map)", panel = PANEL, default = 0, min = 0, max = 200,
        tooltip = "0 reads the range from the map: 90 cells (108 in special areas) scaled by the map's placement distance modifier" }),
    spacing = core.ui.slider_int({ id = "spacing", label = "Min spacing between explosives (cells)", panel = PANEL, default = 21, min = 10, max = 60 }),
    w_currency = core.ui.slider_int({ id = "w_currency_v2", label = "Value of a currency chest/flag (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    detour = core.ui.slider_int({ id = "detour", label = "Pick up small value on the way (percent bonus)", panel = PANEL, default = 30, min = 0, max = 100,
        tooltip = "Extra weight for targets the blast covers right next to the bomb chain, so cheap currency on the way is taken along" }),
    w_chest = core.ui.slider_int({ id = "w_chest_v2", label = "Value of a marked chest (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    w_rare = core.ui.slider_int({ id = "w_rare_v2", label = "Value of a rare monster (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    w_remnant = core.ui.slider_int({ id = "w_remnant_v2", label = "Value of a remnant per mod (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    w_rune = core.ui.slider_int({ id = "w_rune", label = "Rune remnant without a known price (chaos)", panel = PANEL, default = 30, min = 0, max = 500 }),
    w_unique = core.ui.slider_int({ id = "w_unique_v2", label = "Value of a unique chest (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    w_strongbox = core.ui.slider_int({ id = "w_strongbox_v2", label = "Value of a buried strongbox (chaos)", panel = PANEL, default = 1, min = 0, max = 500 }),
    w_monster = core.ui.slider_int({ id = "w_monster", label = "Value of a normal monster marker (chaos)", panel = PANEL, default = 1, min = 0, max = 100 }),
    fallback_bombs = core.ui.slider_int({ id = "fallback_bombs", label = "Explosives to plan before the count is known", panel = PANEL, default = 5, min = 1, max = 30 }),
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
    local now = core.get_update_time()
    local c = price_cache[id]
    if c and (c.v > 0 or now - c.at < 10000) then return c.v end
    local ok, p = pcall(core.economy.get_price, id)
    local v = ok and type(p) == "table" and tonumber(p.chaos) or 0
    price_cache[id] = { v = v, at = now }
    if v > 0 then
        for k, r in pairs(recipe_cache) do
            if r.value <= 0 then recipe_cache[k] = nil end
        end
    end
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

local POSSESSIVE = { Blacksmiths = "Blacksmith's", Glassblowers = "Glassblower's", Artificers = "Artificer's", Gemcutters = "Gemcutter's", Armourers = "Armourer's" }

local function recipe_name(recipe)
    local base = tostring(recipe or ""):gsub("^%d+Slot", ""):gsub("%d+$", "")
    local words = base:gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("(%d)(%a)", "%1 %2")
    words = words:gsub("(%l)of(%u)", "%1 of %2"):gsub("(%l)of$", "%1 of")
    words = (" " .. words .. " "):gsub(" Runeofthe ", " Rune of the "):gsub(" Runeof ", " Rune of "):gsub(" Orbof ", " Orb of ")
    for k, v in pairs(POSSESSIVE) do words = words:gsub(" " .. k .. " ", " " .. v .. " ") end
    return (words:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function recipe_value(recipe)
    if not recipe then return 0, {}, nil end
    local c = recipe_cache[recipe]
    if c and (c.value > 0 or core.get_update_time() - c.at < 10000) then return c.value, c.items, c.name end
    local ok, row = pcall(core.data.get, "Expedition2Recipes:" .. recipe)
    local items = {}
    if ok and type(row) == "table" then collect_items(row, items, 0) end
    local v = 0
    for _, id in ipairs(items) do v = v + price_of(id) end
    local name = recipe_name(recipe)
    local qty = tonumber(tostring(recipe):match("(%d+)$")) or 1
    local slots = tonumber(tostring(recipe):match("^(%d+)Slot"))
    if v <= 0 and name ~= "" then v = price_of(name) * qty end
    local label = (qty > 1 and (qty .. "x ") or "") .. name
    recipe_cache[recipe] = { value = v, items = items, name = label, slots = slots, at = core.get_update_time() }
    return v, items, label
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
            local best, bv, bname = nil, -1, nil
            for _, t in ipairs(r.takeable or {}) do
                local v, _, name = recipe_value(t.recipe)
                recipes[#recipes + 1] = { recipe = t.recipe, name = name, value = v, unlocked = t.unlocked, discovered = t.discovered, sockets = r.sockets }
                local slots = tonumber(tostring(t.recipe):match("^(%d+)Slot"))
                local fits = not slots or not r.sockets or slots <= r.sockets
                if t.unlocked ~= false and fits and v > bv then best, bv, bname = t, v, name end
            end
            local value = (bv > 0 and bv) or s.w_rune:get()
            local id = r.entity:get_id()
            seen[id] = true
            out[#out + 1] = {
                id = id, x = p.x, y = p.y, value = value, est = bv <= 0, kind = "rune", size = size_of(r.entity), short = bname,
                label = "Rune remnant" .. (bname and (": " .. bname) or "") .. string.format(" (%d sockets)", r.sockets or 0),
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
                id = id, x = p.x, y = p.y, value = math.max(1, n) * s.w_remnant:get(), est = true, kind = "remnant", size = size_of(r.entity),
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
            local mid = tostring(m.marker and m.marker.id or "")
            local cls, value, label = nil, 0, nil
            if kind == "expeditiondetonator" then
                memory.detonator = { x = p.x, y = p.y }
            elseif mid == "RegularMonster" then
                cls, value, label = "monster", s.w_monster:get(), "Monster"
            elseif mid == "EliteMonster" then
                cls, value, label = "rare", s.w_rare:get(), "Elite monster"
            elseif mid == "CurrencyChest" then
                cls, value, label = "currency", s.w_currency:get(), "Currency chest"
            elseif mid == "UniqueChest" then
                cls, value, label = "unique", s.w_unique:get(), "Unique chest"
            elseif mid:find("Chest", 1, true) then
                cls, value, label = "chest", s.w_chest:get(), (mid:gsub("(%l)(%u)", "%1 %2"))
            elseif kind:find("strongboxexpedition", 1, true) then
                cls, value, label = "strongbox", s.w_strongbox:get(), "Buried strongbox (" .. (kind:gsub("strongboxexpedition", "")) .. ")"
            end
            if cls and value > 0 then
                out[#out + 1] = { id = id, x = p.x, y = p.y, value = value, est = true, size = size_of(m.entity), kind = cls, label = label }
            end
        end
    end
    if phase == 3 then
        local okI, icons = pcall(core.map.get_icons, { include_hidden = true })
        for _, i in ipairs(okI and icons or {}) do
            local name = tostring(i.icon or "")
            local low = name:lower()
            if name == "ExpeditionDetonator" and not memory.detonator then memory.detonator = { x = i.x, y = i.y } end
            if i.entity_id and not seen[i.entity_id] and not memory.targets[i.entity_id] and low:find("rewardchest", 1, true) then
                out[#out + 1] = {
                    id = "icon:" .. i.entity_id, entity_id = i.entity_id, x = i.x, y = i.y, kind = "icon", est = true,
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
    local area0 = core.object_manager.get_current_area()
    local okS, stats = false, nil
    if area0 then okS, stats = pcall(area0.get_stats, area0) end
    for k, v in pairs(okS and type(stats) == "table" and stats or {}) do
        if tostring(k):lower():find("expedition", 1, true) or tostring(k):lower():find("explosive", 1, true) then L[#L + 1] = "stat " .. tostring(k) .. " = " .. tostring(v) end
    end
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
                out[#out + 1] = { x = cur.x + (t.x - cur.x) / d * step * 0.6, y = cur.y + (t.y - cur.y) / d * step * 0.6 }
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

local function walk_filter(from, list, step)
    if #list == 0 then return list end
    local cells = {}
    for i, c in ipairs(list) do cells[i] = { x = math.floor(c.x), y = math.floor(c.y) } end
    local ok, res = pcall(core.nav.get_path_costs, cells, { from = { x = math.floor(from.x), y = math.floor(from.y) }, max_cost = step })
    if not ok or type(res) ~= "table" then return list end
    local out = {}
    for i, c in ipairs(list) do
        local r = res[i]
        if type(r) == "table" and r.cost and r.cost <= step then
            c.walk = r.cost
            out[#out + 1] = c
        end
    end
    return out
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
    for k = 1, count do
        local reach = step * math.max(1, count - k)
        local goal, gs = nil, 0
        for j, t in ipairs(targets) do
            if not covered[j] then
                local d = dist(cur, t)
                if d <= reach + radius then
                    local sc0 = t.value / (1 + d / step)
                    if sc0 > gs then goal, gs = t, sc0 end
                end
            end
        end
        local goal_d = goal and dist(cur, goal) or 0
        local pool = {}
        for _, raw in ipairs(candidates(cur, targets, covered, step, true)) do
            local c = snap(raw)
            if c and valid(c, cur, placed, step, spacing) then pool[#pool + 1] = { x = c.x, y = c.y } end
        end
        if goal then
            local okF, cells = pcall(core.nav.find_path, { x = math.floor(cur.x), y = math.floor(cur.y) }, { x = math.floor(goal.x), y = math.floor(goal.y) }, { max_expanded = 40000 })
            if okF and type(cells) == "table" and #cells > 1 then
                local cum, far, near = 0, nil, nil
                for i = 2, #cells do
                    cum = cum + dist(cells[i - 1], cells[i])
                    if cum > step * 0.97 then break end
                    far = cells[i]
                    if not near and dist(cells[i], goal) <= radius * 0.9 + (goal.size or 0) then near = cells[i] end
                end
                for _, c in ipairs({ near, far }) do
                    if c and valid(c, cur, placed, step, spacing) then pool[#pool + 1] = { x = c.x, y = c.y } end
                end
            end
        end
        pool = walk_filter(cur, pool, step)
        local first = {}
        for _, c in ipairs(pool) do
            first[#first + 1] = { c = c, g = gain(c, targets, covered, radius) }
        end
        for _, f in ipairs(first) do
            f.progress = goal and (goal_d - dist(f.c, goal)) or 0
            f.rank = f.g + (goal and goal.value * math.max(0, f.progress) / step * 0.5 or 0)
        end
        table.sort(first, function(a, b) return a.rank > b.rank end)
        local best, bs, bg = nil, -1, 0
        for i = 1, math.min(#first, 6) do
            local c, g = first[i].c, first[i].g
            local cov2 = {}
            for j, t in ipairs(targets) do cov2[j] = covered[j] or dist(c, t) <= radius + (t.size or 0) end
            local nxt = 0
            local pool2 = {}
            for _, raw2 in ipairs(candidates(c, targets, cov2, step, false)) do
                if dist(raw2, c) >= spacing then
                    local c2 = snap(raw2)
                    if c2 then pool2[#pool2 + 1] = { x = c2.x, y = c2.y } end
                end
            end
            for _, c2 in ipairs(pool2) do
                local g2 = gain(c2, targets, cov2, radius)
                if g2 > nxt then nxt = g2 end
            end
            local progress = first[i].progress or 0
            local sc = g + nxt * 0.6 + (goal and goal.value * math.max(0, progress) / step * 0.5 or 0)
            if g <= 0 and progress < step * 0.3 then sc = -1 end
            if sc > bs then best, bs, bg = c, sc, g end
        end
        if not best or bs <= 0 then break end
        if coroutine.isyieldable() then coroutine.yield() end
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
    if state.job then
        local ok, result, total, route, sw = coroutine.resume(state.job)
        if not ok then
            core.log_warning("Expedition Planner: " .. tostring(result))
            state.job = nil
        elseif coroutine.status(state.job) == "dead" then
            state.plan, state.covered, state.route, state.start_w = result or {}, total or 0, route, sw
            state.job = nil
        end
        return
    end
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
    local det = site and site.detonator
    if det and det.x == 0 and det.y == 0 then det = nil end
    local start = det or (st.detonator and pos_of(st.detonator)) or memory.detonator or (me and me:get_position())
    if site and site.last_placed then start = site.last_placed end
    if start then start = snap(start) or start end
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
    local function n(v) return tonumber(v) or 0 end
    local budget = math.max(n(site and site.max), n(st.max), n(site and site.count))
    local used = math.max(n(site and site.count and #(site.deployed or {})), n(st.placed), #((site and site.deployed) or st.placed_at or {}))
    local count = math.max(n(site and site.left), n(st.left))
    if budget > 0 then count = math.max(count, budget - used) end
    state.budget_src = budget > 0 and "encounter" or nil
    if count <= 0 then
        local area0 = core.object_manager.get_current_area()
        local okS, stats = false, nil
        if area0 then okS, stats = pcall(area0.get_stats, area0) end
        local best = 0
        for k, v in pairs(okS and type(stats) == "table" and stats or {}) do
            local key = tostring(k):lower()
            if key:find("explosive", 1, true) and not key:find("radius", 1, true) and not key:find("distance", 1, true) and not key:find("area", 1, true) and tonumber(v) and tonumber(v) > best and tonumber(v) < 100 then best = tonumber(v) end
        end
        if best > 0 then
            count = math.max(1, best - used)
            state.budget_src = "map stats"
        else
            count = s.fallback_bombs:get()
            state.budget_src = "fallback setting"
        end
    end
    if s.bombs:get() > 0 then
        count = math.max(0, s.bombs:get() - used)
        state.budget_src = "your setting"
    end
    state.bombs = count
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
    for _, t in ipairs(targets) do
        if #top >= 30 then break end
        if not s.only_valuable:get() or t.kind == "rune" or t.kind == "currency" then top[#top + 1] = t end
    end
    local pr, sp, rad = state.place_range, s.spacing:get(), state.radius
    state.job = coroutine.create(function()
        local result, total = plan(top, start, count, rad, pr, sp, existing)
        for _, p in ipairs(result) do p.w = core.nav.grid_to_world(p.x, p.y) end
        local route, prev = {}, start
        for _, p in ipairs(result) do
            local okF, cells = pcall(core.nav.find_path, { x = math.floor(prev.x), y = math.floor(prev.y) }, { x = math.floor(p.x), y = math.floor(p.y) }, { max_expanded = 40000 })
            if okF and type(cells) == "table" and #cells > 1 then
                local stride = math.max(1, math.floor(#cells / 40))
                for i = 1, #cells, stride do
                    local w = core.nav.grid_to_world(cells[i].x, cells[i].y)
                    if w then route[#route + 1] = w end
                end
            end
            if p.w then route[#route + 1] = p.w end
            prev = p
            coroutine.yield()
        end
        return result, total, route, core.nav.grid_to_world(start.x, start.y)
    end)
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
        if i > 30 then break end
        local keep = t.kind ~= "monster" and (not s.only_valuable:get() or t.kind == "rune" or t.kind == "currency")
        local w = keep and t.w or nil
        if w then
            local col = value_color(t.value, top)
            if s.show_targets:get() then wp:ring(w.x, w.y, 4 * k, { width = 3, color = col }) end
            if i <= 12 and s.show_labels:get() then
                wp:text(w.x, w.y, string.format("#%d  %s  %s%.0fc", i, t.short or t.kind, t.est and "~" or "", t.value), { size = 14, font = "bold", color = col, outline = { 0, 0, 0, 230 }, lift = 80 })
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
    local line = (state.route and #state.route >= 2) and state.route or pts
    if #line >= 2 then wp:path(line, { width = 6, color = { 255, 190, 60, 220 }, flow = 1 }) end
    for i, p in ipairs(state.plan) do
        local w = p.w
        if w then
            wp:disc(w.x, w.y, state.radius * k, { color = { 255, 140, 40, 45 }, edge = { 255, 140, 40, 15 } })
            wp:ring(w.x, w.y, state.radius * k, { width = 3, color = { 255, 160, 60, 220 } })
            wp:ring(w.x, w.y, 3 * k, { width = 6, color = { 255, 230, 120, 255 } })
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
        if i == 1 then kit.stat("Explosives planned", tostring(state.bombs or "?") .. "  (" .. tostring(state.budget_src or "?") .. ")")
        elseif i == 2 then kit.stat("Blast radius / range", string.format("%d / %d cells", state.radius, state.place_range or 0))
        elseif i == 3 then kit.stat("Planned bombs", tostring(#state.plan))
        else kit.stat("Value covered", string.format("%.0fc / %.0fc", state.covered, state.total)) end
    end, { min = 160 })
    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Targets by value", function()
                for i, t in ipairs(state.targets) do
                    if i > 25 then break end
                    kit.text(string.format("#%d  %s%.0fc   %s", i, t.est and "~" or "", t.value, t.label))
                end
                if #state.targets == 0 then kit.text("No targets found yet") end
            end)
        else
            kit.card("Rune recipes by value", function()
                for i, r in ipairs(state.recipes) do
                    if i > 20 then break end
                    kit.text(string.format("%.1f c   %s%s", r.value, tostring(r.name or r.recipe), r.unlocked == false and "  (locked)" or ""))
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
