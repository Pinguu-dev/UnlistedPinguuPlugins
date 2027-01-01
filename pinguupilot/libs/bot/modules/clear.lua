local Trace = require("bot.trace")
local Poe = require("poe")
local Move = require("bot.move")
local Crystals = require("bot.crystals")
local King = require("bot.king")
local okEF, EF = pcall(require, "bot.expfarmer")
if not okEF then EF = nil end

local M = {
    id = "clear",
    name = "Map Clearing",
    icon = "swords",
    scope = "map",
    text = "Explores the map, kills map completion mobs, rares and nearby mobs and decides when the map is done.",
    defaults = { enabled = true },
    priorities = {
        { key = "clear_explore", label = "Map Clearing: Exploration", default = 0.2 },
        { key = "clear_boss", label = "Map Clearing: Map Completion Mobs", default = 1.0 },
        { key = "clear_rares", label = "Map Clearing: Rare Mobs", default = 1.0 },
        { key = "clear_nearby", label = "Map Clearing: Nearby Mobs", default = 0.5 },
    },
}

local BASE = 100
local TILE = 23
local EXPLORE_RADIUS = 6
local REQUEST_MS = 300
local NEARBY_MS = 250
local ENTITY_SCAN_MS = 1000
local GONE_RADIUS = 25
local ICON_IGNORE_RADIUS = 20
local CLOSEST_REACHABLE_LIMIT = 40
local NEARBY_CAP = 30
local IDLE_GIVE_UP_MS = 6000
local WAKE_FAR_MS = 4000
local PARK_AFTER_MS = 20000
local PARK_BEGUN_MS = 60000
local PARK_MS = 90000
local PARK_RANGE = 80

local TILE_RADIUS = {
    ["Metadata/Terrain/Maps/Backwash/Tiles/BackWashBossPool_01.tdt"] = 1,
}

local SUB_ARENA = "/expedition/subarea_"

function M.side_arena(area_id, path)
    return tostring(area_id):find("ExpeditionSubArea_", 1, true) ~= 1 and tostring(path or ""):lower():find(SUB_ARENA, 1, true) ~= nil
end

