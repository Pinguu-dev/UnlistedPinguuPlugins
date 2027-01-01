local Move = require("bot.move")
local Items = require("bot.items")
local Rules = require("bot.rules")
local Tasks = require("bot.tasks")
local Favours = require("bot.favours")
local King = require("bot.king")

local M = {
    id = "ritual",
    name = "Ritual",
    icon = "flame",
    scope = "map",
    text = "Clears around and starts every ritual altar, stays in the circle until it is done (walks back in when pushed out), explores for altars it has not seen and finally spends the tribute: priority rules first, then your loot rules, deferring what it cannot afford, rerolling and offering the rest to the King.",
    defaults = {
        enabled = true, reroll = true, defer = true, king = true, use_prices = true, priority_rules = {}, ignore_rules = {},
        use_loot_rules = true, defer_filter = "Auto", optimized_defer = true, reroll_after = "Priority Rules",
        only_buy_after_rerolls = false, explore = true, run_in_acts = true, explore_acts = false, min_value = 5,
        picks = {}, defer_min = 0, defer_max = 0, reroll_min = 1500, spend_rest = false, rest_min = 1,
    },
    reroll_cost = 800,
    priorities = {
        { key = "ritual", label = "Ritual", default = 1.0 },
        { key = "ritual_explore", label = "Ritual Exploration", default = 0.5 },
    },
}

local SHOP_PATH = "Metadata/Terrain/Leagues/Ritual/RitualRuneInteractable"
local ALTAR_PATHS = {
    SHOP_PATH,
    "Metadata/Terrain/Gallows/Act1/1_11/Objects/HuntingGroundsRitualAltar",
    "Metadata/Terrain/Gallows/Act1/1_12/Objects/CanopyRitualAltar",
}
local AOIFE_HOLD_MS = 15000
local URGENT = 100000
local SAME_CELL = 5

local function fresh()
    return { shopped = false, revisit = {}, ignored = {}, given_up = {}, near_once = {}, reach = {}, frontier = nil, frontier_at = -math.huge }
end

local st = fresh()

function M.on_area()
    st = fresh()
end

local function loc_key(p)
    return tostring(math.floor(p.x + 0.5)) .. "," .. tostring(math.floor(p.y + 0.5))
end

local function cells(r)
    return (r or 1200) / 250 * 23
end

local function state_of(e)
    local ok, sm = pcall(e.get_state_machine, e)
    return ok and type(sm) == "table" and sm or nil
end

local function reachable(ctx, key, target, radius)
    local r = st.reach[key]
    if r and ctx.now - r.at < 2000 then return r.ok end
    local ok, res = pcall(core.nav.is_reachable, target, radius or 0, { links = true })
    local v = not (ok and res == false)
    st.reach[key] = { at = ctx.now, ok = v }
    return v
end

local altar_cache = { at = -math.huge, ok = false, r = nil }
local MANY_MISSES = 5

