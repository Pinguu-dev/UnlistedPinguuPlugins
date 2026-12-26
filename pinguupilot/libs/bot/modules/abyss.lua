local Move = require("bot.move")

local M = {
    id = "abyss",
    name = "Abyss",
    icon = "mountain",
    scope = "map",
    text = "Runs the Abyss pits, opens Abyssal Troves and can enter the Abyssal Depths and the Abyss boss areas.",
    defaults = {
        enabled = true, troves = true, trove_rarity = "Magic", explore = false, enter_depths = false,
        enter_lightless_void = false, enter_dark_domain = false, full_explore = false, zone_chests = true, zone_chest_rarity = "Magic",
    },
    priorities = {
        { key = "abyss", label = "Abyss Pits", default = 1.4 },
        { key = "abyss_chest", label = "Abyss Chest", default = 1.0 },
        { key = "abyss_depths", label = "Abyss Depths", default = 1.0 },
        { key = "abyss_boss", label = "Abyss Boss", default = 1.0 },
        { key = "abyss_explore", label = "Abyss Exploration", default = 0.5 },
    },
}

local PIT_PATH = "Metadata/MiscellaneousObjects/Abyss/AbyssFinalNodeBase"
local TRANSITION_PATH = "Metadata/MiscellaneousObjects/Abyss/AbyssSubAreaTransition"
local FINAL_CHEST_PATH = "Metadata/Chests/Abyss/AbyssDepthsFinal"
local MONSTER_PREFIX = "Metadata/Monsters/LeagueAbyss"
local BOSS_TRIGGER_PATH = "Metadata/Monsters/LeagueAbyss/BossLichSpire"
local BOSS_DOOR_PATH = "Metadata/Terrain/Gallows/Leagues/Abyss/AbyssalCity/Objects/ArenaEntranceDoor"
local BOSS_AO = { "Metadata/Monsters/LeagueAbyss/Lightless/ConsumeBoss/ConsumeBoss.ao", "Metadata/Monsters/LeagueAbyss/Blackblood/DoomBoss/DoomBoss.ao" }
local DEPTHS_IDS = { Abyss_Depths1 = true, Abyss_Depths2 = true, Abyss_Depths3 = true }
local BOSS_IDS = { Abyss_Boss1 = true, Abyss_Boss2 = true }
local STATE_ACTIVE, STATE_SPAWNING = 1, 2
local SPIRE_DESTROYED = 2
local PIT_REACHED = 50
local PIT_RANGE = 200
local PIT_PATROL_RADIUS = 100
local PIT_PATROL_TIMEOUT = 10000
local CHEST_WAIT_TIMEOUT_MS = 7500
local TRANSITION_REACHED = 30
local FINAL_CHEST_LOOT_CAP_MS = 5000
local EXIT_GRACE_MS = 1000
local COMPLETED_TTL_S = 3600
local RARITY = { "Normal", "Magic", "Rare", "Unique" }
local RANK = { normal = 1, magic = 2, rare = 3, unique = 4, Normal = 1, Magic = 2, Rare = 3, Unique = 4 }

local completed = {}
local pending = nil
local st = nil

local function fresh()
    return { ignored_pits = {}, chest_wait = {}, reach = {}, zone = { last_action = nil } }
end
st = fresh()

local function states(e)
    local ok, s = pcall(e.get_state_machine, e)
    if ok and type(s) == "table" then return s end
    return {}
end

local function path_of(e)
    local ok, p = pcall(e.get_path, e)
    return ok and tostring(p or "") or ""
end

local function pit_state(e)
    local ok, t = pcall(e.get_transitionable, e)
    if ok and type(t) == "table" then return t.state end
    return nil
end

local function zone_of(area)
    local id = area and area:get_id()
    if DEPTHS_IDS[id] then return "depths" end
    if BOSS_IDS[id] then return "boss" end
    return nil
end

local function transition_key(ctx, e)
    local p = e:get_position() or { x = 0, y = 0 }
    return tostring(ctx.area:get_id()) .. ":" .. tostring(e:get_id()) .. ":" .. math.floor(p.x / 10) .. ":" .. math.floor(p.y / 10)
end

local function allow_entry(mc, dest)
    if mc.enter_depths and DEPTHS_IDS[dest] then return true end
    if mc.enter_lightless_void and dest == "Abyss_Boss1" then return true end
    if mc.enter_dark_domain and dest == "Abyss_Boss2" then return true end
    return false
