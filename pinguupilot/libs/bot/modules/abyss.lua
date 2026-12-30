local Move = require("bot.move")
local Store = require("bot.store")
local Act = require("bot.act")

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
local PIT_CLEAR_RANGE = 120
local PIT_NEAR = 30
local PIT_OPEN_MS = 15000
local PATROL_RINGS = { 50, 100 }
local PATROL_POINTS = 8
local PIT_PATROL_TIMEOUT = 35000
local PIT_REST_MS = 30000
local PIT_RESTS = 2
local PIT_UNREAD_RANGE = 100
local MOB_REST_MS = 10000
local NO_DAMAGE_MS = 4000
local WAVE_GAP_MS = 1000
local REACH_KEEP_MS = 20000
local SEARCH_NEAR = 23
local SEARCH_KEEP_MS = 45000
local SEARCH_EVERY_MS = 1500
local PENDING_MS = 5000
local BOSS_TIME_MS = 120000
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
    return { searched = {}, search_at = -math.huge, rests = {}, rest_till = {}, pits = {}, chest_wait = {}, reach = {}, zone = { last_action = nil } }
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

local function farming()
    return Store.module("device").strategy == "Abyss Farmer" and Store.cfg().strategy ~= "Story"
end

local function rest_pit(id, now, why)
    local n = (st.rests[id] or 0) + 1
    st.rests[id] = n
    st.rest_till[id] = n > PIT_RESTS and math.huge or now + PIT_REST_MS
    core.log("Bot: abyss pit " .. tostring(id) .. " does not close (" .. why .. "), " .. (n > PIT_RESTS and "leaving it" or "coming back later"))
end

local function summary(ctx)
    local map = ctx.bot.map
    if not map then return nil end
    if not map.abyss then map.abyss = { total = 0, closed = 0, given_up = 0, troves = 0, left = 0, wave = 0 } end
    return map.abyss
end

local function note_pit(ctx, id, p, s)
    local known = st.pits[id]
    if not known then
        known = {}
        st.pits[id] = known
    end
    known.x, known.y = p.x, p.y
    if s ~= nil and s ~= known.state then
        core.log(string.format("Bot: abyss pit %s at %d,%d: state %s -> %s", tostring(id), p.x, p.y, tostring(known.state), tostring(s)))
        known.state = s
    end
    local a = summary(ctx)
    if not a then return end
    a.total, a.closed, a.given_up = 0, 0, 0
    for pit_id, pit in pairs(st.pits) do
        a.total += 1
        if pit.state and pit.state ~= STATE_ACTIVE and pit.state ~= STATE_SPAWNING and pit.state ~= 0 then
            a.closed += 1
        elseif st.rest_till[pit_id] == math.huge then
            a.given_up += 1
        end
    end
end

local function objective_open()
    local ok, list = pcall(core.league.get_objectives, { which = "all" })
    if not ok or type(list) ~= "table" then return false end
    for _, o in ipairs(list) do
        if o.id == "Abyss" and o.available and not o.completed then return true end
    end
    return false
end

local function searched(ctx, cell)
    if ctx.tasks.blacklist["abyss_search:" .. cell.x .. "," .. cell.y] then return true end
    for _, p in ipairs(st.searched) do
        if Move.dist(p, cell) < SEARCH_NEAR then return true end
    end
    return false
end

local function frontier(ctx)
    local held = st.search
    if held and ctx.now - held.at < SEARCH_KEEP_MS and not searched(ctx, held) then return held end
    st.search = nil
    if ctx.now - st.search_at < SEARCH_EVERY_MS then return nil end
    st.search_at = ctx.now
    local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
    if ok and type(f) == "table" and f.cell and not searched(ctx, f.cell) then
        st.search = { x = f.cell.x, y = f.cell.y, at = ctx.now }
        st.search_at = -math.huge
    end
    return st.search
end

local function map_explored_by_clear(ctx)
    local clear = ctx.bot.by_id and ctx.bot.by_id.clear
    return clear ~= nil and ctx.bot.enabled(clear) and clear.exploring(ctx)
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

local function pit_reachable(ctx, id, p)
    local c = st.reach[id]
    if not c then
        c = { at = -math.huge, yes_at = -math.huge }
        st.reach[id] = c
    end
    if ctx.now - c.at > 2000 then
        c.at = ctx.now
        local okR, r = pcall(core.nav.is_reachable, { x = p.x, y = p.y }, 15)
        if okR and r == true then c.yes_at = ctx.now end
    end
    return ctx.now - c.yes_at < REACH_KEEP_MS
end