local function boss_spots(ctx, spots)
    local out = {}
    for _, s in ipairs(spots or {}) do
        if not M.side_arena(ctx.area:get_id(), s.room) then out[#out + 1] = s end
    end
    return out
end

local BOSS_HINT_TILES = {
    MapCanyon = "Metadata/Terrain/Interlude/Part2/Gates/AreaTransitions/GatesEnd_01.tdt",
    MapSteamingSprings = "Metadata/Terrain/Maps/SteamingSprings/Tiles/SteamingSprings_boss_01.tdt",
    MapFlotsam = "Metadata/Terrain/Maps/Flotsam/Tiles/Features/BossArena_02.tdt",
}

local IGNORED_COMPLETION_AOS = {
    ["Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainMid.ao"] = true,
    ["Metadata/Monsters/Daemon/Daemon.ao"] = true,
    ["Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainStart.ao"] = true,
    ["Metadata/Monsters/LeagueDelirium/Volatile/DeliriumVolatile.ao"] = true,
    ["Metadata/Monsters/PrecursorCentipedeTrain/PrecursorCentipedeTrainEnd.ao"] = true,
}

local IGNORED_RARE_AOS = {
    ["Metadata/Monsters/LeagueAbyss/Pit/CorpseStrider/FarudinCorpseStrider.ao"] = true,
}

local function fresh()
    return {
        rares = {}, uniques = {}, scan_at = -math.huge, req_at = -math.huge, near_at = -math.huge,
        explored = 0, explore_from = nil, frontier = nil, objectives = nil, obj_at = -math.huge, boss = nil,
        icon_ignored = {}, spot_done = {}, req = { completion = {}, rares = {}, nearby = {}, hints = {}, explore = nil },
        nearby = {},
    }
end

local st = fresh()

M.keep_on_resume = true

function M.save_explored()
    local area = core.object_manager.get_current_area()
    local inst = area and area:get_instance_id()
    if not inst or not st.tiles_done then return end
    local list = {}
    for id in pairs(st.tiles_done) do list[#list + 1] = id end
    core.storage.set("explored_tiles", { at = os.time(), instance = inst, tiles = list })
end

function M.on_area()
    st = fresh()
    Crystals.reset()
end

function M.on_entity_died(e)
    local id = e:get_id()
    local okD, delay = pcall(e.get_stat, e, "monster_delay_item_drops_millis")
    if okD and type(delay) == "number" and delay > 0 then
        local okS, sm = pcall(e.get_state_machine, e)
        local partial = okS and type(sm) == "table" and sm.part_of_multiple_boss_fight == 1 and sm.am_final_boss_in_fight == 0
        local p = e:get_position()
        if p and not partial then
            st.loot_wait = { x = p.x, y = p.y, ["until"] = core.get_update_time() + delay + 2000, name = e:get_name() }
        end
    end
    if id then
        if st.rares[id] then st.rares[id].alive = false end
        st.uniques[id] = nil
        st.nearby[id] = nil
    end
    if st.boss and st.boss.ids and id and st.boss.ids[id] then st.boss.dead = true end
end

local function tile_rows(ctx)
    if st.tile_rows then return st.tile_rows end
    local rows = ctx.area:get_tiles() or {}
    if #rows == 0 then return nil end
    st.tile_rows = rows
    st.tile_at = {}
    st.tiles_total = 0
    st.depth = {}
    st.tiles_done = st.tiles_done or {}
    st.tiles_done_n = st.tiles_done_n or 0
    if not st.explored_loaded then
        st.explored_loaded = true
        local okS, saved = pcall(core.storage.get, "explored_tiles")
        if okS and type(saved) == "table" then
            pcall(core.storage.set, "explored_tiles", nil)
            local okI, inst = pcall(ctx.area.get_instance_id, ctx.area)
            if okI and inst and saved.instance == inst and os.time() - (tonumber(saved.at) or 0) < 60 then
                for _, id in ipairs(saved.tiles or {}) do
                    if not st.tiles_done[id] and rows[id] then
                        st.tiles_done[id] = true
                        if rows[id].walkable then st.tiles_done_n += 1 end
                    end
                end
                core.log("Bot: explored tiles restored after the reload: " .. #(saved.tiles or {}))
            end
        end
    end
    local hint_path = BOSS_HINT_TILES[ctx.area:get_id() or ""]
    st.hint_tiles = {}
    for i, t in ipairs(rows) do
        st.tile_at[t.tx .. ":" .. t.ty] = i
        if t.walkable then
            st.tiles_total += 1
            if t.cell then
                local path = tostring(t.path or "")
                if hint_path then
                    if path == hint_path then st.hint_tiles[#st.hint_tiles + 1] = i end
                else
                    local low = path:lower()
                    if (low:find("arena", 1, true) or low:find("boss", 1, true)) and not M.side_arena(ctx.area:get_id(), path) then st.hint_tiles[#st.hint_tiles + 1] = i end
                end
            end
        end
    end
    return rows
end

local function tile_of(cell)
    if not st.tile_at or not cell then return nil end
    return st.tile_at[math.floor(cell.x / TILE) .. ":" .. math.floor(cell.y / TILE)]
end

local function mark_tile(id)
    if not st.tiles_done[id] then
        st.tiles_done[id] = true
        if st.tile_rows[id] and st.tile_rows[id].walkable then st.tiles_done_n += 1 end
        st.done_list = nil
        st.frontier = nil
    end
end

local function update_explored(ctx)
    if st.explore_from and Move.dist(ctx.pos, st.explore_from) < 6 then return end
    st.explore_from = { x = ctx.pos.x, y = ctx.pos.y }
    if not tile_rows(ctx) then return end
    local px, py = math.floor(ctx.pos.x / TILE), math.floor(ctx.pos.y / TILE)
    for dx = -EXPLORE_RADIUS, EXPLORE_RADIUS do
        for dy = -EXPLORE_RADIUS, EXPLORE_RADIUS do
            local id = st.tile_at[(px + dx) .. ":" .. (py + dy)]
            if id then
                local t = st.tile_rows[id]
                local d = math.max(math.abs(dx), math.abs(dy))
                if d <= (TILE_RADIUS[t.path or ""] or EXPLORE_RADIUS) then mark_tile(id) end
                local depth = EXPLORE_RADIUS + 1 - d
                if depth > (st.depth[id] or 0) then st.depth[id] = depth end
            end
        end
    end
    st.explored = st.tiles_total > 0 and st.tiles_done_n / st.tiles_total or 0
end

local function depth_mult(cell)
    local id = tile_of(cell)
    local d = id and st.depth and st.depth[id] or 0
    return 1 + d / EXPLORE_RADIUS
end

local function done_list()
    if st.done_list then return st.done_list end
    local list = {}
    for id in pairs(st.tiles_done or {}) do list[#list + 1] = id end
    table.sort(list)
    st.done_list = list
    return list
end

local function reachable(cell, radius)
    Trace.log("clear is_reachable")
    local ok, r = pcall(core.nav.is_reachable, { x = math.floor(cell.x + 0.5), y = math.floor(cell.y + 0.5) }, radius or 0, { links = Move.links_work() })
    return ok and r == true
end

local function closest_reachable(cell, limit)
    if reachable(cell, 0) then return { x = cell.x, y = cell.y }, true end
    Trace.log("clear find_walkable_cell")
    local ok, c = pcall(Move.spot, cell.x, cell.y, limit)
    if ok and type(c) == "table" and c.x then return { x = c.x, y = c.y }, true end
    return { x = cell.x, y = cell.y }, false
end

local function flag(name)
    local ok, v = pcall(core.quests.is_flag_set, name)
    if ok and type(v) == "boolean" then return v end
    return nil
end

local function objectives(ctx)
    if ctx.now - st.obj_at < 1000 then return st.objectives end
    st.obj_at = ctx.now
    local o = { flag_complete = flag("MapComplete"), flag_boss = flag("DefeatedBoss") }
    Trace.log("clear get_objectives req")
    local list = core.league.get_objectives({ which = "required" })
    if type(list) == "table" then
        local open = 0
        for _, x in ipairs(list) do
            if not x.completed then
                open += 1
                if x.id == "RareMonsters" then o.rares = true end
                if tostring(x.id):find("Boss", 1, true) then o.boss_open = true end
            end
        end
        local done = 0
        Trace.log("clear get_objectives all")
        for _, x in ipairs(core.league.get_objectives({ which = "all" }) or {}) do
            if x.completed then done += 1 end
            if tostring(x.id):find("Boss", 1, true) then o.boss_done = x.completed == true end
        end
        o.total, o.done, o.open = open + done, done, open
    end
    st.objectives = o
    if o.boss_done and st.boss then st.boss.dead = true end
    return o
end

local function map_complete(ctx)
    local o = objectives(ctx)
    if not o then return false end
    if o.flag_complete == true then return true end
    if o.flag_complete == nil then return o.open ~= nil and o.open == 0 end
    return o.open ~= nil and o.total > 0 and o.open == 0
end

local function is_spirit(path)
    return tostring(path or ""):find("TormentedSpirits", 1, true) ~= nil
end

local function has_parent(e)
    local ok, p = pcall(e.get_parent, e)
    return ok and p ~= nil
end

local function ao_of(e)
    local ok, ao = pcall(e.get_animated_path, e)
    return ok and ao or nil
end

local FREED_SCORE = 1e7
local IMMUNE_CELLS = 40
local IMMUNE_WAIT_MS = 4000
local IMMUNE_PARK_MS = 20000

local function scan_entities(ctx)
    if ctx.now - st.scan_at < ENTITY_SCAN_MS then return end
    st.scan_at = ctx.now
    local list = core.object_manager.get_entities({ kind = "monster", sleeping = true })
    if not list then return end
    Crystals.update(ctx.now, ctx.pos)
    local seen = {}
    for _, e in ipairs(list) do
        local rarity = e:get_rarity()
        if rarity == "rare" or rarity == "unique" then
            local id = e:get_id()
            if id and e:is_alive() ~= false and e:is_hostile() == true and e:is_owned_by_player() ~= true then
                local path = tostring(e:get_path() or "")
                local p = e:get_position()
                if p and not is_spirit(path) then
                    seen[id] = true
                    if rarity == "unique" then
                        local u = st.uniques[id]
                        if not u then
                            local ao = ao_of(e) or ""
                            local skip = IGNORED_COMPLETION_AOS[ao] or path:find("^Metadata/Monsters/RogueExiles") ~= nil
                                or path:find("^Metadata/Monsters/VaalMonsters/ViperNapuatzi/ViperNapuatziAzmeriRitual") ~= nil
                                or path:find("Expedition", 1, true) ~= nil
                            u = { id = id, name = e:get_name() or "unique", skip = skip, child = has_parent(e), ao = ao }
                            st.uniques[id] = u
                        end
                        u.x, u.y = p.x, p.y
                        u.targetable = e:is_targetable() == true
                    else
                        local r = st.rares[id]
                        if not r then
                            local ao = ao_of(e) or ""
                            r = { id = id, name = e:get_name() or "rare", rarity = rarity, skip = IGNORED_RARE_AOS[ao] == true, child = has_parent(e), ao = ao }
                            st.rares[id] = r
                        end
                        r.x, r.y, r.alive = p.x, p.y, true
                        r.attackable = e:is_targetable() == true and e:cannot_be_damaged() ~= true
                        r.encased = Crystals.holds(id, p, r.attackable)
                    end
                end
            end
        end
    end
    for id, r in pairs(st.rares) do
        if r.alive and not seen[id] and Move.dist(ctx.pos, r) < GONE_RADIUS then
            local e = core.object_manager.get_entity(id)
            if not e or e:is_alive() == false then r.alive = false end
        end
    end
    for id, u in pairs(st.uniques) do
        if not seen[id] and Move.dist(ctx.pos, u) < GONE_RADIUS then
            local e = core.object_manager.get_entity(id)
            if not e or e:is_alive() == false then st.uniques[id] = nil end
        end
    end
end

local function scan_boss(ctx)
    local info = nil
    if not st.boss and (st.boss_try_at == nil or ctx.now - st.boss_try_at >= 2000) then
        st.boss_try_at = ctx.now
        Trace.log("clear get_boss")
        info = ctx.area:get_boss()
        if info then
            st.boss = { spots = boss_spots(ctx, info.spots), ids = {}, names = {}, dead = false }
            for _, m in ipairs(info.monsters or {}) do st.boss.names[#st.boss.names + 1] = m.name end
        end
    end
    if st.boss and (st.boss_at == nil or ctx.now - st.boss_at >= 1000) then
        st.boss_at = ctx.now
        Trace.log("clear get_boss2")
        info = info or ctx.area:get_boss()
        local left = 0
        for _, e in ipairs((info and info.entities) or {}) do
            local id = e:get_id()
            if id then
                st.boss.ids[id] = true
                if e:is_alive() == false then st.boss.dead = true else left += 1 end
            end
        end
        st.boss.left = left
    end
end

local function icons(name)
    local ok, list = pcall(core.map.get_icons, { icons = { name } })
    if ok and type(list) == "table" then return list end
    return {}
end

local function request_completion_mobs(ctx)
    local out, requested = {}, false
    for id, u in pairs(st.uniques) do
        if not u.skip and not u.child and not ctx.bot.is_ignored(id) and not (u.parked and ctx.now < u.parked) then
            local cell, ok = closest_reachable(u, CLOSEST_REACHABLE_LIMIT)
            if ok then
                u.good_cell, u.good_at = cell, ctx.now
            elseif u.good_cell and ctx.now - u.good_at < 8000 then
                cell, ok = u.good_cell, true
            end
            if ok then
                out[#out + 1] = { id = id, cell = cell, label = "Kill " .. tostring(u.name) .. " (map completion)", boss = true }
                requested = true
            end
        end
    end
    for _, i in ipairs(icons("UniqueMonsterAlive")) do
        if not (i.entity_id and (st.uniques[i.entity_id] or ctx.bot.is_ignored(i.entity_id))) then
            local key = i.x .. "," .. i.y
            if Move.dist(ctx.pos, i) < ICON_IGNORE_RADIUS then
                st.icon_ignored[key] = true
            elseif not st.icon_ignored[key] and reachable(i, 0) then
                out[#out + 1] = { icon = key, cell = { x = i.x, y = i.y }, label = "Kill unique (map completion, map icon)", boss = true }
                requested = true
            end
        end
    end
    return out, requested
end

local function request_boss_hints(ctx)
    local out, requested = {}, false
    if tile_rows(ctx) and #st.hint_tiles > 0 then
        local set = {}
        for _, id in ipairs(st.hint_tiles) do
            if not st.tiles_done[id] then set[id] = true end
        end
        local kept = {}
        local seen = {}
        for id in pairs(set) do
            if not seen[id] then
                seen[id] = true
                local stack, best, bd, keep = { id }, nil, math.huge, nil
                while #stack > 0 do
                    local cur = table.remove(stack)
                    local t = st.tile_rows[cur]
                    if not ctx.tasks.blacklist["boss_hint:" .. cur] then
                        local d = Move.dist(ctx.pos, t.cell)
                        if d < bd then best, bd = cur, d end
                        if st.hint_kept and st.hint_kept[cur] then keep = cur end
                    end
                    for dx = -1, 1 do
                        for dy = -1, 1 do
                            local n = st.tile_at[(t.tx + dx) .. ":" .. (t.ty + dy)]
                            if n and set[n] and not seen[n] then
                                seen[n] = true
                                stack[#stack + 1] = n
                            end
                        end
                    end
                end
                best = keep or best
                if best then
                    kept[best] = true
                    local c = st.tile_rows[best].cell
                    out[#out + 1] = { tile = best, cell = { x = c.x, y = c.y } }
                    if reachable(c, 0) then requested = true end
                end
            end
        end
        st.hint_kept = kept
    end
    if st.boss and not st.boss.dead then
        for i, s in ipairs(st.boss.spots or {}) do
            if not st.spot_done[i] then
                out[#out + 1] = { spot = i, cell = { x = s.x, y = s.y } }
                requested = true
                break
            end
        end
    end
    return out, requested
end

local function request_rares(ctx)
    local out = {}
    for id, r in pairs(st.rares) do
        if r.alive and not r.skip and not r.child and not r.encased and not (r.parked and ctx.now < r.parked) and not ctx.bot.is_ignored(id) then
            local cell, ok = closest_reachable(r, 3)
            if ok then out[#out + 1] = { id = id, cell = cell, label = "Kill rare " .. tostring(r.name) } end
        end
    end
    for _, i in ipairs(icons("RareMonsterAlive")) do
        if not (i.entity_id and (st.rares[i.entity_id] or ctx.bot.is_ignored(i.entity_id))) then
            local key = i.x .. "," .. i.y
            if Move.dist(ctx.pos, i) < ICON_IGNORE_RADIUS then
                st.icon_ignored[key] = true
            elseif not st.icon_ignored[key] and reachable(i, 0) then
                out[#out + 1] = { icon = key, cell = { x = i.x, y = i.y }, label = "Kill rare (map icon)" }
            end
        end
    end
    return out
end

local function proximal_tangible(e)
    if e:cannot_be_damaged() ~= true then return false end
    local ok, mods = pcall(e.get_mods, e)
    if not ok or type(mods) ~= "table" then return false end
    for _, m in ipairs(mods) do
        if m.id == "MonsterProximalTangibility1" or m.name == "MonsterProximalTangibility1" then return true end
    end
    return false
end

local function request_nearby(ctx, c)
    if ctx.now - st.near_at < NEARBY_MS then return st.req.nearby end
    st.near_at = ctx.now
    local use_dist = (c.nearby_distance or 0) > 0
    local maxd = use_dist and c.nearby_distance or 200
    Trace.log("clear get_threats")
    local rows = require("snapshot").threats({ range = maxd, limit = NEARBY_CAP }) or {}
    local cand = {}
    for _, r in ipairs(rows) do
        if r.id and r.entity and not r.minion and (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false
            and not ctx.bot.is_ignored(r.id) and not is_spirit(r.entity:get_path()) and reachable(r, 0)
            and (r.entity:cannot_be_damaged() ~= true or proximal_tangible(r.entity)) then
            cand[#cand + 1] = r
        end
    end
    local costs = nil
    if use_dist and #cand > 0 then
        local cells = {}
        for i, r in ipairs(cand) do cells[i] = { x = math.floor(r.x + 0.5), y = math.floor(r.y + 0.5) } end
        Trace.log("clear get_path_costs")
        local ok, res = pcall(core.nav.get_path_costs, cells, { links = true, max_cost = maxd + 1 })
        if ok and type(res) == "table" then costs = res end
    end
    local out, n = {}, 0
    local limit = (c.mob_limit or 0) > 0 and c.mob_limit or math.huge
    for i, r in ipairs(cand) do
        local in_range = true
        if costs and costs[i] then
            in_range = costs[i].cost ~= nil and costs[i].cost <= maxd
        end
        if in_range and not proximal_tangible(r.entity) then
            n += 1
            out[#out + 1] = { id = r.id, cell = { x = r.x, y = r.y }, label = "Kill mob (nearby)" }
            st.nearby[r.id] = true
        end
        if n >= limit then break end
    end
    st.req.nearby = out
    return out
end

local BACK_HIT_MS, BACK_HIT_RANGE, BACK_RANGE = 4000, 40, 22
local BACK_CLOSE, BACK_CROWD = 15, 3
local BACK_STUCK_MS, BACK_REST_MS = 15000, 6000
local BACK_WORTH = 100

local function in_boss_fight(ctx)
    local cur = ctx.tasks.current
    if not cur or not cur.boss or cur.kind ~= "fight" then return false end
    return cur.cell == nil or Move.dist(ctx.pos, cur.cell) < 60
end

local function fight_back(ctx, c)
    local back = st.back or { seen = {} }
    st.back = back
    local ritual = ctx.bot.by_id and ctx.bot.by_id.ritual
    if c.fight_back == false or c.kill_nearby or in_boss_fight(ctx) or ritual and ritual.engaged() or ctx.now < (back.rest or 0) then
        back.on = nil
        return {}
    end
    local hit = ctx.now - ctx.bot.hit_at() < BACK_HIT_MS
    local rows = request_nearby(ctx, { nearby_distance = (hit or back.on) and BACK_HIT_RANGE or BACK_RANGE, mob_limit = c.mob_limit })
    local close, seen = 0, {}
    for _, r in ipairs(rows) do
        seen[r.id] = true
        if Move.dist(ctx.pos, r.cell) <= BACK_CLOSE then close += 1 end
    end
    for id in pairs(back.seen) do
        if not seen[id] then back.moved = ctx.now end
    end
    back.seen = seen
    if #rows == 0 then
        back.on = nil
        return rows
    end
    if not back.on then
        if not hit and close < BACK_CROWD then return {} end
        back.on, back.moved = ctx.now, ctx.now
        core.log("Bot: " .. (hit and "attacked" or "surrounded") .. " on the way, fighting " .. #rows .. " enemies first")
    elseif ctx.now - back.moved > BACK_STUCK_MS then
        back.on, back.rest = nil, ctx.now + BACK_REST_MS
        core.log("Bot: nothing dies here, going on")
        return {}
    end
    return rows
end

local EXPLORE_KEEP_MS = 45000
local REGION_FRESH_MS = 5000

local function next_frontier(from, links)
    if links and st.floor then
        local res, why = core.nav.find_frontier(done_list(), { from = from, mode = "end_tile", links = false })
        if res and res.cell then return res end
        if not res and tostring(why) ~= "no_frontier" then return nil, why end
    end
    return core.nav.find_frontier(done_list(), { from = from, mode = "end_tile", links = links })
end

local function find_explore(ctx)
    if not st.terrain or ctx.now - (st.terrain_at or 0) > 30000 then
        st.terrain = ctx.area:get_terrain()
        st.terrain_at = ctx.now
    end
    st.floor = M.region(ctx.pos)
    if not tile_rows(ctx) then return nil end
    local from = { x = ctx.pos.x, y = ctx.pos.y }
    if st.boss_approach and st.boss and not st.boss.dead then from = { x = st.boss_approach.x, y = st.boss_approach.y } end
    local fr = st.frontier
    if fr and fr.id and (st.tiles_done[fr.id] or ctx.tasks.blacklist["explore:" .. fr.id]) then fr = nil end
    if fr and st.floor and fr.floor and fr.floor ~= st.floor then fr = nil end
    if not fr or ctx.now - (fr.at or 0) > 1500 then
        Trace.log("clear find_frontier")
        local links = Move.links_work()
        local res, why = next_frontier(from, links)
        if res and res.id and ctx.tasks.blacklist["explore:" .. res.id] then
            mark_tile(res.id)
            Trace.log("clear find_frontier2")
            res, why = next_frontier(from, links)
        end
        if not res and why ~= st.frontier_why then
            st.frontier_why = why
            core.log("Bot: no frontier: " .. tostring(why))
        end
        local pending = not res and (tostring(why):find("building", 1, true) or tostring(why):find("loading", 1, true))
        if pending then
            st.frontier_wait = st.frontier_wait or ctx.now
            st.frontier = fr
            return fr and fr.cell and fr or nil
        end
        st.frontier_wait = nil
        st.exhausted = not res and tostring(why) == "no_frontier"
        if res and res.cell and fr and fr.cell and fr.id ~= res.id and ctx.now - (fr.since or 0) < EXPLORE_KEEP_MS then
            fr.at = ctx.now
            ctx.log_once("explore keep " .. tostring(fr.id), "Bot: keeping explore target " .. fr.cell.x .. "," .. fr.cell.y .. ", the search would turn to " .. res.cell.x .. "," .. res.cell.y)
        elseif res and res.cell then
            fr = { id = res.id, floor = st.floor, cell = { x = res.cell.x, y = res.cell.y }, at = ctx.now, since = fr and fr.id == res.id and fr.since or ctx.now }
        else
            fr = { at = ctx.now }
        end
        st.frontier = fr
    end
    st.floor_open = fr.cell ~= nil and st.floor ~= nil and M.region(fr.cell) == st.floor
    return fr.cell and fr or nil
end

local EXPLORE_AREAS = {
    ExpeditionSubArea_MedvedBoss = true,
    ExpeditionSubArea_VoranaBoss = true,
    ExpeditionSubArea_UhtredBoss = true,
    ExpeditionSubArea_OlrothBoss = true,
}

local function is_simulacrum(ctx)
    return tostring(ctx.area:get_id() or ""):find("Delirium_Act1Town", 1, true) == 1
end

local function rares_needed(ctx)
    if ctx.cfg.clearing.objectives_only ~= true or map_complete(ctx) then return false end
    local o = objectives(ctx)
    return o ~= nil and (o.rares == true or o.boss_done == true)
end

local function open_count(list, ctx)
    local n = 0
    for _, r in ipairs(list or {}) do
        local key = r.icon and ("icon:" .. r.icon) or ("fight:" .. tostring(r.id))
        if not ctx.tasks.blacklist[key] then n += 1 end
    end
    return n
end

local function rebuild(ctx)
    local c = ctx.cfg.clearing
    if EXPLORE_AREAS[ctx.area:get_id()] then
        local req = { completion = request_completion_mobs(ctx), rares = c.kill_rares and request_rares(ctx) or {}, nearby = st.req.nearby or {}, hints = {}, explore = nil }
        if not map_complete(ctx) then req.explore = find_explore(ctx) end
        st.req = req
        return
    end
    local req = { completion = {}, rares = {}, nearby = st.req.nearby or {}, hints = {}, explore = nil }
    local completion, completion_ok = nil, false
    local hints, hints_ok = nil, false
    local want_explore = false
    if st.boss_first or c.require_completed and not map_complete(ctx) then
        completion, completion_ok = request_completion_mobs(ctx)
        req.completion = completion
        if st.boss_first then completion_ok = open_count(completion, ctx) > 0 end
        if not completion_ok then
            hints, hints_ok = request_boss_hints(ctx)
            req.hints = hints
            if not hints_ok then want_explore = true end
        end
    end
    if (c.explore_pct or 0) > 0 and (st.explored or 0) * 100 < c.explore_pct then want_explore = true end
    if King.kills_boss(c) and not completion then
        completion = request_completion_mobs(ctx)
        req.completion = completion
    end
    if c.kill_rares or rares_needed(ctx) then req.rares = request_rares(ctx) end
    local sp = ctx.bot.by_id.specials
    if sp and sp.stone_hunting() then want_explore = true end
    if want_explore then req.explore = find_explore(ctx) end
    st.req = req
end

function M.explore_exhausted()
    return st.exhausted == true
end

function M.tiles(ctx)
    local rows = tile_rows(ctx)
    return rows, st.tiles_done or {}
end

function M.reset_explored()
    st.tiles_done, st.tiles_done_n, st.done_list, st.frontier, st.exhausted = {}, 0, nil, nil, false
    st.explore_from = nil
end

function M.frontier_pending(now)
    return st.frontier_wait ~= nil and now - st.frontier_wait < 20000
end

function M.known_monsters()
    local n = 0
    for _, r in pairs(st.rares) do if r.alive then n += 1 end end
    for _ in pairs(st.uniques) do n += 1 end
    return n
end

function M.live_rares()
    local out = {}
    for _, r in pairs(st.rares) do
        if r.alive then out[#out + 1] = r end
    end
    return out
end

function M.region(cell)
    if core.get_update_time() - (st.terrain_at or -math.huge) > REGION_FRESH_MS then
        local area = core.object_manager.get_current_area()
        local fresh = area and area:get_terrain()
        if fresh then st.terrain = fresh end
        st.terrain_at = core.get_update_time()
    end
    local t = st.terrain
    if not t or not cell then return nil end
    local ok, r = pcall(t.region, math.floor(cell.x + 0.5), math.floor(cell.y + 0.5))
    if ok and r and r > 0 then return r end
    return nil
end

Move.region = M.region

function M.floor()
    return st.floor, st.floor_open
end

function M.floor_open()
    return st.floor_open == true
end

function M.explored()
    return st.explored or 0
end

function M.boss_spot()
    if not st.boss or st.boss.dead or not st.boss.spots then return nil end
    for i, s in ipairs(st.boss.spots) do
        if not st.spot_done[i] then return s end
    end
    return st.boss.spots[1]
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

function M.boss_down()
    if M.boss_state() ~= "dead" then return false end
    return st.objectives ~= nil and st.objectives.boss_done == true or (st.boss.left or 0) == 0
end

local function boss_target(ctx)
    local cur = ctx.tasks.current
    if cur and cur.boss or open_count(st.req.completion, ctx) > 0 then return true end
    for _, h in ipairs(st.req.hints) do
        if not ctx.tasks.blacklist[h.spot and "boss_spot" or "boss_hint:" .. h.tile] then return true end
    end
    return false
end

function M.boss_missing(ctx)
    if boss_target(ctx) then return nil end
    local b, o = st.boss, st.objectives
    if M.boss_state() == "none" then return "none" end
    if b and #b.spots == 0 and #b.names == 0 and o and o.open and not o.boss_open then return "none" end
    if ctx.tasks.blacklist.boss_spot then return "lost" end
    for id in pairs(b and b.ids or {}) do
        if ctx.tasks.blacklist["fight:" .. id] then return "lost" end
    end
    if st.exhausted then return "explored" end
    if M.exploring(ctx) or M.frontier_pending(ctx.now) then return nil end
    return "idle"
end

function M.complete(ctx)
    local c = ctx.cfg.clearing
    if is_simulacrum(ctx) or EF and EF.no_clearing(ctx.area:get_id()) then return false, {} end
    local list = {}
    if st.boss_first then list[#list + 1] = { label = "Map boss before the Rituals", ok = false, detail = "open" } end
    local ritual = ctx.bot.by_id and ctx.bot.by_id.ritual
    if ritual and ritual.pending(ctx) then
        local r = ctx.bot.map.ritual
        list[#list + 1] = { label = "Ritual altars done", ok = false, detail = r and (r.done .. " / " .. r.total) or "?" }
    end
    if c.require_completed then
        local o = objectives(ctx)
        local done = map_complete(ctx)
        local detail = o and o.flag_complete ~= nil and ("flag " .. tostring(o.flag_complete)) or (o and o.total and (o.done .. " / " .. o.total)) or "?"
        list[#list + 1] = { label = "Map completed", ok = done, detail = detail }
    end
    if (c.explore_pct or 0) > 0 then
        list[#list + 1] = { label = "Explored " .. c.explore_pct .. "%", ok = (st.explored or 0) * 100 >= c.explore_pct,
            detail = string.format("%d%%", math.floor((st.explored or 0) * 100)) }
    end
    if King.kills_boss(c) then
        local n = open_count(st.req.completion, ctx)
        list[#list + 1] = { label = "Map completion mobs killed", ok = n == 0, detail = n .. " left" }
    end
    if c.kill_rares then
        local n = open_count(st.req.rares, ctx)
        list[#list + 1] = { label = "Rares killed", ok = n == 0, detail = n .. " reachable" }
    end
    if c.kill_nearby then
        local n = open_count(st.req.nearby, ctx)
        list[#list + 1] = { label = "No mobs nearby", ok = n == 0, detail = n .. " nearby" }
    end
    for _, x in ipairs(list) do
        if not x.ok then return false, list end
    end
    return true, list
end

function M.debug(ctx)
    local lines = {}
    local function add(k, v) lines[#lines + 1] = k .. " = " .. tostring(v) end
    local c = ctx.cfg.clearing
    add("pos", ctx.pos.x .. "," .. ctx.pos.y)
    add("clearing", string.format("require_completed=%s kill_bosses=%s kill_rares=%s kill_nearby=%s nearby=%s mob_limit=%s explore_pct=%s",
        tostring(c.require_completed), tostring(c.kill_bosses), tostring(c.kill_rares), tostring(c.kill_nearby), tostring(c.nearby_distance), tostring(c.mob_limit), tostring(c.explore_pct)))
    local o = st.objectives
    add("map complete", tostring(map_complete(ctx)) .. " (flag MapComplete=" .. tostring(o and o.flag_complete) .. ", DefeatedBoss=" .. tostring(o and o.flag_boss)
        .. ", objectives open=" .. tostring(o and o.open) .. ")")
    if st.boss then
        add("boss.dead", st.boss.dead)
        add("boss.names", table.concat(st.boss.names, ", "))
        for i, s in ipairs(st.boss.spots) do
            local way, why = core.nav.find_way({ x = ctx.pos.x, y = ctx.pos.y }, { x = s.x, y = s.y })
            add("boss.spot" .. i, s.x .. "," .. s.y .. " done=" .. tostring(st.spot_done[i] == true) .. " way=" .. tostring(way ~= nil) .. " why=" .. tostring(why))
        end
        for id in pairs(st.boss.ids) do add("boss.id", id) end
    else
        add("boss", "unknown (Area:get_boss returned nothing yet)")
    end
    for id, u in pairs(st.uniques) do add("unique " .. id, tostring(u.name) .. " skip=" .. tostring(u.skip) .. " child=" .. tostring(u.child) .. " at " .. u.x .. "," .. u.y) end
    for id, r in pairs(st.rares) do add("rare " .. id, tostring(r.name) .. " alive=" .. tostring(r.alive) .. " skip=" .. tostring(r.skip) .. " encased=" .. tostring(r.encased) .. " at " .. r.x .. "," .. r.y) end
    local req = st.req
    add("requests", string.format("completion=%d rares=%d nearby=%d hints=%d explore=%s", #req.completion, #req.rares, #req.nearby, #req.hints, tostring(req.explore ~= nil)))
    add("hint tiles", #(st.hint_tiles or {}))
    local f1, w1 = core.nav.find_frontier(done_list(), { from = { x = ctx.pos.x, y = ctx.pos.y }, mode = "end_tile", links = true })
    add("frontier", f1 and (f1.id .. " at " .. f1.cell.x .. "," .. f1.cell.y) or tostring(w1))
    add("explored", st.explored)
    add("tiles explored", tostring(st.tiles_done_n) .. " / " .. tostring(st.tiles_total))
    add("floor", tostring(st.floor) .. " open=" .. tostring(st.floor_open))
    for k in pairs(ctx.tasks.blacklist) do add("blacklisted", k) end
    for k in pairs(ctx.tasks.done) do add("done", k) end
    for _, x in ipairs(core.league.get_objectives({ which = "all" }) or {}) do add("objective", tostring(x.id) .. " completed=" .. tostring(x.completed)) end
    return table.concat(lines, "\n")
end

local BOSS_WAIT_CELLS = 60
local BEFORE_BOSS = { "ritual", "abyss", "specials" }
local BOSS_LANE = 1e8
local LANE_CELLS = 40
local AIDS = { doors = true, transitions = true, loot = true, specials = true }

local function score(ctx, key, cell)
    return BASE * ctx.priority(key) * depth_mult(cell)
end

local function emit_fight(ctx, out, r, pri, lane)
    local worth = score(ctx, pri, r.cell) * (lane or 1)
    if r.icon then
        out[#out + 1] = { key = "icon:" .. r.icon, kind = "icon", label = r.label, cell = r.cell, icon = r.icon, score = worth }
    else
        out[#out + 1] = { key = "fight:" .. r.id, kind = "fight", retry_path = not r.boss, label = r.label, entity_id = r.id, cell = r.cell, boss = r.boss, score = worth }
    end
end

local function add_aids(ctx, out)
    for _, t in ipairs(ctx.tasks.proposals) do
        if not t.via and AIDS[t.module.id] and (t.interrupt or t.data and t.data.interrupt) then
            local own = table.clone(t)
            own.via, own.score = t.module, t.worth * BOSS_LANE
            out[#out + 1] = own
        end
    end
end

local function propose_story(ctx, out)
    local c = ctx.cfg.clearing
    if not ctx.area:is_town() then
        scan_entities(ctx)
        if c.kill_nearby then request_nearby(ctx, c) else st.req.nearby = {} end
        if ctx.now - st.req_at >= REQUEST_MS then
            st.req_at = ctx.now
            st.req.rares = c.kill_rares and request_rares(ctx) or {}
        end
        local seen = {}
        for _, group in ipairs({ { st.req.rares, "clear_rares" }, { st.req.nearby, "clear_nearby" } }) do
            for _, r in ipairs(group[1]) do
                local key = r.icon or r.id
                if not seen[key] then
                    seen[key] = true
                    emit_fight(ctx, out, r, group[2])
                end
            end
        end
    end
    if not ctx.bot.by_id.story.explores() then return end
    local fr = find_explore(ctx)
    if fr and fr.cell and not st.tiles_done[fr.id] then
        out[#out + 1] = {
            key = "explore:" .. tostring(fr.id), kind = "explore", label = "Explore", cell = fr.cell, tile_id = fr.id,
            repeatable = true, score = score(ctx, "clear_explore", fr.cell),
        }
    end
end

function M.exploring(ctx)
    local fr = st.req and st.req.explore
    return fr ~= nil and fr.cell ~= nil and not st.tiles_done[fr.id] and not ctx.tasks.blacklist["explore:" .. tostring(fr.id)]
end

function M.propose(ctx, out)
    local c = ctx.cfg.clearing
    update_explored(ctx)
    if ctx.bot.story_on() then return propose_story(ctx, out) end
    local exped = ctx.bot.by_id.expedition
    if is_simulacrum(ctx) or EF and EF.no_clearing(ctx.area:get_id()) and not (exped and exped.in_sublevel(ctx)) then
        local fr = st.req.explore
        st.req = { completion = {}, rares = {}, nearby = {}, hints = {}, explore = nil }
        if EF and EF.searching(ctx) then
            if (fr and st.tiles_done and st.tiles_done[fr.id]) or ctx.now - st.req_at >= REQUEST_MS then
                st.req_at = ctx.now
                fr = find_explore(ctx)
            end
            st.req.explore = fr
            if fr and fr.cell and not st.tiles_done[fr.id] then
                out[#out + 1] = {
                    key = "explore:" .. tostring(fr.id), kind = "explore", label = "Explore for the quest target", cell = fr.cell, tile_id = fr.id,
                    repeatable = true, score = score(ctx, "clear_explore", fr.cell),
                }
            end
        end
        return
    end
    objectives(ctx)
    scan_boss(ctx)
    scan_entities(ctx)
    local ritual = ctx.bot.by_id and ctx.bot.by_id.ritual
    st.boss_first = ritual ~= nil and ritual.waits_for_boss(ctx)
    local hunting = st.boss_first and not ritual.engaged()
    local lane = hunting and BOSS_LANE or 1
    local back = fight_back(ctx, c)
    if c.kill_nearby then request_nearby(ctx, c) else st.req.nearby = back end
    local reached = st.req.explore and st.tiles_done and st.tiles_done[st.req.explore.id]
    if reached or ctx.now - st.req_at >= REQUEST_MS then
        st.req_at = ctx.now
        rebuild(ctx)
    end
    local seen = {}
    local function add(r, pri, own_lane)
        local key = r.icon and ("icon:" .. r.icon) or ("fight:" .. tostring(r.id))
        if seen[key] then return end
        seen[key] = true
        emit_fight(ctx, out, r, pri, own_lane)
    end
    local bar_fight = false
    local okBB, bb = pcall(core.game_ui.get_boss_bar)
    if okBB and type(bb) == "table" and bb.visible == true and type(bb.bars) == "table" then
        for _, b in ipairs(bb.bars) do
            local e = b.entity
            if e and b.shown ~= false then
                local okP, p = pcall(e.get_position, e)
                local okI, id = pcall(e.get_id, e)
                if okP and type(p) == "table" and okI and id then
                    local cell = closest_reachable({ x = p.x, y = p.y }, 80)
                    add({ id = id, cell = cell, label = "Kill " .. tostring(b.name or "the boss") .. " (boss bar)", boss = true }, "clear_boss", lane)
                    bar_fight = true
                end
            end
        end
    end
    for _, f in ipairs(Crystals.freed()) do
        if not ctx.bot.is_ignored(f.id) and not seen["fight:" .. f.id] then
            local r = st.rares[f.id]
            add({ id = f.id, cell = closest_reachable(f.cell, CLOSEST_REACHABLE_LIMIT), label = "Kill rare " .. tostring(r and r.name or "essence monster") }, "clear_rares")
            local t = out[#out]
            t.interrupt, t.score = true, FREED_SCORE
        end
    end
    local boss_waits = false
    for _, id in ipairs(BEFORE_BOSS) do
        local m = ctx.bot.by_id and ctx.bot.by_id[id]
        if not bar_fight and m ~= nil and ctx.bot.enabled(m) and m.before_boss(ctx) then boss_waits = true end
    end
    for _, r in ipairs(st.req.completion) do
        if not (boss_waits and r.boss and r.cell and Move.dist(ctx.pos, r.cell) > BOSS_WAIT_CELLS) then add(r, "clear_boss", lane) end
    end
    for _, r in ipairs(bar_fight and {} or back) do
        local n = #out
        add(r, "clear_nearby", lane * BACK_WORTH)
        if #out > n then out[#out].interrupt = true end
    end
    if hunting then
        for _, r in ipairs(st.req.nearby) do
            if Move.dist(ctx.pos, r.cell) <= LANE_CELLS then add(r, "clear_nearby", lane) end
        end
        add_aids(ctx, out)
    end
    for _, r in ipairs(st.req.rares) do add(r, "clear_rares") end
    if c.kill_nearby then
        for _, r in ipairs(st.req.nearby) do add(r, "clear_nearby") end
    end
    for _, h in ipairs((bar_fight or boss_waits) and {} or st.req.hints) do
        if h.spot then
            out[#out + 1] = {
                key = "boss_spot", kind = "boss", label = "Go to " .. tostring(st.boss and st.boss.names[1] or "the boss"), cell = h.cell, spot = h.spot,
                repeatable = true, max_fails = 6, score = score(ctx, "clear_boss", h.cell) * lane,
            }
        else
            out[#out + 1] = {
                key = "boss_hint:" .. h.tile, kind = "goto", label = "Explore boss hint tile", cell = h.cell, tile_id = h.tile,
                repeatable = true, max_fails = 2, score = score(ctx, "clear_boss", h.cell) * lane,
            }
        end
    end
    local fr = not bar_fight and st.req.explore or nil
    if fr and fr.cell and not st.tiles_done[fr.id] then
        out[#out + 1] = {
            key = "explore:" .. tostring(fr.id), kind = "explore", label = "Explore", cell = fr.cell, tile_id = fr.id,
            repeatable = true, score = score(ctx, "clear_explore", fr.cell) * (hunting and not boss_target(ctx) and lane or 1),
        }
    end
    local lw = st.loot_wait
    if lw then
        if ctx.now > lw["until"] then
            st.loot_wait = nil
        else
            out[#out + 1] = {
                key = "boss_loot", kind = "wait_loot", label = "Wait for the " .. tostring(lw.name or "boss") .. " loot", cell = { x = lw.x, y = lw.y },
                interrupt = true, collect = true, repeatable = true, score = 100000 * lane,
            }
        end
    end
end

local function run_boss(task, ctx)
    local approach = task.state.approach
    local res, why = Move.to(ctx, approach or task.cell, task.key .. (approach and ":approach" or ""), { near = approach and 6 or 15 })
    if res == "fail" and not approach and tostring(why):find("no_way", 1, true) then
        Trace.log("clear find_walkable_cell task")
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
        if task.spot then st.spot_done[task.spot] = true end
        st.req_at = -math.huge
        return "done", "reached the boss spot"
    end
    return "fail", why
end

local STAND_NEAR = 6
local STANDS = { ["Metadata/Monsters/TheBeast/Phase1/"] = { x = 0, y = -147 }, ["Metadata/Monsters/TheBeast/Phase2/"] = { x = 0, y = -69 } }

local function stand_for(path, p)
    for prefix, off in pairs(STANDS) do
        if path:find(prefix, 1, true) == 1 then
            local c = core.nav.find_walkable_cell(p.x + off.x, p.y + off.y, 10, { reachable = true })
            return c and { x = c.x, y = c.y } or nil
        end
    end
    return nil
end

local function trail(ctx, own, e, p)
    if ctx.now - (own.trail_at or -math.huge) < 1500 then return end
    own.trail_at = ctx.now
    local okM, machine = pcall(e.get_state_machine, e)
    local now, was, changed = {}, own.trail or {}, {}
    for k, v in pairs(okM and type(machine) == "table" and machine or {}) do
        now[k] = v
        if was[k] ~= v then changed[#changed + 1] = tostring(k) .. "=" .. tostring(v) end
    end
    table.sort(changed)
    own.trail = now
    core.log(string.format("Bot: boss trail: me %d,%d boss %d,%d life %.0f immune %s tried %.0f s %s", ctx.pos.x, ctx.pos.y, p.x, p.y, own.life or -1,
        tostring(e:cannot_be_damaged()), (own.tried or 0) / 1000, table.concat(changed, " ")))
    if not own.points then
        local okP, points = pcall(ctx.area.get_room_points, ctx.area)
        if okP and type(points) == "table" then
            own.points = true
            local near = {}
            for _, r in ipairs(points) do
                if Move.dist(r, p) < 700 and #near < 40 then near[#near + 1] = string.format("%s@%d,%d", tostring(r.name), r.x, r.y) end
            end
            core.log("Bot: boss trail points: " .. table.concat(near, " "))
        end
    end
end

local function run_fight(task, ctx)
    local id = task.entity_id
    local e = core.object_manager.get_entity(id)
    if e and e:is_alive() == false then
        if st.rares[id] then st.rares[id].alive = false end
        st.uniques[id] = nil
        return "done", "killed"
    end
    if ctx.bot.is_ignored(id) then return "fail", "ignored" end
    local p = e and e:get_position()
    if not p then
        if Move.dist(ctx.pos, task.cell) < GONE_RADIUS then
            if st.rares[id] then st.rares[id].alive = false end
            st.uniques[id] = nil
            return "done", "gone"
        end
        local res, why = Move.to(ctx, task.cell, task.key, { near = 10 })
        if res == "fail" then return "fail", why end
        return "running", "walking to the last known spot"
    end
    local d = Move.dist(ctx.pos, p)
    local reach = ctx.pilot.reach()
    local fighting = ctx.pilot.target_id() ~= nil
    local ds = task.state.dest
    if not ds or ctx.now - ds.at > 2000 or Move.dist(ds.p, p) > 6 then
        local c, ok = closest_reachable(p, 80)
        ds = { at = ctx.now, p = { x = p.x, y = p.y }, cell = ok and c or nil, direct = ok and Move.dist(c, p) < 3 }
        task.state.dest = ds
    end
    local dest = ds.cell or p
    local okT, targetable = pcall(e.is_targetable, e)
    local dormant = okT and targetable == false
    local bossish = task.boss or e:get_rarity() == "unique" or (st.boss and st.boss.ids[id])
    local rare = not bossish and st.rares[id]
    if rare and d < IMMUNE_CELLS and e:cannot_be_damaged() == true then
        task.state.immune_at = task.state.immune_at or ctx.now
        if ctx.now - task.state.immune_at > IMMUNE_WAIT_MS then
            task.state.immune_at = nil
            rare.immune_tries = (rare.immune_tries or 0) + 1
            rare.parked = ctx.now + IMMUNE_PARK_MS * 2 ^ (rare.immune_tries - 1)
            st.req_at = -math.huge
            core.log("Bot: " .. tostring(rare.name) .. " cannot be damaged, doing something else first")
            return "running", "immune, coming back later"
        end
    else
        task.state.immune_at = nil
    end
    if not ds.cell and bossish then
        local fr = task.state.front
        if not fr or Move.dist(fr.boss, p) > 15 or (not fr.spot and ctx.now - fr.at > 2000) then
            local okT, t = pcall(ctx.area.get_terrain, ctx.area)
            local spot, sd = nil, math.huge
            local bad = (fr and fr.bad) or {}
            if okT and type(t) == "table" then
                for r = 8, 80, 4 do
                    for a = 0, 345, 15 do
                        local x = math.floor(p.x + math.cos(math.rad(a)) * r)
                        local y = math.floor(p.y + math.sin(math.rad(a)) * r)
                        local okW, w = pcall(t.is_walkable, x, y)
                        if okW and w == true and not bad[x .. ":" .. y] then
                            local d = Move.dist({ x = x, y = y }, ctx.pos)
                            if d < sd then spot, sd = { x = x, y = y }, d end
                        end
                    end
                    if spot then break end
                end
            end
            fr = { boss = { x = p.x, y = p.y }, spot = spot, at = ctx.now, bad = bad }
            task.state.front = fr
        end
        if fr.spot and Move.dist(ctx.pos, fr.spot) > 8 then
            local res = Move.to(ctx, fr.spot, task.key .. ":front:" .. fr.spot.x .. ":" .. fr.spot.y, { near = 6, urgent = true })
            if res == "fail" then
                fr.bad[fr.spot.x .. ":" .. fr.spot.y] = true
                fr.spot, fr.at = nil, 0
            else
                ctx.bot.hold_combat_until = ctx.now + 500
            end
            return "running", "walking in front of the boss"
        end
        return "running", "fighting the boss from in front of it"
    end
    if fighting and not dormant then
        task.state.idle_since = nil
        task.state.wander = nil
    end
    if not fighting or dormant then task.state.idle_since = task.state.idle_since or ctx.now end
    local idle_ms = task.state.idle_since and ctx.now - task.state.idle_since or 0
    local own = st.uniques[id]
    if own and d < PARK_RANGE then
        local okL, life = pcall(e.get_health, e)
        life = okL and tonumber(life) or nil
        if life and own.life and life < own.life then own.tried, own.begun = 0, true end
        own.life = life or own.life
        if own.tried_at and ctx.now - own.tried_at < 1000 then own.tried = (own.tried or 0) + ctx.now - own.tried_at end
        own.tried_at = ctx.now
        if own.begun and bossish and e:cannot_be_damaged() == true then trail(ctx, own, e, p) end
    end
    if bossish and own and (own.tried or 0) > (own.begun and PARK_BEGUN_MS or PARK_AFTER_MS) then
        local name, parked = own.name, 0
        local okM, machine = pcall(e.get_state_machine, e)
        local states = {}
        for k, v in pairs(okM and type(machine) == "table" and machine or {}) do states[#states + 1] = tostring(k) .. "=" .. tostring(v) end
        table.sort(states)
        core.log(string.format("Bot: %s at %d,%d took no damage: targetable %s, cannot be damaged %s, states %s", tostring(name), p.x, p.y, tostring(targetable),
            tostring(e:cannot_be_damaged()), table.concat(states, " ")))
        own.tried = 0
        for _, u in pairs(st.uniques) do
            if u.name == name and Move.dist(u, p) < PARK_RANGE then
                u.parked = ctx.now + PARK_MS
                parked += 1
            end
        end
        st.req_at = -math.huge
        core.log("Bot: trying something else first (" .. parked .. " x " .. tostring(name) .. " put off)")
        return "done", "does not wake up"
    end
    local stand = bossish and (dormant or e:cannot_be_damaged() == true) and stand_for(tostring(e:get_path()), p)
    if stand then
        if Move.dist(ctx.pos, stand) > STAND_NEAR then
            local res = Move.to(ctx, stand, task.key .. ":stand", { near = STAND_NEAR - 2, urgent = true })
            if res == "fail" then return "fail", "no way to the safe side" end
        end
        return "running", "waiting on the safe side"
    end
    local waking = bossish and (dormant or (idle_ms > 1200 and d <= reach) or (idle_ms > WAKE_FAR_MS and Move.dist(ctx.pos, dest) <= 8))
    if waking or (bossish and task.state.wander) then
        local center = p
        local s = st.boss and st.boss.spots and st.boss.spots[1]
        if s and Move.dist(s, p) < 80 then center = { x = s.x, y = s.y } end
        local r = ctx.cfg.clearing.wake_radius or 30
        local w = task.state.wander
        if not w or w.done or ctx.now - w.at > 6000 then
            for _ = 1, 8 do
                local a = math.random() * math.pi * 2
                local rr = r * (0.35 + math.random() * 0.65)
                Trace.log("clear find_walkable_cell wake")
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
    Trace.log("clear raycast")
    local okS, body = pcall(e.get_object_size, e)
    local size = okS and type(body) == "table" and (body.footprint or body.size) or 0
    local ex, ey = Poe.edge(ctx.pos.x, ctx.pos.y, p.x, p.y, size)
    local okR, ray = pcall(core.nav.raycast, ctx.pos, { x = ex, y = ey }, { layer = "sight" })
    local hidden = okR and type(ray) == "table" and ray.blocked == true
    if d > 10 + (size >= 8 and size or 0) and hidden then
        local res, why = Move.to(ctx, dest, task.key .. ":los", { near = 8, urgent = true })
        if res == "fail" then return "fail", why end
        return "running", "moving into line of sight"
    end
    if fighting and ctx.pilot.out_of_reach() then reach = math.min(reach, d * 0.9) end
    if (d > reach * 0.8 or (not fighting and d > reach * 0.4)) and (ds.direct or Move.dist(ctx.pos, dest) > 6) then
        local res, why = Move.to(ctx, dest, task.key, { near = ds.direct and math.max(4, reach * 0.4) or 4 })
        if res == "fail" then return "fail", why end
        return "running", require("bot.distance").closer() and "moving closer, no damage dealt" or "closing in"
    end
    if fighting then
        Move.circle(ctx, p, reach * 0.7)
        return "running", "fighting"
    end
    local idle = ctx.now - task.state.idle_since
    if not bossish and idle > IDLE_GIVE_UP_MS then
        ctx.bot.ignore(id)
        return "fail", "could not engage"
    end
    if idle > 1200 then
        local res, why = Move.to(ctx, p, task.key .. ":close", { near = 3 })
        if res == "fail" then return "fail", why end
        return "running", "no line of sight, moving closer"
    end
    return "running", "waiting for a target"
end

function M.fight(task, ctx)
    return run_fight(task, ctx)
end

function M.run(task, ctx)
    if task.via then
        task.module = task.via
        return task.via.run(task, ctx)
    end
    if task.kind == "wait_loot" then
        local lw = st.loot_wait
        if not lw or ctx.now > lw["until"] then return "done", "loot is down" end
        local res, why = Move.to(ctx, task.cell, task.key, { near = 20 })
        if res == "fail" then
            st.loot_wait = nil
            return "fail", why
        end
        if res == "moving" then return "running", "walking to the boss loot" end
        return "running", string.format("waiting for the loot (%.1f s)", (lw["until"] - ctx.now) / 1000)
    end
    if task.kind == "boss" then return run_boss(task, ctx) end
    if task.kind == "icon" then
        if Move.dist(ctx.pos, task.cell) < ICON_IGNORE_RADIUS then
            st.icon_ignored[task.icon] = true
            st.req_at = -math.huge
            return "done", "reached the map icon"
        end
        local res, why = Move.to(ctx, task.cell, task.key, { near = 3 })
        if res == "fail" then
            st.icon_ignored[task.icon] = true
            return "fail", why
        end
        if res == "arrived" then
            st.icon_ignored[task.icon] = true
            return "done"
        end
        return "running", "walking to the map icon"
    end
    if task.kind == "explore" or task.kind == "goto" then
        if task.tile_id and st.tiles_done and st.tiles_done[task.tile_id] then
            st.req_at = -math.huge
            return "done"
        end
        local res, why = Move.to(ctx, task.cell, task.key, { near = TILE })
        if res == "arrived" or res == "fail" then
            if task.tile_id and st.tiles_done then mark_tile(task.tile_id) end
            st.req_at = -math.huge
            if res == "fail" then return "fail", why end
            return "done"
        end
        return "running", Move.status
    end
    return run_fight(task, ctx)
end

return M