end

local function area_name(id)
    local ok, row = pcall(core.data.get, "WorldAreas:" .. tostring(id))
    if ok and type(row) == "table" and row.Name then return tostring(row.Name) end
    return tostring(id)
end

local function transitions()
    return core.object_manager.get_entities({ path_prefix = TRANSITION_PATH }) or {}
end

local function portal_spawned(pit_pos)
    for _, t in ipairs(transitions()) do
        local p = t:get_position()
        if p and Move.dist(p, pit_pos) < 10 then return true end
    end
    return false
end

local function pit_active(e)
    local s = pit_state(e)
    return s == STATE_ACTIVE or s == STATE_SPAWNING
end

local function is_abyss_chest(path)
    return path:find("/Chests/", 1, true) ~= nil and path:lower():find("abyss", 1, true) ~= nil
end

local function is_final_chest(path)
    return path:sub(1, #FINAL_CHEST_PATH) == FINAL_CHEST_PATH
end

local function is_locked(e, path)
    if not is_final_chest(path) then return false end
    local u = states(e).unlocked
    if u ~= nil then return u == 0 end
    return false
end

local function attackable(e)
    local okA, alive = pcall(e.is_alive, e)
    if not okA or not alive then return false end
    if e:is_targetable() ~= true then return false end
    local okD, immune = pcall(e.cannot_be_damaged, e)
    return not (okD and immune == true)
end

local function objective_open()
    local ok, list = pcall(core.league.get_objectives, { which = "all" })
    if not ok or type(list) ~= "table" then return false end
    for _, o in ipairs(list) do
        if o.id == "Abyss" and o.available and not o.completed then return true end
    end
    return false
end

local function frontier(ctx)
    local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
    if ok and type(f) == "table" and f.cell then return f end
    return nil
end

function M.on_area(area)
    st = fresh()
    local now_s = os.time()
    for k, at in pairs(completed) do
        if now_s - at > COMPLETED_TTL_S then completed[k] = nil end
    end
    if zone_of(area) and pending then
        completed[pending] = now_s
        pending = nil
    end
end

local function add(out, t)
    t.cell = t.cell and { x = t.cell.x, y = t.cell.y }
    out[#out + 1] = t
end

local function propose_pits(ctx, out)
    local any = false
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = PIT_PATH }) or {}) do
        local id, p = e:get_id(), e:get_position()
        if id and p and not st.ignored_pits[id] then
            local s = pit_state(e)
            if s == STATE_ACTIVE or (s == STATE_SPAWNING and not portal_spawned(p)) then
                local c = st.reach[id]
                if not c or ctx.now - c.at > 2000 then
                    local okR, r = pcall(core.nav.is_reachable, { x = p.x, y = p.y }, 15)
                    c = { at = ctx.now, ok = okR and r == true }
                    st.reach[id] = c
                end
                if c.ok then
                    any = true
                    add(out, {
                        key = "abyss_pit:" .. id, kind = "abyss_pit", label = "Abyss pit", entity_id = id, cell = p,
                        score = ctx.score(100, ctx.priority("abyss"), Move.dist(ctx.pos, p)),
                    })
                end
            end
        end
    end
    return any
end

local function propose_chests(ctx, out, mc, zone)
    for _, e in ipairs(core.object_manager.get_entities({ kind = "chest", path_contains = "Abyss" }) or {}) do
        local path = path_of(e)
        local id, p = e:get_id(), e:get_position()
        if id and p and is_abyss_chest(path) and e:is_opened() ~= true then
            local final = is_final_chest(path)
            local want, min
            if zone then
                want, min = mc.zone_chests, RANK[mc.zone_chest_rarity] or 2
            else
                want, min = mc.troves, RANK[mc.trove_rarity] or 2
            end
            local rank = RANK[e:get_rarity() or "normal"] or 1
            if (final or (want and min <= rank)) and not is_locked(e, path) then
                if e:is_targetable() == true then
                    add(out, {
                        key = "abyss_chest:" .. id, kind = "abyss_chest", label = final and "Abyss final chest" or "Abyssal Trove",
                        entity_id = id, cell = p, collect = true, score = ctx.score(120, ctx.priority("abyss_chest"), Move.dist(ctx.pos, p)),
                    })
                elseif not zone then
                    st.chest_wait[id] = st.chest_wait[id] or ctx.now
                    if ctx.now - st.chest_wait[id] <= CHEST_WAIT_TIMEOUT_MS then
                        add(out, {
                            key = "abyss_chest_wait:" .. id, kind = "abyss_chest_wait", label = "Waiting for Abyss chest", entity_id = id,
                            cell = p, repeatable = true, score = ctx.score(120, ctx.priority("abyss_chest"), Move.dist(ctx.pos, p)),
                        })
                    end
                end
            end
        end
    end