local function propose_pits(ctx, out)
    local any = false
    local farm = farming()
    for _, e in ipairs(core.object_manager.get_entities({ path_prefix = PIT_PATH, sleeping = true }) or {}) do
        local id, p = e:get_id(), Act.position(e)
        local s = id and p and pit_state(e)
        if id and p then note_pit(ctx, id, p, s) end
    end
    for id, p in pairs(st.pits) do
        if (st.rest_till[id] or 0) <= ctx.now then
            local s = p.state
            local unread = s == nil and Move.dist(ctx.pos, p) > PIT_UNREAD_RANGE
            if unread or s == STATE_ACTIVE or (s == STATE_SPAWNING and not portal_spawned(p)) then
                if pit_reachable(ctx, id, p) then
                    any = true
                    add(out, {
                        key = "abyss_pit:" .. id, kind = "abyss_pit", label = "Abyss pit", entity_id = id, cell = p,
                        data = { x = p.x, y = p.y }, repeatable = true, collect = farm,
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

function M.before_boss(ctx)
    if not farming() or ctx.now - (st.pending_at or -math.huge) > PENDING_MS then return false end
    local minutes, map = ctx.bot.time_limit(), ctx.bot.map
    return minutes <= 0 or map == nil or ctx.now - map.started < minutes * 60000 - BOSS_TIME_MS
end

local function propose(ctx, out)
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
    if (mc.explore or farming()) and not pits then
        st.obj_at = st.obj_at or -math.huge
        if ctx.now - st.obj_at > 2000 then
            st.obj_at = ctx.now
            st.obj_open = objective_open()
        end
        if st.obj_open and map_explored_by_clear(ctx) then
            st.search, st.pending_at = nil, ctx.now
        elseif st.obj_open then
            local f = frontier(ctx)
            if f then
                add(out, {
                    key = "abyss_search:" .. f.x .. "," .. f.y, kind = "abyss_move", label = "Exploring for Abyss", cell = f, collect = farming(),
                    data = { near = SEARCH_NEAR, search = true }, repeatable = true, score = ctx.score(100, ctx.priority("abyss_explore"), Move.dist(ctx.pos, f)),
                })
            end
        end
    end
end

local function count_wave(ctx, s, left)
    local a = summary(ctx)
    if not a then return end
    if left > 0 and (s.wave or 0) == 0 or left > 0 and s.empty_at and ctx.now - s.empty_at > WAVE_GAP_MS then s.wave = (s.wave or 0) + 1 end
    if left > 0 then s.empty_at = nil else s.empty_at = s.empty_at or ctx.now end
    a.left, a.wave, a.at = left, s.wave or 0, ctx.now
end

function M.propose(ctx, out)
    local first = #out + 1
    propose(ctx, out)
    for i = first, #out do
        if not ctx.tasks.blacklist[out[i].key] and not ctx.tasks.done[out[i].key] then
            st.pending_at = ctx.now
            break
        end
    end
    if farming() and not zone_of(ctx.area) then
        local a = summary(ctx)
        if a then a.goal, a.boss_waits = true, M.before_boss(ctx) end
    end
end

local function patrol_point(s, center)
    s.patrol_i = s.patrol_i or 0
    while s.patrol_i < #PATROL_RINGS * PATROL_POINTS do
        local radius = PATROL_RINGS[math.floor(s.patrol_i / PATROL_POINTS) + 1]
        local a = (s.patrol_i % PATROL_POINTS) * 2 * math.pi / PATROL_POINTS
        local okW, c = pcall(core.nav.find_walkable_cell, center.x + math.cos(a) * radius, center.y + math.sin(a) * radius, 20, { reachable = true })
        if okW and type(c) == "table" and c.x then return { x = c.x, y = c.y } end
        s.patrol_i += 1
    end
    return nil
end

local function pit_target(ctx, s, center)
    local abyss, ad, other, od, left = nil, math.huge, nil, math.huge, 0
    for _, r in ipairs(require("snapshot").threats({ range = PIT_RANGE + Move.dist(ctx.pos, center), limit = 60 }) or {}) do
        if r.id and r.entity and (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id)
            and (s.skip[r.id] or 0) <= ctx.now then
            local from_pit, d = Move.dist(r, center), Move.dist(r, ctx.pos)
            local own = path_of(r.entity):sub(1, #MONSTER_PREFIX) == MONSTER_PREFIX
            if from_pit < (own and PIT_RANGE or PIT_CLEAR_RANGE) then left += 1 end
            if own and from_pit < PIT_RANGE and d < ad and attackable(r.entity) then
                abyss, ad = r, d
            elseif not own and from_pit < PIT_CLEAR_RANGE and d < od and attackable(r.entity) then
                other, od = r, d
            end
        end
    end
    if abyss then return abyss, "killing Abyss monsters", left end
    return other, "clearing around the Abyss", left
end

local function fight_pit(task, ctx, s, mob, what)
    local reach = ctx.pilot.reach() * 0.7
    if s.mob ~= mob.id or not s.mob_hp or (mob.health_percent or 100) < s.mob_hp then
        s.mob, s.mob_hp, s.mob_at = mob.id, mob.health_percent or 100, ctx.now
    end
    if Move.dist(ctx.pos, mob) > reach then
        s.mob_at = ctx.now
        local res = Move.to(ctx, { x = mob.x, y = mob.y }, task.key .. ":mob:" .. mob.id, { near = reach })
        if res == "fail" then s.skip[mob.id] = ctx.now + MOB_REST_MS end
        return "running", what
    end
    if ctx.now - s.mob_at > NO_DAMAGE_MS then
        s.mob_at = ctx.now
        if s.closer == mob.id or Move.dist(ctx.pos, mob) <= 10 then
            s.skip[mob.id], s.closer = ctx.now + MOB_REST_MS, nil
        else
            s.closer = mob.id
        end
    end
    if s.closer == mob.id then
        if Move.to(ctx, { x = mob.x, y = mob.y }, task.key .. ":close:" .. mob.id, { near = 8 }) == "fail" then s.skip[mob.id] = ctx.now + MOB_REST_MS end
    else
        Move.circle(ctx, { x = mob.x, y = mob.y }, reach)
    end
    return "running", what
end

local function run_pit(task, ctx)
    local s = task.state
    local pit = core.object_manager.get_entity(task.entity_id)
    local center = pit and Act.position(pit) or task.data
    local state = pit and pit_state(pit)
    if state == nil then
        if Move.dist(ctx.pos, center) <= PIT_REACHED then
            if ctx.now - (s.unread_at or ctx.now) > 3000 then
                rest_pit(task.entity_id, ctx.now, "nothing to read")
                return "done", "no pit here"
            end
            s.unread_at = s.unread_at or ctx.now
            return "running", "looking at the Abyss"
        end
        local res, why = Move.to(ctx, center, task.key, { near = PIT_REACHED - 2 })
        if res == "fail" then return "fail", why end
        return "running", "walking to the Abyss"
    end
    if not pit_active(pit) then return "done", "pit closed" end
    s.skip = s.skip or {}
    if not s.reached then
        if Move.dist(ctx.pos, center) > PIT_REACHED then
            local res, why = Move.to(ctx, center, task.key, { near = PIT_REACHED - 2 })
            if res == "fail" then return "fail", why end
            return "running", "moving to the Abyss"
        end
        s.reached = true
        s.last_action = ctx.now
    end
    local mob, what, left = pit_target(ctx, s, center)
    count_wave(ctx, s, left)
    if mob then
        s.last_action, s.patrol_i, s.patrol_target, s.opening_at = ctx.now, 0, nil, nil
        return fight_pit(task, ctx, s, mob, what)
    end
    if not portal_spawned(center) then
        if state == STATE_SPAWNING then
            s.opening_at = s.opening_at or ctx.now
            if ctx.now - s.opening_at < PIT_OPEN_MS then
                s.last_action = ctx.now
                Move.to(ctx, center, task.key .. ":open", { near = PIT_NEAR })
                return "running", "waiting for the pit to open"
            end
        end
        local target = s.patrol_target
        if not target or Move.dist(ctx.pos, target) <= 6 then
            if target then s.patrol_i = (s.patrol_i or 0) + 1 end
            target = patrol_point(s, center)
            s.patrol_target = target
        end
        if not target or ctx.now - (s.last_action or ctx.now) >= PIT_PATROL_TIMEOUT then
            rest_pit(task.entity_id, ctx.now, "no more monsters around it")
            return "done", "pit does not close"
        end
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
        if res == "arrived" then
            if task.data and task.data.search then st.searched[#st.searched + 1] = { x = task.cell.x, y = task.cell.y } end
            return "done", "reached"
        end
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
        if e:is_opened() == true then
            local a = ctx.bot.map and ctx.bot.map.abyss
            if a then a.troves += 1 end
            return "done", "opened"
        end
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
    local kit, Parts = require("kit"), require("bot.parts")
    Parts.switches({
        { t = mc, key = "troves", label = "Open Abyssal Troves", icon = "package" },
        { t = mc, key = "explore", label = "Search for pits", icon = "search", detail = "Until the Abyss objective is done" },
    })
    kit.reveal("abyss_troves", mc.troves == true, function() W.choice(mc, "trove_rarity", "Troves from", RARITY) end)
    kit.section("Abyssal Depths and bosses")
    Parts.switches({
        { t = mc, key = "enter_depths", label = "Go into the Depths", icon = "arrow-down" },
        { t = mc, key = "full_explore", label = "Explore everything", icon = "compass", detail = "In the Depths and the boss areas" },
        { t = mc, key = "enter_dark_domain", label = "Dark Domain boss", icon = "skull" },
        { t = mc, key = "enter_lightless_void", label = "Lightless Void boss", icon = "skull" },
        { t = mc, key = "zone_chests", label = "Open chests there", icon = "package" },
    })
    kit.reveal("abyss_chests", mc.zone_chests == true, function() W.choice(mc, "zone_chest_rarity", "Chests from", RARITY) end)
end

return M
