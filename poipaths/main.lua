local CONFIG_VERSION = 1
local REPATH_CELLS = 15
local RESCAN_CELLS = 20
local ARRIVE_CELLS = 8
local MERGE_CELLS = 10
local JOBS_PER_TICK = 3
local MAP_SAMPLE = 10
local GROUND_STEP = 4
local MAIN = { boss = true, exit = true }

local CATS = {
    { id = "boss",       label = "Boss",           color = { 255, 82, 82, 255 } },
    { id = "exit",       label = "Exits",          color = { 92, 168, 255, 255 } },
    { id = "checkpoint", label = "Checkpoints",    color = { 255, 122, 196, 255 } },
    { id = "waypoint",   label = "Waypoint",       color = { 70, 228, 228, 255 } },
    { id = "shrine",     label = "Shrines",        color = { 255, 206, 84, 255 } },
    { id = "strongbox",  label = "Strongboxes",    color = { 255, 146, 58, 255 } },
    { id = "league",     label = "League content", color = { 198, 122, 255, 255 } },
    { id = "other",      label = "Other icons",    color = { 196, 200, 212, 255 } },
}

local CAT_BY_ID = {}
for _, c in ipairs(CATS) do CAT_BY_ID[c.id] = c end

local LEAGUE_WORDS = {
    "essence", "breach", "ritual", "abyss", "expedition", "delirium", "ultimatum",
    "sanctum", "incursion", "harvest", "blight", "legion", "heist", "azmeri", "wisp",
}

local cfg = {
    max_paths = 8,
    map = true,
    ground = false,
    labels = true,
    legend = true,
    cats = {
        boss = true, exit = true, checkpoint = true, waypoint = true,
        shrine = true, strongbox = true, league = true, other = false,
    },
}

local area_id = nil
local layout = nil
local layout_note = nil
local pois = {}
local scan_from = nil
local paths = {}
local stats = { pois = 0, paths = 0, pending = 0 }

local MENU_FREQUENT = {
    "inventory", "stash", "guild_stash", "passive_tree", "character", "world_map",
    "npc_dialog", "skill_panel", "purchase", "sell",
}

local MENU_SLOW = { "endgame_atlas", "spirit_panel" }
local SLOW_EVERY = 4
local slow_cursor = 1
local slow_tick = 0
local jobs_last_tick = 0

local MENU_RARE = {
    "trade", "atlas", "social", "mtx_combine", "mtx_recycle", "mtx_reclaim", "relic_storage",
    "relic_altar", "reward", "challenges", "ultimatum", "ultimatum_rewards",
    "skill_gem_craft", "support_gem_craft", "spirit_gem_craft", "salvage_bench", "gold_respec",
    "reforging_bench", "crafting_bench", "gamble_vendor", "disenchant", "instilling",
    "incursion", "abyss_well", "brequel_tree", "exchange", "merchant_shop", "sanctum",
    "sanctum_selection", "instance_chooser", "favours", "expedition", "expedition_remnant",
    "temple_bench",
}

local RARE_PER_TICK = 5
local rare_cursor = 1
local open_rare = {}

local hidden = false
local hidden_by = nil
local hud = core.hud.panel({ id = "poipaths_legend", title = "Paths", x = -24, y = 300, width = 250 })

local function menu_open()
    for _, name in ipairs(MENU_FREQUENT) do
        if core.game_ui.is_open(name) == true then return name end
    end
    for name in pairs(open_rare) do
        if core.game_ui.is_open(name) ~= true then open_rare[name] = nil end
    end
    for _ = 1, RARE_PER_TICK do
        local name = MENU_RARE[rare_cursor]
        rare_cursor = rare_cursor % #MENU_RARE + 1
        if core.game_ui.is_open(name) == true then open_rare[name] = true end
    end
    slow_tick = slow_tick + 1
    if slow_tick >= SLOW_EVERY and jobs_last_tick == 0 then
        slow_tick = 0
        local name = MENU_SLOW[slow_cursor]
        slow_cursor = slow_cursor % #MENU_SLOW + 1
        if core.game_ui.is_open(name) == true then open_rare[name] = true end
    end
    local name = next(open_rare)
    if name then return name end
    if core.market.is_open() == true then return "market" end
    return nil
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

local function save()
    core.storage.set("config", cfg)
    core.storage.set("config_version", CONFIG_VERSION)
end