end

local function propose_transitions(ctx, out, mc)
    for _, e in ipairs(transitions()) do
        local id, p = e:get_id(), e:get_position()
        local okD, dest = pcall(e.get_target_area, e)
        if id and p and okD and dest and allow_entry(mc, dest) then
            local key = transition_key(ctx, e)
            if not completed[key] then
                add(out, {
                    key = "abyss_enter:" .. id, kind = "abyss_enter", label = "Entering " .. area_name(dest), entity_id = id, cell = p,
                    data = { gate = key }, interrupt = Move.dist(ctx.pos, p) <= PIT_RANGE,
                    score = ctx.score(150, ctx.priority("abyss_depths"), Move.dist(ctx.pos, p)),
                })
            end
        end
    end
end

local function update_zone(ctx, zone)
    local z = st.zone
    if zone == "depths" and not z.furthest then
        local from = nil
        local t = (core.object_manager.get_entities({ kind = "transition" }) or {})[1]
        if t then from = t:get_position() end
        z.entry = z.entry or { x = ctx.pos.x, y = ctx.pos.y }
        from = from or z.entry
        local ok, tiles = pcall(ctx.area.get_tiles, ctx.area)
        if ok and type(tiles) == "table" and #tiles > 0 then
            local best, bd = nil, 0
            for _, tile in ipairs(tiles) do
                if tile.walkable and tile.cell then
                    local d = Move.dist(from, tile)
                    if d > bd then best, bd = tile, d end
                end
            end
            if best then
                z.furthest = { x = best.cell.x, y = best.cell.y }
                core.log("Bot: abyss depths furthest tile at " .. z.furthest.x .. ", " .. z.furthest.y)
            end
        end
    end
    if zone == "boss" and not z.boss_found then
        for _, ao in ipairs(BOSS_AO) do
            if #(core.object_manager.get_entities({ kind = "monster", ao_path = ao }) or {}) > 0 then
                z.boss_found = true
                core.log("Bot: found the abyss boss")
            end
        end
    end
    if zone == "depths" then
        local finals = core.object_manager.get_entities({ kind = "chest", path_prefix = FINAL_CHEST_PATH }) or {}
        if #finals > 0 and not z.final_found then
            z.final_found = true
            core.log("Bot: found the abyss final chests")
        end
        if z.final_found and not z.final_open_at then
            local all = true
            for _, c in ipairs(finals) do
                if c:is_opened() ~= true then all = false end
            end
            if all then
                z.final_open_at = ctx.now
                z.final_pos = finals[1] and finals[1]:get_position() or { x = ctx.pos.x, y = ctx.pos.y }
                core.log("Bot: all abyss final chests opened")
            end
        end
    end
end

local function explored(ctx, cell)
    local ok, ex = pcall(ctx.area.get_exploration, ctx.area)
    if not ok or type(ex) ~= "table" or not ex.is_explored then return false end
    local okE, v = pcall(ex.is_explored, cell.x, cell.y)
    return okE and v == true
end

