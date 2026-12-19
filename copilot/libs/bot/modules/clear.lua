local Move = require("bot.move")

local M = {
    id = "clear",
    name = "Map Clearing",
    icon = "swords",
    scope = "map",
    text = "Explores the map, hunts rares and the boss, fights packs near the way and decides when the map is done.",
    defaults = { enabled = true },
    priorities = {
        { key = "clear_explore", label = "Map Clearing: Exploration", default = 0.2 },
        { key = "clear_boss", label = "Map Clearing: Map Boss", default = 1.0 },
        { key = "clear_rares", label = "Map Clearing: Rare Mobs", default = 1.0 },
        { key = "clear_nearby", label = "Map Clearing: Nearby Mobs", default = 0.5 },
    },
}

local SCAN_MS = 500
local GONE_RADIUS = 25
local HUNT_SCAN_MS = 1000
local WEIGHT = { normal = 1, magic = 1.5, rare = 4, unique = 6 }

local st = { rares = {}, scan_at = -math.huge, tiles = nil, explored = 0, explore_from = nil, frontier = nil, objectives = nil, obj_at = -math.huge, boss = nil }

function M.on_area()
    st = { rares = {}, scan_at = -math.huge, tiles = nil, explored = 0, explore_from = nil, frontier = nil, objectives = nil, obj_at = -math.huge, boss = nil }
end

function M.on_entity_died(e)
    local id = e:get_id()
    if id and st.rares[id] then st.rares[id].alive = false end
    if st.boss and st.boss.ids and id and st.boss.ids[id] then st.boss.dead = true end
end