local function altar_info(seen)
    local now = core.get_update_time()
    local empty = not altar_cache.ok or type(altar_cache.r) ~= "table" or type(altar_cache.r.records) ~= "table" or #altar_cache.r.records == 0
    local wait = 250
    if empty then wait = (st.misses or 0) >= MANY_MISSES and not seen and 10000 or 2000 end
    if now - altar_cache.at > wait then
        altar_cache.ok, altar_cache.r = pcall(core.league.ritual.get_altars)
        altar_cache.at = now
        local r = altar_cache.ok and altar_cache.r
        local found = type(r) == "table" and (type(r.records) == "table" and #r.records > 0 or type(r.altars) == "table" and #r.altars > 0)
        st.misses = found and 0 or (st.misses or 0) + 1
    end
    local ok, r = altar_cache.ok, altar_cache.r
    if not ok or type(r) ~= "table" then return {}, nil, nil end
    local recs = {}
    if type(r.records) == "table" and #r.records > 0 then
        for _, x in ipairs(r.records) do
            if x.x and x.y then recs[#recs + 1] = { x = x.x, y = x.y, radius = x.radius, state = x.state, running = x.running == true } end
        end
    else
        for _, a in ipairs(r.altars or {}) do
            local p = a.x and { x = a.x, y = a.y } or (a.entity and a.entity:get_position())
            if p and a.server_state then
                recs[#recs + 1] = { x = p.x, y = p.y, radius = a.radius, state = a.server_state, running = a.server_state == 2 }
            end
        end
    end
    return recs, tonumber(r.completed), tonumber(r.total)
end

local MAX_CELL = 100000

local function open_altars(recs)
    local r = altar_cache.ok and altar_cache.r
    local out = {}
    for _, a in ipairs(type(r) == "table" and r.altars or {}) do
        if a.x and a.y and math.abs(a.x) < MAX_CELL and math.abs(a.y) < MAX_CELL and (tonumber(a.state) or 0) < 3 then
            local known = false
            for _, o in ipairs(out) do known = known or Move.dist(o, a) <= SAME_CELL end
            for _, x in ipairs(recs) do known = known or Move.dist(x, a) <= SAME_CELL and (tonumber(x.state) or 0) >= 3 end
            if not known then out[#out + 1] = { x = a.x, y = a.y } end
        end
    end
    return out
end

local function interactables()
    local out = {}
    for _, path in ipairs(ALTAR_PATHS) do
        for _, e in ipairs(core.object_manager.get_entities({ path_contains = path, max_distance = 400 }) or {}) do
            local p = e:get_position()
            if p then out[#out + 1] = { entity = e, x = p.x, y = p.y, id = e:get_id(), shop = path == SHOP_PATH } end
        end
    end
    return out
end

local function actor_at(list, p)
    for _, a in ipairs(list) do
        if Move.dist(a, p) <= SAME_CELL then return a end
    end
    return nil
end

local function record_at(recs, p)
    for _, r in ipairs(recs) do
        if Move.dist(r, p) <= SAME_CELL then return r end
    end
    return nil
end

local function is_running(r)
    return r.state == 2 or r.running == true
end

local function spendable(e)
    if not e or e:is_targetable() ~= true then return false end
    local sm = state_of(e)
    if not sm then return true end
    local cs = tonumber(sm.current_state)
    return cs == nil or cs >= 3
end

function M.spendable_altar(pos)
    local best, bd = nil, math.huge
    for _, e in ipairs(core.object_manager.get_entities({ path_contains = SHOP_PATH, max_distance = 400 }) or {}) do
        local p = e:get_position()
        local d = p and pos and Move.dist(pos, p) or 0
        if p and d < bd and spendable(e) then best, bd = e, d end
    end
    return best
end

local function reentry(ctx, rec)
    local key = "reentry:" .. loc_key(rec)
    local c = st.reach[key]
    if c and ctx.now - c.at < 3000 then return c.cell end
    local radius = cells(rec.radius)
    local cand, meta = {}, {}
    for angle = 0, 350, 10 do
        local a = math.rad(angle)
        for d = radius, radius + 60, 10 do
            cand[#cand + 1] = { x = math.floor(rec.x + d * math.cos(a) + 0.5), y = math.floor(rec.y + d * math.sin(a) + 0.5) }
            meta[#meta + 1] = { angle = angle, d = d }
        end
    end
    local best, bestD, bestCost = nil, radius + 60, math.huge
    local ok, rows = pcall(core.nav.get_path_costs, cand, { links = true })
    if ok and type(rows) == "table" then
        local seen = {}
        for i, r in ipairs(rows) do
            local m = meta[i]
            if r.cost and not seen[m.angle] then
                seen[m.angle] = true
                if m.d <= bestD and r.cost < bestCost then best, bestD, bestCost = cand[i], m.d, r.cost end
            end
        end
    end
    st.reach[key] = { at = ctx.now, cell = best }
    return best
end

local function update_pulse(ctx, recs)
    for _, r in ipairs(recs) do
        local k = loc_key(r)
        if is_running(r) then
            if not st.revisit[k] then
                core.log("Bot: marking ritual altar " .. k .. " as needing a nav grid update")
                st.revisit[k] = { x = r.x, y = r.y, radius = r.radius }
            end
            st.fenced = true
        elseif Move.dist(ctx.pos, r) <= 20 then
            st.revisit[k] = nil
        end
        for ik, ip in pairs(st.ignored) do
            if Move.dist(ip, r) <= SAME_CELL then st.ignored[ik] = nil end
        end
    end
end

local function circle_gone(recs)
    if not st.fenced then return end
    for _, r in ipairs(recs) do
        if is_running(r) then return end
    end
    st.fenced = nil
    st.reach = {}
    Tasks.reopen()
end

local function frontier(ctx)
    if ctx.now - st.frontier_at > 1500 then
        st.frontier_at = ctx.now
        local ok, f = pcall(core.nav.find_frontier, "minimap", { from = { x = ctx.pos.x, y = ctx.pos.y }, links = true })
        st.frontier = ok and type(f) == "table" and f.cell and f or nil
    end
    return st.frontier
end

local CUT_OFF_MS = 15000
local PENDING_MS = 5000
local BOSS_TIME_MS = 120000

function M.before_boss(ctx)
    if require("bot.store").module("device").strategy ~= require("bot.atlas").RITUAL_FARMER then return false end
    if ctx.now - (st.pending_at or -math.huge) > PENDING_MS then return false end
    local minutes = ctx.bot.time_limit()
    local map = ctx.bot.map
    return minutes <= 0 or map == nil or ctx.now - map.started < minutes * 60000 - BOSS_TIME_MS
end

local BOSS_MISSING_MS = 5000
local BOSS_IDLE_MS = 20000
local ALTAR_LOOK_MS = 10000
local MISSING = {
    none = "this map has none", lost = "it cannot be reached", explored = "the map is explored without finding it", idle = "nothing leads to it",
}

local function boss_over(ctx)
    local clear = ctx.bot.by_id.clear
    if not ctx.bot.enabled(clear) then return "Map Clearing is off" end
    if clear.boss_down() then return "dead" end
    local minutes = tonumber(King.settings().boss_minutes) or 0
    if minutes > 0 and ctx.now - ctx.bot.map.started >= minutes * 60000 then return minutes .. " minutes are over" end
    local why = clear.boss_missing(ctx)
    if why ~= st.missing then st.missing, st.missing_at = why, ctx.now end
    if why and ctx.now - st.missing_at >= (why == "idle" and BOSS_IDLE_MS or BOSS_MISSING_MS) then return MISSING[why] end
    return nil
end

function M.waits_for_boss(ctx)
    local map = ctx.bot.map
    if not map or map.sub or map.boss_over or not King.active() or King.settings().boss_first ~= true then return false end
    if ctx.area:get_area_type() ~= 6 then return false end
    local why = boss_over(ctx)
    if not why then return true end
    map.boss_over = true
    if why ~= "dead" then core.log("Bot: starting the Rituals without a dead map boss, " .. why) end
    return false
end

function M.engaged()
    return st.engaged == true
end

function M.pending(ctx)
    if not King.active() or not st.free_at or st.all_tried then return false end
    return ctx.now - math.max(st.free_at, st.pending_at or -math.huge) < ALTAR_LOOK_MS
end

local function note_pending(ctx, out, first)
    for i = first, #out do
        if not ctx.tasks.blacklist[out[i].key] then
            st.pending_at = ctx.now
            return
        end
    end
end

local STATE_MS = 1000

local function summary(ctx)
    local map = ctx.bot.map
    if not map then return nil end
    if not map.ritual then map.ritual = { total = 0, done = 0, left_out = 0, bought = 0, value = 0, value_ex = 0, deferred = 0 } end
    return map.ritual
end

local function update_summary(ctx)
    local map = ctx.bot.map
    if not map then return end
    local goal = require("bot.store").module("device").strategy == require("bot.atlas").RITUAL_FARMER or King.active()
    local _, completed, total = altar_info(true)
    if not map.ritual and not goal and (total or 0) == 0 then return end
    local r = summary(ctx)
    r.goal, r.boss_waits = goal, M.before_boss(ctx)
    r.total, r.done = math.max(r.total, total or 0), math.max(r.done, completed or 0)
    r.left_out = st.all_tried and math.max(0, r.total - r.done) or 0
    if ctx.now - (st.state_at or -math.huge) < STATE_MS then return end
    st.state_at = ctx.now
    local okS, s = pcall(core.league.ritual.get_state)
    if okS and type(s) == "table" and s.tribute then r.tribute = s.tribute end
    local okD, saved = pcall(core.league.ritual.get_deferred)
    if okD and type(saved) == "table" then r.saved = #saved end
    Favours.refresh(ctx.now)
end

local function propose(ctx, out)
    local mc = ctx.mcfg(M.id)
    local okT, at = pcall(ctx.area.get_area_type, ctx.area)
    local act_area = okT and at == 2
    if act_area and mc.run_in_acts == false then return end
    local actors = interactables()
    local recs, completed, total = altar_info(#actors > 0)
    update_pulse(ctx, recs)
    circle_gone(recs)
    local prio = ctx.priority("ritual")

    if st.shopped then
        local okF, fav = pcall(core.league.ritual.get_favours)
        if okF and type(fav) == "table" then ctx.act.close_panels(ctx.now) end
    end

    st.engaged = false
    for _, r in ipairs(recs) do
        if is_running(r) and actor_at(actors, r) then
            st.engaged = true
            local radius = cells(r.radius)
            if Move.dist(ctx.pos, r) <= radius then
                out[#out + 1] = {
                    key = "ritual_active:" .. loc_key(r), kind = "altar", label = "Active Ritual altar", cell = { x = ctx.pos.x, y = ctx.pos.y },
                    data = { loc = { x = r.x, y = r.y } }, interrupt = true, repeatable = true, score = URGENT,
                }
            else
                local cell = reentry(ctx, r)
                if cell then
                    out[#out + 1] = {
                        key = "ritual_return:" .. loc_key(r), kind = "goto", label = "Return to the Ritual altar", cell = cell,
                        data = { near = 4 }, interrupt = true, repeatable = true, score = URGENT,
                    }
                end
            end
            return
        end
    end

    if M.waits_for_boss(ctx) then return end
    st.free_at = st.free_at or ctx.now

    local actionable = false
    for _, a in ipairs(actors) do
        local sm = state_of(a.entity) or {}
        local cs = tonumber(sm.current_state) or 0
        local held = sm.disabled_by_ritual_npc == 1
        local k = loc_key(a)
        local label = nil
        if (cs == 1 or held) and reachable(ctx, "altar:" .. k, a, 3) then
            label = "Handle Ritual altar"
        elseif cs == 0 and not held and not st.ignored[k] and not st.given_up[k] then
            label = "Clear around Ritual altar"
        end
        if label then
            actionable = true
            out[#out + 1] = {
                key = "ritual:" .. k .. ":" .. cs .. (held and ":held" or ""), kind = "altar", label = label, cell = { x = a.x, y = a.y },
                entity_id = a.id, data = { loc = { x = a.x, y = a.y } }, repeatable = true,
                collect = true, score = ctx.score(110, prio, Move.dist(ctx.pos, a)),
            }
        end
    end

    for _, a in ipairs(open_altars(recs)) do
        local k = loc_key(a)
        if not actor_at(actors, a) and not st.ignored[k] and not st.given_up[k] and reachable(ctx, "altar:" .. k, a, 10) then
            local key = "ritual:" .. k .. ":0"
            if not ctx.tasks.blacklist[key] then actionable = true end
            out[#out + 1] = {
                key = key, kind = "altar", label = "Go to Ritual altar", cell = { x = a.x, y = a.y },
                data = { loc = { x = a.x, y = a.y } }, repeatable = true, collect = true, score = ctx.score(110, prio, Move.dist(ctx.pos, a)),
            }
        end
    end

    local ignored_n = 0
    for _ in pairs(st.ignored) do ignored_n += 1 end
    local nothing_left
    if total then
        nothing_left = total <= (completed or 0) + ignored_n
    else
        nothing_left = not actionable
    end

    local searching = false
    if not nothing_left and not actionable and mc.explore ~= false and (not act_area or mc.explore_acts == true) then
        local f = frontier(ctx)
        if f and not ctx.tasks.blacklist["ritual_explore:" .. tostring(f.id)] then
            searching = true
            out[#out + 1] = {
                key = "ritual_explore:" .. tostring(f.id), kind = "goto", label = "Explore for Ritual altars", cell = f.cell,
                data = { near = 15 }, collect = true, score = 100 * ctx.priority("ritual_explore"),
            }
        end
    end

    if nothing_left or actionable or searching or (completed or 0) == 0 then
        st.cut_off_at = nil
    else
        st.cut_off_at = st.cut_off_at or ctx.now
        if ctx.now - st.cut_off_at > CUT_OFF_MS then
            nothing_left = true
            ctx.log_once("ritual cut off", "Bot: no way to the last Ritual altars, buying the favours now")
        end
    end

    if nothing_left and total and total > (completed or 0) and not st.second_look then
        st.second_look, st.cut_off_at, nothing_left = true, nil, false
        st.ignored, st.given_up, st.reach = {}, {}, {}
        Tasks.reopen()
        for k in pairs(ctx.tasks.blacklist) do
            if tostring(k):find("^ritual:") then
                ctx.tasks.blacklist[k] = nil
                if ctx.tasks.failed then ctx.tasks.failed[k] = nil end
            end
        end
        st.pending_at = ctx.now
        core.log("Bot: " .. (total - (completed or 0)) .. " Ritual altar(s) left, trying them once more before leaving")
    end
    st.all_tried = nothing_left
    if nothing_left and (total or 0) > 0 and not st.shopped then
        local shop = M.spendable_altar(ctx.pos)
        local p = shop and shop:get_position()
        if p and ctx.now - (st.reach_at or -math.huge) > 2000 then
            st.reach_at = ctx.now
            local okR, r = pcall(core.nav.is_reachable, shop, 15, { links = true })
            st.reachable = not (okR and r == false)
            if not st.reachable then ctx.log_once("ritual reach", "Bot: the favours altar is not reachable from here yet") end
        end
        if p and st.reachable ~= false then
            out[#out + 1] = {
                key = "ritual_rewards", kind = "rewards", label = "Buy Ritual favours",
                entity_id = shop:get_id(), cell = p, collect = true,
                score = ctx.score(120, prio, Move.dist(ctx.pos, p)),
            }
        end
    end

    for k, v in pairs(st.revisit) do
        local r = record_at(recs, v)
        if not r or not is_running(r) then
            local cell = nil
            if reachable(ctx, "revisit:" .. k, v, 0) then
                cell = { x = v.x, y = v.y }
            else
                cell = reentry(ctx, r or v)
            end
            if cell then
                out[#out + 1] = {
                    key = "ritual_revisit:" .. k, kind = "goto", label = "Go to the failed Ritual altar for a nav grid update", cell = cell,
                    data = { near = 15 }, repeatable = true, collect = true, score = ctx.score(100, prio, Move.dist(ctx.pos, cell)),
                }
            end
        end
    end
end

function M.propose(ctx, out)
    local first = #out + 1
    propose(ctx, out)
    note_pending(ctx, out, first)
    update_summary(ctx)
end

local function near_only(e)
    local ok, mods = pcall(e.get_mods, e)
    for _, m in ipairs(ok and type(mods) == "table" and mods or {}) do
        if m.id == "MonsterProximalTangibility1" or m.name == "MonsterProximalTangibility1" then return true end
    end
    return false
end

function M.hittable(ctx, r)
    local e = r.entity or core.object_manager.get_entity(r.id)
    if not e then return true end
    local ok, immune = pcall(e.cannot_be_damaged, e)
    if not ok or immune ~= true then return true end
    st.near_only = st.near_only or {}
    if st.near_only[r.id] == nil then
        st.near_only[r.id] = near_only(e)
        if not st.near_only[r.id] then
            local path = tostring(e:get_path() or "")
            ctx.log_once("ritual immune " .. path, "Bot: ritual: " .. path .. " cannot be damaged right now, going for the others")
        end
    end
    return st.near_only[r.id]
end

local function threats_near(ctx, loc, radius)
    local range = Move.dist(ctx.pos, loc) + radius + 10
    local list = require("snapshot").threats({ range = math.min(range, 250), limit = 60 }) or {}
    local out = {}
    for _, r in ipairs(list) do
        if r.id and r.distance and r.distance <= 10 then st.near_once[r.id] = true end
        local alive = r.health_percent == nil or r.health_percent > 0
        local p = { x = r.x, y = r.y }
        if alive and r.id and not ctx.bot.is_ignored(r.id) and Move.dist(p, loc) <= radius then
            local ok = r.targetable ~= false
            if not ok and not st.near_once[r.id] then
                local path = r.entity and tostring(r.entity:get_path() or "") or ""
                ok = path:find("RatTornado", 1, true) == nil and r.minion ~= true
            end
            if ok and M.hittable(ctx, r) then out[#out + 1] = { id = r.id, x = r.x, y = r.y, d = r.distance or Move.dist(ctx.pos, p) } end
        end
    end
    return out
end

local function closest_by_path(list)
    if #list == 0 then return nil end
    table.sort(list, function(a, b) return a.d < b.d end)
    local cand = {}
    for i = 1, math.min(12, #list) do cand[i] = { x = math.floor(list[i].x + 0.5), y = math.floor(list[i].y + 0.5) } end
    local ok, rows = pcall(core.nav.get_path_costs, cand, { links = true, max_cost = 600 })
    if not ok or type(rows) ~= "table" then return list[1] end
    local best, bc = nil, math.huge
    for i, r in ipairs(rows) do
        if r.cost and r.cost < bc then best, bc = list[i], r.cost end
    end
    return best
end

local function aoife()
    for _, n in ipairs(core.object_manager.get_entities({ path_contains = "Metadata/NPC/League/Ritual/Aoife", max_distance = 300 }) or {}) do
        if n:is_targetable() == true then return n end
    end
    return nil
end

local AT_ALTAR, UNKNOWN_MS = 20, 5000

local function clear_ritual(task, ctx)
    local s = task.state
    local loc = task.data.loc
    local actors = interactables()
    local actor = actor_at(actors, loc)
    if not actor then
        local res, why = Move.to(ctx, loc, task.key .. ":loc", { near = 10 })
        if res == "fail" then return "fail", why end
        if res == "arrived" then return "done", "no Ritual altar here" end
        return "running", "moving to Ritual altar (no actor)"
    end
    local sm = state_of(actor.entity) or {}
    local held = sm.disabled_by_ritual_npc == 1
    if held then
        local a = aoife()
        if a then
            local res, why = ctx.act.interact(ctx, a, task.key .. ":aoife", { retry_ms = 1500 })
            if res == "fail" then return "fail", why end
            return "running", "talking to Aoife"
        end
    end
    local recs = altar_info()
    local rec = record_at(recs, loc)
    if rec then
        if rec.state == 1 and not rec.running then
            if actor.entity:is_targetable() == true then
                local res, why = ctx.act.interact(ctx, actor.entity, task.key .. ":start", { retry_ms = 1500 })
                if res == "fail" then return "fail", why end
                return "running", "starting Ritual altar"
            end
        elseif not is_running(rec) then
            if Move.dist(ctx.pos, actor) > 20 then
                local res, why = Move.to(ctx, actor, task.key .. ":back", { near = 15 })
                if res == "fail" then return "done", "ritual finished (" .. tostring(why) .. ")" end
                return "running", "moving back to Ritual altar"
            end
            return "done", "ritual finished"
        end
    end
    local radius = cells(rec and rec.radius)
    if not s.mob_at or ctx.now - s.mob_at > 300 then
        s.mob_at = ctx.now
        local list = threats_near(ctx, loc, radius)
        if rec and is_running(rec) then
            local a = summary(ctx)
            if a then a.left, a.left_at = #list, ctx.now end
        end
        s.mob = closest_by_path(list)
    end
    if s.mob then
        s.empty_loops = 0
        local reach = ctx.pilot.reach()
        local res = Move.to(ctx, s.mob, task.key .. ":mob:" .. tostring(s.mob.id), { near = math.max(4, reach * 0.5), circle = true })
        if res == "fail" then
            ctx.bot.ignore(s.mob.id)
            s.mob = nil
        elseif res == "arrived" then
            local e = core.object_manager.get_entity(s.mob.id)
            local okH, hp = pcall(function() return e and e:get_health() end)
            local cur = okH and tonumber(hp) or nil
            local pr = s.progress
            if not pr or pr.id ~= s.mob.id or (cur and pr.hp and cur < pr.hp) then
                s.progress = { id = s.mob.id, hp = cur, at = ctx.now }
            elseif ctx.now - pr.at > 4000 then
                core.log("Bot: Ritual mob " .. tostring(s.mob.id) .. " takes no damage, skipping it")
                ctx.bot.ignore(s.mob.id)
                s.mob, s.progress = nil, nil
            end
        end
        return "running", "clearing mobs around Ritual altar"
    end
    if held and not s.hold_until then s.hold_until = ctx.now + AOIFE_HOLD_MS end
    if not rec and Move.dist(ctx.pos, loc) > AT_ALTAR then
        s.unknown_at = nil
        local res, why = Move.to(ctx, loc, task.key .. ":near", { near = AT_ALTAR - 5 })
        if res == "fail" then return "fail", why end
        return "running", "moving to Ritual altar"
    end
    if not rec and (not held or ctx.now > (s.hold_until or 0)) then
        s.unknown_at = s.unknown_at or ctx.now
        if ctx.now - s.unknown_at < UNKNOWN_MS then return "running", "waiting for the Ritual altar" end
        local k = loc_key(loc)
        if not st.ignored[k] then
            core.log("Bot: ignoring unactivatable Ritual altar " .. k)
            st.ignored[k] = { x = loc.x, y = loc.y }
        end
        return "done", "altar cannot be started"
    end
    s.angle = s.angle or 0
    local pr = math.max(5, radius * 0.6)
    local pt = { x = math.floor(loc.x + math.cos(s.angle) * pr + 0.5), y = math.floor(loc.y + math.sin(s.angle) * pr + 0.5) }
    if reachable(ctx, "patrol:" .. loc_key(pt), pt, 0) then
        local res = Move.to(ctx, pt, task.key .. ":patrol:" .. tostring(s.angle), { near = 8 })
        if res == "arrived" or res == "fail" then
            s.angle = s.angle + math.rad(60)
            s.empty_loops = (s.empty_loops or 0) + 1
            if s.empty_loops >= 12 and not (rec and rec.state == 1) and not held then
                st.given_up[loc_key(loc)] = true
                return "done", "nothing to clear around the altar"
            end
        end
        return "running", "no objectives, patrolling"
    end
    s.angle = s.angle + math.rad(60)
    for deg = 0, 330, 30 do
        local a = math.rad(deg)
        local c = { x = math.floor(ctx.pos.x + 20 * math.cos(a)), y = math.floor(ctx.pos.y + 20 * math.sin(a)) }
        local okR, ray = pcall(core.nav.raycast, ctx.pos, c, { layer = "walk" })
        if okR and type(ray) == "table" and ray.blocked == false then
            Move.to(ctx, c, task.key .. ":unstuck", { near = 4 })
            return "running", "unreachable patrol location, unstucking"
        end
    end
    return "running", "unreachable patrol location, cannot unstuck"
end

local function Loot()
    return require("bot.modules.loot")
end

local function offer_item(o, mc)
    return o.item and Items.normalize(o.item, mc.use_prices) or nil
end

local function deferral_cost(o, base, tribute, stats)
    if base == nil or base == 0xffff then return math.huge end
    local cost = tonumber(o.defer_cost)
    if not cost then
        local mod = (stats["map_ritual_offered_and_defer_rewards_tribute_cost_+%"] or 0) + (stats["map_ritual_defer_reward_tribute_cost_+%"] or 0)
        cost = 1 + math.max(0, math.ceil((mod * 0.001 + 0.1) * base))
    end
    if (stats.map_ritual_can_defer_with_offered_tribute or 0) ~= 0 and tribute < cost then
        local surcharge = math.modf((cost - tribute) * (stats["map_ritual_offered_tribute_deferral_cost_+%"] or 0) * 0.01)
        cost = cost + surcharge
    end
    return cost
end

local function room_for(item)
    if Loot().fits(item) then return true end
    local id = item.row and item.row.id
    if not id or (tonumber(item.row.max_stack) or 1) <= 1 then return false end
    for _, r in ipairs(core.inventory.get_items("main") or {}) do
        if r.id == id and (r.stack or 1) + item.stack <= (r.max_stack or 1) then return true end
    end
    return false
end

local NOT_FOR_SALE = 0xffff

function M.pick_of(mc, name)
    return type(mc.picks) == "table" and mc.picks[name] or nil
end

function M.any_first(mc)
    if type(mc.priority_rules) == "table" and #mc.priority_rules > 0 then return true end
    for _, pick in pairs(type(mc.picks) == "table" and mc.picks or {}) do
        if pick == "first" then return true end
    end
    return false
end

local function came_back(o)
    local cost, base = tonumber(o.cost), tonumber(o.original)
    return cost ~= nil and base ~= nil and cost ~= NOT_FOR_SALE and base ~= NOT_FOR_SALE and cost < base
end

local function count_deferred(fav, s)
    local n = 0
    for _, o in ipairs(fav.offers or {}) do
        if s.deferred[o.id] or came_back(o) then n += 1 end
    end
    return math.max(n, tonumber(fav.deferred) or 0)
end

local RECEIPT_MS = 3000
local MAX_UNCONFIRMED = 2

local function note_sent(task, ctx, kind, o, answer, label)
    local item = o.item or {}
    task.state.sent = {
        kind = kind, id = o.id, item = o.item, price = tonumber(o.cost), label = label, cost = tonumber(kind == "defer" and answer.fee or o.cost) or 0, at = ctx.now, receipt = answer,
        loot = {
            name = tostring(item.unique_name or item.name or o.id), stack = tonumber(item.stack) or 1, visual_id = item.visual_id,
            value = Items.value(item) or 0, value_ex = Items.value_ex(item) or 0,
        },
    }
end

local function settle(task, ctx)
    local s = task.state
    local w = s.sent
    if not w then return false end
    local ok, r = pcall(core.league.ritual.get_receipt, w.receipt)
    r = ok and type(r) == "table" and r or {}
    local spent = tonumber(r.spent) or 0
    local confirmed = r.state == "confirmed" or spent > 0 and (w.kind == "defer" or spent >= w.cost)
    if not confirmed and (r.state == nil or r.state == "pending") and ctx.now - w.at < RECEIPT_MS then return true end
    s.sent = nil
    if not confirmed then
        s.unconfirmed[w.id] = (s.unconfirmed[w.id] or 0) + 1
        core.log("Bot: ritual " .. w.kind .. " of " .. w.loot.name .. " was not confirmed (" .. tostring(r.state) .. ")")
        if s.unconfirmed[w.id] >= MAX_UNCONFIRMED then
            if w.kind == "defer" then s.bad_defer[w.id] = true else s.bad[w.id] = true end
        end
        return false
    end
    local a = summary(ctx)
    if w.kind == "defer" then
        s.deferred[w.id] = spent > 0 and spent or w.cost
        Favours.note_deferred(w.item, w.price)
        if a then a.deferred += 1 end
    else
        s.bad[w.id] = true
        if a then
            a.bought += 1
            a.value += w.loot.value
            a.value_ex += w.loot.value_ex
        end
        ctx.bot.note_loot(w.loot)
        Favours.note_bought(ctx.bot.map, w.loot, spent > 0 and spent or w.cost)
    end
    ctx.event("ritual: " .. w.label .. " " .. w.loot.name .. " for " .. tostring(spent > 0 and spent or w.cost) .. " tribute")
    return false
end

local function greedy(list, tribute, before)
    local order, picks, worth = table.clone(list), {}, 0
    table.sort(order, before)
    for _, v in ipairs(order) do
        if v.price <= tribute then
            tribute -= v.price
            picks[v] = true
            worth += v.ex
        end
    end
    return picks, worth
end

local function dearer(a, b)
    if a.ex ~= b.ex then return a.ex > b.ex end
    if a.base ~= b.base then return a.base > b.base end
    return a.index < b.index
end

local function by_cost(a, b)
    if a.base ~= b.base then return a.base > b.base end
    return a.index < b.index
end

local function per_tribute(a, b)
    local x, y = a.ex * math.max(1, b.price), b.ex * math.max(1, a.price)
    if x ~= y then return x > y end
    return dearer(a, b)
end

local function best_buys(list, tribute, use_prices, dearest)
    if not use_prices then return (greedy(list, tribute, by_cost)) end
    if dearest then return (greedy(list, tribute, dearer)) end
    local dear, dear_worth = greedy(list, tribute, dearer)
    local dense, dense_worth = greedy(list, tribute, per_tribute)
    return dense_worth > dear_worth and dense or dear
end

local function take(task, ctx, o, why_label)
    local s = task.state
    if not ctx.act.every("ritual_take", 400, ctx.now) then return "wait" end
    local r, why = core.league.ritual.take(o.id)
    if r then
        note_sent(task, ctx, "take", o, r, why_label)
        return "ok"
    end
    if tostring(why):find("full", 1, true) and not s.no_town then return "full" end
    s.bad[o.id] = true
    core.log("Bot: ritual take refused for " .. tostring(o.id) .. ": " .. tostring(why))
    return "refused"
end

local function defer(task, ctx, o, label)
    local s = task.state
    if not ctx.act.every("ritual_defer", 400, ctx.now) then return "wait" end
    local r, why = core.league.ritual.defer(o.id)
    if r then
        note_sent(task, ctx, "defer", o, r, label)
        return "ok"
    end
    s.bad_defer[o.id] = true
    core.log("Bot: ritual defer refused for " .. tostring(o.id) .. ": " .. tostring(why))
    return "refused"
end

local function take_loot(task, ctx, fav, pred, opts)
    local mc = ctx.mcfg(M.id)
    local s = task.state
    local buying, can_defer, min_ex, defer_min = opts.buying, opts.defer, opts.min or 0, opts.defer_min or 0
    local slots_full = (opts.defer_max or 0) > 0 and count_deferred(fav, s) >= opts.defer_max
    local tribute = fav.tribute or 0
    local okS, stats = pcall(ctx.area.get_stats, ctx.area)
    stats = okS and type(stats) == "table" and stats or {}
    local budget = tribute
    if (stats.map_ritual_can_defer_with_offered_tribute or 0) ~= 0 then
        local okG, state = pcall(core.league.ritual.get_state)
        budget = budget + ((okG and type(state) == "table" and state.offered_tribute) or 0)
    end
    local present = nil
    if type(fav.inventory) == "table" then
        present = {}
        for _, id in ipairs(fav.inventory) do present[id] = true end
    end
    if min_ex > 0 or defer_min > 0 or opts.rest then
        local priced = false
        for _, o in ipairs(fav.offers or {}) do priced = priced or Items.value_ex(o.item) ~= nil end
        if not priced then
            if opts.rest then return nil end
            if opts.strict then
                ctx.log_once("ritual prices", "Bot: no market prices for the favours, leaving them alone")
                return nil
            end
            ctx.log_once("ritual prices", "Bot: no market prices for the favours, ignoring the minimum value")
            min_ex, defer_min = 0, 0
        end
    end
    local wanted, total = {}, 0
    for index, o in ipairs(fav.offers or {}) do
        local price = tonumber(o.cost)
        if price and price ~= 0xffff and not s.bad[o.id] and not s.deferred[o.id] and (not present or present[o.id]) then
            local base = tonumber(o.original) or price
            local discount = base ~= 0xffff and math.ceil(base * 0.06) or 0
            local deferral = s.bad_defer[o.id] and math.huge or deferral_cost(o, base, tribute, stats)
            local item = offer_item(o, mc)
            local ex = item and Items.value_ex(o.item) or 0
            local pick = item and M.pick_of(mc, item.name)
            local barred = not item or pick == "never" or pick ~= "first" and Rules.first(mc.ignore_rules, item) ~= nil
            if not barred and (price <= tribute or (discount < price and deferral <= budget)) and (ex >= min_ex or price <= discount and not opts.rest and not opts.strict) and pred(item) then
                total = total + price
                wanted[#wanted + 1] = {
                    o = o, item = item, index = index, ex = ex, base = base ~= 0xffff and base or price, price = price, discount = discount,
                    deferral = deferral, max_deferred = price <= discount,
                    may_defer = can_defer and pick ~= "no_defer" and ex >= defer_min and (not slots_full or came_back(o)),
                }
            end
        end
    end
    if can_defer and opts.optimized and tribute < total then
        table.sort(wanted, function(a, b) return a.price > b.price end)
        for _, v in ipairs(wanted) do
            if v.max_deferred then
                if v.price <= tribute and (not s.no_town or room_for(v.item)) then
                    if not room_for(v.item) then return "full" end
                    local r = take(task, ctx, v.o, "optimized deferring - bought max deferred")
                    if r == "full" then return "full" end
                    return "acted"
                end
            elseif v.may_defer and budget >= v.deferral then
                defer(task, ctx, v.o, "optimized deferring - deferred")
                return "acted"
            end
        end
    end
    table.sort(wanted, mc.use_prices and dearer or by_cost)
    local open = {}
    for _, v in ipairs(wanted) do
        v.room = room_for(v.item)
        if (buying or v.max_deferred and not opts.strict) and v.price <= tribute and (v.room or not s.no_town) then open[#open + 1] = v end
    end
    local picks = best_buys(open, tribute, mc.use_prices, opts.dearest)
    for _, v in ipairs(wanted) do
        if picks[v] then
            if not v.room then return "full" end
            if take(task, ctx, v.o, "bought") == "full" then return "full" end
            return "acted"
        elseif v.may_defer and budget >= v.deferral and (v.price > tribute or not buying or not v.room) then
            defer(task, ctx, v.o, "deferred")
            return "acted"
        end
    end
    return nil
end

local function log_favours(task, fav)
    local s = task.state
    local list = table.concat(fav.favours or {}, ",")
    if s.logged == list then return end
    s.logged = list
    Favours.note_prices(fav.offers or {})
    local names = {}
    for _, o in ipairs(fav.offers or {}) do
        if o.item then
            names[#names + 1] = string.format("%s %s/%s", tostring(o.item.unique_name or o.item.name), tostring(o.cost), string.format("%.1fex", Items.value_ex(o.item) or 0))
        end
    end
    core.log(string.format("Bot: favours: tribute %s, rerolls %s of %s, can reroll %s: %s", tostring(fav.tribute), tostring(fav.rerolls_used), tostring(fav.rerolls_allowed), tostring(fav.can_reroll), table.concat(names, ", ")))
end

local function bag_full(task, ctx)
    local s = task.state
    if not s.no_town and Loot().can_townrun(ctx) then
        s.town = true
        return "running", "the inventory is full, going to town first"
    end
    if not s.no_town then core.log("Bot: the inventory is full and no trip to town is possible, buying what fits") end
    s.no_town = true
    return "running", "the inventory is full, buying what fits"
end

local function go_to_town(task, ctx, open)
    if open then
        ctx.act.close_panels(ctx.now)
        return "running", "closing the favours for a trip to town"
    end
    local res, why = Loot().portal_run(ctx, "the favours do not fit")
    if res == "fail" then
        core.log("Bot: no trip to town for the favours: " .. tostring(why))
        task.state.town, task.state.no_town, task.state.opens = nil, true, 0
        return "running", "the inventory is full, buying what fits"
    end
    return res, why
end

local SHOP_MS = 60000
local SHOP_MAX_MS = 240000
local SHOP_REROLL_MS = 5000
local SHOP_LAST_MS = 15000
local MAX_REROLLS, MAX_KING_REROLLS = 20, 60

local function shop_limit(s)
    if not King.active() then return SHOP_MS end
    return math.min(SHOP_MAX_MS, SHOP_MS + (s.rerolls or 0) * SHOP_REROLL_MS)
end

local function unlimited_rerolls(ctx)
    if not King.active() then return false end
    local stats = ctx.area:get_stats()
    return stats ~= nil and (stats.map_ritual_unlimited_reward_rerolls or 0) ~= 0
end

local function can_reroll(task, ctx, fav, mc)
    local s = task.state
    local king = King.active()
    local book = king and summary(ctx) or s
    if s.reroll_stopped or (book.rerolls or 0) >= (king and MAX_KING_REROLLS or MAX_REROLLS) then return false end
    if fav.can_reroll == false then return false end
    if fav.rerolls_used and fav.rerolls_allowed and fav.rerolls_used >= fav.rerolls_allowed and not unlimited_rerolls(ctx) then return false end
    if king and ctx.now - s.shop_start > shop_limit(s) - SHOP_LAST_MS then return false, "the time is needed for buying" end
    local tribute = tonumber(fav.tribute) or 0
    if tribute < (tonumber(mc.reroll_min) or 0) then return false, "less than " .. tostring(mc.reroll_min) .. " tribute left" end
    local fees = 0
    for _, o in ipairs(fav.offers or {}) do fees += tonumber(s.deferred[o.id]) or 0 end
    if fees > 0 and tribute - M.reroll_cost < fees then return false, "the tribute is needed to defer " .. fees .. " worth of favours again" end
    return true
end

local function learn_reroll_cost(task, fav)
    local s = task.state
    local before = s.tribute_before
    if not before then return end
    s.tribute_before = nil
    local paid = before - (tonumber(fav.tribute) or before)
    if paid > 0 then M.reroll_cost = paid end
end

local function reroll(task, ctx, fav, sig)
    local allowed, held = can_reroll(task, ctx, fav, ctx.mcfg(M.id))
    if not allowed then
        if held then ctx.log_once("ritual reroll " .. held, "Bot: no reroll of the favours, " .. held) end
        return false
    end
    local s = task.state
    if ctx.act.every("ritual_reroll", 400, ctx.now) then
        local r, why = core.league.ritual.reroll()
        if r then
            s.rerolls = (s.rerolls or 0) + 1
            local a = King.active() and summary(ctx)
            if a then a.rerolls = (a.rerolls or 0) + 1 end
            s.tribute_before = tonumber(fav.tribute)
            s.rerolled_at = ctx.now
            s.wait_sig, s.wait_at = sig, ctx.now
            ctx.event("ritual: rerolled the favours")
        else
            s.reroll_stopped = true
            core.log("Bot: ritual reroll stopped: " .. tostring(why))
            return false
        end
    end
    return true
end

local function loot_pred(ctx)
    local lc = ctx.mcfg("loot")
    return function(item)
        local ok = Rules.decide({ rules = lc.rules, ignore = lc.ignore }, item)
        if ok then return true end
        if Rules.first(lc.ignore, item) then return false end
        return (lc.min_value or 0) > 0 and (item.value or 0) >= lc.min_value
    end
end

local function finish_shop(ctx, note)
    st.shopped = true
    ctx.act.close_panels(ctx.now)
    return "done", note
end

local SHOP_CLEAR_MS = 20000

function M.shop_guard(ctx, s, p)
    if s.cleared then return nil end
    for _, r in ipairs(require("snapshot").threats({ range = 150, limit = 30 }) or {}) do
        if (r.health_percent == nil or r.health_percent > 0) and r.targetable ~= false and not ctx.bot.is_ignored(r.id) and ctx.bot.filter(r) and Move.dist({ x = r.x, y = r.y }, p) < 100 then
            local m = core.object_manager.get_entity(r.id)
            local okD, immune = false, nil
            if m then okD, immune = pcall(m.cannot_be_damaged, m) end
            local okR, ray = pcall(core.nav.raycast, { x = r.x, y = r.y }, p, { layer = "sight" })
            if not (okD and immune == true) and not (okR and type(ray) == "table" and ray.blocked == true) then
                s.clear_at = s.clear_at or ctx.now
                if ctx.now - s.clear_at < SHOP_CLEAR_MS then return r end
                s.cleared = true
                core.log("Bot: ritual: enemies near the altar do not die, buying the favours anyway")
                return nil
            end
        end
    end
    return nil
end

local function shop(task, ctx)
    local mc = ctx.mcfg(M.id)
    local s = task.state
    s.bad = s.bad or {}
    s.bad_defer = s.bad_defer or {}
    s.deferred = s.deferred or {}
    s.unconfirmed = s.unconfirmed or {}
    if settle(task, ctx) then return "running", "waiting for the game to confirm" end
    local altar = M.spendable_altar(ctx.pos)
    if not altar then
        local okF, fav = pcall(core.league.ritual.get_favours)
        if not (okF and type(fav) == "table") then return finish_shop(ctx, "no spendable Ritual altar") end
    end
    local e = altar or core.object_manager.get_entity(task.entity_id)
    if not e then return "fail", "altar gone" end
    local p = e:get_position()
    if p then
        local r = M.shop_guard(ctx, s, p)
        if r then
            ctx.act.close_panels(ctx.now)
            Move.to(ctx, { x = r.x, y = r.y }, task.key .. ":clear:" .. tostring(r.id), { near = math.max(4, ctx.pilot.reach() * 0.6) })
            return "running", "clearing mobs around the altar"
        end
    end
    local okF, fav = pcall(core.league.ritual.get_favours)
    if s.town then return go_to_town(task, ctx, okF and type(fav) == "table") end
    if not okF or type(fav) ~= "table" then
        s.opens = s.opens or 0
        if s.opens > 6 then
            st.shopped = true
            return "fail", "favours window did not open"
        end
        if not spendable(e) then return finish_shop(ctx, "no favours to open here") end
        s.target = s.target or M.click_target(e, p)
        local tgt = core.object_manager.get_entity(s.target) or e
        local res, why = ctx.act.interact(ctx, tgt, task.key, { retry_ms = 1500 })
        if res == "fail" then
            st.reachable, st.reach_at = false, ctx.now + 20000
            return "fail", "cannot get to the altar (" .. tostring(why) .. ")"
        end
        if res == "sent" then
            s.opens = s.opens + 1
            if s.opens % 3 == 0 then
                local ok, w = core.league.ritual.open_rewards()
                if not ok then core.log("Bot: ritual open_rewards: " .. tostring(w)) end
                s.target = M.click_target(e, p, tgt:get_id())
            end
        end
        return "running", "opening the Favours panel"
    end
    s.shop_start = s.shop_start or ctx.now
    if ctx.now - s.shop_start > shop_limit(s) then return finish_shop(ctx, "favours took too long, closing") end
    local sig = table.concat(fav.favours or {}, ",") .. "|" .. table.concat(fav.inventory or {}, ",") .. "|" .. tostring(fav.tribute)
    if s.wait_sig and s.wait_sig == sig and ctx.now - (s.wait_at or 0) < 1000 then return "running", "waiting for the Ritual inventory to update" end
    s.wait_sig = nil
    learn_reroll_cost(task, fav)
    if s.rerolled_at and #(fav.offers or {}) == 0 and ctx.now - s.rerolled_at < RECEIPT_MS then return "running", "waiting for the new favours" end
    log_favours(task, fav)

    local full_shop = ctx.area:get_area_type() == 6
    local any_priority = M.any_first(mc)
    local waiting_reroll = full_shop and mc.reroll and mc.only_buy_after_rerolls and can_reroll(task, ctx, fav, mc)
    local can_defer = full_shop and mc.defer == true
    local filter = mc.defer_filter or "Auto"

    local king = King.active()
    local saving, later = King.saving(ctx.now)
    if saving and not s.told_saving then
        s.told_saving = true
        ctx.event("ritual: only deferring, " .. (later and later .. " more maps on the path" or "the path is not readable"))
    end
    local buying = not waiting_reroll and not saving
    local prio_pred = function(item)
        return M.pick_of(mc, item.name) == "first" or Rules.first(mc.priority_rules, item) ~= nil
    end
    local r = take_loot(task, ctx, fav, prio_pred, {
        buying = buying, defer = can_defer, optimized = mc.optimized_defer ~= false and not saving, strict = king,
    })
    if r == "full" then return bag_full(task, ctx) end
    if r then return "running", "spending tribute (priority rules)" end

    if full_shop and mc.reroll and any_priority and mc.reroll_after ~= "Loot Rules" and reroll(task, ctx, fav, sig) then
        return "running", "rerolling the favours"
    end

    if mc.use_loot_rules ~= false then
        local defer_loot = can_defer and ((filter == "Auto" and not any_priority) or filter == "All")
        local opts = {
            buying = buying, defer = defer_loot, min = tonumber(mc.min_value) or 0, defer_min = tonumber(mc.defer_min) or 0, defer_max = tonumber(mc.defer_max) or 0,
            strict = king,
        }
        if mc.omens_first == true then
            opts.dearest = true
            r = take_loot(task, ctx, fav, function(item) return item.class == "Omen" end, opts)
            opts.dearest = nil
            if r == "full" then return bag_full(task, ctx) end
            if r then return "running", "spending tribute (Omens)" end
        end
        r = take_loot(task, ctx, fav, loot_pred(ctx), opts)
        if r == "full" then return bag_full(task, ctx) end
        if r then return "running", "spending tribute (loot rules)" end
    end

    if full_shop and mc.reroll and (not any_priority or mc.reroll_after == "Loot Rules") and reroll(task, ctx, fav, sig) then
        return "running", "rerolling the favours"
    end

    if mc.spend_rest and not saving then
        s.no_town = true
        if take_loot(task, ctx, fav, function() return true end, { buying = true, defer = false, min = tonumber(mc.rest_min) or 0, rest = true }) then
            return "running", "spending what is left"
        end
    end

    local sac = fav.sacrifice
    if full_shop and mc.king and not s.king_off and (fav.tribute or 0) >= 1 and type(sac) == "table" and sac.can_offer then
        if ctx.act.every("ritual_king", 500, ctx.now) then
            local ok, why = core.league.ritual.sacrifice()
            if ok then
                ctx.event("ritual: offered the tribute to the King")
                s.wait_sig, s.wait_at = sig, ctx.now
            else
                s.king_off = true
                core.log("Bot: ritual sacrifice refused: " .. tostring(why))
            end
        end
        return "running", "offering to the King"
    end
    return finish_shop(ctx, "favours bought")
end

function M.run(task, ctx)
    if task.kind == "rewards" then return shop(task, ctx) end
    if task.kind == "goto" then
        local res, why = Move.to(ctx, task.cell, task.key, { near = (task.data and task.data.near) or 8 })
        if res == "arrived" then return "done", "arrived" end
        if res == "fail" then return "fail", why end
        return "running", task.label
    end
    return clear_ritual(task, ctx)
end

function M.click_target(altar, p, skip)
    local lines = {}
    local best, bd = nil, math.huge
    for _, c in ipairs(core.object_manager.get_entities({ max_distance = 200 }) or {}) do
        local cp = c:get_position()
        local id = c:get_id()
        if cp and id and Move.dist(cp, p) <= 15 and c:get_kind() ~= "monster" and c:get_kind() ~= "item" and c:get_kind() ~= "player" then
            local okI, it = pcall(c.get_interaction, c)
            local enabled = okI and type(it) == "table" and it.enabled ~= false
            local path = tostring(c:get_path())
            lines[#lines + 1] = string.format("%s kind=%s d=%.0f interact=%s targetable=%s", path, tostring(c:get_kind()), Move.dist(cp, p),
                tostring(okI and type(it) == "table" and it.enabled), tostring(c:is_targetable()))
            if enabled and id ~= skip and c:is_targetable() ~= false then
                local score = Move.dist(cp, p) - (path:find("Ritual", 1, true) and 10 or 0) - (id == altar:get_id() and 0 or 3)
                if score < bd then best, bd = id, score end
            end
        end
    end
    core.log("Bot: ritual altar candidates: " .. table.concat(lines, " | "))
    return best or altar:get_id()
end

function M.settings(mc, W)
    local kit, Parts = require("kit"), require("bot.parts")
    Parts.switches({
        { t = mc, key = "explore", label = "Search for altars", icon = "search" },
        { t = mc, key = "run_in_acts", label = "Also in the campaign", icon = "book-open" },
    })
    kit.reveal("ritual_acts", mc.run_in_acts == true, function()
        W.toggle(mc, "explore_acts", "Search in the campaign too", "Can slow down the campaign")
    end)
    kit.space(4)
    Parts.link("What your tribute buys", "Set it up in the Ritual shop", "ritualshop")
end

return M