local function propose_zone(ctx, out, mc, zone)
    local z = st.zone
    update_zone(ctx, zone)
    if zone == "boss" and not z.boss_killed then
        for _, ao in ipairs(BOSS_AO) do
            for _, b in ipairs(core.object_manager.get_entities({ kind = "monster", ao_path = ao }) or {}) do
                local okA, alive = pcall(b.is_alive, b)
                local id, p = b:get_id(), b:get_position()
                if okA and alive and id and p then
                    local fight = attackable(b)
                    add(out, {
                        key = (fight and "abyss_boss:" or "abyss_boss_move:") .. id, kind = fight and "fight" or "abyss_move",
                        label = fight and "Kill Abyss boss" or "Moving to Abyss boss", entity_id = id, cell = p, collect = true,
                        data = { near = 10 }, score = ctx.score(200, ctx.priority("abyss_boss"), Move.dist(ctx.pos, p)),
                    })
                end
            end
        end
        for _, spire in ipairs(core.object_manager.get_entities({ path_prefix = BOSS_TRIGGER_PATH }) or {}) do
            if states(spire).animstate == SPIRE_DESTROYED then
                z.boss_killed = true
                z.boss_killed_at = ctx.now
                core.log("Bot: abyss boss spire destroyed, boss killed")
                break
            end
            local id, p = spire:get_id(), spire:get_position()
            if id and p and Move.dist(ctx.pos, p) > 150 then
                add(out, {
                    key = "abyss_arena:" .. id, kind = "abyss_move", label = "Moving to Abyss boss arena", cell = p, collect = true,
                    data = { near = 60 }, repeatable = true, score = ctx.score(180, ctx.priority("abyss_boss"), Move.dist(ctx.pos, p)),
                })
            end
        end
        if not z.boss_found and not z.boss_killed then
            for _, d in ipairs(core.object_manager.get_entities({ path_prefix = BOSS_DOOR_PATH }) or {}) do
                local id, p = d:get_id(), d:get_position()
                local okC, closest = pcall(d.get_closest_distance, d)
                local okT, tr = pcall(d.get_transitionable, d)
                local closed = okT and type(tr) == "table" and tr.open == false
                if id and p and closed and (not okC or not closest or closest > 50) then
                    add(out, {
                        key = "abyss_door:" .. id, kind = "abyss_move", label = "Moving to Abyss boss door", cell = p, collect = true,
                        data = { near = 10 }, score = ctx.score(170, ctx.priority("abyss_boss"), Move.dist(ctx.pos, p)),
                    })
                end
            end
        end
    end
    local rares = false
    for _, r in ipairs(require("snapshot").threats({ range = 150, min_rarity = "rare", limit = 20 }) or {}) do
        if r.id and (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id) then
            rares = true
            add(out, {
                key = "abyss_rare:" .. r.id, kind = "fight", label = "Kill Abyss rare/unique", entity_id = r.id, cell = { x = r.x, y = r.y },
                collect = true, score = ctx.score(160, 1, r.distance or 0),
            })
        end
    end
    if not rares then
        for _, c in ipairs(core.object_manager.get_entities({ kind = "chest", path_prefix = FINAL_CHEST_PATH }) or {}) do
            local id, p = c:get_id(), c:get_position()
            if id and p and c:is_opened() ~= true and is_locked(c, path_of(c)) and Move.dist(ctx.pos, p) > 30 then
                add(out, {
                    key = "abyss_locked:" .. id, kind = "abyss_move", label = "Moving to locked Abyss chest", cell = p, collect = true,
                    data = { near = 30 }, repeatable = true, score = ctx.score(120, ctx.priority("abyss_chest"), Move.dist(ctx.pos, p)),
                })
            end
        end
    end
    if zone == "depths" and not z.final_found and z.furthest and not explored(ctx, z.furthest) then
        add(out, {
            key = "abyss_final_search", kind = "abyss_move", label = "Moving to Abyss final chests", cell = z.furthest, collect = true,
            data = { near = 20 }, score = ctx.score(110, ctx.priority("abyss_chest"), Move.dist(ctx.pos, z.furthest)),
        })
    end
    if #out > 0 then
        z.last_action = ctx.now
        return
    end
    local explore = (zone == "depths" and not z.final_found) or mc.full_explore or (zone == "boss" and not z.boss_killed)
    if explore then
        local f = frontier(ctx)
        if f then
            z.last_action = ctx.now
            add(out, {
                key = "abyss_explore:" .. tostring(f.id), kind = "abyss_move", label = "Exploring Abyss", cell = f.cell, collect = true,
                data = { near = 10 }, repeatable = true, score = 40,
            })
            return
        end
    end
    if z.final_open_at and ctx.now - z.final_open_at < FINAL_CHEST_LOOT_CAP_MS then
        local okI, items = pcall(core.object_manager.count_entities, { kind = "item", max_distance = 60 })
        if not okI or (tonumber(items) or 0) == 0 then
            add(out, {
                key = "abyss_wait_loot", kind = "abyss_wait", label = "Waiting for final chest loot", cell = z.final_pos or ctx.pos,
                collect = true, repeatable = true, score = 30,
            })
            return
        end
    end
    local wait = (zone == "boss" and not z.boss_killed) or (zone == "depths" and not z.final_open_at)
    z.last_action = z.last_action or ctx.now
    if wait and ctx.now - z.last_action < EXIT_GRACE_MS then
        add(out, { key = "abyss_idle", kind = "abyss_wait", label = "Idling before exit", cell = { x = ctx.pos.x, y = ctx.pos.y }, collect = true, repeatable = true, score = 20 })
        return
    end
    add(out, { key = "abyss_exit", kind = "abyss_exit", label = "Leaving the Abyss zone", cell = { x = ctx.pos.x, y = ctx.pos.y }, collect = true, repeatable = true, score = 20 })