local function walkable_tiles(area)
    local ex, terrain = area:get_exploration(), area:get_terrain()
    if not ex or not terrain then return nil end
    local list = {}
    local half = math.floor(ex.cells_per_tile / 2)
    for ty = 0, ex.tiles_y - 1 do
        for tx = 0, ex.tiles_x - 1 do
            local cx, cy = tx * ex.cells_per_tile + half, ty * ex.cells_per_tile + half
            if terrain.is_walkable(cx, cy) then list[#list + 1] = { cx, cy } end
        end
    end
    return list
end

local function update_explored(ctx)
    if st.explore_from and Move.dist(ctx.pos, st.explore_from) < 20 then return end
    st.explore_from = { x = ctx.pos.x, y = ctx.pos.y }
    if not st.tiles then
        st.tiles = walkable_tiles(ctx.area)
        if not st.tiles or #st.tiles == 0 then
            st.tiles = nil
            return
        end
    end
    local ex = ctx.area:get_exploration()
    if not ex then return end
    local n = 0
    for _, t in ipairs(st.tiles) do
        if ex.is_explored(t[1], t[2]) == true then n += 1 end
    end
    st.explored = n / #st.tiles
end

local function scan(ctx)
    if ctx.now - st.scan_at < SCAN_MS then return end
    st.scan_at = ctx.now
    local rows = core.combat.get_threats({ min_rarity = "rare", range = 200, limit = 40 }) or {}
    local seen = {}
    for _, r in ipairs(rows) do
        if r.id and not r.minion and (r.health_percent == nil or r.health_percent > 0) then
            seen[r.id] = true
            local cur = st.rares[r.id]
            if cur then
                cur.x, cur.y, cur.alive = r.x, r.y, true
            else
                local name = r.entity and r.entity:get_name() or r.rarity
                st.rares[r.id] = { id = r.id, x = r.x, y = r.y, alive = true, name = name, boss = r.boss == true, rarity = r.rarity }
            end
        end
    end
    for id, r in pairs(st.rares) do
        if r.alive and not seen[id] and Move.dist(ctx.pos, r) < GONE_RADIUS then
            local e = core.object_manager.get_entity(id)
            if not e or e:is_alive() == false then r.alive = false end
        end
    end
    if not st.boss then
        local info = ctx.area:get_boss()
        if info then
            st.boss = { spots = info.spots or {}, ids = {}, names = {}, dead = false }
            for _, m in ipairs(info.monsters or {}) do st.boss.names[#st.boss.names + 1] = m.name end
        end
    end
    if st.boss then
        local info = ctx.area:get_boss()
        for _, e in ipairs((info and info.entities) or {}) do
            local id = e:get_id()
            if id then
                st.boss.ids[id] = true
                if e:is_alive() == false then st.boss.dead = true end
            end
        end
    end
end

local function scan_all(ctx)
    if ctx.now - (st.mob_at or -math.huge) < HUNT_SCAN_MS then return end
    st.mob_at = ctx.now
    st.mobs = st.mobs or {}
    local list = core.object_manager.get_entities({ kind = "monster", sleeping = true })
    if not list then return end
    local seen = {}
    for _, e in ipairs(list) do
        local id = e:get_id()
        if id then
            if e:is_alive() == false then
                st.mobs[id] = nil
            elseif e:is_hostile() == true and e:is_owned_by_player() ~= true then
                local p = e:get_position()
                if p then
                    seen[id] = true
                    local m = st.mobs[id]
                    if not m then
                        m = { id = id, rarity = e:get_rarity() or "normal" }
                        st.mobs[id] = m
                    end
                    m.x, m.y = p.x, p.y
                    if not m.immune_at or ctx.now - m.immune_at > 5000 then
                        m.immune_at = ctx.now
                        m.immune = e:cannot_be_damaged() == true or e:is_targetable() == false and Move.dist(ctx.pos, p) < 100
                    end
                    if Move.dist(ctx.pos, p) < 30 then
                        if e:is_targetable() ~= true then m.ghost_since = m.ghost_since or ctx.now else m.ghost_since = nil end
                    end
                end
            end
        end
    end
    for id, m in pairs(st.mobs) do
        if not seen[id] and Move.dist(ctx.pos, m) < GONE_RADIUS then st.mobs[id] = nil end
    end
    local valid = {}
    for id, m in pairs(st.mobs) do
        local ghost = m.ghost_since and ctx.now - m.ghost_since > 3000
        if not ghost and not m.bad and not m.immune and not ctx.bot.is_ignored(id) and not ctx.tasks.blacklist["hunt:" .. id] then valid[#valid + 1] = m end
    end
    local packs = {}
    for _, m in ipairs(valid) do
        local w, n = 0, 0
        if #valid <= 500 then
            for _, o in ipairs(valid) do
                if (o.x - m.x) ^ 2 + (o.y - m.y) ^ 2 <= 400 then
                    w += WEIGHT[o.rarity] or 1
                    n += 1
                end
            end
        else
            w, n = WEIGHT[m.rarity] or 1, 1
        end
        packs[#packs + 1] = { id = m.id, x = m.x, y = m.y, w = w, n = n, rarity = m.rarity }
    end
    st.packs = packs
end

function M.known_monsters()
    return #(st.packs or {})
end

local function objectives(ctx)
    if ctx.now - st.obj_at < 1000 then return st.objectives end
    st.obj_at = ctx.now
    local list = core.league.get_objectives({ which = "required" })
    if type(list) == "table" then
        local open = 0
        for _, o in ipairs(list) do
            if not o.completed then open += 1 end
        end
        local done = 0
        local boss_done = nil
        for _, o in ipairs(core.league.get_objectives({ which = "all" }) or {}) do
            if o.completed then done += 1 end
            if tostring(o.id):find("Boss", 1, true) then boss_done = o.completed == true end
        end
        st.objectives = { total = open + done, done = done, open = open, boss_done = boss_done }
        if boss_done and st.boss then st.boss.dead = true end
    end
    return st.objectives
end

function M.live_rares()
    local out = {}
    for _, r in pairs(st.rares) do
        if r.alive then out[#out + 1] = r end
    end
    return out
end

function M.region(cell)
    local t = st.terrain
    if not t or not cell then return nil end
    local ok, r = pcall(t.region, math.floor(cell.x + 0.5), math.floor(cell.y + 0.5))
    if ok and r and r > 0 then return r end
    return nil
end

function M.floor()
    return st.floor, st.floor_open
end

function M.floor_open()
    return st.floor_open == true
end

function M.debug(ctx)
    local lines = {}
    local function add(k, v) lines[#lines + 1] = k .. " = " .. tostring(v) end
    local c = ctx.cfg.clearing
    add("pos", ctx.pos.x .. "," .. ctx.pos.y)
    add("clearing", string.format("kill_bosses=%s kill_rares=%s kill_nearby=%s nearby=%s explore_pct=%s", tostring(c.kill_bosses), tostring(c.kill_rares), tostring(c.kill_nearby), tostring(c.nearby_distance), tostring(c.explore_pct)))
    if st.boss then
        add("boss.dead", st.boss.dead)
        add("boss.names", table.concat(st.boss.names, ", "))
        for i, s in ipairs(st.boss.spots) do
            local way, why = core.nav.find_way({ x = ctx.pos.x, y = ctx.pos.y }, { x = s.x, y = s.y })
            add("boss.spot" .. i, s.x .. "," .. s.y .. " way=" .. tostring(way ~= nil) .. " why=" .. tostring(why))
        end
        for id in pairs(st.boss.ids) do add("boss.id", id) end
    else
        add("boss", "unknown (Area:get_boss returned nothing yet)")
    end
    for id, r in pairs(st.rares) do add("rare " .. id, tostring(r.name) .. " alive=" .. tostring(r.alive) .. " boss=" .. tostring(r.boss) .. " at " .. r.x .. "," .. r.y) end
    local f1, w1 = core.nav.find_frontier("minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = false })
    local f2, w2 = core.nav.find_frontier("minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
    add("frontier (walk)", f1 and (f1.id .. " at " .. f1.cell.x .. "," .. f1.cell.y) or tostring(w1))
    add("frontier (links)", f2 and (f2.id .. " at " .. f2.cell.x .. "," .. f2.cell.y) or tostring(w2))
    add("explored", st.explored)
    add("known monsters", #(st.packs or {}))
    add("floor", tostring(st.floor) .. " open=" .. tostring(st.floor_open))
    for k in pairs(ctx.tasks.blacklist) do add("blacklisted", k) end
    for k in pairs(ctx.tasks.done) do add("done", k) end
    for k in pairs(st.visited or {}) do add("visited tile", k) end
    local o = core.league.get_objectives({ which = "required" })
    for _, x in ipairs(core.league.get_objectives({ which = "all" }) or {}) do add("objective", tostring(x.id) .. " completed=" .. tostring(x.completed)) end
    return table.concat(lines, "\n")
end

function M.explored()
    return st.explored or 0
end

function M.boss_state()
    if not st.boss then return "unknown" end
    if st.boss.dead then return "dead" end
    if #st.boss.spots == 0 then
        if st.objectives and st.objectives.boss_done == nil and #st.boss.names == 0 then return "none" end
        return "unknown"
    end
    return "alive"
end

function M.complete(ctx)
    local c = ctx.cfg.clearing
    local list = {}
    local o = objectives(ctx)
    if c.require_completed then
        list[#list + 1] = { label = "Map completed", ok = o ~= nil and o.open == 0, detail = o and (o.done .. " / " .. o.total) or "?" }
    end
    if c.explore_pct > 0 then
        list[#list + 1] = { label = "Explored " .. c.explore_pct .. "%", ok = (st.explored or 0) * 100 >= c.explore_pct,
            detail = string.format("%d%%", math.floor((st.explored or 0) * 100)) }
    end
    if c.kill_rares then
        local live = #M.live_rares()
        list[#list + 1] = { label = "Rares killed", ok = live == 0, detail = live .. " alive" }
    end
    if c.kill_bosses then
        local b = M.boss_state()
        list[#list + 1] = { label = "Boss killed", ok = b == "dead" or b == "none", detail = b }
    end
    if #list == 0 then return false, list end
    for _, x in ipairs(list) do
        if not x.ok then return false, list end
    end
    return true, list
end

local function fight_task(ctx, out, id, cell, label, base, pri)
    local d = Move.dist(ctx.pos, cell)
    out[#out + 1] = {
        key = "fight:" .. id, kind = "fight", label = label, entity_id = id, cell = cell,
        score = ctx.score(base, ctx.priority(pri), d),
    }
end

function M.propose(ctx, out)
    update_explored(ctx)
    scan(ctx)
    objectives(ctx)
    local c = ctx.cfg.clearing
    local boss_fight = false
    for _, r in pairs(st.rares) do
        local is_boss = r.boss or (st.boss and st.boss.ids[r.id])
        if r.alive and not ctx.bot.is_ignored(r.id) and ((is_boss and c.kill_bosses) or (not is_boss and c.kill_rares)) then
            fight_task(ctx, out, r.id, r, (is_boss and "Boss " or "Rare ") .. tostring(r.name), is_boss and 220 or 100, is_boss and "clear_boss" or "clear_rares")
            if is_boss then boss_fight = true end
        end
    end
    if c.kill_bosses and st.boss and not st.boss.dead and st.boss.spots[1] then
        local s = st.boss.spots[1]
        if not boss_fight then
            out[#out + 1] = {
                key = "boss_spot", kind = "boss", label = "Go to " .. tostring(st.boss.names[1] or "the boss"), cell = { x = s.x, y = s.y },
                repeatable = true, max_fails = 6,
                score = 200 * ctx.priority("clear_boss"),
            }
        end
    end
    local boss_going = c.kill_bosses and st.boss and not st.boss.dead and st.boss.spots[1] ~= nil
        and not ctx.tasks.blacklist["boss_spot"]
    if c.kill_nearby then
        local reach = ctx.pilot.reach()
        local rows = core.combat.get_threats({ range = c.nearby_distance, limit = 30 }) or {}
        local best = nil
        for _, r in ipairs(rows) do
            if r.id and not r.minion and (r.health_percent == nil or r.health_percent > 0) and not ctx.bot.is_ignored(r.id) and (r.distance or 0) > reach * 0.8
                and r.targetable ~= false and not (r.entity and r.entity:cannot_be_damaged() == true) then
                if not best or r.distance < best.distance then best = r end
            end
        end
        if best then
            fight_task(ctx, out, best.id, { x = best.x, y = best.y }, "Pack nearby", 70, "clear_nearby")
            out[#out].interrupt = true
        end
    end
    for _, t in ipairs(out) do
        if t.kind == "fight" and t.label:find("^Rare") and Move.dist(ctx.pos, t.cell) <= c.nearby_distance then t.interrupt = true end
    end
    scan_all(ctx)
    local pack = nil
    if c.kill_nearby then
        local boss_cell = boss_going and st.boss.spots[1] or nil
        local direct = boss_cell and Move.dist(ctx.pos, boss_cell) or nil
        local best = -1
        for _, r in ipairs(st.packs or {}) do
            local m = st.mobs[r.id]
            if m and not m.bad and not m.immune and not ctx.tasks.blacklist["hunt:" .. r.id] then
                local d = Move.dist(ctx.pos, r)
                local ok = true
                if boss_cell then
                    ok = r.w >= 3 and d + Move.dist(r, boss_cell) - direct <= math.max(25, direct * 0.25)
                end
                local v = r.w / (1 + d / 40)
                if ok and v > best then best, pack = v, { row = r, n = r.n, cell = { x = r.x, y = r.y }, d = d } end
            end
        end
    end
    if pack then
        local r = pack.row
        local what = (r.rarity == "rare" or r.rarity == "unique") and (r.rarity .. " + " .. (pack.n - 1)) or tostring(pack.n)
        out[#out + 1] = {
            key = "hunt:" .. r.id, kind = "hunt", label = (boss_going and "Pack on the way (" or "Hunt pack (") .. what .. ", " .. math.floor(pack.d) .. " away)",
            entity_id = r.id, cell = pack.cell, repeatable = true,
            score = math.max(ctx.score(260, ctx.priority("clear_nearby"), pack.d), boss_going and 210 * ctx.priority("clear_boss") or 150 * ctx.priority("clear_explore")),
        }
    end
    local need_explore = not boss_going
    if need_explore and pack and not (c.explore_pct > 0 and (st.explored or 0) * 100 < c.explore_pct) then need_explore = false end
    local bstate = M.boss_state()
    if need_explore and (bstate == "dead" or bstate == "none") then
        need_explore = c.explore_pct > 0 and (st.explored or 0) * 100 < c.explore_pct
    end
    if not need_explore then return end
    local fr = st.frontier
    if not st.terrain or ctx.now - (st.terrain_at or 0) > 30000 then
        st.terrain = ctx.area:get_terrain()
        st.terrain_at = ctx.now
    end
    st.floor = M.region(ctx.pos)
    local from = { x = ctx.pos.x, y = ctx.pos.y }
    local toward_boss = st.boss_approach and st.boss and not st.boss.dead
    if toward_boss then
        from = { x = st.boss_approach.x, y = st.boss_approach.y }
        st.floor_open, st.floor_next = false, nil
        st.floor_check = ctx.now
    end
    st.visited = st.visited or {}
    local function explored_ids()
        if not st.tile_rows then st.tile_rows = ctx.area:get_tiles() or {} end
        local ex = ctx.area:get_exploration()
        local list = {}
        for i, t in ipairs(st.tile_rows) do
            local c = t.cell or { x = (t.tx or 0) * 23 + 11, y = (t.ty or 0) * 23 + 11 }
            if st.visited[i] or ctx.tasks.blacklist["explore:" .. i] or (ex and ex.is_explored(c.x, c.y) == true) then list[#list + 1] = i end
        end
        return list
    end
    local function frontier(opts)
        local res = core.nav.find_frontier("minimap", opts)
        if res and res.id and (st.visited[res.id] or ctx.tasks.blacklist["explore:" .. tostring(res.id)]) then
            res = core.nav.find_frontier(explored_ids(), opts)
        end
        return res
    end
    if ctx.now - (st.floor_check or 0) > 1000 then
        st.floor_check = ctx.now
        local here = frontier({ from = from, links = false })
        if here and here.cell and st.floor and M.region(here.cell) ~= st.floor then here = nil end
        st.floor_open = here ~= nil and not ctx.tasks.blacklist["explore:" .. tostring(here.id)]
        st.floor_next = st.floor_open and here or nil
    end
    local reached = false
    if fr and fr.cell and st.floor_open and st.floor and M.region(fr.cell) ~= st.floor then reached = true end
    if fr and fr.cell then
        if Move.dist(ctx.pos, fr.cell) < 10 then reached = true end
        if not reached and ctx.now - (fr.checked or 0) > 1000 then
            fr.checked = ctx.now
            local ex = ctx.area:get_exploration()
            if ex and ex.is_explored(fr.cell.x, fr.cell.y) == true then reached = true end
        end
    end
    if not fr or reached or ctx.tasks.blacklist["explore:" .. tostring(fr.id)] or (not fr.cell and ctx.now - (fr.at or 0) > 1000) then
        local res = st.floor_open and st.floor_next or nil
        if not res then
            res = frontier({ from = from, links = true })
        end
        fr = { from = { x = ctx.pos.x, y = ctx.pos.y }, at = ctx.now }
        if res and res.cell then fr.cell, fr.id = { x = res.cell.x, y = res.cell.y }, res.id end
        st.frontier = fr
    end
    if fr.cell then
        out[#out + 1] = {
            key = "explore:" .. tostring(fr.id), kind = "explore", label = "Explore", cell = fr.cell, tile_id = fr.id,
            repeatable = true,
            score = 100 * ctx.priority("clear_explore"),
        }
    end
end

function M.run(task, ctx)
    if task.kind == "boss" then
        local approach = task.state.approach
        local res, why = Move.to(ctx, approach or task.cell, task.key .. (approach and ":approach" or ""), { near = approach and 6 or 15 })
        if res == "fail" and not approach and tostring(why):find("no_way", 1, true) then
            local c = core.nav.find_walkable_cell(task.cell.x, task.cell.y, 400, { reachable = true })
            if c then
                task.state.approach = { x = c.x, y = c.y }
                st.boss_approach = task.state.approach
                ctx.bot.door_search = true
                return "running", "heading to the closest reachable spot near the boss"
            end
        end
        if res == "moving" then return "running", approach and "walking towards the boss area" or "walking to the boss" end
        local best, bd = nil, 45
        for _, e in ipairs(core.object_manager.get_entities({ max_distance = 45 }) or {}) do
            local kind = e:get_kind()
            if kind ~= "monster" and kind ~= "item" and kind ~= "chest" and kind ~= "player" and kind ~= "npc" and e:is_targetable() ~= false then
                local okI, it = pcall(e.get_interaction, e)
                local path = tostring(e:get_path() or "")
                local doorish = path:find("Door", 1, true) or path:find("Gate", 1, true) or path:find("Entrance", 1, true) or path:find("Arena", 1, true)
                local opener = kind == "transition" or (doorish and okI and it and it.enabled == true)
                local p = e:get_position()
                if path:find("ForceField", 1, true) then opener = false end
                if opener and p then
                    local d = Move.dist(p, task.cell)
                    if d < bd then best, bd = e, d end
                end
            end
        end
        if best then
            ctx.act.interact(ctx, best, "boss_entry:" .. tostring(best:get_id()), { retry_ms = 1500 })
            return "running", "opening the way to the boss (" .. tostring(best:get_path()) .. ")"
        end
        if res == "arrived" then
            if approach then
                task.state.approach = nil
                return "fail", "boss area still closed (no_way)"
            end
            return "running", "waiting for the boss"
        end
        return "fail", why
    end
    if task.kind == "hunt" then
        local e = core.object_manager.get_entity(task.entity_id)
        local m = st.mobs and st.mobs[task.entity_id]
        if e and e:is_alive() == false then
            if st.mobs then st.mobs[task.entity_id] = nil end
            return "done", "killed"
        end
        local p = (e and e:get_position()) or task.cell
        local reach = ctx.pilot.reach()
        local res, why = Move.to(ctx, p, task.key, { near = math.max(4, reach * 0.6) })
        if res == "fail" then
            if st.mobs then
                for _, o in pairs(st.mobs) do
                    if (o.x - p.x) ^ 2 + (o.y - p.y) ^ 2 <= 900 then o.bad = true end
                end
            end
            return "fail", why
        end
        if res == "moving" then return "running", "walking to the pack" end
        if ctx.pilot.target_id() ~= nil then return "running", "fighting the pack" end
        if e and e:cannot_be_damaged() == true then
            if m then m.immune = true end
            return "done", "cannot be damaged"
        end
        if not e or e:is_targetable() ~= true then
            if m then m.ghost_since = m.ghost_since or (ctx.now - 2500) end
            return "done", "nothing to fight here"
        end
        task.state.idle_since = task.state.idle_since or ctx.now
        if ctx.now - task.state.idle_since > 1500 then
            local r2, w2 = Move.to(ctx, p, task.key .. ":close", { near = 3 })
            if r2 == "fail" then return "fail", w2 end
            if r2 == "arrived" then
                if m then m.bad = true end
                return "done", "could not engage"
            end
            return "running", "moving closer"
        end
        return "running", "waiting for a target"
    end
    if task.kind == "explore" or task.kind == "goto" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = 8 })
        if res == "arrived" then
            if task.tile_id then
                st.visited = st.visited or {}
                st.visited[task.tile_id] = true
                st.frontier = nil
            end
            return "done"
        end
        if res == "fail" then return "fail", why end
        return "running", Move.status
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e or e:is_alive() == false then
        if st.rares[task.entity_id] then st.rares[task.entity_id].alive = false end
        return "done", "killed"
    end
    if ctx.bot.is_ignored(task.entity_id) then return "fail", "ignored" end
    local p = e:get_position()
    if not p then return "fail", "lost" end
    local d = Move.dist(ctx.pos, p)
    local reach = ctx.pilot.reach()
    local fighting = ctx.pilot.target_id() ~= nil
    local okT, targetable = pcall(e.is_targetable, e)
    local dormant = okT and targetable == false
    local bossish = e:get_rarity() == "unique" or (st.rares[task.entity_id] and st.rares[task.entity_id].boss)
    if fighting and not dormant then
        task.state.idle_since = nil
        task.state.wander = nil
    end
    if not fighting or dormant then task.state.idle_since = task.state.idle_since or ctx.now end
    local waking = bossish and (dormant or (task.state.idle_since and ctx.now - task.state.idle_since > 1200 and d <= reach))
    if waking or task.state.wander then
        local center = p
        local s = st.boss and st.boss.spots and st.boss.spots[1]
        if s and Move.dist(s, p) < 80 then center = { x = s.x, y = s.y } end
        local r = ctx.cfg.clearing.wake_radius or 30
        local w = task.state.wander
        if not w or w.done or ctx.now - w.at > 6000 then
            for _ = 1, 8 do
                local a = math.random() * math.pi * 2
                local rr = r * (0.35 + math.random() * 0.65)
                local c = core.nav.find_walkable_cell(center.x + math.cos(a) * rr, center.y + math.sin(a) * rr, 8, { reachable = true })
                if c and Move.dist(c, ctx.pos) > r * 0.4 then
                    w = { x = c.x, y = c.y, at = ctx.now }
                    break
                end
            end
            task.state.wander = w
        end
        if w and not w.done then
            local res = Move.to(ctx, w, task.key .. ":wake" .. tostring(w.at), { near = 4, urgent = true })
            if res == "arrived" or res == "fail" then w.done = true end
        end
        if not dormant and fighting then task.state.wander = nil end
        return "running", "walking around the " .. tostring(e:get_name() or "boss") .. " area to wake it"
    end
    if d > reach * 0.8 or (not fighting and d > reach * 0.4) then
        local res, why = Move.to(ctx, p, task.key, { near = math.max(4, reach * 0.4) })
        if res == "fail" then return "fail", why end
        return "running", "closing in"
    end
    if fighting then return "running", "fighting" end
    if ctx.now - task.state.idle_since > 1200 then
        local res, why = Move.to(ctx, p, task.key .. ":close", { near = 3 })
        if res == "fail" then return "fail", why end
        return "running", "no line of sight, moving closer"
    end
    return "running", "waiting for a target"
end

return M