local function load()
    if core.storage.get("config_version") ~= CONFIG_VERSION then return end
    local data = core.storage.get("config")
    if type(data) ~= "table" then return end
    for k, v in pairs(cfg) do
        if k == "cats" then
            if type(data.cats) == "table" then
                for ck, cv in pairs(cfg.cats) do
                    if type(data.cats[ck]) == type(cv) then cfg.cats[ck] = data.cats[ck] end
                end
            end
        elseif type(data[k]) == type(v) then
            cfg[k] = data[k]
        end
    end
end

local function dist(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function categorize_icon(name)
    local lower = tostring(name):lower()
    if lower:find("waypoint", 1, true) then return "waypoint" end
    if lower:find("checkpoint", 1, true) then return "checkpoint" end
    if lower:find("shrine", 1, true) then return "shrine" end
    if lower:find("strongbox", 1, true) or lower:find("chest", 1, true) then return "strongbox" end
    if lower:find("boss", 1, true) then return "boss" end
    if lower:find("transition", 1, true) or lower:find("exit", 1, true) or lower:find("portal", 1, true) then
        return "exit"
    end
    for _, w in ipairs(LEAGUE_WORDS) do
        if lower:find(w, 1, true) then return "league" end
    end
    return "other"
end

local function read_layout(area)
    local out = {}
    local pending = false

    local boss, why = area:get_boss()
    if boss and type(boss.spots) == "table" then
        local name = (boss.monsters and boss.monsters[1] and boss.monsters[1].name) or "Boss"
        for _, s in ipairs(boss.spots) do
            out[#out + 1] = { cat = "boss", x = s.x, y = s.y, name = name }
        end
    elseif type(why) == "string" and why:find("loading", 1, true) then
        pending = true
    end

    local exits, ewhy = area:get_exits()
    if type(exits) == "table" then
        for _, e in ipairs(exits) do
            if not e.disabled then
                out[#out + 1] = { cat = "exit", x = e.x, y = e.y, name = e.name or "Exit" }
            end
        end
    elseif type(ewhy) == "string" and ewhy:find("loading", 1, true) then
        pending = true
    end

    local cps = core.checkpoints.get_known()
    if type(cps) == "table" then
        for _, c in ipairs(cps) do
            out[#out + 1] = {
                cat = c.is_boss and "boss" or "checkpoint",
                x = c.x,
                y = c.y,
                name = c.is_boss and "Boss checkpoint" or ("Checkpoint " .. tostring(c.id)),
            }
        end
    end

    if pending then return nil, "reading the map layout" end
    return out, nil
end

local function read_icons()
    local out = {}
    local icons = core.world.get_minimap_icons()
    if type(icons) ~= "table" then return out end
    for _, i in ipairs(icons) do
        if not i.hidden and i.x and i.y then
            out[#out + 1] = { cat = categorize_icon(i.icon), x = i.x, y = i.y, name = tostring(i.icon) }
        end
    end
    return out
end

local function merge(list)
    local kept = {}
    for _, p in ipairs(list) do
        local dup = false
        for _, k in ipairs(kept) do
            if k.cat == p.cat and dist(k, p) < MERGE_CELLS then
                dup = true
                break
            end
        end
        if not dup then kept[#kept + 1] = p end
    end
    return kept
end

local function rescan(pos)
    local list = {}
    for _, p in ipairs(layout or {}) do list[#list + 1] = p end
    for _, p in ipairs(read_icons()) do list[#list + 1] = p end
    list = merge(list)

    local chosen = {}
    for _, p in ipairs(list) do
        p.d = dist(pos, p)
        if cfg.cats[p.cat] and p.d > ARRIVE_CELLS then chosen[#chosen + 1] = p end
    end
    table.sort(chosen, function(a, b)
        if (a.cat == "boss") ~= (b.cat == "boss") then return a.cat == "boss" end
        return a.d < b.d
    end)
    while #chosen > cfg.max_paths do table.remove(chosen) end

    for _, p in ipairs(chosen) do p.key = p.cat .. ":" .. p.x .. "," .. p.y end
    pois = chosen
    stats.pois = #list
    scan_from = { x = pos.x, y = pos.y }
end

local function to_world(cells)
    local out = {}
    for i = 1, #cells, MAP_SAMPLE do
        local c = cells[i]
        local w = core.nav.grid_to_world(c.x, c.y)
        if w then out[#out + 1] = { x = w.x, y = w.y, z = w.z } end
    end
    local last = cells[#cells]
    if last then
        local w = core.nav.grid_to_world(last.x, last.y)
        if w then out[#out + 1] = { x = w.x, y = w.y, z = w.z } end
    end
    return out
end

local function update_paths(pos)
    local live = {}
    local submitted = 0
    local pending = 0

    for _, p in ipairs(pois) do
        local entry = paths[p.key]
        if not entry then
            entry = { poi = p }
            paths[p.key] = entry
        end
        entry.poi = p
        live[p.key] = true

        local stale = not entry.from or dist(pos, entry.from) > REPATH_CELLS
        if stale and submitted < JOBS_PER_TICK then
            local job = core.nav.find_way_job({ x = pos.x, y = pos.y }, { x = p.x, y = p.y }, { replaces = entry.job })
            if job then
                entry.job = job
                entry.from = { x = pos.x, y = pos.y }
                submitted = submitted + 1
            end
        end

        if entry.job then
            local res, why = entry.job:poll()
            if type(res) == "table" and res.legs then
                local cells = {}
                for _, leg in ipairs(res.legs) do
                    for _, c in ipairs(leg.path or {}) do cells[#cells + 1] = c end
                end
                -- The next leg starts somewhere else, behind a teleporter or a crossing.
                local leg, line = res.legs[1] and res.legs[1].path or {}, {}
                for i = 1, #leg - 1, GROUND_STEP do
                    line[#line + 1] = leg[i]
                end
                line[#line + 1] = leg[#leg]
                entry.ground = line
                entry.cells = #cells
                entry.raw = cells
                entry.job = nil
            elseif why == "pending" then
                pending = pending + 1
            elseif why then
                entry.why = why
                entry.job = nil
            end
        end
    end

    for key in pairs(paths) do
        if not live[key] then paths[key] = nil end
    end

    for _, e in pairs(paths) do
        if e.raw then
            e.world = to_world(e.raw)
            e.raw = nil
            break
        end
    end

    local n = 0
    for _, e in pairs(paths) do
        if e.world then n = n + 1 end
    end
    stats.paths = n
    stats.pending = pending
    jobs_last_tick = submitted
end

local scene = { layers = {}, looks = false, broken = false, filled = false }

local function scene_looks()
    local color = { value = "color" }
    local looks = {
        way = { { "path", width = 2.2, color = color, border = { 0, 0, 0, 150 }, border_width = 0.9 } },
        goal = {
            { "circle", r = 7, fill = { 0, 0, 0, 170 } },
            { "circle", r = 5, fill = color },
            { "text", text = { value = "name" }, x = 9, y = -8, size = 13, font = "semibold", align = "left", color = color, outline = { 0, 0, 0, 220 } },
        },
        main = { { "path", role = "route", width = 19, color = color, unit = "world", trim = true } },
        side = { { "path", role = "optional", width = 13, color = color, unit = "world", trim = true } },
    }
    for name, parts in pairs(looks) do
        local ok, why = core.scene.look(name, parts)
        if not ok then return why end
    end
    for name, opts in pairs({ ground = { depth = "world" }, map = { depth = "auto", clip = "map" } }) do
        local layer, why = core.scene.layer(name, opts)
        if not layer then return why end
        scene.layers[name] = layer
    end
    scene.looks = true
    return nil
end

local function scene_items(me)
    local ground, map = {}, {}
    for key, e in pairs(paths) do
        local color = CAT_BY_ID[e.poi.cat].color
        if cfg.ground and e.ground and #e.ground > 1 then
            if e.ground_of ~= e.ground then
                local at = { { entity = me, point = "ground" } }
                for i = 2, #e.ground do at[i] = { cell = { x = e.ground[i].x, y = e.ground[i].y } } end
                e.ground_of = e.ground
                e.ground_item = { at = at, look = MAIN[e.poi.cat] and "main" or "side", values = { color = color } }
            end
            ground[key] = e.ground_item
        end
        if cfg.map and e.world and #e.world > 1 then
            local name = cfg.labels and e.poi.name or nil
            if e.world_of ~= e.world or e.label_of ~= name then
                e.world_of, e.label_of = e.world, name
                e.way_item = { at = e.world, look = "way", space = "map", values = { color = color }, order = 0 }
                e.goal_item = { at = e.world[#e.world], look = "goal", space = "map", values = { color = color, name = name }, when = { inside = "center" }, order = 1 }
            end
            map["way:" .. key], map["goal:" .. key] = e.way_item, e.goal_item
        end
    end
    return ground, map
end

local function scene_fill(me)
    if not scene.looks then
        local why = scene_looks()
        if why then return why end
    end
    local ground, map = scene_items(me)
    local did, why = scene.layers.ground:sync(ground)
    if not did then return why end
    for _, key in ipairs(did.stale) do paths[key].ground_of = nil end
    did, why = scene.layers.map:sync(map)
    if not did then return why end
    scene.filled = true
    return nil
end

local function scene_clear()
    if not scene.filled then return end
    scene.filled = false
    for _, layer in pairs(scene.layers) do layer:clear() end
end

local function scene_sync(me)
    if scene.broken or not core.scene then return end
    if hidden then
        scene_clear()
        return
    end
    local ok, why = pcall(scene_fill, me)
    if ok and not why then return end
    scene.broken, scene.filled = true, false
    for _, layer in pairs(scene.layers) do layer:clear() end
    core.log_warning("PoI Paths: the paths are drawn the old way, " .. tostring(why))
end

local function scene_drawn()
    return scene.filled and core.scene.is_active() == true
end

function on_tick(stage)
    if stage ~= core.stage.IN_GAME then
        hidden, hidden_by = true, "menu"
        scene_sync()
        return
    end
    hidden_by = menu_open()
    hidden = hidden_by ~= nil
    if hidden then scene_sync() end
    local area = core.object_manager.get_current_area()
    local me = core.object_manager.get_local_player()
    if not area or not me then return end
    local pos = me:get_position()
    if not pos then return end

    local id = area:get_id()
    if id ~= area_id then
        area_id = id
        layout, layout_note = nil, nil
        pois, paths, scan_from = {}, {}, nil
    end

    if not layout then
        local l, why = read_layout(area)
        if l then
            layout = l
            layout_note = nil
            scan_from = nil
        else
            layout_note = why
        end
    end

    if not scan_from or dist(pos, scan_from) > RESCAN_CELLS then
        rescan(pos)
    end
    update_paths(pos)
    scene_sync(me)
end

function on_area_change()
    scene_clear()
    area_id = nil
end

local function draw_map(p, view)
    for _, e in pairs(paths) do
        if e.world and #e.world > 1 then
            local cat = CAT_BY_ID[e.poi.cat]
            local projected = view:project_many(e.world)
            if type(projected) == "table" then
                local run = {}
                local function flush()
                    if #run > 1 then
                        p:polyline(run, { thickness = 4, color = { 0, 0, 0, 150 } })
                        p:polyline(run, { thickness = 2.2, color = cat.color })
                    end
                    run = {}
                end
                for _, pt in ipairs(projected) do
                    if pt.inside then
                        run[#run + 1] = { pt.x, pt.y }
                    else
                        flush()
                    end
                end
                flush()

                local last = projected[#projected]
                if last and last.inside then
                    p:circle(last.x, last.y, 7, { color = { 0, 0, 0, 170 } })
                    p:circle(last.x, last.y, 5, { color = cat.color })
                    if cfg.labels then
                        p:text(last.x + 9, last.y - 8, e.poi.name, {
                            size = 13,
                            font = "semibold",
                            color = cat.color,
                            outline = { 0, 0, 0, 220 },
                        })
                    end
                end
            end
        end
    end
end

local function draw_ground()
    local wp = core.render.world()
    if not wp then return end
    for _, e in pairs(paths) do
        if e.ground and #e.ground > 1 then
            local cat = CAT_BY_ID[e.poi.cat]
            wp:path(e.ground, {
                grid = true,
                role = MAIN[cat.id] and "route" or "optional",
                width = MAIN[cat.id] and 19 or 13,
                color = cat.color,
            })
        end
    end
end

local function legend_rows()
    local best = {}
    for _, e in pairs(paths) do
        if e.cells then
            local cur = best[e.poi.cat]
            if not cur or e.cells < cur.cells then best[e.poi.cat] = e end
        end
    end
    local rows = {}
    for _, c in ipairs(CATS) do
        local e = best[c.id]
        if e then
            rows[#rows + 1] = { cat = c, name = e.poi.name, cells = e.cells }
        end
    end
    return rows
end

local function fit(p, text, size, max_w)
    if p:measure(text, { size = size }) <= max_w then return text end
    local cut = text
    while #cut > 1 and p:measure(cut .. "...", { size = size }) > max_w do
        cut = cut:sub(1, -2)
    end
    return cut .. "..."
end

local function draw_legend()
    local rows = legend_rows()
    if #rows == 0 then return end
    for _, row in ipairs(rows) do
        hud:canvas(22, function(p)
            local w = p:size()
            local c = row.cat.color
            p:rect(0, 4, 4, 14, { color = c, rounding = 2 })
            p:text(12, 3, row.cat.label, { size = 13, font = "semibold", color = c })
            local label_w = p:measure(row.cat.label, { size = 13, font = "semibold" })
            local cells = tostring(row.cells)
            local cells_w = p:measure(cells, { size = 12 })
            p:text(w, 4, cells, { size = 12, color = { 150, 156, 170, 255 }, align = "right" })
            local room = w - (12 + label_w + 12) - (cells_w + 8)
            if room > 20 then
                p:text(w - cells_w - 8, 4, fit(p, row.name, 12, room), {
                    size = 12,
                    color = { 226, 230, 238, 255 },
                    align = "right",
                })
            end
        end)
    end
end

local WINDOWS = { "stash", "guild_stash", "purchase", "sell", "trade", "merchant_shop", "exchange", "character", "passive_tree", "world_map" }
local COVER_MS = 100
local cover = { at = -math.huge, open = false }

local function covered()
    local now = core.get_update_time()
    if now - cover.at < COVER_MS then return cover.open end
    cover.at, cover.open = now, false
    for _, name in ipairs(WINDOWS) do
        if core.game_ui.is_open(name) == true then
            cover.open = true
            break
        end
    end
    return cover.open
end

function on_render()
    if hidden or core.get_stage() ~= core.stage.IN_GAME then return end
    if next(paths) == nil then return end
    local depth = core.render.set_depth
    if depth then depth("world") end
    local by_scene = scene_drawn()
    if cfg.ground and not by_scene then draw_ground() end
    if depth then depth("auto") end
    if cfg.map and not by_scene then
        local view = core.map.get_view()
        if view then
            local p = core.render.painter()
            if p then draw_map(p, view) end
        end
    end
    if cfg.legend and not covered() then draw_legend() end
end

function on_workspace()
    local kit = core.ui.kit

    kit.heading("PoI Paths", {
        subtitle = "Coloured paths to everything worth visiting on the map",
        icon = icon("route") or icon("map"),
    })

    kit.grid(3, function(i)
        if i == 1 then
            kit.stat("Points found", stats.pois)
        elseif i == 2 then
            kit.stat("Paths shown", stats.paths, { unit = "of " .. cfg.max_paths })
        else
            kit.stat("Searching", stats.pending)
        end
    end, { min = 200 })

    if layout_note then
        kit.space(6)
        kit.callout("info", "Map layout: " .. layout_note)
    end
    if hidden_by then
        kit.space(6)
        kit.callout("info", "Hidden while " .. hidden_by .. " is open.")
    end

    kit.space(8)

    kit.columns({ 1, 1 }, function(col)
        if col == 1 then
            kit.card("Categories", function()
                for _, c in ipairs(CATS) do
                    kit.field(c.label, function()
                        local ch, v = kit.toggle("cat_" .. c.id, cfg.cats[c.id])
                        if ch then
                            cfg.cats[c.id] = v
                            scan_from = nil
                            save()
                        end
                        kit.same_line()
                        kit.pill(c.id, { color = c.color })
                    end)
                end
            end)

            kit.card("Display", function()
                kit.field("On the map", function()
                    local ch, v = kit.toggle("map", cfg.map)
                    if ch then cfg.map = v; save() end
                end, { detail = "Large map and minimap" })
                kit.field("On the ground", function()
                    local ch, v = kit.toggle("ground", cfg.ground)
                    if ch then cfg.ground = v; save() end
                end, { detail = "Painted on the floor" })
                kit.field("Legend", function()
                    local ch, v = kit.toggle("legend", cfg.legend)
                    if ch then cfg.legend = v; save() end
                end, { detail = "A HUD panel: move it on the Layout page" })
                kit.field("Labels", function()
                    local ch, v = kit.toggle("labels", cfg.labels)
                    if ch then cfg.labels = v; save() end
                end)
                kit.field("Most paths", function()
                    local ch, v = kit.number("maxp", cfg.max_paths, { min = 1, max = 20 })
                    if ch then
                        cfg.max_paths = v
                        scan_from = nil
                        save()
                    end
                end, { detail = "Nearest first, the boss always", changed = cfg.max_paths ~= 8 })
            end)
        else
            kit.card("Current targets", function()
                if #pois == 0 then
                    kit.empty(icon("map-pin") or "map", "Nothing to show",
                        "No point of interest in range for the enabled categories.")
                    return
                end
                local rows = {}
                for _, p in ipairs(pois) do
                    local e = paths[p.key]
                    local state = (e and e.cells) and (e.cells .. " cells") or (e and e.why) or "searching"
                    rows[#rows + 1] = { { CAT_BY_ID[p.cat].label, "accent" }, p.name, state }
                end
                kit.table("targets", { "Kind", "Name", "Path" }, rows, { weights = { 2, 4, 2 } })
            end)
        end
    end)
end

load()