end

function M.propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    local zone = zone_of(ctx.area)
    local pits = false
    if not zone then pits = propose_pits(ctx, out) end
    propose_chests(ctx, out, mc, zone)
    if not zone then propose_transitions(ctx, out, mc) end
    if zone then
        propose_zone(ctx, out, mc, zone)
        return
    end
    if mc.explore and not pits then
        st.obj_at = st.obj_at or -math.huge
        if ctx.now - st.obj_at > 2000 then
            st.obj_at = ctx.now
            st.obj_open = objective_open()
        end
        if st.obj_open then
            local f = frontier(ctx)
            if f then
                add(out, {
                    key = "abyss_search:" .. tostring(f.id), kind = "abyss_move", label = "Exploring for Abyss", cell = f.cell,
                    data = { near = 23 }, repeatable = true, score = ctx.score(100, ctx.priority("abyss_explore"), Move.dist(ctx.pos, f.cell)),
                })
            end
        end
    end
end

local function patrol_point(s, center, ctx)
    s.patrol_i = s.patrol_i or 0
    for _ = 1, 8 do
        local a = (s.patrol_i % 8) * math.pi / 4
        local x, y = center.x + math.cos(a) * PIT_PATROL_RADIUS, center.y + math.sin(a) * PIT_PATROL_RADIUS
        local okW, c = pcall(core.nav.find_walkable_cell, x, y, 30, { reachable = true })
        if okW and type(c) == "table" and c.x then return { x = c.x, y = c.y } end
        s.patrol_i = s.patrol_i + 1
    end
    return nil
end

local function run_pit(task, ctx)
    local s = task.state
    local pit = core.object_manager.get_entity(task.entity_id)
    local center = pit and pit:get_position()
    if not pit or not center or not pit_active(pit) then return "done", "pit closed" end
    if not s.reached then
        if Move.dist(ctx.pos, center) > PIT_REACHED then
            local res, why = Move.to(ctx, center, task.key, { near = PIT_REACHED - 2 })
            if res == "fail" then return "fail", why end
            return "running", "moving to the Abyss"
        end
        s.reached = true
        s.last_action = ctx.now
    end
    local best = nil
    for _, r in ipairs(require("snapshot").threats({ range = PIT_RANGE + Move.dist(ctx.pos, center), limit = 40 }) or {}) do
        if r.id and r.entity and (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id)
            and Move.dist(r, center) < PIT_RANGE and path_of(r.entity):sub(1, #MONSTER_PREFIX) == MONSTER_PREFIX then
            if not best or (r.distance or 0) < (best.distance or 0) then best = r end
        end
    end
    if best then
        s.last_action = ctx.now
        local reach = ctx.pilot.reach() * 0.7
        if (best.distance or 0) > reach then
            local res, why = Move.to(ctx, { x = best.x, y = best.y }, task.key .. ":mob:" .. best.id, { near = reach })
            if res == "fail" then return "running", "abyss monster out of reach: " .. tostring(why) end
        else
            Move.circle(ctx, { x = best.x, y = best.y }, reach)
        end
        return "running", "killing Abyss monsters"
    end
    if #transitions() == 0 then
        if ctx.now - (s.last_action or ctx.now) >= PIT_PATROL_TIMEOUT then
            st.ignored_pits[task.entity_id] = true
            core.log("Bot: ignoring abyss pit " .. tostring(task.entity_id) .. " (timeout)")
            return "done", "pit timed out"
        end
        local target = s.patrol_target
        if not target or Move.dist(ctx.pos, target) <= 6 then
            if target then s.patrol_i = (s.patrol_i or 0) + 1 end
            target = patrol_point(s, center, ctx)
            s.patrol_target = target
        end
        if not target then return "running", "waiting at the Abyss" end
        local res = Move.to(ctx, target, task.key .. ":patrol:" .. tostring(s.patrol_i), { near = 5 })
        if res == "fail" then
            s.patrol_i = (s.patrol_i or 0) + 1
            s.patrol_target = nil
        end
        return "running", "patrolling around the Abyss"
    end
    return "done", "no objectives"
end

local function run_exit(task, ctx)
    local portal = ctx.act.own_portal(ctx.me, 60)
    if portal then
        local res, why = ctx.act.interact(ctx, portal, "abyss_exit_portal")
        if res == "fail" then return "running", "portal: " .. tostring(why) end
        return "running", "taking the portal (" .. tostring(res) .. ")"
    end
    ctx.act.open_portal(ctx.now, ctx.cfg.movement and ctx.cfg.movement.portal_key)
    return "running", "opening a portal"
end

function M.run(task, ctx)
    local k = task.kind
    if k == "abyss_pit" then return run_pit(task, ctx) end
    if k == "abyss_exit" then return run_exit(task, ctx) end
    if k == "abyss_wait" then return "running", "waiting" end
    if k == "abyss_move" then
        local near = task.data and task.data.near or 10
        local res, why = Move.to(ctx, task.cell, task.key, { near = near })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "reached" end
        return "running", "moving"
    end
    local e = core.object_manager.get_entity(task.entity_id)
    if not e then return "done", "gone" end
    local p = e:get_position()
    if not p then return "done", "gone" end
    if k == "fight" then
        if not attackable(e) then return "done", "dead" end
        local reach = ctx.pilot.reach() * 0.7
        if Move.dist(ctx.pos, p) > reach then
            local res, why = Move.to(ctx, p, task.key, { near = reach })
            if res == "fail" then return "fail", why end
            return "running", "closing in"
        end
        Move.circle(ctx, p, reach)
        return "running", "fighting"
    end
    if k == "abyss_chest_wait" then
        if e:is_targetable() == true or e:is_opened() == true then return "done", "chest ready" end
        local started = st.chest_wait[task.entity_id] or ctx.now
        if ctx.now - started > CHEST_WAIT_TIMEOUT_MS then return "done", "chest stayed closed" end
        local res, why = Move.to(ctx, p, task.key, { near = 15 })
        if res == "fail" then return "fail", why end
        return "running", "waiting for the chest"
    end
    if k == "abyss_chest" then
        if e:is_opened() == true then return "done", "opened" end
        local res, why = ctx.act.interact(ctx, e, task.key)
        if res == "fail" then return "fail", why end
        if res == "sent" then
            task.state.sends = (task.state.sends or 0) + 1
            if task.state.sends > 6 then return "fail", "chest does not open" end
        end
        return "running", "opening (" .. tostring(res) .. ")"
    end
    if k == "abyss_enter" then
        pending = task.data and task.data.gate
        if Move.dist(ctx.pos, p) > TRANSITION_REACHED then
            local res, why = Move.to(ctx, p, task.key .. ":approach", { near = TRANSITION_REACHED - 2 })
            if res == "fail" then return "fail", why end
            return "running", "moving to the transition"
        end
        local res, why = ctx.act.interact(ctx, e, task.key)
        if res == "fail" then return "fail", why end
        if res == "sent" then
            task.state.sends = (task.state.sends or 0) + 1
            if task.state.sends > 8 then
                if pending then completed[pending] = os.time() end
                pending = nil
                return "fail", "transition does not react"
            end
        end
        return "running", "entering (" .. tostring(res) .. ")"
    end
    return "done"
end

function M.settings(mc, W)
    W.toggle(mc, "troves", "Open Abyssal Troves")
    core.ui.kit.reveal("abyss_troves", mc.troves == true, function() W.choice(mc, "trove_rarity", "Troves from", RARITY) end)
    W.toggle(mc, "explore", "Search the map for them", "Until the Abyss objective is done")
    W.toggle(mc, "enter_depths", "Go into the Abyssal Depths")
    W.toggle(mc, "enter_dark_domain", "Fight in the Dark Domain", "Boss")
    W.toggle(mc, "enter_lightless_void", "Fight in the Lightless Void", "Boss")
    W.toggle(mc, "full_explore", "Explore those areas completely")
    W.toggle(mc, "zone_chests", "Open normal chests there")
    core.ui.kit.reveal("abyss_chests", mc.zone_chests == true, function()
        W.choice(mc, "zone_chest_rarity", "Chests from", RARITY)
    end)
end

return M
